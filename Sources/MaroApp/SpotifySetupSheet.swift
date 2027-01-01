import AppKit
import MaroCore
import SwiftUI

/// Walks through creating a Spotify developer app: create it, add the Redirect URI, paste the Client ID.
struct SpotifySetupSheet: View {
    @ObservedObject var library: PlaylistLibrary
    @State private var clientID = ""
    @State private var copied = false
    @State private var error: String?
    @FocusState private var clientIDFocused: Bool
    static let dashboard = URL(string: "https://developer.spotify.com/dashboard")!
    static let titles = ["Create a Spotify app", "Add the Redirect URI", "Paste the Client ID"]
    private var step: Int { min(max(library.spotifySetupStep ?? 0, 0), Self.titles.count - 1) }
    private var isLast: Bool { step == Self.titles.count - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Connect Spotify · Step \(step + 1) of \(Self.titles.count)")
                    .font(.system(size: 12)).foregroundStyle(AppDesign.muted)
                HStack(spacing: 6) {
                    ForEach(Self.titles.indices, id: \.self) { index in
                        Capsule().fill(index <= step ? AppDesign.Accent.primary : AppDesign.Border.decorative).frame(height: 4)
                    }
                }.accessibilityHidden(true)
                Text(Self.titles[step]).font(.system(size: 20, weight: .bold))
            }
            Group {
                switch step {
                case 0: createApp
                case 1: redirectURI
                default: pasteClientID
                }
            }.font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            if let error {
                Text(error).font(.system(size: 12)).foregroundStyle(AppDesign.Status.error).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Cancel") { library.spotifySetupStep = nil }.keyboardShortcut(.cancelAction)
                    .vimTarget { library.spotifySetupStep = nil }
                Spacer()
                if step > 0 {
                    Button("Back") { go(to: step - 1) }.vimTarget { go(to: step - 1) }
                }
                Button(isLast ? "Connect" : "Next") { advance() }
                    .buttonStyle(.borderedProminent).foregroundStyle(AppDesign.Text.onAccent)
                    .keyboardShortcut(.defaultAction).disabled(isLast && clientID.isEmpty)
                    .vimTarget(enabled: !isLast || !clientID.isEmpty) { advance() }
            }
        }.foregroundStyle(AppDesign.Text.primary).padding(24).frame(width: 460)
            .background(AppDesign.Surface.raised).tidalBorder(cornerRadius: 0).preferredColorScheme(.dark).tint(AppDesign.Accent.primary)
            .onAppear { clientIDFocused = isLast }
    }

    private var createApp: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spotify asks every Maro user for their own free developer app. The Spotify account that owns it needs Premium.")
                .foregroundStyle(AppDesign.muted)
            Text("1. Open the Spotify Developer Dashboard and sign in.\n2. Choose **Create app**.\n3. Enter any name and description, for example “Maro”.\n\nKeep the form open and come back here.")
            Button { NSWorkspace.shared.open(Self.dashboard) } label: {
                Label("Open Spotify Developer Dashboard", systemImage: "arrow.up.right.square")
            }.vimTarget { NSWorkspace.shared.open(Self.dashboard) }
        }
    }

    private var redirectURI: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("1. Copy this address and paste it under **Redirect URIs**, then choose **Add**.")
            HStack(spacing: 8) {
                Text(SpotifyAccount.redirectPath).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(AppDesign.Surface.canvas).clipShape(RoundedRectangle(cornerRadius: 6))
                    .accessibilityLabel("Redirect URI")
                Button { copyRedirectURI() } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }.vimTarget { copyRedirectURI() }
            }
            Text("2. Under the APIs you plan to use, select **Web API**.\n3. Accept Spotify's terms and choose **Save**.")
        }
    }

    private var pasteClientID: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open your app in the dashboard and copy its **Client ID** (32 characters). No client secret is needed.")
            TextField("Client ID", text: $clientID).textFieldStyle(.roundedBorder)
                .font(.system(size: 13, design: .monospaced)).focused($clientIDFocused)
                .accessibilityLabel("Spotify Client ID").onSubmit { advance() }
            Text("Connect opens your browser so you can approve access. The Client ID is saved in your Keychain.")
                .font(.system(size: 11)).foregroundStyle(AppDesign.muted)
        }
    }

    private func go(to next: Int) {
        error = nil
        library.spotifySetupStep = next
        clientIDFocused = next == Self.titles.count - 1
    }

    private func advance() {
        guard isLast else { return go(to: step + 1) }
        do { try library.finishSpotifySetup(clientID: clientID) } catch { self.error = error.localizedDescription }
    }

    private func copyRedirectURI() {
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(SpotifyAccount.redirectPath, forType: .string)
    }
}
