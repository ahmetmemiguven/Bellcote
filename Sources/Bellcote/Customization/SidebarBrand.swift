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
            HStack(spacing: 14) {
                if let donation = SupportLinks.donation {
                    // Opens in the browser only; the app itself makes no request to this URL.
                    Button { openURL(donation) } label: {
                        Label("Donate", systemImage: "heart.fill")
                    }
                    .help("Opens the GitHub Sponsors page in your browser")
                }
                if let repository = SupportLinks.repository {
                    Button { openURL(repository) } label: {
                        Label("Source", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .help("Opens the GitHub repository in your browser")
                }
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }
}
