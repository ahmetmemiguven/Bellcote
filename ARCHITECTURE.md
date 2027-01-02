# Bellcote — System & Application Architecture (ARCHITECTURE.md)

This document outlines the single-app architecture of Bellcote, how the menu bar popover and the standalone Settings window coexist while keeping the Dock icon hidden, and how the background WhatsApp Web bridge operates.

## 1. Single-App Architecture (Dock-Hidden + Independent Window)

Bellcote is packaged as a single native `.app` bundle (`Bellcote.app`), keeping distribution, code signing and notarization clean while keeping the UI lightweight.

### Menu Bar Popover Scene (status item + glass panel)

- Configured with `LSUIElement = true` (accessory activation policy) so it stays out of the Dock and lives solely in the macOS top menu bar.
- Manages the menu bar icon, the 4 notification modes, and the dynamically sized Liquid Glass popover.
- Communicates with WhatsApp Web via a headless/off-screen `WKWebView` session in the background, mapping incoming and outgoing events into native SwiftUI models without showing web UI.

### Settings Window Scene (`Settings` / Independent Window)

- Opens on demand via ⌘, or the gear icon inside the popover, bringing the window to the foreground (`NSApp.activate`) even though the Dock icon remains hidden.
- Closing the Settings window leaves Bellcote running smoothly in the menu bar without quitting the process.
- Features a two-column layout: category sidebar on the left and a live preview stage (mini menu bar + live popover mockup) on the right.

## 2. In-Memory & Persisted State Layer

Because both the popover and Settings window live inside the same process, settings synchronize instantaneously with zero IPC overhead:

- **Shared `@Observable` `AppState`:** Holds the bridge data (chat list, open chat, login state, messages of the open chat), per-chat drafts (in memory only, cleared on logout, capped at 50), search state, and the preferences: theme mode, glass tint and density, chat strip order, unread badge style, outgoing bubble tint, menu bar notification mode (1…4), the global shortcut and whether to confirm before sending files. It also holds the loading progress (`LoadingProgress`) and the page health result (`webChangedParts`). While search is open, incoming chat lists are buffered and applied when search ends so the selection does not jump.
- **`UserDefaults` Persistence:** Automatically saves preferences locally on change and restores them on launch. Unknown stored values fall back to the defaults (system theme, avatar mode). The last opened chat is also saved (`lastChat`) and reopened when the popover opens with no chat open.
- **Zero External Servers:** No messages, contacts, or usage metrics are ever sent to third-party servers; all data remains strictly local on the user's Mac.

## 3. Module & Layer Boundaries

```text
+-------------------------------------------------------------------+
|                       Bellcote.app (Single Bundle)                |
+---------------------------------+---------------------------------+
|      Menu Bar Popover Scene     |      Settings Window Scene      |
|  - MenuBarController (AppKit)   |  - SettingsSidebarView          |
|  - LiquidGlassPopover (SwiftUI) |  - LiveMenuBarSimulator         |
|  - BubbleStrip & SearchMorph    |  - LivePopoverPreview           |
|  - ChatStream (Text/Media/File) |  - Support & Donation Card      |
+----------------+----------------+----------------+----------------+
                 |                                 |
                 +----------------+----------------+
                                  |
                 +----------------v----------------+
                 |      Shared Observable State    |
                 |  - AppState (@Observable)       |
                 |  - UserDefaults Persistence     |
                 |  - NotificationMode Enum (1..4) |
                 +----------------+----------------+
                                  |
                 +----------------v----------------+
                 |   WhatsApp Web Bridge (Local)   |
                 |  - WKWebView Session Manager    |
                 |  - Message & Media Parser       |
                 |  - Drag & Drop Upload Handler   |
                 +---------------------------------+
```

## 4. Visual & Interaction Layer Principles

- **Full-Surface Liquid Glass:** The root popover container is wrapped in macOS 26+ Liquid Glass material, preserving desktop wallpaper refraction while ensuring high contrast on inner elements.
- **Dynamic Popover Sizing:** Popover width stays fixed while height adjusts smoothly to conversation content and the `+` search morph.
- **Drag & Drop Pipeline:** Files, photos, and videos dragged from the Desktop or Finder are detected via `UTType`, triggering the visual drop overlay and routing uploads through the background bridge to the active chat.

## 5. Current Implementation (What the Code Does Today)

Sections 1–4 describe the design. This section describes the code as it is now, with the real type and file names.

### Source Map

```text
Sources/Bellcote/
  main.swift, AppDelegate.swift   App start, status item, popover, right-click menu, menu bar rendering
  GlobalHotKey.swift              Carbon global shortcut (default ⌃⌥W), no Accessibility permission needed
  StatusDropSpring.swift          Transparent layer over the status item: dragging a file over it opens the popover
  Updates.swift                   Sparkle updater, opt-in (off in builds without an EdDSA key)
  WebController.swift             Off-screen WKWebView, title → unread count, chat/search/send calls, loading progress
  WebController+Media.swift       Media actions: open, save, Save As, reveal in Finder, downloads into the media cache
  Bridge.swift                    JavaScript injected into WhatsApp Web (Notification shim, chat list, messages, sounds, health checks)
  BridgeMedia.swift               Second injected script (`window.__wbMedia`): media detection, thumbnails, sending, downloads
  Selectors.swift                 Every selector the scripts look for in one table, with live-verified and fallback entries
  NativeChat.swift                Native message list, drop and reply handling
  Popover/MenuBarGlass.swift      Click-through panel that draws the icon in clear glass over the status item (`MenuBarGlass`), and the popover
                                  pouring out of it (`PopoverFlow`); rules, springs and sizes are in State/MenuBarGlassModel.swift
  Popover/GlassPopover.swift      Borderless transparent panel under the status item; its content view is the full-surface NSGlassEffectView
  Popover/PopoverController.swift Root view inside the glass: frost backing, top bar, web view, native chat, height updates
  Customization/                  Settings window: SettingsWindowController, SettingsView, PreviewStage, AppearanceSync
  Views/                          TopBar (+ search field), BubbleStrip, StripBacking, SearchResultsList, ChatComposer, ContentRoot, Motion,
                                  MediaViews, MediaDrag, DropOverlay, SendConfirmCard, LoadingStatus, WebChangedBanner, Contrast
  State/                          AppState, Models, Preferences and pure value logic (below)
  DevEval.swift                   Debug-only developer tool (file-driven JS evaluation, popover open/close)
  ScrollBench.swift               Debug-only scroll benchmark for the message list, started through DevEval
  Demo/DemoMode.swift             Debug-only demo mode (`-DemoMode YES`): sample chats instead of WhatsApp Web, for screenshots (docs/SCREENSHOTS.md)
Resources/
  StatusIcon.png, StatusIcon@2x.png   Menu bar logo (template image, 18 / 36 px)
  Demo/                               Demo-mode avatars, photos and sticker (CC0, drawn by scripts/make-demo-images.swift; debug builds only)
  Icons/                              Built SVG icons; Icons/source/ holds the editable sources (see AGENTS.md §6)
  AppIcon/AppIcon.icon                Icon Composer document, compiled by build.sh with actool
scripts/, Casks/, .github/workflows/  Packaging, appcast and cask scripts, the Homebrew cask, the release workflow
```

The pure logic lives in small value types with no AppKit dependency, so it is covered by unit tests in `Tests/BellcoteTests`: `BadgeCounter`, `MenuBarPresentation`, `AvatarStackLayout`, `PopoverHeight`, `ContentHeightTracker`, `SearchCoordinator`, `SearchOpener`, `KeyboardNav`, `AccessibilityText`, `CustomizationModel`, `DropPlan`, `MediaCache`, `LoadingProgress`, `SelectorHealth`, `SerialFetches`, `RowWindow`, `GlassSpring` and `Motion.style`. `MediaBridgeContractTests` runs `BridgeMedia.script` in JavaScriptCore and checks that every `window.__wbMedia` call made from Swift is really exported by the page script.

### Liquid Glass Surface

- The popover is not an `NSPopover`: `NSPopover` draws its own opaque background, so a glass view inside it refracted that background instead of the wallpaper. `GlassPopover` is a borderless `NSPanel` with `isOpaque = false` and a clear background, and its content view is an `NSGlassEffectView` (corner radius 22). The glass samples the desktop and the wallpaper directly. Nothing opaque sits between the glass and the content.
- It opens centred under the status item (`GlassPopoverLayout`), keeps its top edge fixed while the height changes, and closes like a transient popover: on a click outside, when the app resigns active, on Esc and on the hot key. Reduce Motion turns off the fade and the resize animation.
- Glass density maps onto the real glass: Clear uses `NSGlassEffectView.Style.clear`, Regular uses `.regular`, and Frosted uses `.regular` plus a 30% window-colour backing (`FrostView`) under the content. The glass tint sets `tintColor`. Reduce Transparency is handled by the system glass.
- The top bar and the native chat are two hosting views. The chat fills the whole popover and the strip sits above it in a `ClickShield`, so messages run under the strip but never get its clicks. The strip's height and the controls at the bottom (cards, reply bar, compose box) are `safeAreaBar` insets of the message list: `ScrollGeometry.containerSize` is then only the open part between them, and `contentOffset` starts at minus the top inset. Use `distanceFromStart` / `distanceToEnd` (`NativeChat.swift`) instead of raw offsets.
- The strip draws `AppState.stripItems`: the open chat first, as the header capsule, with the shortcuts of `stripChats`. `AppState.opening` is the chat the user just picked: the strip shows it at once, while `chatReady` stays false until WhatsApp Web has it open. The capsule's glass has its own container behind the content; the top bar's container would draw it over the name. `NativeChatView.syncRows` draws an opened chat's rows after the strip's animation (`Motion.stripSettle`), only the newest `RowWindow.first`: laying out 80 rows at once blocks the main thread for about 0.4 s.
- The top bar is a `GlassEffectContainer`. The `+` button, the gear and the search field share one `@Namespace` through `glassEffectID` and use `glassEffectTransition(.matchedGeometry)`, so the search field flows out of the `+` drop and back.
- Message bubbles, file cards and pills stay a second, inner glass layer (`.glassEffect`), as design.md asks.

### Message List Performance

- The message list is a plain `VStack`, not a `LazyVStack` (lazy stacks locked up on height estimates with mixed rows), so every row it holds is laid out and redrawn on every scrolled frame. `RowWindow` keeps that number small, and `NativeChatView.arrange()` is the only place that changes it while the user scrolls: one small step per frame, 8 rows while the list is still (up to 2.5 screens above and below) and 4 during a scroll (when less than half a screen is left). Rows more than 3.5 screens away drop out once the list is still. Older rows loaded from WhatsApp wait outside the window and come in the same way.
- Rows going in above the screen must not move what is on it: `ListScroller.keepPlace` moves the `NSScrollView` by the added height at the moment its document is resized, in the same frame. SwiftUI's `ScrollPosition` lands a frame late, and its geometry callback is skipped for a second change in one frame. Rows that drop out above leave an empty space of the same height (`gap`), because SwiftUI undid the offset fix when the content got shorter.
- `StillRows` and `StillRow` are equatable, so a change of the list builds only the rows that changed. Anything put in the environment around the list must stay the same value between updates, or every row is updated again (see `AskBeforeOpeningLinks`).
- A chat opens at its newest message through `EndLanding`: a scroll asked for together with the new rows resolves against the previous chat's layout, so it is checked and repeated after the layout, until the user scrolls.
- The draft is read only in `ChatComposer` (the compose box and the @ list), never in `NativeChatView`, so a key press doesn't build the drawn rows again (`TypingCostTests`).
- The rows share one `GlassEffectContainer` (spacing 0). With a separate glass layer per bubble, `ScrollBench` in an 80-row demo chat showed 27% CPU and 10–28 frames over 25 ms; with the container, 15% and 0–2.
- The swipe-to-reply arrow and the hover reply button are built only while they show, and rows that slide under a still pointer during a scroll don't show their button (`ChatScroll.isScrolling`, read in event handlers only, so it redraws nothing).
- The popover's `NSHostingView` has no sizing options: it is pinned on all sides and the height comes from `ContentHeightKey`, so a layout pass doesn't also measure the ideal size of the whole message list.
- To measure, build with `./build.sh --bench` (optimized, with the developer tools), open it with `BELLCOTE_DEV_EVAL_DIR` set, and create `scroll-bench.cmd` in that folder (its content may give the number of flicks, default 6). `ScrollBench` writes frame-time percentiles, frames over 25/50 ms, the app's CPU use, what the list did and how far the row in the middle of the screen moved (`maxJump`) to `scroll-bench.out.json`.

### WhatsApp Web Bridge

- `WebController` owns a `WKWebView` that always stays in the popover's view hierarchy (hiding it slows the page down). It has a fixed 420 × (720 − strip) frame and does not follow the popover height, so the page is not re-laid out on every resize. When logged in it is transparent behind the native views; on the login screen it is opaque and shows the QR code.
- `Bridge.script` is injected at document start. It replaces the browser `Notification` API so every WhatsApp notification is posted to Swift, publishes the chat list and the open chat's messages, and exposes `window.__bellcote` for opening chats, searching and sending. It only writes after the exact chat title is open. While the popover is open it also reads who is typing every 500 ms and posts that on its own (`typing`), because the chat list message carries every avatar; `AppState.applyTyping` drops it after 10 s without a repeat.
- The page is kept in the app's language, Turkish or otherwise English (`PageLanguage`), because the scripts match some of WhatsApp Web's own words in those two only. WhatsApp's language cookies and the request's `Accept-Language` are set before the page is loaded; a script sets its stored language before WhatsApp's own scripts run and puts a changed cookie back at once (the phone's language would replace it). A page that still comes in another language is loaded again, at most once in ten minutes.
- While the popover is open, the page is told it is visible and focused (`setActive`), so the open chat is marked as read.
- `BridgeMedia.script` is injected after it and exposes `window.__wbMedia`. All selectors both scripts use are in `Selectors.swift`; when WhatsApp Web changes its markup, that table is the place to look.

### Settings Window

- `SettingsWindowController` owns one standalone window. It opens from ⌘,, the popover's gear and the right-click menu, activates the app so the window comes to the front, and keeps the `.accessory` policy, so no Dock icon appears. Closing it keeps the window in memory, so it reopens on the same section.
- `SettingsView` has five settings sections (`SettingsCategory.settings`): Appearance (theme, glass density and tint, outgoing bubble color), Notifications (menu bar icon mode, message preview, Notification Center banners, haptics), Chats & Media (strip order, unread badge, media viewer, send confirmation, save folder), Keyboard (global shortcut, re-registered at once with a warning if another app holds it, and the popover shortcut list) and Account & System (provider card, log out, launch at login, screen-off pause, loading percent, Sparkle). The Help section (`SettingsCategory.help`) holds How to Use and About & Support (version, support card). Each control binds straight to `AppState`, which saves to `UserDefaults`.
- `AppearanceSync` watches `themeMode`, `glassTint` and `glassDensity` through `@Observable` tracking and applies them at once: `NSApp.appearance` for the theme, and the popover's `NSGlassEffectView` style, tint and `FrostView` backing for the glass.

### Media in the Chat

- `BridgeMedia.describe` recognises photos, videos, stickers (including animated lottie stickers), documents and voice notes in each message. Photo and video thumbnails are built from the largest loaded image, not WhatsApp's 72 px blurred preview, at 720 px; stickers at 256 px. Thumbnails go through a queue on the page (`img.decode()`, async `canvas.toBlob`) and are decoded off the main thread in the app (`MediaStore.enqueueThumbnail`), so a chat full of 12 MP photos does not freeze the popover.
- `MediaViews` draws photos and videos with a dark time/tick pill, stickers without a box on the glass with a small glass pill, and documents as file cards whose Open and Show in Finder buttons appear on hover. Photo and video tiles show Save and Show in Finder on hover the same way.
- Opening a photo or video reads the media viewer's `blob:` source on the page and pulls it into Swift in 1 MB pieces (`readHeld`); WhatsApp's own Download button is the fallback. The file lands in `MediaCache` (`~/Library/Caches/io.github.ahmetmemiguven.bellcote/Media/<message>/<name>`, at most 1 GB, 7 days since last use, wiped when the QR login screen appears) and opens in QuickTime Player (video) or the default app. A finished download leaves a hidden `.complete` marker, and only marked folders count as cached, so a half-written video is downloaded again instead of opening broken. Documents download into the save folder through `WKDownload`, one at a time (`SerialFetches`); a repeat request for the same message waits for the running one. A document sent from this Mac has no download button on the page, so `download()` clicks the element showing its file name, then the document icon.
- Voice messages (`VoicePlayer`, `VoiceMessageView`) play natively from `MediaCache`. WhatsApp plays them through an `<audio>` that is never on the page, so `BridgeMedia.catchVoice` presses its Play button while `play()` is caught, which keeps the page silent, and reads the element's `blob:` URL. WhatsApp marks a message as played when that element reports `playing`; `voicePlayed` sends that event once Bellcote's playback has really moved. The files are Ogg Opus, which `AVPlayer` plays and `AVAudioPlayer` doesn't.
- Recording a voice message (`VoiceRecorder`, `VoiceRecorderBar`, `WebController+Recording`) drives WhatsApp Web's own recorder, which encodes, uploads and sends it: `voiceStart`, `voicePause`, `voiceResume`, `voiceSend` and `voiceCancel` press its buttons, found by the icon name in `<svg><title>` (the same in every language). The page gets the microphone only while a recording the user asked for is starting (`allowsCapture`), and never the camera. `getUserMedia` is wrapped to keep the stream, so its track shows whether the page is really listening and is stopped on every cancel. Closing the popover pauses the recording.
- Every file written from WhatsApp (cache or save folder) gets the quarantine flag (`Quarantine`), without an origin URL because WhatsApp's media links carry tokens. Copies made by Save or drag keep it.
- Navigation goes through `LinkPolicy`: a clicked link leaves the app only for `http`, `https`, `mailto` and `tel`; the main frame may load only `web.whatsapp.com`, WhatsApp's own domains, `about:` and `blob:`. When WebKit's content process dies, `ContentProcessRecovery` reloads the page up to 3 times a minute, then shows the load failure. A retry of a page that never showed the chat list or the QR code rebuilds the web view: the old WebContent process keeps scripts that failed on a bad network in its memory cache, and every reload in it fails the same way.
- The hidden page runs with `inactiveSchedulingPolicy = .throttle`. WebKit's default would suspend it 8 minutes after the popover closes, and messages would then wait until something woke it (up to 90 minutes in a test page). A throttled page keeps running, and WebKit frees what it can rebuild (garbage, compiled scripts, caches) once, at the 8-minute mark. WebKit exempts a page that changes its title in the background, so `PageTitle` keeps the real title as loaded and sends WhatsApp's title, with the unread count, through the bridge; the web view's own title is still observed as a fallback. WebKit frees memory only once each time the page enters a window, and opening or closing the popover does not count, so `PageTrimPolicy` has `WebController.trim` take the page out of its window for 0.2 s: 10 minutes after the popover closes (WebKit frees nothing in the first 8), then every 30 minutes while it stays closed, never while something is in flight. All of these are public calls. Tried and dropped: WebKit's undocumented suspend calls (same memory, but not needed), JavaScript garbage collection alone (freed nothing), and leaving the page out of the window (the memory came back, and WhatsApp's sound was blocked meanwhile).
- The right-click menu (`MediaContextMenu`) offers open, save, Save As and reveal in Finder. Saves go to the folder chosen in Chats & Media (`AppState.saveFolder`), or Downloads if none is set or it has gone missing; saved copies never overwrite (`video (1).mp4`). Bubbles can be dragged out to Finder as a file promise (`MediaDrag`) that downloads on drop if needed.

### Drag-and-Drop Sending

- `DropOverlay` shows the "drop to send" frame over the chat. `StatusDropSpring` opens the popover when a file is dragged over the menu bar icon, and the popover does not close on resign-active while the mouse button is held. The popover's own outgoing drags and cache files are ignored, so a bubble dropped back is not re-sent.
- `DropPlan` splits the dropped files into a media group (photos, GIFs, HEIC, videos) and a document group, at most 30 each, and refuses folders, unreadable and oversized files with a short reason.
- With "Göndermeden önce sor" on (the default), `SendConfirmCard` shows the chat, each file's Quick Look thumbnail, name and size and anything left out. Return sends, Esc cancels, more drops are added to the card, and a chat switch drops it.
- ⌘V takes the same way: `PasteCatcher` sees the key before the Edit menu does, and `PastedContent` decides between copied files, an image and plain text (left to the text field). Images become temporary files (`PastedImageFiles`), deleted once they are sent or cancelled, and at launch and logout.
- Sending streams each file to the page in base64 chunks. `BridgeMedia.send` opens the composer's attach menu, catches the file input WhatsApp creates, sets the files on it and presses the preview's Send, only once the exact chat title is open. Synthetic drop and paste are fallbacks. Progress and errors show as a small pill above the composer.

### Loading and Page Health

- `LoadingProgress` combines WebKit's `estimatedProgress` with WhatsApp Web's startup screens (read every 500 ms) into three stages: "Giriş yapılıyor…", "Giriş başarılı %N" and "Sohbetler yükleniyor %N". A percent is shown only when one is known. After 20 s with no progress, or on a navigation error, `LoadingStatus` stops its animation and shows "Bağlantı yavaş" or "WhatsApp'a bağlanılamadı" with a "Yeniden dene" button.
- `ReconnectPolicy` retries a stalled or failed load: at once when the network comes back or the Mac wakes, otherwise after 10, 30, 60, 120 and then every 300 s of standing still. Bytes still arriving count as movement. The timed retries leave a signed-in page alone, and also a loaded page on its chats screen, where WhatsApp may be busy with a long first sync; they do nothing while offline.
- While logged in, the bridge posts a health check every 3 s. `SelectorHealth` decides when the chat list, messages or composer are really missing (several misses in a row, and for messages and the composer across more than one chat), and `WebChangedBanner` then offers a reload and a link to report the problem.

### Updates and Releases

- `Updates` wraps Sparkle. It is the only network request outside WhatsApp Web and it is opt-in: it runs only from "Güncellemeleri denetle…" or after the user turns on automatic checks. Builds without `SUPublicEDKey` (local and dry-run builds) disable it.
- `.github/workflows/release.yml` builds, signs, notarizes and publishes a release when a `vX.Y.Z` tag is pushed, and opens a cask update pull request. See [docs/RELEASING.md](docs/RELEASING.md).


### Menu Bar Status Item

- **Unread count:** the page title (`(3) WhatsApp`) gives the number of unread *chats* (`WebController.unreadCount`). `BadgeCounter` turns it into the number shown in the menu bar: it resets to 0 when the popover opens and then counts every new message that arrives while the popover is closed, including several from the same chat. If the title count drops (read on another device), notification counts are dropped and the title difference is used.
- **Notification modes:** `MenuBarPresentation.make` maps the mode and the badge count to a title, an accent tint, or an avatar stack. Badge shows the count (99+ cap). Label shows the sender's first name for 6 seconds after a message, then the count. Fill tints the icon with the accent colour. Avatar shows the latest 5 senders since the popover was last opened.
- **Avatar stack:** each avatar overlaps the previous one by 50% (18 pt avatars, at most 54 pt wide). A sender who writes again moves to the top, even after being pushed out. Avatars without a photo are drawn with initials. Hovering over an avatar or scrolling horizontally brings it to the front; because a menu bar app is usually inactive, mouse moves are read through global and local event monitors as well as a tracking area. The monitors run only while two or more avatars show (`updateMoveMonitors`). Clicking the focused avatar (or the only one) opens the popover on that chat. `AvatarStackLayout` holds the hit-testing and draw-order rules.

### Notifications and Sound

- A new message updates the status item. Notification Center banners are opt-in (`AppState.systemNotifications`, off by default, toggled in Settings → Notifications): `SystemNotifier` asks macOS for permission the first time, posts silent banners grouped per chat, leaves out the message text when `notificationPreviews` is off, and opens the chat when a banner is clicked.
- WhatsApp Web's own notification sound is played while the popover is closed. `Bridge` overrides `HTMLMediaElement.play`: when the popover is closed, the sound is decoded and played through WebAudio instead of a media element, so WhatsApp never shows up in macOS Now Playing. When the popover closes, all playing media is paused, including detached `new Audio()` elements.
