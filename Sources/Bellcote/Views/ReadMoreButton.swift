import AppKit
import SwiftUI

/// Under a long message that WhatsApp Web cut. `load` returns nil when the rest couldn't be loaded.
struct ReadMoreButton: View {
    let load: () async -> String?

    @State private var loading = false

    var body: some View {
        Button("Read more") {
            loading = true
            Task {
                if await load() == nil { NSSound.beep() }
                loading = false
            }
        }
        .buttonStyle(.plain)
        .font(.callout.weight(.semibold))
        .opacity(loading ? 0 : 1)
        .overlay(alignment: .leading) {
            if loading { ProgressView().controlSize(.small) }
        }
        .disabled(loading)
        .contentShape(Rectangle())
    }
}
