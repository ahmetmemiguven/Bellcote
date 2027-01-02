<p align="center">
  <img src="docs/images/app-icon-256.png" width="128" height="128" alt="Bellcote app icon">
</p>

<h1 align="center">Bellcote</h1>

<p align="center">
  <strong>WhatsApp in your Mac's menu bar.</strong><br>
  Read and reply in one click, without a browser tab or a window, in a native SwiftUI and Liquid Glass popover.
</p>

<p align="center">
  <a href="https://github.com/ahmetmemiguven/Bellcote/releases/latest"><img src="https://img.shields.io/badge/Download_for_macOS-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS" height="36"></a>
</p>

<p align="center">
  <a href="https://github.com/ahmetmemiguven/Bellcote/releases/latest"><img src="https://img.shields.io/github/v/release/ahmetmemiguven/Bellcote?label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-26%20Tahoe%2B-blue?logo=apple" alt="Requires macOS 26 Tahoe or later">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white" alt="Swift and SwiftUI">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/ahmetmemiguven/Bellcote" alt="MIT License"></a>
</p>

<p align="center">
  Free and open source · No telemetry · Signed and notarized · English and Turkish
</p>

<p align="center">
  <img src="docs/images/demo.webp" width="800" alt="Bellcote in action: the popover opens from the menu bar, a reply is sent, another chat becomes the header, a message gets a heart and a voice message is recorded">
</p>

Bellcote is a lightweight macOS menu bar client. It runs WhatsApp Web hidden in the background and shows your chats in a 100% native Swift and SwiftUI popover, so WhatsApp is always one click away without a browser tab. It stays out of the Dock (it shows there only while its Settings window is open). There is no telemetry: apart from WhatsApp's own traffic, the only request Bellcote makes is the update check, and only when you ask for it.

**Quick install** (macOS 26 or later): download the dmg from [Releases](https://github.com/ahmetmemiguven/Bellcote/releases/latest), or use Homebrew:

```bash
brew tap ahmetmemiguven/bellcote https://github.com/ahmetmemiguven/Bellcote
brew install --cask ahmetmemiguven/bellcote/bellcote
```

Then scan the QR code once from the popover. See [Installation](#-installation) for details.

## ✨ Highlights

- **Liquid Glass popover** that refracts your wallpaper, with a fixed width and a height that follows its content.
- **Bubble strip** of pinned and recent chats with unread badges. Press `+` to turn it into a search field.
- **Full messaging:** text, photos, videos, albums, stickers and files, replies with a two-finger swipe, @mentions in groups, clickable links and older messages on demand.
- **Drag and drop to send.** A confirmation card shows the recipient and the files before anything is sent.
- **Built-in media viewer** for photos and videos, with zoom, Save and Show in Finder.
- **4 menu bar notification modes**, from a minimal dot to a stack of the latest senders' avatars.
- **Keyboard first:** a global shortcut (⌃⌥W), ⌘1…⌘9 for chats, ⌘F for search.
- **Recovers on its own** when WebKit's page stops, the network comes back or the Mac wakes.
- **Light when you're away:** WhatsApp Web pauses while the screen is off or locked and comes back signed in.
- **Private by design:** no telemetry, Notification Center banners only if you turn them on, and updates are checked only when you ask.

<table>
  <tr>
    <td align="center"><img src="docs/images/popover.webp" width="380" alt="The Bellcote popover under the menu bar icon, showing the chat strip and a group chat with a reply, a PDF and a photo album"><br><sub>Replies, files and albums</sub></td>
    <td align="center"><img src="docs/images/popover-media.webp" width="380" alt="A group chat with a photo album, a sticker, and the Reply and React capsule beside a message"><br><sub>Photos, albums and stickers</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/popover-light.webp" width="380" alt="The popover in light mode"><br><sub>Light mode</sub></td>
    <td align="center"><img src="docs/images/search.webp" width="380" alt="The chat strip turned into a search field with the chat list below"><br><sub>Press + to search</sub></td>
  </tr>
</table>

<p align="center">
  <img src="docs/images/menubar-avatar-preview.webp" width="470" alt="The menu bar icon turned into the sender's avatar, next to the start of a new message"><br>
  <img src="docs/images/menubar-avatar-stack.webp" width="470" alt="The menu bar icon as a stack of the latest senders' avatars"><br>
  <sub>A new message with the sender's avatar, and the avatar stack</sub>
</p>

<details>
<summary><strong>All features</strong></summary>

### Popover and chats

- **Full-surface Liquid Glass:** the whole popover uses macOS Liquid Glass material, while messages and badges stay legible on any wallpaper.
- **Dynamic sizing:** the popover sits under the menu bar icon with a fixed column width and a content-aware height.
- **Pinned and recent bubble strip:** switch between chats with unread badges, or press `+` to morph the strip into a live search field. The open chat leads the strip as a glass capsule with its name, "typing…" and ×.
- **Rich messages:** text bubbles, full-resolution photo and video thumbnails, photo albums as a 2×2 grid with a +N count, boxless stickers (animated stickers show as a still frame), voice messages you can play, seek in and record, and compact file cards, with the first page shown on PDFs. Documents you sent from this Mac open too.
- **Reply:** swipe a bubble right with two fingers, or rest the pointer on it for the Reply and React capsule, or use the right-click menu or the VoiceOver action. A reply bar above the composer shows the quoted message.
- **Emoji reactions:** reactions show on the bubble. Click React in the capsule beside a message, or right-click it → **React**, to add yours (👍 ❤️ 😂 😮 😢 🙏); the same emoji again takes it back.
- **@mentions:** in a group chat, type @ and the start of a name to pick a member from the list above the composer (↑/↓, Return or Tab picks, Esc closes). It goes out as a real WhatsApp mention, so the person is notified; if a name can't be found in the group, nothing is sent and your text stays.
- **Clickable links:** links in messages and photo captions open in your default browser. The right-click menu and VoiceOver actions also offer Open Link and Copy Link.
- **Older messages:** scroll to the top, or click **Earlier messages**, to load older messages from WhatsApp. A chat holds up to 2,000 rows and says when it goes no further back. While you read further up, a pill shows the day, and **Scroll to latest** counts new messages and takes you back down.
- **Automatic recovery:** a load that failed or stalled while offline is retried when the network comes back or the Mac wakes; on a network that is only slow, it is retried with growing pauses. If WebKit's page process stops, WhatsApp Web reloads on its own (Retry appears only if it keeps stopping). Under memory pressure Bellcote frees WebKit's cache and decoded avatars and keeps you signed in.
- **Pause while away:** when the screen has been locked, the display asleep or another user in front for a minute, Bellcote closes the hidden WhatsApp Web page, so it uses almost no memory or CPU. It comes back in the background when you return, still signed in and without a QR code, and messages that arrived meanwhile don't set off banners, haptics or sounds. Nothing pauses while a send, upload, download or logout is in flight. On by default; turn it off in Settings → Account & System.

### Media and sending

- **Drag-and-drop sending:** drop photos, videos or files on the popover, or drag them over the menu bar icon to open it first. A glass card shows who gets them, with thumbnails, names and sizes; Return sends and Esc cancels. Turn the card off in Settings → Chats & Media (**Show a confirmation card before sending**).
- **Paste to send:** press ⌘V with a screenshot, a copied image or files copied in Finder, and they appear on the same card. If the clipboard also holds text, as with cells from a spreadsheet, the text is pasted.
- **Separate photo and document buttons:** the photo button sends images and videos as media; the paperclip sends any file as a document, so photos keep their original size.
- **Media viewer:** a photo or video you click opens in a viewer beside the popover. Pinch to zoom, double-click to zoom in or back to fit, and in an album use ‹ › or ←/→ to move through its photos, including those past the first four. Save, Show in Finder and Open in Preview or QuickTime sit in its toolbar. To open them in Preview and QuickTime Player instead, turn off **Open photos and videos in Bellcote** in Settings → Chats & Media.
- **Save and drag out:** hover a photo or video for Save, or a file card for Open and Show in Finder; right-click for **Save As…** and the rest, or drag a bubble straight to Finder or the desktop. Saved files go to Downloads or a folder you pick in Settings → Chats & Media. Downloaded media stays in a local cache that is capped and cleared when you log out; Settings → Chats & Media can clear it now or stop keeping it.

<p align="center"><img src="docs/images/media-viewer.webp" width="640" alt="A photo from an album open in the media viewer beside the popover"></p>

### Menu bar and notifications

- **4 notification modes:** minimal badge or dot, sender label pill, icon fill or accent shift, or an avatar stack of the latest senders. Right-click the menu bar icon → **Notification Mode**.
- **Menu bar glass:** the icon, its message preview and the avatars sit in one clear glass pill. New senders fly in as a glass drop, and the popover pours out of the icon. Reduce Motion and Reduce Transparency turn this off; with several displays the icon stays plain.
- **Avatar stack:** the latest five senders overlap in the menu bar. Hover or scroll over the stack to bring one to the front, and click it to open the popover on that chat.
- **Quiet notifications:** new messages show up in the menu bar, with WhatsApp's own sound played through WebAudio, so WhatsApp never appears in Now Playing. Notification Center banners are off unless you turn them on in Settings → Notifications. Banners are silent, grouped per chat, follow Focus, can hide the message text, open the chat when clicked and take a reply: the popover opens on that chat to send it, then closes again.
- **Message preview:** when a message arrives while the popover is closed, the menu bar icon widens for a few seconds to show the sender and the start of the message, up to 8 characters each. In avatar mode the avatar of a known chat already says who wrote, so the message shows alone, up to 16 characters. Click it to open that chat. If macOS would hide the wider icon in a crowded menu bar (next to the notch), Bellcote drops the preview so the plain icon stays on screen. Turn it off or pick 3, 5, 8 or 12 seconds in Settings → Notifications.
- **Trackpad haptics (optional):** feel a tick on a Force Touch trackpad when a message arrives. Pick the pattern and strength in Settings → Notifications. Off by default.
- **Right-click menu:** Refresh, Launch at Login, Notification Mode, Shortcut, Check for Updates…, Settings…, How to Use Bellcote, Copy Diagnostic Info, Log Out of WhatsApp… and Quit.

<p align="center">
  <img src="docs/images/menubar-badge.webp" width="470" alt="Badge mode: the unread count next to the icon"><br>
  <img src="docs/images/menubar-icon-fill.webp" width="470" alt="Icon fill mode: the icon in the accent colour"><br>
  <img src="docs/images/menubar-preview.webp" width="470" alt="Outside avatar mode, a new message shows next to the icon with the sender"><br>
  <sub>Badge and icon fill modes, and a new message next to the icon outside avatar mode</sub>
</p>

### Keyboard and accessibility

- **Keyboard first:** open or close the popover from anywhere with ⌃⌥W (change it or turn it off in Settings → Keyboard, or under **Shortcut** in the menu bar icon's right-click menu). Jump to the Nth chat in the strip with ⌘1…⌘9, search with ⌘F (press it again to close) and the arrow keys plus Return, send with Return or ⌘↩, and press Esc to close search and then the popover.
- **Accessible:** VoiceOver reads the menu bar unread count and latest sender, chat bubbles, messages and search results. Media and link actions are available as VoiceOver actions. Reduce Motion and Increase Contrast are respected.

### Settings window (⌘,)

While it is open, Bellcote also shows in the Dock and gets its app menus. Every change applies to the running popover at once; an open popover stays open beside the window, so you see each change there. Five settings sections, plus How to Use and About & Support:

- **Appearance:** theme, Liquid Glass density and tint, outgoing bubble color.
- **Notifications:** menu bar icon mode, the message preview next to the icon (on or off, 3–12 seconds), optional Notification Center banners and trackpad haptics.
- **Chats & Media:** strip order, unread badge, media viewer, keeping or clearing opened photos and videos, send confirmation, microphone access for voice messages, save folder.
- **Keyboard:** the global shortcut.
- **Account & System:** Log Out of WhatsApp, launch at login, pausing while the screen is off or locked, loading percentage, updates.
- **How to Use:** a short illustrated guide to every part of the app.
- **About & Support:** version, GitHub repository, privacy policy and the donation link.

<table>
  <tr>
    <td align="center"><img src="docs/images/settings-appearance.webp" width="400" alt="Settings window: Appearance"><br><sub>Appearance</sub></td>
    <td align="center"><img src="docs/images/settings-notifications.webp" width="400" alt="Settings window: Notifications"><br><sub>Notifications</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/settings-chats-media.webp" width="400" alt="Settings window: Chats & Media"><br><sub>Chats & Media</sub></td>
    <td align="center"><img src="docs/images/settings-keyboard.webp" width="400" alt="Settings window: Keyboard"><br><sub>Keyboard</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/settings-account.webp" width="400" alt="Settings window: Account & System"><br><sub>Account & System</sub></td>
    <td align="center"><img src="docs/images/settings-guide.webp" width="400" alt="Settings window: How to Use"><br><sub>How to Use</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/settings-about.webp" width="400" alt="Settings window: About & Support"><br><sub>About & Support</sub></td>
  </tr>
</table>

</details>

## ⚡ Light on your Mac

Bellcote keeps a full WhatsApp Web page alive in the background, so most of the work goes into making that page do less and keeping the native popover cheap to draw, without getting in the way of WhatsApp itself.

**What WhatsApp Web doesn't have to do**

- **A narrow page.** WhatsApp's chat list panel is moved off-screen and its icon rail (Chats, Status, Channels) is removed, so the visible page is just the open chat in a narrow column.
- **The page never re-lays out on resize.** The hidden web view has a fixed size. When the popover grows or shrinks with its content, only the native views change.
- **Only what's needed is read.** Bellcote reads at most 30 chats from the list and watches only the open chat, for the few attributes it needs. Changes are batched, and the chat list and messages are passed to the app only when they differ from the last time.
- **Bounded caches.** Up to 2,000 rows per chat, 120 thumbnails in memory, and a media cache capped at 1 GB and 7 days that is cleared when you log out.
- **Trims itself.** While the popover stays closed, WebKit frees what the hidden page can rebuild, about 10 minutes after it closes and then every half hour. The page stays connected and alerts keep arriving. In our measurements that took 120–230 MB (16–20%) off a page of 770–1,190 MB.
- **Sleeps when you're away.** After a minute with the screen locked, the display asleep or another user in front, the hidden page is closed and comes back when you return, still signed in (see [Pause while away](#popover-and-chats); on by default). Under memory pressure Bellcote frees caches that rebuild on their own.

**A popover that is cheap to draw**

- The message list draws only the newest 80 rows (up to 120 while you scroll back) instead of the whole chat.
- Reply arrows and hover buttons are created only while they are visible, and the popover's height comes from its content without measuring the whole list on every layout pass.
- In a measured 550-message chat, scrolling keeps to about 60 frames a second, and Bellcote uses about half as much CPU while you scroll as it did before.

**Low risk by design**

- Bellcote doesn't block, change or replay WhatsApp's network traffic and doesn't touch its protocol. Its page script only rearranges the layout, reads what is on the page, sends through WhatsApp's own composer, and routes notifications and sounds to the native app.
- Your session, cookies and IndexedDB are never cleared to save memory, so you stay signed in. Nothing pauses while a send, upload, download or logout is in flight.
- The page is told it is focused only while the popover is open, so messages that arrive in the background stay unread on your phone.
- The hidden web view can't be sent away from WhatsApp, and links open in your browser.

[ARCHITECTURE.md](ARCHITECTURE.md) has the details.

## 📦 Installation

Bellcote is free and open source. It needs **macOS 26 (Tahoe) or later** and runs on Apple silicon and Intel Macs. Install it from GitHub Releases or with Homebrew; both give you the same signed and notarized app.

On first launch, scan the WhatsApp Web QR code from the popover once; the session is kept.

### Download

Download `Bellcote-<version>.dmg` (or `.zip`) from [GitHub Releases](https://github.com/ahmetmemiguven/Bellcote/releases/latest). Every release is signed with a Developer ID and notarized by Apple. Open the dmg, drag `Bellcote.app` into `Applications` and launch it; it appears in the menu bar, not in the Dock. `SHA256SUMS.txt` next to the files lets you check the download.

**Tell your agent:**

```text
Install the latest Bellcote release from https://github.com/ahmetmemiguven/Bellcote/releases/latest using the command under "Advanced: install from the command line" in https://github.com/ahmetmemiguven/Bellcote#readme. It downloads the .zip, extracts it into /Applications, checks it with `spctl` and opens the app only if that check passes. Bellcote needs macOS 26 or later; if this Mac has an older version, stop and tell me.
```

### Homebrew

This repository is its own tap. Tap it once, then install the cask:

```bash
brew tap ahmetmemiguven/bellcote https://github.com/ahmetmemiguven/Bellcote
```

```bash
brew install --cask ahmetmemiguven/bellcote/bellcote
```

Update with `brew upgrade --cask bellcote`. Bellcote is not in the official Homebrew cask list, so install it by its full name after the tap above: Homebrew refuses casks from third-party taps until you trust them, and installing by the full name trusts only this cask.

**Tell your agent:**

```text
Install Bellcote with Homebrew: run `brew tap ahmetmemiguven/bellcote https://github.com/ahmetmemiguven/Bellcote`, then `brew install --cask ahmetmemiguven/bellcote/bellcote`, then open Bellcote from /Applications. Bellcote needs macOS 26 or later; if this Mac has an older version, stop and tell me.
```

### Updates

Right-click the menu bar icon → **Check for Updates…** checks GitHub for a newer signed release (via [Sparkle](https://sparkle-project.org)) and installs it. Nothing is checked unless you ask, or turn on **Check for Updates Automatically** in the same menu (or **Check automatically** in Settings → Account & System). Homebrew users can keep using `brew upgrade`.

### Permissions and privacy

Bellcote asks for no invasive system permissions. It keeps data on your Mac and sends no telemetry. It posts Notification Center banners only if you turn them on, and macOS asks for permission the first time. See [PRIVACY.md](PRIVACY.md) for what it stores and sends.

Links in chats open only when they are web, email or phone links, and the hidden web view cannot be sent away from WhatsApp. Files you download from WhatsApp get macOS's quarantine flag, as Safari's downloads do, so Gatekeeper checks an app or installer before it opens. To log out and remove your session, right-click the menu bar icon → **Log Out of WhatsApp…**.

<details>
<summary><strong>Advanced: install from the command line</strong></summary>

For scripts, and the command the Download prompt above points agents to. A file downloaded with `curl` gets no quarantine flag, so Gatekeeper does not check it on first launch; the `spctl` line does that check by hand and stops if it fails.

```bash
curl -fL -o /tmp/Bellcote.zip \
  "$(curl -fsSL https://api.github.com/repos/ahmetmemiguven/Bellcote/releases/latest \
    | grep -o '"browser_download_url": *"[^"]*\.zip"' | cut -d'"' -f4)" \
  && ditto -x -k /tmp/Bellcote.zip /Applications \
  && spctl --assess --type execute -vv /Applications/Bellcote.app \
  && open /Applications/Bellcote.app
```

</details>

## 💬 Support & Troubleshooting

- **Bug reports and feature ideas:** open an issue on [GitHub Issues](https://github.com/ahmetmemiguven/Bellcote/issues) with your macOS version and steps to reproduce. Right-click the menu bar icon → **Copy Diagnostic Info** and paste it into the report: it holds the app and macOS versions, memory use, missing WhatsApp Web parts and recent crash report names, nothing from your chats.
- **Menu bar icon hidden by the notch:** if your menu bar is crowded, hold Command (⌘) and drag the Bellcote icon closer to the right side.
- **Blank or stuck popover:** right-click the menu bar icon → **Refresh** reloads WhatsApp Web.
- **“WhatsApp Web changed” banner:** WhatsApp changed its page and Bellcote can't read part of it. Please open an issue with the diagnostic info.

## 🛠️ Development

- [design.md](design.md): visual design language, Liquid Glass rules and UI component specifications.
- [ARCHITECTURE.md](ARCHITECTURE.md): single-app lifecycle, shared `@Observable` state and the local WhatsApp Web bridge.
- [AGENTS.md](AGENTS.md): coding standards and architectural guardrails for contributors and AI coding agents.
- [CONTRIBUTING.md](CONTRIBUTING.md): issue reporting and contribution guidelines.
- [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md): how we treat each other in issues and pull requests.
- [SECURITY.md](SECURITY.md): how to report a security problem privately.
- [ROADMAP.md](ROADMAP.md): planned milestones.
- [CHANGELOG.md](CHANGELOG.md): what changed in each version.
- [PRIVACY.md](PRIVACY.md): what the app stores on your Mac, what it sends over the network and how to remove it.

### Building from source

For contributors. You need macOS 26 and Xcode 26: the build uses the macOS 26 SDK, plus `actool` and `xcstringstool`, which come only with full Xcode, not the Command Line Tools.

```bash
swift test               # run the unit tests
./build.sh               # build Bellcote.app (release)
./build.sh --debug       # debug build with Web Inspector and the developer evaluation tool
./build.sh --bench       # optimized build with the developer tools, for measuring scrolling
./build.sh --install     # build, copy to /Applications and launch
```

`./build.sh --install` quits a running Bellcote and replaces the copy in `/Applications`, including one installed from a release or Homebrew. The local build is signed with your own identity (or ad-hoc), not the release's Developer ID.

**Localization:** English is the source language and Turkish is the shipped translation. Strings live in `Resources/Localization/Localizable.xcstrings`; see [AGENTS.md](AGENTS.md) §5 before adding UI text.

## ⚖️ License & Disclaimer

Bellcote is released under the [MIT License](LICENSE). Third-party software it ships with is listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The Bellcote name and icon are covered by [TRADEMARKS.md](TRADEMARKS.md).

Bellcote is an independent project and is not affiliated with, endorsed by or sponsored by WhatsApp or Meta. "WhatsApp" is a trademark of its owner. Bellcote runs WhatsApp Web on your Mac; using an unofficial client is at your own risk.

## 💖 Support the Project

Bellcote is developed independently and is free. If it makes your day easier, you can support its maintenance:

- **Buy Me a Coffee:** [buymeacoffee.com/ahmetmemiguven](https://buymeacoffee.com/ahmetmemiguven), a one-time coffee with no account needed.
- **Spread the word:** star the repository or share it with other Mac users.
