# Bellcote — Development Roadmap (ROADMAP.md)

This document outlines the planned visual and functional milestones for Bellcote from the current Alpha build to public open-source releases.

Checked items are implemented in the code today. Notes in *italics* say where the code differs from the plan.

## Phase 0 — Alpha (Current Baseline)

- [x] Core popover window anchored to the macOS menu bar.
- [x] Top horizontal contact/group bubble strip.
- [x] Basic text messaging stream and desktop wallpaper refraction.
- [x] Completion of [design.md](design.md), [AGENTS.md](AGENTS.md), [ARCHITECTURE.md](ARCHITECTURE.md), and core visual specifications.

## Phase 1 — Liquid Glass & Core UI Overhaul

- [x] **Full-Surface Liquid Glass:** Native SwiftUI Liquid Glass across the entire popover with wallpaper refraction and high-contrast inner glass bubbles. *One `NSGlassEffectView` behind the whole popover, `.glassEffect` on message bubbles, the composer and the search field.*
- [x] **Dynamic Popover Sizing:** Fixed-width window that smoothly adapts its height to content and state changes. *420 pt wide, 360…720 pt tall (`PopoverHeight`); the login screen and chat loading use the full height.*
- [x] **Hybrid Bubble Strip:** Combined pinned + recent active chats with unread message count badges (1, 4, 9+). *Up to 12 bubbles, pinned first; unread chats beyond the cap are appended. Badges cap at 99+.*
- [x] **`+` Search Morph:** Clicking `+` hides contact bubbles and transitions into a search input field with live filtered results. *Also ⌘F, which closes search again when pressed a second time; Return or click opens a result, Esc/✕ closes.*

## Phase 2 — Rich Media, Stickers & File Sharing

- [x] **Drag & Drop Sharing:** "Drop to send" glass overlay and direct upload when dragging photos, videos, or files onto the popover. *`DropOverlay` shows the dashed glass frame; `DropPlan` sends photos and videos through WhatsApp's media preview and everything else as documents (up to 30 per batch, folders and oversized files are refused). Dragging a file over the menu bar icon opens the popover (`StatusDropSpring`). A confirmation card (`SendConfirmCard`) shows the chat, thumbnails, names and sizes before anything is sent; it can be turned off with "Show a confirmation card before sending".*
- [x] **Boxless Stickers:** Right/left-aligned stickers rendered directly on the Liquid Glass canvas with a translucent timestamp/checkmark pill. *Animated (lottie) stickers show as a still frame of the animation; playing them is a follow-up.*
- [x] **File Cards:** Right/left-aligned glass cards showing file icon, name, and size with hover actions to open or reveal in Finder.
- [x] **Photos & Videos:** Full-resolution thumbnails built off the page's main thread. Clicking a photo or video opens it in a Liquid Glass viewer beside the popover (pinch to zoom, double-click to fit, the system video controls, ←/→ through every photo and video in the chat, including album frames past the first four); with "Open photos and videos in Bellcote" off, a video opens in QuickTime Player and a photo in the default app. Hovering a photo or video tile shows Save and Show in Finder buttons; the right-click menu offers Open, Save, Save As… and Show in Finder, and any media bubble can be dragged out to Finder or the desktop. Downloads go to a local cache (`MediaCache`, 1 GB / 7 days, cleared on logout).
- [x] **Voice Messages:** The bubble has a play button, a seek bar and the length. Playing one marks it as played for the sender; closing the popover pauses it. With nothing typed, the send button records one: pause, go on, delete or send.
- [x] **Older messages:** WhatsApp Web keeps only the newest messages of a reopened chat and empties the bubbles of rows outside its own viewport. "Earlier messages" at the top of the chat, or scrolling to the top, makes the page load older ones (`OlderMessages`, `loadOlder` in the bridge), and the bridge remembers every row it has read so emptied rows stay in the popover. Media actions bring an emptied row into view first.
- [x] **Real loading progress:** The top bar follows WhatsApp Web's own startup screens ("Signing in…", "Signed in %N", "Loading chats %N") and shows "Slow connection" with a "Try again" button when loading stalls (`LoadingProgress`).
- [x] **"WhatsApp Web changed" banner:** When a core part of the page (chat list, messages, composer) keeps going missing, a banner says so instead of showing an empty list (`SelectorHealth`, `Selectors`).

## Phase 3 — Menu Bar Notification Modes & Animation A/B Testing

- [x] **4 Menu Bar Notification Modes:** *Picked from the right-click menu ("Notification Mode") and saved in `UserDefaults`.*
  1. Minimal Badge / Dot
  2. Icon + Sender / Short Label
  3. Icon Fill & Accent Shift
  4. Pinned Contact Avatar Morph *(built as a stack of the latest 5 senders since the popover was last opened, not pinned contacts; see below)*
- [x] **Two animation characters:** Mode A (Calm Bounce & Shimmer) and Mode B (Fluid & Smooth Slide) both stay as a user setting (decided 2026-12-21). *Both are built (`Motion`) and can be switched in the Customization window (Appearance) and show in the open popover; Reduce Motion falls back to a crossfade. B is the default.*
- [x] **Menu bar badge counter:** Resets when the popover opens and counts every new message that arrives while it is closed, including several from the same chat (`BadgeCounter`).
- [x] **Avatar stack interactions:** Hovering or horizontally scrolling over the stack brings an avatar to the front; clicking it opens the popover on that chat. A repeat sender moves to the top of the stack.
- [x] **Menu-bar-first notifications:** Notification Center banners only if you turn them on. New messages show in the menu bar, and WhatsApp Web's own notification sound plays through WebAudio while the popover is closed, so WhatsApp never appears in Now Playing.
- [x] **Logo & app icon:** Monochrome menu bar logo (`Resources/StatusIcon.png`, sources in `Resources/Icons/`) and a Liquid Glass app icon from an Icon Composer document (`Resources/AppIcon/AppIcon.icon`).

## Phase 4 — Built-In Customization Window & Distribution Pipeline

- [x] **Customization Window:** Two-column settings window inside `Bellcote.app` (the app shows in the Dock while it is open) where changes show in the real popover, which stays open beside it. *Opens with ⌘,, the popover's gear or the right-click menu. Sections: Appearance, Notifications, Chats & Media, Keyboard, Account & System, plus How to Use and About & Support.*
- [x] **Instant State Sync:** Zero-latency `@Observable` state updates between Customization and the menu bar popover. *`AppearanceSync` applies theme, glass tint and density to the running popover as they change; no restart.*
- [x] **Signed & Notarized Release Pipeline:** Pushing a `vX.Y.Z` tag builds a universal app, signs it with Developer ID, notarizes and staples it, publishes the `.dmg`, `.zip`, `SHA256SUMS.txt` and a signed Sparkle `appcast.xml`, and opens a pull request for the Homebrew Cask (`.github/workflows/release.yml`, [docs/RELEASING.md](docs/RELEASING.md)). Opt-in Sparkle updates and an agent-friendly install command are in the README, and the support card links to Buy Me a Coffee.
- [x] **First Public Release:** Released on GitHub Releases and the Homebrew cask (`v1.0.2`).
- [x] **Keyboard & save folder settings:** The Customization window has Media & Sending (send confirmation, save folder) and Keyboard (global shortcut picker, popover shortcut list) sections, and General & Support holds the loading-percent toggle and the Sparkle controls. Save, Show in Finder, Save As and document downloads use the chosen folder and fall back to Downloads if it is missing.
