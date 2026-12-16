import AppKit
import Foundation

public enum SpotifyFailure: Error, Equatable, Sendable {
    case notInstalled
    case notResponding
    case notAuthorized
    case command(Int)

    public var message: String {
        switch self {
        case .notInstalled: return "Spotify tracks need the Spotify app. Install it from spotify.com, sign in, then try again."
        case .notResponding: return "The Spotify app did not respond. Open Spotify, make sure you're signed in, then try again."
        case .notAuthorized: return "Maro isn't allowed to control Spotify. Allow it in System Settings → Privacy & Security → Automation."
        case .command: return "Spotify could not play this track. Try again or choose another track."
        }
    }
}

/// Drives the installed Spotify.app through AppleScript: Spotify streams the audio,
/// Maro only sends transport commands and reads the player state.
/// ponytail: NSAppleScript runs on the main actor (it is not thread-safe); each call is a
/// few ms and capped by `with timeout`. Move to raw Apple Events off-main if it ever shows in profiles.
@MainActor
public final class SpotifyDesktop {
    public struct State: Equatable, Sendable {
        public var playing: Bool
        public var trackURI: String?
        public var positionSeconds: Double
        public var durationSeconds: Double?
    }

    static let bundleID = "com.spotify.client"
    private lazy var stateScript: NSAppleScript? = {
        let script = NSAppleScript(source: """
        if application "Spotify" is not running then return "notrunning"
        tell application "Spotify"
            with timeout of 3 seconds
                set s to player state as string
                if s is "stopped" then return "stopped"
                return s & linefeed & (id of current track) & linefeed & ((player position * 1000) as integer) & linefeed & (duration of current track)
            end timeout
        end tell
        """)
        script?.compileAndReturnError(nil)
        return script
    }()

    public init() {}

    public var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty }

    /// Launches Spotify hidden when needed and waits until it answers.
    public func ensureRunning() async throws {
        if !isRunning {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else {
                throw SpotifyFailure.notInstalled
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            configuration.hides = true
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            keepHidden()
        }
        for _ in 0..<40 {
            try Task.checkCancellation()
            do { if try state() != nil { return } }
            catch SpotifyFailure.notAuthorized { throw SpotifyFailure.notAuthorized }
            catch {}
            try await Task.sleep(for: .milliseconds(250))
        }
        throw SpotifyFailure.notResponding
    }

    /// Spotify shows and activates its window once it has loaded, ignoring the hidden launch,
    /// so a copy Maro started is sent back to the background for its first seconds.
    private func keepHidden() {
        Task { @MainActor in
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(250))
                for app in NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID) where !app.isHidden {
                    app.hide()
                }
            }
        }
    }

    /// nil when Spotify is not running.
    public func state() throws -> State? {
        guard let script = stateScript else { throw SpotifyFailure.notResponding }
        let text = try run(script)
        return Self.parseState(text)
    }

    nonisolated static func parseState(_ text: String) -> State? {
        if text == "notrunning" { return nil }
        if text == "stopped" { return State(playing: false, trackURI: nil, positionSeconds: 0, durationSeconds: nil) }
        let fields = text.components(separatedBy: "\n")
        guard fields.count == 4 else { return nil }
        let duration = Double(fields[3]).map { $0 / 1000 }
        return State(playing: fields[0] == "playing", trackURI: fields[1],
                     positionSeconds: max(0, (Double(fields[2]) ?? 0) / 1000),
                     durationSeconds: duration.flatMap { $0 > 0 ? $0 : nil })
    }

    /// `uri` must already be a validated `spotify:track:<base62>` identity.
    public func play(_ uri: String) throws {
        guard uri.hasPrefix(VideoSummary.spotifyPrefix), uri.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ":") }) else {
            throw SpotifyFailure.command(0)
        }
        try command("play track \"\(uri)\"")
    }
    public func pause() throws { try command("pause") }
    public func resume() throws { try command("play") }
    public func seek(to seconds: Double) throws {
        guard seconds.isFinite, seconds >= 0 else { return }
        try command("set player position to \(String(format: "%.3f", seconds))")
    }
    public func setVolume(_ volume: Double) throws {
        guard volume.isFinite else { return }
        try command("set sound volume to \(Int((min(1, max(0, volume)) * 100).rounded()))")
    }

    private func command(_ body: String) throws {
        guard let script = NSAppleScript(source: """
        tell application "Spotify"
            with timeout of 3 seconds
                \(body)
            end timeout
        end tell
        """) else { throw SpotifyFailure.command(0) }
        _ = try run(script)
    }

    private func run(_ script: NSAppleScript) throws -> String {
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            // -1743: the user denied (or has not yet granted) Automation permission.
            if code == -1743 { throw SpotifyFailure.notAuthorized }
            if code == -600 || code == -609 || code == -1712 { throw SpotifyFailure.notResponding }
            throw SpotifyFailure.command(code)
        }
        return result.stringValue ?? ""
    }
}
