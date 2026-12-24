## What this changes

<!-- One or two sentences. Link the issue it fixes, e.g. "Fixes #12". -->

## How it was tested

<!-- What you ran and what you checked by hand (macOS version, light/dark, wallpaper, Reduce Motion). -->

## Screenshots

<!-- For UI changes: before and after, in the popover and in the Customization window preview if it shows there. Blur chat names and messages. -->

## Checklist

- [ ] `swift test` passes
- [ ] `./build.sh --debug` builds and the app opens
- [ ] `scripts/sync-strings.sh` leaves the string catalog unchanged
- [ ] No telemetry, analytics or external network calls that send user messages or session data
- [ ] No new third-party dependencies (or explained above why one is needed)
- [ ] UI follows [design.md](https://github.com/ahmetmemiguven/Bellcote/blob/master/design.md) and [AGENTS.md](https://github.com/ahmetmemiguven/Bellcote/blob/master/AGENTS.md), and stays legible on light, dark and vivid wallpapers
- [ ] Docs updated where behavior changed (README, ARCHITECTURE, ROADMAP, design.md, AGENTS.md)
- [ ] Icons changed only through `Resources/Icons/source/` and the draw-icons build, with skill files left out of git
- [ ] No `Co-Authored-By:` trailers or "Generated with" footers in commits or this description (see AGENTS.md §5)
