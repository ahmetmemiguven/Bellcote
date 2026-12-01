import AppKit
import SwiftUI

// MARK: - Web changed banner

struct WebChangedBanner: View {
    let parts: [SelectorHealth.Part]
    var onReload: () -> Void

    nonisolated static var headline: String {
        String(localized: "WhatsApp Web has changed; some features may not work")
    }

    nonisolated static func tooltip(parts: [SelectorHealth.Part]) -> String {
        String(localized: "\(headline). Missing: \(detail(parts)).")
    }

    nonisolated static func detail(_ parts: [SelectorHealth.Part]) -> String {
        parts.map(\.displayName).joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.headline)
                        .font(.callout.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Missing: \(Self.detail(parts))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                Button("Reload", action: onReload)
                    .buttonStyle(.glass)
                    .controlSize(.small)
                Button("Report a problem") { NSWorkspace.shared.open(issueURL) }
                    .buttonStyle(.link)
                    .controlSize(.small)
                Spacer(minLength: 0)
            }
            .padding(.leading, 24)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(.orange.opacity(0.18)), in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
    }

    private var issueURL: URL {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        return SelectorHealth.issueURL(parts: parts, appVersion: version, osVersion: os)
    }
}
