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

The protocol changes only in `protocol/schema/schema.ml`. `shell/src/Protocol.elm` is generated and promoted by the build; nobody edits it by hand.

Live agents run in the core. A goal typed in the command line needs `.teaide/model.json` in the project:

```
{"provider": "replay", "script": "/path/to/teaide/demo/agents/taxonomy.json"}   # recorded turns, no tokens (demo and tests)
{"provider": "command", "command": "claude", "args": ["-p"]}                       # a program that reads the prompt on stdin
{"provider": "anthropic", "model": "claude-opus-5-5"}                               # Messages API, needs ANTHROPIC_API_KEY
```

The project must be a git repository with a commit: each goal gets a branch `teaide/<goal>` and each agent `teaide/<goal>-<agent>`, in worktrees under `.teaide/worktrees/`. `.teaide/agents.json` is optional: `{"budget": 400000, "allow": ["npm test", …], "skip": ["workspace", "files", "debug", "telemetry"]}` (the token budget per goal, terminal commands that run without a consent card, integrations agents do not get). The live agents test: `cd test/e2e && node agents.mjs` (replay, no tokens).

Agents are also the `agents` integration, answered by the core itself (`core/roster`, `Hub.host`): `call agents.goals`, `call agents.timeline id=g1`, `call agents.schedule_goal text="Triage Sentry" every_minutes=1440` in the command line, the same tools in the palette (`>agents`), and the `Agents` module in widgets and agent programs. A new core-side capability goes the same way: a list of `Hub.served` tools given to `Hub.host`. Its test: `cd test/e2e && node orchestra.mjs` (replay, no tokens).

Property tests run with `dune test` (qcheck-core): `test/pbt/` (protocol, log, consent, restarts, widget patches, feeds, parsers, worktree merges) and `test/scm/` (LSP text, find in files, hunks). `PBT_COUNT=n` multiplies every count, `PBT_SEED=n` repeats a run (each test prints its seed). The JavaScript side (fast-check) checks `connect.js`, the editor's positions and line breaks, and rooms against the core through `test/pbt/oracle`: `cd test/e2e && npm install && node pbt.mjs` after `dune build` and `npm install` in `shell`. A long soak:

```
PBT_COUNT=50 dune test --force && (cd test/e2e && PBT_COUNT=20 node pbt.mjs)
```

A sandbox to play with screens without teagent:

```
dune exec test/sandbox/sandbox.exe -- /tmp/teaide-play _build/default/shell/www
```

It prints an address. The sandbox scenario test: `cd test/e2e && node sandbox.mjs`.

Widgets: put `WidgetName.elm` into `PROJECT/widgets/`. The core builds it and shows it on the canvas, and rebuilds it on every edit of the file. Needs `node` and `$DARTEA`. A widget example is `core/widgets/lib/` (`Widget.elm`, `Bus.elm`) and section 8 of the spec.

## Demo
```
git submodule update --init --recursive   # vendor/teagent and its vendor/dartea
dune build @default
demo/run.sh                        # the core with all demo widgets; agents answer from demo/agents/taxonomy.json
demo/run.sh --project taxonomy     # then type: Fix the posts API crash after the Prisma migration
demo/run.sh --simulate             # the simulator's scripted goals instead of the core
demo/run.sh --drip                 # the simulator, widgets appear one by one
demo/check.sh demo/widgets/*.elm   # whether each widget builds
```
Run the core with the opam environment (`eval $(opam env --switch=test54 --set-switch)`), otherwise the OCaml LSP will be `missing`.

## Build order
`shell/kit/kit.js` bundles the Melange elements from `_build/default/elements`, so build in this order:
```
dune build @default                 # compiles the elements
(cd shell && npm run kit)           # bundles them with Carbon
dune build @default                 # copies the fresh kit into _build/default/shell/www
```
Running `npm run kit` before the first `dune build` bundles stale or missing elements (e.g. header icons render empty).

## Demo projects
- `demo/run.sh` opens the fictional Kaiten app (`demo/project`), which the default demo world (`TEAIDE_DEMO_WORLD=kaiten`) talks about.
- `demo/run.sh --project taxonomy [--install]` opens `demo/projects/taxonomy` with the `taxonomy` demo world, a git submodule of
  [shadcn-ui/taxonomy](https://github.com/shadcn-ui/taxonomy) (MIT, Next.js 13 full stack: React, Node API routes,
  Prisma, NextAuth, Stripe). The script clones it into a scratch dir with its full history; `--install` runs
  `npm install` so the TypeScript language server resolves imports (about 700 MB, a few minutes).
- The taxonomy copy runs without any account: `demo/projects/taxonomy-mocks` (patch, `.env`, seed) switches it to
  SQLite, a "Sign in as demo user" button and Stripe/Postmark stubs, committed on top of upstream. With `--install` the
  database is created and seeded; the DevServer and Preview widgets start its `npm: dev` task. See that folder's README.
- The sandbox's scripted agents write a few OCaml files (`src/report.ml`, `src/auth/`, `src/http/`); for taxonomy they
  are excluded from git via `.git/info/exclude`, so the Changes widget shows only real edits.

## GitHub
- `demo/widgets/80-GitHubWorkspace.elm` is all of GitHub for the project's repository (the first github.com remote); `81-PullRequestReview.elm` and `82-ActionsRuns.elm` are single screens of it, `85-PullRequestTriage.elm` joins a pull request with Sentry and the tests. All screens live in `core/widgets/lib/GitHubKit.elm`; a new standalone screen is a widget that calls `GitHubKit.program { start = GitHubKit.IssueList, scope = GitHubKit.Alone "Issues", calls = … }` and maps the tool names it needs.
- Demo: `demo/run.sh --project taxonomy`. The repository is the project's first github.com remote; without one it is the first repository of the signed-in user, which in the demo world is `taxonomy-team/taxonomy`.
- Real GitHub: in the Integrations widget switch GitHub to Live and give it `GITHUB_PERSONAL_ACCESS_TOKEN` (scopes `repo`, `read:org`, `notifications`, `project`); it is kept in the Keychain. The entry uses the official remote server's `all` toolset. Every changing call then shows the consent card.
- The demo server's tools and shapes follow github/github-mcp-server; when that server renames a tool, change `integrations/demo_github.ml` and the name in `GitHubKit.elm` together.
