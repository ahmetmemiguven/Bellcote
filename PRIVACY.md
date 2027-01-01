# Privacy Policy

_Last updated: 29 November 2026_

Bellcote is a free, open-source Mac app that shows WhatsApp Web in your menu bar. It has no servers and no accounts of its own. This page explains what the app stores, what it sends over the network, and how to remove it.

## The short version

- Bellcote collects nothing about you. There is no telemetry, no analytics, no advertising and no crash reporter.
- Your chats travel between your Mac and WhatsApp's servers, exactly as they do in WhatsApp Web in Safari. Bellcote doesn't see them anywhere else, and they never pass through a server run by Bellcote.
- Everything Bellcote keeps stays on your Mac, and you can delete it.

## What happens to your WhatsApp data

Bellcote runs WhatsApp Web in a hidden Apple WebKit view (the engine behind Safari) and draws its own native interface from what that page shows. Messages, contacts and photos are exchanged directly with WhatsApp (Meta), with WhatsApp's end-to-end encryption. For how WhatsApp itself handles your data, see [WhatsApp's privacy policy](https://www.whatsapp.com/legal/privacy-policy).

Bellcote is not made by, affiliated with or endorsed by WhatsApp or Meta.

## What is stored on your Mac

| What | Where | Why |
| --- | --- | --- |
| The WhatsApp Web session (cookies, local storage, IndexedDB) | `~/Library/WebKit/io.github.ahmetmemiguven.bellcote` and `~/Library/HTTPStorages/io.github.ahmetmemiguven.bellcote` | So you stay signed in. |
| WebKit's encryption key for that data | Your login keychain (`com.apple.WebKit.WebCrypto.master+io.github.ahmetmemiguven.bellcote`) | Created and used by WebKit to protect the session data. At launch Bellcote checks whether macOS will ask for access to it, to explain that window first; it never keeps the key. |
| Photos and videos you open | `~/Library/Caches/io.github.ahmetmemiguven.bellcote/Media` | So they open quickly again. At most 1 GB; files unused for 7 days are removed, and the whole cache is wiped when you log out (whenever the sign-in QR code appears). Voice messages you play are kept the same way. Settings → Chats & Media → **Clear Now** deletes them at once. With *Keep opened photos and videos on this Mac* off, they are deleted about 30 seconds after the popover closes and when you quit; those you opened in another app or dragged out are deleted when Bellcote next starts. |
| Files you save | The folder you pick in Settings → Chats & Media (Downloads by default) | Because you asked to save them. They are marked as downloaded from the internet, as Safari's downloads are. |
| Your settings | `~/Library/Preferences/io.github.ahmetmemiguven.bellcote.plist` | Theme, menu bar mode, shortcut and the last open chat. |
| Notification banners, only if you turn them on | macOS Notification Center | Banners are off by default. When on, each one shows the chat name and, unless you turn off *Show message text in banners*, the message text. Bellcote removes them from Notification Center when you open the popover. |
| Diagnostic messages | macOS's system log | Short technical events (for example "download finished"). They don't contain message text, names or phone numbers, and macOS removes them on its own after a while. |

If macOS writes a crash report for Bellcote, it stays in `~/Library/Logs/DiagnosticReports` like any other app's. Bellcote never uploads it. **Copy Diagnostic Info** in the menu bar icon's right-click menu only copies a short summary (versions, memory use, crash report names) to your clipboard, for you to paste into a bug report if you want.

## Microphone

Bellcote uses the microphone only while you record a voice message, and macOS asks for your permission the first time, or earlier if you choose **Allow Microphone** in the Welcome window or in Settings → Chats & Media. WhatsApp Web, inside Bellcote, records the message and sends it to the chat you have open, as it would in Safari. Bellcote keeps no copy. Closing the popover pauses the recording and turns the microphone off. The camera is never used.

## What Bellcote sends over the network

1. **WhatsApp Web.** The hidden WebKit view connects to WhatsApp's servers (`web.whatsapp.com` and WhatsApp's media servers), as Safari would.
2. **Update checks, only if you turn them on.** Automatic update checks are off by default. When you choose *Check for Updates…* or turn on automatic checks, the app downloads a small file (`appcast.xml`) from GitHub Releases to see whether a newer version exists. GitHub sees your IP address, as with any download. No information about your Mac or your usage is sent (Sparkle's system profiling is off).
3. **Links you click.** Links in chats open in your default browser or app, not in Bellcote.

There are no other network connections.

## Removing your data

- **Log out:** right-click the menu bar icon → *Log Out of WhatsApp…*. This signs this Mac out of your WhatsApp account; the media cache is cleared when the sign-in QR code appears.
- **Remove everything:** quit Bellcote, then delete the app and the folders in the table above. With Homebrew, `brew uninstall --zap --cask bellcote` does both.
- You can also unlink the Mac from your phone: WhatsApp → Settings → Linked Devices.

## Children

Bellcote is a tool for an existing WhatsApp account and follows WhatsApp's own age requirements. It collects no data from anyone.

## Changes and contact

Changes to this policy are made in this file in the public repository, so its history shows every change. Questions: open an issue at <https://github.com/ahmetmemiguven/Bellcote/issues>. To report a security or privacy problem privately, see [SECURITY.md](SECURITY.md).
