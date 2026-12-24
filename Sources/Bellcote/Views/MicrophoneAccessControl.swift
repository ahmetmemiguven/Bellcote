import AppKit
import SwiftUI

/// The microphone permission's button or the answer it got, in the Welcome window and in Customization.
struct MicrophoneAccessControl: View {
    @Binding var access: MicrophoneAccess
    @State private var asking = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            switch access {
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
        .onAppear { access = .current }
        // Coming back from System Settings: read the answer again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access = .current
        }
    }

    private func ask() {
        asking = true
        Task { @MainActor in
            _ = await WebController.askForMicrophone()
            access = .current
            asking = false
        }
    }
}
