# Changelog

All notable changes to Bellcote are recorded in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and Bellcote uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Changes are grouped by release.

## [Unreleased]

## [1.2.0] - 2027-01-02

### Added

- The menu bar icon sits in clear Liquid Glass. It widens for a message preview, and a new sender's avatar flies in from below as a glass drop that melts into the stack.
- The popover pours out of the icon and gathers back into it when it closes. With Reduce Motion or Reduce Transparency on, both effects are off; with several displays the icon stays plain.
- A "Scroll to latest" button that counts messages arriving while you read further up, and a pill with the day while you scroll.
- The voice recorder turns red while it listens and shows how loud you are. The levels never leave your Mac.

### Changed

- The open chat is now the first one in the strip and doubles as the chat's header: it opens into a glass capsule with the full name, "typing…" and ×, and shrinks back to its place when you switch. Messages run under the strip and the message box.
- Reply and React share one small glass capsule beside the bubble, on one message at a time once the pointer rests on it. The quick emojis open right below the bubble and stay until you pick one.
- Hovering a photo or video shows only Save, since a click opens it; Show in Finder is in the right-click menu. A file card shows Open and Show in Finder.
- Glass morphs instead of popping: the send and microphone button, the drop area into the send card, the typing bubble into the message, the search selection, the reaction picker into its badge, and the viewer out of its thumbnail.
- With Reduce Transparency on, bubbles and cards are solid and their text keeps its contrast.

### Removed

- The animation style setting. The two styles looked almost the same, so Bellcote now always uses the fluid one (B), which was the default.

### Fixed

- Messages you send from your phone show up in the open chat, also right after an unread message. They could stay missing until the chat was opened again.
- Switching chats is smooth: the strip moves without stopping, on one glass capsule that only changes its width, and the messages come in once it has settled.
- Opening a long chat always shows its newest message. Coming from a short chat, it could open near the oldest one.
- Messages on screen stay put when older ones load above them, also when their photos arrive later, and a new message no longer pulls you down while you read further up.
- A photo or video you click while older messages load opens instead of failing, and a video from another message is no longer played in its place.
- The "Icon fill" menu bar mode shows the icon in the accent color; it stayed black or white.
- Glass tint and bubble color changes show in the open popover while the Settings window is in front. The popover turned gray there, so the changes seemed to do nothing.
- Opening and closing the reply bar no longer stalls the message list.
- The Save button is no longer selected when a photo or video opens with keyboard navigation on. Tab still reaches the buttons.

## [1.1.2] - 2027-01-01

### Added

- Paste a screenshot, a copied image or files copied in Finder into a chat with ⌘V. They appear on the same confirmation card as dropped files. Text still pastes as text.
- Settings → Chats & Media shows how much space opened photos, videos and voice messages take, and **Clear Now** deletes them. Turn off *Keep opened photos and videos on this Mac* to have them deleted soon after the popover closes.
- Emoji reactions show on the message's bubble. Right-click a message and choose React to add yours; choosing the same emoji again takes it back.
- Reply from a Notification Center banner. The popover opens on that chat, sends the reply and closes again. If it can't be sent, the text waits in the chat's message box.
- Close the open chat with the × next to its name, or ⌘W. The popover then opens without a chat until you pick one ([#10](https://github.com/ahmetmemiguven/Bellcote/issues/10)).

### Changed

- Bellcote uses less memory while the popover is closed: WebKit frees what the hidden WhatsApp Web page can rebuild, about 10 minutes after closing and then every half hour. The page stays connected, so alerts arrive as before.
- The Customization window is now called Settings.
- Sparkle, the update framework, is updated to 2.11.2 for its security fixes.

### Fixed

- With every chat archived, Bellcote no longer reports "WhatsApp Web changed: chat list not found". It says there are no chats instead of loading forever ([#10](https://github.com/ahmetmemiguven/Bellcote/issues/10); thanks to [@dogukanincee](https://github.com/dogukanincee) for the report).
- Messages and alerts could arrive many minutes late when the popover had been closed for a while and the unread count had not changed since WhatsApp Web loaded.
- A save folder on a network drive that stops answering no longer freezes chats and Settings, and neither does a slow answer about the microphone permission.
- Bellcote no longer freezes when Settings → Account & System opens while macOS doesn't answer the question whether it launches at login.
- Save As no longer deletes the file it replaces when the new one can't be written, and a failed save now shows a message.
- Photos and videos open at the same large size in every chat. Beside a short chat's small popover the viewer was small too.
- Right-clicking anywhere on a message opens its menu. On the text macOS's own menu came up instead, and the bubble's edges did nothing.
- An incoming WhatsApp call no longer makes macOS ask whether Bellcote may find devices on local networks. Bellcote can't take calls, so WhatsApp Web no longer prepares for them; answer on your phone.
- Calls show in the chat as a centered notice with the time, such as "Missed video call · 22:16". They showed as a "Media" message.
- The notification sound no longer plays over itself when WhatsApp starts it twice at once, as after a missed call.
- Return sends the files on the confirmation card also while the message box has the keyboard.

## [1.1.0] - 2026-12-24

### Added

- Voice messages play in the chat: the bubble has a play button, a bar to move in and the length. The sender sees them as played, as with WhatsApp itself. Right-click to save one. Closing the popover pauses it.
- Record and send voice messages: with nothing typed, the send button is a microphone. While recording you can pause, go on, delete or send, also as a reply. Closing the popover pauses the recording; opening another chat deletes it. macOS asks for the microphone the first time.
- The microphone permission is in the Welcome window, in What's New after this update, and in Customization → Chats & Media. How to Use explains recording.
- When WhatsApp Web gets stuck while opening on a slow network, Bellcote tries again on its own, first after a few seconds and then with longer pauses. Before, it did so only when the connection came back or the Mac woke.

### Changed

- The built-in updater (Sparkle) is now version 2.11.0, which includes security fixes.

### Fixed

- When Bellcote was opened on a very slow or dropping network, it could stay on "Signing in…" even after the network was fine again, and only quitting and reopening helped. "Try again", and the automatic retry when the network comes back, now start WhatsApp Web afresh; you stay signed in.

## [1.0.4] - 2026-12-21

### Added

- While the popover is open, the chat header shows when the other person is typing or recording audio, and three dots appear on their bubble in the strip.
- Long messages have a "Read more" button that shows the rest of the text; before, they stopped where WhatsApp Web cuts them. Copy copies the whole message.
- When macOS is about to ask for access to the key that protects your WhatsApp session, Bellcote first explains what the key is and what to choose, and macOS asks once instead of several times. This happens only when a copy of Bellcote has another signature, for example one you built yourself.

### Changed

- Typing a message in a long chat is lighter: a key press no longer rebuilds the message list.
- Scrolling a chat is smoother and uses about half the CPU.
- Bellcote follows the mouse only while the menu bar icon shows several avatars, instead of waking up on every mouse move.

### Fixed

- Bellcote works when your Mac or phone uses a language other than English or Turkish. WhatsApp Web used to follow that language, and Bellcote then missed read receipts, typing, unread counts and some media actions. The hidden page now always opens in English or Turkish; your messages stay as they are.
- Moving the pointer over the menu bar icon no longer raises an internal error while Bellcote is the active app.
- Voice messages show as "Voice message" again instead of "Media", after a WhatsApp Web change.

## [1.0.3] - 2026-12-05

### Fixed

- With Reduce Transparency on, the content of a Customization page no longer shows through the page title while you scroll; the top edge of the page is opaque instead ([#4](https://github.com/ahmetmemiguven/Bellcote/issues/4)).
- Switching to another Customization page opens it at the top instead of at the previous page's scroll position.
- The Homebrew install instructions failed on current Homebrew, which refuses casks from untrusted third-party taps; they now install the cask by its full name. The cask no longer triggers a deprecation warning about `depends_on macos:`.

## [1.0.2] - 2026-12-03

### Changed

- The Donate button in About & Support and the Customization sidebar is now a Buy Me a Coffee button with a coffee cup icon and opens that page.

## [1.0.1] - 2026-12-01

The 1.0.1 GitHub release was withdrawn; 1.0.2 contains everything listed here.

### Added

- A Welcome window on the first launch, in the spirit of a beta app's first screen: what's new in this version, what to test (beta builds only), and optional requests for notification banners and file access (save folder). After an update it opens again with only What's New; reopen it from the menu bar icon's menu or Help → Welcome & What's New.
- If Bellcote's menu bar icon is hidden (turned off in System Settings → Menu Bar, or behind the camera notch), opening Bellcote again says so and offers to open the Menu Bar settings. The Welcome window also explains where the icon lives.
- The .dmg opens a window with an arrow from Bellcote to the Applications folder and a short hint, so it is clear how to install it. The layout is made once with `scripts/make-dmg-layout.sh` and the release only copies it in.
- Message preview in the menu bar: when a message arrives while the popover is closed, the icon widens for a few seconds to show the sender and the start of the message, in every notification mode (the avatar stack narrows to the sender's avatar, the icon fill keeps its color). Click it to open that chat. Turn it off or pick 3, 5, 8 or 12 seconds in Customization → Notifications; the default is 5.
- @mentions in group chats: type @ and the start of a name to pick a member from the list above the composer (↑/↓, Return or Tab, Esc closes). The mention goes out as a real WhatsApp mention, so the person is notified; if a name can't be found in the group, nothing is sent and the text stays.
- Links in messages and photo captions are clickable and open in the default browser. A message's right-click menu and VoiceOver actions also offer Open Link and Copy Link.
- Photos and videos open in a viewer beside the popover instead of Preview or QuickTime: pinch to zoom, double-click to zoom in or back to fit, and play videos with the system controls. In an album, ‹ › or ←/→ move through its photos, including those past the first four. Save, Show in Finder and Open in Preview/QuickTime sit in its toolbar. Turn it off in Customization → Chats & Media.
- Swipe-to-reply: swipe a bubble right with two fingers on the trackpad, or use the hover button, the right-click menu or the VoiceOver action. A reply bar above the composer shows the quoted message; Esc or ✕ cancels it.
- Separate composer buttons for photos and documents, as in WhatsApp: the photo button sends images and videos as media, the paperclip sends any file as a document so photos keep their original size.
- Photo albums appear as a 2×2 grid with a +N count, and each tile opens, saves or reveals its own photo.
- Optional trackpad haptic on new messages: pick a pattern (single, double, triple or long tick) and strength in Customization → Notifications, with a Try button. Off by default; felt only while a finger rests on a Force Touch trackpad, and repeat messages within a second stay silent.
- Older messages: click "Earlier messages" at the top of a chat, or scroll to the top, to load older messages from WhatsApp. When there are no more, the chat says so, and says when older ones are only on the phone.
- Bellcote is available in English and Turkish and follows the macOS language.
- The MIT license and third-party notices ship with the app.

- Optional Notification Center banners for new messages, in Customization → Notifications. Off by default; banners are silent, grouped per chat, follow Focus, can hide the message text and open the chat when clicked.
- **Copy Diagnostic Info** in the menu bar icon's right-click menu copies the app and macOS versions, memory use, missing WhatsApp Web parts and the names of recent crash reports for a bug report. Nothing from your chats, and nothing is sent.
- A privacy policy ([PRIVACY.md](PRIVACY.md), linked from Customization → About & Support).

### Changed

- The menu bar icon now shows the avatars of the latest senders by default (the contact avatar stack) instead of the minimal badge. A mode already chosen in Customization stays.
- The Customization window is regrouped by topic: Appearance (now with the outgoing bubble color), Notifications (menu bar icon, message preview, banners, haptics), Chats & Media, Keyboard and Account & System, with How to Use and a new About & Support page (version, links, donation) under Help.
- The sign-in screen no longer shows WhatsApp's "Download WhatsApp for Mac" card above the QR code.
- Clicking a link in a message asks first: a card above the composer shows the address, Return opens it and Esc cancels. Open Link in the right-click menu and VoiceOver still opens it straight away.
- Bellcote now presents itself to WhatsApp Web as the Safari version that ships with your macOS, instead of a fixed Safari 18, so WhatsApp doesn't start treating it as an outdated browser.
- Under memory pressure, Bellcote frees WebKit's memory cache and decoded avatars. You stay signed in.
- Pressing ⌘F while search is open now closes it, like ✕.

### Fixed

- While the popover is open, a message in another chat now shows in the menu bar icon (badge, avatar stack, sender label), and the haptic plays for it and for new messages in the open chat when "Only while the popover is closed" is off. WhatsApp Web posts no notification while the popover is open.
- In light mode, text was hard to read when Clear or Normal glass let a dark wallpaper through. Every glass density now gets a light backing in light mode (Clear 20%, Normal 50%, Frosted 80%); dark mode is unchanged.
- Scrolling a chat no longer stutters, even in long chats full of photos, stickers and files. In a measured 550-message chat the list now keeps to about 60 frames a second, where it used to drop below 40 in a 100-message chat, and Bellcote uses about half as much CPU while you scroll.
- A photo album no longer shows up as a stray pill of joined times ("00:4600:46+3").
- Loading older messages keeps your place: the list no longer jumps back and forth, the newest messages no longer drop out while it loads, and repeated trackpad pulls during a load no longer stack up more loads.
- Very long chats no longer say "No older messages found" once Bellcote holds its 2,000 rows; the chat says it goes no further back. On a slow network the newest messages no longer drop out for a moment after older ones load.
- A load that failed or stalled while offline is retried when the network comes back or the Mac wakes from sleep, so you don't have to press Retry.
- WhatsApp Web loads again on its own when WebKit's page process stops (for example under memory pressure), instead of leaving a blank popover. If it keeps stopping, the usual "couldn't load" state with Retry appears.
- The popover no longer freezes when you switch between chats quickly or right after sending.
- Older photos, videos and documents no longer disappear from a chat you come back to, and opening or saving them still works.
- The live preview in the Customization window no longer spills over the window's corner at the smallest window size.

### Security

- Links in chats open outside the app only when they are web, email or phone links. `file:` links and links that would start another app are ignored.
- The hidden web view can no longer be redirected away from WhatsApp to another site.
- Files downloaded from WhatsApp get macOS's quarantine flag, as Safari's downloads do, so Gatekeeper checks an app or installer someone sends you before it opens.

### Removed

- The landing page in `site/` and its GitHub Pages workflow. Bellcote is distributed through GitHub Releases and the Homebrew cask.

## 1.0.0 - Not released separately

Version 1.0.0 was never published on its own; everything below first shipped in 1.0.1. The user-facing summary is in [docs/release-notes/v1.0.0.md](docs/release-notes/v1.0.0.md).

### Added

- **Popover and Liquid Glass**
  - A real Liquid Glass popover that refracts the desktop wallpaper behind it, with glass bubbles, composer and search field on top.
  - A fixed-width popover (420 pt) whose height follows its content between 360 and 720 pt, without jumping after a search closes.
  - The bubble strip of pinned and recent chats with unread badges, and the `+` search morph that searches all chats.
  - Composer drafts kept per chat, cleared on logout and capped in number.
- **Media, stickers and files**
  - Drag-and-drop sending of photos, videos and files, with a confirmation before anything is sent.
  - Boxless stickers, photo tiles and file cards with open and Reveal in Finder actions.
  - Animated (lottie) stickers.
  - Photos at full resolution instead of WhatsApp's blurred preview.
  - Videos shown as videos and opened in QuickTime Player, read straight from WhatsApp's own viewer.
  - Save to Downloads and drag-out for photos, videos and files.
  - Save and Show in Finder buttons on photo and video tiles on hover.
- **Menu bar**
  - Four notification modes for the menu bar item: badge or dot, sender label, icon fill, and an avatar stack of the latest five senders, picked from the right-click menu.
  - A badge that resets when the popover opens and then counts every new message, even several from the same chat.
  - Avatar stack interactions: hover or scroll to bring a sender to the front, click to open the popover on that chat.
  - A dimmed menu bar icon with a hint while WhatsApp is not connected yet.
  - Menu-bar-only notifications: no Notification Center banners, and WhatsApp's own notification sound played through WebAudio so WhatsApp never shows up in Now Playing.
  - A monochrome menu bar logo and a Liquid Glass app icon built from an Icon Composer document.
- **Customization window (⌘,)**
  - Theme, glass tint, animation character and a live preview stage, working while the Dock icon stays hidden.
  - Glass density, Chats & Bubbles settings, a gear button in the popover and a donation link.
  - Media & Sending (send confirmation, save folder) and Keyboard (global shortcut picker, shortcut list) sections, with Animation folded into Appearance and the loading percent and Sparkle controls under General. The live preview follows the selected section.
- **Keyboard and accessibility**
  - A global shortcut (⌃⌥W by default, changeable or off), ⌘1…⌘9 to jump to a chat, ⌘F search with arrow keys and Return, and Esc to close search and then the popover.
  - VoiceOver labels for the menu bar count, chat bubbles, messages and search results, plus Reduce Motion and Increase Contrast support.
- **Loading and resilience**
  - Real loading progress while WhatsApp Web opens, with labels that match WhatsApp's own startup screens.
  - One documented selector table and a "WhatsApp Web changed" warning when essential parts of the page go missing.
- **Updates and distribution**
  - Opt-in updates through Sparkle: nothing is checked unless you pick *Check for Updates…* or turn on automatic checks.
  - A signed and notarized release pipeline that builds a universal app, a dmg, a zip, `SHA256SUMS.txt`, a Sparkle appcast and a Homebrew Cask update.
  - CI that builds and tests on macOS 26 for every push and pull request.
- **Project**
  - A landing page in `site/` with a GitHub Pages workflow.
  - Issue and pull request templates, a security policy and an updated contributing guide.
  - Regression tests for the badge, avatar stack, menu bar presentation, preferences and avatar decoding, and for the media bridge, Save to Downloads names and loading reloads.

### Changed

- Chats are matched by WhatsApp's stable chat id instead of their title, with the title as a fallback.
- Avatars are never downloaded from Swift; remote avatars are turned into data URLs inside the page.

### Fixed

- Chats with the same title no longer share a key, the badge clears when everything is read, and closing search keeps every chat list it saw.
- Outgoing file cards and photo captions follow the outgoing bubble tint.
- Photo thumbnails are built off the page's main thread, so the popover no longer freezes on photo-heavy chats.
- Drag-and-drop sending works again.
- A second document download no longer strands the first, and a half-downloaded photo or video is no longer opened as if it were cached.
- Documents you sent from this Mac open instead of showing "Dosya indirilemedi".

### Removed

- The unused notification delegate and reply bridge, along with docs that still described them.

[Unreleased]: https://github.com/ahmetmemiguven/Bellcote/compare/v1.1.2...HEAD
[1.1.2]: https://github.com/ahmetmemiguven/Bellcote/releases/tag/v1.1.2
[1.1.0]: https://github.com/ahmetmemiguven/Bellcote/releases/tag/v1.1.0
[1.0.4]: https://github.com/ahmetmemiguven/Bellcote/releases/tag/v1.0.4
[1.0.3]: https://github.com/ahmetmemiguven/Bellcote/releases/tag/v1.0.3
[1.0.2]: https://github.com/ahmetmemiguven/Bellcote/releases/tag/v1.0.2
[1.0.1]: https://github.com/ahmetmemiguven/Bellcote/releases/tag/v1.0.1
