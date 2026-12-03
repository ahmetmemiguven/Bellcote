import AppKit
import SwiftUI

/// "1.2.3 (42)" from the bundle; a debug run outside the .app has no version.
enum AppVersion {
    static func display(info: [String: Any]? = Bundle.main.infoDictionary) -> String? {
        guard let short = info?["CFBundleShortVersionString"] as? String, !short.isEmpty else { return nil }
        if let build = info?["CFBundleVersion"] as? String, !build.isEmpty, build != short {
            return "\(short) (\(build))"
        }
        return short
    }
}

/// Top of the Customization sidebar: the app icon and name.
struct SidebarHeader: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)
            Text(verbatim: "Bellcote")
                .font(.headline)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
    }
}

/// Bottom of the Customization sidebar: version, donation and source links.
struct SidebarFooter: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            if let version = AppVersion.display() {
                Text("Version \(version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            // Side by side when the sidebar is wide enough, stacked when it is at its narrowest.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { links }
                VStack(alignment: .leading, spacing: 6) { links }
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    @ViewBuilder private var links: some View {
        if let donation = SupportLinks.donation {
            // Opens in the browser only; the app itself makes no request to this URL.
            Button { openURL(donation) } label: {
                Label("Buy Me a Coffee", systemImage: "cup.and.saucer.fill")
                    .lineLimit(1)
            }
            .help("Opens the Buy Me a Coffee page in your browser")
        }
        if let repository = SupportLinks.repository {
            Button { openURL(repository) } label: {
                Label("Source", systemImage: "chevron.left.forwardslash.chevron.right")
                    .lineLimit(1)
            }
            .help("Opens the GitHub repository in your browser")
        }
    }
}
