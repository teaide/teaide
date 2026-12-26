# Build and run

On a new machine, `make setup` does everything below at the pinned versions (the opam packages' own dependencies are opam's choice), in an opam switch named `teaide` (or
`$TEAIDE_OPAM_SWITCH`) and with Dartea in `_dartea/`; then `make build`, `make test` and `make run PROJECT=…`.

You need: an opam switch with OCaml 5.4 (currently `test54`), the pinned Dartea built (below, "The pinned Dartea"), Node.js and Chrome (only for e2e). jsonkit comes from opam (`opam install jsonkit.1.1.0`, with `ppxlib` 0.39). The core gzips the shell's files with `decompress` (MIT, `packaging/opam-packages`; `opam install decompress.1.6.0`). httpun-ws is our patched 0.2.0 from `packaging/opam-overlay` (`decisions.md`, "A closed peer never freezes the cloud server"): `opam repository add teaide-overlay packaging/opam-overlay --this-switch && opam install httpun-ws.0.2.0+teaide`.

```
eval $(opam env --switch=test54 --set-switch)
export DARTEA=~/Home/dartea/_build/default/bin/main.exe

dune build @elements/elements
(cd shell && IBM_TELEMETRY_DISABLED=true npm install && npm run kit)   # host.js and kit.js
dune build @default          # core, protocol, shell, elements
dune test                    # core tests
dune exec teaide -- ~/some/project
```

### Development and release builds

The build decides which kind of TeaIDE it is, fixed when it is compiled (`core/build`): `dune build --profile release`
makes a **release** build, any other profile (the default `dev`, so every local `dune build`, the playground and the
tests) a **development** build. No setting or environment variable changes it.

- **Development**: TeaIDE's own helpers (the widget maker, the critic, planners, parts, arrangers, design reviews and
  any turn outside a chat's own session) may run on the Claude Code or Codex sign-in on this machine, so a Claude or
  ChatGPT plan works for testing.
- **Release**: what people download. Standalone helpers need a provider from **With a key**, such as the Anthropic
  API, OpenRouter or an OpenAI-compatible local endpoint. Claude Code and Codex edit code and build widgets in
  the live chat session on the person's own sign-in (`Model.worker`'s `Own`). **Any command** can answer its
  owner's chats. Settings → Model lists Replay under "For tests" in development builds. A release build refuses
  to save or pick it. Demo doubles do not run either: an integration
  whose use is `demo` is off in a release build (TeaIDE's own integrations run as before), so nothing made-up reaches
  Waiting for you or the widget maker.

Claude Code and Codex edit and run checks in the current chat via `session__read`, `session__grep`,
`session__edit`, `session__write` and `session__shell`. TeaIDE disables their file and shell tools and runs
its MCP calls through teagent. `session__shell` runs in the chat's checkout under the system's
sandbox (`core/checkout_shell`); a folder with no git commit still gets a sealed copy. Commands that need the network,
act outside the project or change git's state use `terminal__run_command`, which asks first. A chat turn pauses at 200 calls and
can continue. Edits land before a command runs and at the end of the turn;
what a command changed is a diff of its own. In a project, `toolchain__set` asks before saving
its build environment.

The same native session builds widgets with `widget__build`, inspects them with `widget__look` and exercises
them with `widget__act`. A running widget stays in the chat with Undo. When it needs a project command,
`integration__declare` uses the same typed proposal and consent sheet as the hosted widget maker.
**Add command** writes `.teaide/commands.json` and refreshes the project's Commands tools. Calls to the new
command still go through their own consent. Hosted widget requests run through the maker.

In the code a bare run on a plan login needs `Build.development`, evidence only a development build has: `Claude.run`
and Codex's `Ephemeral` thread take it, and `Model.helper` hands it out only in a development build. `scripts/build.sh
--release` builds the release profile; `scripts/package-*.sh` build with it and stop when `_build` holds a development
build. To try a release build beside the usual one: `dune build --profile release --build-dir _build_release @default`.

### The pinned Dartea

The shell (`shell/www/main.js`) is compiled with one Dartea only: the one `shell/dartea.pin` names, `commit <hash>`
now (Dartea main at f97a87e, untagged) and `version <x.y.z>` once Dartea tags a release. `$DARTEA` must be the absolute
path of that compiler; there is no fallback (the Dartea teagent vendors is older and is never used for the shell). On
every build `shell/pin/check.exe` checks it and stops the build with a message saying what to do when:

- `DARTEA` is not set, is relative, or names no executable file;
- for a commit pin: the compiler is not built inside a git checkout, the checkout's HEAD is another commit, a tracked
  file under its `bin/` or `lib/` has uncommitted changes, or one is newer than the binary (it was not rebuilt);
- for a version pin: `$DARTEA --version` prints another version.

It writes `_build/default/shell/dartea.stamp` (the compiler's path, the pin and the binary's digest), and `main.js`
depends on it, so dune compiles the shell again whenever the compiler's binary changes, and never otherwise. To move
the pin: build the new Dartea commit, write its hash (or its version) into `shell/dartea.pin`, rebuild. The check's
property tests: `dune build @test/pbt/pin/runtest --force`.

The served `shell/www/main.js` is `dartea make --minify`: Dartea's own minifier, which wraps the program in a function
(only `globalThis.Dartea` is global) and keeps the `/*! */` licence header; `dartea.LICENSE.txt`, which that header
names, is written beside it (the core's static server does not serve `.txt` files, so the browser gets a 404 for it). The same program unminified is `_build/default/shell/main.dartea.js`; to debug
with readable code, copy it over a copy of `www/main.js` and put its `main.dartea.<screen>.js` chunks beside it (it
loads them by those names). The screens behind `Html.Split` (the palette, the notification panel, the threads, the
phones, Projects, an Ask thread, the review queue, the file portal, the phone's threads, notifications and device settings) are chunks beside `main.js`,
`main.<screen>.js`, which it loads by `import()` the first time the screen shows, with the screen's skeleton until then;
`shell/www/dune` and `shell/dune` declare each. Nothing outside the program reads
its other names:
`connect.js` reaches it through `globalThis.Dartea` and the ports' keys. The shell's build no longer needs esbuild;
`npm run kit` and `test/e2e/pbt.mjs` still do.

`teaide` prints an address like `http://127.0.0.1:PORT/?token=…`; open it in a browser. The project log is written to `PROJECT/.teaide/log/`.

The macOS app, `TeaIDE.app` and its disk image: `make app` (`scripts/package-mac.sh`), then `make app-smoke` (`node test/e2e/app.mjs`); `docs/release.md` says what is inside, how it runs and how it is released. A core finds its shell, packs and skills beside its program: in a macOS app's `Contents/Resources`, at an installed tree's root (`bin/teaide` beside `www/`, `packs/`, `skills/`), else in `_build/default`; it looks beside the program and beside the file a link to it names, so `_build*/install/default/bin/teaide` works as well as `main.exe`, and `teaide-mcp` is found in any `_build*/install/default/bin`. When no packs folder is found, or the Home starter does not build, the core runs the built-in Home it keeps (the shipped `packs/home/Home.elm`, compiled into it). `--shell`, `--packs` and `TEAIDE_SKILLS` override them. `teaide version` names the release in `VERSION`. A fresh install, end to end: `dune build --root . --profile release --build-dir _build_release @default`, then `cd test/e2e && node fresh-install.mjs` (about a minute): an installed tree with a fresh config and home, untrusted, trusted with a slow integration, no git repository, no git on the PATH, the launcher, an empty folder, no packs, dune's links, `main.exe`, and a project Home.elm that does not compile, each to a real Home with no error.

### The `teaide` command line and the daemon
`teaide FOLDER` (or `teaide core FOLDER`) still runs one core in the foreground. `teaide` with no folder (or `teaide core` alone) runs a core in `$TEAIDE_HOME/launcher` with only the git integration, whose printed address carries `launcher=1`; a bare `teaide` (or `--window` on any core) also opens that address in Chrome's or Chromium's app window, else the default browser (`xdg-open`, `open`), and says so when there is no desktop session (Linux without `DISPLAY` or `WAYLAND_DISPLAY`); its page is the workspace's start surface with no project: the start prompt opens a folder (a path completes folders), clones a repository (`file://`, `https://`, `git@…`; the folder gets -2, -3… when taken), connects to a host (`user@host`) or opens a recent project (`@` and its name; most recently worked on first, from `.teaide/log/events.jsonl`), and goes to the project in the same tab; Start: Projects and Start: Setup list the projects and the ways to start under it. It starts the daemon only to open, clone or connect. `teaide .` opens the current folder as before. Every other verb talks to this machine's daemon, which starts by itself the first time a verb needs it (`--json` prints JSON):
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
teaide evidence export --project P --from YYYY-MM-DD --to YYYY-MM-DD [--merged] [--agents] [--format json|html] --out FILE
teaide evidence verify FILE [--project P]   # docs/evidence.md; both read the journal directly, no daemon
```
A project rests when nobody needs it: the daemon asks each core every 30 s (`TEAIDE_REST_LOOK_MS` for tests) and, after 20 idle looks in a row (10 minutes), stops its process and holds its port. The first connection to that port, `teaide open` or any verb starts the core again at the same address and token, so a page left open goes on. A core is not idle while a page or a program is connected, a goal or an answer goes on or waits for the person, a message is queued, a schedule is due later, a terminal runs a program, or it can be reached from elsewhere (signed in to the cloud, or the Wi-Fi door open). `core/resting` holds the rule; `test/e2e/rest.mjs` and `ssh-window.mjs` walk it.

With `TEAIDE_LIVES_WITH=<pid>` a daemon or a core ends by itself, its cores and tools with it, within a second or two of that process ending, however it ended. Every e2e suite sets it to itself (`test/e2e/lifetime.mjs`); set it for a preview too, to the shell or the agent that shows it.

`--project` takes a project id (`p2`) or folder (the current folder by default); `--host` sends the verb to a connected host. Exit codes: 0 done, 1 failed, 2 usage, 3 daemon unreachable, 4 not found, 5 refused, 6 goal failed, 7 needs the person, 8 timed out, 9 unsupported, 10 ssh failed, 11 unknown or changed host key, 12 no matching build for the remote, 13 ssh authentication failed. A CI job runs `teaide run "…" --project . --timeout 600` and reads the JSON; with `TEAIDE_HOME` in the job's workspace the daemon and its state stay there.

`teaide remote` uses the person's own `ssh` (keys, agent, `~/.ssh/config` with ProxyJump, `known_hosts`; never a password). It installs TeaIDE in `<remote home>/versions/<build>` (no root needed), starts or reuses the daemon there, and gives each remote project a loopback port here. When the remote has the same OS and processor, it copies this build (checked with `sha256sum`/`shasum` against the manifest). For another platform it takes, in order: a bundle at `~/.teaide/bundles/<os>-<arch>.tar` on this machine (`teaide bundle FILE.tar` on a machine like the remote makes one); the build already there, when it is this version; else this version's Linux tarball from the release (`https://teaide.dev/download/<VERSION>/`), which the remote downloads with curl or wget, or, when it cannot, this machine downloads and copies over ssh. The tarball is checked against the release's `SHA256SUMS` first. A version with no release (a development build after a release) fails with exit 12 and names the bundle route. Tests point the downloads elsewhere with `TEAIDE_DOWNLOAD_BASE`. End to end, against an Ubuntu 22.04 container with sshd: `make linux`, then `cd test/e2e && node remote-linux.mjs`.

The evaluation set (agent quality by numbers, on replay at no cost): `node test/eval/run.mjs`; see `docs/eval.md`. The words an agent's prompt spends, by section, for a planner and a part on a fixture with the catalog's default integrations (a stand-in model, no tokens): `node test/eval/prompt-words.mjs [build] [scratch]`.

End-to-end test (the home screen, its apps and the switcher):

```
cd test/e2e && npm install && node workspace-home.mjs
```

Every e2e test starts its sandbox or core in a process group of its own (`test/e2e/harness.mjs`) and, when it exits, ends that group only, so tests run side by side and next to a running demo without killing each other.

The interface is the Home pack (`packs/home/`, `docs/home.md`), the OS shell: the home screen, its dock and apps, Chats, the editor surface and the phone. It is the only one; the built-in screens, the Classic IDE, Tiled and Live tiles packs, the old Mobile arrangement and `?theme=g10` were removed on 2026-12-13 (`docs/decisions.md`), and an old `?workspace=` value opens Home. The core reads shipped packs from `--packs DIR` (default `_build/default/packs`; `demo/run.sh` passes the source folder, so saving a pack's file reloads it) and a project's own from `packs/<name>/`. The person's arrangements (sizes, picks, the home screen's pages, per person and form of device; open documents per device) are logged as `arrangement.committed` and kept as a snapshot in `PROJECT/.teaide/layout/arrangements.json`; delete it to have the core fold the whole log again. Save layout as code writes `<Pack>Layout<Name>.elm`, a layer of the workspace program (below), into the person's layers; delete the file and the layout of that name below it comes back. `?form=desktop|tablet|phone` overrides the form of device connect.js reads from the pointer and the width. End to end: `cd test/e2e && node workspace-home.mjs [build] [shots]`, and for the phone and pairing `node devices.mjs`, the installed app `node pwa.mjs`, Chats `node chats-window.mjs`, how an agent's Markdown answer reads there `node rich-answers.mjs [build] [shots]` and its reader under fast-check `node markdown.mjs`, the editor's changes `node changes-surface.mjs`, a failed program's output and its undone edits `node failed-output.mjs`, a person's whole path through a release `node person-path.mjs`.

The workspace program (`docs/os.md` §2): the Home pack's desktop module is the starter, and the core applies layers over it, each an Elm module exposing `layer : Layer.Layer msg` (the `Layer` library, `core/layers/lib/Layer.elm`; `Layer.make`, `addStatus`, `withLayout`, `addCommand`, `bind`, `addRule`). Where they live, from the bottom up: the organization `<config>/org/Org.elm`, teams `<config>/org/teams/*.elm`, the role named in `<config>/profile.json` (`{"role": "Sre"}`) `<config>/org/roles/Sre.elm`, the project `PROJECT/.teaide/workspace/Project.elm` (then its other layer modules by name), the person `<config>/workspace/Personal.elm` (then saved layouts), the person in this project `<config>/projects/<project>-<hash>/PersonalHere.elm`; `<config>` is `$TEAIDE_CONFIG`, else `$XDG_CONFIG_HOME/teaide`, else `~/.config/teaide`. Modules of those folders that do not expose `layer` are helpers. Each folder's `settings.json` sets keys (`null` clears one; the starter's sits beside it; `statusBar.hidden: ["tokens"]` hides status items), `<config>/org/policy.json` `{"locks": {…}}` locks them. Saving a layer reloads the desktop in about 150 ms with no page reload; a layer that does not build leaves the last good desktop running (kept in `PROJECT/.teaide/os/last-good/stack.json` across restarts), the status bar says which, and Show the workspace layers (palette, or the item) shows the compiler's report. `teaide core --safe` runs the starter alone; `?safe=1` (or the palette's "Reload in safe mode") draws the starter alone in one window. Agents propose layers with `Os.proposeLayer { scope = Os.Person, source = … }`: the proposal waits in the review queue with its preview and capability diff, and Accept writes the file. Module names teagent keeps (`Person`, `Model`, `Agent`, `Live`…) cannot be layers.

A server the core starts gets the core's environment without any integration's declared `needs`, then its own variables. The secrets it `needs` are resolved when it starts, from the core's environment or else the Keychain (`secret:<NAME>`), and are never kept in the parsed configuration. A server that exits, closes or stays silent shows `restarting` with its exit code and the end of its stderr (secrets blanked). It starts again after 1, 2, 4… s, at most 60, and only its own module is missing meanwhile. `TEAIDE_KEYCHAIN=memory` keeps secrets in the core's process (tests only). Property tests: `dune build @test/pbt/integration/runtest --force` (`pbt_hub`).

The demo servers live in `integrations/demo_<product>.ml` (Slack, Google, Zoom and Discord in `demo_comms.ml`; Jira's JQL and Confluence's CQL in `jql.ml`). To try one by hand, pipe JSON-RPC lines into `TEAIDE_DEMO_WORLD=taxonomy _build/default/integrations/teaide_mcp.exe <server>`.

A widget's text fields (`Widget.textInput`, `findInFiles`, `replaceInFiles`) keep their text in the shell (`shell/src/Typing.elm`): the field draws the newest text typed whatever the core echoes and survives being redrawn, the first change goes to the core at once and, while the person types, at most one change per 60 ms tick, always the newest; a press or a submit in the widget first sends the text its fields still owe, so the core never acts on an older one. A press is read in the view the person pressed on, which may be older than that text, so a press never carries a field's text: `update` reads it from the model (Devices' Continue, `ContinueAtWork`). Its property tests: `cd test/e2e && node typing.mjs` (fast-check on the compiled module).

The system layer's queue (`shell/src/System.elm`: one item at a time, oldest first, an exact count, nothing lost or twice, what was put aside never again, the home screen's view without questions) has its property tests the same way: `cd test/e2e && node system.mjs`.

### The nightly e2e run
`.github/workflows/nightly.yml` runs every e2e suite each night at 02:17 UTC on GitHub's Linux amd64 runners, on replay
agents and local fakes: no live model, no real cloud, no secrets. Each suite's job installs Chrome and uv (`uvx` runs
the Store's MCP apps from PyPI) as a Mac has them. `test/e2e/suites` lists every `.mjs` file in
`test/e2e`: `run` for a suite (with `webkit` when it also drives WebKit, `release` when it also needs `_build_release`),
`mac` for a suite only a Mac runs, with the reason (`app.mjs` and `linux.mjs`, which `make app-smoke` and
`make linux-smoke` run before a release), `helper` for what the suites import. `@runtest` fails while a file has no line
there, and `scripts/e2e-suites.sh run` prints the suites. One job builds the development build and leaves it in dune's
cache; each suite then runs in a job of its own, which takes the build from that cache; a failed suite does not stop
the others.

To read a run: Actions, Nightly e2e, the run. Its summary is a table of every suite and its result (pass, fail, or did
not run when its job failed before the suite started), and the Mac-only suites with their reasons. A failed suite keeps
the artifact `e2e-<suite>` for 14 days: its output (`<suite>.log`), its screenshots, and the logs of the cores it
started (`.teaide/log/` in its scratch folders).

To run one suite, or a few, by hand: Actions, Nightly e2e, Run workflow, with their names separated by spaces, or
`gh workflow run nightly.yml --ref BRANCH -f suites="sign-in workspace-navigation"`; empty runs them all. GitHub
offers a workflow to run by hand only once it is on the default branch. On this machine: `cd test/e2e && node
<suite>.mjs [build] [shots]`, or `scripts/release-check.sh <suite>…` (`docs/release.md`, "To cut a release").

### Attaching to the core's jobs (K6)
Every goal, question and person's review runs as a teagent job under the core's root job, `teaide` (`Servers.Core`, `docs/kernel.md` K6). The core serves that tree on a Unix socket only its user can open: `PROJECT/.teaide/kernel.sock`, or, when that path is longer than a socket allows (103 bytes), `teaide-<md5 of the project path>.sock` in `$XDG_RUNTIME_DIR` or the temp folder. teagent's own binary is the client (`dune build vendor/teagent/bin/teagent.exe`):

```sh
teagent --attach PROJECT/.teaide/kernel.sock jobs            # the tree: numbers, names, quotas, what each used, how it ended
teagent --attach PROJECT/.teaide/kernel.sock follow 3        # what job 3 and the jobs under it heard, as JSON lines, until it ends
teagent --attach PROJECT/.teaide/kernel.sock kill 3 why      # kill job 3 and everything under it
```

Jobs are named for what they run: `goal g12`, `agent a14, planner`, `agent a15, part, round 1` (its session under it as `…, session`), `agent a16, widget: <title>`, `agent a17, arranger`, `question k20`, `review <shot>`. Killing a goal's job stops the goal over the core's own Stop path (its agents end as stopped). When an integration comes up after the core started, the next goal that uses its API does not fit the root's OS; the core then makes a new root with the hub's APIs as they are and serves it at the same socket, so the jobs of the old root drop out of `jobs`.

### Debug adapters
The `debug` integration (`teaide-mcp debug`) starts an adapter per session, found or installed on first use:
- Node and TypeScript: Microsoft's js-debug (MIT) in DAP server mode, `node dapDebugServer.js 0 127.0.0.1`. The first launch downloads release v1.140.0 (`js-debug-dap-v1.140.0.tar.gz` from github.com/microsoft/vscode-js-debug, SHA-256 checked) and unpacks it into `~/Library/Caches/teaide/js-debug-1.140.0` (`$TEAIDE_CACHE`, else `$XDG_CACHE_HOME/teaide`, else `~/.cache/teaide` off macOS). `TEAIDE_JS_DEBUG=/path/to/dapDebugServer.js` uses another copy.
- Python: debugpy (MIT). The project's `.venv`/`venv` Python or `python3` runs the program; the adapter is that Python when it imports `debugpy`, else a virtual environment the first launch creates in the cache (`debugpy-1.8.22`, `pip install debugpy==1.8.22`). While it installs, launches answer `adapter_installing`.
- OCaml: earlybird (MIT), `opam install earlybird`; it debugs bytecode (`dune build ./main.bc`) and cannot evaluate expressions.
- C, C++, Rust, Swift: `lldb-dap` from the Xcode command line tools (Apache-2.0 with LLVM exceptions); `xcode-select --install`.
`debug_adapters` tells which are ready, missing (with the install command) or installable.

The protocol changes only in `protocol/schema/schema.ml`. `shell/src/Protocol.elm` is generated and promoted by the build; nobody edits it by hand.

The API parity ratchet (`shell/apiparity`, next to Law 0's `shell/law0`) enforces DESIGN.md's "no private API": whatever a built-in app does, a widget can do with the same rights.
- **What it counts.** It lists every protocol command, event and reply the shell's Elm uses (a `Protocol` constructor of `Command`, `Body` or `Reply`, named as a value or a pattern, never in a comment, string or type). It then lists every one the widget library (`core/widgets/lib/*.elm`) reaches. A command or reply counts as reached when a definition calling `Elm.Kernel.Agent.call` writes its kind, as `People.invite` writes `person.invite`. An event counts when a `Live.listen` follows its kind.
- **The baseline.** What the shell uses and no widget reaches is private. `shell/apiparity/baseline` lists it, one `command|event|reply <kind>` per line. In `@runtest`, a new private use fails. A message the baseline lists that a widget now reaches fails too: the baseline is stale.
- **The MCP column.** A command a widget reaches must be an MCP tool too (docs/mcp.md): `Mcp_api.Call` generates one per widget call. `shell/apiparity/baseline-mcp` lists what is not, and is empty.
- **Lowering it.** Run `dune exec shell/apiparity/main.exe -- write shell/src core/widgets/lib shell/apiparity/baseline shell/apiparity/baseline-mcp`. It refuses to add an entry. To use a new message from the shell, first give the widget library a module that reaches it with the runner's rights, as `People` and `Phone` do.
- **What it does not see.** Protocol use from the shell's JavaScript (`elements/js`, such as the invite dialog's `/collab/feed`) is outside the count.
- **Its tests.** `shell/apiparity/test_apiparity.ml` (qcheck) tests the parsing.

Live agents run in the core. A goal typed in the command line needs `.teaide/model.json` in the project:

```
{"provider": "replay", "script": "/path/to/teaide/demo/agents/taxonomy.json"}   # recorded turns, no tokens (demo and tests; dream.json for Step 2)
{"provider": "command", "command": "claude", "args": ["-p"]}                       # a program that reads the prompt on stdin
{"provider": "anthropic", "model": "claude-opus-5-5"}                               # Messages API, needs ANTHROPIC_API_KEY
```

Both stream (D52, D10). `claude` always runs with `--output-format stream-json --include-partial-messages --verbose` (TeaIDE adds them and drops other output flags): its thinking and text stream into the agent's Thinking section, and the job is charged the usage its `result` reports. Another program streams the same way with `"output": "stream-json"`; without it, it prints plain text and its tokens are estimated from the length of the text, which the agent pane marks with `≈` and "estimated". The `anthropic` provider streams (`stream: true`, `thinking: {type: "adaptive", display: "summarized"}`) and caches the system prompt, the conversation's first message and the conversation after it. A replay turn may carry `"thinking"` (a string or lines) and `"counted": "estimated"`; with `"wait"` its thinking and reply stream over that many seconds.

The project must be a git repository with a commit: each goal gets a branch `teaide/<goal>` and each agent `teaide/<goal>-<agent>`, in worktrees under `.teaide/worktrees/`. `.teaide/agents.json` is optional: `{"budget": 400000, "allow": ["npm test", …], "skip": ["workspace", "files", "debug", "telemetry"]}` (the token budget per goal, terminal commands that run without a consent card, integrations agents do not get).

Project rules for agents: `AGENTS.md` at the root (every session), `dir/AGENTS.md` (files under `dir/`), and `.teaide/rules/*.md` with Cursor's front matter (`alwaysApply: true`, `globs: prisma/**, lib/db.ts`, or only `description:` for a rule the agent reads on request). `call agents.rules path=app/api/posts/route.ts` says which apply and why; `demo/widgets/74-Rules.elm` shows them. The replay provider writes every prompt it gets to `.teaide/replay/received.jsonl`, so you can see the rules and context an agent was given.

Skills for agents: a skill is a folder with `SKILL.md` (front matter `name`, `description`, optionally `globs`) and reference files, text only (nothing in a skill is ever run). They are found in TeaIDE's `skills/` (built into `_build/default/skills`; `TEAIDE_SKILLS=<folder>` names another), the person's `<config>/skills/`, the organization's `<config>/org/skills/` and the project's `.teaide/skills/`; by name the project wins, then the organization, then the person, then TeaIDE. Every agent's prompt lists them (name, source, description); a skill whose `globs` match the files the work touches comes in whole, and so does `design-workflow` when the work is visual (its words or files). Agents read the rest with `Agents.skill { name = "…" }` and `Agents.skillFile { name = "…", path = "reference/….md" }`; `call agents.skills` lists them with the hidden and the rejected ones. Built in: `impeccable` (Apache-2.0) and `ui-ux-pro-max` (MIT, with its data), both vendored without their scripts (`THIRD_PARTY_NOTICES.md`), and TeaIDE's own `carbon-design` (widgets and packs; the widget maker writes with it), `project-widgets` (the maker's recipes for widgets about the person's project) and `design-workflow`.

Code for agents (`core/code`): every agent session and question opens its prompt with a repository map, the project's files as git sees them ranked for the task, each with its top-level definitions, at most `map_tokens` (2 500) tokens, in the prefix the provider caches. The `code` integration's `code.search {query, glob?, limit?}` finds a name (as a word, definitions first) or text in the same files, with an agent's staged changes, and answers `{hits: [{file, line, snippet, kind: definition | use | text}], more}`; ripgrep when `rg` is on the path, else the core's own scan. A goal journals `goal.measured` (turns, fresh, cached and output tokens, seconds) before `goal.ended`. The properties: `dune build @test/pbt/code/runtest --force`.

The design workflow: when a goal touches UI the agent states the product and context, proposes two or three directions and picks one, writes `DESIGN.md` (with a ```` ```tokens ```` block of `spacing:` and `type:` in pixels) before code, implements, then shoots and critiques the real UI and iterates. The `design` integration: `design.search {domain: style|palette|typography|ux|chart|product|stack, query, stack?, limit?, row?}` (BM25 over the skill's CSVs, natively), `design.screenshot {url | file | widget, viewports?, label?}` and `design.critique {url | file | widget, viewport?, label?}` (headless Chrome over its DevTools pipe; the critique also runs axe-core 4.6.3 and IBM Equal Access in the page and adds their WCAG 2 violations under the check `accessibility`; every shot keeps a snapshot of its visible elements' boxes and computed styles beside its PNG; `TEAIDE_CHROME` names the executable; a `url` must be on loopback and asks the person first, a `file` is drawn from the agent's tree and staged changes with nothing else reachable, a `widget` is the shell's `#/screen/<Name>`). `design.zoom {url | file | widget, element | region, viewport?, label?}` shoots one element (a CSS selector, with 16 px around it) or region at twice the pixels, at most about 1000 px on its long edge, with each finding the critique measured drawn as a numbered box measured in the page (`core/design/marks.js`); the answer lists the findings with the same numbers and their boxes. `design.diff {before, after, label?}` compares two shots in a page of their own (`pixelmatch.js`, a port of pixelmatch's algorithm, ISC; its properties in `cd test/e2e && node pixels.mjs`): the pixels that changed, their regions, a shot of them marked and shots of the largest regions before and after side by side, and from the two style snapshots what moved, resized or restyled in each element (`Design.Styles`). `design.review {shot, against?, subject?}` asks a critic apart from the author (`Design.Critic`, a fresh model turn with no author's words, cue `critic: <subject>`, replayed from a script's `critiques`): one question per finding of the shot's `design.critiqued`, where "no defect" drops a finding that is not must-fix, and claims it can point at, each checked with `elementFromPoint` on the live target (the shot's style snapshot when the target no longer loads) and kept as `verify` when no measurement of its check names that element; with `against` it also says which shot is better, asked in both orders and kept only when both agree. Shots are kept in `PROJECT/.teaide/design/shots/`, served at `/shots/<id>.png` to the session, logged as `design.shot` and `design.critiqued`, and shown in the agent's evidence beside the review; the Claude provider sends a shot to the model as an image where the newest message names it. The demo: `demo/agents/design.json` (regenerate with `node demo/agents/design/script.mjs`); to try it, put `{"provider": "replay", "script": "<repo>/demo/agents/design.json"}` in a project's `.teaide/model.json` and start the goal "Design a deploy status page for taxonomy".

Context and Ask mode: type `@` in the command line for files, symbols, terminals, commits and problems; ⌘K on a selection in Code (or the chat button in a terminal's toolbar) opens a small prompt; the Goal | Ask switch under the command bar is remembered per browser. `agents.start_goal` and `agents.ask` take `context: [{kind: "file", path}, …]`. The bell in the header lists what happened and turns on OS notifications, which fire only while the tab is hidden.

Ask threads (`core/chat`, `core/converse`): every question starts a thread; follow-ups, forks and settings are events with ULIDs in `.teaide/chat/journal.jsonl` of the main checkout (a core started in a linked worktree resolves to it through `git rev-parse --git-common-dir`), and `.teaide/project.json` holds the project's identity (derived from the first root commit, the same on every clone) and this checkout's id. Each thread starts with a `placed {project, worktree, branch}` event (the worktree relative to the main checkout) and gains `linked` places when a goal started from it runs in agent worktrees; `agents.threads` filters by `worktree` and `branch`. Sharing a thread writes `.teaide/threads/<id>.jsonl` (one event per line, sorted, `merge=union` in `.teaide/threads/.gitattributes`) for git; the core imports changed sheets every 2 s, idempotently by event id. Deleting the journal loses private threads; the search index is in memory and rebuilt. Tools: `agents.threads`, `thread`, `reply`, `fork`, `rename`, `pin`, `unpin`, `archive`, `restore`, `share`, `unshare`, `delete`, `export`, and `ask` (the first turn). The browser posts turns over `/collab/feed` (`conversation.*` commands, so the author is the token's person): `Main.elm` sends them as `browser {action: "feed"}`, and `collab.js` sends them on its socket. To inspect a store: `jq -c . .teaide/chat/journal.jsonl`; a sheet reads the same way. Property tests: `test/pbt/chat`.

Agents are also the `agents` integration, answered by the core itself (`core/roster`, `Hub.host`): `call agents.goals`, `call agents.timeline id=g1`, `call agents.schedule_goal text="Triage Sentry" every_minutes=1440` in the command line, the same tools in the palette (`>agents`), and the `Agents` module in widgets and agent programs. A new core-side capability goes the same way: a list of `Hub.served` tools given to `Hub.host`.

A goal its token budget stopped (`goal.ended` `over_budget`) can go on: "Raise budget and continue" in the agent pane or on the board, or `call agents.continue goal=g12 budget=800000`, raises the budget of that goal alone (`goal.budget_raised`; `.teaide/agents.json` stays as it is) and resumes each agent the budget stopped in its own worktree (`agent.resumed`). Every agent's session is journaled as teagent events in `.teaide/log/agents/<agent>.jsonl`; a resumed agent replays its journal (no model call for the turns it already had) and goes on from there, so it keeps its conversation and its staged work. An agent with no journal (stopped before this existed) starts its task again with a note of its steps and the files it read and changed. `Agents.Course` folds a goal's events into where it stands; its property tests: `dune build @test/pbt/core/runtest --force` (`pbt_course`).

A watchdog (`core/watch`) holds an agent that shows no sign of life (no model reply, tool answer or event of it) for `"unresponsive_minutes"` of `.teaide/agents.json` (default 5; waiting for the person never counts) to be not responding: it journals `agent.unresponsive` with what it waited on, `agent.responding` when it is heard from again, and the agent pane says so in the goal's turn card with Retry the turn (`agent.retry`, journaled `agent.retried`: the session replays its journal and makes the call it waited on anew) and Stop. An exception in an agent's run ends it as `agent.faulted` `run_broke` instead of leaving it silent, and a model command that exits before it reads the prompt is a `command_exited` fault. A replay turn takes `"wait": "never"` for a call that never returns. Property tests: `dune build @test/pbt/watch/runtest --force`.

Every goal is a session (`core/sessions`): the composer follows up the goal shown after any ending (`agents.send`, `goal.followed`), `@title` sends it to one agent, New goal (⌘N) starts another; `agents.rewind` takes back the latest follow-up (`goal.rewound`: its merges leave the branch, a widget it changed goes back), `agents.hand_off` gives an agent's work to a new one; `agents.session`, `set` and `undo_setting` read and change a session's model, budget, what runs without asking and place (`session.set`, `session.undone`; defaults from `.teaide/agents.json` with `"model"`, `"models"`, `"allow"`, `"tools"`, `"place"`, and the person's own `agents.json` over it), and letting more run without asking waits for one plain yes; `agents.sessions`, `pin_session` and `unpin_session` list and pin goals and Ask threads. From the shell: `teaide send g3 "…"`, `teaide sessions [--query Q]`, `teaide rewind g3`. Property tests: `dune build @test/pbt/sessions/runtest --force`. Asks about TeaIDE itself (`Route` surface `arrangement`) run one turn: by name from the catalogue with no model (`Layout.Summoning`), else one model turn of typed operations (`Layout.Arranging`, replay `demo/agents/arranging.json` under `"arrangements"`), committed to the layout store and undone with `agents.undo_arrangement`. A message that asks for another kind of work than its chat's gets `{"elsewhere": …}` from `agents.send` and starts nothing until the person picks Start a new chat or Keep it here (`"keep": "here"`).

Where a goal goes is decided before any agent runs (`core/route`): words that ask for a widget, a panel, a layout, a theme or a shortcut of the IDE, and nothing about code, make it a workspace goal (`goal.routed`, `by: hints`); "for the team" or "for this project" puts it in `.teaide/workspace/` (which git keeps), anything else in the person's own TeaIDE folder (`$TEAIDE_CONFIG/widgets/`); the core reads widgets from both and from the project's `widgets/`, and no longer creates that folder. A widget goal is one widget-maker turn (`Maker.made`), shown as one agent that asks Keep or Discard, never a planner; when no integration gives its data, the maker says which one it needs and writes nothing. Words about code (tests, fixes, files) make it a project goal; anything else goes to the planner, which answers with a typed plan (`core/plan`): one ```json block with `target` (`project`, `workspace` or `ambiguous`, which asks the person one question), and for the project either `no_work` with its reason or `tasks`, each a short `title` and a self-contained `brief`, with a one-line `split` reason when there is more than one. Tasks are never read out of prose; a brief that points at another task ("above", "the first part") gets the other briefs appended. `agent.spawned` carries the title; an older event's title is the label before its first colon or its first clause, cut on a word boundary. Replay scripts may record the maker's turns under `widgets`. The maker works on typed answers: a tool that declares an answer schema (MCP's `outputSchema`; TeaIDE's own `workspace`, `git` and `terminal` declare theirs in `integrations/answer.ml` tables beside their tools) gets a record type per object of the answer, a decoder and an encoder, and the typed calls `nameLive` (a `Sub`) and `nameOnce` (a `Cmd`) that hand the widget a `Feed T` (`core/integration/typed.ml`, its round trip in `dune build @test/pbt/typed/runtest --force`); the model reads them in `.teaide/brief.md` and never writes a decoder. Once a widget builds, the maker runs it once against the live integrations (`Widgets.Host.sighted`: what it draws once every source it listens to has answered, 15 s at most): data that did not fit, an error state, or an empty state although data came (once) go back to the model like a build error, three attempts in all. Then it shoots the widget at 288 × 720 (a dock) and 960 × 720 (a tab) with `design.critique` (the agent's own shots, labelled `self-review N`), asks the critic of `design.review` about what the widget itself can fix (not the shell's spacing, type sizes, size hierarchy or accessibility, which are TeaIDE's own), sends the findings that stand and what the critic saw back for at most two rounds, keeps the round with the fewest findings, not the last, the critic's pairwise preference in both orders settling a tie (`Design.Rounds.best`), and says "Checked: no must-fix findings" or what is left in its question and its summary. The recipes it writes with are the built-in `project-widgets` skill.mjs`). Their property tests: `dune build @test/pbt/core/runtest --force` (`pbt_plan`). A running goal has Stop in the agent pane's header and a running agent Stop in its thread (the rulings `Widget.StopGoal` and `Widget.StopAgent`), and the board's Stop goal asks the same way: a small danger dialog first. A bare stop word in the composer ("stop", "стоп", "cancel", "отмена") while a goal runs opens that dialog instead of starting a goal; with none running it says there is nothing to stop.

Property tests run with `dune test` (qcheck-core): `test/pbt/` (protocol, log, consent, restarts, widget patches, the display channel's flow control, the layout store, Save layout as code compiled by teagent, the shell's `Placement.elm` interpreted by teagent, feeds, parsers, worktree merges, the workspace's file operations against a model of the disk), `test/scm/` (LSP text and documents, find in files, hunks) and `test/ocaml/` (opam env, compiler messages, dune promote, Dream routes, opam depends). `PBT_COUNT=n` multiplies every count, `PBT_SEED=n` repeats a run (each test prints its seed). The JavaScript side (fast-check) checks `connect.js`, `display.js` (frames patched along their paths, one delivery per animation frame, acks, visibility), `layer.js` (each surface over its live slot, never replaced), the editor's positions and line breaks, the LSP document layer (`elements/js/documents.js`: answers mapped across edits, undo and redo; requests ordered after every other file's newest text), and rooms against the core through `test/pbt/oracle`: `cd test/e2e && npm install && node pbt.mjs` after `dune build` and `npm install` in `shell`. A long soak:

```
PBT_COUNT=50 dune test --force && (cd test/e2e && PBT_COUNT=20 node pbt.mjs)
```

The widget renderer under random trees and patch sequences (the shell's `Widget` module compiled on its own from `test/e2e/render/Render.elm`, so it needs `$DARTEA`): `node test/e2e/render.mjs`. It checks that a tree patched frame by frame draws the same DOM as the tree decoded whole (also lifted into a dock: the root left unopened, peeked and drawn without its first part), that keyed items keep their elements, that one changed leaf costs at most 1 ms, and, with Carbon's kit and the shell's styles loaded, that widgets made for pages drawn in a pack's density fit a dock of any width from 16 to 45 rem.

A sandbox to play with screens without teagent:

```
dune exec test/sandbox/sandbox.exe -- /tmp/teaide-play _build/default/shell/www
```

It prints an address.

Widgets: put `WidgetName.elm` into `PROJECT/widgets/`. The core builds it and shows it on the canvas, and rebuilds it on every edit of the file. Needs `node` and `$DARTEA`. A widget example is `core/widgets/lib/` (`Widget.elm`, `Bus.elm`) and section 8 of the spec.

### The cloud, locally
[`cloud.md`](cloud.md) says what cloud v0 is. To play one person with two devices on one machine, give each "device" its own `TEAIDE_CONFIG` and `TEAIDE_HOME` in a scratch folder. The server needs `dream`, `sqlite3`, `sqlgg` and `kdf` from opam; `sqlgg` is only a build tool here (see `decisions.md`).
```
dune build --root . ./cloud/server/main.exe ./core/bin/main.exe
_build/default/cloud/server/main.exe --port 8790 --db $S/cloud.sqlite        # teaide-cloud once installed

export A="env TEAIDE_CONFIG=$S/mac/config TEAIDE_HOME=$S/mac/home"
export B="env TEAIDE_CONFIG=$S/iphone/config TEAIDE_HOME=$S/iphone/home"
$A teaide cloud login --name Greg --server http://127.0.0.1:8790 --device Mac
$B teaide cloud login --name Greg --server http://127.0.0.1:8790 --device iPhone
$B teaide cloud devices
$A teaide core $S/project               # prints its token; once signed in, a core keeps its link open
$B teaide cloud connect Mac [--relay]   # prints http://127.0.0.1:PORT: the Mac's core; add ?token=… from A
```
`TEAIDE_CLOUD_LAN=<ip>` makes a core also offer its LAN address for direct connections; loopback is always offered. The SQL lives only in `cloud/server/sql/*.sql`. A dune rule runs `sqlgg` to generate `cloud_sql.ml`, and `test/pbt/cloud/no_raw_sql` fails if hand-written server code calls SQLite or holds SQL text. Tests: `dune build --root . @test/pbt/cloud/runtest` (codecs, the store with an account per identity, the pending sign-ins, every provider's sign-in against fakes, the hub, the channel, the server's telemetry against its own OTLP receiver with no secret in any exported byte), and `cd test/e2e && node cloud.mjs` (a server behind a TLS front with a throwaway CA, and two cores, relay then direct, a working `/ws`; it needs `openssl` on the PATH). `TEAIDE_CLOUD=http://127.0.0.1:8790` gives a core its server (`https://` for any host, `http://` only on this machine or the local network; `TEAIDE_CLOUD_CA=FILE` is the only root for an `https://` loopback server), so Home's Sign in and Your devices work; a local server offers providers only from a config file (`--config`, docs/cloud.md) and sign-in by name only with `--local-sign-in`. `node sign-in.mjs` drives the sign-in sheet against fake providers, `node devices.mjs` the rest (the devices, Add a device, Revoke, Sign out), and `@test/pbt/cloud/runtest` includes `pbt_cloud_account` (a revoked device leaves the list, another name gets an account of its own, sign-out forgets).

The machine for the server is Puppet written with puppetx, in `infra/cloud/site.ml` (its own dune project, outside the teaide build). Where TeaIDE lives is written once, in `release/release.ml` (`Release.cloud_host`, `Release.cloud_origin`, `Release.cloud_port`); `infra/cloud/release` is a link to that folder, so the machine and the server read the same constants. The site, for a fresh Ubuntu 24.04 host (arm64 or amd64):

- **Caddy** in front (`Caddy.server`): HTTPS for `Release.cloud_host` with certificates it gets and renews over ACME, port 80 redirected, HTTP/1.1 and HTTP/2, `reverse_proxy` to `127.0.0.1:Release.cloud_port` (WebSockets, so `/link`, pass through), and nosniff, DENY framing, a strict referrer and HSTS on every answer.
- **The server** as the sandboxed systemd unit `teaide-cloud` (user `teaide-cloud`, `ReadWritePaths=/var/lib/teaide-cloud`): `/usr/local/bin/teaide-cloud --interface 127.0.0.1 --port Release.cloud_port --db /var/lib/teaide-cloud/cloud.sqlite --config /etc/teaide-cloud/config.json --base-url Release.cloud_origin`. It listens on loopback only.
- **Telemetry**, only when rendered with `--telemetry`: the unit gets `--telemetry /etc/teaide-cloud/telemetry.env`, a file of `OTEL_*` lines placed by hand like the sign-in config (`Placed.file`, `teaide-cloud:teaide-cloud` 0600, never in the repository; `docs/observability.md`, "Cloud server"). Without it the server records nothing.
- **Oracle's Ubuntu image** ships `iptables-persistent` with a final `REJECT` in `INPUT`, which ufw's chains would sit behind: the site purges `iptables-persistent` and `netfilter-persistent` and deletes that rule before ufw is enabled. A host with 1 GB of memory gets a 2 GB `/swapfile`, on at boot.
- **The sign-in config** `/etc/teaide-cloud/config.json` (docs/cloud.md) is never in the repository or in the rendered Puppet: the operator puts it on the machine by hand, and the site (`Placed.file`) makes it `teaide-cloud:teaide-cloud` 0600 and never touches its content. While it is missing, `puppet apply` fails on `Exec[placed /etc/teaide-cloud/config.json]` and the unit is not started.
- **Backups**: the timer `teaide-cloud-backup.timer` runs `/usr/local/sbin/teaide-cloud-backup` daily (`Persistent=true`, up to 30 minutes late at random), which copies the database with sqlite3's `.backup` to `/var/backups/teaide-cloud/cloud-<Mon…Sun>.sqlite`: the last seven days, each day overwriting last week's.
- **ufw** drops everything but 22, 80 and 443; **sshd** is hardened and lets in only the group `admins`, whose one member is the image's `ubuntu` account with the operator's key (puppetx's `No_lockout` policy refuses a site that would lock everyone out).

Render it with puppetx's switch (puppetx needs Rocq); `out/` is ignored by git. The site needs puppetx's `Host` and `Calendar`; its branch `prove-readers` (until merged) adds the proofs that Caddy 2.6.2, systemd 255.4 and Puppet 8.4.0 read what it writes, and runs the placed-config check as argument arrays with no shell: `Release.cloud_host` goes through `Host.v`, puppetx's proven DNS-name parser, when the site is rendered, and the loopback address and the backup calendar are literals checked at compile time (`{%host|127.0.0.1|}`, `{%calendar|daily|}`). `--operator-key FILE` holds the `ubuntu` account's SSH public keys, one per line (blank lines and `#` comments skipped), and its `authorized_keys` becomes exactly those. Where there is no puppetx checkout (CI), `OCAMLPATH=$(infra/cloud/build-puppetx.sh DIR)` clones and builds the commit `infra/cloud/puppetx.pin` names, in an OCaml 4.14 switch `puppetx` with Rocq:
```
cd infra/cloud
eval $(opam env --switch=4.14.0 --set-switch)
OCAMLPATH=$HOME/Home/puppetx/_build/install/default/lib dune build --root . ./site.exe
./_build/default/site.exe out --operator-key ~/.ssh/id_ed25519.pub             # production: ACME certificates
./_build/default/site.exe out --operator-key ~/.ssh/id_ed25519.pub --internal-ca   # a test machine without a public name: Caddy's own CA
./_build/default/site.exe out --operator-key ~/.ssh/id_ed25519.pub --telemetry     # also: the server exports OTLP with /etc/teaide-cloud/telemetry.env
```
The server binary is built for Linux in the build machine of its processor (`teaide-build-arm64` for the Oracle Ampere host), from a copy of the checkout with `vendor/teagent` filled in, as `make linux` copies it:
```
orb -m teaide-build-arm64 sh -c 'rsync -a --delete --exclude=/_build --exclude=/dist --exclude=node_modules --exclude=.git --exclude=/.claude --exclude=/.teaide --exclude=/.playwright-mcp --exclude=/demo/projects "$1/" ~/cloud-src/ && cd ~/cloud-src && eval "$(opam env --switch=teaide --set-switch)" && scripts/package-cloud.sh' sh "$PWD"
orb -m teaide-build-arm64 cat /home/$USER/cloud-src/dist/teaide-cloud-linux-arm64 > teaide-cloud-linux-arm64
```
Deploying, on a fresh host (`HOST` is `ubuntu@<address>`; on OrbStack use `orb -m MACHINE` and the Mac's paths instead of `scp`/`ssh`):
1. The name: an A (and AAAA) record for `Release.cloud_host` pointing at the host; ports 80 and 443 open in the cloud's own network rules (Oracle: the subnet's security list), so ACME's challenge reaches Caddy. Oracle's Ubuntu images also carry iptables rules of their own (`/etc/iptables/rules.v4`) that reject all but 22: check 80 and 443 from outside after the first apply.
2. `ssh HOST 'sudo apt-get update && sudo apt-get install -y puppet'` (Puppet 8 from Ubuntu).
3. The binary: `scp teaide-cloud-linux-arm64 HOST:` then `ssh HOST 'sudo install -m 0755 teaide-cloud-linux-arm64 /usr/local/bin/teaide-cloud'`.
4. The secret: `scp config.json HOST:` then `ssh HOST 'sudo install -D -m 0600 config.json /etc/teaide-cloud/config.json && rm config.json'`. Keep `config.json` (and Apple's `.p8`, placed the same way next to it) outside the repository. With `--telemetry`, place `telemetry.env` (its OTLP endpoint and headers) the same way, as `/etc/teaide-cloud/telemetry.env`.
5. `scp -r out HOST:site` then `ssh HOST 'sudo puppet apply --modulepath site/modules site/manifests/site.pp'`. A second run changes nothing.
6. Check: `curl https://cloud.<domain>/sign-in/providers` answers the providers in the config; `teaide cloud login --with github` signs in. A new binary is steps 3 and `sudo systemctl restart teaide-cloud`; a new config is step 4 and the same restart.

`scripts/package-cloud.sh` (on Linux, as above or on a CI runner) writes `dist/teaide-cloud-linux-<arch>` stripped, names the Debian packages that hold the libraries it links (on Ubuntu 24.04: `libssl3t64`, `libsqlite3-0`, `libev4t64`, `libcurl4t64`, `libc6`), and stops when the site does not install one of them, so a host never starts a server that cannot load (`error while loading shared libraries`). `.github/workflows/cloud.yml` runs steps 2, 3, 5 and 6 over SSH, checks with `ldd` on the host that nothing the server links is missing before it restarts the unit, and never touches step 4 (`docs/release.md`, "CI and releases").

Checked on a fresh OrbStack `ubuntu:noble` arm64 machine with `--internal-ca` (2026-12-18): without the config the run stops at the placed file and the unit stays off; with it the unit runs on 127.0.0.1 only, 8790 is unreachable from outside, Caddy answers `/sign-in/providers` over HTTPS with Caddy's root and redirects port 80, a core on Linux (libcurl, the system's roots with Caddy's root added, `/etc/hosts` pointing the name at the machine) signs in, links over `/link` through Caddy and serves `teaide cloud connect --relay`, the backup timer is listed and one run of `teaide-cloud-backup.service` leaves `cloud-Fri.sqlite` with the devices, and a second `puppet apply` changes nothing. In LXC containers such as OrbStack's, systemd disables the units' sandboxing; it takes effect on a VM such as Oracle's.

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
- **The project's toolchain** (`core/toolchain`): the core and the code integrations (lsp, terminal, tests, debug, ocaml) run in the toolchain of the project, not their own: the opam switch `.teaide/toolchain.json` names (`{"opam_switch": "<name or folder>"}`), else a local `_opam` folder, else the environment TeaIDE was started in. It is `opam env --switch=… --set-switch --sexp`, applied at start, so agents' shells, dune, ocamllsp and terminals all see the switch's PATH. `ocaml.ocaml_toolchain` and `lsp.lsp_status` say which one is active. The file may instead name a command prefix (`{"command": ["nix", "develop", "-c"]}`), which wraps dune and the terminal's commands. Before a project goal starts, `Toolchain.readiness` checks that the switch holds every library the dune files use; when it does not, the goal ends as `toolchain_missing` and its card names the missing libraries and the commands that install them. The editor opens files of the toolchain's folder (library sources that go to definition reaches) read-only.
- **Widgets:** `demo/widgets/dream/` (programmer-only; the list and the tools behind each are in `decisions.md`). Four of them are screens that compose the others by `Widget.embed` (Overview, HTTP, Quality, Codebase); the Widgets app lists every widget. The setup also builds `@ocaml-index`, so "Where it is used" finds uses across files at once.

### Step 3: onboarding on Dream
`demo/run.sh --step 3` (the same as `--project onboarding`; needs Step 2's setup) makes Step 2's scratch copy and then:
- **The project** gains `.github/CODEOWNERS` (`demo/projects/dream-demo/CODEOWNERS`, committed as Maya Chen) and the shared thread "Adding a route to dream-web" (`demo/agents/onboarding.json`'s `threads`, a sheet under `.teaide/threads/`, committed). `TEAIDE_DEMO_WORLD` is `dream` (`integrations/dream.ml`: the Taxonomy world with a Sentry of its own, whose issues point at Dream's real lines); Sentry stays off until it is granted.
- **The organization's workspace** is `<scratch>-team/org`, a git repository copied from `demo/org/dream`: `Org.elm` (the organization's layer: the Dream team menu, Handbook, People and Team board), `roles/Backend.elm` (the role's layer: the Welcome and Tour layouts first, First tasks on the rail), `packs/dream-team/` (the team's pack: Welcome, Tour, FirstTasks, People, Handbook, TeamBoard; the core loads `<config>/org/packs/` after the shipped packs, so these widgets are pack programs and may run compositor actions), `people.json`, `policy.json` (the settings locks, the capabilities a member asks for with their approvers and the side a grant turns on, the grants), `docs/` (Markdown with ```` ```widget Name ```` fences), `imports/jira/*.json` and `imports/notion/<export>/` (an inbox: each core imports what is new on start and every 2 s; Jira issues become native issues and a board under `work/`, Notion pages become docs under `docs/`, ids and links kept), `access/` (one sheet per access request) and `onboarding/` (each member's time to a first merged change; three earlier hires are seeded).
- **Two people, two cores.** `<scratch>-team/sam` and `<scratch>-team/maya` are TeaIDE folders (`TEAIDE_CONFIG`) whose `org` links to the workspace and whose `profile.json` says who they are (`{"person":"sam-okafor","role":"Backend","team":"web"}`). The newcomer's core runs on the project and prints `TeaIDE: …`; the approver's runs on the organization's workspace (only `workspace` and `git` on) and prints `Approver (Maya Chen): …`. Open both. Ctrl+C stops both.
- **The journey:** the Welcome screen (way in, toolchain, access, the time to a first merged change), Take the tour (Next through five stops; Finish is journaled), ask the agent pane in Ask mode "How do I add a route that reads a numeric id?" (the mentor's answer cites the code and the shared thread), Request access to Sentry, then Allow in Maya's review queue, then pick DREAM-12 in First tasks, Start, Allow once, accept the change: the Welcome screen shows the time.
- **Tests:** the property tests `test/pbt/work` (native objects converge in any order; union laws; registers; sheets; the Jira and Notion imports keep ids and links), `test/pbt/codeowners` (CODEOWNERS round trip and odd inputs, a glob oracle) and `test/pbt/onboarding` (access requests converge and settle by their earliest answer; the metric).

### Step 4: the shared review queue
`demo/run.sh --step 4` (the same as `--project team`; needs Step 2's setup) makes Step 3's project (with its CODEOWNERS, which gives every path to `@maya-chen`) and the Dream organization (`<scratch>-team/ravi/org`, a copy of `demo/org/dream` whose `policy.json` gains `"review": [{"approvals": 1}, {"owned_by": "@maya-chen", "approvals": 2}, {"independent": true}]`), adds the demo world's GitHub remote (the agents' pull requests #102–#106 land), and starts the fixture identity provider (`test/e2e/fixtures/idp.mjs`, its people in `demo/org/team/idp-people.json`) on a free port with a fresh client secret in the project's vault (`TEAIDE_TEAM_STORE=file`, `.teaide/team/secrets/`, mode 0600). One core runs, owned by Ravi Patel (`<scratch>-team/ravi`, an approver); it prints `TeaIDE (Ravi Patel, owner): …` and the address `…/sso/start` where Maya Chen (approver) and Sam Okafor (builder) sign in, each in another browser profile. Maya's own layer (`people/maya-chen/workspace/Personal.elm`, "Maya · approver" in the status bar) shows on her desktop only.
- **The journey:** Sam types "Add a /health route with a test" in the agent pane (Step 2's recorded goal; he answers its question), the agent's diff waits in the queue; Ravi accepts it ("Approvals 1 of 2; needs an approval from @maya-chen"), Maya accepts it from her session and it is carried out; in the queue's Codex filter Maya approves #103, is asked to connect her GitHub first (the card's token field: `demo_maya-chen` on the demo server), then the consent card, and the review is hers on GitHub. Sam sees the queue without Accept. Ctrl+C stops the core and the provider.
- **Organization setup for real use:** the organization's `people.json` lists people with `seat` (full, member, guest), `role` (approver, builder, member, guest), `layer` and `github`; `policy.json`'s `"review"` list holds the review policy; `sso.json` names the issuer, `client_id`, `groups_claim` and `roles` (group to role). The client secret goes into the vault: the Keychain (service TeaIDE, account `team:sso-client`; the SCIM bearer token `team:scim`), or with `TEAIDE_TEAM_STORE=file` the files `.teaide/team/secrets/sso-client` and `scim`. Point the provider's redirect at `<origin>/sso/callback` and its SCIM client at `<origin>/scim/v2/Users`.
- **Tests:** `test/pbt/team` (the role matrix, rulings in any order, the policy, invite links, the roster, ID tokens, per-person desktop isolation).

### The IDE Store
`docs/store.md`. No new opam dependency: ed25519 is mirage-crypto-ec and sha256 is digestif, both already listed
for the push service.
- **The example store** `examples/store/` is built by `examples/store/build.sh [path to teaide]` from the five example
  apps and Snake, with the test key `examples/store/keys/example.key` (public, tests only). The script is
  deterministic. `test/pbt/store` fails when the committed packages no longer match their sources, so run the script
  after changing an example app.
- **Keys in tests:** `TEAIDE_KEY_STORE=file` keeps a signing key in `<config>/keys/app-signing.key` instead of the
  Keychain.
- **Tests:** `test/pbt/store` (packing is deterministic, seals and the index refuse any changed byte, an update asks
  exactly when its rights grow, storage never reaches another app's, the words with no model), and
  `cd test/e2e && node store-mcp.mjs [build] [shots]` installs the MCP apps (docs/store.md, "MCP apps"):
  - At 1440 (Home) and at 390 (the phone) it installs Playwright through its consent card and opens it.
  - It runs a check against a static page served on 127.0.0.1, which passes, then one that fails at its step.
  - At 1440 it also installs and opens Library docs, Web reader and World clock, then GitHub (which waits for a token),
    and checks Linear's card for its vendor's server and sign-in without allowing it.
  - Its checks ask no site anything: the page is local, and npx and uvx fetch the pinned servers once, then run them
    from their caches. `MCP_WIDTHS=1440` runs one width.

## Build order
`shell/kit/kit.js` bundles the Melange elements from `_build/default/elements`, so build in this order:
```
dune build @elements/elements       # compiles the elements and browser policies
(cd shell && npm run kit)           # builds host.js and the Carbon kit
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

## Slack
Live Slack is `teaide-mcp slack --live` (`integrations/slack_web.ml`): the demo server's tools and answer shapes over the Slack Web API, with a bot token from `SLACK_BOT_TOKEN`, so the Slack widgets and agents work unchanged. Message search needs a user token, so `slack_search_public*` answer `slack_needs_user_token`; posting, scheduling and reacting show the consent card. Slack's hosted MCP server (OAuth with a registered app) is described in the catalogue entry's notes.

1. At https://api.slack.com/apps choose **Create New App → From a manifest**, pick the workspace and paste:
   ```yaml
   display_information:
     name: TeaIDE
   features:
     bot_user:
       display_name: TeaIDE
       always_online: false
   oauth_config:
     scopes:
       bot:
         - channels:read
         - channels:history
         - groups:read
         - groups:history
         - chat:write
         - reactions:read
         - reactions:write
         - users:read
         - users.profile:read
         - team:read
   settings:
     org_deploy_enabled: false
     socket_mode_enabled: false
     token_rotation_enabled: false
   ```
2. **Install to Workspace**, then copy the **Bot User OAuth Token** (`xoxb-…`) from **OAuth & Permissions**.
3. Say "show integrations" (or "покажи интеграции") in any composer, open Slack's **Go live: SLACK_BOT_TOKEN** and paste the token into its field. The shell sends it straight to the core (`integration.secret`). It goes to the Keychain (service `TeaIDE`, account `secret:SLACK_BOT_TOKEN`), and Slack starts again live. The hub hands the token only to Slack's server, in its environment.
4. In every channel TeaIDE should read, run `/invite @TeaIDE`.

Every Slack tool declares its answer (`Slack_web.answers`, the `outputSchema` of the demo and the live server alike), so the Slack module has typed answers for the maker. The live server shows mentions by name (`integrations/slack_mention.ml`): people from one `users.list`, channels cached as they are read. An unknown id stays readable as `@U…` or `#C…`.

Tests: `test/slack` (recorded Web API replies mapped to the demo shapes, the error mapping, mentions and the typed answers; no network).

## GitHub
- `demo/widgets/80-GitHubWorkspace.elm` is all of GitHub for the project's repository (the first github.com remote); `81-PullRequestReview.elm` and `82-ActionsRuns.elm` are single screens of it, `85-PullRequestTriage.elm` joins a pull request with Sentry and the tests. All screens live in `core/widgets/lib/GitHubKit.elm`; a new standalone screen is a widget that calls `GitHubKit.program { start = GitHubKit.IssueList, scope = GitHubKit.Alone "Issues", calls = … }` and maps the tool names it needs.
- Demo: `demo/run.sh --project taxonomy`. The repository is the project's first github.com remote; without one it is the first repository of the signed-in user, which in the demo world is `taxonomy-team/taxonomy`.
- Real GitHub: in the Integrations widget switch GitHub to Live and give it `GITHUB_PERSONAL_ACCESS_TOKEN` (scopes `repo`, `read:org`, `notifications`, `project`); it is kept in the Keychain. The entry uses the official remote server's `all` toolset. Every changing call then shows the consent card.
- The demo server's tools and shapes follow github/github-mcp-server; when that server renames a tool, change `integrations/demo_github.ml` and the name in `GitHubKit.elm` together.
- **Pull requests in the review queue** (`core/inbox`): the core reads the open pull requests of the project's github.com remote through the `github` integration when it connects and then every `TEAIDE_QUEUE_EVERY` seconds (120), and lands those an agent wrote or that ask the signed-in person's review; drafts wait. `call queue.pulls vendor=codex` lists them, `call queue.refresh` reads GitHub now, and `demo/widgets/86-AgentPullRequests.elm` is the queue's GitHub screen. `demo/run.sh --project taxonomy` adds the `github` remote, so the demo world's pull requests from Claude Code, Codex, Cursor, Copilot and Devin (#102–#106, `integrations/taxonomy_github.ml`) land. On real GitHub the token comes from the Keychain as above; nothing is written without the consent card. Property tests: `test/pbt/inbox` (attribution, the snapshot's JSON, the queue's merge, the ruling's write).
