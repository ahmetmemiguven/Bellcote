# Bellcote — Visual Design & UI Specification (design.md)

This document defines the visual design principles for Bellcote, a 100% native Swift / SwiftUI macOS menu bar application with a built-in Settings window.

## 1. Visual Identity & Liquid Glass

- **Full-Surface Liquid Glass:** The entire main popover window is wrapped in macOS Liquid Glass material. The color and light of the active desktop wallpaper (such as a deep crimson wallpaper tint) refract through the glass, giving the interface depth and atmosphere.
- **Theme Support:**
  - By default, the app follows the system appearance (Light / Dark) and live desktop wallpaper refraction.
  - Users can optionally lock a specific light, dark, or custom accent glass tint via the Settings window.
- **Layer Separation & Readability:** Regardless of how vibrant or dark the underlying wallpaper is, message bubbles, unread count badges, and timestamps remain crisp and legible through a secondary translucent glass layer and high-contrast typography.

## 2. Window Structure (Dynamic Popover & Settings Window)

- **Menu Bar Popover:** A compact popover window anchored directly beneath the menu bar icon with smooth, rounded corners.
- **Fixed Width, Dynamic Height:** The popover maintains a fixed, compact column width while its height dynamically adapts in measured proportions to the active chat stream, search mode, or media previews.
- **Dock-Hidden Lifecycle:** Bellcote operates as a background/menu bar accessory (`LSUIElement`) without occupying space in the Dock, while still allowing its independent Settings window to open and close on demand (⌘, or via the popover settings button).

## 3. Top Bubble Strip & Search Morph

- **Contact & Group Bubbles:** Circular profile avatars arranged horizontally along the top edge of the popover.
- **Content Ordering:** A hybrid of pinned chats and recent active chats. Pinned chats remain anchored on the left, while recent active chats update dynamically as new messages arrive.
- **Unread Message Badges:** Each bubble displays a high-contrast numeric unread badge (1, 4, 9+) on its corner.
- **Search / New Chat (`+`) Transition:**
  - A `+` (or search) button sits at the right end of the top strip.
  - Clicking `+` hides the contact bubbles and replaces them in-place with a search input field (and a filtered contact/chat list directly below).
  - Selecting a chat or closing search restores the bubble strip.

## 4. Chat Stream & Message Components

All conversation items follow a classic right-aligned (outgoing) / left-aligned (incoming) rhythm.

- **Text Bubbles:**
  - Softly rounded glass bubbles.
  - Outgoing messages align right (slightly tinted/darker glass layer); incoming messages align left (neutral translucent glass layer).
  - Timestamps and read checkmarks sit compactly in the bottom-right corner of each bubble.
- **Photos & Videos:**
  - Right/left-aligned media previews with rounded corners.
  - Timestamps and read checkmarks sit over a subtle dark translucent pill in the bottom corner for consistent legibility.
  - Clicking a photo or video opens it in a viewer panel docked to the left of the popover (right if there is no room, over it if neither side fits). The panel has the popover's glass and its full height (720 pt, less on a small screen) even beside a short chat's smaller popover, with the top edges lined up, zooms photos with a pinch or double-click, plays videos with the system controls, and steps through the chat's photos and videos with ‹ › or ←/→. Esc or ✕ closes it; it closes with the popover and when the chat changes. With "Fotoğraf ve videoları Bellcote'ta aç" off, videos play in QuickTime Player and photos open in the default app. Hovering reveals quick Save / Reveal in Finder buttons, the same style as on file cards.
- **Stickers:**
  - Rendered right/left-aligned directly on the Liquid Glass canvas with no enclosing bubble box.
  - Timestamps and checkmarks sit inside a small translucent pill at the outer bottom corner of the sticker.
- **File Sharing:**
  - Right/left-aligned compact glass cards matching the width constraints of standard message bubbles.
  - Displays the file type icon, file name, and file size; hovering reveals quick Open / Reveal in Finder actions.
- **Drag & Drop Visual Feedback:**
  - Dragging photos, videos, or files over the window reveals a luminous dashed glass frame over the chat area with a "Drop to send" overlay.
  - After the drop, a glass confirmation card above the composer shows the chat, each file's thumbnail, name and size, with Gönder (Return) and Vazgeç (Esc). It can be turned off in Settings → Chats & Media.
  - Images and files pasted with ⌘V appear on the same card.

## 5. Menu Bar Icon & Notification Modes

How the menu bar icon reacts to incoming notifications can be configured in the Settings window; all four modes are included as built-in features:

1. **Minimal Badge / Dot:** Preserves the icon outline and displays a small notification dot or unread count badge (1, 4, 9+) on the corner.
2. **Icon + Sender / Short Label:** Slides out a compact pill next to the icon displaying the sender's name or a short summary ("Mervan", "3 new", etc.) when a message arrives, collapsing back to the compact icon after a moment or once opened.
3. **Icon Fill & Accent Shift:** Uses a thin outlined icon when idle and switches to a filled or custom accent / Liquid Glass tinted icon while unread messages are pending.
4. **Contact Avatar Stack:** Replaces the generic menu bar icon with the miniature circular avatars of the latest five senders since the popover was last opened, each overlapping the previous one by half. Hovering or scrolling brings one to the front, and clicking it opens that chat.

## 6. Built-In Window: Bellcote Settings

A separate two-column macOS window inside the single `.app` bundle, dedicated to theme and visual customization (accessible even while the app has no Dock icon).

- **Left Sidebar (Categories):**
  - Appearance — Görünüm (Light/Dark/System mode, glass density slider, tint, outgoing bubble tint: green / glass tint / neutral, also used by outgoing file cards and photo captions; photos and stickers stay boxless; animation character A / B)
  - Notifications — Bildirimler (menu bar icon: all 4 notification modes, message preview next to the icon, Notification Center banners, trackpad haptics)
  - Chats & Media — Sohbetler ve Medya (strip ordering: pinned first / unread first, unread badge: count / dot / hidden, media viewer, keep opened media / Clear Now, confirm before sending, save folder with Change… / Show in Finder / Back to Downloads)
  - Keyboard — Klavye (global shortcut picker, list of popover shortcuts)
  - Account & System — Hesap ve Sistem (Log Out of WhatsApp, launch at login, screen-off pause, loading percent, Sparkle update controls)
  - Help: How to Use — Nasıl Kullanılır (illustrated guide) and About & Support — Hakkında ve Destek (version, GitHub repository link, privacy policy, voluntary donation card)
- **No separate preview:** An open popover stays open beside the Settings window (it opens next to the popover when it would overlap), so theme, Liquid Glass, tint, bubble and menu bar changes show in the popover and the menu bar themselves, at once.

## 7. Animation Approaches (For Prototype A/B Testing)

Leveraging SwiftUI and Liquid Glass morphing and materialize capabilities, two distinct animation characters will be built and tested side-by-side in the prototype:

- **Option A — Calm & Measured Bounce / Shimmer:** A subtle spring bounce on new messages/badges paired with a brief light shimmer across the glass surface.
- **Option B — Fluid & Smooth Slide:** Bounce-free, liquid-like morphing and smooth position/size transitions.

Both are built and can be switched in Settings → Appearance; the popover uses the new style for its next transition. B is the default until the comparison picks one; Reduce Motion replaces both with a crossfade.

## 8. Logo & Icons

- **Logo:** A monochrome "popover under the menu bar" mark: a bar line on top, a rounded chat bubble hanging below it on a small arrow, and three typing dots inside. It deliberately avoids WhatsApp's mark (no phone handset, no round green bubble, no WhatsApp green).
- **Menu bar:** The logo is an 18 pt black template image (`Resources/StatusIcon.png` and `@2x`), tinted by macOS for light and dark menu bars. `bar-popover-filled` is its filled twin, drawn for the unread state but not used by the app yet: today notification mode 3 tints the outline logo with the accent colour instead.
- **App icon:** `Resources/AppIcon/AppIcon.icon` is an Icon Composer document using the same glyph with Liquid Glass: dark on light, light on dark. `build.sh` compiles it with `actool`.
- **How it was made:** The logo and icons were drawn with the [draw-icons](https://github.com/ronykax/skills) agent skill. The style rules (stroke, corners, grid, sizes) live in `icons.yaml`, and every new icon must follow them. See AGENTS.md §6.
