import AppKit
import Testing
@testable import MaroCore
@testable import MaroApp

@Test @MainActor func playlistDialogsKeepSafeDefaultsAndEditableNames() {
    let deletion = PlaylistDialogs.deletion(title: "Quiet afternoons")
    #expect(deletion.messageText == "Do you really want to remove the playlist?")
    #expect(deletion.buttons.map(\.title) == ["Cancel", "Remove playlist"])
    #expect(deletion.buttons[0].keyEquivalent == "\r")
    #expect(deletion.buttons[1].keyEquivalent.isEmpty)
    #expect(deletion.window.initialFirstResponder === deletion.buttons[0])
    #expect(deletion.alertStyle == .warning)
    #expect(deletion.informativeText.contains("permanently deleted from YouTube"))
    #expect(deletion.informativeText.contains("Quiet afternoons"))
    for value in ["", "An existing playlist"] {
        let (alert, field) = PlaylistDialogs.name(title: "Playlist name", value: value)
        #expect(alert.buttons.map(\.title) == ["Save", "Cancel"])
        #expect(field.stringValue == value)
        #expect(field.isEditable && field.isSelectable)
        #expect(field.accessibilityLabel() == "Playlist name")
        #expect(alert.window.initialFirstResponder === field)
        #expect(alert.window.appearance?.name == .darkAqua)
    }
}

@Test @MainActor func spotifySetupGuideStartsAtCreatingTheApp() throws {
    let controller = try MaroController(loaded: StateLoadResult(document: StateDocument(), preservedFile: nil, warning: nil),
        store: StateStore(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
        engine: PlaybackEngine(), search: { _ in [] }, prepare: { _, _ in throw CancellationError() })
    let library = PlaylistLibrary(controller: controller, api: YouTubePlaylists(token: { "fixture" }))
    #expect(library.spotifySetupStep == nil)
    library.connectSpotify()
    #expect(library.spotifySetupStep == 0)  // no Client ID yet: start by creating the app
    #expect(SpotifySetupSheet.titles.count == 3)
    #expect(SpotifyAccount.redirectPath == "http://127.0.0.1:8000/oauth/callback")
}

@Test func editingShortcutsMapToTextActions() {
    func action(_ key: String, _ flags: NSEvent.ModifierFlags = .command) -> String? {
        MaroApp.editingAction(characters: key, modifiers: flags).map(NSStringFromSelector)
    }
    #expect(["x", "c", "v", "a", "z"].map { action($0) } == ["cut:", "copy:", "paste:", "selectAll:", "undo:"])
    #expect(action("z", [.command, .shift]) == "redo:")
    #expect(action("V", [.command, .capsLock]) == "paste:")
    #expect(action("v", []) == nil)  // plain typing stays with the field
    #expect(action("v", [.command, .option]) == nil)
    #expect(action("k") == nil)
}
