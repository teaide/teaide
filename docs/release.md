# TeaIDE.app: the macOS release

TeaIDE ships to people who do not build it as `TeaIDE.app`, for macOS 13 or later on Apple silicon, in a disk image.
Double-clicking it opens a window on the start screen; there is no terminal and no browser tab to keep open. The
version is in `VERSION` (0.1.0 now); `CHANGELOG.md` says what each version holds.

## Build

```
make app
```

`make app` runs `scripts/package-mac.sh`. It builds the core, the elements, the shell's kit and the shell with the
pinned Dartea, compiles the launcher, assembles `dist/TeaIDE.app`, signs it ad hoc and makes `dist/TeaIDE-<VERSION>.dmg`.
It starts from a clean `dist/TeaIDE.app` each time, so it builds whatever the checkout holds. To rebuild the release from
main:

```
git switch main && git pull && git submodule update --init vendor/teagent && make app
```

What it needs:

- Xcode's command line tools (`swiftc`, `codesign`, `hdiutil`); the full Xcode is not needed.
- opam with the switch in `$TEAIDE_OPAM_SWITCH`, `test54` by default.
- Node.js; `shell/node_modules` is installed with `npm ci` when it is missing.
- `$DARTEA`, the absolute path of the pinned Dartea compiler (`docs/dev.md`, "The pinned Dartea"). It defaults to
  `~/Home/dartea/_build/default/bin/main.exe`, and the build stops when that is not the pinned one.

Variants:

- `make app-debug` (`scripts/package-mac.sh --debug --no-dmg`): a launcher whose page can be inspected (right-click,
  Inspect Element). Release builds cannot be. It replaces `dist/TeaIDE.app` but not the disk image; run `make app`
  again before handing the app on.
- `scripts/package-mac.sh --no-build` packages what `_build` holds; `--no-dmg` stops at the app.
- A new version: change `VERSION`, add its entry to `CHANGELOG.md`, `make app`. The core, the start screen's footer,
  the About panel and the disk image's name all read it.

The icon is `packaging/macos/AppIcon.svg` (a tea cup and a leaf in Carbon's gray 100, gray 10 and teal on macOS's icon
grid). `node packaging/macos/icon.mjs` draws it into `packaging/macos/AppIcon.icns` with headless Chrome and
`iconutil`; the build only copies the `.icns`.

## The smoke test

```
make app-smoke          # node test/e2e/app.mjs [dist/TeaIDE.app] [--no-window]
```

It runs on a temporary `TEAIDE_HOME` and `TEAIDE_CONFIG`, never the person's, and needs Chrome and the taxonomy submodule.

- **The bundle:** its version, its parts, only system libraries, a valid ad-hoc signature.
- **The environment:** started as launchd starts it, the launcher reads the login shell's environment.
- **The core, started as the launcher starts it** (`TeaIDE --address`), in headless Chrome:
  - the start screen draws with its version in the footer and no page errors;
  - a clone of the taxonomy demo opens from the prompt in the same tab, on the Agents canvas;
  - ending the launcher stops its core, the daemon and the project's core.
- **The real window**, opened by LaunchServices as a double-click opens it
  (`open TeaIDE.app --args --smoke --open FOLDER`), so its core gets the login shell's environment. The WKWebView
  window shows on screen for 15 to 30 seconds and checks itself:
  - the start screen draws, and the folder opens in the same window;
  - ⌘1, ⌘2, ⌘E, ⌘J, ⌘K, ⌘P, ⌘N and ⌘/ reach the page; ⌘2 shows Diff, ⌘1 Agents, ⌘E the code panel, ⌘K the palette;
  - no menu item binds them;
  - ⌘Q, ⌘W, the Edit menu and full screen are in the menus;
  - the page reports no errors.

  Then it quits as ⌘Q does, and the test checks that its core and its daemon stopped. The JSON line it prints says
  how each check went. `--no-window` skips this part.

## What is inside

```
TeaIDE.app/Contents/
  Info.plist              dev.teaide.TeaIDE, the version from VERSION
  MacOS/TeaIDE            the launcher: Swift, AppKit and WebKit only
  Helpers/teaide          the core (core/bin/main.exe)
  Helpers/teaide-mcp      the integrations' server (integrations/teaide_mcp.exe)
  Resources/www/          the shell (_build/default/shell/www)
  Resources/packs/        the workspace packs (Classic IDE, Tiling WM, Live tiles)
  Resources/skills/       the built-in skills, with ui-ux-pro-max's data
  Resources/AppIcon.icns, VERSION, THIRD_PARTY_NOTICES.md
```

- **Libraries.** The core and `teaide-mcp` link only `/usr/lib/libSystem` and `/usr/lib/libcurl`, which every Mac has;
  the build checks this with `otool -L` and stops if another library appears. Nothing is carried in
  `Contents/Frameworks`.
- **The launcher.** It is Swift built with `swiftc`, with no Xcode project and no code but Apple's frameworks, so it
  adds no licence to a closed product. Tauri was the other choice: its licence (MIT or Apache-2.0) would also do, but
  it brings a Rust toolchain and a few hundred crates for what is one window.
- **How the core finds its parts.** Beside its program, in this order (`Node.Bundle.folder`):
  1. a macOS app's `Contents/Resources/{www,packs,skills}`;
  2. an installed tree's `../{www,packs,skills}`;
  3. dune's `_build/default/{shell/www,packs,skills}`.

  `--shell`, `--packs` and `TEAIDE_SKILLS` still override them. The daemon starts project cores with the same program,
  so they find the same parts.

## How it runs

- **Start.**
  - The launcher reads the person's environment from their login shell (`$SHELL -l -i`, at most 10 s), as a terminal
    would have it, so `git`, `claude`, opam and node are found where the person put them. Started from a terminal or a
    test instead, it passes its own environment on.
  - It starts `Helpers/teaide core` with no folder (the start screen) in a process group of its own, in the home
    folder, and reads `TeaIDE: http://127.0.0.1:PORT/?token=…&launcher=1` from its output.
  - The window shows "Starting TeaIDE…" until then. Its size and place are remembered.
- **Opening a project.**
  - The start screen asks this machine's daemon to open the folder; the daemon is started from the app's own core when
    none runs. It starts the project's core, and the page goes there in the same window.
  - Pages on loopback stay in the app. Any other link opens in the person's browser.
  - What the page opens in a new tab (⌘-Enter on the start prompt) opens in a new window.
  - File pickers, `alert` and `confirm`, and downloads (to `~/Downloads`) work as in a browser.
- **Keys.** The page gets every key first; a menu acts only on a key the page leaves.
  - The menus bind none of ⌘1, ⌘2, ⌘E, ⌘J, ⌘K, ⌘P, ⌘N and ⌘/.
  - They do hold ⌘Q, ⌘H, ⌘W, ⌘M, the Edit menu (⌘Z, ⇧⌘Z, ⌘X, ⌘C, ⌘V, ⌘A), Reload (⌘R), zoom (⌘0, ⌘+, ⌘−, kept
    across launches), full screen (⌃⌘F), and File, New Window.
- **Quit.** ⌘Q, or closing the last window:
  - stops the start screen's core;
  - when the daemon runs this app's build, stops it too, with the projects' cores.

  A daemon of another build (a development checkout's) is left alone. When one already runs at start, the app asks
  whether to stop it, since projects opened from the window would otherwise run on that build. A core left by a force
  quit is stopped at the next start (`~/.teaide/app-core.pid`).
- **Where things are.**
  - `~/.teaide`: the daemon, its projects and their cores, shared with the `teaide` command line. Its `logs/app.log`
    has the launcher's and the start screen core's output; `logs/daemon.log` and `logs/<project>.log` have the rest.
  - `~/.config/teaide`: layers, trust and the profile, as for the command line.
  - The window's page data (each viewer's choices kept in the browser) is in WebKit's store for `dev.teaide.TeaIDE`.
- **The command line from the app:** `/Applications/TeaIDE.app/Contents/Helpers/teaide` is the same `teaide`
  (`teaide version` says `teaide 0.1.0, build …`).

## First launch on another Mac

1. Copy `TeaIDE-0.1.0.dmg` over, open it, and drag TeaIDE to Applications. `First launch.txt` in the image says the
   same as this section.
2. The app is not signed by an identified developer or notarised yet, so macOS asks once:
   - macOS 14 and earlier: right-click TeaIDE in Applications, choose Open, then Open in the dialog.
   - macOS 15 and later, where right-click → Open no longer passes: open it once and choose Done, then System
     Settings, Privacy & Security, "TeaIDE was blocked…", Open Anyway, and confirm.
   - Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/TeaIDE.app`.
3. The start screen opens. Type a folder's path, `@` for a recent project, a git URL to clone, or `user@host`.
   Opening a folder for the first time asks whether to trust it.

## What the demo machine needs

- **git** (Xcode's command line tools: `xcode-select --install`). Without it, macOS offers to install the tools the
  first time TeaIDE calls git.
- **claude** (Claude Code), when the agents' model is the command provider; or `ANTHROPIC_API_KEY` in the login
  shell's environment for the Anthropic provider.
- **Chrome**, for the widget maker's design self-review.
- **For OCaml projects such as sqlgg:** opam with the project's switch, and `ocaml-lsp-server` in it.
- **For JavaScript and TypeScript projects:** node.

The start screen's footer names what it did not find on the login shell's PATH: git, claude, Chrome, node and opam.
Without them TeaIDE still runs; the parts that need them say so where they are used. The environment is read once
when the app starts, so quit and reopen it after installing something.

## Known limits

- Not signed with a Developer ID and not notarised, hence the first-launch steps above. No auto-update.
- macOS 13 or later on Apple silicon only; no Intel build, no Windows or Linux.
- One daemon per person serves the app and the command line. If a development checkout's daemon runs the same
  project at the same time as the app's, two cores write one log: stop one (`teaide daemon stop`).
- WKWebView has no web notifications or push. The shell already says so where they would be offered.
- The page's own storage is kept per address, and each start gets a new port, so the browser-side choices reset;
  the person's layouts and settings live in the core and are kept.
- The Web Inspector exists only in `make app-debug` builds.
- A remote host gets the `teaide remote` bundle (`bin/teaide`, `bin/teaide-mcp`, `www/`), as before; the app's packs and
  skills are not part of it yet.
