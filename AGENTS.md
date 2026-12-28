# Zenread for agents

README.md is the user guide: what the app is, how to install it, the command
line and the keys. This file covers how it is built and how it behaves in
detail. Keep the two separate: put user-facing usage in the README and
implementation notes here.

## Platforms

Zenread is written in [Blood](https://blood-lang.org) 0.0.26 and drives AppKit
and WebKit through Objective-C messages, so the app builds and runs only on
macOS 15+ (Blood's minimum) with the Command Line Tools. The rest (options,
reflow, Markdown) is plain Blood, so `make test` and `make lint` also work on
Linux, where `blood check src/` type-checks the AppKit modules too. Amp orbs
get Blood, clang and lld from `.agents/setup`. Build, run and screenshot the
app on a Mac satellite.

## Commands

```
make debug      # build/zenread-debug
make build      # build/zenread, release, recorded as built with SDK 14.0 (see below)
make app        # build/Zenread.app: Apple silicon, hardened runtime, signed
make install    # make app, then copy it to APPDIR and write the CLI script to PREFIX
make icon       # recompile the app icon (needs Xcode 26 or later)
make test       # blood test (src/*_tests.blood)
make fmt        # blood lint --fix src (Blood has no separate formatter)
make lint       # blood lint src
blood run -- path/to/file.txt   # run without installing
```

Run `make lint` and `make test` before you finish a change.

## Build and install

- `make app` signs ad hoc, which is enough on the Mac that built it. For
  distribution use `make app SIGN_IDENTITY="Developer ID Application: …"`,
  which also timestamps the signature, then notarize the result. `VERSION` sets
  the version (default 0.1.0), and the build number is the commit count.
- `make install` defaults to `APPDIR=/Applications` and `PREFIX=~/bin`. The
  `zenread` command is a two-line script that execs the binary inside the app.
  It must not be a symlink, because macOS treats the process as Zenread (with
  its name, icon and bundle ID) only when the binary runs from its place in the
  bundle.

## Behaviour

Sources (`text_loader.blood`, `options.blood`):
- `FILE` is a path, or `-` for stdin, and `--` ends the options so a following
  `FILE` may start with `-`. Stdin is read only when `-` is given, so
  a launcher that leaves stdin attached to nothing still gets the clipboard.
- With no `FILE`, the reader shows the general pasteboard's text. If the
  clipboard is empty or holds only a file or image, Zenread exits with status
  66 and a message, as it does for an unreadable file. Without a terminal
  (launched from Finder, the Dock or Spotlight) these errors appear in an
  alert instead.
- `Info.plist` lists Zenread under Open With for text and Markdown files but
  does not make it their default app. Opening a file while it runs replaces
  what it shows.

Plain text (`reflow.blood`): `--plain` reflows text hard-wrapped at 72 or 80
columns into paragraphs. Blank lines separate paragraphs, and indented lines,
list items, headings and block quotes keep their own breaks. Markdown is never
reflowed.

Markdown:
- Every source opens as Markdown, whatever its extension, unless `--plain` is
  given.
- The rendered view is GitHub Flavored Markdown from Blood's `md` package in a
  transparent web view, including tables, task lists, strikethrough and
  autolinks. `md` has no footnotes, so `markdown_html.blood` adds them in the
  markup github.com writes. Raw HTML passes through except for
  the tags GitHub filters (`<script>`, `<style>`, `<iframe>` and so on), and
  scripts never run. Relative images and links resolve against the file's
  directory. Links open in the default app.
- The source view shows the text exactly as written, with spans from `md`'s
  parse events coloured in place: headings slightly larger and bold, code in
  monospace on a faint tint, links, quotes, lists, emphasis and strikethrough
  in their own colours, and delimiters dimmed.

Switching (`markdown_view.blood`): every document gets the same pane, which
builds its rendered, source and plain views the first time each is shown, so
each keeps its own scroll position. `--plain` only picks the starting view. In
Markdown the corner icon toggles rendered and source, and a ¶ to its left,
transparent until the pointer comes within about 160 by 110 points of the
corner, switches to plain text. Plain text shows one icon in the corner that
switches to rendered Markdown. The choice is not remembered between launches.

Typography (`typography.blood`): the font defaults to New York and falls back
to Charter, then Georgia. Text opens at 20 points and zooms in 2 point steps,
from 12 points up to the largest size whose column still fits the screen width.
The column scales with the text, so line length stays the same.

Window (`reader_window.blood`, `app.blood`): a borderless window with a
blurred backdrop opens on the display the pointer is on. The menu bar and Dock
auto-hide while it is frontmost, and ⌘-Tab drops it behind the other app as
usual. If that display shows a full-screen app, the reader opens in a
full-screen Space of its own instead, because macOS does not let a normal
window sit over another app's full-screen Space.

The window stays on the display it opened on. When displays change (a new
resolution, a new arrangement, another main display as when a laptop's lid
closes, or a display connected or removed), AppKit leaves the window's frame as
it was. That frame no longer matches the display, and after a change of main
display it lands part on one display and part on another. So `refit` in
`app.blood` covers the window's display again, found by its display ID, or
the main display while that one is gone, and the zoom range follows the
display's width. A full-screen Space is left to AppKit.

## Blood and Objective-C

- `cocoa.blood` declares every message the app sends as an `extern service
  Cocoa` op with `@objc("selector:")`, and every class with `@objc_class`.
  Objects cross as `Obj`, a plain pointer, under Cocoa's manual retain and
  release rules. Every selector, class and C function must also be listed in
  `ffi.symbols` in `package.blood`, or the build stops at the first one
  missing.
- Blood runs the event loop itself (`run` in `app.blood`), draining an
  autorelease pool per event. The app's Objective-C classes are registered at
  launch with `objc_allocateClassPair`, and their methods are `@c_fn`
  functions. Methods that need the app's state only post an
  application-defined event, which the loop handles with that state.
- WebKit's decision handlers are blocks: `imp_decide_policy` reads the
  block's function pointer and calls it through `BlockCall`, an `@indirect`
  op, which is the only code that needs `std.Unsafe`.
- Blood links against the newest SDK, and AppKit and WebKit switch some
  behaviour on that version: with SDK 27, WebKit draws wider scrollers with a
  track. `make build` uses `vtool` to record SDK 14.0, as the Swift build did,
  so the app looks the same as before the port.

## App icon

`App/AppIcon.icon` is an Icon Composer icon. macOS 26 and later draw its layers
with Liquid Glass, along with their dark, tinted and clear looks. `make icon`
compiles it with `actool` into `App/Assets.car`, which also holds flat bitmaps
for macOS 14 and 15, and into `App/AppIcon.icns`. Both outputs are committed so
`make app` works without Xcode.

The layers (`App/AppIcon.icon/Assets/*.svg`) are drawn with the vector-art
studio from `App/icon-art/scene.ts`, and `App/icon-art/brief.md` describes the
design. To change them:
1. Copy that folder to vector-art's `artworks/mac-reader-icon/`.
2. Render each layer with `LAYER=backdrop|heading|body pnpm art:render mac-reader-icon`.
3. Copy each `output/mac-reader-icon/illustration.svg` over the layer of that name.
4. Run `make icon`.

## Layout

- `package.blood`: the package, its `md` dependency, the frameworks and the `ffi.symbols` allowlist
- `src/main.blood`: entry point, argument errors and loading before launch
- `src/app.blood`: the app's Objective-C classes, the event loop, window setup, documents opened from Finder, the menu and key dispatch
- `src/cocoa.blood`: the AppKit, WebKit, Foundation and runtime bindings, and helpers for strings, selectors and classes
- `src/text_loader.blood`: file, stdin and clipboard loading with encoding detection
- `src/reflow.blood`: hard-wrap detection and paragraph reflow
- `src/typography.blood`: font selection, measure, zoom bounds, leading, paragraph spacing and the Markdown theme
- `src/reader_view.blood`: the source and plain text view and scroll commands
- `src/rendered_view.blood`: rendered Markdown in a transparent web view
- `src/markdown_view.blood`: holds the rendered, source and plain views and the corner icons that switch them
- `src/reader_window.blood`: borderless full-screen window with a blurred backdrop
- `src/options.blood`: CLI flags, the text source and the plain or Markdown mode
- `src/markdown_span.blood`: Markdown span extraction from `md`'s parse events
- `src/markdown_html.blood`: GitHub Flavored Markdown to HTML, with footnotes
- `src/*_tests.blood`: tests for option parsing, reflow, span extraction, HTML rendering and typography
- `App/`: the bundle's `Info.plist`, the icon source and the compiled icon
- `docs/`: images used by the README
