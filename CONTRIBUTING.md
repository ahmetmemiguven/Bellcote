# Contributing to Bellcote

Thank you for your interest in Bellcote! Bellcote is an open-source, completely free macOS menu bar app built with 100% native Swift and SwiftUI and Liquid Glass.

## Project governance

Core development and release planning are handled by the maintainers. The code is open for inspection, download and feedback, and focused pull requests are welcome. For anything larger than a small fix, please open an issue first so we can agree on the approach before you spend time on it.

Everyone taking part is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Reporting issues

Use the issue templates on the [Issues](https://github.com/ahmetmemiguven/Bellcote/issues/new/choose) page:

- **Bug report** for something that does not work as expected. It asks for your macOS version, Bellcote version, the WhatsApp Web state (connected, waiting for QR, loading, logged out) and steps to reproduce.
- **WhatsApp Web changed** when Bellcote worked before and broke without an app update. Bellcote reads WhatsApp Web in a hidden web view, so changes on WhatsApp's side can break it.
- **Feature request** for ideas and UI/UX suggestions. Check [ROADMAP.md](ROADMAP.md) first.

Never paste message contents, phone numbers or QR codes into an issue, and blur chat names in screenshots.

Security problems must not go into a public issue. See [SECURITY.md](SECURITY.md) for the private reporting route.

## Building

Requirements:

- macOS 26 (Tahoe) or later.
- Xcode 26. The app uses the macOS 26 Liquid Glass APIs, and the app icon is an Icon Composer document (`Resources/AppIcon/AppIcon.icon`) that needs `actool` from Xcode 26. If you have several Xcodes, select it with `sudo xcode-select -s /Applications/Xcode.app` (or the path of your Xcode 26).

The project is a Swift package with no third-party dependencies. You can open `Package.swift` in Xcode to edit and run the tests, but the app bundle is made by `build.sh`:

```bash
swift build                # compile
swift test                 # run the unit tests
./build.sh --debug         # debug Bellcote.app with Web Inspector and the dev eval tool
./build.sh --bench         # optimized Bellcote.app with the dev eval tool, for measuring (see ScrollBench)
./build.sh                 # release Bellcote.app
./build.sh --install       # release build, copied to /Applications and opened
open Bellcote.app
```

`build.sh` signs with your first `Apple Development` certificate if you have one, and falls back to ad-hoc signing. With ad-hoc signing, macOS may ask for Keychain access after every build, because the identity changes each time; Bellcote explains that window before it appears. To pick a certificate yourself, run `SIGN_IDENTITY="..." ./build.sh`.

A debug build can run JavaScript files against the hidden WhatsApp Web page for live inspection:

```bash
open --env BELLCOTE_DEV_EVAL_DIR=<folder> Bellcote.app
```

This tool only exists in debug builds and must never ship in a release build.

## Workflow

1. Branch from `master` with a short topic name, such as `fix/badge-count` or `feat/file-cards`. Branches opened by AI coding agents use the `claude/<topic>` form.
2. Keep each pull request to one change. Write commit messages in the existing style: a lowercase prefix (`feat:`, `fix:`, `docs:`, `ci:`, `test:`, `refactor:`) and a short summary of what changes for the user.
3. Open the pull request as a draft while you are still working, and mark it ready for review when CI is green.
4. Fill in the pull request template checklist.

Accepted pull requests are reviewed and built here, then applied to the main development branch. The pull request closes automatically when that change is synced back to this repository, so it shows as "closed" rather than "merged". The sync commit credits you with a `Co-authored-by` line, so the change still shows up under your GitHub account.

### CI

Every push and pull request runs the **CI** workflow (`.github/workflows/ci.yml`) on a macOS 26 runner with the newest Xcode 26. It runs:

1. `swift build`
2. `swift test`
3. `./build.sh --debug`
4. Checks that the app bundle has an executable, a valid `Info.plist`, a compiled `Assets.car` and a valid signature.
5. `scripts/sync-strings.sh`, then fails if `Resources/Localization/Localizable.xcstrings` changed (see [Translating Bellcote](#translating-bellcote)).

Run `swift test` and `./build.sh --debug` locally before you push, so CI only confirms what you already know.

One more workflow runs only in its own cases: **Release** (`release.yml`) on a `vX.Y.Z` tag or a pull request that touches the release pipeline (dry run, see [docs/RELEASING.md](docs/RELEASING.md)).

### Commit authorship

AI coding agents must not add themselves as co-authors. Do not add `Co-Authored-By:` trailers or "Generated with" footers to commits or pull request descriptions (see [AGENTS.md](AGENTS.md) §5).

## Code and design standards

- **Design alignment:** UI changes follow [design.md](design.md) and [AGENTS.md](AGENTS.md). Check how a change looks in the menu bar popover, which stays open beside the Customization window.
- **100% native Swift and SwiftUI:** No third-party UI libraries. Use Apple's frameworks.
- **Legibility and contrast:** Test Liquid Glass against light, dark and vivid wallpapers so text and badges stay readable.
- **Motion:** Keep both animation modes (A and B) working and respect the Reduce Motion setting.
- **Privacy first:** No telemetry, analytics, or external network calls that send user messages or session data.
- **Tests:** Put logic that can be tested without the UI (state, layout math, search, badge counting) in `Sources/Bellcote/State/` and cover it in `Tests/BellcoteTests/`.
- **WhatsApp Web markup changes:** Every DOM selector the injected script uses lives in one table, `Sources/Bellcote/Selectors.swift`, with a note on what it finds and any known fallbacks. When WhatsApp Web changes and the app shows "WhatsApp Web has changed; some features may not work", fix the selector there (add the new one first, keep the old one as a fallback) rather than in `Bridge.swift`.

## Translating Bellcote

Bellcote is written in English and ships with a Turkish translation. All UI strings live in one string catalog, `Resources/Localization/Localizable.xcstrings`; English is the source language and the fallback for missing translations.

To add a language:

1. Add the language to `Resources/Localization/Localizable.xcstrings` and translate every string. You can edit the catalog in Xcode (open `Resources/Localization/Localizable.xcstrings` directly) or in a translation tool that reads `.xcstrings`, such as Weblate or Crowdin. After editing the catalog in Xcode or an external tool, run `scripts/sync-strings.sh` so the file is in the canonical format CI expects. Keep format specifiers such as `%@` and `%lld` as they are, and fill in the plural forms your language needs.
2. Add the language code to `LANGUAGES` in `build.sh`, for example `LANGUAGES=(en tr de)`.
3. Check the catalog and run the tests:

   ```bash
   scripts/sync-strings.sh    # must leave the catalog unchanged
   swift test
   ```

4. Build and open the app in your language:

   ```bash
   ./build.sh --debug
   open Bellcote.app --args -AppleLanguages '(<code>)'
   ```

When you change UI strings in code, write them in English and run `scripts/sync-strings.sh`, then add the translations for the new keys. CI fails if the committed catalog is not in sync. Text that WhatsApp Web itself shows (lines ending in `// l10n:dom`) is matched in both languages and is never translated.

## Icons and logo

The logo and icons are drawn with the third-party **draw-icons** agent skill (`ronykax/skills`). The skill is not part of the repo. Install it locally when you need it:

```bash
npx skills add ronykax/skills --skill draw-icons
npm install --prefix .agents/skills/draw-icons/scripts   # first time only
```

- `icons.yaml` is the style DNA. Changing anything except `stroke` means redrawing every icon, so open an issue first.
- Edit only the sources in `Resources/Icons/source/`, then rebuild with `node .agents/skills/draw-icons/scripts/icons.js build`. Never hand-edit the built `Resources/Icons/*.svg` files.
- After a logo change, regenerate `Resources/StatusIcon.png` and `StatusIcon@2x.png` (black on transparent, 18 and 36 px) and the glyph layer `Resources/AppIcon/AppIcon.icon/Assets/glyph.png`. Use a PNG layer, because Icon Composer fills in SVG strokes.
- The skill files (`.agents/`, `.claude/skills/`, `skills-lock.json`) are git-ignored and must not be committed.

## Docs to update

When your change affects them, update these in the same pull request:

- [README.md](README.md) for user-facing features, installation or troubleshooting.
- [ARCHITECTURE.md](ARCHITECTURE.md) for new components, data flow or changes to the WhatsApp Web bridge.
- [design.md](design.md) for visual rules and component specs.
- [ROADMAP.md](ROADMAP.md) to tick off finished milestones.
- [AGENTS.md](AGENTS.md) for new rules that contributors and coding agents must follow.
- [CHANGELOG.md](CHANGELOG.md): add a line under the upcoming version for anything a user would notice, with the pull request link.
