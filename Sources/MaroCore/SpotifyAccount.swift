import Foundation
import CryptoKit
import Security

/// One personal Spotify account via Authorization Code + PKCE (no client secret).
/// Used for catalog search and reading the user's own playlists; Spotify.app plays the audio.
@MainActor
public final class SpotifyAccount {
    private struct Credentials: Codable {
        var clientID: String
        var refreshToken: String?
    }
    public static let playlistPrefix = "spotify-"
    public static let redirectPath = "http://127.0.0.1:8000/oauth/callback"
    private var credentials: Credentials?
    private var access: (token: String, expires: Date)?
    private var refreshTask: Task<String, Error>?
    private var callback: OAuthCallback?
    private var userID: String?
    private let service: String
    private let send: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    public var isConfigured: Bool { credentials != nil }
    public var isConnected: Bool { credentials?.refreshToken != nil }

    public init(keychainService: String = "Maro.Spotify",
                send: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }) throws {
        service = keychainService
        self.send = send
        var query = keychainQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data {
            credentials = try JSONDecoder().decode(Credentials.self, from: data)
        } else if status != errSecItemNotFound {
            throw YouTubeAccountError("Maro could not read its Spotify connection from Keychain (\(status)).")
        }
    }

    /// Test seam: an already-connected account that never touches Keychain or the token endpoint.
    init(accessToken: String, send: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)) {
        service = "Maro.Spotify.Test"
        self.send = send
        credentials = Credentials(clientID: "test", refreshToken: "test")
        access = (accessToken, .distantFuture)
    }

    public func configure(clientID: String) throws {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.count == 32, id.allSatisfy({ $0.isHexDigit }) else {
            throw YouTubeAccountError("Paste the 32-character Client ID from your app in the Spotify Developer Dashboard.")
        }
        let new = Credentials(clientID: id)
        try save(new)
        credentials = new
        access = nil; userID = nil
    }

    public func connect(openBrowser: (URL) -> Bool) async throws {
        guard let credentials else { throw YouTubeAccountError("Enter your Spotify Client ID first.") }
        guard callback == nil else { throw YouTubeAccountError("Sign-in is already open in your browser.") }
        let verifier = try YouTubeAccount.random()
        let state = try YouTubeAccount.random()
        let callback = try OAuthCallback(state: state, provider: "Spotify")
        self.callback = callback
        defer { callback.cancel(); self.callback = nil }
        // Spotify accepts any loopback port in a PKCE request when the path matches a registered URI.
        let redirect = try await callback.start()
        var url = URLComponents(string: "https://accounts.spotify.com/authorize")!
        url.queryItems = [
            "client_id": credentials.clientID, "redirect_uri": redirect, "response_type": "code",
            "scope": "playlist-read-private playlist-read-collaborative", "state": state,
            "code_challenge": YouTubeAccount.base64(Data(SHA256.hash(data: Data(verifier.utf8)))),
            "code_challenge_method": "S256"
        ].map { URLQueryItem(name: $0.key, value: $0.value) }
        guard openBrowser(url.url!) else { throw YouTubeAccountError("Could not open your browser for Spotify sign-in.") }
        let code = try await callback.code()
        let response = try await exchange([
            "grant_type": "authorization_code", "code": code, "redirect_uri": redirect,
            "code_verifier": verifier, "client_id": credentials.clientID
        ])
        try Task.checkCancellation()
        guard let refresh = response["refresh_token"] as? String, !refresh.isEmpty else {
            throw YouTubeAccountError("Spotify did not grant ongoing access. Connect again.")
        }
        var updated = credentials
        updated.refreshToken = refresh
        try save(updated)
        self.credentials = updated
        userID = nil
        _ = try accept(response)
    }

    public func cancelSignIn() { callback?.cancel() }

    public func disconnect() throws {
        callback?.cancel()
        refreshTask?.cancel(); refreshTask = nil
        guard var updated = credentials else { return }
        updated.refreshToken = nil
        try save(updated)
        credentials = updated; access = nil; userID = nil
    }

    // MARK: Web API

    /// Spotify caps search at 10 results per request since February 2026.
    public func search(_ query: String) async throws -> [VideoSummary] {
        let json = try await get("search", query: ["q": query, "type": "track", "limit": "10"])
        let items = (json["tracks"] as? [String: Any])?["items"] as? [[String: Any]] ?? []
        return items.compactMap(Self.track)
    }

    /// Only playlists the user owns or collaborates on: Spotify withholds other playlists' items.
    public func playlists() async throws -> [YouTubePlaylist] {
        let me = try await currentUserID()
        return try await pages("me/playlists").compactMap { row in
            guard let id = row["id"] as? String, let name = row["name"] as? String else { return nil }
            let owner = row["owner"] as? [String: Any]
            guard owner?["id"] as? String == me || row["collaborative"] as? Bool == true else { return nil }
            let images = row["images"] as? [[String: Any]] ?? []
            let count = ((row["items"] ?? row["tracks"]) as? [String: Any])?["total"] as? Int ?? 0
            return YouTubePlaylist(id: Self.playlistPrefix + id, title: name, count: count,
                thumbnailURL: (images.first?["url"] as? String).flatMap(URL.init(string:)),
                description: row["description"] as? String, owner: "Spotify", privacy: nil)
        }
    }

    public func items(in playlistID: String) async throws -> [YouTubePlaylistItem] {
        let id = String(playlistID.dropFirst(Self.playlistPrefix.count))
        guard playlistID.hasPrefix(Self.playlistPrefix), !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            throw YouTubeAccountError("Invalid Spotify playlist.")
        }
        return try await pages("playlists/\(id)/items").enumerated().map { index, row in
            let raw = (row["item"] ?? row["track"]) as? [String: Any]
            let video = raw.flatMap(Self.track)
            return YouTubePlaylistItem(id: "\(playlistID)-\(index)", video: video,
                title: video?.title ?? raw?["name"] as? String ?? "Unavailable track",
                addedAt: (row["added_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) })
        }
    }

    static func track(_ json: [String: Any]) -> VideoSummary? {
        guard json["type"] as? String ?? "track" == "track", let uri = json["uri"] as? String,
              let name = json["name"] as? String else { return nil }
        let artists = (json["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        let images = (json["album"] as? [String: Any])?["images"] as? [[String: Any]] ?? []
        // Images come largest first; the middle (~300 px) one suits list rows.
        let image = (images.count > 1 ? images[1] : images.first)?["url"] as? String
        return try? VideoSummary(id: uri, title: name, creator: artists.joined(separator: ", "),
            durationSeconds: (json["duration_ms"] as? Double).map { $0 / 1000 },
            thumbnailURL: image.flatMap(URL.init(string:)))
    }

    private func currentUserID() async throws -> String {
        if let userID { return userID }
        guard let id = try await get("me", query: [:])["id"] as? String else {
            throw YouTubeAccountError("Spotify returned an incomplete profile. Refresh to try again.")
        }
        userID = id
        return id
    }

    private func pages(_ path: String) async throws -> [[String: Any]] {
        var rows: [[String: Any]] = []
        var next: URL? = Self.url(path, query: ["limit": "50"])
        while let url = next, rows.count < 10_000 {
            try Task.checkCancellation()
            guard url.host == "api.spotify.com" else { throw YouTubeAccountError("Spotify returned an unexpected page link.") }
            let json = try await request(url)
            rows += json["items"] as? [[String: Any]] ?? []
            next = (json["next"] as? String).flatMap(URL.init(string:))
        }
        return rows
    }

    private func get(_ path: String, query: [String: String]) async throws -> [String: Any] {
        try await request(Self.url(path, query: query))
    }

    private static func url(_ path: String, query: [String: String]) -> URL {
        var url = URLComponents(string: "https://api.spotify.com/v1/\(path)")!
        if !query.isEmpty { url.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        return url.url!
    }

    private func request(_ url: URL, retried: Bool = false) async throws -> [String: Any] {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 30
        request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        let (data, response) = try await send(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401, !retried { access = nil; return try await self.request(url, retried: true) }
        switch status {
        case 200..<300: return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        case 401: throw YouTubeAccountError("Your Spotify sign-in expired. Reconnect Spotify.")
        case 403: throw YouTubeAccountError("Spotify denied access. Your developer app needs a Premium owner, and your account must be listed under User Management.")
        case 404: throw YouTubeAccountError("This Spotify item is no longer available.")
        case 429: throw YouTubeAccountError("Spotify is rate-limiting requests. Wait a moment and try again.")
        default: throw YouTubeAccountError("Spotify could not complete the request (\(status)). Try again.")
        }
    }

    // MARK: Tokens

    public func accessToken() async throws -> String {
        if let access, access.expires.timeIntervalSinceNow > 60 { return access.token }
        if let refreshTask { return try await refreshTask.value }
        guard let credentials, let refresh = credentials.refreshToken else {
            throw YouTubeAccountError("Connect your Spotify account first.")
        }
        let task = Task { @MainActor in
            let response: [String: Any]
            do {
                response = try await self.exchange(["grant_type": "refresh_token", "refresh_token": refresh,
                                                    "client_id": credentials.clientID])
            } catch is InvalidGrant {
                try? self.disconnect()
                throw YouTubeAccountError("Your Spotify sign-in expired. Reconnect Spotify.")
            }
            try Task.checkCancellation()
            // Spotify may rotate the refresh token; keep the newest one.
            if let rotated = response["refresh_token"] as? String, !rotated.isEmpty, var updated = self.credentials {
                updated.refreshToken = rotated
                try? self.save(updated)
                self.credentials = updated
            }
            return try self.accept(response)
        }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    private func accept(_ response: [String: Any]) throws -> String {
        guard let token = response["access_token"] as? String, !token.isEmpty,
              let expires = response["expires_in"] as? Double, expires > 0 else {
            throw YouTubeAccountError("Spotify returned an incomplete sign-in response. Connect again.")
        }
        access = (token, Date().addingTimeInterval(expires))
        return token
    }

    private func exchange(_ fields: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"; request.timeoutInterval = 30
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        request.httpBody = fields.sorted { $0.key < $1.key }.map {
            "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: safe)!)"
        }.joined(separator: "&").data(using: .utf8)
        let (data, response) = try await send(request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if json?["error"] as? String == "invalid_grant" { throw InvalidGrant() }
        guard (response as? HTTPURLResponse)?.statusCode == 200, let json else {
            throw YouTubeAccountError("Spotify could not authorize Maro. Check the Client ID and that \(Self.redirectPath) is a registered Redirect URI.")
        }
        return json
    }

    private struct InvalidGrant: Error {}

    private var keychainQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: "personal-spotify"]
    }

    private func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let status = SecItemUpdate(keychainQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var query = keychainQuery
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let added = SecItemAdd(query as CFDictionary, nil)
            guard added == errSecSuccess else { throw YouTubeAccountError("Could not save the Spotify connection in Keychain (\(added)).") }
        } else if status != errSecSuccess {
            throw YouTubeAccountError("Could not update the Spotify connection in Keychain (\(status)).")
        }
    }
}
