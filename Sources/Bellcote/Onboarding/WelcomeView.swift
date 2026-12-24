import AppKit
import SwiftUI
import UserNotifications

/// The Welcome window's content, in the spirit of a beta app's first screen: what Bellcote is, what's new
/// in this version, what to test (beta builds only), the menu bar icon, the permissions, and the access
/// provider's section, when it has one. Every permission is optional and can be granted later in
/// Customization.
struct WelcomeView: View {
    @Bindable var state: AppState
    let mode: OnboardingPlan.Mode
    let providerSection: AnyView?
    /// Read in `body`, so the section appears once the provider learns it is a beta build.
    var showsTestNotes: () -> Bool = { false }
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var microphone = MicrophoneAccess.current

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    header
                    WelcomeCard(title: String(localized: "What's New", comment: "Welcome window section title.")) {
                        ForEach(WhatsNew.items) { item in
                            WelcomeRow(symbol: item.symbol, title: item.title, detail: item.detail)
                        }
                    }
                    if mode == .whatsNew, WhatsNew.introducesMicrophone {
                        NewMicrophoneCard(access: $microphone)
                    }
                    if showsTestNotes() {
                        WelcomeCard(title: String(localized: "What to Test", comment: "Welcome window section title, beta builds only.")) {
                            ForEach(Array(WhatsNew.testNotes.enumerated()), id: \.offset) { index, note in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(verbatim: "\(index + 1).")
                                        .font(.callout.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Text(note)
                                        .font(.callout)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    if mode == .welcome {
                        WelcomeCard(title: String(localized: "Your menu bar icon", comment: "Welcome window section title.")) {
                            MenuBarIconRow()
                        }
                        WelcomeCard(title: String(localized: "Permissions", comment: "Welcome window section title."),
                                    footnote: String(localized: "All are optional. You can change them later in Customization.")) {
                            NotificationPermissionRow(state: state)
                            Divider()
                            FilePermissionRow(state: state)
                            Divider()
                            MicrophonePermissionRow(access: $microphone)
                        }
                    }
                    if let providerSection {
                        providerSection
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 36)
                .padding(.bottom, 18)
            }
            .scrollBounceBehavior(.basedOnSize)

            HStack {
                Spacer()
                continueButton
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
        .frame(width: WelcomeWindowController.width)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private var continueButton: some View {
        let title = mode == .welcome ? String(localized: "Continue", comment: "Welcome window button.")
                                     : String(localized: "Done", comment: "Welcome window button.")
        // While access is not open, the provider section holds the main button.
        if providerSection == nil || state.access == .open {
            Button(title, action: onDone)
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        } else {
            Button(title, action: onDone)
                .buttonStyle(.glass)
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 84, height: 84)
                .accessibilityHidden(true)
            Text(mode == .welcome ? String(localized: "Welcome to Bellcote")
                                  : String(localized: "What's New in Bellcote"))
                .font(.largeTitle.weight(.bold))
                .multilineTextAlignment(.center)
            Text("Version \(OnboardingPlan.currentVersion)", comment: "About page, e.g. Version 1.4.0 (42).")
                .font(.callout)
                .foregroundStyle(.secondary)
            if mode == .welcome {
                Text("WhatsApp in your menu bar: your chats in a native popover, and a quiet icon that tells you when something new arrives.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Building blocks

/// A titled glass card, the Welcome window's section.
private struct WelcomeCard<Content: View>: View {
    let title: String
    var footnote: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content
            if let footnote {
                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct WelcomeRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A permission: what it is for, and its button or the answer it got.
private struct PermissionRow<Actions: View>: View {
    let symbol: String
    let title: String
    let detail: String
    let granted: Bool
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(title).font(.callout.weight(.semibold))
                    if granted {
                        Label(String(localized: "Allowed", comment: "Permission state in the Welcome window."),
                              systemImage: "checkmark.circle.fill")
                            .labelStyle(.iconOnly)
                            .foregroundStyle(.green)
                    }
                }
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                actions
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Menu bar icon

private struct MenuBarIconRow: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "menubar.arrow.up.rectangle")
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Bellcote has no Dock icon; it lives at the top right of the menu bar. Click the icon to open your chats, right-click it for more options.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Can't see it? Turn on Bellcote in System Settings → Menu Bar. If it's ever hidden, open Bellcote again from Applications to find your way back.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(String(localized: "Open Menu Bar Settings")) { openURL(MenuBarIcon.settingsURL) }
                    .buttonStyle(.glass)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Notifications

private struct NotificationPermissionRow: View {
    @Bindable var state: AppState
    @State private var status: UNAuthorizationStatus?
    @State private var asking = false
    @Environment(\.openURL) private var openURL

    private var granted: Bool {
        state.systemNotifications && (status == .authorized || status == .provisional)
    }

    var body: some View {
        PermissionRow(symbol: "bell.badge",
                      title: String(localized: "Notification banners"),
                      detail: String(localized: "Show new messages in Notification Center as well as in the menu bar. Banners are silent and follow Focus."),
                      granted: granted) {
            if granted {
                Text("Banners are on.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if status == .denied {
                HStack(spacing: 10) {
                    Text("Notifications for Bellcote are turned off in System Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open System Settings") { openURL(SystemNotifier.systemSettingsURL) }
                        .controlSize(.small)
                }
            } else {
                Button(String(localized: "Allow Notifications")) { allow() }
                    .buttonStyle(.glass)
                    .disabled(asking)
            }
        }
        .task { await refresh() }
        // Coming back from System Settings: read the answer again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refresh() }
        }
    }

    private func refresh() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func allow() {
        asking = true
        Task { @MainActor in
            let allowed = await SystemNotifier.requestAuthorization()
            state.systemNotifications = allowed
            await refresh()
            asking = false
        }
    }
}

// MARK: - Files

private struct FilePermissionRow: View {
    @Bindable var state: AppState
    @State private var status: FileAccess.Status = .unknown
    @State private var asking = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        PermissionRow(symbol: "arrow.down.doc",
                      title: String(localized: "File transfers"),
                      detail: String(localized: "Photos, videos and documents you save from chats go to \(SaveFolder.displayName(for: state.saveFolder)). Files you send are read only when you pick or drop them."),
                      granted: status == .allowed) {
            HStack(spacing: 10) {
                switch status {
                case .allowed:
                    EmptyView()
                case .unknown:
                    Button(String(localized: "Allow Access")) { allow() }
                        .buttonStyle(.glass)
                        .disabled(asking)
                case .denied:
                    Button("Open System Settings") { openURL(FileAccess.systemSettingsURL) }
                        .buttonStyle(.glass)
                }
                Button(String(localized: "Choose Folder…")) {
                    SaveFolderPicker.present(state: state) { status = .allowed }
                }
                .buttonStyle(.link)
                .font(.callout)
            }
            if status == .denied {
                Text("Bellcote can't open this folder. Allow it under Privacy & Security → Files & Folders, or choose another folder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { status = FileAccess.status(defaults: .standard) }
    }

    private func allow() {
        asking = true
        Task { @MainActor in
            status = await FileAccess.request(folder: state.saveFolder, defaults: .standard)
            asking = false
        }
    }
}

// MARK: - Microphone

/// After an update: the one permission that is new. The note holds only until macOS has asked.
private struct NewMicrophoneCard: View {
    @Binding var access: MicrophoneAccess

    var body: some View {
        WelcomeCard(title: String(localized: "New permission", comment: "What's New window section title."),
                    footnote: access == .notAsked
                        ? String(localized: "Optional. Otherwise macOS asks when you first record.") : nil) {
            MicrophonePermissionRow(access: $access)
        }
    }
}

private struct MicrophonePermissionRow: View {
    @Binding var access: MicrophoneAccess

    var body: some View {
        PermissionRow(symbol: "mic",
                      title: String(localized: "Microphone"),
                      detail: String(localized: "For recording voice messages. Bellcote listens only while you record, and never uses the camera."),
                      granted: access == .allowed) {
            MicrophoneAccessControl(access: $access)
        }
    }
}
