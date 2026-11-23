# Build and run

You need: an opam switch with OCaml 5.4 (currently `test54`), a built Dartea, Node.js and Chrome (only for e2e).

```
eval $(opam env --switch=test54 --set-switch)
export DARTEA=~/Home/dartea/_build/default/bin/main.exe

dune build @default          # core, protocol, shell, elements
(cd shell && IBM_TELEMETRY_DISABLED=true npm install && npm run kit)   # Web Awesome kit and x-diff; after changing elements/ or versions
dune test                    # core tests
dune exec teaide -- ~/some/project
```

`teaide` prints an address like `http://127.0.0.1:PORT/?token=…`; open it in a browser. The project log is written to `PROJECT/.teaide/log/`.

### The `teaide` command line and the daemon
`teaide FOLDER` (or `teaide core FOLDER`) still runs one core in the foreground. Every other verb talks to this machine's daemon, which starts by itself the first time a verb needs it (`--json` prints JSON):
```
teaide daemon start|status|stop [--keep-cores]|run|attach   # one daemon per machine and person, state in $TEAIDE_HOME (~/.teaide)
teaide open [FOLDER]                     # open a project (a core per project), print its address
teaide ls [--project P]                  # projects, their worktrees, goals and agents
teaide run "goal" [--project P] [--timeout S] [--wait-person]   # headless: start, wait, print the timeline as JSON
teaide attach|logs|wait|stop g3|a7       # follow, read, wait for, stop a goal or an agent
teaide send q12 "answer"                 # answer an agent's question; teaide permit c42 once|always|deny answers a consent card
teaide threads [--worktree W] [--branch B] | thread ID | usage
teaide remote user@host[:port][/path]|user@host:path [--ssh-config F] [--remote-home D] [--accept-new] [--jump H] [--env NAME=VALUE]
teaide hosts | disconnect HOST | version | bundle FILE.tar
```
`--project` takes a project id (`p2`) or folder (the current folder by default); `--host` sends the verb to a connected host. Exit codes: 0 done, 1 failed, 2 usage, 3 daemon unreachable, 4 not found, 5 refused, 6 goal failed, 7 needs the person, 8 timed out, 9 unsupported, 10 ssh failed, 11 unknown or changed host key, 12 no matching build for the remote, 13 ssh authentication failed. A CI job runs `teaide run "…" --project . --timeout 600` and reads the JSON; with `TEAIDE_HOME` in the job's workspace the daemon and its state stay there.

`teaide remote` uses the person's own `ssh` (keys, agent, `~/.ssh/config` with ProxyJump, `known_hosts`; never a password). It copies this build to `<remote home>/versions/<build>` when the remote has the same OS and processor (checked with `sha256sum`/`shasum` against the manifest), starts or reuses the daemon there, and gives each remote project a loopback port here. For another platform, build TeaIDE there and run `teaide bundle FILE.tar`, then put the file at `~/.teaide/bundles/<os>-<arch>.tar` on this machine. Remote test: `cd test/e2e && node remote.mjs` (a user-mode `/usr/sbin/sshd` on a loopback port when it can run, else the stdio fixture `fixtures/fake-ssh.mjs`; it prints which).

End-to-end test (live events, reload, core restart):

```
cd test/e2e && npm install && node shell.mjs
```

Collaboration (two browsers on one core, see `docs/collaboration.md`): `cd test/e2e && node collab.mjs`.

Processes and the Preview (needs `python3`): `cd test/e2e && node preview.mjs`.

The Code screen and the editor's speed budgets (needs the taxonomy submodule; the TypeScript server runs through `npx`): `cd test/e2e && node editor.mjs`. It installs taxonomy's npm dependencies once into `$TMPDIR/teaide-taxonomy-modules` and links them into each scratch copy.

The terminal (runs your login shell): `cd test/e2e && node terminal.mjs`. It prints the measured keystroke latency.

The editor workbench (groups, breadcrumbs, sticky scroll, multiple cursors, folding, peek, the call and type hierarchies, inlay hints, semantic tokens, the diff editor, opening changes from widgets; taxonomy like `editor.mjs`): `cd test/e2e && node workbench.mjs`.

Every e2e test starts its sandbox or core in a process group of its own (`test/e2e/harness.mjs`) and, when it exits, ends that group only, so tests run side by side and next to a running demo without killing each other.

Source control on a scratch repository: `cd test/e2e && node scm.mjs`.

The layout rules of `docs/design.md` on every screen and state of the demo at 1440×900, 1920×1080, 1280×800 and 1024×768 (runs `demo/run.sh --project taxonomy`, so it needs `$DARTEA` and the taxonomy submodule; `TEAIDE_LAYOUT_URL=<address>` checks a demo that is already running instead; a directory as the argument keeps a screenshot of each state): `cd test/e2e && node layout.mjs [shots]`.

Workspace packs: the shell runs the Classic IDE pack (`packs/classic-ide/`) by default; `?workspace=builtin` in the address (or the palette's "Switch workspace: built-in screens", remembered per browser) runs the built-in screens instead, "Switch workspace: Classic IDE pack" or `?workspace=classic-ide` goes back; phones and tablets in the Mobile arrangement keep their own form whatever the workspace, and `?theme=g10` shows it in Carbon's light theme for comparison. The core reads shipped packs from `--packs DIR` (default `_build/default/packs`; `demo/run.sh` passes the source folder, so saving a pack's file reloads it) and a project's own from `packs/<name>/`. The pack end to end (rail, Explorer, ⌘-hover, sash drag and reload, tab move, the agent pane's question, the review's Accept, layouts, keystroke to paint; then xs rows, syntax colours, widgets that fit the dock, the board, gallery, projects and threads, the dropped palette, status-bar messages and the Explorer's file operations; `PACK_WIDGETS=all` loads every demo widget): `cd test/e2e && node workspace-pack.mjs [build] [shots]`. The layout rules on the pack's own states, then on every state of the built-in walk reached through the pack: `TEAIDE_WORKSPACE=classic-ide node layout.mjs [shots]`. The person's arrangements (sizes, docks, placed and floating views, the maximized pane, picks, per person and form of device; open documents per device) are logged as `arrangement.committed` and kept as a snapshot in `PROJECT/.teaide/layout/arrangements.json`; delete it to have the core fold the whole log again. Save layout as code writes `<Pack>Layout<Name>.elm`, a layer of the workspace program (below), into the person's layers; delete the file and the layout of that name below it comes back. `?form=desktop|tablet|phone` overrides the form of device connect.js reads from the pointer and the width.

The Tiled pack (`packs/tiled/`), a second preset where the whole centre is tiles over workspaces, as in i3, sway, dwm or Zellij: `?workspace=tiled`, the palette's "Switch workspace: Tiled pack", or the layout menu's "Workspace: Tiled" (the Classic IDE pack's header menu; in the Tiled pack the status line's layout menu offers "Workspace: Classic IDE" and the built-in screens). Workspaces 1 Code (the keys, the Explorer, a terminal), 2 Agents (the agent's thread and composer, its evidence, what waits; reviews land here), 3 Screens (the widget list, the first screen; screens and the shell's places land here), 4 Checks (problems, source control, tests), 5–9 empty. Layouts: dwindle, master and stack, columns or rows (one layout, two axes), monocle (one tile at a time with a strip of the workspace's tiles; a phone keeps the Mobile arrangement, and with `?arrangement=workbench` it shows the tiles in monocle). A file opened from the Explorer or the palette goes into the focused editor tile, else the workspace's first editor tile (the keys tile counts as one), else a new tile; a review, a screen or a place opens on the workspace that takes its kind and marks its tag when that is not the current one. Keys, after the leader ⌘; (Ctrl+; elsewhere; Escape cancels, the keys tile and the palette list them): H J K L or the arrows focus a tile, ⇧ with them swaps it, ⌥ with them moves its edge (repeat the arrow within 0.7 s to keep moving), 1–9 shows a workspace, ⇧1–9 sends the tile there, ↵ makes it the master, Space the next layout, D dwindle, V master, C columns or rows, S the other axis, M monocle, Tab and ⇧Tab the next and previous tile, X closes it, T a new terminal, O a file in a new tile (the palette opens), E the Explorer, A the agents, W what waits, G source control, / search, B the agents board, R the newest change for review; ⌘1–3 show workspaces 1–3. The mouse: a title bar dropped on another tile's middle swaps them, on its edge puts it beside, on a workspace's tag in the status line sends it there; a gap drags at frame rate and commits once; double-click a title bar for monocle. The tiling is the person's arrangement (`layout.commit` `tiled`, per person and form of device; the sizes per split), Save as code from the layout menu writes `TiledLayoutTiles.elm` into the person's layers, applied over the Tiled starter only. The journey end to end (keys, mouse, surfaces kept through retiling, an agent's review landing on its workspace, reload, Save as code, the phone, budgets): `cd test/e2e && node workspace-tiled.mjs [build] [shots]` (`PACK_WIDGETS=all` for every widget); its layout states: `TEAIDE_WORKSPACE=tiled node layout.mjs [shots]`.

Every e2e suite that drives the shell's chrome runs in either workbench: `TEAIDE_WORKSPACE=classic-ide` drives the pack's rail, documents, agent pane, palette and status bar, `TEAIDE_WORKSPACE=builtin` the side navigation, the Code screen and the header's command line; unset, a suite runs the shell's default (the pack) and stops at once if the shell drew the other chrome (it prints `workspace: …` first). The suites with no pack mode yet (preview, terminal, tests, scm, debug, debug-next, orchestra, remote, auto, gaps, soak) open the built-in screens with `?workspace=builtin` (`chrome.builtinOnly`). `test/e2e/chrome.mjs` holds what differs between the two (going to a place or a screen, the composer, what the shell said, the palette's commands, the screens on offer); a suite's checks are the same in both. The live server (`test/live`) hosts the packs when `TEAIDE_LIVE_PACKS` names their folder and then starts its script on a line from stdin; the sandbox hosts the built packs. For example `TEAIDE_WORKSPACE=classic-ide node test/e2e/agents.mjs`, `TEAIDE_WORKSPACE=builtin node test/e2e/agents.mjs`.

The workspace program (`docs/os.md` §2): the Classic IDE pack's desktop module is the starter, and the core applies layers over it, each an Elm module exposing `layer : Layer.Layer msg` (the `Layer` library, `core/layers/lib/Layer.elm`; `Layer.make`, `addStatus`, `withLayout`, `addCommand`, `bind`, `addRule`). Where they live, from the bottom up: the organization `<config>/org/Org.elm`, teams `<config>/org/teams/*.elm`, the role named in `<config>/profile.json` (`{"role": "Sre"}`) `<config>/org/roles/Sre.elm`, the project `PROJECT/.teaide/workspace/Project.elm` (then its other layer modules by name), the person `<config>/workspace/Personal.elm` (then saved layouts), the person in this project `<config>/projects/<project>-<hash>/PersonalHere.elm`; `<config>` is `$TEAIDE_CONFIG`, else `$XDG_CONFIG_HOME/teaide`, else `~/.config/teaide`. Modules of those folders that do not expose `layer` are helpers. Each folder's `settings.json` sets keys (`null` clears one; the starter's sits beside it; `statusBar.hidden: ["tokens"]` hides status items), `<config>/org/policy.json` `{"locks": {…}}` locks them. Saving a layer reloads the desktop in about 150 ms with no page reload; a layer that does not build leaves the last good desktop running (kept in `PROJECT/.teaide/os/last-good/stack.json` across restarts), the status bar says which, and Show the workspace layers (palette, or the item) shows the compiler's report. `teaide core --safe` runs the starter alone; `?safe=1` (or the palette's "Reload in safe mode") draws the starter alone in one window. Agents propose layers with `Os.proposeLayer { scope = "person", source = … }`: the proposal waits in the review queue with its preview and capability diff, and Accept writes the file. Module names teagent keeps (`Person`, `Model`, `Agent`, `Live`…) cannot be layers. The workspace program end to end (hot reload timing, a broken layer, deleted files, rules, the starter's keys and commands, an agent's proposal through the replay provider, both safe modes): `cd test/e2e && node workspace-os.mjs [build] [shots]`.

Native integrations (every product's widgets on the taxonomy demo world, and a denied consent card for a live write on each): `cd test/e2e && node integrations-native.mjs [build] [shots] [--only jira,slack,…]`. Blocks are named after the product (`jira`, `linear`, `slack`, `sentry`, `notion`, `confluence`, `vercel`, `datadog`, `pagerduty`, `grafana`, `stripe`, `postgres`, `kubernetes`, `docker`, `aws`, `launchdarkly`, `posthog`, `gitlab`, `google`, `zoom-discord`, `cross`); all of them take about half an hour. Run it on a quiet machine and never `dune build` during a run: it replaces the binaries the run uses. Each demo/live switch rebuilds every widget; `use()` waits until the `Modes` helper shows the integration's link ready in the new mode, and `quietLive()` denies the cards that AWS and Postgres widgets raise as they start on a live integration.

The demo servers live in `integrations/demo_<product>.ml` (Slack, Google, Zoom and Discord in `demo_comms.ml`; Jira's JQL and Confluence's CQL in `jql.ml`). To try one by hand, pipe JSON-RPC lines into `TEAIDE_DEMO_WORLD=taxonomy _build/default/integrations/teaide_mcp.exe <server>`.

The command palette (commands, tools with their forms and Auto results, files, `@` and `:`; run with the opam environment so the OCaml server answers `@`): `cd test/e2e && node palette.mjs`.

Find in files, replace, the Explorer's file operations, the Timeline and the palette's workspace commands on a taxonomy clone (needs the taxonomy submodule, no npm packages): `cd test/e2e && node workspace.mjs`.

GitHub (every screen and action of the GitHub workspace on the demo server, then a live GitHub entry whose writes ask the consent card; needs the taxonomy submodule, no npm packages): `cd test/e2e && node github.mjs`.

Debugging (needs `node`; the first run downloads js-debug into the cache, see below): `cd test/e2e && node debug.mjs`.
A Next.js route under the debugger (heavy: the first run clones taxonomy with its mocks and installs about 700 MB of npm packages into `$TMPDIR/teaide-taxonomy-debug`): `cd test/e2e && node debug-next.mjs`.

### Debug adapters
The `debug` integration (`teaide-mcp debug`) starts an adapter per session, found or installed on first use:
- Node and TypeScript: Microsoft's js-debug (MIT) in DAP server mode, `node dapDebugServer.js 0 127.0.0.1`. The first launch downloads release v1.140.0 (`js-debug-dap-v1.140.0.tar.gz` from github.com/microsoft/vscode-js-debug, SHA-256 checked) and unpacks it into `~/Library/Caches/teaide/js-debug-1.140.0` (`$TEAIDE_CACHE`, else `$XDG_CACHE_HOME/teaide`, else `~/.cache/teaide` off macOS). `TEAIDE_JS_DEBUG=/path/to/dapDebugServer.js` uses another copy.
- Python: debugpy (MIT). The project's `.venv`/`venv` Python or `python3` runs the program; the adapter is that Python when it imports `debugpy`, else a virtual environment the first launch creates in the cache (`debugpy-1.8.22`, `pip install debugpy==1.8.22`). While it installs, launches answer `adapter_installing`.
- OCaml: earlybird (MIT), `opam install earlybird`; it debugs bytecode (`dune build ./main.bc`) and cannot evaluate expressions.
- C, C++, Rust, Swift: `lldb-dap` from the Xcode command line tools (Apache-2.0 with LLVM exceptions); `xcode-select --install`.
`debug_adapters` tells which are ready, missing (with the install command) or installable.

TeaIDE from a phone (pairing by code, the paired device's cookie, Web Push decrypted from a fake push service and delivered to the service worker over CDP, the Mobile arrangement's flows; iPhone 15 and Pixel 8 descriptors on Chrome): `cd test/e2e && node mobile.mjs [build] [shots]`; shots are taken in g100 and g10. The Mobile arrangement under the layout rules: `cd test/e2e && TEAIDE_LAYOUT_MOBILE=1 node layout.mjs [shots]`. To try it on a real phone, start the core with `TEAIDE_ORIGIN` behind Tailscale Serve (or `TEAIDE_LAN=<this machine's private IPv4>:<port>` on a trusted network), open Phones and tablets in the header, and scan the code; `TEAIDE_VAPID_STORE=file` keeps the VAPID key in `.teaide/push/vapid.key` instead of the Keychain, and `TEAIDE_PUSH_SERVICE=<origin>` allows one more push service (tests only). The PWA icons are drawn by `node shell/kit/icons.mjs`.

The protocol changes only in `protocol/schema/schema.ml`. `shell/src/Protocol.elm` is generated and promoted by the build; nobody edits it by hand.

Live agents run in the core. A goal typed in the command line needs `.teaide/model.json` in the project:

```
{"provider": "replay", "script": "/path/to/teaide/demo/agents/taxonomy.json"}   # recorded turns, no tokens (demo and tests; dream.json for Step 2)
{"provider": "command", "command": "claude", "args": ["-p"]}                       # a program that reads the prompt on stdin
{"provider": "anthropic", "model": "claude-opus-5-5"}                               # Messages API, needs ANTHROPIC_API_KEY
```

The project must be a git repository with a commit: each goal gets a branch `teaide/<goal>` and each agent `teaide/<goal>-<agent>`, in worktrees under `.teaide/worktrees/`. `.teaide/agents.json` is optional: `{"budget": 400000, "allow": ["npm test", …], "skip": ["workspace", "files", "debug", "telemetry"]}` (the token budget per goal, terminal commands that run without a consent card, integrations agents do not get). The live agents test: `cd test/e2e && node agents.mjs` (replay, no tokens).

Project rules for agents: `AGENTS.md` at the root (every session), `dir/AGENTS.md` (files under `dir/`), and `.teaide/rules/*.md` with Cursor's front matter (`alwaysApply: true`, `globs: prisma/**, lib/db.ts`, or only `description:` for a rule the agent reads on request). `call agents.rules path=app/api/posts/route.ts` says which apply and why; `demo/widgets/74-Rules.elm` shows them. The replay provider writes every prompt it gets to `.teaide/replay/received.jsonl`, so you can see the rules and context an agent was given.

Context and Ask mode: type `@` in the command line for files, symbols, terminals, commits and problems; ⌘K on a selection in Code (or the chat button in a terminal's toolbar) opens a small prompt; the Goal | Ask switch under the command bar is remembered per browser. `agents.start_goal` and `agents.ask` take `context: [{kind: "file", path}, …]`. The bell in the header lists what happened and turns on OS notifications, which fire only while the tab is hidden. Their test: `cd test/e2e && node assist.mjs` (replay, no tokens).

Ask threads (`core/chat`, `core/converse`): every question starts a thread; follow-ups, forks and settings are events with ULIDs in `.teaide/chat/journal.jsonl` of the main checkout (a core started in a linked worktree resolves to it through `git rev-parse --git-common-dir`), and `.teaide/project.json` holds the project's identity (derived from the first root commit, the same on every clone) and this checkout's id. Each thread starts with a `placed {project, worktree, branch}` event (the worktree relative to the main checkout) and gains `linked` places when a goal started from it runs in agent worktrees; `agents.threads` filters by `worktree` and `branch`. Sharing a thread writes `.teaide/threads/<id>.jsonl` (one event per line, sorted, `merge=union` in `.teaide/threads/.gitattributes`) for git; the core imports changed sheets every 2 s, idempotently by event id. Deleting the journal loses private threads; the search index is in memory and rebuilt. Tools: `agents.threads`, `thread`, `reply`, `fork`, `rename`, `pin`, `unpin`, `archive`, `restore`, `share`, `unshare`, `delete`, `export`, and `ask` (the first turn). The browser posts turns over `/collab/feed` (`conversation.*` commands, so the author is the token's person): `Main.elm` sends them as `browser {action: "feed"}`, and `collab.js` sends them on its socket. To inspect a store: `jq -c . .teaide/chat/journal.jsonl`; a sheet reads the same way. Property tests: `test/pbt/chat`; the e2e: `cd test/e2e && node threads.mjs [build] [shots]` (replay, no tokens; it seeds `demo/agents/taxonomy.json`'s threads with `demo/agents/threads.mjs`).

Agents are also the `agents` integration, answered by the core itself (`core/roster`, `Hub.host`): `call agents.goals`, `call agents.timeline id=g1`, `call agents.schedule_goal text="Triage Sentry" every_minutes=1440` in the command line, the same tools in the palette (`>agents`), and the `Agents` module in widgets and agent programs. A new core-side capability goes the same way: a list of `Hub.served` tools given to `Hub.host`. Its test: `cd test/e2e && node orchestra.mjs` (replay, no tokens).

Property tests run with `dune test` (qcheck-core): `test/pbt/` (protocol, log, consent, restarts, widget patches, the display channel's flow control, the layout store, Save layout as code compiled by teagent, the shell's `Placement.elm` interpreted by teagent, feeds, parsers, worktree merges, the workspace's file operations against a model of the disk), `test/scm/` (LSP text and documents, find in files, hunks) and `test/ocaml/` (opam env, compiler messages, dune promote, Dream routes, opam depends). `PBT_COUNT=n` multiplies every count, `PBT_SEED=n` repeats a run (each test prints its seed). The JavaScript side (fast-check) checks `connect.js`, `display.js` (frames patched along their paths, one delivery per animation frame, acks, visibility), `layer.js` (each surface over its live slot, never replaced), the editor's positions and line breaks, the LSP document layer (`elements/js/documents.js`: answers mapped across edits, undo and redo; requests ordered after every other file's newest text), and rooms against the core through `test/pbt/oracle`: `cd test/e2e && npm install && node pbt.mjs` after `dune build` and `npm install` in `shell`. A long soak:

```
PBT_COUNT=50 dune test --force && (cd test/e2e && PBT_COUNT=20 node pbt.mjs)
```

The widget renderer under random trees and patch sequences (the shell's `Widget` module compiled on its own from `test/e2e/render/Render.elm`, so it needs `$DARTEA`): `node test/e2e/render.mjs`. It checks that a tree patched frame by frame draws the same DOM as the tree decoded whole (also lifted into a dock: the root left unopened, peeked and drawn without its first part), that keyed items keep their elements, that one changed leaf costs at most 1 ms, and, with Carbon's kit and the shell's styles loaded, that widgets made for pages drawn in a pack's density fit a dock of any width from 16 to 45 rem.

The shell's speed budgets with every demo widget (os.md §4.6): `node test/e2e/perf.mjs` (first load, switching to Widgets, a widget's round trip, first render after a reload, keystroke to paint, rendering in the log). `PROFILE=1` prints the hottest functions of the switch and the button press; `PERF_TRACE=<file>` keeps a Chrome trace of the switch to Widgets (timeline with JavaScript stacks; open it in the DevTools performance panel). Run it on power: on battery Chrome draws at 30 Hz and the frame budgets fail at about 33 ms.

The display channel's long run: `node test/e2e/soak.mjs` runs the Step 1 demo (taxonomy, every demo widget) with a browser scrolling the Widgets page and samples the core's memory (its physical footprint on macOS) every 15 s; `SOAK_MINUTES` (10), `SOAK_WARMUP_MINUTES` (2) and `SOAK_SLOPE` (2 MB a minute, the least-squares slope after the warm-up) tune it, and it prints the curve. Widget frames travel on the display channel, never in `events.jsonl`: `shell/www/display.js` holds each surface's last tree, and an `<x-surface surface="Name">` marker next to a drawn widget is what makes the core compute and send its views.

A sandbox to play with screens without teagent:

```
dune exec test/sandbox/sandbox.exe -- /tmp/teaide-play _build/default/shell/www
```

It prints an address. The sandbox scenario test: `cd test/e2e && node sandbox.mjs`.

Widgets: put `WidgetName.elm` into `PROJECT/widgets/`. The core builds it and shows it on the canvas, and rebuilds it on every edit of the file. Needs `node` and `$DARTEA`. A widget example is `core/widgets/lib/` (`Widget.elm`, `Bus.elm`) and section 8 of the spec.

## Demo
The demo comes in steps, each a real open-source project on a scratch copy with its own widgets and a recorded goal
(the replay provider: agents run for real, their model turns come from a script, no tokens are spent).
```
git submodule update --init --recursive   # vendor/teagent and its vendor/dartea, demo/projects/*
dune build @default
demo/run.sh                        # Step 1, the same as --step 1
demo/run.sh --step 1               # First try: shadcn-ui/taxonomy (Next.js), every demo widget; type: Fix the posts API crash after the Prisma migration
demo/projects/dream-setup.sh       # once, for Step 2 (about 13 minutes the first time, seconds after)
demo/run.sh --step 2               # Dream: aantron/dream (OCaml), the programmer widgets; type: Add a /health route with a test
demo/run.sh --step 3               # Onboarding on Dream: a newcomer's Welcome workspace and an approver's session (two addresses)
demo/run.sh --step 4               # The shared review queue on Dream: an owner's core, an approver and a builder who sign in through a fixture identity provider
demo/run.sh --project kaiten       # the fictional Kaiten app and its demo world
demo/run.sh --simulate             # the simulator's scripted goals instead of the core
demo/run.sh --drip                 # the simulator, widgets appear one by one
demo/check.sh demo/widgets/*.elm demo/widgets/dream/*.elm   # whether each widget builds (the latest verdict: a widget that imports an integration builds again once it is up)
```
`--project taxonomy`, `--project dream`, `--project onboarding` and `--project team` are the same as `--step 1` to `--step 4`; `TEAIDE_DEMO_DIR=<folder>` puts
the scratch copy there.
Run the core with the opam environment (`eval $(opam env --switch=test54 --set-switch)`), otherwise the OCaml LSP will be `missing` for projects without a toolchain of their own.

### Step 2: Dream
- **Project:** `demo/projects/dream`, a submodule of [aantron/dream](https://github.com/aantron/dream) (MIT, © Anton Bachin; commercial and closed-source use allowed). `demo/projects/dream-demo/dream.patch` is applied and committed in the scratch copy ("Build the demo's subset"): it leaves out `src/mirage` (needs the Mirage stack), the cram tests (they need every example and Node) and the examples whose dependencies are not installed (Reason, js_of_ocaml, Melange, TyXML JSX, Postgres).
- **Toolchain:** `demo/projects/dream-setup.sh` creates the opam switch `teaide-dream` (OCaml 5.4.0; `TEAIDE_DREAM_SWITCH` names another) with Dream's dependencies, the test libraries (alcotest, ppx_expect 0.17, ppx_yojson_conv), `ocaml-lsp-server` and `ocamlformat`, then clones the project into `$TEAIDE_CACHE/dream-build` (`~/Library/Caches/teaide` on macOS) and builds `@check @default` there. It never installs into `test54`. Run it again any time: it only installs what is missing and rebuilds when the submodule or the patch changed. Measured on an Apple M5: the switch 5 min 37 s, the packages 7 min 33 s (165 packages), the build 14 s; a second run 17 s. bisect_ppx (coverage) is not installed: its releases need ppxlib < 0.36, which does not build on OCaml 5.4.
- **Fast start:** `demo/run.sh --step 2` clones the submodule (with its history, for the git widgets), applies the patch, copies the cached `_build` in (an APFS clone, about 2 s) and writes `.teaide/toolchain.json` (`{"opam_switch": "teaide-dream"}`), so the first `dune build` is a no-op (1.3 s) and ocamllsp answers from built `.cmt` files at once. It also writes `.teaide/integrations.json` with only the code integrations on (workspace, git, lsp, terminal, tests, debug, ocaml, http) and points the replay provider at `demo/agents/dream.json`.
- **The project's toolchain** (`core/toolchain`): the core and the code integrations (lsp, terminal, tests, debug, ocaml) run in the toolchain of the project, not their own: the opam switch `.teaide/toolchain.json` names (`{"opam_switch": "<name or folder>"}`), else a local `_opam` folder, else the environment TeaIDE was started in. It is `opam env --switch=… --set-switch --sexp`, applied at start, so agents' shells, dune, ocamllsp and terminals all see the switch's PATH. `ocaml.ocaml_toolchain` and `lsp.lsp_status` say which one is active. The Code screen opens files of the toolchain's folder (library sources that go to definition reaches) read-only.
- **Widgets:** `demo/widgets/dream/` (programmer-only; the list and the tools behind each are in `decisions.md`). Four of them are screens that compose the others by `Widget.embed` (Overview, HTTP, Quality, Codebase in the side navigation); the Widgets page still lists every widget. The setup also builds `@ocaml-index`, so "Where it is used" finds uses across files at once.
- **Tests:** `cd test/e2e && node dream.mjs [shots]` (the LSP report, read-only library files, ⌥O, the widgets, the replay goal; needs the setup) and `TEAIDE_LAYOUT_STEP=2 node layout.mjs` (the layout audit on Step 2).

### Step 3: onboarding on Dream
`demo/run.sh --step 3` (the same as `--project onboarding`; needs Step 2's setup) makes Step 2's scratch copy and then:
- **The project** gains `.github/CODEOWNERS` (`demo/projects/dream-demo/CODEOWNERS`, committed as Maya Chen) and the shared thread "Adding a route to dream-web" (`demo/agents/onboarding.json`'s `threads`, a sheet under `.teaide/threads/`, committed). `TEAIDE_DEMO_WORLD` is `dream` (`integrations/dream.ml`: the Taxonomy world with a Sentry of its own, whose issues point at Dream's real lines); Sentry stays off until it is granted.
- **The organization's workspace** is `<scratch>-team/org`, a git repository copied from `demo/org/dream`: `Org.elm` (the organization's layer: the Dream team menu, Handbook, People and Team board), `roles/Backend.elm` (the role's layer: the Welcome and Tour layouts first, First tasks on the rail), `packs/dream-team/` (the team's pack: Welcome, Tour, FirstTasks, People, Handbook, TeamBoard; the core loads `<config>/org/packs/` after the shipped packs, so these widgets are pack programs and may run compositor actions), `people.json`, `policy.json` (the settings locks, the capabilities a member asks for with their approvers and the side a grant turns on, the grants), `docs/` (Markdown with ```` ```widget Name ```` fences), `imports/jira/*.json` and `imports/notion/<export>/` (an inbox: each core imports what is new on start and every 2 s; Jira issues become native issues and a board under `work/`, Notion pages become docs under `docs/`, ids and links kept), `access/` (one sheet per access request) and `onboarding/` (each member's time to a first merged change; three earlier hires are seeded).
- **Two people, two cores.** `<scratch>-team/sam` and `<scratch>-team/maya` are TeaIDE folders (`TEAIDE_CONFIG`) whose `org` links to the workspace and whose `profile.json` says who they are (`{"person":"sam-okafor","role":"Backend","team":"web"}`). The newcomer's core runs on the project and prints `TeaIDE: …`; the approver's runs on the organization's workspace (only `workspace` and `git` on) and prints `Approver (Maya Chen): …`. Open both. Ctrl+C stops both.
- **The journey:** the Welcome screen (way in, toolchain, access, the time to a first merged change), Take the tour (Next through five stops; Finish is journaled), ask the agent pane in Ask mode "How do I add a route that reads a numeric id?" (the mentor's answer cites the code and the shared thread), Request access to Sentry, then Allow in Maya's review queue, then pick DREAM-12 in First tasks, Start, Allow once, accept the change: the Welcome screen shows the time.
- **Tests:** `cd test/e2e && node onboarding.mjs [shots]` (the whole journey on the replay provider, both sessions) and the property tests `test/pbt/work` (native objects converge in any order; union laws; registers; sheets; the Jira and Notion imports keep ids and links), `test/pbt/codeowners` (CODEOWNERS round trip and odd inputs, a glob oracle) and `test/pbt/onboarding` (access requests converge and settle by their earliest answer; the metric).

### Step 4: the shared review queue
`demo/run.sh --step 4` (the same as `--project team`; needs Step 2's setup) makes Step 3's project (with its CODEOWNERS, which gives every path to `@maya-chen`) and the Dream organization (`<scratch>-team/ravi/org`, a copy of `demo/org/dream` whose `policy.json` gains `"review": [{"approvals": 1}, {"owned_by": "@maya-chen", "approvals": 2}, {"independent": true}]`), adds the demo world's GitHub remote (the agents' pull requests #102–#106 land), and starts the fixture identity provider (`test/e2e/fixtures/idp.mjs`, its people in `demo/org/team/idp-people.json`) on a free port with a fresh client secret in the project's vault (`TEAIDE_TEAM_STORE=file`, `.teaide/team/secrets/`, mode 0600). One core runs, owned by Ravi Patel (`<scratch>-team/ravi`, an approver); it prints `TeaIDE (Ravi Patel, owner): …` and the address `…/sso/start` where Maya Chen (approver) and Sam Okafor (builder) sign in, each in another browser profile. Maya's own layer (`people/maya-chen/workspace/Personal.elm`, "Maya · approver" in the status bar) shows on her desktop only.
- **The journey:** Sam types "Add a /health route with a test" in the agent pane (Step 2's recorded goal; he answers its question), the agent's diff waits in the queue; Ravi accepts it ("Approvals 1 of 2; needs an approval from @maya-chen"), Maya accepts it from her session and it is carried out; in the queue's Codex filter Maya approves #103, is asked to connect her GitHub first (the card's token field: `demo_maya-chen` on the demo server), then the consent card, and the review is hers on GitHub. Sam sees the queue without Accept. Ctrl+C stops the core and the provider.
- **Organization setup for real use:** the organization's `people.json` lists people with `seat` (full, member, guest), `role` (approver, builder, member, guest), `layer` and `github`; `policy.json`'s `"review"` list holds the review policy; `sso.json` names the issuer, `client_id`, `groups_claim` and `roles` (group to role). The client secret goes into the vault: the Keychain (service TeaIDE, account `team:sso-client`; the SCIM bearer token `team:scim`), or with `TEAIDE_TEAM_STORE=file` the files `.teaide/team/secrets/sso-client` and `scim`. Point the provider's redirect at `<origin>/sso/callback` and its SCIM client at `<origin>/scim/v2/Users`.
- **Tests:** `cd test/e2e && node team.mjs [build] [shots]` and `TEAIDE_WORKSPACE=builtin node team.mjs` (three browser contexts as three people on one core, the fixture provider, the demo GitHub server as a live entry; no real provider or GitHub), and `test/pbt/team` (the role matrix, rulings in any order, the policy, invite links, the roster, ID tokens, per-person desktop isolation).

## Build order
`shell/kit/kit.js` bundles the Melange elements from `_build/default/elements`, so build in this order:
```
dune build @default                 # compiles the elements
(cd shell && npm run kit)           # bundles them with Carbon
dune build @default                 # copies the fresh kit into _build/default/shell/www
```
Running `npm run kit` before the first `dune build` bundles stale or missing elements (e.g. header icons render empty).

## Demo projects
- `demo/run.sh` (Step 1) opens `demo/projects/taxonomy` with the `taxonomy` demo world, a git submodule of
  [shadcn-ui/taxonomy](https://github.com/shadcn-ui/taxonomy) (MIT, Next.js 13 full stack: React, Node API routes,
  Prisma, NextAuth, Stripe). The script clones it into a scratch dir with its full history; `--install` runs
  `npm install` so the TypeScript language server resolves imports (about 700 MB, a few minutes).
- The taxonomy copy runs without any account: `demo/projects/taxonomy-mocks` (patch, `.env`, seed) switches it to
  SQLite, a "Sign in as demo user" button and Stripe/Postmark stubs, committed on top of upstream. With `--install` the
  database is created and seeded; the DevServer and Preview widgets start its `npm: dev` task. See that folder's README.
- `demo/run.sh --step 2` opens `demo/projects/dream` (aantron/dream), see "Step 2: Dream" above.
- `demo/run.sh --project kaiten` opens the fictional Kaiten app (`demo/project`), which the default demo world
  (`TEAIDE_DEMO_WORLD=kaiten`) talks about.
- The sandbox's scripted agents write a few OCaml files (`src/report.ml`, `src/auth/`, `src/http/`); for taxonomy they
  are excluded from git via `.git/info/exclude`, so the Changes widget shows only real edits.

## GitHub
- `demo/widgets/80-GitHubWorkspace.elm` is all of GitHub for the project's repository (the first github.com remote); `81-PullRequestReview.elm` and `82-ActionsRuns.elm` are single screens of it, `85-PullRequestTriage.elm` joins a pull request with Sentry and the tests. All screens live in `core/widgets/lib/GitHubKit.elm`; a new standalone screen is a widget that calls `GitHubKit.program { start = GitHubKit.IssueList, scope = GitHubKit.Alone "Issues", calls = … }` and maps the tool names it needs.
- Demo: `demo/run.sh --project taxonomy`. The repository is the project's first github.com remote; without one it is the first repository of the signed-in user, which in the demo world is `taxonomy-team/taxonomy`.
- Real GitHub: in the Integrations widget switch GitHub to Live and give it `GITHUB_PERSONAL_ACCESS_TOKEN` (scopes `repo`, `read:org`, `notifications`, `project`); it is kept in the Keychain. The entry uses the official remote server's `all` toolset. Every changing call then shows the consent card.
- The demo server's tools and shapes follow github/github-mcp-server; when that server renames a tool, change `integrations/demo_github.ml` and the name in `GitHubKit.elm` together.
- **Pull requests in the review queue** (`core/inbox`): the core reads the open pull requests of the project's github.com remote through the `github` integration when it connects and then every `TEAIDE_QUEUE_EVERY` seconds (120), and lands those an agent wrote or that ask the signed-in person's review; drafts wait. `call queue.pulls vendor=codex` lists them, `call queue.refresh` reads GitHub now, and `demo/widgets/86-AgentPullRequests.elm` is the queue's GitHub screen. `demo/run.sh --project taxonomy` adds the `github` remote, so the demo world's pull requests from Claude Code, Codex, Cursor, Copilot and Devin (#102–#106, `integrations/taxonomy_github.ml`) land. On real GitHub the token comes from the Keychain as above; nothing is written without the consent card. The suite: `cd test/e2e && node queue-external.mjs [build] [shots]` (and `TEAIDE_WORKSPACE=builtin`), against the demo server reached as a live entry; never github.com. Property tests: `test/pbt/inbox` (attribution, the snapshot's JSON, the queue's merge, the ruling's write).
