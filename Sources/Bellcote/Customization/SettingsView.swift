import AppAccess
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Settings window

struct SettingsView: View {
    @Bindable var state: AppState
    let services: SettingsServices
    var onClose: () -> Void = {}
    @State private var selection: SettingsCategory? = .appearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var category: SettingsCategory {
        guard let selection, selection != .provider || providerPage != nil else { return .appearance }
        return selection
    }

    private var providerPage: ProviderPage? { services.providerPage() }

    private func title(_ category: SettingsCategory) -> String {
        category == .provider ? providerPage?.title ?? "" : category.title
    }

    private func symbol(_ category: SettingsCategory) -> String {
        category == .provider ? providerPage?.symbol ?? category.symbol : category.symbol
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                let provided = SettingsCategory.providerSection(hasProviderPage: providerPage != nil)
                if !provided.isEmpty {
                    Section("Bellcote") {
                        ForEach(provided) { category in
                            Label(title(category), systemImage: symbol(category))
                                .tag(category)
                        }
                    }
                }
                Section("Settings") {
                    ForEach(SettingsCategory.settings) { category in
                        Label(category.title, systemImage: category.symbol)
                            .tag(category)
                    }
                }
                Section("Help") {
                    ForEach(SettingsCategory.help) { category in
                        Label(category.title, systemImage: category.symbol)
                            .tag(category)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { SidebarHeader() }
            .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
            .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 260)
        } detail: {
            // Changes show in the popover itself, which stays open beside this window.
            ScrollView {
                pane(category)
                    .padding(20)
                    .frame(maxWidth: 720, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A new identity per category, so each pane opens at the top instead of
            // keeping the previous pane's scroll offset.
            .id(category)
            // Without Liquid Glass (Reduce Transparency) the soft edge effect is gone and the
            // content would show through the page title; give the top edge an opaque backing instead.
            .scrollEdgeEffectStyle(reduceTransparency ? .hard : .soft, for: .top)
            .toolbarBackgroundVisibility(reduceTransparency ? .visible : .automatic, for: .windowToolbar)
            .navigationTitle(title(category))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: onClose) {
                        Label("Close", systemImage: "xmark")
                    }
                    .help("Close the Settings window (⌘W)")
                    .keyboardShortcut("w", modifiers: .command)
                }
            }
        }
        .frame(minWidth: SettingsWindowController.minSize.width,
               minHeight: SettingsWindowController.minSize.height)
        .onAppear(perform: takeCategoryRequest)
        .onChange(of: state.settingsCategoryRequest) { takeCategoryRequest() }
    }

    private func takeCategoryRequest() {
        guard let requested = state.settingsCategoryRequest else { return }
        selection = requested
        state.settingsCategoryRequest = nil
    }

    @ViewBuilder private func pane(_ category: SettingsCategory) -> some View {
        switch category {
        case .appearance: AppearancePane(state: state)
        case .notifications: NotificationsPane(state: state)
        case .chatsMedia: ChatsMediaPane(state: state, services: services)
        case .keyboard: KeyboardPane(state: state, services: services)
        case .account: AccountPane(state: state, services: services)
        case .guide: HowToUsePane(state: state)
        case .about: AboutPane()
        case .provider: providerPage?.content ?? AnyView(EmptyView())
        }
    }
}

// MARK: - Appearance and motion

private struct AppearancePane: View {
    @Bindable var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The custom color keeps its own value: picking a preset doesn't change it, and the color panel echoing
    /// the well's color back doesn't turn a preset into a custom tint.
    @AppStorage("customGlassTint") private var customHex = ""

    /// A custom tint chosen before the custom color had its own value.
    private var savedCustom: TintRGB? {
        GlassTint.preset(for: state.glassTint) == nil ? GlassTint.rgb(for: state.glassTint) : nil
    }

    private var customTint: Binding<Color> {
        Binding(
            get: { (TintRGB(hex: customHex) ?? savedCustom)?.color ?? .gray },
            set: { color in
                guard let hex = TintRGB(color)?.hex, hex != customHex else { return }
                customHex = hex
                state.glassTint = hex
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneSection(title: String(localized: "Theme"), footnote: String(localized: "System follows the macOS light or dark appearance.")) {
                Picker("Theme", selection: $state.themeMode) {
                    ForEach(ThemeMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            PaneSection(title: String(localized: "Liquid Glass density"),
                        footnote: state.glassDensity.detail) {
                HStack(spacing: 10) {
                    Text("Clear", comment: "Glass density slider, low end.")
                        .font(.callout).foregroundStyle(.secondary)
                    Slider(value: $state.glassDensity.percent, in: 0...100)
                        .accessibilityLabel(Text("Glass density"))
                        .accessibilityValue(Text("\(Int(state.glassDensity.percent)) percent"))
                    Text("Frosted", comment: "Glass density slider, high end.")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("\(Int(state.glassDensity.percent))%", comment: "Glass density value, e.g. 50%.")
                        .font(.callout.monospacedDigit())
                        .frame(width: 44, alignment: .trailing)
                }
            }

            PaneSection(title: String(localized: "Glass tint"),
                        footnote: String(localized: "The tint is laid lightly over the refracted wallpaper.")) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 8), count: 7),
                          alignment: .leading, spacing: 8) {
                    TintSwatch(color: nil, name: String(localized: "No tint"), selected: state.glassTint == nil) {
                        state.glassTint = nil
                    }
                    ForEach(GlassTint.presets) { preset in
                        TintSwatch(color: preset.rgb.color, name: preset.name,
                                   selected: state.glassTint == preset.id) {
                            state.glassTint = preset.id
                        }
                    }
                }
                HStack {
                    ColorPicker("Custom color", selection: customTint, supportsOpacity: false)
                        // The popover stays open and floats over normal windows; keep the color panel above it.
                        .onAppear { NSColorPanel.shared.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1) }
                    if state.glassTint != nil, GlassTint.preset(for: state.glassTint) == nil {
                        Text(state.glassTint ?? "")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            PaneSection(title: String(localized: "Outgoing bubble color"),
                        footnote: String(localized: "With Glass tint, it follows the tint above; with no tint, it uses the system accent color.")) {
                Picker("Outgoing bubble color", selection: $state.outgoingBubbleTint) {
                    ForEach(OutgoingBubbleTint.allCases, id: \.self) { tint in
                        Text(tint.displayName).tag(tint)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Label("The outgoing bubble color also applies to file cards and photo captions. Photos and stickers stay unboxed.",
                  systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            PaneSection(title: String(localized: "Animation style"),
                        footnote: String(localized: "The loading indicator, the search transition and new messages follow this style.")) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(AnimationCharacter.allCases, id: \.self) { character in
                        OptionRow(title: character.displayName, detail: character.detail,
                                  selected: state.animationCharacter == character) {
                            state.animationCharacter = character
                        }
                    }
                }
            }
            if reduceMotion {
                Label("Reduce Motion is on: both styles use only a fade.",
                      systemImage: "figure.walk.motion")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct TintSwatch: View {
    let color: Color?
    let name: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if let color {
                    Circle().fill(color)
                } else {
                    Circle().strokeBorder(.secondary, lineWidth: 1)
                    Image(systemName: "slash.circle")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 28, height: 28)
            .overlay(
                Circle()
                    .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
                    .padding(-4)
            )
            .frame(width: 34, height: 34)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Notifications

private struct NotificationsPane: View {
    @Bindable var state: AppState
    @Environment(\.openURL) private var openURL
    @State private var bannersDenied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneSection(title: String(localized: "Menu bar icon"),
                        footnote: nil) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(NotificationMode.allCases, id: \.self) { mode in
                        OptionRow(title: mode.displayName, detail: mode.detail,
                                  selected: state.notificationMode == mode) {
                            state.notificationMode = mode
                        }
                    }
                }
            }
            PaneSection(title: String(localized: "Message preview"),
                        footnote: String(localized: "Works with every notification mode. Click the preview to open the chat. Nothing is shown while the popover is open.")) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Briefly show new messages next to the icon", isOn: $state.menuBarPreview)
                    Picker("Show for", selection: $state.menuBarPreviewSeconds) {
                        ForEach(MessagePreview.durations, id: \.self) { seconds in
                            Text("\(seconds) sec", comment: "Message preview duration, e.g. 5 sec.").tag(seconds)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(!state.menuBarPreview)
                }
            }
            PaneSection(title: String(localized: "Notification Center"),
                        footnote: String(localized: "Banners follow Focus and your settings in System Settings → Notifications. They are silent; WhatsApp's own sound still plays.")) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Also show banners in Notification Center", isOn: Binding(
                        get: { state.systemNotifications },
                        set: { on in
                            guard on else { state.systemNotifications = false; return }
                            Task { @MainActor in
                                let allowed = await SystemNotifier.requestAuthorization()
                                state.systemNotifications = allowed
                                bannersDenied = !allowed
                            }
                        }
                    ))
                    Toggle("Show message text in banners", isOn: $state.notificationPreviews)
                        .disabled(!state.systemNotifications)
                    if bannersDenied {
                        HStack(spacing: 10) {
                            Text("Notifications for Bellcote are turned off in System Settings.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Open System Settings") { openURL(SystemNotifier.systemSettingsURL) }
                        }
                    }
                }
            }
            .task {
                if state.systemNotifications, await SystemNotifier.isDenied() {
                    state.systemNotifications = false
                    bannersDenied = true
                }
            }
            PaneSection(title: String(localized: "Trackpad haptics"),
                        footnote: String(localized: "A Force Touch trackpad taps when a message arrives. You only feel it while your finger is on the trackpad; it doesn't work with Magic Mouse.")) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Pattern", selection: $state.hapticPattern) {
                        ForEach(HapticPattern.allCases, id: \.self) { pattern in
                            Text(pattern.displayName).tag(pattern)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Group {
                        Picker("Strength", selection: $state.hapticStrength) {
                            ForEach(HapticStrength.allCases, id: \.self) { strength in
                                Text(strength.displayName).tag(strength)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Toggle("Only while the popover is closed", isOn: $state.hapticOnlyWhenClosed)
                        Button("Try") {
                            HapticPlayer.play(state.hapticPattern, strength: state.hapticStrength)
                        }
                        .help("Plays the selected pattern while your finger is on the trackpad")
                    }
                    .disabled(state.hapticPattern == .off)
                }
            }
        }
    }
}

// MARK: - Chats and media

private struct ChatsMediaPane: View {
    @Bindable var state: AppState
    let services: SettingsServices
    @State private var microphone = MicrophoneAccess.unknown

    /// Only Downloads has an icon of its own to read; a chosen folder may be on a volume that doesn't answer.
    private var folderIcon: NSImage {
        SaveFolder.isDownloads(state.saveFolder) ? NSWorkspace.shared.icon(forFile: SaveFolder.downloads.path)
            : NSWorkspace.shared.icon(for: .folder)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneSection(title: String(localized: "Strip order"),
                        footnote: nil) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(StripOrder.allCases, id: \.self) { order in
                        OptionRow(title: order.displayName, detail: order.detail,
                                  selected: state.stripOrder == order) {
                            state.stripOrder = order
                        }
                    }
                }
            }

            PaneSection(title: String(localized: "Unread badge"),
                        footnote: String(localized: "The indicator on the corner of each avatar. It doesn't affect the menu bar icon.")) {
                Picker("Unread badge", selection: $state.unreadBadgeStyle) {
                    ForEach(UnreadBadgeStyle.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            PaneSection(title: String(localized: "Photos and videos"),
                        footnote: state.opensMediaInApp
                            ? String(localized: "A photo or video you click opens in the viewer next to the popover; in an album, use ←/→ to move through its photos.")
                            : String(localized: "Photos open in Preview and videos in QuickTime Player.")) {
                Toggle("Open photos and videos in Bellcote", isOn: $state.opensMediaInApp)
            }

            StoredMediaSection(state: state, services: services)

            PaneSection(title: String(localized: "Sending photos and files"),
                        footnote: state.confirmBeforeSending
                            ? String(localized: "Photos, videos and files you drop on the popover or paste with ⌘V first appear on a confirmation card showing the recipient, thumbnails and sizes. Nothing goes to WhatsApp until you press Send (↩).")
                            : String(localized: "Dropped and pasted files are sent to the open chat right away, without asking.")) {
                Toggle("Show a confirmation card before sending", isOn: $state.confirmBeforeSending)
            }

            PaneSection(title: String(localized: "Voice messages"),
                        footnote: String(localized: "With nothing typed, the send button records a voice message. Bellcote listens only while you record; closing the popover pauses the recording.")) {
                HStack(spacing: 10) {
                    Label("Microphone", systemImage: "mic")
                    Spacer(minLength: 8)
                    MicrophoneAccessControl(access: $microphone)
                }
            }

            PaneSection(title: String(localized: "Save folder"),
                        footnote: String(localized: "Right-click > Save and Show in Finder copy files to this folder, and WhatsApp documents download here too. The Save As panel opens here.")) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(nsImage: folderIcon)
                            .resizable()
                            .frame(width: 20, height: 20)
                            .accessibilityHidden(true)
                        Text(SaveFolder.displayName(for: state.saveFolder))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(state.saveFolder.path)
                        Spacer(minLength: 8)
                        Button("Change…") { chooseFolder() }
                    }
                    HStack(spacing: 10) {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([state.saveFolder])
                        } label: {
                            Label("Show in Finder", systemImage: "folder")
                        }
                        if state.saveFolderPath != nil {
                            Button("Back to Downloads") { state.chooseSaveFolder(nil) }
                        }
                    }
                    .controlSize(.small)
                    if state.saveFolderMissing {
                        Label("The chosen folder can't be found, so Downloads is used for now.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .task { await state.refreshSaveFolder() }
    }

    private func chooseFolder() { SaveFolderPicker.present(state: state) }
}

/// The copies of opened photos and videos: whether to keep them, how much they take, and a way to delete them.
private struct StoredMediaSection: View {
    @Bindable var state: AppState
    let services: SettingsServices
    @State private var bytes: Int64?

    var body: some View {
        PaneSection(title: String(localized: "Opened photos and videos"),
                    footnote: state.keepsOpenedMedia
                        ? String(localized: "Photos, videos and voice messages you open stay on this Mac so they open right away next time: at most 1 GB, and nothing unused for 7 days. Files you saved yourself are never touched.")
                        : String(localized: "Photos, videos and voice messages you open are deleted shortly after the popover closes and download again next time. Those opened in another app are deleted when Bellcote next starts. Files you saved yourself are never touched.")) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Keep opened photos and videos on this Mac", isOn: $state.keepsOpenedMedia)
                HStack(spacing: 8) {
                    Text("Stored now: \((bytes ?? 0).formatted(.byteCount(style: .file)))")
                        .foregroundStyle(.secondary)
                        .opacity(bytes == nil ? 0 : 1)
                    Spacer(minLength: 8)
                    Button("Clear Now") { Task { await services.clearOpenedMedia(false) } }
                        .disabled((bytes ?? 0) == 0)
                }
            }
        }
        .task(id: state.mediaCacheChanges) { bytes = await services.openedMediaBytes() }
        .onChange(of: state.keepsOpenedMedia) { _, keeps in
            if !keeps { Task { await services.clearOpenedMedia(true) } }
        }
    }
}

// MARK: - Keyboard

private struct KeyboardPane: View {
    @Bindable var state: AppState
    let services: SettingsServices

    private var shortcut: Binding<GlobalShortcut> {
        Binding(
            get: { state.globalShortcut },
            set: { value in
                state.globalShortcut = value
                services.applyGlobalShortcut()
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneSection(title: String(localized: "Open / close the popover"),
                        footnote: String(localized: "Works from any app. Closing with the keyboard takes you back to the previous app.")) {
                Picker("Global shortcut", selection: shortcut) {
                    ForEach(GlobalShortcut.allCases, id: \.self) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if state.globalShortcutUnavailable {
                    Label("\(state.globalShortcut.displayName) is in use by another app; choose a different shortcut.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            PaneSection(title: String(localized: "In the popover"),
                        footnote: nil) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(ShortcutReference.popover) { item in
                        GridRow {
                            KeyCap(text: item.keys)
                            Text(item.action)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }
}

struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout.monospaced().weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15)))
            .fixedSize()
    }
}

// MARK: - Account and system

private struct AccountPane: View {
    @Bindable var state: AppState
    let services: SettingsServices
    private let loginItem = LoginItem.shared
    @State private var loginError: String?
    @State private var autoUpdates = false
    @State private var confirmsKeepRunning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if state.accessPolicy.showsLockCard {
                services.lockCard()
            }
            PaneSection(title: String(localized: "WhatsApp account"),
                        footnote: String(localized: "Logging out removes this Mac from Linked Devices on your phone and deletes the WhatsApp session stored by Bellcote. Scan the QR code again to reconnect.")) {
                HStack(spacing: 10) {
                    Button(role: .destructive) {
                        services.logOut()
                    } label: {
                        Label("Log Out of WhatsApp…", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .disabled(!state.loggedIn || state.loggingOut)
                    if state.loggingOut {
                        ProgressView().controlSize(.small)
                        Text("Logging out…").foregroundStyle(.secondary)
                    } else if !state.loggedIn {
                        Text("Not connected").foregroundStyle(.secondary)
                    }
                }
            }

            PaneSection(title: String(localized: "Startup"), footnote: loginError) {
                HStack(spacing: 8) {
                    Toggle("Launch at login", isOn: Binding(
                        get: { loginItem.isEnabled ?? false },
                        set: { setLaunchAtLogin($0) }
                    ))
                    .disabled(loginItem.isBusy || loginItem.isEnabled == nil)
                    if loginItem.isBusy { ProgressView().controlSize(.small) }
                }
            }

            PaneSection(title: String(localized: "Screen off"),
                        footnote: String(localized: "While the screen is off or locked, WhatsApp Web is closed after a minute so it uses no memory or processor time. It reloads in the background when you come back; messages that arrived meanwhile show up as unread, without alerts.")) {
                // Turning it off is asked first: the page then runs all the time, also while nobody is there.
                Toggle("Pause WhatsApp while the screen is off or locked", isOn: Binding(
                    get: { state.pausesWhenAway },
                    set: { on in
                        if on { state.pausesWhenAway = true } else { confirmsKeepRunning = true }
                    }
                ))
                .alert(String(localized: "Keep WhatsApp running while the screen is off?"),
                       isPresented: $confirmsKeepRunning) {
                    Button(String(localized: "Keep Running"), role: .destructive) { state.pausesWhenAway = false }
                    Button(String(localized: "Cancel"), role: .cancel) {}
                } message: {
                    Text("WhatsApp Web will stay open while the screen is off or locked, using memory and processor time the whole time and draining a laptop's battery faster. Most people should leave pausing on.")
                }
            }

            PaneSection(title: String(localized: "Loading indicator"),
                        footnote: String(localized: "While WhatsApp Web opens, the top bar shows the stage (Signing in, Signed in, Loading chats). If the connection stalls, Bellcote tries again on its own and a Try again button appears.")) {
                Toggle("Show percentage", isOn: $state.showsLoadingPercent)
            }

            if UpdateController.isCompiledIn {
            PaneSection(title: String(localized: "Updates"),
                        footnote: services.updatesAvailable
                            ? String(localized: "A check downloads only the release list from GitHub; your messages and system information are never sent.")
                            : String(localized: "Updates are off in this build (local build). They're on in releases downloaded from GitHub.")) {
                HStack(spacing: 12) {
                    Button("Check now…") { services.checkForUpdates() }
                        .disabled(!services.updatesAvailable || !services.canCheckForUpdates())
                    Toggle("Check automatically", isOn: Binding(
                        get: { autoUpdates },
                        set: { value in
                            services.setAutomaticallyChecks(value)
                            autoUpdates = services.automaticallyChecks()
                        }
                    ))
                    .disabled(!services.updatesAvailable)
                }
            }
            }
        }
        .onAppear {
            Task { await loginItem.refresh() }
            autoUpdates = services.automaticallyChecks()
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        Task {
            loginError = await loginItem.set(on) == nil ? nil
                : String(localized: "Couldn't change this setting. Move the app to the Applications folder and try again.")
        }
    }
}

// MARK: - About and support

private struct AboutPane: View {
    @Environment(\.openURL) private var openURL


    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Bellcote").font(.title2.weight(.semibold))
                    if let version = AppVersion.display() {
                        Text("Version \(version)", comment: "About page, e.g. Version 1.4.0 (42).")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }

            PaneSection(title: String(localized: "Support"), footnote: nil) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(SupportLinks.repository == nil
                         ? String(localized: "Questions, ideas or a bug? The support page has answers and a way to reach us.")
                         : SupportLinks.donation == nil
                         ? String(localized: "Bellcote is open source. If you like it, you can star it on GitHub or report a bug.")
                         : String(localized: "Bellcote is free and open source. If you like it, you can star it on GitHub, report a bug or support it with a voluntary donation."))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        if let repository = SupportLinks.repository {
                            Link(destination: repository) {
                                Label("GitHub repository", systemImage: "arrow.up.right.square")
                            }
                        } else if let pages = SupportLinks.hosted {
                            Link(destination: pages.website) {
                                Label("Website", systemImage: "safari")
                            }
                            Link(destination: pages.support) {
                                Label("Support Page", systemImage: "questionmark.circle")
                            }
                        }
                        Link(destination: SupportLinks.privacy) {
                            Label("Privacy Policy", systemImage: "hand.raised")
                        }
                        if let donation = SupportLinks.donation {
                            // Opens in the browser only; the app itself makes no request to this URL.
                            Button {
                                openURL(donation)
                            } label: {
                                Label("Buy Me a Coffee", systemImage: "cup.and.saucer.fill")
                            }
                            .buttonStyle(.glassProminent)
                            .help("Opens the Buy Me a Coffee page in your browser")
                        }
                    }
                    if SupportLinks.donation != nil {
                        Text("Donating is entirely optional; no feature of the app depends on it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

// MARK: - Shared components

private struct PaneSection<Content: View>: View {
    let title: String
    let footnote: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
            if let footnote {
                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct OptionRow: View {
    let title: String
    let detail: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .font(.system(size: 14))
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(selected ? .semibold : .regular))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Color.accentColor.opacity(0.12) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
