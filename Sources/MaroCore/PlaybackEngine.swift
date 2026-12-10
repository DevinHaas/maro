import AVFoundation
import Foundation

public enum PlaybackFailure: Error, Equatable, Sendable {
    case noLoadedVideo
    case invalidPosition
    case preparationTimedOut
    case itemFailed
    case seekFailed
    case superseded
    case alreadyCommitted
}

@MainActor
public final class PreparedPlayback {
    public let video: VideoSummary
    private var player: AVPlayer?
    /// Spotify cannot preload; a Spotify preparation is only a start position for Spotify.app.
    private var spotifyPosition: Double?

    fileprivate init(video: VideoSummary, player: AVPlayer) {
        self.video = video
        self.player = player
    }

    fileprivate init(video: VideoSummary, spotifyPosition: Double) {
        self.video = video
        self.spotifyPosition = spotifyPosition
    }

    var isReady: Bool { spotifyPosition != nil || player?.currentItem?.status == .readyToPlay }
    fileprivate var isSpotify: Bool { spotifyPosition != nil }

    fileprivate func consume() throws -> AVPlayer {
        guard let player else { throw PlaybackFailure.alreadyCommitted }
        self.player = nil
        return player
    }

    fileprivate func consumeSpotify() throws -> Double {
        guard let spotifyPosition else { throw PlaybackFailure.alreadyCommitted }
        self.spotifyPosition = nil
        return spotifyPosition
    }
}

/// Owns one audible player. Preparation uses a muted player to establish readiness;
/// commit hands over the whole player because AVPlayerItems cannot safely migrate.
@MainActor
public final class PlaybackEngine {
    private var player = AVPlayer()
    private var transportGeneration = 0
    private var playbackRequested = false
    private var seekGeneration = 0
    private var canReuseItem = true
    private var observation: PlaybackObservation?
    public private(set) var playbackID: UUID?
    public var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    public private(set) var loadedVideo: VideoSummary?
    private let spotifyApp: SpotifyDesktop
    /// Non-nil while Spotify.app, not the AVPlayer, is the audible output.
    private var spotify: SpotifyPlayback?

    private struct SpotifyPlayback {
        var uri: String
        var started = false
        var startedAt = ProcessInfo.processInfo.systemUptime
        var seenTrack = false
        var reportedPlaying = false
        var pendingSeek: Double?
        var position: Double
        var anchor = ProcessInfo.processInfo.systemUptime
        var playing = false
        var duration: Double?
        var poll: Task<Void, Never>?
    }

    public init(spotify: SpotifyDesktop = SpotifyDesktop()) { spotifyApp = spotify }

    public var positionSeconds: Double {
        if let spotify {
            let elapsed = spotify.playing ? ProcessInfo.processInfo.systemUptime - spotify.anchor : 0
            return min(spotify.position + elapsed, spotify.duration ?? .infinity)
        }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(0, seconds) : 0
    }
    public var isPlaying: Bool { spotify?.playing ?? (player.rate != 0) }
    /// Player gain only; never changes the system output volume. Spotify.app follows it.
    public var volume: Double {
        get { Double(player.volume) }
        set {
            guard newValue.isFinite else { return }
            player.volume = Float(min(1, max(0, newValue)))
            if spotify?.started == true { try? spotifyApp.setVolume(volume) }
        }
    }
    var isMuted: Bool { player.isMuted }
    public var hasItem: Bool { spotify != nil || player.currentItem != nil }
    public var hasReadyItem: Bool { spotify != nil || canReuseItem && player.currentItem?.status == .readyToPlay }

    public var timeline: PlaybackTimeline? {
        if let spotify {
            guard let duration = spotify.duration ?? loadedVideo?.durationSeconds else { return nil }
            return PlaybackTimeline(duration: duration, ranges: [0...duration])
        }
        guard hasReadyItem, let item = player.currentItem else { return nil }
        let ranges = item.seekableTimeRanges.compactMap { value -> ClosedRange<Double>? in
            let range = value.timeRangeValue
            let start = range.start.seconds, end = range.end.seconds
            guard start.isFinite, end.isFinite, start < end else { return nil }
            return start...end
        }
        return PlaybackTimeline(duration: item.duration.seconds, ranges: ranges)
    }

    /// Reuse the current player for an explicit reselection. The controller applies
    /// the latest play/pause intent after the seek, just as it does after preparation.
    func seekLoaded(to seconds: Double, invalidateOnFailure: Bool = true,
                    deadline: ContinuousClock.Instant = .now.advanced(by: .seconds(10))) async throws {
        guard seconds.isFinite, seconds >= 0 else { throw PlaybackFailure.invalidPosition }
        if spotify != nil { try seekSpotify(to: seconds); return }
        guard let item = player.currentItem, item.status == .readyToPlay else { throw PlaybackFailure.itemFailed }
        guard seconds.isFinite, seconds >= 0 else { throw PlaybackFailure.invalidPosition }
        do {
            try await seek(item, seconds: seconds, deadline: deadline)
        } catch {
            if invalidateOnFailure, !(error is CancellationError), error as? PlaybackFailure != .superseded,
               player.currentItem === item { canReuseItem = false }
            throw error
        }
        try Task.checkCancellation()
        guard player.currentItem === item else { throw PlaybackFailure.superseded }
    }

    /// Spotify.app streams Spotify tracks itself; preparation only makes sure it is running.
    public func prepareSpotify(_ video: VideoSummary, positionSeconds: Double = 0) async throws -> PreparedPlayback {
        try video.validate()
        guard video.isSpotify else { throw PlaybackFailure.itemFailed }
        guard positionSeconds.isFinite, positionSeconds >= 0 else { throw PlaybackFailure.invalidPosition }
        try await spotifyApp.ensureRunning()
        try Task.checkCancellation()
        return PreparedPlayback(video: video, spotifyPosition: positionSeconds)
    }

    public func prepare(_ audio: ResolvedAudio, positionSeconds: Double = 0) async throws -> PreparedPlayback {
        try await prepare(audio, positionSeconds: positionSeconds,
            loadAsset: { try await AudioAssetLoader.prepare($0, timeout: $1) })
    }

    // Two bounded attempts prevent a stalled preferred stream from withholding an
    // otherwise ready fallback. Give the preferred stream the first second.
    func prepare(_ audio: ResolvedAudio, positionSeconds: Double,
                 loadAsset: @escaping @Sendable (AudioCandidate, Duration) async throws -> AVURLAsset) async throws -> PreparedPlayback {
        guard positionSeconds.isFinite, positionSeconds >= 0 else { throw PlaybackFailure.invalidPosition }
        let deadline = ContinuousClock().now.advanced(by: .seconds(30))
        return try await withThrowingTaskGroup(of: PreparedPlayback.self) { group in
            defer { group.cancelAll() }
            var nextIndex = 0
            for index in 0..<min(2, audio.candidates.count) {
                let candidate = audio.candidates[index]
                group.addTask {
                    if index == 1 { try await Task.sleep(for: .seconds(1)) }
                    return try await self.prepareCandidate(candidate, video: audio.video,
                        position: positionSeconds, deadline: deadline, loadAsset: loadAsset)
                }
                nextIndex += 1
            }
            var lastFailure: any Error = SourceFailure.noCompatibleAudio
            while let result = await group.nextResult() {
                try Task.checkCancellation()
                switch result {
                case .success(let prepared): return prepared
                case .failure(let failure):
                    lastFailure = failure
                    if nextIndex < audio.candidates.count {
                        let candidate = audio.candidates[nextIndex]
                        nextIndex += 1
                        group.addTask {
                            try await self.prepareCandidate(candidate, video: audio.video,
                                position: positionSeconds, deadline: deadline, loadAsset: loadAsset)
                        }
                    }
                }
            }
            throw lastFailure
        }
    }

    private func prepareCandidate(_ candidate: AudioCandidate, video: VideoSummary, position: Double,
                                  deadline: ContinuousClock.Instant,
                                  loadAsset: @Sendable (AudioCandidate, Duration) async throws -> AVURLAsset) async throws -> PreparedPlayback {
        try Task.checkCancellation()
        let remaining = ContinuousClock().now.duration(to: deadline)
        guard remaining > .zero else { throw PlaybackFailure.preparationTimedOut }
        let asset = try await loadAsset(candidate, min(.seconds(15), remaining))
        return try await prepareAsset(asset, video: video, positionSeconds: position, deadline: deadline)
    }

    func prepareAsset(_ asset: AVURLAsset, video: VideoSummary, positionSeconds: Double = 0,
                      deadline: ContinuousClock.Instant = ContinuousClock().now.advanced(by: .seconds(10))) async throws -> PreparedPlayback {
        try video.validate()
        guard positionSeconds.isFinite, positionSeconds >= 0 else { throw PlaybackFailure.invalidPosition }
        try Task.checkCancellation()
        guard ContinuousClock().now < deadline else { throw PlaybackFailure.preparationTimedOut }
        let item = AVPlayerItem(asset: asset)
        // A short native forward buffer starts long HLS recordings progressively.
        // This is a preference, not a hard memory cap; AVFoundation owns eviction.
        item.preferredForwardBufferDuration = 30
        let stagingPlayer = AVPlayer(playerItem: item)
        stagingPlayer.isMuted = true
        let clock = ContinuousClock()
        while item.status == .unknown {
            guard clock.now < deadline else { throw PlaybackFailure.preparationTimedOut }
            try await Task.sleep(for: .milliseconds(25))
        }
        try Task.checkCancellation()
        guard item.status == .readyToPlay else { throw PlaybackFailure.itemFailed }
        if positionSeconds > 0 {
            let duration = item.duration.seconds
            let position = duration.isFinite ? min(positionSeconds, max(0, duration)) : positionSeconds
            try await seek(item, seconds: position, deadline: deadline)
        }
        try Task.checkCancellation()
        return PreparedPlayback(video: video, player: stagingPlayer)
    }

    /// The controller checks its operation identity immediately before this call.
    public func commit(_ prepared: PreparedPlayback, autoplay: Bool) throws {
        if prepared.isSpotify { try commitSpotify(prepared, autoplay: autoplay); return }
        let replacement = try prepared.consume()
        guard replacement.currentItem?.status == .readyToPlay else { throw PlaybackFailure.itemFailed }
        replacement.volume = player.volume
        leaveSpotify()
        transportGeneration += 1
        observation = nil
        let id = UUID()
        playbackID = id
        player.pause()
        player.replaceCurrentItem(with: nil)
        player = replacement
        canReuseItem = true
        playbackRequested = autoplay
        player.isMuted = !autoplay
        loadedVideo = prepared.video
        if let item = player.currentItem {
            observation = PlaybackObservation(player: player, item: item) { [weak self] event in
                Task { @MainActor in self?.receive(event, playbackID: id) }
            }
        }
        if autoplay { player.play() } else { player.pause() }
    }

    public func pause() {
        transportGeneration += 1
        playbackRequested = false
        if spotify != nil {
            if spotify?.started == true { try? spotifyApp.pause() }
            anchorSpotify()
            spotify?.playing = false
            spotify?.reportedPlaying = false
        }
        // Request silence immediately. AVPlayer can publish delayed rate/mute
        // values after pause; observers reconcile them with this latest intent.
        player.isMuted = true
        player.pause()
    }

    public func resume() throws {
        if spotify != nil {
            transportGeneration += 1
            playbackRequested = true
            try startOrResumeSpotify()
            return
        }
        guard player.currentItem != nil else { throw PlaybackFailure.noLoadedVideo }
        guard player.currentItem?.status != .failed else { throw PlaybackFailure.itemFailed }
        transportGeneration += 1
        playbackRequested = true
        player.isMuted = false
        player.play()
    }

    public func replay() async throws {
        try Task.checkCancellation()
        if spotify != nil {
            transportGeneration += 1
            try seekSpotify(to: 0)
            playbackRequested = true
            try startOrResumeSpotify()
            return
        }
        guard let item = player.currentItem else { throw PlaybackFailure.noLoadedVideo }
        transportGeneration += 1
        let generation = transportGeneration
        do {
            try await seek(item, seconds: 0, deadline: ContinuousClock().now.advanced(by: .seconds(10)))
        } catch {
            guard player.currentItem === item, transportGeneration == generation else { throw PlaybackFailure.superseded }
            throw error
        }
        try Task.checkCancellation()
        guard player.currentItem === item, transportGeneration == generation else { throw PlaybackFailure.superseded }
        playbackRequested = true
        player.isMuted = false
        player.play()
    }

    public func stop() {
        transportGeneration += 1
        playbackRequested = false
        leaveSpotify()
        playbackID = nil
        observation = nil
        player.isMuted = true
        player.pause()
        player.replaceCurrentItem(with: nil)
        loadedVideo = nil
    }

    func receive(_ event: PlaybackEvent, playbackID: UUID) {
        guard self.playbackID == playbackID else { return }
        if event == .rateChanged {
            if !playbackRequested {
                if !player.isMuted { player.isMuted = true }
                if player.rate != 0 { player.pause() }
            }
            return
        }
        // Ignore an end callback queued before a seek/replay on the same item.
        if event == .ended, let duration = player.currentItem?.duration.seconds,
           duration.isFinite, positionSeconds + 0.05 < duration { return }
        if event == .started, player.timeControlStatus != .playing { return }
        if case .position(let seconds) = event {
            guard seconds.isFinite, seconds >= 0 else { return }
            // A queued pre-seek sample must not roll the controller's position back.
            onEvent?(.position(positionSeconds))
            return
        }
        onEvent?(event)
    }

    private func seek(_ item: AVPlayerItem, seconds: Double, deadline: ContinuousClock.Instant) async throws {
        seekGeneration += 1
        let generation = seekGeneration
        let completion = SeekCompletion()
        item.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                  toleranceBefore: .zero, toleranceAfter: .zero) { success in
            Task { @MainActor in completion.success = success }
        }
        defer {
            // An older completion must not cancel a newer seek on the same item.
            if seekGeneration == generation { item.cancelPendingSeeks() }
        }
        while completion.success == nil {
            guard seekGeneration == generation else { throw PlaybackFailure.superseded }
            guard ContinuousClock().now < deadline else { throw PlaybackFailure.preparationTimedOut }
            try await Task.sleep(for: .milliseconds(25))
        }
        guard seekGeneration == generation else { throw PlaybackFailure.superseded }
        guard completion.success == true else { throw PlaybackFailure.seekFailed }
    }

    // MARK: Spotify.app output

    private func commitSpotify(_ prepared: PreparedPlayback, autoplay: Bool) throws {
        let position = try prepared.consumeSpotify()
        leaveSpotify()
        transportGeneration += 1
        observation = nil
        let id = UUID()
        playbackID = id
        player.isMuted = true
        player.pause()
        player.replaceCurrentItem(with: nil)
        canReuseItem = true
        playbackRequested = autoplay
        loadedVideo = prepared.video
        spotify = SpotifyPlayback(uri: prepared.video.id, pendingSeek: position > 0 ? position : nil,
                                  position: position, duration: prepared.video.durationSeconds)
        if autoplay {
            do { try startOrResumeSpotify() }
            catch { spotify = nil; loadedVideo = nil; playbackID = nil; throw error }
        }
        spotify?.poll = Task { [weak self] in await self?.pollSpotify(playbackID: id) }
    }

    private func startOrResumeSpotify() throws {
        guard var current = spotify else { throw PlaybackFailure.noLoadedVideo }
        if current.started, current.seenTrack {
            try spotifyApp.resume()
        } else {
            try spotifyApp.play(current.uri)
            current.started = true
            current.seenTrack = false
            current.startedAt = ProcessInfo.processInfo.systemUptime
            if current.pendingSeek == nil, current.position > 0 { current.pendingSeek = current.position }
            try? spotifyApp.setVolume(volume)
        }
        spotify = current
    }

    private func seekSpotify(to seconds: Double) throws {
        guard spotify != nil else { throw PlaybackFailure.noLoadedVideo }
        let target = min(seconds, spotify?.duration ?? seconds)
        if spotify?.seenTrack == true { try spotifyApp.seek(to: target) }
        else { spotify?.pendingSeek = target }
        spotify?.position = target
        spotify?.anchor = ProcessInfo.processInfo.systemUptime
    }

    /// Freezes the interpolated position, e.g. before pausing.
    private func anchorSpotify() {
        guard spotify != nil else { return }
        let position = positionSeconds
        spotify?.position = position
        spotify?.anchor = ProcessInfo.processInfo.systemUptime
    }

    /// Hands audio back to the AVPlayer: silence Spotify without touching its own queue.
    private func leaveSpotify() {
        guard let current = spotify else { return }
        current.poll?.cancel()
        if current.started { try? spotifyApp.pause() }
        spotify = nil
    }

    /// ponytail: polling, 100 ms near a track's end and 500 ms otherwise. Spotify may start its
    /// next track for up to ~100 ms before Maro pauses it; there is no gapless handoff.
    private func pollSpotify(playbackID id: UUID) async {
        var failures = 0
        // Keeps running after an end or interruption so a later replay/resume is observed too.
        while !Task.isCancelled, playbackID == id, spotify != nil {
            if spotify?.started == true {
                var state: SpotifyDesktop.State?
                var answered = true
                do { state = try spotifyApp.state(); failures = 0 }
                catch { failures += 1; answered = failures > 3 }
                if answered, playbackID == id {
                    for event in observeSpotify(state) {
                        guard playbackID == id else { return }
                        onEvent?(event)
                    }
                }
            }
            let remaining = (spotify?.duration ?? .infinity) - positionSeconds
            try? await Task.sleep(for: .milliseconds(remaining < 2.5 ? 100 : 500))
        }
    }

    /// Folds one Spotify.app sample into the engine and returns the event it implies.
    private func observeSpotify(_ state: SpotifyDesktop.State?) -> [PlaybackEvent] {
        guard var current = spotify else { return [] }
        let now = ProcessInfo.processInfo.systemUptime
        defer { spotify = current }
        guard let state, state.trackURI == current.uri else {
            if current.seenTrack {
                if let duration = current.duration, current.position >= duration - 3 { return [finishSpotify(&current)] }
                // Someone picked another track in Spotify, or Spotify quit: stop driving it.
                current.started = false; current.playing = false; current.reportedPlaying = false
                playbackRequested = false
                return [.interrupted]
            }
            if now - current.startedAt > 8 {
                // Spotify never played the requested track (unavailable in this region, or not responding).
                current.started = false
                return [.failed(domain: "Spotify", code: 0)]
            }
            return []
        }
        current.duration = state.durationSeconds ?? current.duration
        if !current.seenTrack {
            current.seenTrack = true
            if let target = current.pendingSeek {
                try? spotifyApp.seek(to: target)
                current.pendingSeek = nil
                current.anchor = now
                current.playing = state.playing
                return []  // This sample predates the seek.
            }
        }
        let previous = current.position + (current.playing ? now - current.anchor : 0)
        if let duration = current.duration, previous >= duration - 3,
           state.positionSeconds + 5 < previous   // Spotify repeated or moved on with the same track
            || !state.playing && playbackRequested && (state.positionSeconds + 1 < previous || state.positionSeconds >= duration - 1.5) {
            return [finishSpotify(&current)]
        }
        current.position = state.positionSeconds
        current.anchor = now
        current.playing = state.playing
        if state.playing && !playbackRequested { try? spotifyApp.pause(); current.playing = false }
        let started = current.playing && !current.reportedPlaying
        current.reportedPlaying = current.playing
        let position = PlaybackEvent.position(min(current.position, current.duration ?? .infinity))
        return started ? [.started, position] : [position]
    }

    private func finishSpotify(_ current: inout SpotifyPlayback) -> PlaybackEvent {
        try? spotifyApp.pause()
        current.playing = false; current.reportedPlaying = false
        // A replay must start the track again; Spotify may already sit on its next one.
        current.started = false; current.seenTrack = false
        current.position = current.duration ?? current.position
        current.anchor = ProcessInfo.processInfo.systemUptime
        return .ended
    }
}

@MainActor private final class SeekCompletion { var success: Bool? }
