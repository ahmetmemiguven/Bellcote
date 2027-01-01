import AppKit
import SwiftUI

/// The microphone permission's button or the answer it got, in the Welcome window and in Settings.
struct MicrophoneAccessControl: View {
    @Binding var access: MicrophoneAccess
    @State private var asking = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 0) { // not a Group: while the answer is awaited it is empty, and `.task` needs a view
            switch access {
            case .unknown:
                EmptyView()
            case .allowed:
                Text("The microphone is allowed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .notAsked:
                Button(String(localized: "Allow Microphone")) { ask() }
                    .buttonStyle(.glass)
                    .disabled(asking)
            case .denied:
                HStack(spacing: 10) {
                    Text("The microphone is turned off for Bellcote in System Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open System Settings") { openURL(MicrophoneAccess.systemSettingsURL) }
                        .controlSize(.small)
                }
            }
        }
        .task { access = await .read() }
        // Coming back from System Settings: read the answer again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { access = await .read() }
        }
    }

    private func ask() {
        asking = true
        Task { @MainActor in
            _ = await WebController.askForMicrophone()
            access = await .read()
            asking = false
        }
    }
}
