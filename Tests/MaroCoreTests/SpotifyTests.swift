import Foundation
import Testing
@testable import MaroCore

private let track = "spotify:track:2JRo0gjbX4GrCqBYdRohoo"

@Test func spotifyTrackURIsAreValidVideoIdentities() throws {
    let video = try VideoSummary(id: track, title: "Song", creator: "Artist", durationSeconds: 210,
                                 thumbnailURL: URL(string: "https://i.scdn.co/image/abc"))
    #expect(video.isSpotify)
    #expect(try VideoSummary(id: "01234567890", title: "Video", creator: "").isSpotify == false)
    for bad in ["spotify:track:short", "spotify:track:2JRo0gjbX4GrCqBYdRoho!", "spotify:album:2JRo0gjbX4GrCqBYdRohoo",
                "spotify:track:2JRo0gjbX4GrCqBYdRohoo\"; do shell script \"x"] {
        #expect(throws: StateError.invalidVideo) { try VideoSummary(id: bad, title: "Bad", creator: "") }
    }
    // Commands carry Spotify identities like YouTube ones.
    _ = try CommandRequest(command: .select, videoID: track)
    #expect(ArtworkCache.allowedURL(URL(string: "https://i.scdn.co/image/abc")!))
}

@Test func spotifyDesktopStateParsing() {
    #expect(SpotifyDesktop.parseState("notrunning") == nil)
    #expect(SpotifyDesktop.parseState("stopped")?.trackURI == nil)
    let state = SpotifyDesktop.parseState("playing\n\(track)\n45250\n210000")
    #expect(state == SpotifyDesktop.State(playing: true, trackURI: track, positionSeconds: 45.25, durationSeconds: 210))
    #expect(SpotifyDesktop.parseState("paused\n\(track)\n0\n0")?.durationSeconds == nil)
}

private actor SpotifyRequests {
    var paths: [String] = []
    func respond(_ request: URLRequest) -> (Data, URLResponse) {
        let url = request.url!
        paths.append(url.path + (url.query.map { "?" + $0 } ?? ""))
        let body: String
        switch url.path {
        case "/v1/search":
            body = #"{"tracks":{"items":[{"type":"track","uri":"\#(track)","name":"Song","duration_ms":210000,"artists":[{"name":"A"},{"name":"B"}],"album":{"images":[{"url":"https://i.scdn.co/image/large"},{"url":"https://i.scdn.co/image/medium"}]}},{"type":"track","uri":"spotify:local:x","name":"Local file"}]}}"#
        case "/v1/me":
            body = #"{"id":"me"}"#
        case "/v1/me/playlists":
            body = #"{"items":[{"id":"Mine1","name":"Mine","owner":{"id":"me"},"items":{"total":2}},{"id":"Theirs","name":"Theirs","owner":{"id":"other"}}],"next":null}"#
        default:
            body = url.query?.contains("offset") == true
                ? #"{"items":[{"added_at":"2026-01-02T03:04:05Z","item":{"type":"track","uri":"\#(track)","name":"Song"}}],"next":null}"#
                : #"{"items":[{"item":{"type":"episode","uri":"spotify:episode:x","name":"Podcast"}}],"next":"https://api.spotify.com/v1/playlists/Mine1/items?offset=50"}"#
        }
        return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@Test @MainActor func spotifySearchAndOwnPlaylistsMapToSharedModels() async throws {
    let requests = SpotifyRequests()
    let account = SpotifyAccount(accessToken: "fixture", send: { await requests.respond($0) })

    let results = try await account.search("song")
    #expect(results.map(\.id) == [track])  // local files cannot play through Spotify URIs
    #expect(results.first?.creator == "A, B")
    #expect(results.first?.durationSeconds == 210)
    #expect(results.first?.thumbnailURL?.absoluteString == "https://i.scdn.co/image/medium")

    let playlists = try await account.playlists()
    #expect(playlists.map(\.id) == ["spotify-Mine1"])  // Spotify withholds items of playlists you don't own
    #expect(playlists.first?.count == 2)

    let items = try await account.items(in: "spotify-Mine1")
    #expect(items.map(\.video?.id) == [nil, track])  // episodes are kept but unplayable; paging follows `next`
    #expect(items.last?.addedAt != nil)
    #expect(await requests.paths.contains("/v1/search?limit=10&q=song&type=track"))
}

@Test @MainActor func mixesHoldBothSourcesInSavedOrder() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("mixes-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    let store = try LocalPlaylists(file: file)
    let mix = try store.create(title: "  Evening  ")
    #expect(mix.title == "Evening" && LocalPlaylists.owns(mix.id))
    let youtube = try VideoSummary(id: "01234567890", title: "Video", creator: "Channel")
    let spotify = try VideoSummary(id: track, title: "Song", creator: "Artist")
    try store.add(youtube, to: mix.id)
    try store.add(spotify, to: mix.id)
    #expect(throws: YouTubeAccountError.self) { try store.add(spotify, to: mix.id) }

    var items = try store.items(in: mix.id)
    try store.move(items[1], in: mix.id, to: 0)
    // Edits persist: a fresh store reads the same order.
    let reopened = try LocalPlaylists(file: file)
    items = try reopened.items(in: mix.id)
    #expect(items.map(\.video?.id) == [track, "01234567890"])
    #expect(items.allSatisfy { LocalPlaylists.owns($0.id) && $0.resourceVideoID == $0.video?.id })

    try reopened.remove(items[0])
    try reopened.rename(mix.id, title: "Night")
    #expect(reopened.playlists().map(\.title) == ["Night"])
    #expect(try reopened.items(in: mix.id).count == 1)
    try reopened.delete(mix.id)
    #expect(reopened.playlists().isEmpty)
}

@Test @MainActor func playlistSourcesKeepSpotifyTracksOutOfYouTubePlaylists() async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("mixes-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    let youtube = YouTubePlaylists(token: { "fixture" }, send: { request in
        Issue.record("YouTube must not be called: \(request.url!)")
        return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!)
    })
    let sources = PlaylistSources(youtube: youtube, local: try LocalPlaylists(file: file))
    let spotify = try VideoSummary(id: track, title: "Song", creator: "Artist")
    await #expect(throws: YouTubeAccountError.self) { try await sources.add(spotify, to: "PLyoutube") }
    await #expect(throws: YouTubeAccountError.self) { try await sources.add(spotify, to: "spotify-Mine1") }
    let mix = try sources.createMix(title: "Mix")
    try await sources.add(spotify, to: mix.id)
    #expect(try await sources.items(in: mix.id).first?.video == spotify)
}
