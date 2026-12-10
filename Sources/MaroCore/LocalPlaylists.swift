import Foundation

/// Mixed playlists saved on this Mac: YouTube videos and Spotify tracks in one saved order.
/// ponytail: one small JSON file rewritten atomically on the main actor per edit; move to the
/// StateStore actor if playlists ever grow to thousands of entries.
@MainActor
public final class LocalPlaylists {
    public static let prefix = "maro-mix-"
    static let itemPrefix = "maro-item-"
    private struct Document: Codable { var playlists: [Playlist] = [] }
    private struct Playlist: Codable { var id: String; var title: String; var items: [Item] }
    private struct Item: Codable { var id: String; var video: VideoSummary; var addedAt: Date }
    private let file: URL
    private var document = Document()

    public init(file: URL) throws {
        self.file = file
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let data = try Data(contentsOf: file)
        guard data.count <= 8_388_608 else { throw StateError.oversizedDocument }
        document = try JSONDecoder().decode(Document.self, from: data)
        try document.playlists.forEach { try $0.items.forEach { try $0.video.validate() } }
    }

    public static func owns(_ id: String) -> Bool { id.hasPrefix(prefix) || id.hasPrefix(itemPrefix) }

    public func playlists() -> [YouTubePlaylist] {
        document.playlists.map { playlist in
            YouTubePlaylist(id: playlist.id, title: playlist.title, count: playlist.items.count,
                thumbnailURL: playlist.items.first?.video.thumbnailURL, owner: "Mix", privacy: "private")
        }
    }

    public func items(in playlistID: String) throws -> [YouTubePlaylistItem] {
        try playlist(playlistID).items.map {
            YouTubePlaylistItem(id: $0.id, video: $0.video, title: $0.video.title, addedAt: $0.addedAt)
        }
    }

    @discardableResult
    public func create(title: String) throws -> YouTubePlaylist {
        let playlist = Playlist(id: Self.prefix + Self.newID(), title: try Self.validTitle(title), items: [])
        document.playlists.insert(playlist, at: 0)
        try save()
        return YouTubePlaylist(id: playlist.id, title: playlist.title, count: 0, owner: "Mix", privacy: "private")
    }

    public func delete(_ playlistID: String) throws {
        _ = try index(playlistID)
        document.playlists.removeAll { $0.id == playlistID }
        try save()
    }

    public func rename(_ playlistID: String, title: String) throws {
        document.playlists[try index(playlistID)].title = try Self.validTitle(title)
        try save()
    }

    /// Same identity rule as YouTube playlists: a track appears once unless already duplicated.
    public func add(_ video: VideoSummary, to playlistID: String) throws {
        try video.validate()
        let index = try index(playlistID)
        guard !document.playlists[index].items.contains(where: { $0.video.id == video.id }) else {
            throw YouTubeAccountError("This video is already in this playlist.")
        }
        document.playlists[index].items.append(Item(id: Self.itemPrefix + Self.newID(), video: video, addedAt: Date()))
        try save()
    }

    public func remove(_ item: YouTubePlaylistItem) throws {
        guard let index = document.playlists.firstIndex(where: { $0.items.contains { $0.id == item.id } }) else {
            throw YouTubeAccountError("This entry is no longer in the playlist. Refresh to see its current contents.")
        }
        document.playlists[index].items.removeAll { $0.id == item.id }
        try save()
    }

    public func move(_ item: YouTubePlaylistItem, in playlistID: String, to position: Int) throws {
        let index = try index(playlistID)
        var items = document.playlists[index].items
        guard let old = items.firstIndex(where: { $0.id == item.id }), items.indices.contains(position) else {
            throw YouTubeWriteError(outcome: .rejected, message: "This entry moved or was removed. Refresh and try again.")
        }
        items.insert(items.remove(at: old), at: position)
        document.playlists[index].items = items
        try save()
    }

    private func playlist(_ id: String) throws -> Playlist { document.playlists[try index(id)] }

    private func index(_ id: String) throws -> Int {
        guard let index = document.playlists.firstIndex(where: { $0.id == id }) else {
            throw YouTubeAccountError("This playlist no longer exists. Refresh the list.")
        }
        return index
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(document).write(to: file, options: .atomic)
    }

    private static func newID() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }

    private static func validTitle(_ title: String) throws -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 150 else { throw YouTubeAccountError("Enter a playlist name of 1–150 characters.") }
        return title
    }
}

/// Sends each playlist operation to the backend that owns the playlist:
/// mixes on this Mac, YouTube playlists, or (read-only) Spotify playlists.
@MainActor
public final class PlaylistSources {
    public let youtube: YouTubePlaylists
    public let local: LocalPlaylists
    public var spotify: SpotifyAccount?

    public init(youtube: YouTubePlaylists, local: LocalPlaylists, spotify: SpotifyAccount? = nil) {
        self.youtube = youtube; self.local = local; self.spotify = spotify
    }

    static func isSpotify(_ id: String) -> Bool { id.hasPrefix(SpotifyAccount.playlistPrefix) }
    private static let readOnly = YouTubeAccountError("Spotify playlists are read-only in Maro. Add their tracks to a mix instead.")

    /// Mixes first, then YouTube, then the Spotify playlists you own.
    public func playlists() async throws -> [YouTubePlaylist] {
        var all = local.playlists() + (try await youtube.playlists())
        if let spotify, spotify.isConnected { all += try await spotify.playlists() }
        return all
    }

    public func items(in playlist: String) async throws -> [YouTubePlaylistItem] {
        if LocalPlaylists.owns(playlist) { return try local.items(in: playlist) }
        if Self.isSpotify(playlist) {
            guard let spotify else { throw YouTubeAccountError("Connect Spotify to open this playlist.") }
            return try await spotify.items(in: playlist)
        }
        return try await youtube.items(in: playlist)
    }

    @discardableResult
    public func create(title: String) async throws -> YouTubePlaylist { try await youtube.create(title: title) }
    @discardableResult
    public func createMix(title: String) throws -> YouTubePlaylist { try local.create(title: title) }

    public func delete(_ playlist: String) async throws {
        if LocalPlaylists.owns(playlist) { return try local.delete(playlist) }
        if Self.isSpotify(playlist) { throw Self.readOnly }
        try await youtube.delete(playlist)
    }

    public func rename(_ playlist: String, title: String) async throws {
        if LocalPlaylists.owns(playlist) { return try local.rename(playlist, title: title) }
        if Self.isSpotify(playlist) { throw Self.readOnly }
        try await youtube.rename(playlist, title: title)
    }

    public func add(_ video: VideoSummary, to playlist: String) async throws {
        if LocalPlaylists.owns(playlist) { return try local.add(video, to: playlist) }
        if Self.isSpotify(playlist) { throw Self.readOnly }
        guard !video.isSpotify else {
            throw YouTubeAccountError("YouTube playlists can't hold Spotify tracks. Add it to a mix instead.")
        }
        try await youtube.add(video, to: playlist)
    }

    public func remove(_ item: YouTubePlaylistItem) async throws {
        if LocalPlaylists.owns(item.id) { return try local.remove(item) }
        if Self.isSpotify(item.id) { throw Self.readOnly }
        try await youtube.remove(item)
    }

    public func move(_ item: YouTubePlaylistItem, in playlist: String, to position: Int) async throws {
        if LocalPlaylists.owns(playlist) { return try local.move(item, in: playlist, to: position) }
        if Self.isSpotify(playlist) { throw YouTubeWriteError(outcome: .rejected, message: Self.readOnly.message) }
        try await youtube.move(item, in: playlist, to: position)
    }
}
