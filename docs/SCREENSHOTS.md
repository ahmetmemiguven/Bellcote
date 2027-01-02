# Taking screenshots

The README and the website need popover screenshots, but a capture of the real app would show
real chats. Debug builds have a **demo mode** that fills the popover with fixed sample chats
instead. It is the same every time, so screenshots can be retaken after a UI change.

## What demo mode does

- It is turned on with the launch argument `-DemoMode YES`. It exists only in debug builds: the
  code is behind `#if DEBUG` and the sample images are copied only by `./build.sh --debug` and `./build.sh --bench`.
- WhatsApp Web is not loaded at all: no web view, no network, no WebKit data. The app shows as
  signed in.
- Preferences (theme, glass, tint, badge style…) are stored in a separate defaults domain,
  `io.github.ahmetmemiguven.bellcote.demo`. Changing them in Settings for a screenshot leaves your
  real settings alone. To start over: `defaults delete io.github.ahmetmemiguven.bellcote.demo`.
- The popover opens on the *Weekend Trip* group. It has a reply with a quote, a PDF file card, a
  2×2 photo album with +3, sender names in colour, read ticks and a sticker. The strip shows two
  pinned chats and unread badges. The other chats open with a few messages each, search filters
  the chats, and anything you send or drop is added to the open chat (nothing leaves the Mac).
  The album's photos open in the viewer; the sample PDF and the sticker have no file behind them.
  The PDF's file card shows Preview's icon, whatever your default PDF app is.
- Two things still act on the real app:
  the Settings window remembers its frame, and *Launch at login* would register the debug
  build, so leave that toggle alone.
- Names and messages follow the app language. Screenshots for the README are **English only**.

The avatars, photos and sticker in `Resources/Demo/` are drawn by
`scripts/make-demo-images.swift` and are CC0 (see `Resources/Demo/LICENSE.md`).

## Launch it

Quit Bellcote first if it is running: the demo build has the same bundle ID and adds a second menu
bar icon otherwise.

```bash
./build.sh --debug
```

```bash
open -n Bellcote.app --args -DemoMode YES -AppleLanguages "(en)"
```

`-AppleLanguages "(en)"` keeps it in English even when the Mac is set to another language.

For the Turkish scene:

```bash
open -n Bellcote.app --args -DemoMode YES -AppleLanguages "(tr)"
```

Quit it from the menu bar icon's right-click menu when you are done.

## Capture the popover

The popover is Liquid Glass, so it takes its look from what is behind it. Put a clean wallpaper
behind the menu bar icon and move other windows out of the way first.

**By hand:** press ⌘⇧5, choose *Capture Selected Portion*, set *Options → Timer* to 5 seconds and
draw a frame a little larger than the popover. Click *Capture*, then open the popover (click the
menu bar icon or press ⌃⌥W) before the timer ends. Opening the screenshot tool after the popover
can close it.

A window capture (⌘⇧4, then Space, then click the popover) also works, but it shows the glass
without the wallpaper, so it looks darker than on screen.

**Scripted:** a debug build also reads commands from a folder named in `BELLCOTE_DEV_EVAL_DIR`.
Dropping a file named `show-popover.cmd` there opens the popover (`show-settings.cmd` opens the
Settings window), so the capture needs no clicks. Adjust the `-R x,y,width,height` frame to where the popover opens on your screen:

```bash
mkdir -p /tmp/bellcote-eval
open -n --env BELLCOTE_DEV_EVAL_DIR=/tmp/bellcote-eval Bellcote.app --args -DemoMode YES -AppleLanguages "(en)"
sleep 3 && touch /tmp/bellcote-eval/show-popover.cmd && sleep 1
screencapture -R 1400,30,460,750 popover-en.png
```

`incoming-message.cmd` makes a sample chat receive a message, for the menu bar preview, and
`close-popover.cmd` closes the popover. Capture the README images in English only.

Commands that take an argument read it from the file's text:

| File | Text | What it does |
| --- | --- | --- |
| `theme.cmd` | `dark`, `light` or `system` | The theme |
| `density.cmd` | `0`–`100` | Liquid Glass density; the published images use `0` (clear) and no tint |
| `scroll.cmd` | points, negative for up | Scrolls the message list |
| `click.cmd` | `x y` from the popover's top left corner | A real click, e.g. on an album photo |
| `menu-bar-mode.cmd` | `badge`, `label`, `fill` or `avatar` | The menu bar icon's mode |
| `settings.cmd` | `appearance`, `notifications`, `chatsMedia`, `keyboard`, `account`, `guide` or `about` | Opens Settings on that section |
| `welcome.cmd` | `whatsNew`, or empty for the welcome | The Welcome window |

The 1.2 images use `promo-video/motion/film/wall.jpg` (drawn by `make_wall.py` there) as the wallpaper: its sharp
lines show how the glass bends what is behind it.

Hide the desktop icons while you capture, or they show through the glass
(`defaults write com.apple.finder CreateDesktop false; killall Finder`, and
`defaults delete com.apple.finder CreateDesktop; killall Finder` to bring them back).

`screencapture` sometimes draws 1 px dark hairlines over the glass, most often next to the
selected chat's ring and along window edges. They are not on screen. Retake the capture, or paint
them out, and zoom into the bubble strip before you keep an image.

## Where the images go

The README uses the images in `docs/images/`, saved as WebP at quality 90 (a Retina PNG is about
ten times larger):

```bash
python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2], "WEBP", quality=90, method=6)' popover-en.png docs/images/popover.webp
```

| File | What it shows |
| --- | --- |
| `popover.webp` | *Weekend Trip* scrolled to the reply and the PDF (the README's top image) |
| `popover-media.webp` | *Weekend Trip* at the bottom: the album, the sticker, and the Reply and React capsule (rest the pointer on a message) |
| `popover-light.webp` | The same chat in the light theme |
| `social-preview.jpg` | The link preview of the GitHub repository, 1280 × 640. Upload it by hand: repository Settings → General → Social preview |
| `reactions.webp` | The emoji picker open below a message (used for the website only) |
| `search.webp` | Search open after `+` or ⌘F |
| `media-viewer.webp` | An album photo in the viewer beside the popover |
| `menubar-*.webp` | The menu bar icon: message preview, badge, icon fill, avatar preview and avatar stack (cropped to the right of the menu bar) |
| `settings-*.webp` | One window capture (⌘⇧4, Space) per Settings section |
