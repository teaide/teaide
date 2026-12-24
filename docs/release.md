# Releases: macOS and Linux

TeaIDE ships to people who do not build it as `TeaIDE.app`, for macOS 13 or later on Apple silicon, in a disk image
and a zip; and for Linux on x86_64 and arm64, as a `.deb` for Ubuntu 24.04, an `.rpm` for Fedora and openSUSE, and a
tarball for other distributions ("Linux" below); Homebrew, the AUR and Nix are in "Other Unixes". One install script fetches the right one ("The install script"). Double-clicking the app opens a window
on the start screen; there is no terminal and no browser tab to keep open. The version is in `VERSION` (0.1.2 now);
`CHANGELOG.md` says what each version holds.

## Build

```
make app
```

`make app` runs `scripts/package-mac.sh`. It builds (`scripts/build.sh --release`, dune's release profile: a release
build, whose own helpers run only on API keys and other providers, never on a plan login; `docs/dev.md`, "Development
and release builds") the core, the elements, the shell's kit and the shell with the pinned Dartea, compiles the launcher, assembles `dist/TeaIDE.app`, signs it ad hoc and makes `dist/TeaIDE-<VERSION>.dmg`
and `dist/TeaIDE-<VERSION>-macos-arm64.zip` (what the install script downloads), and writes `dist/SHA256SUMS`.
It starts from a clean `dist/TeaIDE.app` each time, so it builds whatever the checkout holds. To rebuild the release from
main:

```
git switch main && git pull && git submodule update --init vendor/teagent && make app
```

Every program in the app targets the `LSMinimumSystemVersion` of `packaging/macos/Info.plist` (13.0): the launcher
through `swiftc -target`; the core and `teaide-mcp` link, and in a macOS release build every C stub compiles, with
`-mmacosx-version-min=13.0` (`link_flags.sexp` and `macos_c_flags.sexp`, from the root `dune` file), and the
build runs with `MACOSX_DEPLOYMENT_TARGET` set to it for the vendored projects. The opam switch's libraries were
compiled for the build machine's macOS, so the linker warns about each of their objects; what they call is plain
POSIX, libcurl and libSystem, all in macOS 13. The script stops when any Mach-O in the bundle names a higher `minos`
(`vtool -show-build`) or links a library outside `/usr/lib` and `/System`.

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
- `scripts/package-mac.sh --no-build` packages what `_build` holds, and stops when that is a development build;
  `--no-dmg` stops at the app.

The disk image opens as an installer window, drawn on the board `docs/design/mockups/DmgWindow.dc.html`: 680 × 440 pt,
TeaIDE on the left and an Applications link on the right at 112 pt, an arrow between them, "Drag TeaIDE to
Applications", the macOS 15 first-open path at the bottom beside `First launch.txt`, and TeaIDE's icon as the volume's. Finder writes
the icons' names black over a background picture in dark and light mode alike, so each name sits on a light pill drawn
into the picture.
`node packaging/macos/dmg-background.mjs` renders the board's background (`?s=background`) at 1x and 2x with headless
Chrome and packs both into `packaging/macos/dmg-background.tiff` (`tiffutil -cathidpicheck`), which Finder shows on
Retina screens at 2x; run it after changing the board. `package-mac.sh` makes a writable image, has Finder lay the window
out with AppleScript (bounds, icon view, icon and text size, positions, the background in a hidden `.background`
folder, no toolbar, sidebar, path or status bar), waits for Finder's `.DS_Store`, and converts the image to a
compressed one. Finder needs a logged-in session: GitHub's macOS runners have one; over plain SSH it fails. The first
run on a Mac asks once whether the terminal may control Finder (System Settings › Privacy & Security › Automation).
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

- **Libraries.** The core and `teaide-mcp` link only `/usr/lib/libSystem`, `/usr/lib/libcurl` and `/usr/lib/libsqlite3`, which every Mac has;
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

1. Copy `TeaIDE-0.1.0.dmg` over and open it: its window says "Drag TeaIDE to Applications", with an arrow from
   TeaIDE to the Applications folder. `First launch.txt` in the image says the same as this section, and the
   window's bottom line gives the macOS 15 path.
2. The app is not signed by an identified developer or notarised yet, so macOS asks once:
   - macOS 15 and later, where right-click → Open no longer passes: open TeaIDE once and choose Done, then
     System Settings › Privacy & Security › "TeaIDE was blocked to protect your Mac" › Open Anyway, and confirm.
   - macOS 14 and earlier: right-click TeaIDE in Applications, choose Open, then Open in the dialog.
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
- macOS 13 or later on Apple silicon only; no Intel build. No Windows yet (WSL2 runs the Linux build).
- One daemon per person serves the app and the command line. If a development checkout's daemon runs the same
  project at the same time as the app's, two cores write one log: stop one (`teaide daemon stop`).
- WKWebView has no web notifications or push. The shell already says so where they would be offered.
- The page's own storage is kept per address, and each start gets a new port, so the browser-side choices reset;
  the person's layouts and settings live in the core and are kept.
- The Web Inspector exists only in `make app-debug` builds.
- A remote host gets the `teaide remote` bundle (`bin/teaide`, `bin/teaide-mcp`, `www/`), as before; the app's packs and
  skills are not part of it yet.

## Linux

TeaIDE for Linux is the same core and shell without a launcher of its own: `teaide` starts the core on the start
screen and opens its page in Chrome's or Chromium's app window (`--app=`) when one is installed, else in the default
browser (`xdg-open`). It stays in the foreground; ending it (Ctrl-C) ends the start screen's core, while the daemon and
the projects it opened run on until `teaide daemon stop`. Without a desktop
session (no `DISPLAY` or `WAYLAND_DISPLAY`, as over ssh) it prints the address and says why it opened nothing. The
phone connects as a PWA through pairing, as from the Mac. `teaide --window FOLDER` opens a project the same way; every
other verb (`teaide open`, `teaide daemon …`) is the command line of `docs/dev.md`.

### Build

```
make linux
```

On a Mac, `make linux` runs `scripts/package-linux-orb.sh`: it builds the shell here (the pinned Dartea and Node.js are
here), then the two programs in one OrbStack machine per processor, `teaide-build-arm64` and `teaide-build-amd64`
(Ubuntu 24.04; amd64 runs under Rosetta). A machine that does not exist is created and set up with
`packaging/build-machine.sh` (apt's C libraries, opam, an OCaml 5.4 switch named `teaide` with the packages of
`packaging/opam-packages`, the maintainer's `test54` versions); that takes
about half an hour the first time. Each machine copies the checkout (without `_build`, `dist` and `.git`) to
`~/teaide-src` and runs `scripts/package-linux.sh --assets <the Mac's _build/default>`. `--no-build` skips the shell's
build; `MACHINE:ARCH` arguments name other machines.

On Linux, `make linux` runs `scripts/package-linux.sh` for this machine's processor. Without options it builds
everything here (`scripts/build.sh --release`: the elements, the kit, the shell with the pinned Dartea in `$DARTEA`,
then the programs, all in dune's release profile), as CI does on a runner of each processor; `--assets DIR` takes the
shell, packs and skills from another machine's `_build/default` instead (they do not depend on the platform) and
builds only the programs, with the release profile, as the OrbStack path does; `--no-build` packages what `_build`
holds and stops when that is a development build, `--no-deb` stops at the tarball. It is plain POSIX sh with no
OrbStack in it. `scripts/build-dartea.sh DIR` clones and builds the pinned Dartea where there is none.

What it makes, in `dist/`:

```
teaide-<VERSION>-linux-<arch>/        arch: amd64 or arm64
  bin/teaide                          the core (core/bin/main.exe), stripped
  bin/teaide-mcp                      the integrations' server
  bin/rg                              ripgrep, static, from its own release (scripts/fetch-ripgrep.sh)
  www/  packs/  skills/               the shell, the workspace packs, the built-in skills
  share/applications/teaide.desktop   a menu entry (Exec=teaide)
  share/icons/hicolor/scalable/apps/teaide.svg
  VERSION  THIRD_PARTY_NOTICES.md
  licenses/                           those of libcurl, OpenSSL, zlib and libev, linked into the programs, and of ripgrep
teaide-<VERSION>-linux-<arch>.tar.gz  that folder
teaide_<VERSION>_<arch>.deb           that folder as /opt/teaide, /usr/bin/teaide, the menu entry and the icon
teaide-<VERSION>-1.<rpm arch>.rpm     the same files for dnf and zypper; rpm arch: x86_64 or aarch64
SHA256SUMS                            every archive in dist/, for the install script
```

The core finds its parts as for the app (`Node.Bundle.folder`, "What is inside" above): an installed tree's
`../{www,packs,skills}` beside `bin/teaide`, wherever the folder is. Linux names the running program by its real path,
so `/usr/bin/teaide` and `~/.local/bin/teaide`, which are links, work too.

**Libraries.** The programs need nothing of the system but glibc 2.35 or later (`libc.so.6`, `libm.so.6` and the
loader), so the tarball starts right after a person's install, with no `sudo` first. libcurl, SQLite and libev are linked in
statically: `scripts/build-linux-libs.sh`, which `package-linux.sh` runs before it builds, builds libcurl (its version
and sha256 pinned in the script, downloaded once from curl's GitHub release into `~/.cache/teaide/linux-libs`) for
HTTP and HTTPS only, over the build machine's OpenSSL and zlib, folds the three into one `libcurl.a`, takes the
machine's `libev.a` and `libsqlite3.a`, and writes the flags that link them; the root `dune` file gives those flags to `teaide` and
`teaide-mcp` when `TEAIDE_LINUX_LIBS` names that folder. Without it (a developer's build on Linux) the programs link
the system's libraries as before. `package-linux.sh` stops when a packaged program links anything beside `libc` and
`libm`, or needs a glibc newer than 2.35. Two small objects go in with them:

- `packaging/linux/glibc_floor.c` holds the floor: Ubuntu 24.04's headers and libm bind `strtol` and its kin to
  glibc 2.38's `__isoc23_strtol` and `fmod` to its 2.38 version; `ld --wrap` sends each to the version glibc has had
  since 2.17 (aarch64; 2.2.5 on x86_64). What remains, `hypot`, needs 2.35.
- `packaging/linux/ca_bundle.c`: the static OpenSSL looks for CA certificates where Ubuntu keeps them, which Fedora
  does not, so before `main`, when neither `SSL_CERT_FILE` nor `SSL_CERT_DIR` is set, it sets `SSL_CERT_FILE` to the
  first CA bundle that exists of Debian's, Fedora's, RHEL's, openSUSE's and Alpine's or Arch's (as Go and Rust's
  `openssl-probe` do). The programs it starts inherit the variable, which names the bundle they would read anyway.

Why static rather than the distributions' libraries in `lib/`: Ubuntu's libcurl brings 30 more libraries (Kerberos,
LDAP, SASL, libssh, librtmp with GnuTLS, libidn2, …), several of them LGPL, and their own configuration paths; a
libcurl built for HTTP and HTTPS needs only OpenSSL (Apache 2.0) and zlib. Each program carries its own copy (about
6 MB; the tarball grows from 26 to 31 MB on arm64, from 22 to 27 MB on amd64), so a security fix in curl or OpenSSL
means a new TeaIDE release: raise `curl_version` in `build-linux-libs.sh`, and CI's Ubuntu brings OpenSSL's.
`THIRD_PARTY_NOTICES.md` names the four libraries, and their licences ship in `licenses/`.

The `.deb`'s `Depends` is computed from what the programs link (`dpkg -S`): `libc6 (>= 2.35)`. The `.rpm` is built on
the same Ubuntu machine with `rpmbuild` (Ubuntu's package `rpm`, a build tool that ships nothing) from the same tree;
its `Requires` name `glibc >= 2.35` and the sonames `libc.so.6()(64bit)` and `libm.so.6()(64bit)`; rpm's own
dependency scan is off. `--no-rpm` skips it. Nothing else is needed on any glibc distribution:

| Distribution                      | Before the first start                                                    |
| --------------------------------- | ------------------------------------------------------------------------- |
| Ubuntu 22.04 and 24.04, Debian 12 | nothing, with the tarball (tested on all three) or the `.deb` (tested: 24.04) |
| Fedora (tested: 41)               | nothing, with the tarball or the `.rpm`                                   |
| Arch, openSUSE (untested)         | nothing, with the tarball, the AUR's `teaide-bin` or the `.rpm`           |

The tarball needs glibc 2.35 or later (Ubuntu 22.04, Debian 12, Fedora 36, current Arch); musl distributions such as
Alpine are not supported. When the programs do not start, the install script says which glibc this system has.

### The smoke test

```
make linux-smoke          # node test/e2e/linux.mjs [MACHINE:ARCH ...]
```

It runs in fresh machines, `teaide-test-arm64` and `teaide-test-amd64` by default (created when missing), from `dist/`
as `make linux` leaves it, on a scratch `HOME` and `TEAIDE_HOME` inside each:

- `scripts/install.sh` as root installs the `.deb` through apt from `file://…/dist`, its checksum verified; `teaide`
  says the version, every library it links is there, the `.deb` asks only for `libc6` and has a menu entry;
- as a person it installs the tarball into `~/.local`, with a menu entry that starts the installed program and
  programs that link nothing but glibc; a tampered download installs nothing;
- a bare `teaide` with no desktop session serves the start screen and says why it opened nothing; headless Chrome on
  the Mac (OrbStack forwards the machine's loopback) draws Home and its dock with no page errors;
- `teaide open` starts the daemon and a project core on Linux, and its page draws;
- ending `teaide` and stopping the daemon leaves no TeaIDE process.

Screenshots go to `dist/linux-smoke-<arch>-{start,project}.png`.

## Other Unixes

Beside the download page, TeaIDE is packaged for these channels. Each takes the release's files from
`https://teaide.dev/download/<VERSION>/` as published, so a channel is updated after `scripts/publish-download.sh`,
never before. Every package names its maintainer as `TeaIDE team <noreply@teaide.dev>`.

| Channel | File | How to publish | Status |
| --- | --- | --- | --- |
| rpm (Fedora, openSUSE) | `teaide-<VERSION>-1.{x86_64,aarch64}.rpm` from `make linux` | `scripts/publish-download.sh` with the other files; people run `sudo dnf install https://teaide.dev/download/teaide_x86_64.rpm` | aarch64 tested on Fedora 44 (`teaide version`, a clean removal); both tested on Fedora 41 (`dnf install`, `teaide version`); openSUSE untested |
| Homebrew cask (macOS) | `release/homebrew/Casks/teaide.rb`: the `.dmg` | `scripts/publish-homebrew.sh TAP_DIR` into a clone of `teaide/homebrew-tap`, then commit and push; people run `brew install --cask teaide/tap/teaide` | ready: `brew style` clean, `brew audit --cask --new` fails only on Gatekeeper (not notarised), installs and uninstalls from a local tap |
| Homebrew formula (Linux) | `release/homebrew/Formula/teaide.rb`: the tarball | the same tap and script; people run `brew install teaide/tap/teaide` | `brew style` and `brew audit --formula --new` clean; untested on Linux |
| AUR | `release/aur/teaide-bin/{PKGBUILD,.SRCINFO}`: the tarball | `scripts/publish-aur.sh AUR_DIR` into a clone of `ssh://aur@aur.archlinux.org/teaide-bin.git`, then commit and push (needs an AUR account with an SSH key) | `makepkg` builds both architectures with their checksums and `.SRCINFO` matches `makepkg --printsrcinfo`, on Ubuntu's makepkg; not installed with pacman on Arch |
| Nix | none yet | | not started (below) |

- **Homebrew and the signature.** The official `homebrew/cask` takes only casks that pass Gatekeeper, and disabled
  those that fail in September 2026, so TeaIDE goes there only once it is signed with a Developer ID and notarised
  ("Known limits"). A tap of our own may carry it. Homebrew 6 and later ask to trust a third-party tap
  (`brew install --cask teaide/tap/teaide` trusts the cask it names; `brew trust teaide/tap` trusts the whole tap), and
  `--no-quarantine` is gone, so the app arrives quarantined and needs the first-launch steps; the cask's caveats say
  so. The cask also links `teaide` into Homebrew's `bin`, and the core follows the link to find its parts; until the
  quarantine flag is removed, Gatekeeper stops that command too.
- **The formula on Linux** installs the tree into `libexec`; the programs carry libcurl and libev ("Linux",
  "Libraries"), so it depends on nothing. The system's glibc must be 2.35 or later.
- **The licence field.** TeaIDE is under the Functional Source License 1.1 with Apache 2.0 as the future licence
  (`LICENSE.md`, SPDX `FSL-1.1-ALv2`); the `.rpm`, the AUR package, the formula and `dune-project` say so.
- **Nix.** A flake (or an overlay, or nixpkgs itself) would fetch the tarball per system with `fetchurl` and the
  sha256 from `SHA256SUMS`, unpack it into `$out/opt/teaide` with a `$out/bin/teaide` link, and run `autoPatchelfHook`,
  so the loader points into the store (glibc then comes from nixpkgs). `meta.sourceProvenance = [ binaryNativeCode ]` and an unfree licence keep it out of
  Hydra's cache. Nothing is built yet.
- **FreeBSD and the other BSDs: unsupported.** The core is native OCaml linked against glibc, with libev and libcurl
  inside; there is no BSD build machine or CI runner, and teagent's contained shell needs bubblewrap, that is Linux
  namespaces, which FreeBSD's Linux emulation does not offer. A port needs a native build and a sandbox of its own (jails or Capsicum).
- **musl (Alpine, Void's musl flavour): unsupported.** The programs need glibc 2.35's versioned symbols and its
  loader, which `gcompat` does not provide. A musl build would mean OCaml, libev, libcurl and OpenSSL built against
  musl, as a release target of its own.

## The install script

```
curl -fsSL <base>/install.sh | sh             # macOS, or Linux into your home folder
curl -fsSL <base>/install.sh | sudo sh        # Linux system-wide: the .deb through apt
```

`scripts/install.sh.in` is POSIX sh (shellcheck-clean); dune stamps it into `_build/default/scripts/install.sh` with the download base from `release/release.ml`, and `make app` and `make linux` copy it to `dist/install.sh`. The domain is written once there (`Release.domain`, `teaide.dev`; the cloud is `cloud.teaide.dev`); the cloud's machine, its sign-in callbacks and the landing take it from the same module. The landing (`scripts/package-landing.sh`: the approved board `LandingHero.dc.html` with its fonts from `landing/fonts`, IBM Plex under the SIL Open Font License) is served by the same Caddy from `/var/www/teaide`, copied by `scripts/deploy-cloud.sh` on every deploy. It reads the release's `SHA256SUMS` from `$TEAIDE_DOWNLOAD_BASE`,
picks the file for this system from it, downloads it with curl (or wget), and installs nothing unless its checksum
matches.

- **macOS** (Apple silicon only): `TeaIDE-<VERSION>-macos-arm64.zip`, unpacked with `ditto` into `/Applications`, or
  `~/Applications` when that is not writable; a running TeaIDE is not replaced. A download by curl carries no
  quarantine flag, so the ad-hoc signed app opens without the first-launch steps; the script removes the flag from
  nothing.
- **Linux as root** with apt and dpkg: `teaide_<VERSION>_<arch>.deb` through `apt-get install`, which brings its
  `Depends`.
- **Linux otherwise** (a person, or root on Fedora or Arch): `teaide-<VERSION>-linux-<arch>.tar.gz` into
  `~/.local/share/teaide`, `~/.local/bin/teaide`, and a menu entry and icon under `~/.local/share`; as root
  `/opt/teaide`, `/usr/local/bin/teaide` and `/usr/local/share`. Running it again replaces the version installed. It
  runs `teaide version` after installing and names the distribution's command for any missing library.

Variables: `TEAIDE_DOWNLOAD_BASE`, where the release's files are (`https://teaide.dev/download/latest` by default,
"Downloads" below; the script finds the versioned names in `SHA256SUMS`; `file://` works for tests); `TEAIDE_INSTALL=deb|tarball` to choose on Linux; `TEAIDE_PREFIX` for the tarball's folder, or on macOS the folder that
gets `TeaIDE.app`.

A release is published by CI from a tag ("CI and releases", below). By hand: `make app` on the Mac, `make linux`, then upload `dist/SHA256SUMS`, the `.zip`, the `.dmg`,
both tarballs, both `.deb`s, both `.rpm`s and `scripts/install.sh` to one place. Build the Mac app and the Linux packages into the
same `dist/` (each run rewrites `SHA256SUMS` over all of them) and remove older versions' files first.

### Downloads

The release's files are served from the cloud host, by the landing's Caddy, at `https://teaide.dev/download/`
(`/var/www/teaide/download/` on the host):

| URL | What |
|---|---|
| `/download/TeaIDE.dmg` | the Mac disk image; the landing's "Download for Mac" links here |
| `/download/teaide_amd64.deb`, `/download/teaide_arm64.deb` | the Ubuntu packages; the landing's "Linux" links to amd64 |
| `/download/teaide_x86_64.rpm`, `/download/teaide_aarch64.rpm` | the Fedora and openSUSE packages |
| `/download/SHA256SUMS` | checksums of those |
| `/download/<VERSION>/` | every file under its versioned name, `install.sh` and their `SHA256SUMS` |
| `/download/latest/` | a link to the newest `<VERSION>/`: the install script's download base (`Release.download_base`) |

To publish, build (`make app`, `make linux`), then:

```
scripts/publish-download.sh dist/TeaIDE-<VERSION>.dmg dist/TeaIDE-<VERSION>-macos-arm64.zip \
  dist/teaide_<VERSION>_amd64.deb dist/teaide_<VERSION>_arm64.deb \
  dist/teaide-<VERSION>-1.x86_64.rpm dist/teaide-<VERSION>-1.aarch64.rpm \
  dist/teaide-<VERSION>-linux-amd64.tar.gz dist/teaide-<VERSION>-linux-arm64.tar.gz _build/default/scripts/install.sh
```

It logs in as `scripts/cloud-sign-in.sh` does (`ubuntu@84.12.19.186`, `~/.ssh/teaide_cloud`, the host key from
`infra/cloud/known_hosts`), installs the files root-owned, 0644, points `latest` at the version, writes both
`SHA256SUMS` on the host, and checks each URL's `Content-Length` against the file. Any subset may be published; the
stable names and the checksums follow what is there. It ends with `scripts/check-app.sh <VERSION>` (below): downloads
whose phone app was not published fail, so publish the phone app first. `scripts/deploy-cloud.sh` replaces the landing with
`rsync --delete` but leaves `download/` alone.

### The phone app

`https://app.teaide.dev` (`Release.app_origin`), the shell a phone opens to reach its Mac through the cloud
(`docs/cloud.md`), is served by Cloudflare Pages, the project `teaide-app` of the account
`<CLOUDFLARE_ACCOUNT_ID>`, apart from the cloud host. To publish it from a checkout, with the switch and
`$DARTEA` set as for any build (`docs/dev.md`):

```
scripts/publish-app.sh [OUT]
```

It builds (`dune build @default`, `npm ci` and `npm run kit` in `shell/`, `dune build @default` again), packages
`_build/default/shell/www` with `scripts/package-app.sh` (the cloud's origin and the content security policy stamped
into `index.html`, the same policy and the other headers in `_headers`), deploys the folder to the project's production
branch `main` with `npx --yes wrangler@4 pages deploy`, and makes the project and its custom domain through the Pages
API when either is missing. The API token (Cloudflare Pages Edit, and Zone DNS Edit for
`teaide.dev`) is `$CLOUDFLARE_API_TOKEN`, as the release workflow passes its secret, else on a Mac the keychain's
(account `teaide`, service `cloudflare-pages`); it goes into the environment of wrangler and the standard input of
curl, never printed or written. Store it once with `security add-generic-password -a teaide -s cloudflare-pages -w`.
The account id is `$CLOUDFLARE_ACCOUNT_ID`, else the keychain's (account `teaide`, service `cloudflare-account`);
store it once with `security add-generic-password -a teaide -s cloudflare-account -w <CLOUDFLARE_ACCOUNT_ID>`. Without
either the script fails before it builds.

It ends with the live check, which can be run alone at any time:

```
scripts/check-app.sh <VERSION> [ORIGIN]
```

It reads `index.html` at the app host (`Release.app_origin` when no origin is given), follows its `phone.js` and
takes the release stamped into it (`Phone_release.version`, its only dotted version), with a fresh query each time;
it asks again 20 times, 15 s apart (`$CHECK_APP_TRIES`, `$CHECK_APP_PAUSE`), while the CDN still serves the old files,
then fails naming what is served. A release is not done until it passes: 0.1.4 and 0.1.5 shipped without the phone
app, and phones stayed on 0.1.3 beside newer Macs.

The DNS record is set once, in the zone `teaide.dev`: `app` is a proxied CNAME to `teaide-app.pages.dev`. Pages shows
the domain active once it sees that record. Check a publish with `curl -sI https://app.teaide.dev/`: the answer
carries `content-security-policy: … script-src 'self'; connect-src 'self' https://cloud.teaide.dev
wss://cloud.teaide.dev; … frame-ancestors 'none'`. Each deploy also has its own address,
`https://<id>.teaide-app.pages.dev`, which wrangler prints.

The zone's Browser Cache TTL (4 hours by default) overrides the `max-age=0` of the scripts on the custom domain, so
until it is set to respect existing headers a phone may keep an older script for up to 4 hours after a publish.

## CI and releases

GitHub Actions run four workflows in `.github/workflows/`. Every job sets itself up through
`.github/actions/setup`: `packaging/build-machine.sh` (apt or Homebrew; on Linux opam 2.6.1's release binary from
`packaging/install-opam.sh`, since Ubuntu's opam 2.1 takes most of an hour to solve and build the switch; the switch
`test54` with `packaging/opam-packages`, our patched releases coming from the opam repository `packaging/opam-overlay`), and for the shell Node.js 24 and the pinned Dartea built by `scripts/build-dartea.sh`. The
opam switch, the Dartea checkout and dune's cache are kept with `actions/cache`, keyed on `packaging/opam-packages` (the switch also on
`packaging/opam-overlay`) and `shell/dartea.pin`, so a new pin or package version rebuilds them once. Steps run in the switch through `opam exec --`.
Third-party actions are pinned by commit, and every job has only `contents: read` but the release's publishing job.

- **CI** (`ci.yml`), on every push and pull request: Linux amd64 (`ubuntu-24.04`), Linux arm64 (`ubuntu-24.04-arm`) and
  macOS on Apple silicon (`macos-15`) each run `scripts/build.sh` (`dune build @default` with the shell) and
  `dune build @runtest`; Linux arm64 and macOS then run `scripts/build.sh --release`, the release profile the packages
  are built with. Linux amd64 also runs `test/e2e/workspace-home.mjs` in headless Chrome on replay agents, and
  keeps its screenshots when it fails. No live model and no other e2e suite runs in CI; the others run nightly. `@runtest` runs with 65536 open
  files (a macOS runner starts with launchd's 256, which `test/pbt/layout/pbt_arrangement.ml` outgrows) and with git's
  auto-maintenance off (git 2.5x runs it detached after a commit, and its lock file lands in a test's project while
  `test/pbt/maker` compares it). On Linux the job lifts Ubuntu 24.04's AppArmor limit on unprivileged user namespaces
  (`kernel.apparmor_restrict_unprivileged_userns=0`), without which bubblewrap, and so teagent's contained shell,
  cannot start a command.
- **Nightly e2e** (`nightly.yml`), every night and by hand: every suite `test/e2e/suites` runs, each in a job of its
  own on Linux amd64 from one development build, with a table of suite and result in the run's summary and the failed
  suites' screenshots and logs as artifacts (`docs/dev.md`, "The nightly e2e run").
- **Release** (`release.yml`), on a tag `v<VERSION>` or by hand: the tag must match `VERSION`, and `CHANGELOG.md` must
  have an entry for it (`scripts/release-notes.sh`), which becomes the release's notes. It builds the macOS app
  (`scripts/package-mac.sh`: the disk image and the zip), the `.deb`, the `.rpm` and the tarball natively on amd64 and arm64
  (`scripts/package-linux.sh`), the cloud server for both (`scripts/package-cloud.sh`: `teaide-cloud-linux-amd64` and
  `-arm64`) and `install.sh`, writes `SHA256SUMS` over all of them, and creates the GitHub Release. Then its `app`
  job publishes the phone app (`scripts/publish-app.sh` with the secrets `CLOUDFLARE_API_TOKEN` and
  `CLOUDFLARE_ACCOUNT_ID`; it stops with an error when either is missing) and checks that the app host serves
  `VERSION` (`scripts/check-app.sh`), so a release without its phone app ends red, and the cloud deploy that follows a
  successful release does not start. In a dry run the job only builds and packages the app. Run by hand from a
  branch, or on a tag with the mode `dry-run`, it builds everything and keeps it as the run's artifact
  `release-<VERSION>-dry-run` without publishing: `gh workflow run release.yml --ref BRANCH`. A push to any branch that
  changes how releases are built (the workflow, the setup, `scripts/build*.sh`, `scripts/package-*.sh`, `packaging/`,
  `VERSION`) runs the same dry run, so a broken package shows before a tag does.
- **Cloud deploy** (`cloud.yml`), by hand (with `certificates`: `acme`, or `internal` for a host without a public name)
  and after a release published from a tag: the arm64 server, the puppetx site rendered with puppetx at
  `infra/cloud/puppetx.pin` (`infra/cloud/build-puppetx.sh`, Rocq included, cached), then over SSH the steps of
  `docs/dev.md`: Puppet on the host, the binary in `/usr/local/bin/teaide-cloud`, `puppet apply`, a check that the host
  has every library the server links, a restart, and `/sign-in/providers` asked on loopback, through Caddy on the host,
  and for `acme` at `Release.cloud_origin` from outside. The sign-in `config.json` never passes through CI; it stays
  placed by hand (step 4), and `puppet apply` stops while it is missing. Without `CLOUD_HOST` and `CLOUD_SSH_KEY` the
  workflow skips with a notice. A push that changes `infra/cloud/`, `release/`, `scripts/package-cloud.sh` or the
  workflow only checks: it builds the server and renders the site with a throwaway key, and deploys nothing.

  The steps themselves live once, in `scripts/deploy-cloud.sh`, which the deploy job runs from the commit it checked out.

Secrets and variables (Settings, Secrets and variables, Actions); none is needed for CI or a dry run, and a published
release needs the two Cloudflare secrets:

| Name | Kind | What for |
| --- | --- | --- |
| `CLOUD_HOST` | secret | the cloud host to deploy to, `ubuntu@<address>` (or an address; the user is `ubuntu`) |
| `CLOUD_SSH_KEY` | secret | a private SSH key without a passphrase, only for deploying; the site adds its public half to the `ubuntu` account |
| `CLOUD_OPERATOR_KEYS` | variable | the operator's own SSH public keys, one per line. The site makes `ubuntu`'s `authorized_keys` exactly these and CI's key, so the deploy refuses to run without it |
| `CLOUD_ARCH` | variable | the host's processor, `amd64` or `arm64` (`arm64` when unset): the server is built on that runner, and the deploy stops when the host's `uname -m` disagrees |
| `CLOUD_RUNNER` | variable | the label of a self-hosted runner that runs every job of the deploy instead of GitHub's machines (`infra/runner`); its processor must be `CLOUD_ARCH`'s, since the server is built there |
| `CLOUD_TELEMETRY` | variable | `otlp`: the site is rendered with `--telemetry`, so the server exports OTLP with the settings in `/etc/teaide-cloud/telemetry.env`, placed by hand; the deploy stops before changing anything while the host lacks it (docs/observability.md, "On the host"). Unset, the server records nothing |
| `CLOUD_KNOWN_HOSTS` | variable | the host's `known_hosts` lines (`ssh-keyscan`, checked by hand); without it the host key is taken on first sight, with a warning |
| `CLOUDFLARE_API_TOKEN` | secret | a Cloudflare API token with Pages Edit (and Zone DNS Edit for `teaide.dev`): the release's `app` job publishes the phone app with it. A release fails without it |
| `CLOUDFLARE_ACCOUNT_ID` | secret | the Cloudflare account that holds the Pages project `teaide-app`. A release fails without it |
| `APPLE_DEVELOPER_ID_P12_BASE64`, `APPLE_DEVELOPER_ID_P12_PASSWORD`, `APPLE_SIGN_IDENTITY` | secrets | a Developer ID Application certificate (base64 of the `.p12`), its password and its name (`Developer ID Application: … (TEAMID)`): the app is signed with it and the hardened runtime instead of ad hoc (`TEAIDE_SIGN_IDENTITY` in `scripts/package-mac.sh`) |
| `APPLE_NOTARY_KEY_P8_BASE64`, `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID` | secrets | an App Store Connect API key for `notarytool`: the disk image is notarised and stapled, and the zip remade from the stapled app |

The Apple steps are in place but have never run: there is no Apple Developer account yet. The submodules
(`jongleb/teagent`, its `jongleb/dartea`) and `jongleb/puppetx` are public, so CI needs no token for them; should one
turn private, a read-only fine-grained token as the secret `SUBMODULES_TOKEN` is the slot for it.

To cut a release:

0. Read again what the model providers allow, since they change it often: Claude Code's
   [legal and compliance](https://code.claude.com/docs/en/legal-and-compliance) page and OpenAI's
   [Sign in with ChatGPT Terms](https://openai.com/policies/sign-in-with-chatgpt-terms/). A person's Claude or ChatGPT
   plan answers only that person; anything that answers other people runs on an API key or credits
   (`docs/decisions.md`, "A plan answers only its owner"). Stop the release if a page now says otherwise.
1. Change `VERSION`, move `CHANGELOG.md`'s Unreleased entries under `## <VERSION> · <date>`, merge to `main` with
   CI green.
2. Optionally `gh workflow run release.yml --ref main` and look at the dry run's artifact (GitHub offers a workflow
   to run by hand only once it is on the default branch).
3. On a Mac with the switch's environment and `$DARTEA`, run `scripts/release-check.sh` on `main`: the development
   build, `@runtest`, then every suite the nightly runs (`test/e2e/suites`), three at a time and only while the load
   average is 10 or less, then a table of every step and its result. Tag only when it ends with "everything passed";
   `scripts/release-check.sh SUITE…` runs the build, `@runtest` and those suites alone, to check a fix. The Mac-only
   suites run apart: `make app-smoke` and `make linux-smoke`.
4. `git tag v<VERSION> && git push origin v<VERSION>`. The release workflow publishes the GitHub Release, then the
   phone app; the cloud deploy follows when its secrets are set.
5. Required: the phone app at `https://app.teaide.dev` is `<VERSION>`. The release workflow's `app` job publishes and
   checks it; when it failed or the release was made by hand, run `scripts/publish-app.sh` on a Mac, then
   `scripts/check-app.sh <VERSION>` must say "serves the phone app <VERSION>". Downloads published by hand
   (`scripts/publish-download.sh`) end with the same check.

