# Bellcote — Development & Coding Guidelines (AGENTS.md)

This document defines the architectural principles, technology stack, UI/Liquid Glass rules, and project boundaries for developers and AI coding agents working on Bellcote. Follow these guidelines alongside [design.md](design.md) whenever generating code or making architectural decisions.

## 1. Project Overview & Goals

- **Product:** A lightweight macOS menu bar client that manages WhatsApp Web in the background and presents a 100% native SwiftUI interface to the user.
- **Distribution & Licensing Model:**
  - Open-source on GitHub.
  - Completely free for end users on GitHub, with a voluntary donation (Buy Me a Coffee) link inside the app; the repository's Sponsor button also lists GitHub Sponsors.
  - Core development is maintained by the project team while keeping the codebase open for inspection and download.
- **Single-App Architecture (Menu Bar + Independent Customization Window):**
  - **Menu Bar Popover:** Lives in the macOS top menu bar without occupying space in the Dock (`LSUIElement = true`).
  - **Customization Window:** A standalone macOS `Window` / `Settings` scene (⌘, or gear icon) inside the same `.app` bundle that opens independently even when the Dock icon is hidden, syncing instantly via shared `@Observable` state and `UserDefaults`.

## 2. Tech Stack & Coding Standards

- **Language & UI:** 100% native Swift and SwiftUI (targeting macOS 26+ / Tahoe Liquid Glass APIs).
- **Background Bridge:** WhatsApp Web session and data streams are handled headless in the background without exposing a web UI; the presentation layer consists strictly of native SwiftUI views.
- **Third-Party Dependencies:** Avoid external UI libraries unless strictly necessary; prefer Apple's native frameworks (SwiftUI, AppKit for menu bar and window activation policy management, UniformTypeIdentifiers for drag-and-drop).
- **Code Quality:**
  - Keep code modular, readable, and driven by clean SwiftUI state management (`@Observable`).
  - Break visual components (bubble strip, message bubbles, file cards, menu bar simulator) into small, reusable `View` structs.

## 3. UI & Liquid Glass Rules (Critical)

Refer to [design.md](design.md) for full visual details. Agents must enforce the following UI rules:

- **Full-Surface Liquid Glass:** Apply `.glassEffect()` and Liquid Glass containers across the entire main popover window so desktop wallpaper refraction is preserved.
- **Contrast & Legibility:** Regardless of background refraction intensity, text bubbles, unread count badges, and timestamps must remain legible via secondary glass layering and strong contrast on any wallpaper.
- **Dynamic Popover Sizing:** Maintain a fixed popover width while allowing height to adapt smoothly to message content, search mode, or media previews.
- **Top Bubble Strip & `+` Transition:**
  - Display a mix of pinned and recent active chats with unread count badges.
  - Clicking `+` (search) must hide the contact bubbles and replace them directly with a search field.
- **Chat Items (Right / Left Aligned):**
  - Text bubbles, photos/videos, boxless stickers, and file cards must follow standard right (outgoing) / left (incoming) alignment.
  - Dragging files, photos, or videos over the popover must trigger a clear drag-and-drop overlay. With "Show a confirmation card before sending" on (the default), nothing is sent until the user confirms on the `SendConfirmCard`.
  - Media and file actions (open, save, Show in Finder) are reachable on hover, from the right-click menu and through VoiceOver actions. Saving always goes through `AppState.saveFolder`, which falls back to Downloads; never write to a hard-coded folder.
- **Menu Bar Icon Modes:**
  - All 4 notification modes must be supported and selectable:
    1. Minimal badge/dot
    2. Icon + sender/short label
    3. Icon fill/accent shift
    4. Contact avatar stack (the latest 5 senders since the popover was last opened)

## 4. Animation & Prototyping Rule

- **Dual Animation Mode (A/B Testing):** Do not hardcode a single animation style; expose both behaviors behind a setting or prototype toggle so they can be compared:
  - **Mode A (Calm Bounce & Shimmer):** Subtle bounce and glass shimmer.
  - **Mode B (Fluid & Smooth Slide):** Bounce-free Liquid Glass morphing and materialize transitions.
- Maintain 60/120 fps responsiveness and respect the system Reduce Motion accessibility setting.

## 5. Agent Working Principles

- **Visual Consistency First:** Whenever adding a feature, account for how it renders in the menu bar popover: when it is open it stays open beside the Customization window and is the live preview. A new user setting gets a control in the matching Customization section (`SettingsCategory`) and must show in the open popover at once.
- **Instant In-Process Sync:** Any theme, icon, or animation change in the Customization window must update the active state immediately without requiring a restart.
- **Privacy & Security:** Never add telemetry, analytics, or external network calls that transmit user messages or session data.
  - **The one exception is the Sparkle update check**, and it is opt-in: `SUEnableAutomaticChecks` is `false` in `Info.plist`, so Sparkle neither checks nor asks on its own. It fetches only `SUFeedURL` (the `appcast.xml` on GitHub Releases), and only when the user picks *Check for Updates…* or turns on automatic checks, in the status item menu or in Customization → Account & System. System profiling (`SUEnableSystemProfiling`) stays off. Do not add other update, crash-report or feedback endpoints, and do not switch automatic checks on by default.
- **Localization:** English is the source language; Turkish (`tr`) is the shipped translation, and English is the fallback.
  - Write every UI string in English in code (`Text("…")`, `String(localized: "…")`, etc.) so the compiler can extract it. Every key must be in `Resources/Localization/Localizable.xcstrings` with a translated `tr` value.
  - After adding or changing UI strings, run `scripts/sync-strings.sh` and commit the updated catalog with its translations. CI runs the script and fails if the catalog changes, and `swift test` (`LocalizationCatalogTests`) fails on keys without a `tr` translation or with mismatched format specifiers.
  - Strings that match text WhatsApp Web itself produces (aria-labels, loading words) are not UI strings. They cover both English and Turkish WhatsApp Web, end with a `// l10n:dom` comment and are never localized. Outside comments and `// l10n:dom` lines, Swift code contains no Turkish characters (`SourceLanguageTests`). The JavaScript the bridge injects through multi-line strings is exempt, because it matches WhatsApp Web text (e.g. "Kapat", "İndir") in both languages.
- **Bundle identifier:** `io.github.ahmetmemiguven.bellcote` (`AppIdentity.bundleID`). It must match `build.sh`, the `Logger` subsystems and the cask `uninstall`/`zap` paths.
- **Commit Authorship:** AI agents must not add themselves as co-authors. Do not append `Co-Authored-By:` trailers (e.g. for Claude) or "Generated with" footers to commit messages or pull request descriptions.

## 6. Icons & Logo (draw-icons skill)

- The logo and icons were made with the third-party **draw-icons** agent skill (`ronykax/skills`). The skill is not checked into the repo; install it locally when you need it:
  ```bash
  npx skills add ronykax/skills --skill draw-icons
  ```
  The first time, also run `npm install --prefix .agents/skills/draw-icons/scripts` to install its two small dependencies.
- `icons.yaml` at the repo root is the style DNA. Treat it as law: changing anything except `stroke` means redrawing every icon, so ask first.
- Edit only the sources in `Resources/Icons/source/`. Run `node .agents/skills/draw-icons/scripts/icons.js build` to regenerate `Resources/Icons/*.svg`, and never hand-edit the built files.
- After changing the logo, regenerate `Resources/StatusIcon.png` / `@2x` (black on transparent, 18 / 36 px) and the glyph layer in `Resources/AppIcon/AppIcon.icon/Assets/glyph.png`. Use a PNG layer, because Icon Composer fills in SVG strokes.
- The skill files (`.agents/`, `.claude/skills/`, `skills-lock.json`) are git-ignored and must not be committed.
