# Decision journal

## 2026-11-17 · Spike on Dartea (section 12)

The spike code is gone from the tree (it lives in the history before 2026-12-20); its results are below. Measurement rig: the spike's `harness/` (playwright-core 1.64.0, system Chrome 151 in headless mode, viewport 1440×900, DPR 2). Machine: Apple M5.

Versions: Dartea `4bb1189` plus the author's uncommitted changes, built in the `test54` switch (OCaml 5.4.0); teagent `8276f59`.

| Check | Result | Summary |
| --- | --- | --- |
| 1. Canvas | **passed** | 500 nodes and 974 SVG edges. Pan, trackpad and pinch hold 120 Hz: p95 frame interval 9.2 ms, no frame longer than 20 ms, main thread busy 0.3–0.5 ms per frame. First render takes ~0.5 s. |
| 2. Custom element | **passed** | `x-diff` (CodeMirror 6 merge) with logic in OCaml via Melange, a JS facade and `define.js`. Plus `wa-button` and `wa-dialog`. 13 of 13 checks passed in both load orders, including when the elements are defined after the app starts. |
| 3. Event stream | **passed** | 3000 events (1000 at 100/s, then a burst of 2000) reached `update` in order, with no loss and no duplicates, across one forced disconnect with reconnection via `since`. Five localhost security checks passed. |
| 4. Widgets on the first try | **deferred** | Author's decision: first we build and test our own screens, tuning for the LLM comes later. The measurement needs a model: an API key or Claude Code subagents. |
| 5. Interpreter speed | **failed** | Recomputing `view` over 200 rows: median 36–41 ms, p95 52–84 ms, GC pauses up to 0.4 s. Time grows quadratically. Cause and request: the private request log, R-T1. |

By the rule of section 12 the first three checks passed, so the UI is on Dartea and we can move to phase 1. The author confirms the move. Checks 4 and 5 do not affect the choice of shell; they are needed for phase 5.

### Findings not in the spec

- **Switching a `case` branch in `view` recreates the DOM element.** The compiler expands a `case` that feeds static markup into a separate template per branch (`$$form0…4`). When the branch changes, the runtime replaces the element (`$$differs` → `replaceChild`), and a custom element inside loses its state. If the `case` is moved into a function (`statusName : Status -> String`), there is one template and the element is updated in place. The fix goes into Dartea: the private request log, R-D1.
- **Subscriptions are deduplicated by a string key.** From reading the code, a new decoder or tagger for the same subscription is not applied. To be checked together with R-D1: the private request log, R-D2.
- **A custom element property can arrive before the element is upgraded.** The template is cloned from an inert `<template>`. `define.js` re-applies such a property in the constructor (the upgradeProperty pattern); verified by loading the elements 300 ms after start.
- **`connectedMoveCallback` is declared empty in `define.js`.** Then reordering keyed rows via `moveBefore` does not destroy CodeMirror.
- **The "accept hunk" event is intercepted in the capture phase on `MergeView.dom`.** The built-in revert button does not fire; `CustomEvent("hunk-accept", {detail: index})` goes out instead.
- **Dartea scripts with `--output=*.js` are not ES modules:** they set `globalThis.Dartea`. The elements are bundled by esbuild into a separate ES module. They cannot be built into one bundle with Dartea yet.
- **Facade imports in Melange are `#facade/<name>`** via the `imports` field in `package.json`, without paths relative to `_build`.
- **The Web Awesome 3.14.0 package ships `dist/custom-elements.json`** for 73 elements. A typed wrapper for Dartea can be generated from it, as section 2 suggests.
- **`Tone.Ok` conflicts with `Result.Ok`** under `import Widget exposing (..)`. The constructor should be renamed, for example to `Fine` or `Good`; the author picks the name.
- **Localhost security (section 16) works from day one.** The core listens only on 127.0.0.1 on a random port and issues a 32-byte token from `/dev/urandom`; the token is compared in constant time (`Eqaf`). An upgrade without a token, with a wrong token, with a foreign `Origin` or without `Origin` gets 403. The core serves the UI static files without a token: they hold no secrets. In phase 4 Tauri will serve the static files.

### Choices not in the spec

- **Tools.** playwright-core for spike measurements (Apache-2.0) and esbuild 0.28.2 for bundling (MIT), versions pinned exactly. Taken: CodeMirror `@codemirror/merge` 6.12.3 and Web Awesome 3.14.0 (MIT, free core).
- **WebSocket in the spike is hand-written** per RFC 6455, on `unix` and `threads`: 32 lines of handshake and frame parsing. The library for phase 1 will be chosen separately (candidates: httpun-ws + eio or our own minimal module) and recorded here.
- **Melange 7.0.1** installed into the `test54` switch (+2 packages, nothing upgraded).
- **The spec moved from the root to `docs/spec.md`,** as the layout in section 2 prescribes.

## 2026-11-17 · Phase 1: skeleton

The author confirmed the move to phase 1. Done: everything that does not depend on teagent. Nodes from live sessions and the `input.submit` router wait for R-T4 (A1–A2 in the private teagent task list).

- **The protocol is described once, as an OCaml schema** (`protocol/schema/schema.ml`: message kind and fields). The generator writes `protocol.ml`/`.mli` (types, Yojson codecs) and `shell/src/Protocol.elm` (types, decoders, command encoder).
  - Why not a ppx over types: the schema is simpler and equally clear to both generators.
  - Ids of different entities are different types (`Goal_id`, `Agent_id`, `Session_id`), so they cannot be mixed up.
  - The core rejects an unknown event kind, while the shell decodes it to `Unknown` and skips it. This way a new log is readable by an old UI.
- **A frame from the core is `{"event": …}` or `{"notice": …}`.** `notice` is not written to the log. This is the first non-persisted channel from item 7 of section 2.
- **The log** lives in `.teaide/log/events.jsonl`, one event per line, with `flush` after every write.
  - On open, the log is read in full and checked that `seq` values are consecutive.
  - An unfinished last line (crash mid-write) is cut off.
  - A corrupted complete line is an open error: the log is not silently repaired.
- **The core is on Lwt**, because teagent is (`Driver.solve` returns `Lwt.t`). If the teagent author says otherwise (A2), we will revisit.
- **WebSocket and HTTP are our own**, about 200 lines in `core/server`: only what the core needs. Security per section 16: 127.0.0.1, random port, per-launch token, `Origin`. Commands are parsed strictly; an error is returned as a `notice`.
- **The shell is a `Browser.element` on Dartea.**
  - State is a fold of the log (`Board.apply`). An event with `seq` not greater than the last one is ignored, so replays after reconnection are safe.
  - Only the camera, dragging, the command line draft, connection status and recent `notice`s live outside the log.
- **Layout is a tree by `parent`** (`Layout.elm`): the goal on the left, root agents to its right, children to the right of their parent. It is deterministic and computed from the log, so nodes do not jump after a reload. We will add elkjs when there are many agents.
- **Controls are native `button`/`input` for now** (section 4 allows this). We will add Web Awesome when a dialog and menu are needed; the bundle was already tested in the spike.
- **`Tone.Ok` renamed to `Tone.Good`:** it conflicted with `Result.Ok`. Added `Direction = Row | Column` for `Stack`.
- **`Input` in the `Widget` catalog is controlled:** `value` and `onInput`. For the interpreted widgets of phase 5, high-frequency input will move inside the primitive (section 8).
- **The glue between the port and WebSocket is `shell/www/connect.js`, 17 lines.** This is hand-written JS beyond the facades: Dartea cannot do WebSocket without a port (as intended in check 3).
- **Fonts JetBrains Mono and Inter** are set in the tokens with system fallbacks. The font files themselves (OFL) will live locally: the webview does not go to the network.
- **Build:** `dune build @default` builds the core, generates the protocol and compiles the shell via `$DARTEA`, which must be the Dartea `shell/dartea.pin` names. How to run it: `docs/dev.md`.
- **Tests.**
  - `dune test`: protocol round-trip on all event and command kinds, log recovery (reopen, `since`, truncated line, corrupted line, `after`).
  - `test/e2e/shell.mjs`: 14 checks through the real `Server` and `Log` with an event scenario from `test/live`. Nodes appear live, a page reload and a core restart give the same canvas, input reaches the core, a wrong token is rejected, there are no requests outside our own origin.

## 2026-11-17 · Look from the Web Awesome kit

- **Author's decision:** the look comes from a ready-made kit; no home-made style. Nodes are `wa-card`, status is `wa-badge` (icon and word inside), the command line is `wa-input`, buttons are `wa-button`, progress is `wa-progress-bar`. Colors, fonts and radii are the kit's theme tokens (`--wa-*`). Only canvas sizes remain in `theme.css`.
- **Themes:** `default` and `shoelace`, switched via `?theme=`. The `awesome` theme was removed: it loads the Quicksand and Crimson Pro fonts from fonts.bunny.net, and the webview does not go to the network. The end-to-end test for external requests caught this.
- **The kit is in a separate bundle:** `cd shell && npm install && npm run kit` produces `www/kit.js` and `kit.css`. It is not built through dune, to avoid copying 57 MB of `node_modules` into `_build` on every build. It only needs rebuilding when the kit version changes.
- **The kit sets `max-width: 100%` on every `svg`,** so the edge layer gets `max-width: none`.
- **`wa-icon` loads icons from the Font Awesome CDN by default.** It is not used yet. When icons are needed, we will register a local Lucide library (section 2).
- **Found a Dartea bug: event handlers fire in the capture phase on the root.** Because of this, `input` from `wa-input` reaches `update` before the element has updated its `value`, and the command line sends an empty string. The fix is in the `teaide/target-phase-events` branch (the private request log, R-D4).

## 2026-11-17 · Sandbox and phase 2 screen drafts

- **Deviation from section 11, author's decision.** Phase 2 screens are made as drafts in the sandbox before phase 1 is closed on live teagent. They are finalized once the phase 1 criterion is shown live.
- **Phase 2 protocol.**
  - Events `diff.staged` (a headline claim and hunks `{file, before, after}`), `diff.accepted`, `diff.returned` (with a remark), `decision.asked` (question and options), `decision.answered`.
  - Commands `diff.accept`, `diff.return`, `decision.answer`.
  - The schema supports lists and records.
  - Items 2–4 of section 2 (versioned change sets, UTF-16 positions, anchors) will come with `x-editor`. For now a hunk is two text fragments.
- **`core/kernel`:** human commands are checked against the log and written to it.
  - Only an existing, not yet resolved diff or question can be resolved; otherwise a `notice` comes back.
  - Delivering the answer to the agent will come with `Agent.ask` (A3).
- **`test/sandbox`** is a simulator, not part of the product. It runs on top of the real `Server`, `Log` and `Kernel` and plays out goals, agents, steps, tokens, diffs, questions and crashes. It responds to actions: accept, return with a remark (the agent stages a new version), answering a question, command line input (it imitates the router).
- **Screens.**
  - An agent node with an open question or diff gets the "needs you" status and a warning border; the answer and "accept" buttons sit right on the node.
  - A "needs you: N" indicator hangs at the top center: amber is used only in this sense.
  - The decision queue is a card over a dimmed canvas, without side panels. Keys: J/K to page, A to accept, R to return (focus on the remark), Esc to close. The D and Space keys will come with the file portal.
- **`x-diff` moved to `elements/`.** Logic in Melange, facade `elements/js/merge.js`, colors from the kit tokens. It is built into the kit bundle: `npm run kit` after `dune build`. Facades are imported as `@teaide/facades/*` via an esbuild alias.
- **A `Diff` primitive was added to the `Widget` catalog.** `Input` got a `name` field; it becomes the id for focus.
- **Nodes became 300×176:** buttons stay at 44 px (section 4) and fit in a row.
- **Test `test/e2e/sandbox.mjs`, 12 checks:** indicator, node marking, queue, diff in CodeMirror, A, answer, R with focus, return with a remark reaches the agent, Esc, new goal from the command line, no external requests, no errors.

## 2026-11-17 · File portal and manual editing

- **Protocol.**
  - The diff author is an `author` variant: `by_agent` or `by_person`. The schema now supports variants.
  - Commands: `file.list` (subsequence search in the path), `file.open`, `file.save` (path, base version, text), `file.external`.
  - Core replies to a single client are not written to the log: `notice`, `file.listed`, `file.opened` (text and version, a SHA-256). A frame from the core is `{"event": …}` or `{"reply": {kind, payload}}`.
- **`core/project` is the core's only access to files.**
  - `Project.Path.parse` is evidence: the path is relative, has no `..`, and after resolving symlinks it is inside the project and points to a regular file.
  - Binary files and files over 2 MB are not opened.
  - Writes go through a temporary file and `rename`.
- **A manual edit is a diff, like an agent's (section 2, "Code editor").**
  - `file.save` compares the base version with the file on disk. If the file has changed in the meantime, a `notice` comes back, not a diff on top of someone else's edit.
  - No changes also gives a `notice`.
  - Otherwise `diff.staged` with author `by_person` is written to the log.
  - The core writes to disk only human diffs, and only if the file matches what it was at edit time. Agent diffs are applied by teagent (A1–A4), not by the core.
  - Deviation from item 2 of section 2: for now an edit is sent as the whole text, not as a versioned change set. Change sets will come with agent edits on top of an open file.
- **"Open in external editor"** runs `$TEAIDE_EDITOR`, or `open -t` if it is not set.
- **`x-editor`** (`elements/x_editor.ml` and facade `elements/js/editor.js`).
  - Inputs: `doc` (path, text, version) and `mode` (`read`/`edit`). Outputs: `editor-save` with the text (⌘S) and `editor-changed`.
  - The document is replaced only when the path or version changes, the mode only when the mode changes. So an Elm re-render does not touch the cursor or history.
  - OCaml, Elm and JS highlighting goes through `@codemirror/legacy-modes`, colors from `oneDarkHighlightStyle`.
- **Found: CodeMirror picks its root via `assignedSlot`.** Inside `wa-card` it took the card's shadow root, considered itself unfocused and read input as foreign DOM edits, and the cursor jumped. `x-editor` and `x-diff` now pass `root: parent.getRootNode()`. Focus after E is set in the next task; otherwise the letter "e" itself ended up in the file.
- **Keys.**
  - Space on the canvas: file search (↑↓ to select, Enter to open).
  - Space in the queue: the current diff's file.
  - E in the portal: edit.
  - Esc: close; if there are unsent edits, a warning first, closing on the second Esc.
- **Tests.**
  - `dune test`: six `Project.Path` checks: `..`, absolute path, symlink pointing outside, directory, normal file, search.
  - `test/e2e/sandbox.mjs`: nine new portal checks, from search to writing to disk exactly what was typed.

## 2026-11-17 · The whole look from ready-made libraries; widgets on a temporary runner

**Author's decisions** (override parts of sections 2, 4 and 11):
- **Nothing home-made in the layout:** no controls, no screen markup, no canvas.
- **The product will be paid.** Any license that does not require opening the TeaIDE code is fine. Paid libraries are fine too.
- **First reach model-written widgets (phase 5).** The author changed the order of teagent tasks: A1 → B3 → B1 → B2 → B5 → B4.

**Design system: Carbon (IBM), Apache-2.0, instead of Web Awesome.**
- Taken from Carbon:
  - the g100 dark theme from `@carbon/styles` (SCSS via `sass`: only the theme, reset and typography);
  - IBM Plex Sans and Mono fonts (OFL, stored locally, with Cyrillic);
  - components: the UI Shell header, `cds-tile`, `cds-tag`, `cds-button`, `cds-text-input`, `cds-progress-bar`, `cds-table`, `cds-code-snippet`, `cds-inline-notification`, `cds-modal`.
- The queue, portal and search are `cds-modal`. Closing (Esc, the cross) is intercepted via `cds-modal-beingclosed`, so that Elm decides on the unsent-edit warning.
- Status colors: blue for running, gray for waiting, green for done, red for crashed, purple for needs you. Carbon has no yellow tag. The color decision is the author's.
- IBM packages contain `telemetry.yml`. npm does not run install scripts, and telemetry does not get into the bundle. To be safe, `docs/dev.md` sets `IBM_TELEMETRY_DISABLED=true`.
- Carbon md buttons are 40 px high instead of the 44 px from section 4: we follow the system.

**Canvas: AntV X6 (MIT) with `@dagrejs/dagre` layout (MIT), element `x-canvas` in `elements/`.**
- X6 handles the grid, pan and zoom (trackpad, ⌘/Ctrl with wheel, or pinch), edges, the minimap and fit-to-screen (until the person moves the canvas themselves). Dagre computes the layout: a left-to-right tree.
- Elm draws the node contents: Carbon tiles with live buttons. X6 projects them into its HTML nodes via `<slot name="node-…">` inside the `x-canvas` shadow root. Handlers stay in Elm.
- Removed our own `Camera.elm`, `Layout.elm`, SVG edges and mouse subscriptions.
- Elkjs (EPL-2.0) was not taken: its license requires opening the sources if we ever modify it. Dagre under MIT does not require that.

**Widgets.** Protocol, `Widget` and `Bus` modules, build and display per section 8.
- Events `widget.installed`, `widget.failed` (compiler report), `widget.tree` (tree in JSON). The protocol schema supports `Json`.
- Widget author modules (`core/widgets/lib/Widget.elm`, `Bus.elm`):
  - the `Widget` type is closed: only the helpers `panel`, `line`, `column`, `text`, `muted`, `toned`, `label`, `stat`, `gauge`, `status`, `table` build it;
  - `main = Widget.live Bus.<source> view`;
  - sources: `agents`, `decisions`, `goals`, `budget`. Worktrees will come along with them.
- The core watches `widgets/*.elm`. Each widget is built in `.teaide/widgets/<Name>/` together with a generated `Harness` and checked by the Dartea compiler; an error goes to the log as `widget.failed`.
- **Temporary runner (deviation).** Until teagent has A1 and B3, `view` is computed by Node, not by the teagent interpreter.
  - Code compiled by Dartea runs in a Node process with `--permission`: only the build directory is readable.
  - Generated code does not reach the webview. Elm guarantees its purity: only the pure `render` function is executed.
  - A recomputation gets 2 seconds; exceeding it is a widget error.
  - When teagent gets A1 and B3, the runner will be replaced with `Interp` without changes to the protocol or the shell.
- **Widgets are nodes on the canvas.** They stand in a separate column; the tree inside is drawn with `Widget` primitives on Carbon.
- **Dartea: no `Platform.worker`.** Widgets do not need it: a module function is called. No request needed.

## 2026-11-17 · Widgets are computed by the teagent interpreter

- **The `teaide/widgets-interp` branch is merged into teagent `main`** by session `rune-1d`:
  - A1: `public_name` on all 17 libraries;
  - B3: `Lang.compile_modules ~entries`, `Interp.lookup`, `Value.V_json` with `Json` kernels;
  - B1: recognizing `Agent.hole` by name without deep-copying arguments.
- **`rune-1d` did on its own:**
  - B5 (`Wire.json`, `Wire.diff`);
  - B2 (`Interp.load ~budget:(Each n)`: a budget per call, `Interp.spent`).
- **Recomputing 200 rows:** was 91 ms median and 216 ms p95, now 21 and 28 ms. 1000 rows: 123 ms. Spike check 5 now passes.
- **Provenance labels.** For speed, list kernels take only the top-level label. `rune-1d` looked into this: there is no leak; labels stay on the elements, and every tool call still deep-copies its arguments. Pinned by four tests in `handler_test`.
- **How it is wired.** teagent is cloned into `vendor/teagent` together with its own `vendor/dartea`; the root `dune` has `(vendored_dirs vendor)`. The `vendor/` directory is outside git for now. When teaide gets its first commit, it will become a submodule pointing to GitHub.
- **Widget flow.**
  - Build: `Bus`, `Widget`, the widget file and the generated `Harness` → `Lang.compile_modules` → `Interp.load ~budget:(Each 5_000_000)`.
  - Recompute: `lookup Harness.render` → `apply (V_json data)` → `V_json` tree → `widget.tree`.
  - A compiler error (Elm-style text with hints) goes to `widget.failed`; so does a budget overrun or a crash.
- **The temporary Node runner is removed.** `Node` and `--permission` are no longer needed.
- **The `project` library is renamed to `workspace`:** otherwise the module would clash with `dartea.project` inside teagent.
- **Race in file search fixed.** If Enter was pressed before the reply to the current query arrived, the first file of the previous list opened. Now search has `answered : Maybe String` and the `OpenFirstWhenAnswered` choice.
- **Sandbox tests extended:**
  - a widget file becomes a live node;
  - a file that does not compile shows the compiler report;
  - a widget redraws on new events;
  - fixing the file by hand reloads the widget.

  25 checks in total.

## 2026-11-17 · Widgets with state and actions (teagent B4)

- **teagent `main` c580d70 (B4 from `rune-1d`):** long-lived programs `Live.program { init, update, view, subscriptions }`, `Live.listen`, `Live.perform`, `Live.attempt`. Permissions are set by the call table; `Live.powers` returns the effect classes. Details: `vendor/teagent/docs/live.md`.
- **Widget author modules.**
  - `Widget` got `button` and `field`.
  - `Widget.live source view` is the short form for a widget that only shows a source.
  - `Bus.on source toMsg` subscribes to a source; if the data does not parse, an empty value is substituted.
  - The modules `Bus`, `Widget`, `Live`, `Main`, `Agent` are reserved.
- **Widget permissions are `Lang.Calls.pure`:** no agent tools and no drivers. Subscriptions are answered by `listen.<source>` calls. The consent card (`Live.powers`) will be needed with the first driver.
- **Core (`Host`).**
  - `Handler.booted Boot.standard` around `Handler.answering`: budget, policy, journal. We do not ask the person: with default consent, the answer is refusal.
  - A subscription restarts only when its source's data changes.
  - The view is drawn via `Wire.json`, and `widget.tree` is sent only if the tree changed.
  - All actions go through one mutex.
- **Protocol.** Command `widget.event { widget, path, text }`: `path` is the `Wire` path to the message in the last `view`, `text` is for a field. The core turns it into a message via `Live.message`.
- **Shell.**
  - `Widget.fromWire` reads the tree in `Wire` format: constructor at index 0, arguments after it, records as objects. The path to buttons and fields accumulates during parsing.
  - The new `Field` primitive emits its text on Enter.
- **Sandbox tests:** a `Notes` widget with a model, a button, a field and a budget subscription. Click and field text are checked. 27 checks in total.
- **Race in file search, part two.** The action for Enter was computed at render time and captured the path from the previous frame. If Enter was pressed before a redraw, the wrong file opened. Now Enter sends a single `Chose` message, and `update` picks the file from the current model. Rule for the shell: a handler does not capture data that can go stale before the next render.
- **Tests.** If a test fails, the core child process is now always terminated (`process.on("exit")`), and failures are printed immediately, with diagnostics.

## 2026-11-17 · Handing off A2–A5 and R-D5
- A2–A5 handed to `rune-1d`. The question about threads was removed from the task: the core is already on Lwt and already holds a `Handler` for widgets.
- R-D5 handed to `dartea-e9`.
- `Host.advance`, which returned a pair of closures, was split into `ran`/`settled` and a local `listened` inside `moved`. The bus snapshot is taken once per step.
- teagent re-vendored at `main` de8630c (A2 + Dartea a95893b with the R-D5 fix) from local repositories: `rune-agent` and the teagent commits are not pushed. The breaking change to `Driver.world` (`ask`, `approve`) does not affect the core: the core does not use `Driver`.
- A2 (`Session.solve`, events `{ agent; step; spent; touched; happened }`, cancellation) is not integrated yet. Integrate after A3, so that the decision queue also gets agent questions.
- teagent re-vendored at 1efbdb4 (A3). An agent question is the `Person.ask` driver; the host answers with a promise from `Handler.asking`. There is no separate `Asked` event or `answer` call. In the core this fits as follows: `asking` writes `decision.asked` and waits for `decision.answered` in the log. `asking` has no agent id yet; requested it.
- teagent 4890159: `Asking` in the Session stream carries the agent. Tasks of one session run strictly one at a time, so the next `asking` of that session is exactly the last `Asking`. In the core: on `Asking` we write `decision.asked` with the agent, and `asking` waits for `decision.answered`.

## 2026-11-18 · Integrations, call modules, the model writes widgets
- **Everything is widgets on integrations.** The editor, git, Slack, Jira and the rest are widgets on Dartea. They get data and actions only through integrations from `.teaide/integrations.json`. An integration is an MCP server.
- **`teaide-mcp`** (`integrations/`) is one program, 37 servers over real MCP (stdio, JSON-RPC):
  - `workspace` and `git` work with the real project;
  - the rest are demos with a shared Kaiten story (Slack, Jira, Miro, GitHub, calendar, Sentry, Notion, Linear, Asana, Trello, Confluence, Figma, Drive, Gmail, Zoom, Discord, Telegram, HubSpot, Zendesk, Intercom, Airtable, GitLab, Vercel, Datadog, PagerDuty, Grafana, Kubernetes, Postgres, Stripe, AWS, Cloudflare, Actions, LaunchDarkly, PostHog, Docker);
  - every tool has a `readOnlyHint`.
  - **Demo worlds:** each demo server serves the data of one world, chosen by `TEAIDE_DEMO_WORLD` (`kaiten` by default, or `taxonomy`). `integrations/world.ml` has one data type per server and `World.t` for a whole world; `kaiten.ml` and `taxonomy.ml` are pure data, so a new world is a new data file and one entry in `teaide_mcp.ml`. The `taxonomy` world tells the story of shadcn-ui/taxonomy's release 1.4: Jira TAX issues, Sentry stack frames and PRs point at its real files (billing page, `lib/stripe.ts`, `components/editor.tsx`, `app/api/posts`, `lib/auth.ts`, `middleware.ts`, the OG route), and the incident is GET /api/posts failing after a Prisma migration.
  - Demo widgets do not name world data: they derive it (the release from the Notion page "Release … checklist", the standup from the calendar event with "standup", the team channel as the first `*-dev` channel, the retro board by "retro", the incident as the first open high-urgency PagerDuty incident).
- **Catalog** `integrations/catalog.json`: 96 real integrations, 95 checked against vendor documentation (62 remote MCP, 27 local, 7 via OpenAPI). `teaide-mcp catalog` prints it. A new project gets it as `.teaide/integrations.json`: 37 in demo mode, the rest disabled.
  - Licenses: Sentry's server code is under FSL; do not embed it, use only their hosting. Microsoft Work IQ is proprietary; Spotify's terms restrict commercial use.
  - Figma, Vercel, Slack, Asana, HubSpot, Box and Salesforce require a registered TeaIDE OAuth client.
- **Core** (`core/integration`):
  - `Config` parses the config; `${ENV}` is substituted from the environment;
  - `Client` is an MCP client over stdio and Streamable HTTP with bearer (via ocurl);
  - `Hub` starts the integrations, caches what widgets listen to, and refreshes the cache every 3 s and after every action.
  - OAuth, SSE and OpenAPI are not wired yet: such integrations are shown as disabled, with the reason.
- **Call modules** (teagent R-T7, `Device.hosted`):
  - an Elm module is generated for each ready integration (`Jira`, `Slack`, `Git` …);
  - for each tool, an action `name : Encode.Value -> Task String Decode.Value`; for a reading tool, also a live source `nameFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg`;
  - a reading call is `Pure`, a mutating one is `Irreversible`. For demo integrations consent is given automatically; for live ones it is refused for now, until there is a consent card in the UI;
  - the module is rebuilt when the set of integrations changes, and so are the widgets.
- **Reference for the model** `.teaide/brief.md`: Widget, Bus and all integration modules, with argument descriptions and a real response example for each reading tool.
- **The model writes widgets** (`core/maker`):
  - a `виджет: …` ("widget: …") request from the command line goes to the model from `.teaide/model.json` (`{"provider":"command","command":…}` or `{"provider":"anthropic","model":…}` with `ANTHROPIC_API_KEY`);
  - the reply (an elm block) is written to `widgets/Name.elm`;
  - a build error or crash is returned to the model, up to three attempts.
  - Tested on a fake model: the first attempt had an error, the second built.
- **Sandbox** `--drip FOLDER` adds widgets from a folder one by one, to demo widgets appearing.

## 2026-11-18 · IDE functions as a shared API
- **Every IDE function is an integration tool.** Widgets call it through call modules; the shell calls it through the protocol command `tool.call {call, integration, tool, arguments}` → `tool.answered {call, result}` / `tool.refused {call, reason}`. Both paths go to `Hub.call`, and a mutating call refreshes the source cache of that integration.
- **`lsp`** (`integrations/lsp*.ml`) is an MCP server on top of real language servers. Tools: diagnostics, hover, completion, signature help, definition, references, document/workspace symbols, rename (edits only), format, code actions, status. Positions are 1-based; a buffer can be passed in `text`.
  - Tested: OCaml (`ocamllsp` 1.26, installed into `test54`), TypeScript (`typescript@5` via npx), Python (pyright), C/C++ (clangd). Elm does not work without `elm`.
  - The core must be started with the opam environment, otherwise OCaml will be `missing`.
- **`workspace`:** writes with sha256 conflict protection, create, rename, delete into `.teaide/trash`, search and replace, `file_info`.
- **`git`:** stage/unstage/discard (via the trash), commit, checkout, branches, stash, blame, show, staged diff; `git_log` returns refs.
- **`terminal`:** `run_command` in its own process group with a timeout, tasks from dune, npm and make.
- **`Feed`** is a shared module of the widget library: `Waiting | Ready a | Broken String` and `Feed.decode`; `{"error": …}` from an integration becomes `Broken`. A live source no longer sends `null` before data arrives.
- **Resilience:** SIGPIPE is ignored; a crashed MCP server becomes `Failed` instead of bringing down the core. The host waits for integrations to connect (up to 10 s) before building widgets.
- **Demo:** 22 widgets in `demo/widgets` (IDE, team, prod) build and render on demo data; the check is `demo/check.sh`.
- **Open:**
  - LSP in the editor (CodeMirror via `tool.call`), after the interface agent finishes the layout;
  - consent for irreversible calls of live integrations in the UI;
  - OAuth for remote MCP.

## 2026-11-18 · English-only repo, typed errors
- **The repo is English-only:** code, UI strings, demo data, docs and commits. The user talks to the lead in Russian; nothing Russian lands in the repo.
- **No prose in code.** Errors are typed variants carrying data; only the UI renders text.
  - The protocol's `notice` reply is replaced by `problem{problem}` and `info{info}`, each a variant with inline-record cases. `widget.failed` carries a typed `widget_failure`; `tool.refused` carries a `problem`.
  - MCP tool errors put a stable `code` and data in `structuredContent.error`, plus a short English `content` text, because MCP requires text there.
  - Widget requests from the command line start with `widget:`.
  - `Feed.Broken` is split into `Refused Decode.Value | Garbled String`.
  - `Kernel.create`/`Kernel.handle kernel elsewhere ~reply`: commands that belong to other parts of the core go through the `elsewhere` record instead of "misrouted" notices.
- **Observability** (in progress): `trace` + OpenTelemetry, always stored locally in `.teaide/telemetry`, exported over OTLP when `OTEL_EXPORTER_OTLP_ENDPOINT` is set, and exposed to widgets through a `telemetry` integration. teagent emits its own spans (R-T8, commit 1fb8482, pinned after it is pushed).

## 2026-11-18 · Any tool or Bus source becomes a widget with no code
- **`Auto`** (`core/widgets/lib/Auto.elm`) is compiled next to Bus, Widget and Feed and draws any JSON with Widget patterns only: a list of flat objects is a table (columns from the keys: ids, then titles, statuses, people, numbers, times, prose; a filter box past 8 rows); a list of `{time, value}` is a line chart; a list with `depth` or `children` is a tree with the picked node's details; an object is key-value pairs, with metrics when it has few keys, lists as titled sections and nested objects in an accordion; status-like fields are tags; `{error}` is an error notification.
  - Programs: `Auto.feed title sub`, `Auto.tool title arguments feed` (a live form from the arguments: `text`, `query`, `number`, `toggle`, `choice`, `values`, `json`, `required`), `Auto.across title argument values arguments feed` (one source per value, merged and grouped), `Auto.action title arguments call` (a changing tool run by hand), `Auto.bus title source`. Pure: `Auto.view : Decode.Value -> Widget msg`, `Auto.parse`, `Auto.render`.
  - Dartea's `Json.Decode` cannot list an object's keys; `Auto.parse` reads them from `Encode.encode` split on quotes.
- **`widget.create {name?, integration, tool, arguments}`** and **`widget.create_from_bus {name?, source}`**: the core (`Blueprint`) writes `widgets/<Name>.elm` from a template with no model. The answer is `info widget_created {widget}` or a problem: `widget_name_invalid`, `widget_name_reserved`, `widget_exists`, `widget_unwritable`, `integration_unknown`, `integration_unavailable`, `tool_unknown`, `source_unknown`. Without a name the widget is named after the tool (`JiraSearchJiraIssuesUsingJql`, then `…2`).
  - Templates take the arguments' JSON Schema; LSP has its own: `lsp_diagnostics` is a problems panel across files (the given `path`, comma-separated, or the project's first five sources), `lsp_document_symbols` an outline tree, `lsp_references` a list, `lsp_workspace_symbols` a list searched as you type.
  - Every one of the 151 tools of the 38 demo integrations makes a widget that builds and draws.
- **Entry points:** the command line `widget from jira.searchJiraIssuesUsingJql key=value …` (or `widget from agents` for the Bus); «Make widget» per tool in the integrations catalog through the hosted call `Teaide.createWidget` (`teaide.create_widget`, irreversible, agreed by the host because it only adds a file); in the shell, `call integration.tool key=value …` shows the result with «Pin as widget» (`shell/src/Pin.elm`).
- **Live arguments:** the hub forgets sources no widget listens to any more (`Hub.keep`), and a widget forgets what it was fed from a source it left, so returning to it feeds it again.
- **The model path:** the brief has an Auto section and the maker's prompt says to start from Auto, then customise.

## 2026-11-18 · Live integrations: OAuth, SSE, OpenAPI, turning them on from the UI
- **Links** (`Hub`): `Off | Starting | Needs_secrets of variables | Needs_auth {login; server} | Authorizing | Ready of service | Failed of error`. A service is MCP (`Client`) or an HTTP API (`Openapi`). The summary under `integrations` carries `mode`, `modes` and `link: {tag, url | variables | error}`.
- **OAuth 2.1** (`Oauth`), as the MCP authorization spec asks: the 401's `WWW-Authenticate` → protected-resource metadata (RFC 9728, then the well-known paths) → authorization server metadata (RFC 8414 with path insertion, then OpenID configuration; default endpoints for servers without metadata) → dynamic registration (RFC 7591) or a client from `client_id`/`client_secret`, or from needs ending in `_CLIENT_ID`/`_CLIENT_SECRET` → authorization code with PKCE S256, `resource` (RFC 8707) and `state` → token, refresh on 401.
  - The redirect is the core's own server, `http://127.0.0.1:PORT/oauth/callback`. The port changes each run, so a client is registered per sign-in; clients the person registers by hand need a fixed redirect, which TeaIDE does not have yet.
  - Tokens and secrets live in the macOS Keychain (service `TeaIDE`, accounts `oauth:URL` and `secret:VARIABLE`) through `security`, written through its stdin in hex so they never reach a command line. `.teaide/` holds no secret.
- **Variables:** `${VAR}` comes from the environment, then the Keychain; `${WORKSPACE_DIR}` is the project. A bearer token whose variable is set nowhere is tried without it, and the link asks for it only when the server says 401.
- **Transports:** stdio; Streamable HTTP with sessions, `MCP-Protocol-Version` and answers as JSON or SSE; the legacy HTTP+SSE (GET stream, `endpoint` event, POSTed messages).
- **OpenAPI:** the description (URL or file, JSON or YAML) becomes a teagent `Device.Api` module answered by `Device.perform` with the configured token. Swagger 2.0 is converted to OpenAPI 3. `Yaml` is our own reader (no YAML library in the switch). Reference cycles between schemas are cut before teagent reads them: teagent's `Api.parsed` loops forever on a schema whose property refers back to it (Opsgenie's `Participant`; reported). GET and HEAD are `Pure`, the rest `Irreversible` ("name: operation").
- **From the UI:** the hosted module `Integration` (`set name Demo|Live|Off`, `connect name`, `remember variable value`). `set` rewrites `.teaide/integrations.json` and reconnects what changed; `connect` opens the sign-in page with `open`; `remember` keeps a secret in the Keychain and reconnects whatever uses it. The Integrations widget shows the use, a Connect button, and a field per missing secret.
- **Wiring outside `core/integration`** is in `docs/integrations-wiring.patch`: `Server.start ?callback` serves `/oauth/callback` and `started.origin`; main and the sandbox pass `Hub.callback` and call `Hub.serving`; the host asks `Hub.class_of` first and puts OpenAPI modules in the brief.
- **Checked live, without accounts:** DeepWiki, Context7, Hugging Face and Exa answer anonymously; Linear, Atlassian and Replicate go through discovery and registration to a sign-in URL (Atlassian redirects to id.atlassian.com), and a forged redirect reaches Linear's token endpoint (`invalid_grant`); the SSE transport against a local legacy server; APIs.guru end to end in a widget; all seven OpenAPI entries of the catalog load (Mailchimp and Opsgenie through the Swagger conversion).

## 2026-11-18 · The shell follows Carbon's UI shell and page patterns
- **Screens move from the header nav into a persistent `cds-side-nav`.** There are 2 places plus one item per screen widget, and Carbon puts more than 5 items in the left panel. The header keeps the name, the command bar and the 20 px utility icons: find, agents, tokens, connection and the review queue.
- **Every place opens with a Carbon page header, and the body sits on the narrow 2x grid.**
  - The page header is the CSS markup from `@carbon/styles`. The `cds-page-header` web component cost a forced layout and observers on every switch.
  - `Widget.grid` is a narrow subgrid that always has 16 columns at lg.
  - Tiles in a row share their height.
  - `Widget.dashboard` puts each metric in a tile.
  - A card is a Carbon tile, not `cds-card`.
- **Status tags carry `@carbon/icons`** (`in-progress`, `pending--filled`, `checkmark--filled`, `warning--alt--filled`, `error--filled`) in place of the text glyphs. `x-icon` takes `name` for 16 px and `name/20` for 20 px.
- **Agents board.** Agent and goal nodes are 20 rem Carbon tiles, so dagre's columns line up. The board's primary action is "Review N" in its page header. The canvas has a minimap of node outlines and zoom buttons.
- **States.**
  - Empty states use `clabs-empty-state`.
  - Loading uses skeletons.
  - A card that has not scrolled into view reserves a static block: offscreen skeleton animations cost about 30 ms of main-thread time per 400 ms.
  - Problems and infos are toasts whose kind and timeout follow the problem. Widget failures are error notifications inside the widget's card.
- **What we apply from each Carbon guidance page:** `docs/design.md`. Before/after screenshots are in `docs/design/`.

## 2026-11-18 · Collaboration (phase 7, ahead of order)
- **Several people in one session**, details in `docs/collaboration.md`. Presence, live cursors on the canvas and in the editor, co-editing of the file portal, comments, follow mode, who-is-looking in the queue.
- **Yjs, y-protocols awareness, y-websocket's client and y-codemirror.next** (all MIT). The core is a relay and a store at `/collab/<doc>`: an append-only update log per document in `.teaide/collab/`, replayed to newcomers. No CRDT in OCaml.
- **People and comments are logged events** (`person.invited`, `comment.added`, `thread.resolved`) that travel over `/collab/feed`, where the token tells who the author is. Failures are `problem` cases.
- **The listener stays on 127.0.0.1.** Guests reach it through an SSH tunnel or Tailscale; `TEAIDE_ORIGIN` opts one HTTPS origin in for Tailscale Serve.

## 2026-11-18 · Long-running processes and the Preview
- **Processes in the `terminal` integration**, like VS Code tasks and terminals: `start_process {name, command, port?}` → `{name, pid, state}`, `list_processes` → `{processes: [{name, command, state: running|exited|failed, pid, exitCode?, startedAt, port?, url?}]}`, `process_logs {name, tail?}` → `{lines}`, `stop_process {name}`, `restart_process {name}`. Errors are typed codes: `unknown_process`, `already_running`, `not_running`, `empty_name`, `invalid_port`, `unstartable`.
  - The `teaide-mcp terminal` process owns them. Each runs `/bin/sh -c` in its own process group, with stdin from `/dev/null` and `PORT` set when a port is given.
  - **Killed on every exit, even SIGKILL** (the hub's `Client.close` sends one): a watchdog in each group (`sh`: `read` on a pipe whose only writer is the server, then TERM the group, 3 s, KILL) fires when the pipe closes. Stop is TERM to the group, KILL after 3 s, then KILL of the leftovers so a restart finds its port free. A process that exits by itself has its group cleaned the same way.
  - A thread per process reads its output into a ring buffer of 2000 lines (ANSI sequences removed, a carriage return keeps the text after it, invalid UTF-8 replaced); another waits for its exit. An end on request is `exited`, otherwise a nonzero code is `failed`.
  - `url` is the first local URL the output announces (`http(s)://` with localhost, 127.0.0.1, 0.0.0.0 or `[::]`, the wildcards shown as localhost; scheme-less only after `Local:`, so `db at localhost:5432` is not taken), else `http://localhost:PORT/` from the port; only while running.
- **`Widget.preview { url, title }`** draws the new element `x-preview`: a Carbon toolbar (ghost icon buttons back, forward, reload, open in the browser, and a `cds-text-input` address) over a sandboxed iframe (`allow-scripts allow-same-origin allow-forms allow-popups allow-modals`, `referrerpolicy=no-referrer`, so the token in the IDE's URL never leaves).
  - Only `http://localhost:PORT` and `http://127.0.0.1:PORT` are framed, never the IDE's own origin (it would be same-origin with scripts allowed); anything else is a `cds-inline-notification`.
  - The frame is cross-origin, so its history and URL are out of reach. Back and forward traverse the tab's history, enabled only for entries the frame itself added (counted from `history.length` on each load). Reload replaces the frame's page with the address plus `teaide-reload=<time>`, as VS Code's Simple Browser does, because a static server's page otherwise comes back from the HTTP cache.
  - The core serves no CSP, so nothing changed there; the e2e test allows the previewed origin by name next to the core's.
- **Demo widgets:** `70-DevServer` (tasks with Start, processes with Stop/Restart, the log tail of the picked process) and `71-Preview` (a screen with the first running server's page, a picker when several run, and "Start the dev server" with the project's dev/start/serve/preview task when nothing runs).
- **Test** `test/e2e/preview.mjs`: a `python3 -m http.server` on a free port as the fixture's `npm: dev`, started from the Preview's empty state; checks list_processes, the logs, the framed page, reload, back/forward, the refusal, the DevServer widget, stop and cleanup.

## 2026-11-18 · Source control at VS Code's level
- **All of it is `git` tools** (`integrations/git.ml`), so widgets, auto widgets, the model and the shell's `tool.call` share one API:
  - hunks: `git_hunks {path, staged?}` → `{path, staged, hunks: [{index, header, oldStart, oldLines, newStart, newLines, lines: [{kind: context|added|removed, text}]}]}`; `git_stage_hunk`, `git_unstage_hunk` and `git_discard_hunk {path, index, header?}` apply one generated hunk patch with `git apply` (`--cached`, `--cached --reverse`, `--reverse`). Discard copies the file to `.teaide/trash` first. A `header` that no longer matches is refused as `stale_hunk`. Untracked files get their hunk from `git diff --no-index`.
  - `git_line_changes {path}` → added/modified/deleted ranges against the index, for an editor's gutter;
  - `git_commit {message, amend?, signoff?}`; branches `git_branch_create {name, from?}`, `git_branch_delete {name, force?}`, `git_branch_rename {name?, to}`; `git_merge {branch}`, `git_rebase {onto}`; `git_conflicts`, `git_resolve {path, choice: ours|theirs|both|resolved}`, `git_continue`, `git_abort`;
  - remotes `git_fetch`, `git_pull` (merge, no rebase), `git_push` (publishes a branch without an upstream to origin): all `Changes`, so the core asks first;
  - `git_tags`, `git_tag_create {name, hash?, message?}`; `git_graph {limit}` with lanes computed server side; `git_file_history {path}`; `git_compare {from, to, path?}`.
  - `git_status` gains `head` (attached|detached|unborn), `upstream {name, state, ahead, behind}` and a `conflicted` file status; `git_branches` gains `remotes`; `git_show` gains `parents` and `body`.
  - Typed codes: `merge_conflict {operation, paths}`, `nothing_to_commit`, `nothing_to_amend`, `detached_head`, `no_remote`, `no_upstream`, `rejected_push`, `auth_required`, `uncommitted_changes`, `branch_exists`, `tag_exists`, `not_merged`, `checked_out`, `not_conflicted`, `markers_left`, `nothing_in_progress`, `no_hunk`, `stale_hunk`, `patch_rejected`, `unparsed_hunk`.
  - Every git call runs with `LC_ALL=C` (stable messages to classify), `GIT_TERMINAL_PROMPT=0` and batch-mode SSH (a credential prompt becomes `auth_required` instead of a hang), and `GIT_EDITOR=true`.
- **Tool fields** can be `` `Boolean `` and `` `Choice [..] `` (JSON Schema `boolean`, and `string` with `enum`), so Blueprint draws a toggle and a choice for them.
- **Auto draws diffs:** a list of `{kind: context|added|removed, text}` is a code diff, and a list of objects holding such `lines` is one card per object with its diff, titled by its `header`. `widget from git.git_hunks path=…` is therefore a stack of hunk cards.
- **Demo widgets:** `26-SourceControl` (sync status and fetch/pull/push, a branch picker and a new-branch field, the commit message with Ctrl+Enter doing Commit, Commit & Push or Amend plus sign-off and "Amend, keep message", Merge/Staged/Changes groups with per-file and group actions, the picked file's hunks with Stage/Unstage/Discard hunk, and the whole-file diff; discards ask first); `27-Graph` (the lanes on the Carbon canvas, click a commit for its details, click a file for its diff against the first parent); `28-Conflicts` (the operation in progress, Ours/Theirs/Both/Mark resolved per file, the file with its markers, Continue and Abort).
  - `Widget.textArea` reports its text only on Ctrl+Enter, so the commit action is picked before pressing it; after a commit the box is redrawn empty.
  - `editor.open` is not on main yet; the widgets show the diff (or the conflicted file) in place.
- **Tests:** `test/scm` (hunk parsing, patch generation, and staging, unstaging and discarding against a real repository) runs with `dune test`; `test/e2e/scm.mjs` drives the widgets on a scratch repository: stage a hunk, unstage it, commit, branch, a conflicting merge resolved with Both and continued, the graph's second lane and merge details, and push refused as `no_remote`.

## 2026-11-18 · Tests as an integration, and the Test Explorer
- **`tests`** (`integrations/tests*.ml`) is an MCP server, so widgets, Auto widgets, the model and the shell share one test API:
  - `tests_discover` → `{suites: [{id, framework, path, tests: [{id, name, path?, line?}]}]}`, found without running anything;
  - `tests_run {ids?, path?, watch?, coverage?}` (Changes) answers at once with `{run, state, suites}`;
  - `tests_results {run}` (a run id or `latest`) → `{run, state, startedAt, durationMs, passed, failed, skipped, done, total?, results: [{id, name, suite, status, durationMs?, message?, expected?, actual?, path?, line?}], errors?}`, live while it runs;
  - `tests_runs`, `tests_stop {run}`, `tests_coverage {run}`.
  - Errors are typed codes: `unknown_run`, `unknown_test`, `nothing_to_run`, `watch_unsupported`, `watch_needs_one_suite`, `not_running`, `no_coverage`, `missing_argument`. A suite that ends without a single result (a build error, a missing tool) is reported under `errors` as `no_results` with its exit code and last output, or `unstartable`.
- **Adapters** (`tests_dune`, `tests_node`, `tests_python`, `tests_junit`, dispatched by `tests_adapter`):
  - dune: `test`/`tests` stanzas (one suite per executable, run with `dune runtest --root . dir/name.exe --force`) and libraries with `inline_tests` (`dune build @dir/runtest-lib --force`). Output is read as Alcotest (`[OK]`/`[FAIL]` lines and the failure box's Expected/Received), else as TeaIDE's `ok`/`FAIL name: reason` line protocol or TAP. Inline tests are found statically (`let%test`, `let%test_unit`, `let%expect_test`); ppx_inline_test failures come from `File …, line N` and ppx_expect failures from the `.corrected` diff, whose hunk gives expected and actual. Tests that only a run can name appear in discovery from the latest run.
  - Vitest (`--reporter=json` plus `tap-flat`, whose YAML carries expected/actual that the JSON lacks; Vitest 5 joins `-t` names with ` > `), Jest (`--json --testLocationInResults`), Playwright (JSON reporter through `PLAYWRIGHT_JSON_OUTPUT_NAME`, selection by `file:line`). Test names and lines come from a small JS scanner (`describe`/`it`/`test` and their modifiers).
  - pytest through `--junitxml` with `junit_family=xunit1` (file and line); Gradle and Maven through their JUnit XML reports (a small XML reader, no library in the switch).
  - Expected/actual are read from the frameworks' own text: the `- Expected / + Received` block, `Expected:`/`Received:` lines, `expected: <x> but was: <y>`, pytest's `assert a == b`.
- **Runs** use the terminal's `Process` (its own process group, the watchdog that kills it when the server exits, TERM then KILL on stop); `Process.start ?lines` keeps up to 50 000 lines for parsing. Suites of a run go one after another; a watching run takes one suite (dune `--watch`, `vitest --watch`) and merges each pass into what it had. Finished runs are kept in `.teaide/tests/runs/<id>.json` (the newest 50, with reports beside them), so trends and run ids survive restarts.
- **Tool fields** can also be `` `Strings `` (JSON Schema `array` of `string`), for `ids`.
- **Widget catalog:** status icons `SuccessIcon`, `FailureIcon`, `RunningIcon`, `SkippedIcon`, `NotRunIcon` (Carbon's checkmark--filled, error--filled, in-progress, subtract--alt, circle-dash, in their support colours) and `Widget.iconBranch icon fold id label children`, with `Fold = Expanded | Collapsed` (`is-expanded` on `cds-tree-node`).
- **Widgets:** `demo/widgets/40-TestExplorer.elm` (a `Tests` screen: the suite → file → test tree with status icons and durations, Run all / Run failed / Run test / Run suite / Watch / Stop, counts and duration, a progress bar while running, and the failure's message, location and expected/actual as `Widget.codeDiff`). Its file is not `40-Tests.elm` because the widget module would clash with the integration's call module `Tests`. `41-TestTrends.elm` charts pass rate and duration over recent runs. `editor.open` is not on main yet, so the explorer shows the location as text.
- **Auto:** `widget from tests.tests_results run=latest` makes `TestResults` (key-value numbers and the results table with status tags).
- **Tests:** `test/e2e/tests.mjs` on a temporary project with a dune test and the Vitest fixture `test/fixtures/vitest` (one failing `toEqual`, one skipped test). Verified by hand: TeaIDE's own `test_core` and `test_collab`, ppx_inline_test, ppx_expect, an Alcotest-format executable, Jest 30, Playwright 1.64, pytest 9 and a Gradle-style JUnit report.

## 2026-11-18 · Integrated terminal
- **Sessions live in `teaide-mcp terminal`**, next to the processes. A process is a named session, and whatever the person, a widget, the model or an outside MCP client does goes to the same session.
  - Real pseudo-terminals from C stubs (`integrations/pty_stubs.c`: `posix_openpt`, fork, `setsid`, `TIOCSCTTY`, `TIOCSWINSZ` on the slave, signals reset). The program is the person's login shell (`$SHELL`, else the password entry, started as `-zsh`) or `/bin/sh -c COMMAND`, in the project root, with `TERM=xterm-256color`, `COLORTERM=truecolor` and `TERM_PROGRAM=TeaIDE`.
  - Each session (`Session`) reads its output into a headless terminal (`Screen`: cursor moves, erase, insert and delete, scroll regions, the alternate screen, UTF-8, 5000 lines of history), a 1 MB replay buffer and its watchers.
  - Long-running processes now run on their own terminal (120×30). `start_process` and `list_processes` name their `session`; `process_logs` still gives lines without colours.
  - The Tests integration's runs are sessions on a pipe (`Session.Pipe`, stdin from `/dev/null`): their output is parsed as text, and a terminal would change what vitest or dune print. They get the same sweep and guard.
  - **Killing.** Every session is its own POSIX session. When its program ends, whatever it left there (found with `getsid`) gets SIGTERM, then SIGKILL after 3 s. A guard process, forked once per server, is told each session id over a pipe. When the server's end of the pipe closes (exit or SIGKILL), the guard sends HUP and TERM to every member, then KILL 3 s later. Checked with `nohup` jobs and with SIGKILL of the server. A watchdog inside the session did not work: on macOS, a process loses its terminal (`ps -t`) once the session leader exits.
  - The terminal server runs tool calls on threads (`Rpc.Concurrent`), so a long `run_command` or `pty_run` does not hold up an attach.
- **Tools:**
  - `pty_open {cols?, rows?, cwd?, command?}`;
  - `pty_list` (id, title, command, pid, size, state, exit code, owning process);
  - `pty_write {id, data}`;
  - `pty_screen {id, scrollback?}`: the rows, a 1-based cursor, main or alternate screen, and history;
  - `pty_resize {id, cols, rows}`;
  - `pty_close {id}`: HUP, then KILL after 2 s;
  - `pty_run {command, timeout?, cols?, rows?}`: a fresh terminal, returns `{exitCode, transcript, durationMs, timedOut}`;
  - `pty_stream`: the stream port and its key.
  - Errors are typed codes: `unknown_session`, `session_ended`, `invalid_size`, `unknown_directory`, `unstartable`, `stream_unavailable`.
- **Streaming, not polling.** The terminal server listens on a 127.0.0.1 port with a 32-byte key (`Stream`).
  - The core (`core/pty`) serves `/pty/new?cols=&rows=` and `/pty/<id>` with the same origin and token checks as `/ws`, so invited people can use terminals too. It asks the hub for `pty_open` and `pty_stream`, then relays.
  - Frames: binary bytes both ways; JSON `attached`, `exited` and `refused` out; `resize` and `close` in.
  - TCP_NODELAY is set on every hop. Attaching replays the buffer first, so a reload keeps the scrollback.
- **Measured latency** (Apple M5, headless Chrome 151, `test/e2e/terminal.mjs`):
  - keystroke to echo over `/pty`: median 0.2 ms, p95 0.3 ms;
  - key press to the redrawn row in `x-terminal`: median 8.3 ms, p95 9 ms (one animation frame);
  - at the stream port: 0.1 ms.
- **`x-terminal`** (`elements/x_terminal.ml`, `elements/js/terminal.js`):
  - xterm.js 6.0.0 with the fit, search and web-links addons (all MIT);
  - Carbon contained tabs, ghost icon buttons (new, split, clear, end the session), a find field, Cmd+K, copy and paste;
  - colours from the g100 tokens and `@carbon/colors`;
  - tabs and splits are kept per widget place in session storage.
  - A path such as `src/main.ml:12` in the output is a link that dispatches a bubbling `teaide-open-file` event `{path, line, column}`. There is no `editor.open` on main yet, so the editor should listen for this event.
- **Catalog:** `Widget.terminal { session }` and `Widget.terminalNew`.
  - Demo `72-Terminals` is a screen with terminal tabs and «Open NAME» for each running process. The name `Terminal` is taken by the integration's call module, so the host refuses it as `name_taken`.
  - `70-DevServer` can show the focused process's live terminal in place of its log.
- **Test** `test/e2e/terminal.mjs`:
  - typing and echo, `ls`, file links, resize, latency, Cmd+K, paste;
  - two tabs, split, `pty_run`, typed refusals, `pty_write` into the visible session;
  - after a reload: the tabs, splits and scrollback come back with no new sessions;
  - closing a pane; a process's terminal from the Terminal screen and from DevServer, with Ctrl+C reaching the process;
  - no page errors, and nothing outlives the core.

## 2026-11-18 · The Code screen: the editor as an IDE surface
- **The Explorer bug.** A file nested in an expanded folder seemed to open nothing, and expansion jumped around. Two causes, both in how the shell drew `Widget.tree`:
  - Dartea patches non-keyed children by index. When the directory feed inserted an entry (an agent's new file, a widget file), every later `cds-tree-node` was patched in place with another path's `label` and `data-branch`, but kept its DOM state: `isExpanded` moved to a different folder (seen: `lib` expanded, then `hooks` after one insert) and a stale `selected` stayed on a node that now meant another file.
  - Selection read `cds-tree-node-selected`, which Carbon fires only when `selected` changes. Clicking a node that still carried `selected` (the stale one, or the file you picked before) sent nothing.
  - The fix: tree nodes are `Html.Keyed` by branch id; selection comes from `click` and Enter/Space on the tree (the target's `data-branch`), so picking the same file again works; and the shell owns expansion: `Wiring.folds` maps `scope/path branch` keys to the person's `Fold`, fed by `cds-tree-node-toggled` and written back as the `isExpanded` property over the widget's own `fold` (the node carries it as `data-fold`), so a tree drawn again (leaving Widgets and coming back) keeps it. Icons in tree nodes take no pointer events, so a click on one selects its node.
- **The Code screen** is a third built-in place (Agents, Widgets, Code), always in the DOM and hidden when not current, so editors and their unsaved text survive switching places.
  - Open files are dismissable `cds-tabs` (closing is `cds-tab-beingclosed`, cancelled so Elm owns the list); an unsaved file shows `circle--filled` before its name. One `x-editor` per tab, keyed by path and drawn with `Html.Lazy`, so nothing the board or widgets do re-renders an editor; the document object is built once per open, so the element never sees a new `doc`.
  - ⌘S calls `workspace.write_file {path, text, base}` straight from the shell (no decision queue). The base is the version `file.open` returned, then each save's new version. The element tracks dirtiness itself against the text last saved and reports only transitions (`editor-dirty`).
  - A save over a file that changed on disk is the typed problem `version_conflict {path, version}` (the hub parses the workspace's `version_conflict` code), shown as a Carbon actionable notification with Overwrite (write against the new version) and Reload.
  - Side pane (content switcher): Outline (a `cds-tree-view` of `lsp_document_symbols`), References, Problems; the page header carries error and warning counts as status tags.
- **Where files open from:** the finder (Space; `#name` searches workspace symbols, and ⌘T or "Go to symbol" opens it that way), LSP locations (F12, ⌘-click, references), problems, widgets, and file links in the terminal (the shell listens for their bubbling `teaide-open-file` event and opens the file at the line, a leading `./` dropped). The portal stays for the review queue: Space on a diff opens its file read-only, and E with ⌘S still stages a person's diff.
- **Widgets open files** with the hosted call `Teaide.openFile { path, line?, column? }` (`teaide.open_file`, `Pure`). The host answers it only for the person whose `widget.event` ran it: the bus carries an `audience` (`Person reply` or `Nobody`), and the core replies `editor.open {path, line?, column?}` on that socket; from a subscription the call fails with `unattended`. Explorer, Search, Changes ("Open"), Incident (the culprit and the Sentry stack frames, `path:line`), Source control ("Open" on a hunk, at its first new line), Conflicts ("Open" at the first conflict marker), the Test Explorer (a test's location) and the new `29-Problems` widget use it; the Explorer no longer draws a read-only editor.
- **LSP inside CodeMirror** (`elements/js/lsp.js`, enabled by the `assist` property of `x-editor`), calling `tool.call` from the element over its own socket (`elements/js/tools.js`), with no widget or Elm round trip:
  - completion as you type (60 ms after the last key, stale queries dropped by CodeMirror, the server's order kept as boost), hover with highlighted signatures, signature help on `(` and `,`, diagnostics as lint marks (400 ms after typing stops), F12 and ⌘-click to the definition (a new tab across files), Shift+F12 references, F2 rename with a Carbon input and a preview modal, Shift+Option+F format (matched on `event.code`, because Option changes the key on macOS), ⌘. code actions (applied when the server sent edits), the outline, ⌘T workspace symbols;
  - plus the editor basics it lacked: TypeScript/TSX/JS/JSON/CSS/Markdown/Python grammars, folding, bracket matching and closing, multiple selections, and find/replace in a panel of Carbon inputs and buttons.
  - Rename applies edits to open buffers through the `edits` property (one undoable transaction) and writes the other files with the new `workspace.edit_file {path, edits, base?}` (ranges in 1-based lines and character columns, like the lsp tools). `lsp_code_actions` now returns each action's edits, and locations carry their line's text.
  - Positions cross between the tools' character columns and CodeMirror's UTF-16 offsets per line.
  - **Not `@codemirror/lsp-client`.** It speaks LSP JSON-RPC to a server and needs didOpen/didChange streams; our transport is MCP tools that take the whole buffer and answer pre-shaped JSON with 1-based positions. Emulating an LSP server in the browser would translate both ways, so the adapter uses the official `@codemirror/autocomplete`, `lint`, `search`, `language` and view tooltips directly.
- **Nothing waits behind a slow call.** The kernel runs `tool.call` in the background, so the socket reads the next command while a tool works; the `lsp` MCP server takes calls side by side (`Rpc.Concurrent`, like the terminal's; the others stay `Sequential`); a language server session has a reader thread that routes answers to waiting requests and keeps published diagnostics, so a 3 s diagnostics wait no longer delays hover or completion, and opening a document no longer waits for its diagnostics.
- **Collaboration fix found on the way.** `Relay.share` built a new room with `Option.fold ~none:(Room.open_ …)`: the `~none` value ran on every join, reopening the room from disk and replacing the table entry, so the next person to join landed in a stale copy without the unsaved edits of people still in the room. The portal hid it because closing it emptied the room; Code tabs stay open. It is a `match` now.
- **Speed** (`test/e2e/editor.mjs`, Apple M5, headless Chrome, taxonomy with its dependencies): keystroke to painted frame p95 9 ms (slowest keystroke 4 to 9 ms of main-thread work, from a CDP trace); completion popup painted 9 ms after the answer; go to definition into a new tab painted 16 ms after the answer; a 2,000-line file from Enter in the finder to painted 30 to 66 ms. The test fails above 16, 150, 200 and 100 ms.
- **Packages** (MIT): `@codemirror/autocomplete` 6.20.4, `lint` 6.9.7, `search` 6.7.2, `lang-javascript` 6.2.5, `lang-json` 6.0.2, `lang-css` 6.3.1, `lang-markdown` 6.5.2, `lang-python` 6.2.1.
- **Tests.** `test/e2e/editor.mjs` on the taxonomy project: the Explorer (nested file, expansion through an insert and a redraw, picking the same file again), hover on `cn`, the outline, F12 and ⌘-click from `components/ui/button.tsx` to `lib/utils.ts:6`, references, the rename preview and an applied rename, a type error as a lint mark and in the counts and pane, completion, signature help, format, a code action, save, the conflict and Overwrite, workspace symbols, the 2,000-line file, and opening from Search, Incident, Problems and Changes. `sandbox.mjs` and `collab.mjs` now open files in the Code screen; the sandbox still covers the portal's staged edit through the queue.

## 2026-11-18 · Debugging over DAP
- **`debug` integration** (`teaide-mcp debug`, `integrations/debug*.ml`): a Debug Adapter Protocol client, one adapter process per session, started on demand like the language servers.
  - `Debug_adapter`: languages (`node`, `python`, `ocaml`, `native`), where each adapter is found or how it is installed, and each adapter's launch and attach arguments. `Debug_wire`: Content-Length framing, a reader thread per connection, requests awaited with a deadline. `Debug_process`: the adapter alone in its process group with the terminal's watchdog; debuggee pids from DAP `process` events are written to the watchdog too, because debugpy starts the program in its own session. `Debug_session`: the state machine per connection (`Handshaking | Configurable | Running | Paused | Finished`) and the session's reading (`Starting | Running | Stopped | Ended`), the debug console and the breakpoint verdicts.
  - The MCP server stays single-threaded; every call answers within the hub's 30 s: steps wait up to 5 s for the next stop, continue 1.5 s, launch 1 s; an adapter that installs answers `adapter_installing` after 15 s and keeps installing.
  - js-debug runs in DAP server mode (`dapDebugServer.js 0 127.0.0.1`, the port read from its first line). It asks for a child connection per process with `startDebugging`; each child gets its own handshake and the current breakpoints, so `npm run dev` with Next.js workers just works. `__workspaceFolder` is passed so js-debug keeps its source map defaults. Frames from skipped files (`<node_internals>`) are hidden.
- **Tools:** `debug_launch {name?, language?, program | command, args?, cwd?, stopOnEntry?}`, `debug_attach {language, port | pid}`, `debug_sessions`, `debug_adapters`, `debug_set_breakpoints {path, lines}` (numbers or `{line, condition?, logMessage?}`), `debug_breakpoints` (`bound | unbound | pending`), `debug_continue`, `debug_pause`, `debug_step_over`, `debug_step_in`, `debug_step_out`, `debug_restart`, `debug_stop`, `debug_state` (`idle` before any session; when stopped `stop`, `reason`, `thread`, `path`, `line`, `code`, `frames`), `debug_scopes {frame}`, `debug_variables {reference}`, `debug_evaluate {frame?, expression}`, `debug_output {tail?}`. `session` is optional everywhere: the latest live session. Paths are project-relative. Errors are codes: `adapter_missing`, `adapter_installing`, `adapter_install_failed`, `adapter_exited`, `adapter_refused`, `adapter_timeout`, `not_stopped`, `not_running`, `no_session`, `unknown_session`, `evaluate_unsupported`, `attach_unsupported`, `command_unsupported`, `language_unguessable`, `invalid_lines`…
  - `Tool.field` kinds gain `Objects` (an array of objects) for `lines`; `stopOnEntry` is `Boolean` and `args` `Strings`.
- **Adapters and licences** (all allow commercial closed-source use; none is bundled, each is fetched or installed on the person's machine):
  - js-debug 1.140.0, MIT: the release archive from GitHub, SHA-256 pinned, unpacked into `~/Library/Caches/teaide/js-debug-1.140.0` on first use.
  - debugpy 1.8.22, MIT: the project's Python if it imports debugpy, else a virtual environment in the cache.
  - earlybird 1.3.6, MIT: `opam install earlybird` worked in `test54` (OCaml 5.4). Bytecode only; it never answers `evaluate`, so that is `evaluate_unsupported` at once.
  - lldb-dap, Apache-2.0 with LLVM exceptions: from the Xcode command line tools.
  - Verified: Node (script, attach to `--inspect`, `npm run dev` of taxonomy), Python 3.15, OCaml bytecode, C. How to install them is in `docs/dev.md`.
- **Call modules never take a reserved module name.** `Hub.reserved` (Dartea's core modules and TeaIDE's widget library) is shared with the widget name check; a clashing integration gets `Tools` appended, so `debug` is called through `DebugTools`, and an integration named `feed` or `time` can no longer shadow `Feed` or `Time`.
- **Widget `29-Debugger.elm`** (`Debug` is a reserved name): a "Run and Debug" screen. Launch picker from the package.json scripts or a program path; Start/Continue/Step over/Step into/Step out/Restart/Stop in the page header; call stack (pick a frame), variables tree with the locals open and every reference expandable through `debug_variables`, watch expressions re-evaluated at each pause, breakpoints with their verdict and remove/add (`path:line`), the debug console with evaluate. `editor.open` is not on main yet, so the current line shows in a read-only code view of 15 lines centred on it.
- **Composability:** `widget from debug.debug_state` makes "Debugger", an Auto panel that follows the latest session (the session argument hidden): state tag, reason, file, line and code, frames as a table. `debug_output` and `debug_breakpoints` have templates too. The brief has a Debugging section when the integration is on.
- **Tests:** `test/e2e/debug.mjs` (a Node script: breakpoint, launch, variables, evaluate, step and continue from the widget's toolbar, a watch, restart, run to the end, output, typed errors, the auto widget, no process left). `test/e2e/debug-next.mjs` is opt-in and heavy: it prepares a taxonomy copy with its mocks and npm dependencies (or takes one as its second argument), runs `npm run dev` under js-debug, requests `/api/posts`, stops in `app/api/posts/route.ts:16`, evaluates, steps, continues to the 403 and checks that no `next` process is left.

## 2026-11-18 · The command palette, and the debugger and git inside the editor
- **One palette for everything** (`shell/src/Palette.elm`, replacing the finder): a medium `cds-modal` with a `cds-search` and Carbon list-box options. Space or ⌘P opens it on files (Quick Open, the old finder), ⌘⇧P on `>`, ⌘T on `#`. The first character picks the mode: `>` shell commands and every tool of every connected integration, `@` symbols of the open file (the outline the editor already has), `#` workspace symbols (`lsp_workspace_symbols`), `:` a line. Matching is fuzzy (letters in order, more for adjacent letters and word starts); entries used this session come first. ↑ ↓ choose, Enter picks, Esc closes (on keyup: Carbon's search stops Escape on keydown, and Dartea delegates events at the root).
  - Commands: go to file/symbol/line, save, format, toggle a breakpoint, toggle inline blame, show problems, toggle the terminal (the first screen with a `Widget.terminal`), show each place and screen, and the debugger's continue/step/pause/stop. Save, format and the breakpoint reach the active editor through its stamped `command` property.
  - A tool shows its name, integration, description and a `reads`/`changes` tag. Picking it opens a Carbon form built from its input schema; Run sends `tool.call` and the result opens in the Pin dialog, drawn by Auto, with «Pin as widget» (`widget.create`). The command line's `call integration.tool` gets the same drawing.
- **`Integration.Form`** reads a tool's JSON Schema once into fields (`text | number | toggle | choice | strings | json`, required or optional, default, description). Blueprint builds Auto's arguments from it, and the `integrations` summary carries each tool's `form`, so the palette's form and an Auto widget agree.
- **The shell listens to sources like a widget.** `source.watch {sources}` (one per socket, replaced by the next, ended with the socket) answers `source.changed {source, value}` whenever a log row source, `integrations` or an `mcp:` feed changes; the host keeps watched feeds in the hub. The shell watches `integrations` (the palette's tools) and `debug_state`/`debug_breakpoints`, sharing the hub's cache with the Debugger widget.
- **`auto.view {call, value}`** draws any JSON with `Auto.view` in the core (one small program compiled on first use) and answers `auto.viewed {call, tree}`, or the problem `view_failed {call, failure}`.
- **Debugger in the editor** (`elements/js/debug.js`): a breakpoint gutter (click toggles through `debug_set_breakpoints`; Shift+click or right-click asks for a condition; unbound and pending breakpoints are hollow, conditional ones square), the paused line highlighted with an arrow in the gutter, `debug_evaluate` values on hover while paused (before the language server's hover), F9 breakpoint, F5 continue, F10/F11/⇧F11 steps, F6 pause, ⇧F5 stop. A new pause opens its file at the line in the Code screen; the page header shows "Paused at path:line" and the steps. Breakpoints set in the widget appear in the gutter and the other way round, through the watched sources.
  - The Debugger widget no longer reads the file: its current line is a link and «Open in Code» (`Teaide.openFile`, so `editor.open`), and the call stack's places are links too.
- **Git in the editor** (`elements/js/git.js`): change marks from `git_line_changes` (added, modified, deleted), fetched when the file opens and after every save; a click shows the hunk (`git_hunks`) inline with Stage (`git_stage_hunk`) and Revert (`git_discard_hunk`, only when the buffer is saved; the editor then reloads the file). Inline blame of the current line from `git_blame` ("author · date · commit"), toggled by «Show blame» in the page header or the palette, hidden while the buffer has unsaved edits.
- **Problems** in the header: a `cds-header-global-action` (`error--outline`) whose badge counts errors and warnings across open files; it opens the Problems pane of the Code screen.
- **The editor test's flake, found under load** (`editor.mjs` with `terminal.mjs` and busy loops in parallel; reproduced with a log of every completion state change):
  - *Completion never offered `cn`.* The test clicks the Problems switch while the previous completion popup is open. CodeMirror's `closeOnBlur` closes the popup 10 ms after the blur without checking the focus again. The test focuses the editor and types at once; Chrome runs input before timers, so on a loaded machine the stale close lands after `c` and `n` and resets the completion the typing had started, and nothing asks again until the next key. The editor now closes on blur only if the focus did not come back (`closeOnBlur: false` and its own handler).
  - *Also fixed on the way*, real cases under load: a completion call that fails returned `null`, and CodeMirror leaves the source pending forever when the person typed meanwhile, so it now answers an empty list and retries while the language server is starting or slow (`server_timeout`, `server_unready`, the hub's `silent`); a list cut at 100 (`list: incomplete`) is asked again as you type instead of being filtered; `lsp_diagnostics` answers `state: pending` with the last published problems when the server has not answered for this text within 3 s (it used to answer an empty list, which cleared the marks until the next edit), and the editor keeps its marks and asks again.
  - *Shift+Alt+F did not format.* The step before picks `#absoluteUrl` in the palette, in the file that is already the active tab, so the test's check (the active tab) passed before the shell had drawn the pick. The test then typed at the end of the file, and the late reveal moved the cursor to `absoluteUrl` halfway through: `const  spaced` stayed at the end, the rest went to another line, and the formatted text never held `const spaced = [1, 2]`. The test now waits for the cursor on the symbol's line.
  - The test measures the completion popup against the answer that drew it (it used to clear the marks between two keys), and format waits for `lsp_format`'s answer instead of a fixed 15 s.
  - On battery (here at under 10 %), Chrome draws at 30 frames a second, and the frame budgets (keystroke to paint, the 2,000-line file, the terminal's key to screen) fail on the base commit as well; the main-thread work per keystroke stays under 10 ms.

## 2026-11-19 · Workspace views at VS Code's level: find in files, Explorer operations, Timeline
- **Find in files is the `workspace` integration's `grep`, `find_replace` and `apply_replace`** (`integrations/files_search.ml`, `integrations/files.ml`), not a new tool family, so the palette, Auto and agents get the same capability as the Search screen.
  - Files come from `git ls-files --cached --others --exclude-standard` (so `.gitignore` is respected), without `node_modules`, `_build`, `.git`, `.teaide`, `_opam`, `dist`; outside a git repository the old walk is used. Binary files and files over 4 MB are skipped.
  - Options: `regex` (ocaml-re's Perl syntax: no lookaround or backreferences; a refusal is `bad_regex {pattern, report}`), `ignoreCase` (default off, so agents' existing literal replacements keep their meaning; the Search screen sends it on unless Match case is ticked, as VS Code does), `wholeWord` (a match must stand between non-word characters), `include` and `exclude` (comma-separated globs; a glob without `/` matches at any depth, `src` also covers everything below it; a bad one is `bad_glob`).
  - Results are grouped by file, `{files: [{path, count, matches: [{index, line, column, before, text, after}]}], count, searched, total, next}`. `before`/`after` are the line around the match, clipped by characters (40 before, 120 after) on UTF-8 boundaries, so a minified line costs nothing; `column` counts characters from 1, as `editor.open` wants. Widgets never slice strings.
  - **Pages, not a stream.** MCP tool calls answer once, so a call stops at a file's end once `limit` matches are in, or after 40 ms with some matches (300 ms with none), and answers `next`, the cursor to go on from. The Search screen asks 100 matches first and 500 per page after that, until 2,000 (shown as `2000+ results`), and draws 200 rows at a time with "Show more results". Asking for later pages only while the query is unchanged keeps the sequential workspace server free for the next keystroke.
  - `find_replace` adds each match's `replacement` (`$1`–`$9`, `$&`, `$$`, `\n`, `\t` with `regex`) and each file's `version` (sha256). `apply_replace` takes `only: [{path, version?, keep? | skip?}]`: the Search screen's per-match Replace keeps one index, Replace in file and Replace all skip the dismissed ones; a version that moved is `version_conflict` and nothing is written; `keep` with `skip` is `selection_ambiguous`. Without `only` it replaces everywhere the query covers, as before.
  - Measured on taxonomy (Apple M5, headless Chrome, on battery): typing to the first marked match painted, median of four queries, 60–80 ms; the test fails above 100 ms.
- **Search is a screen** (`demo/widgets/24-Search.elm`): the query (`Widget.findInFiles`, a `cds-search` with the id `find-in-files`), Match case / Whole word / Regular expression checkboxes, the replacement (`Widget.replaceInFiles`, id `replace-in-files`), include and exclude (`Widget.textInput`), then per file a link (opens at the first match), a count tag and an overflow menu (Replace in file, Dismiss file), and per match a structured-list row: the line number (opens Code at the line and column), the excerpt and sm ghost Replace / Dismiss. Replace all asks in a Carbon modal. The shell finds the screen by its `FindInFiles` node, like the terminal toggle finds `Terminal`: ⌘⇧F and the palette's "Find in files" go there and focus the query, "Replace in files" focuses the replacement. Focus is retried on the next animation frames, because `Browser.Dom.focus` runs before the screen is drawn.
  - ⌘⇧H is not bound: Chrome on macOS opens the home page on it. ⌘⇧T is bound but Chrome reserves it in a normal window; the palette command works everywhere.
- **The Explorer** (`demo/widgets/20-Explorer.elm`) draws `Widget.fileTree`, a new constructor (`Files` in the shell) for trees the person works in:
  - the widget owns the folds (`onFold` reports `Expanded path` / `Collapsed path`; the shell sets `isExpanded` from the widget), so Collapse all clears a list and Reveal opens the ancestors, and nothing depends on `Wiring.folds`;
  - `selected` is drawn as Carbon's selected and active node; the Explorer follows the Code screen's active file by itself (VS Code's auto reveal) and "Reveal active file" does it again after Collapse all;
  - naming in place: the node being named has no label and holds `x-naming` (a new element) around a `cds-text-input`; it stops key events so the tree view's own keys (Space, arrows, Home/End) do not reach it, selects the name without its extension, and ends once: Enter or leaving the field gives `onName`, Escape `onCancel`. New file and New folder add a phantom `:new` node in the target folder (the selected folder, or the selected file's folder, else the root); a new file opens in Code;
  - drag and drop: `x-files` (a new element around the tree) marks the node under the pointer with `data-over`, allows the drop and emits `files-drag` and `files-drop` with the branch id; the widget moves the entry with `rename_path` into the folder dropped on (a file's folder when dropped on a file, the root on empty space), never into itself;
  - Delete asks in `Widget.dangerDialog` (a `cds-modal` with `danger` and `alert`, the confirm button `kind="danger"`) and moves the entry to `.teaide/trash`;
  - Copy path and Copy relative path are `Widget.copy`, Carbon's `cds-copy-button`; a document listener writes `data-copy` to the clipboard (Carbon's copy button only shows the feedback). `directory_tree` now answers the absolute `root` for it;
  - git status from `git_status`: `Widget.changed` marks a branch `Modified | Added | Untracked | Deleted | Renamed | Conflicted | Inside`; the shell colours the node by overriding `--cds-text-secondary`/`--cds-text-primary` on the node with the support token (they reach into the node's shadow DOM; every node resets them, so children of a coloured folder keep theirs) and adds the letter (M, A, U, D, R, C) in `label-01` at the row's end. A folder with changes inside takes the colour alone.
  - Open editors are not listed: the Code screen's tabs already are, and the other workbench work changes them.
- **The active file reaches widgets.** The shell sends the new command `editor.focused {path?}` whenever the Code screen's active file changes (and on connect); the host keeps the latest one and wakes the widgets, which follow it with `Teaide.activeFileFeed` (`{path}`, `path` null when none). One value for everyone: with several people, the last one to switch wins.
- **Timeline** (`demo/widgets/23-Timeline.elm`): `git_file_history` of the active file (30 commits, following renames); picking one reads `git_compare {from: hash^, to: hash, path}` and draws the change with `Widget.codeDiff` (x-diff). No diff editor is on main yet; when the workbench's diff editor lands, "Open" should go there.
- **Palette:** every file the Code screen makes active goes to the front of the recent list, so Quick Open with no query lists recently opened files first and ranks them first while typing. The shell remembers the last 20 closed tabs: "Reopen closed editor" (⌘⇧T) opens the latest. "Find in files" (⌘⇧F) and "Replace in files" as above. `grep`, `find_replace` and `apply_replace` list their switches as Carbon toggles in the palette's form.
- **Composability:** `demo/widgets/24-SearchOwners.elm` joins two integrations: `workspace.grep` for the matches, then `git.git_blame` for each of the first ten files, so every match shows who last changed its line, with a bar chart of matches by author.
- **Library additions** (`core/widgets/lib/Widget.elm`, drawn in `shell/src/Widget.elm`): `fileTree`, `changed` and `Change`, `excerpt` and `replacedExcerpt` (the match on `$highlight`, a replacement as struck `support-error` text then `support-success` text), `textInput` (reports every edit), `findInFiles`, `replaceInFiles`, `copy`, `dangerDialog`.
- **Package:** ocaml-re 1.14.0 (`re`, LGPL-2.1 with the OCaml static linking exception) for regular expressions and globs; it was already in the switch.
- **Tests:** `test/scm/test_search.ml` (the tools on a scratch repository: case, whole word, regex, globs, `.gitignore`, pages, clipping and columns, replacements with groups, keep/skip, stale versions, carriage returns). `test/e2e/workspace.mjs` (51 checks on a taxonomy clone): ⌘⇧F, the 100 ms budget, grouping and marks, the three switches, a broken regex, include and exclude, pages and Show more, opening at a match; the replacement preview, dismissing, replacing one match, Replace all through its modal, the ignored file untouched; the Explorer's git colours and letters, New file in place (opens in Code, marked U), New folder, Rename in place, drag and drop with the drop mark, both copies through the clipboard, Delete through the danger modal, Collapse all, auto reveal and Reveal; the Timeline and a commit's diff; Search owners; recent files first in Quick Open, Find and Replace in files from the palette, Reopen closed editor from the palette and ⌘⇧T, `grep`'s form. `editor.mjs` now searches through the Search screen. The gallery draws every new constructor.

## 2026-11-19 · The editor workbench at VS Code's level
- **Editor groups** (`shell/src/Code.elm`): the Code screen holds a `Workbench` (`Blank`, or groups laid `Beside` or `Below` as a zipper around the focused one), each group a non-empty zipper of tabs, so a focused group and a current tab always exist. Buffers live apart from tabs (`Dict path Buffer`): the text, the base version, the saving state and the debugger's marks belong to the file; reveal, command and rename edits belong to one tab, so an edit is applied by exactly one editor and a new tab never replays an old one.
  - ⌘\ splits right (the palette also splits down), ⌘1/⌘2/⌘3 focus a group (the number one past the last splits), ⌃⌘→ and ⌃⌘← move the current tab to the next or previous group (creating one on the right), and closing a group's last tab closes the group. The editor only prevents the browser's default for ⌘1–3 and ⌘\; the shell's hotkeys act, so they work anywhere on the screen.
  - **One buffer in several groups**: every editor of a file binds to the same collaboration room (`file:path@version`), and rooms are counted per page, so two views share one `Y.Text` and follow each other keystroke by keystroke, as two people would. A room now outlives its last editor by a second, so moving a tab (its element is recreated in the other group) keeps unsaved text. Undo stays per view.
- **Diff editor**: a tab shows a file `AsChanges Head|Index`, side by side (`MergeView`) or inline (`unifiedMergeView`), from the official `@codemirror/merge`. The right side is the live buffer with every editor feature: the element rebuilds its view around the same compartments (`rebuild` in `editor.js`, reading each `Compartment.get`) when it enters or leaves the side-by-side layout. The base is `git_diff` (HEAD) or `git_diff_staged` (the index); each change matched to an unstaged hunk of `git_hunks` carries Stage (`git_stage_hunk`) and Revert (`git_discard_hunk`, only when saved); F7/⇧F7 move between changes. It opens from the palette ("Open changes against HEAD / the index", "Toggle the inline diff") and from widgets: `Teaide.openFile { path, changes = "head" | "index" }`, carried by `editor.open`'s new `changes` field (a `baseline` variant in the protocol). The Changes widget has "Open changes" per file; Source control has it for the selected file (unstaged against the index, staged against HEAD).
- **A commit's change** opens as a third kind of tab, `AsCommit hash`: the shell reads `git_compare {from: hash^, to: hash, path}` and draws it with the read-only `x-diff` (the same `MergeView`), no buffer involved. Widgets ask for it with `Teaide.openFile { path, commit }` (`baseline` gains `commit {hash}`); the Timeline opens a commit there from its subject and keeps "Show here" for the inline view. Reopen closed editor counts only text tabs, so closing a file's editor is remembered even while its diff stays open.
- **Breadcrumbs** per group from the path and the outline: `lsp_document_symbols` now gives each symbol's `endLine`/`endColumn`, and the editor reports its cursor line (`editor-cursor`, 120 ms after the selection settles, only when the line changes), so the shell finds the enclosing symbols without another call.
- **In the editor**: sticky scroll of enclosing lines (indentation scopes, so every language has it; drawn with the syntax highlighter), multiple cursors (⌥-click adds one, ⇧⌥-drag selects a column, ⌘D, ⌘⇧L, ⌥⌘↑/↓), ⇧⌘\ to the matching bracket, fold all and unfold all (⌘K ⌘0 / ⌘K ⌘J). All are also palette commands that reach the focused editor through its stamped `command`.
- **New lsp tools**, each with a schema, so the palette lists it with a form, widgets call it (`Lsp.lspInlayHints`, `Lsp.lspCallHierarchy`… as the call module names every tool) and Auto draws its answer; the editor uses the same tools:
  - `lsp_inlay_hints {path, text?, fromLine?, toLine?}` → `{hints: [{line, column, label, kind: type|parameter|other}]}`, padding folded into the label. TypeScript gets its inlay preferences as `initializationOptions` (`Lsp_language.options`).
  - `lsp_semantic_tokens {path, text?, fromLine?, toLine?}` → `{tokens: [{line, column, endColumn, type, modifiers}]}`, decoded from the relative encoding with the server's legend; it asks `semanticTokens/range` when the server has it.
  - `lsp_document_highlight` → `{highlights: [{line, column, endLine, endColumn, kind: read|write|text}]}`.
  - `lsp_type_definition` and `lsp_implementation` → `{locations}`, like `lsp_definition`.
  - `lsp_call_hierarchy {…, direction?: incoming|outgoing}` → `{item, calls: [{name, kind, detail, path, line, column, at: [{line, column}]}]}`; `lsp_type_hierarchy {…, direction?: supertypes|subtypes}` → `{item, types}`. `item` is null when nothing there has a hierarchy; an unknown direction is `unknown_direction`, a server without the capability `unsupported` (typescript-language-server has no type hierarchy).
  - The editor fetches hints and tokens for the visible lines and a margin (500 ms and 300 ms after typing, again when the viewport leaves the fetched range) and occurrences 200 ms after the cursor rests; all are decorations mapped through the edits meanwhile, so typing never waits on them. Semantic tokens reuse the syntax theme's classes (`highlightingFor`), so they agree with the grammar's colours.
- **Peek** (⌥F12 definition, ⇧⌥F12 references, ⌘F12 implementations when there are several, and the palette): a block widget under the line with a read-only editor of the target (`workspace.read_file`) and the list of places. The call hierarchy (⇧⌥H, matched on `event.code` because CodeMirror ignores Option-letter chords on macOS) and the type hierarchy fill the side pane's Hierarchy tree; expanding a node calls the tool at that node's place.
- **Test harness hygiene**: `test/e2e/harness.mjs` starts each sandbox or core with `detached: true` (a process group of its own), stops it as before with SIGTERM to the core alone (so `tests.mjs` and `debug.mjs` still check that the core ends its children), and on exit, Ctrl-C included, ends only the groups it started. Nothing kills processes by name, so parallel agents and a running demo survive a test run.
- **Speed** (`workbench.mjs`, Apple M5 on battery under 20 %, where Chrome draws at 30 frames a second as noted before): main-thread work per keystroke with inlay hints, semantic tokens, occurrences, sticky scroll and diagnostics on stays at 4–9 ms for the slowest keystroke, and 5–7 ms with two views of one buffer; input to painted frame is one 33 ms frame on battery, so the frame budgets fail there as they do on the base commit.
- **Tests**: `test/e2e/workbench.mjs` covers all of the above on taxonomy, with a scratch `lib/shapes.ts` for the type definition and two implementations.

## 2026-11-19 · Live agents in the core
- **A goal from the command line runs real teagent agents** (`core/agents`, `Agents.start`). Anything that is not a widget request (`widget:`, `widget from …`) is a goal. The core reads `.teaide/model.json`; without it the answer is `model_not_configured`.
  - **The planner is the goal's first program** (spec 16): a teagent `Session.solve` in the goal's worktree with only `read`, `grep` and `Person.ask`, told to answer with one `- ` line per part (at most four). Each line becomes an agent whose parent is the planner, so the board's tree and edges come from the plan.
  - **Deviation from "spawns subtasks via `spawn`":** teagent's `spawn` children run inside one session, one at a time, on the session's overlay. Agents of a goal must run in parallel, each in a git worktree, each with diffs the person accepts one by one, so every part is its own `Session.solve`. The plan is the planner's final answer, not a tree of `spawn` calls. Asked of teagent as R-T10 in the private request log.
  - **Session events → the log:** the delta of `spent` → `budget.tick`; a new `step` → `agent.step` (numbered per agent, across reworks); `touched` → `agent.touched {read, changed}`; `approve` → `diff.staged` by the agent, waiting for `diff.accepted`/`diff.returned`; `Handler.asking` → `decision.asked`, waiting for `decision.answered`. A session's report ends the agent: `agent.finished {summary}`, `agent.stopped {cause}` or `agent.faulted {fault}` (typed: `program_never_compiled`, `model_unreachable {fault}`, `programs_exhausted`, `reply_missing`, `hole_open`, `merge_failed`, `returned_too_often`).
  - **A returned diff** ends that session with `Discarded`; the agent starts a new session in the same worktree with the person's notes added to its task (`round` 1 and 2), then it is `returned_too_often`.
  - **Goal lifecycle:** `goal.created` → `goal.launched {budget, branch, model}` → `goal.ended {ending}` with `completed {merged}`, `stopped`, `over_budget {spent, budget}`, `plan_failed`, `plan_empty` or `isolation_failed {report}`. On start the core ends goals and agents a previous run left open (`core_restarted`), so the board never shows a dead goal as running.
- **Worktrees** (`Worktree`): the goal gets `teaide/<goal>` in `.teaide/worktrees/<goal>` from `HEAD`; each agent `teaide/<goal>-<agent>` from the goal branch. `.teaide/` is added to `.git/info/exclude`. An accepted diff is written by teagent's `Tools.commit` into the agent's worktree, committed there (author "TeaIDE agent"), and merged `--no-ff` into the goal branch under a per-goal mutex → `diff.merged {diff, goal, commit}`. A conflict aborts the merge and becomes `merge.conflicted {diff, goal, files}` in the queue; `merge.resolve {diff, side}` (`theirs`|`ours`) merges again with `-X`. The person's own checkout is never touched; the goal branch is theirs to merge.
- **Integrations as agent devices.** teagent's `Os` cannot plug `Device.Hosted` modules (only OpenAPI `Api.t` through `Os.granted ~apis`; asked as R-T9), so `Bridge` describes each MCP integration as an OpenAPI document: a reading tool is a GET, a changing one a POST, every argument a query parameter (an object argument is its JSON text), the answer the result's JSON text, base `https://<integration>.teaide.invalid`. The program sees `Sentry.getIssueDetails { issueId = "…" }`, `Slack.slackPostMessage { channelId, text }`. No request ever leaves: the agent's innermost handler answers every `api.*` call through `Hub.bound` (MCP via `Hub.call`, OpenAPI via `Openapi.answer`). `workspace`, `files`, `debug` and `telemetry` are left out (agents have teagent's own `read`/`write`/`edit`/`grep`/`shell` on their worktree); `.teaide/agents.json` `skip` changes the list.
- **Consent card** (`core/consent`, `Consent.ask`), one path for agents and widgets: `consent.asked {consent, asker: agent|widget, call: integration_call {integration, tool, arguments} | teagent_question {question}}` waits for `consent.answered {grant: once|always|deny}`. `always` is folded from the log per goal (for an agent) or per widget. What asks:
  - an MCP tool without `readOnlyHint` (`Changes`) and an OpenAPI POST/PUT/PATCH/DELETE, in the handler where the call is still structured; teagent's own policy layer asks first with a prose question, which the core agrees to when it names one of the bridged APIs, so the card is asked once;
  - a `terminal` command outside the allow-list (`npm test`, `npx tsc`, `dune build`, `dune test`, `git status|diff|log`, `ls`, `cat`; `.teaide/agents.json` `allow`); a git push is a changing `git` tool;
  - teagent's own questions (files run outside the sandbox, a program that could leak the project) as `teagent_question`.
  - Widgets: `Hub.consent` is gone. A widget's changing call on a **live** integration shows the same card; on a **demo** integration it runs as before (pre-granted), so demo widgets keep working without a queue. A widget event's commands run outside the host's lock (2026-11-29), so a card that waits holds no other widget back.
- **Model provider** (`core/model`, split out of `core/maker` so agents can use it): `turn ~cue ~system history` with usage. `replay` (`{"provider":"replay","script":"…"}`) answers from a recorded script: a goal is found by a piece of its text, its planner turns and each part's turns by a piece of the part (`turns`, and `again` after a return); turn *n* is the *n*-th reply of that session. It spends no tokens but reports the recorded usage, so the budget and the board work. `command` sends the whole transcript on stdin and estimates usage as bytes/4; `anthropic` sends the conversation to the Messages API (`claude-opus-5-5`, adaptive thinking, effort `high`, server-side fallbacks `default`) and reads `usage` and a `refusal` stop. Replay is the default of `demo/run.sh` and of every test.
- **Budget and stop:** each reply adds its tokens to the goal; at the budget (`.teaide/agents.json` `budget`, 1,500,000 by default, cached input counted at a tenth) the goal's halt resolves with `budget_spent`, which teagent's cancellation turns into `Cancelled` at the next call. `goal.stop`/`agent.stop` resolve the same halts with `person_stopped`; a stopped agent's open questions, diffs, consents and conflicts leave the queue.
- **Spans:** `agents.goal` (an entry span per goal) → `agents.session` per session → `agents.step` per step, `model.turn` per reply, `agents.call` per tool call (teagent's own `handler.call` and `session.event` land under them). All in the goal's trace.
- **Shell:** the goal tile shows tokens against the budget (`Widget.Gauge`), the branch and merge count, and a danger-tertiary "Stop goal"; ended goals a status tag. Agent tiles show touched files, a ghost Stop while running, and new waits: "Wants to call slack.slack_post_message" with Allow once and Review, and "Merge conflict in …". `Widget.State` gained `Stopped` (warm-gray, `stop--filled`). The queue's consent card: label, "Allow integration.tool?", who asks, a warning inline notification, integration and tool, the arguments drawn by Auto (`auto.view` as soon as `consent.asked` arrives), footer Deny / Always for this goal / Allow once. The conflict card: files and Keep the goal branch / Take the agent's change.
- **Demo:** `demo/agents/taxonomy.json` records "Fix the posts API crash after the Prisma migration": the planner reads Sentry and greps `app/api`, then three agents read TAXONOMY-4F and ask whether to cover `[postId]` too, edit `GET /api/posts` to log the Prisma error and answer 503 (and add `Retry-After` when returned), and ask consent to post the summary to `#taxonomy-dev`. `demo/run.sh` now starts the real core with it; `--simulate` keeps the simulator.
- **Tests:** `test/e2e/agents.mjs` (real core, replay provider, a scratch repo with taxonomy's route): goal → planner → three agents → question → consent card with Auto arguments → diff returned and the rework accepted → merged into the goal branch with the main branch untouched → the Slack post reached the demo integration → one trace with goal, sessions, steps, calls and turns → deny → stop → a goal over its budget → a reload folds the same board. `dune test`: bridge signatures, replay turns, worktree merge and conflict, consent grants.

## 2026-11-19 · ⌘/Ctrl + hover shows whether a definition exists
- Holding ⌘ (or Ctrl) over a symbol asks `lsp_definition` (30 ms after the pointer rests, cached per symbol until the next edit). With an answer, the symbol is underlined as a link and a tooltip previews the definition: the same buffer's lines, or `workspace.read_file` for another file, cached per path. Without one, nothing is drawn, so the person sees before clicking whether go to definition will go anywhere. Pressing the key with the pointer already resting works too; releasing it, leaving the editor or the window losing focus clears the link.
- ⌘+click on a linked symbol goes to the location already found, without asking again; elsewhere it asks as before.
- The ordinary hover (type, docs, debugger values) is held back while the key is down, so the two tooltips never stack.
- `editor.mjs` checks the link on `cn`, its preview of `lib/utils.ts:6`, and that a keyword gets no link.
- **Out-of-order text syncs (the peek flake in `workbench.mjs`).** The lsp server runs each call on its own thread, so a call that carried an older buffer could sync after a newer one and leave the language server on stale text until the next edit: right after undoing a line in `lib/utils.ts`, a definition asked from another file landed one line low. Every lsp call with `text` now carries `revision`, a stamp the page takes when the call is made (`Date.now()`, kept strictly increasing); `Lsp_session.sync` keeps the newest stamp per document and answers an older one from the text it holds instead of sending it to the server. A call without a stamp (a widget, an agent, the file on disk) syncs as before.
- **Incremental document sync.** When the language server announces incremental sync (`textDocumentSync` 2, as typescript-language-server, ocamllsp and most do), `Lsp_session.sync` sends only the changed span (`Lsp_text.changed`: the common prefix and suffix, cut on UTF-8 boundaries, positions in UTF-16 units) instead of the whole file, as VS Code does; servers that only take full text still get it. A property test applies 2000 random edits with multi-byte and astral characters back exactly (`test/scm/test_text.ml`).
- **Still open: a timing flake in `workbench.mjs` "⌥F12 peeks the definition inline"** (about one run in four or five). Undoing a line in `lib/utils.ts` and then, seconds later, peeking `cn` from `components/ui/button.tsx` sometimes gets the definition one line low. The core's record shows the server got the right text in order (one session, increasing stamps, the last change carries the undone text), and asking again a few seconds later answers right, so typescript-language-server or tsserver answers a cross-file definition from a stale program for a while. It never reproduces with tsserver's verbose log on (`TSS_LOG`), which slows it. Next step: capture the LSP traffic itself (a tee on the server's pipes) on a failing run.
- **The link covers what the server says it covers.** `lsp_definition`, `lsp_type_definition` and `lsp_implementation` now return each location's `origin` (`originSelectionRange` of a `LocationLink`, as line/column/endLine/endColumn). ⌘/Ctrl + hover underlines that range, as VS Code does: over `'unist-util-visit-parents'` the whole module path, not the word under the pointer cut at a dash. Without an origin, a string token links whole (the syntax tree's string node, without its quotes), anything else the word.

## 2026-11-19 · The agents integration (what TeaIDE takes from Paseo)
- **Research:** the Paseo survey (private) lists Paseo's features (v0.16.2, Apache-2.0), what TeaIDE has, and what was skipped with the reason. No code was copied.
- **Agents are an integration** named `agents`, so Paseo's orchestration tools, command-center actions, usage, history and schedules arrive as one thing that composes: the palette lists its tools with forms, Auto draws their results, «Pin as widget» and `widget from agents.goals` make live widgets, widgets call it through the generated `Agents` module (with `…Feed` for reading tools), and agents get it through `Bridge` like Sentry or Slack.
  - **`Hub.host`** adds an integration the core answers in-process (`service = Core {tools; serve}`), next to MCP and OpenAPI: no process, no MCP round trip, the same summary, call module, `Hub.call`, feeds and `bound`. A served tool answers `(json, coded error) result`; the error reaches callers as `Tool_failed` with its `code`. Feeds of a hosted integration refetch when its `changed` promise resolves (here: the log grew), not only every 3 s. In the summary it is `mode: live` with no `off`.
  - **Tools** (`core/roster`): reading `goals`, `agents {goal?}`, `waiting`, `timeline {id}` (an agent's or goal's events from the log, with its diffs, questions and consents), `usage` (tokens in total and per goal against its budget, with the model), `wait {goal, seconds?}` (until the goal ends or needs the person; `outcome: ended | needs_you | running`), `schedules`; changing `start_goal {text}`, `stop_goal {goal}`, `stop_agent {agent}`, `schedule_goal {text, every_minutes, runs?}`, `pause_schedule`, `resume_schedule`, `run_schedule`, `delete_schedule`. Error codes: `missing_argument`, `unknown_goal`, `unknown_schedule`, `invalid_interval`, `schedule_running`, `schedule_finished`, and the protocol's problem tags (`goal_not_running`, `model_not_configured`…).
  - **Consent, never around it.** The integration counts as live, so a changing call from a widget shows the consent card, and an agent's `Agents.startGoal` shows "Allow agents.start_goal?" with the text drawn by Auto. There is deliberately no tool that answers a question, a diff or a consent: only the person does. `.teaide/agents.json` `skip: ["agents"]` takes the module away from agents.
- **Schedules** are a fold of the log: `schedule.created {schedule, text, every_minutes, runs?}`, `schedule.paused`, `schedule.resumed`, `schedule.deleted`, `schedule.fired {schedule, firing: started {goal} | refused {problem}}`. A schedule fires `every_minutes` after its creation or last firing, never while the goal it last started still runs (state `waiting`), and stops after `runs` (state `finished`). The core fires what fell due while it was down once, on start. Intervals only; cron expressions and timezones are not built.
- **Widget events no longer hold their socket.** `widget.event` runs in the background like `tool.call`, so a widget's call that waits on a consent card can be answered from the same page (it used to deadlock: the answer was queued behind the event). The host's lock still serialises widget updates.
- **Demo and replay:** `demo/widgets/73-Orchestra.elm` (screen: metrics, a form that starts or schedules a goal, goals with budgets and Stop, schedules with Run now/Pause/Resume, the waiting list). `demo/agents/taxonomy.json` gained the goal "Hand the crash to a team", whose agent starts the posts-crash goal through `Agents.startGoal`. The sandbox hosts the integration too (reads work; starting a goal there answers `model_not_configured`).
- **Not built, with reasons** (full list in the research file): notifications (needs shell wiring while the layout audit edits the shell; first in line), voice, mobile apps, relay and multi-host, the agent-driven browser, worktree setup scripts and `.worktreeinclude` (where setup runs and whether secrets enter agent worktrees are the author's calls), steering, heartbeats, fork and resume (teagent requests R-T12 to R-T14).


## 2026-11-19 · One design guideline, and a layout audit that enforces it
- **`docs/design.md` is now the one rulebook** ("The TeaIDE design guideline"): principles, the layout and scroll model, grid and rhythm, the allowed spacing, type, colour and layer tokens, the Carbon pattern of each screen with its guidance link, the component checklists that used to be the whole page, a short do/don't table, and how a change is checked.
- **Audit.** The demo as the person runs it (`demo/run.sh --project taxonomy --install`) was walked through every screen and state at 1440×900, 1920×1080, 1280×800 and 1024×768 (g100 only: TeaIDE has no light theme). On the base commit `layout.mjs` fails 43 of 821 checks over 41 states (Home 11, Incident 6, Widgets 5, Terminal 4, Cloud 4, Metrics 3, Payments, Health, Flags and Deploys 2 each, Code 1, the Explorer's Delete modal never opened); the screenshots showed more. The causes, all fixed:
  - *Content wider than its box* (Incident, Cloud, Payments, Flags, Metrics, Health, Widgets): grid columns, vertical stacks and Carbon tiles kept their `min-width: auto`, so a data table, a structured list (Carbon's own 500 px minimum), a horizontal progress indicator, a row of tags or a low-contrast notification (18 rem minimum) pushed its tile, then the column, then the place wider, up to 264 px of sideways scroll at 1280. Columns, subgrids, vertical stacks (`minmax(0, 1fr)`), tiles and notifications now have `min-inline-size: 0`; tables, structured lists and step indicators scroll sideways inside `.w-table`; horizontal stacks wrap; long words break inside tiles.
  - *Grids nested in cards followed the window*: a six-lane board in a half-width card got 39 px lanes. A nested `Widget.grid` is wrapped in a size container (`.w-grid-frame`) and takes md's mapping below 40 rem and sm's below 24 rem of its own width.
  - *Scroll*: canvas nodes on the Home screen showed scrollbars that the wheel never moved, because X6 takes every wheel event for panning; the canvas now leaves a wheel to a node that can still scroll that way. The terminal and preview screens were sized with `calc(100vh - …)` inside a scrolling place, so the place and the terminal scrolled at once; a page that ends in a terminal, preview or editor is now a workspace page whose surface fills the place (`.w-page-fill`). A diff in the review queue scrolled inside the modal body; in a modal it now flows and the body is the one scroller. Sticky scroll kept the width of a wider window for a frame (224 px of overflow at 1280).
  - *Alignment*: page titles started at 32 px and body content at 16 px. Page headers now use the narrow grid too, so titles, type and container edges share one left edge; the empty states of Agents and Code moved onto it.
  - *Rhythm*: sections of a column (`Widget.panel`s, as in Run and Debug) were 8 px apart like items in a group; they are 24 px apart now. An empty stack (no notifications, no status tag) no longer leaves a gap. A card no longer shows its title twice when the widget is a panel.
  - *Spacing off the scale*: the terminal's split used a 1 px gap as a divider; it is a 1 px border now.
  - *A blank header action*: the Problems icon (`error--outline/20`) was missing from `x-icon`'s list of known glyphs, so the header showed an empty 48 px button between search and agents.
  - *Code screen*: the diff bar squeezed its description into a one-word column in a narrow group; it wraps onto its own line now. The side pane shrinks to 16 rem before the editors do.
  - *Side nav below 1056 px* stayed open over the content after a resize or after picking a screen; it closes, as Carbon's overlay mode intends.
  - *Canvas fit* placed agent tiles under the minimap; the fit keeps the minimap's corner free.
  - *Source control and Conflicts* put their buttons in a data-table toolbar outside any table (an empty grey bar with buttons at its end); they are a row of buttons now. A row of form fields (Branch and New branch) shares its width and lines up on the fields' bottom edge.
  - *Data*: inline code in a table cell is always an inline snippet (a long branch name was a scrolling single-line snippet, misaligned with its neighbours); `Widget.masterDetail` is 6/10 instead of 5/11, so a four-column list fits.
- **`test/e2e/layout.mjs`** runs `demo/run.sh --project taxonomy` and visits 44 states (Agents empty and with the replay goal, each queue card and the portal, Widgets with every card drawn, every screen, Search with results and its modal, the Explorer's danger modal, Code with a file, the four side panes, sticky scroll, groups, peek and the diff editor, the palette in every mode with a tool's form and result, toasts), each at the four viewports, 880 checks: no scroller inside a scroller on the same axis in one region (regions: header, side nav, place, modal, canvas node, and the embedded editor, diff, terminal, preview, snippet and peek), no sideways page overflow, every margin, padding and gap that `shell.css` or an inline style sets on the Carbon scale (Carbon components' own values are allowed), the wheel moves every scroll owner it can reach, no text clipped or spilling out of a tile, a page header or a canvas node, and every icon drawn. It waits for CSS transitions, not for time.
- **Left as they are**: the merge-conflict card is not reachable from the replay goal, so it is checked by markup only; charts with dozens of series (Health) give most of their 16 rem to the legend, which is Carbon Charts' own layout.


## 2026-11-19 · GitHub reproduced natively
- **One library module, many widgets.** `core/widgets/lib/GitHubKit.elm` holds every GitHub screen (repository home, code, blame and file history, issues, pull requests with review, Actions, releases, discussions, the project board, notifications, search) as one `Live.program` with a `Place` the person navigates. A widget is a few lines: `GitHubKit.program { start, scope, calls }`. `scope = Workspace` draws the repository header and tab navigation; `Alone "PR review"` is one screen under its own title, so `81-PullRequestReview` and `82-ActionsRuns` are the same code started elsewhere. The host compiles the kit only into widgets that import it.
- **Tools by name.** The kit asks for tools by the official GitHub MCP server's names; the widget maps each name to the generated call (`"pull_request_read" -> Github.pullRequestReadFeed`). A name the widget does not map is a source that never answers or a task that fails as `unknown_tool`, so a standalone screen maps only what it uses and a missing toolset on the live side degrades one screen, not the widget.
- **The demo server mirrors the official one** (`integrations/demo_github.ml`): the same tool names, argument names and answer shapes as github/github-mcp-server at protocol 2025-06-18 (read from its README and `minimal_types.go`): `get_me`, `search_repositories`, `get_file_contents`, `get_repository_tree`, `list_branches`, `list_tags`, `list_commits`, `get_commit`, `list_releases`, `get_latest_release`, `get_release_by_tag`, `list_issues`, `issue_read`, `issue_write`, `add_issue_comment`, `search_issues`, `list_label`, `list_repository_collaborators`, `list_pull_requests`, `pull_request_read` (get, get_diff, get_status, get_files, get_commits, get_review_comments, get_reviews, get_comments, get_check_runs), `pull_request_review_write` (create, submit_pending, delete_pending, resolve_thread, unresolve_thread), `add_comment_to_pending_review`, `add_reply_to_pull_request_comment`, `merge_pull_request`, `create_pull_request`, `update_pull_request`, `search_pull_requests`, `search_code`, `actions_list`, `actions_get`, `actions_run_trigger`, `get_job_logs`, `list_notifications`, `get_notification_details`, `dismiss_notification`, `mark_all_notifications_read`, `list_discussion_categories`, `list_discussions`, `get_discussion`, `get_discussion_comments`, `discussion_comment_write`, `projects_list`, `projects_write`. The old one-tool server (`list_pull_requests {state}` answering `{pulls}`) is gone; Standup and Release read open pull requests through `search_pull_requests`.
  - The story lives in `World.Github.t` (typed records and variants, `integrations/taxonomy_github.ml`): issues #94 (Sentry TAXONOMY-4F), #95, #96…, pull requests #91 editor autosave with review threads and a suggestion, #92 the posts API fix, #90 with failing `tsc`, #93 draft, their patches against taxonomy's real files, CI runs with steps and logs, releases, notifications, discussions and the "Taxonomy 1.4" board. The code, tree, file history and code search are read from the project's own git, so they are taxonomy's real files.
  - Writes change the server's state like GitHub would: a review moves `mergeable_state` (two approvals and green checks make it `clean`), a merge closes the issues the pull request fixes, a re-run queues the run again with `run_attempt` 2.
- **MCP resources reach widgets.** `get_file_contents` answers a file as an embedded resource; `Client.call` now adds `resources: [{uri, mimeType, text}]` to the answer, so a widget reads `resources[0].text`. The demo server answers the same shape.
- **What the official server does not offer, and what stands in:**
  - no blame tool: the Blame view is `git.git_blame` of the local checkout, and says so;
  - no release-writing tool: "Draft a new release" builds the notes from the pull requests merged since the last release and saves them as an annotated tag (`git.git_tag_create`, now `--cleanup=verbatim` so Markdown headings survive);
  - no repository-read tool: About, stars, forks and the default branch come from `search_repositories` (`repo:owner/name`, `minimal_output: false`); watchers are shown when the answer carries `subscribers_count`;
  - contributors are counted from the first 100 commits of `list_commits`; languages from file sizes by extension in `get_repository_tree` (GitHub's Linguist numbers are not exposed);
  - "Viewed" per file is kept in the widget (GitHub's viewed state is GraphQL-only);
  - Projects: the board reads project 1 of the owner and writes Status through `projects_write update_project_item`.
- **Which repository:** the first github.com remote of `git.git_remotes` (new tool), else `user:<get_me login>`.
- **Checkout:** `git.git_checkout_pull_request {number, branch, remote?}` fetches `refs/pull/N/head` and switches to the branch, like `gh pr checkout`. Creating a pull request takes the head from `git_status`.
- **Consent.** Every changing call goes through the generated call module, so on a live GitHub the core shows the consent card (`Allow github.merge_pull_request?` with the arguments) and on the demo side it runs at once. The widget adds its own confirmation only for a merge.
  - **Fix found on the way:** `widget.event` was awaited in the connection's command loop, so while a widget waited for consent the same connection could neither draw the card's arguments nor answer it. The kernel now runs widget events like `tool.call`, off the loop; events still queue on the host's lock.
  - `cds-radio-button-group` gets a `name`, without which Carbon never unchecks the previous radio and reports no change.
- **Library additions** (the end of `Widget.elm`, drawn by `shell/src/Markdown.elm` and `shell/src/Patch.elm`): `markdown` (GitHub-flavoured: headings, lists with task boxes, quotes, tables, fences, a `suggestion` fence as a suggested change, inline code, emphasis, links; raw HTML stays text and images show their alt text, so nothing is fetched and nothing is injected), `reviewDiff` (a unified patch with line numbers, review threads under their lines, a line number reports where to comment), `tabNav` (Carbon tabs as navigation the widget owns), `conversation` with `Said`/`Happened` posts, `labelTag` (a label's hex colour mapped to the nearest Carbon tag colour). No Markdown or diff library was added.
- **Joined example:** `85-PullRequestTriage` puts one pull request next to the Sentry issues its text names (whether its files touch their stack frames) and the tests (its CI checks, and the local suites next to the changed files, with Run).
- **Catalog:** the GitHub entry points at `https://api.githubcopilot.com/mcp/x/all` (the default URL lacks actions, notifications, discussions and projects), with a PAT in the Keychain; OAuth with one's own OAuth app is described in its notes.
- **Tests:** `test/e2e/github.mjs` on a clone of taxonomy with a bare origin holding `refs/pull/91/head`: every screen and action above on the demo side, the standalone screens, the triage widget, then a core whose GitHub entry is live (the same server as its live side): comment and review ask the consent card, Deny writes nothing, Allow once writes.

## 2026-11-19 · Property tests
- **Where:** qcheck-core in `dune test` (`test/pbt/*`, `test/scm/pbt_*.ml`, `test/scm/test_text.ml`), fast-check in `test/e2e/pbt.mjs`, which asks the core's own code through `test/pbt/oracle/oracle.exe` (diffs, LSP positions, room seeds, the relay's store). `PBT_COUNT` multiplies counts, `PBT_SEED` repeats a run. Generators are built from the protocol schema itself (`test/pbt/core/arbitrary.ml`), so a new message is covered without a new test.
- **Bugs found and fixed** (property; counterexample; cause; fix):
  - A drawn number reaches the browser as standard JSON; `V_number nan`; Yojson prints `NaN`, `JSON.parse` throws on the frame; the protocol encoder writes `Json` fields through `standard` (non-finite floats become `null`). Asked of teagent as R-T16.
  - Lines are split where LSP splits them; `"a\r"`; `Lsp_text.of_string` broke lines on `\n` only, so after a lone carriage return every position was a line off the server's; lines now break on `\n`, `\r\n` and `\r`, and a line's end excludes its break.
  - A change applied the way an LSP server applies it gives the new text; `"a\r\nb"` → `"a\rb"`; `Lsp_text.changed` could cut between `\r` and `\n`, a position no server has; the common prefix and suffix now stop outside a `\r\n`.
  - A file opened and saved untouched keeps its bytes; `"\r\n"`; CodeMirror keeps lines and joins them with `\n`, so saving a CRLF file rewrote every line ending; the editor remembers the file's line break (`lineBreakOf`) and saves with it (`textOf`). A file with mixed breaks is saved with `\r\n`, one with lone `\r` with `\n`.
  - A file shared in a room holds what CodeMirror shows; `"\r"`; a room was seeded with the file's bytes, so in a CRLF file every Yjs index after the first line was off the editor's by one per line and shared edits landed in the wrong place; `Room.open_` seeds with `\n` line breaks.
  - Always lets a call through for the same call only; Always for `slack` / `chat.post`, then `slack.chat` / `post`; the grant's key was `integration ^ "." ^ tool`; the key is the pair.
  - A regex finds in a whole file what it finds line by line; `a$` in `"a\n"` (and `^b` in `"a\nb"`); the file-level quick check ran the pattern over the whole text, where `^` and `$` meant the text's ends, so anchored searches found almost nothing; the quick check uses the pattern compiled multiline (`across`) and is skipped for texts with carriage returns.
  - Two agents' edits conflict on the files both changed; `é.txt`; `git diff --name-only` quoted the path as `"\303\251.txt"`; read with `-z`.
  - A conflict resolves both ways; one agent deletes a file the other edits; `merge -X theirs|ours` settles only content, so `merge.resolve` failed and left the goal's worktree mid-merge; `Worktree.resolved` now takes each unmerged path from the chosen side (or removes it) and commits.
  - A tool's form has a field per property, whatever the schema holds; `{"required": false}` and `{"required": [false]}`; `Form.of_schema` and `Bridge.api` read the schema with raising accessors; both read it by shape.
- **Found, not changed:** `Hub.module_name` gives one module for `my-api` and `my_api`, and no Elm name for one starting with a digit (the integration then fails as `not_built`); a goal whose core stopped between `goal.created` and `goal.launched` is not ended on restart (the simulator's goals look the same in the log); `Wire.diff` with a repeated key (R-T15).
- **Not covered:** the generated Elm decoders are checked only through the shape of the JSON they read (running them needs a Dartea program under node); the Board and Queue folds live in Elm; the Swagger 2 conversion is reachable only through `Openapi.load`.

## 2026-11-20 · Step 2 of the demo: Dream, and how ocamllsp behaves on it
- **Steps.** The demo is a sequence of steps. Step 1 "First try" is taxonomy as before (`demo/run.sh`, `--step 1`, `--project taxonomy`); Step 2 is [aantron/dream](https://github.com/aantron/dream), the OCaml web framework, as the submodule `demo/projects/dream` at `b122129` (MIT, © 2021-2026 Anton Bachin: commercial and closed-source use allowed). `--step 2` (alias `--project dream`) clones it, applies and commits `demo/projects/dream-demo/dream.patch` (no `src/mirage`, no cram tests, only the examples whose dependencies are installed), copies the cached `_build` in, writes `.teaide/toolchain.json`, turns every non-code integration off in `.teaide/integrations.json`, and replays `demo/agents/dream.json`. Kaiten stays as `--project kaiten`. The default of `demo/run.sh` is now Step 1 (it was Kaiten).
- **The project's toolchain is a product feature** (`core/toolchain`, library `teaide.toolchain`): the opam switch `.teaide/toolchain.json` names (`{"opam_switch": "<name or folder>"}`), else a local `_opam`, else the environment TeaIDE was started in. It is read with `opam env --switch=… --set-switch --sexp` (parsed strictly, a property test round-trips any printed environment and refuses any truncated one) and applied with `putenv` once, at the start of the core and of the code integrations (`lsp`, `terminal`, `tests`, `debug`, `ocaml`). One place instead of wrapping each command: every child inherits it, including teagent's sealed shells for agents, which TeaIDE does not start itself. opam drops the previous switch's PATH entries, so `test54` disappears from PATH. A broken config falls back to the inherited environment, says so on stderr with the coded error, and `ocaml.ocaml_toolchain` answers the error (`toolchain_malformed`, `opam_missing`, `opam_refused {switch, status, output}`…). `ocaml.ocaml_toolchain` lists the source, the folder and each tool's version and path; `lsp.lsp_status` gained `toolchain` and, per running server, its `path` and `latency` (count, median, p95 and last round trip per method, from `Lsp_session.timings`).
- **Setup** (`demo/projects/dream-setup.sh`, idempotent): the switch `teaide-dream` (OCaml 5.4.0) 5 min 37 s, 165 packages 7 min 33 s, the cached build `@check @default` 14 s; a second run 17 s; a demo start (clone, patch, an APFS clone of `_build`, a no-op `dune build`) about 4 s. Not installed: bisect_ppx (every release needs ppxlib < 0.36, which does not build on 5.4), so there is no coverage widget; ocamlformat 0.25.1, which Dream pins in `.ocamlformat`, needs OCaml < 5.2, so the switch has 0.29.0 and formatting refuses (below).
- **Library sources open read-only.** Go to definition into a library answers an absolute path in the switch (`~/.opam/teaide-dream/lib/lwt/lwt.ml`), which the workspace refused as `outside_project`. `file.opened` now carries `access: writable | read_only` (protocol variant `file_access`); the kernel opens an absolute path only when `Toolchain.holds` it (its real path lies inside the toolchain's folder), read-only, with the same size and UTF-8 limits; the Code screen draws such a tab with the `view` icon ("Read only") and the editor in read mode. The lsp tools accept the same paths, so hover, definition and references work inside library sources. Anything else absolute stays refused.
- **LSP report** (`test/e2e/dream.mjs`, ocamllsp 1.26.0, OCaml 5.4.0, dune 3.24.2, Apple M5, warm unless noted; the round trip is page → core → lsp server → ocamllsp and back):

  | Feature | ocamllsp | Round trip | Notes |
  | --- | --- | --- | --- |
  | Hover (`Dream.html`, `Lwt.return` with its odoc, inside `let%lwt`) | yes | 190 ms cold (start and Dream's cmis), 45–530 ms | the first hover on a module whose cmis are not loaded yet is the slow one |
  | Completion after `Dream.` | yes | 11 ms | 100+ items, `incomplete`; popup painted 5 ms after the answer (budget 150) |
  | Definition in the project | yes | 9–53 ms | `Dream.html` → `src/dream.ml:117` (the implementation, as merlin does) |
  | Definition into the switch | yes | 36–63 ms | `Lwt.return` → `lib/lwt/lwt.ml:1494`; the read-only tab painted 24 ms after the answer (budget 200) |
  | Type definition | partly | 4–6 ms | a parameter of a named type works (`request` → `src/dream.mli:13`); a polymorphic one is `server_refused "Jump to type definition failed"` |
  | References, rename, document highlight | yes | 22–78 ms | rename answers edits; the editor applies them |
  | Document symbols | yes | 21–190 ms | `let%lwt` leaks `__ppx_lwt_0` into the outline: hidden now |
  | Workspace symbols | yes | 125–320 ms | |
  | Diagnostics after an edit | yes | 670 ms to a fresh diagnostic; keystroke to lint mark 416–428 ms with the editor's 400 ms debounce | merlin's type error, `source: ocamllsp`; build errors from dune only through the ocaml integration |
  | Formatting | refused | 30 ms | the project pins ocamlformat 0.25.1 and the switch has 0.29.0: a typed `server_refused` with ocamlformat's message; the examples have their own `dune-project` and no `.ocamlformat`, so ocamlformat is disabled there and answers no edits |
  | Inlay hints | yes, after a fix | 44 ms | 102 type hints in `src/server/router.ml` |
  | Semantic tokens | yes (full only) | 3–7 ms | no `range` request; the tool asks for the whole file and filters |
  | Signature help | yes | 70–200 ms | `Printf.sprintf` with its instantiated type |
  | Code actions | yes | 665–720 ms | Type-annotate, Destruct (enumerate cases), Destruct-line, Inline into uses, each with edits |
  | `.ml`/`.mli` switch | yes (`ocamllsp/switchImplIntf`) | 108–127 ms | new tool, ⌥O and a palette command |
  | Type enclosing | yes (`ocamllsp/typeEnclosing`) | 340–370 ms | new tool: `'a -> 'a Lwt.t` widening to the whole `try%lwt` |
  | Call hierarchy, type hierarchy, implementation | no | 1 ms | `unsupported`, the server announces none of them |

- **What was ours, and is fixed:**
  - Library sources were unreachable (`outside_project`): the read-only access above.
  - Inlay hints were always empty: ocamllsp reads `inlayHints` from `workspace/didChangeConfiguration`, not from `initializationOptions`. `Lsp_language.settings` is sent after `initialized` (let bindings and function parameters on, pattern variables off).
  - `ocamllsp/typeEnclosing` wants the document's `uri` at the top level of its params, not a `textDocument`; with the latter ocamllsp dies on the request ("uncaught exception", a yojson conversion error). The tool sends it its way and drops adjacent duplicate enclosings.
  - Outline entries of ppx expansions (`__ppx_*`) are hidden.
  - The compiler prints columns in bytes; the build watch converts them to the editor's characters (`Ocaml_output.in_characters`, a property test over multi-byte lines).
  - `dune promote` takes no `--root` and wraps "Promoting … to\n  …." over two lines: the tool runs it in the root and reads the whole report (a property test over any wrapping).
  - Checked and fine: positions are UTF-16 as negotiated; on macOS the scratch copy is `/var/…` while dune and ocamllsp use `/private/var/…`, and since the integrations' working directory is the real path, project files still come back relative.
- **New tools, each with a schema** (so the palette, Auto, agents and widgets have them): `ocaml` integration (built in, `teaide-mcp ocaml`): `ocaml_toolchain`, `ocaml_build {targets?}`, `ocaml_problems` (the latest build's problems; a source newer than that build starts `@check` in the background, so reading it repeatedly is a build watch; a build that found dune's lock keeps the previous answer and retries), `ocaml_describe` (`dune describe workspace` as units with origin, folder, modules and required libraries), `ocaml_promote {path?}`, `ocaml_packages` (installed opam packages with the newest version opam knows and scope direct/test/transitive from the project's `.opam` files). The dune tools act only where a `dune-project` is: the root, else the first folder with one (three levels down at most, past hidden, `_` and `node_modules` folders), run with `--root` there and its paths placed back in the project; with none they answer `no_dune_project` and run nothing, so opening a project that is not OCaml (the hub samples every reading tool on connecting) leaves no `_build/` (D36). `http` integration: `http_request {url, method?, headers?, body?}` (loopback only, through curl; `not_loopback` otherwise; marked as changing, so agents get the consent card) and `http_routes {path?}` (Dream routes with the prefixes of `Dream.scope`, a property test generates nested routers with comments and strings that look like routes). `git_hotspots {since?, limit?}`, `lsp_switch_file`, `lsp_type_enclosing`.
- **Step 2 widgets** (`demo/widgets/dream/`, programmer-only): eleven widgets, each a `Live.program` built from `Widget.elm` constructors only, every capability a tool call. No Slack, Jira, payments or dashboards of business numbers.

  | Widget | What it does | Tools |
  | --- | --- | --- |
  | Build | dune build watch: phase as icon and word, seconds, each error, warning and alert with its code; `path:line` opens Code at the column; Build now | `ocaml.ocaml_problems` (feed), `ocaml.ocaml_build`, `Teaide.openFile` |
  | TestRunner | the project's tests (alcotest and ppx_expect), Run all, each failure with its expect diff, Promote one file or all | `tests.tests_discover`, `tests_results` (feeds), `tests_run`, `ocaml.ocaml_promote`, `Teaide.openFile` |
  | Libraries | the dune graph: a layered canvas of the project's libraries and executables (installed libraries on demand); a unit's modules, what it requires and what requires it | `ocaml.ocaml_describe` |
  | Packages | opam packages of the switch: counts, filters direct / for tests / transitive / outdated | `ocaml.ocaml_packages` |
  | Routes | Dream's routes by file with the method as a tag and the handler's first expression; a click opens the handler | `http.http_routes` (feed), `Teaide.openFile` |
  | Playground (screen) | starts an example (`dune build` then the executable, a terminal process on port 8080), a request form with quick picks from the routes, the response with status, headers, body and time; Stop | `http.http_routes`, `terminal.list_processes`, `start_process`, `stop_process`, `http.http_request` |
  | Requests | the running example's `Dream.logger` lines as a table of request id, time, request and answer | `terminal.list_processes`, `process_logs` (feeds) |
  | Todos | TODO, FIXME and XXX in the sources (not docs), paged; each opens in Code | `workspace.grep`, `Teaide.openFile` |
  | Hotspots | churn × size over a chosen period: a bar chart and a table | `git.git_hotspots` (feed), `Teaide.openFile` |
  | Types | a file's outline; for a symbol, its hover and the types of the expressions around it, innermost first | `lsp.lsp_document_symbols`, `lsp_hover`, `lsp_type_enclosing` |
  | Toolchain | LSP health: the toolchain's source and folder, each tool's version, the servers' states and ocamllsp's round trips per method | `ocaml.ocaml_toolchain`, `lsp.lsp_status` (feed) |

  `Http` is a reserved module name in the hub, so the `http` integration's generated module is `HttpTools` (`HttpTools.httpRequest`). Odoc pages and coverage were the ideas left out (no odoc build in the setup; no bisect_ppx on 5.4). `layout.mjs` in step-2 mode: 601 of 601 checks over 25 states at the four viewports.
- **Agents** (`demo/agents/dream.json`, replay, no tokens): the goal "Add a /health route with a test". The planner reads `example/3-router/router.ml` and greps `val test` in `src/dream.mli`, then plans two agents. The first asks the person whether `/health` answers JSON or plain text, writes `example/3-router/health.ml` (the route and a ppx_expect test through `Dream.test`), mounts it in `router.ml`, turns the folder's `dune` into an executable plus a `health` library with `inline_tests`, and runs `dune test example/3-router` in teagent's sealed copy (about 9 s: no `_build` there, dune's shared cache is readable). Its program fails unless the test passes, so the diff reaches the queue only green. Returned with "Also send Cache-Control: no-store", it reworks (`again`) and the second diff is accepted and merged. The second agent runs the whole project's `dune test` (13 s). `dream.mjs` then runs `dune test` on the merged goal branch itself.
- **Tests:** `dream.mjs` 56/56; `test/ocaml` (qcheck, 7 properties) in `dune test`; `layout.mjs` has a step-2 mode (`TEAIDE_LAYOUT_STEP=2`: no Explorer, `src/server/router.ml` in Code, the Dream goal with its question, diff and portal): 600–601 of 601 over 25 states; step 1 1082 of 1082. The one check that fails at times on both steps is the wheel on the diff editor (`code-diff`, one viewport per run, a `cm-scroller` that does not move): a probe of the same state finds the merge view as the only scroller, so it is not reproduced and left open.
- **Known limit: dune's build lock.** dune 3.x aborts a second build on the same `_build` ("Another Dune instance is currently running") instead of waiting. The build watch yields (it keeps its last answer and builds again on the next read), and the Playground builds and then runs the executable itself, but a test run or an agent's `dune test` that meets a watch build in progress (usually under a second) fails with that message and has to be run again.
- **Left:** coverage (bisect_ppx on 5.4); formatting Dream with its own ocamlformat (a second switch on OCaml < 5.2 would do); odoc pages for the libraries; build diagnostics inside the editor (ocamllsp shows dune's build errors only when `dune build --watch` runs with RPC; the build watch here is a widget and a tool); the HTTP playground drives the example through the terminal integration, so a port already in use is the example's own error.

## 2026-11-20 · Rules, notifications, context and Ask mode (gaps top 1–4)
- **One library, `core/assist`**, for what the four items share: `Glob` (`**`, `*`, `?`, `{a,b}`; a pattern without a slash matches the file name in any folder), `Clip` (cut to a room on a UTF-8 boundary, typed `fit`: `whole | clipped {kept, total} | left_out`), `Rules`, `Context`, `Notice` and `Viewer`. Every error is a variant (`` `Glob ``, `` `Context ``); the tools answer it as a coded error, the shell writes the sentence.
- **Rules (X8).** `AGENTS.md` at the root applies to every session; a nested `dir/AGENTS.md` to files under `dir/`; `.teaide/rules/*.md` by Cursor's front matter (`alwaysApply: true` → always, `globs` → files a pattern matches, only `description` → on request, nothing → always). The front matter is read line by line, not as YAML, because `globs: **/*.ts` is an alias in YAML.
  - **Which files a session touches** is known only as it works, so the rules are computed on every model turn from the goal's context paths, files the task names, and what the session read or changed so far; the system prompt is the session's own plus a `<rules>` block (typed tags, bodies verbatim) and a `<context>` block. A changed set is logged as `agent.ruled {agent, rules: [{path, scope, reason, fit}]}`.
  - **Precedence and the cap:** root `AGENTS.md`, always-rules, nested `AGENTS.md` by depth, glob rules, then on-request rules (listed by path and description only). Later wins, so the deepest `AGENTS.md` comes after the root one. The 16 KiB cap is filled from the most specific rule down; a rule that does not fit is clipped or left out, and that shows in `agents.rules`. A body already given (same text) is given once.
  - Rules are read from the person's checkout, not the goal's worktree, so uncommitted rules and `.teaide/rules` (never committed) apply.
  - `agents.rules {path?, goal?}`: every rule in the project with its scope; which rules apply to a path and why; or what each agent of a goal was given. `demo/widgets/74-Rules.elm` shows both. Agent tiles show the rules they were given (`rule` icon, label-01).
- **Context (X1–X4, E6).** `agents.start_goal` and `agents.ask` take `context`: `file` (a folder gives its entries), `lines`, `selection` (the editor's text, saved or not), `symbol` (40 lines from its line), `terminal` (`terminal.pty_screen` with 200 lines of history), `output` (selected terminal text), `commit` (`git.git_show`), `diff` (`git.git_diff`), `problem` (the message and 7 lines around it), `url` (fetched, 2xx only), `result` (a *reading* tool's answer; a changing tool is refused as `tool_changes`), `goal` (its events). Paths are relative and inside the project, checked when parsed. Each item is capped at 12,000 bytes and all of them at 48,000; the goal logs `goal.contexted {goal, items: [{source, fit, bytes}]}` and its tile lists them.
  - The command line: `@` opens a Carbon list box under the command bar (combo-box menu markup, ↑/↓, Enter or Tab picks, Esc closes) with files (`file.list`), symbols (`lsp_workspace_symbols`), terminals (`pty_list`), recent commits (`git_log`) and the Code screen's problems. A pick becomes a dismissible `sm` tag; a goal with tags goes through `agents.start_goal`, one without through `input.submit` as before (so `widget:` and `call …` keep working).
  - **⌘K** in an editor with a selection, 700 ms after the key when no chord follows (CodeMirror keeps `⌘K ⌘0`/`⌘K ⌘J`), and the palette command "Ask agents about the selection", open a small modal: the selection as a removable tag, a text input, secondary "Start a goal with the selection", primary "Ask agents about the selection". The Terminals toolbar has the same action (`chat` icon) for the selected output, or the last 60 lines.
- **Ask mode (A2).** `agents.ask {question, context?}` runs one teagent session in the project directory with `read` and `grep` only. Integration reads (LSP, git, Sentry…) go through; a changing call is refused in the handler (`Device.refused`) and never reaches the consent card; teagent's own questions are declined; `approve` discards. It logs `question.asked`, `question.step`, then `question.answered {answer, sources, tokens}` or `question.failed {fault}`; the sources are the `path:line` the answer cites that exist, then the files it read. No goal, branch or diff is created. `agents.questions` lists them.
  - **Access:** `ask` is a *changing* tool although it changes nothing: it spends tokens, and a reading tool would be re-run by every feed and pinned widget whenever the log grows (its own events grow the log). A widget's or an agent's call therefore asks the consent card; the person's own call does not.
  - The shell: a Carbon content switcher (Goal | Ask) heads the composer under the command bar; the choice is the viewer's (`viewer.set {setting: mode}`). An asked question opens the `lg` Ask modal: context tags, the steps as they come (`cds-inline-loading` while it reads), the answer through the shell's Markdown, "Sources" as links that open Code at the line, and "Make it a goal", which puts the question and its sources into the command line in Goal mode.
  - Replay: `demo/agents/taxonomy.json` has `questions`, found by a piece of their text ("GET /api/posts fail"); the provider writes every prompt it gets to `.teaide/replay/received.jsonl`, so tests check what the planner, a part or a question was told.
- **Notifications (W16).** `agents.notifications {viewer?}` is a fold of the log: an agent asks, wants consent, has a diff, hits a conflict, finishes (not the planner) or fails; a goal ends; a question is answered. Each has its target (decision, consent, diff, conflict, agent, goal, question), agent and goal, and the detail as data. The header's bell is a Carbon header panel: "Turn on OS notifications" (the browser's permission is asked only there), recent events as a contained list with a blue "New" tag, and "Notify me when" checkboxes per kind. Opening it marks everything read (`agents.mark_read`), so the badge counts what is new and wanted.
  - **Per viewer:** the browser keeps a random viewer id in `localStorage`; the core keeps the choices as `viewer.set {viewer, setting: notify {kind, choice} | mode {mode} | seen {seq}}` and `agents.viewer` folds them (last choice per kind, last mode, furthest read). The shell watches both tools as sources.
  - The shell notifies (`new Notification`) only for notices newer than the feed it first saw, of a wanted kind, while the page is hidden or unfocused, at most three at once. A click focuses the page and opens the item: its card in the queue, the board, or the Ask modal.
  - The review queue's header icon is now `task/20`; the bell belongs to notifications, as in Carbon's notification pattern.
- **Protocol:** records may now refer to variants (the OCaml generator emits variants first), and the generated interface exports each record's and variant's `…_to_json`.
- **Tests:** `test/e2e/assist.mjs` (48 checks, replay): the four rule kinds and why they apply, precedence, the widget, the rules in the planner's and a part's prompt, the board; permission only from the panel, notifications while hidden, a click opening the question in the queue, the panel and its unread count, a per-viewer choice; Ask with steps, an answer, sources that open Code, no goal, diff or branch, the mode after a reload; @-mentions of a file and a commit, removing a tag, the context in the planner's prompt; ⌘K and the Terminals action reaching a question's prompt; typed refusals. `test/pbt/assist`: globs, nested `AGENTS.md` precedence, the rules cap, context caps and UTF-8 cuts, path parsing, the viewer fold. `gaps.mjs` now reports A2, W16, E6, X1 and X8 as have; `layout.mjs` checks the composer, its mention list and tags, the notification panel empty and full, the ⌘K prompt and the Ask modal: 1201 of 1202 checks over 50 states (the miss is the known `code-diff` wheel check). It now waits for the Explorer's README to open in Code before going back to Widgets: the reply comes from the core, and with more feeds refetching on every log append it sometimes came after the test had gone back.
- **Cost on every log append:** the hub refetches every watched `agents` feed when the log grows, so `agents.notifications` looks goals and agents up once per feed and the project-wide `agents.rules {}` walk is reused for 5 s.
- **Not built:** steering the answer while it streams (R-T18), a read-only session teagent knows about (R-T17), past chats as a mention (the `goal` item exists; the list box does not offer goals yet), and team or user rules outside the project.

## 2026-11-20 · Popular integrations reproduced natively
- **What.** Twenty products are reproduced inside TeaIDE as widgets, the way GitHub is: their information architecture and core workflows drawn with the Carbon widget library, not embedded. Each has a product screen `<Product>App` (`Widget.screen "<Product>"`, a page with tabs, breadcrumb and list → detail) and every core screen also stands alone as a pinnable card. Widgets cannot import each other: some screens are tabs of `Widget.embed`, others carry the few decoders twice.
  - Jira 100–104, Linear 110–114, Slack 120–125, Sentry 130–133, Notion 140–144, Confluence 150–154, Vercel 160–165, Datadog 170–174, PagerDuty 180–184, Grafana 190–194, Stripe 200–204, Postgres 210–213, Kubernetes 220–223, Docker 230–233, AWS 240–242, LaunchDarkly 250–252, PostHog 260–263, GitLab 270–274, Google Drive, Gmail and Calendar 280–286, Zoom and Discord 300–307.
  - `400-IssueTrail` joins three products: the most recent unresolved Sentry issue that links a Jira ticket, that ticket with its transitions, and the Slack thread that names it; it transitions the ticket, replies in the thread, resolves the issue and opens the crashing frame in Code.
- **Two worlds, one widget.** Every demo server now answers the real MCP server's tool names, input schemas and, where the vendor publishes them, response shapes, so the same widget runs on the demo world and on the live catalog entry. Each product has its own demo file (`integrations/demo_<product>.ml`, Slack/Google/Zoom/Discord in `demo_comms.ml`); `demo.ml` keeps Miro and GitHub's legacy server only. World types for these products are records with variants for states, in both worlds; the taxonomy world ties them to release 1.4 and the posts API failing after the Prisma migration.
  - Servers that need a site first get that tool too and widgets read it before anything else: Atlassian `getAccessibleAtlassianResources` (cloudId), Sentry `find_organizations`, Vercel `list_teams`, Stripe `list_available_accounts_or_orgs`.
  - Sources: Atlassian Rovo v2 supported-tools page (names; argument names assumed from REST v3; the catalog URL gains `?tools=all` so `tools/list` returns the deferred tools); Slack's hosted server from third-party listings (shapes assumed, widgets fall back to its markdown); Google Workspace MCP reference pages; Zoom `zoom/skills`; `barryyip0625/mcp-discord`; Sentry's published `toolDefinitions.json` (read, nothing copied: FSL); PagerDuty and Grafana Apache-2.0 sources; Datadog docs (answers assumed: Datadog documents TSV/YAML text); Notion checked against the live server; Stripe docs plus a captured live schema; LaunchDarkly names only; PostHog `services/mcp/schema`; GitLab's MCP tool docs; Vercel's tool reference; Google MCP Toolbox postgres source; `containers/kubernetes-mcp-server`; `ckreiling/mcp-server-docker` (GPL-3.0, a separate process only; the catalog still points at the MCP Gateway); the managed AWS MCP server (`aws___run_script`), checked with an anonymous `tools/list`.
  - Renamed tools were replaced, not aliased, and every user was moved: the older demo widgets (Sprint, Board, Standup, Release, Design, Flags, Incident, Metrics, Deploys, Payments, Cloud, Today, Inbox, PullRequestTriage), `demo/agents/taxonomy.json` (the replayed agent now calls `slack_send_message`, Sentry with `organizationSlug`), `test/e2e/agents.mjs`, `auto.mjs`, `test/test_core.ml`, `test/agents`, the host brief. `30-SlackChat` is gone; `SlackChannel` replaces it.
- **Where the real server cannot.** The widget does what the server can and says so rather than inventing a tool: Slack reactions are read-only (no tool name found), Gmail compose and reply save drafts, Zoom cannot schedule, Figma's server lists no files and posts no comments (not built; needs a pasted link or the REST API as OpenAPI), Grafana mutes a rule with a silence on `__alert_rule_uid__`, Datadog's only write is a draft monitor, Vercel's redeploy is `create_deployment` with the old deployment id, Kubernetes restarts by deleting the pod.
- **Live writes and reads.** Every changing call on a live integration waits on the consent card. Postgres row reads (`execute_sql`) and every AWS read (`aws___run_script`) are changing tools on the real servers, so on a live integration they ask too; those widgets call them with `Live.attempt` instead of a feed.
- **Core changes.** A widget event runs off the connection's read loop (`Kernel.handle` under `Lwt.async`, one hop, sandbox included): an update waiting on a consent card used to hold the very socket that carries the answer. The MCP client turns a result sent as several JSON text parts (the MCP Toolbox's row per part) into a list. The shell's radio group gets a `name`, so a second option unchecks the first.
- **Tests.** `test/e2e/integrations-native.mjs`: a real core on a scratch taxonomy project with every demo widget, each demo integration's live side pointed at the same demo server over stdio; one block per integration covers its screens and actions on the demo world, then switches the integration live through the hosted `Integration.set`, triggers a changing action in the widget, denies the consent card and checks the refusal in the widget. The `Modes` helper widget reads the `integrations` source, so a switch waits for `link <name> <mode> ready` instead of a message the widget rebuild throws away.
- **Open.** With 138 demo widgets `perf.mjs` sits at its budgets and fails one now and then: initial load 391–1012 ms (budget 1000), switching to Widgets 20–158 ms (150), a button round trip 8–134 ms (50, when other widgets' 3 s refreshes land in the window). It now waits for the pressed widget's redraw instead of a fixed 400 ms. The Widgets place needs lazier cards, or the demo a smaller default set of standalone cards. A widget waiting on consent still holds the widget host's lock, so a widget that calls a changing tool as it starts stalls the others until the card is answered (AWS, Postgres rows on live). Uncontrolled `Widget.tabs` can lose the picked tab when the page redraws (Sentry moved to `Widget.tabNav`). Not reached: Figma, Miro, Airtable, Shopify, Asana, Trello, ClickUp, Monday, Todoist, Telegram, Teams, Outlook, Intercom, Zendesk, HubSpot, New Relic, Honeycomb, Opsgenie, Cloudflare, Netlify, Supabase, Terraform and the rest of the catalog.
- **Dartea.** `Time` cannot be used in widgets (`Time.every` has no kernel: "UNKNOWN KERNEL"); `port` is reserved; `Json.Decode` has no `keyValuePairs`; a `type alias Comment` clashes with a `Msg` constructor `Comment` as a confusing type error. A suspected let-binding/record-field shadowing bug in Notion's update is not minimised.

## 2026-11-20 · Dashboards that do not slide: paged tables, fitted columns, cards of their own height; Step 2 composed
- **The feedback** on Step 2 ("the layout slides horribly"; "add more widgets, compose them somehow"), reproduced at 1440×900 on the Widgets page: the To do table ran past its card, its notes wrapped over 3–4 lines, it drew all 157 rows, and the page was 16,129 px tall (Step 1: 19,134 px), with Requests stretched to a 9,928 px empty block beside To do. `layout.mjs` passed both steps (601/601 and 1056/1058).
- **Root causes, all in the shell, so every widget had them:**
  - *Tables had no column rule.* The browser's automatic table layout shares the width by each column's longest content, so one long path (`example/w-stress-websocket-send/stress_websocket_send.eml.ml:1`) made Where 320 px, the notes got 160 px, and the table ended 65 px past its card inside `cds-table`'s own sideways scroller (in its shadow root, which is why the old "spills out of a tile" check let it pass).
  - *Nothing bounded a widget.* A table, a structured list, a contained list or an accordion drew every row (To do 157, Routes 46 files, Integrations' tool list), and a card had no height limit.
  - *Grid rows stretched their cards*: `.w-grid` cells kept the grid's default `align-items: stretch` and tiles had `block-size: 100%`, so every card in a row took the tallest one's height.
- **Fixes (shell, `Widget.elm`, `shell.css`, `elements/x_paged.ml`):**
  - *Pagination*, Carbon's data table pattern: more than 10 rows show 10 and a `sm` `cds-pagination` (10, 20, 50 per page) under them, for tables, structured lists, contained lists and accordions. The shell decides it; `x-paged` hides the rows outside the page and keeps the page while the widget's data changes (Elm owns the rows, the element only toggles `hidden`). So the palette's results and the consent card's arguments page too.
  - *Columns by content*: a column whose cells are all single words (names, paths, numbers, tags, statuses, buttons) is `w-fit`, one line at its content's width; a column with any phrase is `w-wrap` and shares the rest. A single word over 20 characters is cut at its start with Carbon's front-line truncation and the whole text as its `title` (`cds--text-truncate--front`, added to the theme from Carbon's own mixin), at most a fifth of the table (`cqi` of `.w-table`). Column titles wrap. Phrases break between words (`overflow-wrap: break-word`). `anywhere` let the table squeeze phrases to 50 px, and a floor of 6–8 rem pushed crowded tables past their cards; neither fixes a long identifier in a narrow column, which only stacking does.
  - *Cards keep their height*: `.w-grid` aligns to the start; only a row of plain tiles (KPIs) stretches. A card's body is bounded at 40 rem (`.w-card-scroll`, a region of its own like an embedded surface), a safety net that tables rarely reach now; dropdowns open with Carbon's `autoalign` so the bound does not cut their menus.
  - *Composition*: a widget embedded in a grid cell is drawn as a card titled with its panel's label, and a card drops its body's panel label when it repeats the card's title.
  - Tables with more facts than a half-width card holds stack the secondary ones under the main one instead of adding columns: Step 1's Incident (incidents, pods), Cloud (alarms, instances, zones), Traces (list, waterfall), Payments, Deploys, Inbox, History, Release, Integrations' tools and GitHubKit's workflow runs; Step 2's Route tests, Licences and Next steps. The root rules cannot fit seven tags and dates into 450 px, and `layout.mjs` now says which tables try.
- **`layout.mjs`, new checks** on every state and viewport of both steps: no card fills less than 40% of its height while a neighbour sets its row's height; no card is taller than 1.5 screens; no screen is taller than 4 (the Widgets gallery is exempt); no table cell ends past its card's edge or is cut by a sideways scroller; columns line up across rows and no text run wraps over 3 lines in a column under a third of the table while a column beside it is half again as wide. A data grid of six or more columns (Postgres rows, Stripe's payments and subscriptions, Flags) may scroll sideways instead, as Carbon's data table does, so those two skip it. A truncated text with its tooltip no longer counts as clipped. On the base commit (1338d98, before the data-grid exemption) the new checks fail: Step 1 2027 of 2070 (6 stretched cards, 9 cards over 1.5 screens, 17 cut cells, 10 squeezed or ragged columns, plus the known diff-wheel flake), Step 2 1135 of 1145 (Requests stretched to 9,928 px at 2% full beside To do, To do 7,240 px tall, the To do and Toolchain cells cut). After, with main merged (138 Step 1 widgets, 72 states): Step 2 1540 of 1541 (the one is the diff-wheel flake below) and 1497 of 1497 in the run before; Step 1 3201 of 3214 at worst over the last runs. What remains in Step 1 are tables of widgets merged from main this afternoon whose data holds a long identifier or many short facts (Datadog's log messages, CloudWatch alarm metrics such as `AWS/RDS · DatabaseConnections`, a structured list with a column of names at 1920 px); they need the stacking the other widgets got. The diff editor's wheel check fails now and then on main too.
- **Step 2 composed** (`demo/widgets/dream/0[1-4]-*.elm`, screens that embed the others): *Overview* (a Project status strip of Build, Tests and OCaml LSP tiles; Next steps; Hot spots and Libraries as large tiles; To do and Packages as compact paged tables), *HTTP* (Routes beside the Playground, which is now a card; Requests; Route tests), *Quality* (tests and the build watch side by side, Churn, Licences, Toolchain), *Codebase* (Modules, Where it is used, Types, LSP latency). The Widgets page still lists every widget.
- **New widgets and tools** (every capability a tool with a schema, reused by the palette, Auto and agents):

  | Widget | What it does on Dream | Tools |
  | --- | --- | --- |
  | Status | build state with errors and warnings, the latest test run, ocamllsp's calls and slowest p95, as three KPI tiles | `ocaml.ocaml_problems`, `tests.tests_discover`, `tests_runs`, `lsp.lsp_status` (feeds) |
  | NextSteps | goals from build errors, failing tests, FIXMEs and untested routes; "Give to agents" starts one through `Agents.startGoal`, which asks the consent card first | `ocaml_problems`, `tests_results`, `http_route_tests` (feeds), `workspace.grep`, `agents.start_goal` |
  | RouteTests | each of Dream's 163 routes with the tests that reach it (named after its example, or mentioning its path) and its handler file's churn; untested and busy first (25 have no test) | **`http.http_route_tests`** (new), `git.git_hotspots` |
  | Modules | a library's modules, the picked module's public interface (`.mli` outline) and the units that require the library | `ocaml.ocaml_describe` (now with each module's `.ml`/`.mli` in `sources`), `lsp.lsp_document_symbols` |
  | Licences | every package of the switch by licence family (138 permissive, 23 with a linking exception, 4 GPL), the ones that need a look, and whether the project uses each directly, for tests or transitively | **`ocaml.ocaml_licenses`** (new), `ocaml_packages` |
  | Churn | a heat map of the busiest files' commits per month | **`git.git_churn`** (new) |
  | TypeUsage | "where is it used": a definition's uses grouped by module, busiest first, after `dune build @ocaml-index` (ocamllsp finds uses across files only with the index; the setup now builds it) | `ocaml.ocaml_build`, `lsp.lsp_workspace_symbols`, `workspace.read_file`, `lsp.lsp_references` |
  | LspLatency | ocamllsp's round trips per method as they happen, a line per busy method, and the medians and p95s | `lsp.lsp_status` (feed) |

  Hot spots' bar chart drew one bar (a simple bar chart maps the group, not the key); it is a lollipop chart of one series now. Property tests: `git log --name-only` read back as days and files; an opam `license:` read as a string or a list and never from a description or a comment; `dune describe` gives each module its `.ml` and `.mli`; a route's needle is its path up to the first parameter.
- **`demo/check.sh`** took the first verdict, and a widget that imports an integration's module fails until that integration is up (then the host builds it again), so every Step 2 widget showed FAIL; it now takes the latest verdict and counts a failure after 20 s.
- **Left:** a recent-commits timeline with per-commit test status (old Dream commits do not build in the demo's switch without the patch), the build-error × blame view (Dream builds clean, so it would always be empty), an expect-test diff browser (TestRunner already shows the diffs).

## 2026-11-21 · Step 1 layout leftovers at the root; lazy widget cards
- **What was left.** On the base commit (0bb95cf) `layout.mjs` on Step 1 passed 3164 of 3170: the "no table cell is cut" check on the Widgets gallery (and the Explorer modal over it) at 1440, 1920 and 1280. The check prints only its first eight cells, all of them Datadog's log table, so it hid the rest: a probe of every table found 3 tables cut at 1920, 5 at 1440 and 12 at 1280.
- **Root causes and fixes:**
  - *A long token held its phrase column wide.* Phrases break between words only, so a phrase's narrowest width is its longest token: `20261118083500_posts_author_id_snake_case` in a log message, `pod_number_of_container_restarts` in an alarm's metric, `https://taxonomy.dev/api/posts` in Sentry's details. The shell now wraps a token over 20 characters inside a phrase in `.w-break` (`overflow-wrap: anywhere`), the same threshold as the single-word front truncation. Only that token may break anywhere, so a phrase is never squeezed below its ordinary words (the reason `anywhere` on the whole cell was dropped before).
  - *A grid nested in a card followed the window at 1920.* A card there is 47.5 rem wide, above the 40 rem at which the nested grid switched to md's mapping, so `Widget.grid [ ( 3, labels ), … ]` gave Gmail's labels a 130 px column, LaunchDarkly's side facts 231 px and Sentry's 195 px. The threshold is now 50 rem, the narrowest page at lg (66 rem less the 16 rem side nav), so a nested grid behaves as the same grid does on a page of the same width; pages are unchanged (they are at least 50 rem at lg).
  - *Five columns do not fit a half-width card at 1280.* Its table is 28 rem and each Carbon cell takes 2 rem of padding, so five columns leave 18 rem for content. Keeping the gallery half width only from xlg was considered and dropped: a card at 1312 px is barely wider, so it moves the problem instead of fixing it. The guideline now says three or four columns, and eleven widgets stack secondary facts the way the older ones do: Datadog logs (service · host under the message), CloudWatch alarms (metric under the alarm), EC2 (id · type · zone), Notion databases (plain and date properties under the title, status and select properties keep their columns), PostHog insights and funnels, in both PostHog widgets (description under the insight; from-the-previous-step and dropped-off under the conversion), Docker (image under the name), GitLab issues (`#iid · author` under the title, as GitLab lists them), Confluence search (updated under the page), Kubernetes workloads (namespace · age), Vercel domains (project under the domain). The product screens (`<Product>App`) are full-width pages and keep their columns.
  - After: Step 1 3170 of 3170, Step 2 1497 of 1497.
- **Lazy widget cards.** With 138 widgets `perf.mjs` sat at its budgets. Cards were already lazy (`x-lazy`, a 12 rem block until the card was in view), but the observer had no margin and the block was a blank of one height, so the page jumped as cards drew. Now (the standard pattern: an `IntersectionObserver` with a root margin, a skeleton of the remembered size, as `content-visibility`'s `contain-intrinsic-size: auto` does for rendering):
  - `x-lazy` takes the widget's id and its sight (`unseen` or `seen`). Unseen, it observes the card with its nearest scroller that overflows as the root (the place; not the card's own 40 rem body, which never overflows around a skeleton) and a margin of half that scroller's height, so a card mounts before it scrolls into view. One `IntersectionObserver` per scroller and one `ResizeObserver` serve every card; the scroller is looked up in an animation frame after the cards connect, so 138 cards cost one style and layout pass instead of one each.
  - The placeholder is Carbon's skeleton placeholder (`cds--skeleton__placeholder`) at the card's last measured height (the `ResizeObserver` keeps it per widget id while the card is drawn), or 32 rem before it was ever drawn (a typical card body; 16 rem revealed a row too many on the first pass). It has `content-visibility: auto`: Carbon's skeleton animates `transform-origin`, which runs on the main thread, and 90 offscreen skeletons cost about 200 ms of every second on the Widgets page.
  - Seen, the card stays mounted while the page is shown. Leaving the page drops the list of mounted cards (the DOM is gone anyway), so coming back mounts only the cards near the viewport, at their remembered heights. The comments button (`x-comments`, a Lit tag with a shadow root per card) comes with the widget: 138 of them were a third of the switch.
  - `perf.mjs` (budgets unchanged): before, initial load 193–323 ms (1000), switching to Widgets 115–137 ms (150), a round trip 12–26 ms (50) over the two baseline runs here; the last entry recorded 391–1012 ms, 20–158 ms and 8–134 ms. After, over five runs on a quiet machine: initial load 212–293 ms, switching to Widgets 93–139 ms, a round trip 4–21 ms with one run at 53 ms (a 3 s refresh of a mounted card landing in the window, the flake the last entry describes); during development, on battery with two other demos running, switching reached 155 ms once. Idle on the Widgets page: 0–1 ms of main-thread work per second, from about 200 ms with animated skeletons.
  - Property test (`pbt.mjs`, fast-check, mocked observers and frames): over any sequence of connects, disconnects, frames, intersections, resizes and reservations a card is revealed at most once, only after it was observed and before it left; it is observed by the observer of its scroller (one per scroller) or by none; its skeleton takes the last positive height measured for its widget id.
- **Other suites.** `integrations-native.mjs` (not run since the columns of about twenty widgets were rearranged and tables began to page) passed 497 of 506: four Vercel, one Stripe, two Kubernetes and two AWS checks. All were the test's: a row it looked for had moved to a table's second page (Vercel's environment variables, the Deploys feed, Stripe's payments), and a front-truncated name carries invisible direction marks (U+200E) that broke `name\s*value` patterns. The test now turns a paged table's pages as a person would and reads text without the marks; GitLab's issue pattern follows the stacked cell. Those blocks then passed (vercel 30/30, stripe 24/24, kubernetes 21/21, aws 17/17), and a full run after that 506 of 506. Every other e2e suite, `dune test` and `demo/check.sh` (161 widgets) pass.
- **Dartea:** `==` between a constructor with arguments and one without throws (R-D6 in the private request log); the shell compares places with `case`.
- **The diff editor's wheel check** (`code-diff`): not reproduced. It passed in every run here (three full Step 1 runs, one Step 2 run), and a probe that replays the Code states (split groups, a saved edit, the diff against HEAD) and wheels every scroll owner at the four viewports three times moved each owner each time. Left open as before: when it fails it names a `cm-scroller` that does not move within 1.5 s.

## 2026-11-21 · TeaIDE as an operating system (design, proposed)
- **The design is `docs/os.md`; nothing is built.** It answers the direction that the IDE layout of the visual research (private) is only a starter pack: everything on screen movable and editable, the workspace itself an Elm program, the core a kernel. It needs the author's answers in its section 22 before any phase starts; its section 20 is the proposed amendment to `spec.md`, which is not edited.
- **The shell becomes a compositor** (Wayland, Arcan): it owns live geometry, input, focus, the Carbon chrome catalog and a surface layer of native primitives (editor, terminal, diff, canvas, preview, kept in one keyed layer and positioned over their slots, as VS Code keeps webviews), so drag, resize, scroll, typing and tab switches never cross the wire.
- **The chrome is declared by a workspace program**: Elm layers (starter → team packs → role pack → project → person), each a pure `Context -> Desktop -> Desktop` composed in order (nixpkgs overlays, Emacs init files); behaviour with state lives in widgets the desktop places (xmonad and xmobar, VS Code contributions and extension code). Rules fire on events, never on re-evaluation (xmonad `manageHook`, i3 `for_window`). Hot reload; the last stack that compiled and evaluated keeps running when a layer breaks, then a fallback chain down to the starter, and `--safe` (xmonad's recompile, Emacs `-q`, Arcan's fallback script).
- **Defaults are code, the arrangement is data**: per-person placements keyed by view id over the program's defaults plus a geometry snapshot (VS Code view locations, JetBrains tool windows), committed once per gesture into the log; "Save layout as…" writes a layer (i3-save-tree, JetBrains layouts); never the whole model persisted (Eclipse's failure).
- **Rendering**: widget frames leave the persisted log for a display channel with versions, one unacknowledged frame per surface (Wayland frame callbacks, RFB), coalescing per animation frame, rendering from the wire JSON with per-node `Html.Lazy` so a one-leaf change costs its path, keys required on every list primitive (the Explorer bug of 2026-11-18), and hidden surfaces computing no view. Budgets are failing tests: 120 Hz drags with zero messages to the core, keystroke to paint under 16 ms with 120 surfaces mounted, 0 bytes of rendering in the log.
- **Reviewed or trusted user and team code is not compiled into the shell**: one execution, interpreted in the core; trust changes what a program may call, not where it runs. A sandboxed worker tier stays open behind a measurement (Figma's plugin model).
- **Kernel concepts mapped onto what exists**: a process table across widgets, agents, PTYs, LSP and DAP sessions, integration servers and programs, with an `os` integration and an Activity Monitor; capabilities as pack manifests compiled into narrowed call tables (teagent's micro-OS), consent at install and run time, permission diffs; a `Ref` namespace with URIs; presentations (CLIM), a per-person bus that replaces "the last one to switch wins", plumbing routes (Plan 9, Android intents), moldable lenses (Glamorous Toolkit); packs from git with a lock file; the journal as audit log.
- **AI-native with the invariant kept**: a model is picked on first launch; decisions are typed teagent programs; they apply themselves only when reversible with one undo, personal and within a pre-approved budget, and are proposed otherwise; every OS capability is a tool, enforced by a coverage test; without a model everything works deterministically.
- **Teams, onboarding, work objects, commercial seams**: shared org workspaces with role packs; onboarding as the flagship scenario (Step 3 on Dream); work objects integrated first and native later (events with LWW fields, Yjs for rich text, Markdown docs with live widget blocks, import from Jira and Notion); organization, seats, roles, policy, private catalog, metering from the process table, relay, headless runtime and audit export as interfaces now, without billing.
- **Requests:** R-D7 to R-D11 and R-T20 to R-T24 in the private request log.


## 2026-11-21 · Workspace OS decisions accepted
- **The author accepted every recommended answer of `docs/os.md` §22,** and its §20 amendment is applied to `spec.md` (§1, §2, §3, §4, §5, §8, §10, §11, §14, §15).
1. The inversion: the shell is a compositor, the chrome a workspace program, the canvas one layout.
2. Widget frames move off the log to the display channel; past widget content in the timeline needs snapshots, later.
3. During OS-1 and OS-2 the starter's chrome stays in the shell as data, until OS-3 moves it into the interpreted starter.
4. Trusted code is not compiled into the shell; it is interpreted in the core; a worker tier only if measurement asks.
5. The person's layer files live under `~/.config/teaide/` and sync through the network (`docs/network.md`, in progress).
6. Seats Full, Member, Guest; roles approver, builder, member, guest.
7. Native work objects are stored in the org workspace's git by default (JSONL with union merge).
8. Onboarding is Step 3 of the demo, on Dream.
9. Auto-applied model decisions: by default the person approves the budget for their own screen; the org sets the ceiling.
10. Order: OS-1, OS-2, OS-3, OS-8, OS-4, OS-5, OS-6, OS-7, OS-9; OS-5's least privilege lands before any third-party pack is installable.

## 2026-11-21 · Ask threads: events with global ids, shared through git, live through the feed
- **The problem** (from Cursor and VS Code, see the private threads research): chat history keyed by the folder's absolute path is lost when the folder moves, and nobody else can read it. TeaIDE had no chat at all: `agents.ask` was one question and one answer in the project log.
- **Names.** Ask threads are *conversations* in code and protocol (`core/chat`, `core/converse`, `conversation.*` commands, id kind `conversation`), so they never collide with `Collab.Threads`, the review comments anchored to a file span, widget or node. The UI and the `agents` tools say *thread*, as Zed and Cursor do. The two were not unified: a review comment is a mutable thread that resolves; an Ask thread is an immutable log of turns with settings beside it.
- **The model (`core/chat`, pure and property-tested).** A conversation is the set of its events (`Chat.Event`): `{id, conversation, time, count, author, change}`.
  - Ids are ULIDs (`Chat.Ulid`): 48 bits of milliseconds and 80 random bits; no machine mints another's.
  - `time`/`count` is a hybrid logical clock (`Chat.Stamp`): a new event is stamped after everything the store has seen, so an event written after reading a colleague's is always later.
  - Authors travel inline: `person {key, name, colour}` or `assistant {model}`. A person's key is the checkout's id (`checkout` in `.teaide/project.json`, a ULID made once, local, so it identifies the checkout as a replica) and their person id there (`p1`). Nothing is keyed by path or host.
  - **Origins, per worktree** (added at the author's request, so a thread can be opened per worktree as in Cursor's remote windows and Paseo): a thread's first event is `placed {project, worktree, branch}`. `project` is the project's identity (`project` in `.teaide/project.json`), derived once from the repository's first root commit (its committer time as the ULID's time, SHA-256 of `teaide-project/<hash>` as its random part), so every clone and every host computes the same id without a committed file; a folder without git history gets a random one. `worktree` is the folder the core runs in, relative to the main checkout (`.` for the checkout itself, `.teaide/worktrees/<goal>-<agent>` for an agent's, never absolute), and `branch` the branch checked out there (none when detached). The earliest `placed` counts. A fork is placed where it is made; migrated questions are placed in `.` on no known branch.
  - **Links to agent worktrees:** when a goal whose context names a thread launches, the thread gets `linked {worktree: .teaide/worktrees/<goal>, branch: teaide/<goal>}`, and one per part agent (`.teaide/worktrees/<goal>-<agent>`, `teaide/<goal>-<agent>`; the planner shares the goal's), written by the owner, once per place (the core follows the log, so links survive restarts). Links are published, so a colleague sees which agent branches a thread produced.
  - Ids, origins and links name no host and no absolute path, so the same thread is addressable as (project, conversation) from any host that holds the project, which the multi-host daemon and SSH access being built next need.
  - Turns (`said {text, context}`, `answered {reply_to, text, sources, tokens}`, `unanswered {reply_to, fault}`) only grow: the ledger (`Chat.Ledger`) is a grow-only set keyed by event id, merge is union, the order is (stamp, id). Union is commutative, associative and idempotent, so every replica that saw the same events shows the same threads.
  - Settings are last-writer-wins registers, the newest by (stamp, author key, id): `titled`, `shared`/`unshared` (published), and `pinned`/`unpinned`, `archived`/`restored` (this checkout's own: a colleague's archive does not empty your list).
  - Delete is a tombstone that counts only from the thread's starter (the author of its first question or fork); anyone else's delete is written as `hidden`, which never leaves the checkout. A shared thread its starter deletes disappears everywhere the sheet is pulled.
  - A fork (`Chat.Fork`) is a new thread whose first event `forked {source, through}` names the source and the turn, then a title, then a copy of each turn up to that one, each `quoted` with the turn it copies. The source is untouched; the fork reads alone when the source is private elsewhere.
- **Storage.** Every event goes to `.teaide/chat/journal.jsonl` (append-only, a torn last line cut on open). The folder is the *main checkout*: `Chat.Home.resolve` asks git for the common directory, so a core started in an agent's worktree (`.teaide/worktrees/…`) uses the same store. A shared thread is also a *sheet*, `.teaide/threads/<conversation>.jsonl`: one event per line, sorted by (time, id), always ending in a newline. Every line stands alone, so any union of two sheets is the CRDT merge; the reader (`Chat.Sheet`) also skips blank lines and git's conflict markers, so even an unresolved conflict imports right. `.teaide/threads/.gitattributes` sets `*.jsonl merge=union`, so git merges concurrent appends without asking.
- **Git ignore.** `.git/info/exclude` now holds `/.teaide/*` and `!/.teaide/threads/` instead of `.teaide/` (written when a goal starts and when a thread is shared; an old `.teaide/` line is replaced), so sheets can be committed and the journal, log, worktrees and caches cannot. `demo/run.sh` writes the same lines.
- **Import.** On open and whenever a sheet's size or time changes (checked every 2 s), unknown events are journaled. Importing twice adds nothing; moving the folder changes nothing, since nothing refers to the path.
- **Index.** `Chat.Index` is built in memory from the live threads whenever the store grew, and asked by `agents.threads {query}`: every word of the query must start a word of the title or a turn; a title match ranks first, then the newest. Deleting it loses nothing; no SQLite (a binary file in the repository is the thing git cannot merge, and the in-memory index is fast at Ask's scale).
- **Live collaboration.** Person-authored writes travel over `/collab/feed`, where the token names the author, exactly like comments: `conversation.ask {question, context}`, `conversation.reply {conversation, text, context}`, `conversation.fork {conversation, turn}`, `conversation.set {conversation, setting}` (`title`, `pin`, `unpin`, `archive`, `restore`, `share`, `unshare`, `delete`). The feed answers `conversation.started {conversation, turn}` to the asker and sends every published event as `conversation.recorded {conversation, event}` to everyone. The same commands on `/ws` get `wrong_channel`. Browsers read threads through the `agents` sources (`threads`, `thread`), which refetch whenever the log or the store grows, so a guest's turn shows in the owner's open thread within a second. Presence is the existing awareness: the thread modal sets `here.item` to `conversation:<id>` and shows `x-watchers` for it.
- **The shell reaches the feed through the page.** `collab.js` owns the feed socket, so `Main.elm` sends a conversation command as `browser {action: "feed", command}`; `connect.js` dispatches it as a window event that `collab.js` sends, and `collab.js` hands `conversation.started` and conversation problems back the same way, as an ordinary reply frame. No new port, no second socket.
- **Redaction before git.** `Chat.Redaction.published` replaces every secret the core knows wherever it occurs in any string of an event, also split across lines or JSON-escaped, then refuses the event if anything token-shaped remains (GitHub, GitLab, Slack, Anthropic, OpenAI-style, Stripe, AWS, Google, npm and bearer tokens, JWTs, PEM private keys). The secrets are `Integration.Hub.secrets`: the credentials of every configured integration (environment or Keychain, bearer tokens, OpenAPI tokens, stdio `env` entries named like tokens, OAuth grants' access, refresh and client secrets) and every environment variable named like a token (`…TOKEN`, `…KEY`, `…SECRET`, `…PASSWORD`, `…PAT`, `…CREDENTIAL`). Sharing is refused with `secret_left {conversation, shape}` while anything token-shaped remains; on an already shared thread such an event is held back from the sheet and stays local.
- **Continuation without teagent changes.** A follow-up starts a new read-only Ask session whose task begins with the earlier turns (`Chat.Recall`: each turn cut to `Assist.Context.item_cap`, all to `total_cap`, newest kept, on UTF-8 boundaries) in a `<conversation>` block. `question.asked` gained `conversation` and `turn`, so the steps of each question show under it and a notice about an answer opens its thread. The replay provider matches a follow-up by a piece of its own text, as before.
- **Commits.** "Make it a goal" puts the thread into the goal's context (`{kind: conversation, conversation}`, a new `Assist.Context` item that reads the recalled transcript), and every commit an agent of that goal makes carries a `TeaIDE-Thread: <id>` trailer, merged into the goal branch with it. `agents.thread {commit}` lists the threads a commit names; a shared one opens on any checkout that pulled it.
- **Migration.** On start, every `question.asked` without a conversation becomes a thread of its question and its answer or failure (`Chat.Migration`). Ids are derived from the checkout's id and the question's (SHA-256 as the ULID's random part), so running it again on every start adds nothing.
- **Tools** on the `agents` integration (schemas, palette, Auto, widgets, agents): reading `threads {query?, state?, limit?, worktree?, branch?}` (`state`: current, pinned, archived, shared, all; `worktree` and `branch` keep the threads started in or linked to that worktree or branch; every row carries `starter`, `origin {project, worktree, branch}` and `linked`, and the answer lists every worktree with threads as `places`), `thread {thread? | commit?}`, `export {thread}` (Markdown); changing `ask {question, context?}` (now the first turn of a new thread), `reply {thread, text, context?}`, `fork {thread, turn}`, `rename {thread, title}`, `pin`, `unpin`, `archive`, `restore`, `share`, `unshare`, `delete` (each `{thread}`). Changing tools ask the consent card from widgets and agents, as `ask` did. Tool calls write as the owner; only the feed knows who else is typing. Problems: `conversation_not_found`, `conversation_gone`, `turn_not_found`, `turn_empty`, `turn_too_long`, `title_empty`, `title_too_long`, `context_refused {error}`, `secret_left`, `threads_unwritable`.
- **Shell.** The Ask modal is the thread: each question under its author's Carbon colour tag, the steps its session took, each answer with its sources and a ghost "Fork from here", a low-contrast error notification for an unanswered one, `cds-inline-loading` while a session answers, a Shared or Private tag, who else is in the thread (`x-watchers`), a follow-up field (Enter sends), footer Close and "Make it a goal". The history is a Carbon header panel (`#threads-panel`, like Notifications), opened from a header global action (`recently-viewed`), a ghost "Threads" action in the Agents page header and the palette command "Show the Ask threads": a `sm` search, a `sm` content switcher (Recent, Pinned, Shared, Archived), a `sm` dropdown of the worktrees with threads ("main in the main checkout", "teaide/g3-a5 in .teaide/worktrees/g3-a5"), a `sm` contained list whose rows hold the title, a pin icon, a teal Shared tag, time · who started it · turns, where it started and how many agent worktrees it is linked to, the authors' `cds-user-avatar`s, and an overflow menu (Rename, Pin/Unpin, Archive/Restore, Share through git/Make private, Export as Markdown, Delete); an empty state when there is nothing. Rename is a small modal, Delete Carbon's danger modal, Export downloads the Markdown (`connect.js` makes the blob link). The thread modal says where the thread started and which agent worktrees worked from it. `demo/widgets/75-Threads.elm` is the same history as a widget (search, a worktree dropdown, list with where each started, avatars and the Shared tag, overflow menu, the picked thread as a conversation with a follow-up field), so it can be embedded anywhere, such as next to a diff on a screen.
- **Demo.** `demo/agents/taxonomy.json` gained two follow-ups to "GET /api/posts fail" (which other routes filter on `authorId`, how to regenerate the Prisma client) and a `threads` section: a pinned three-question thread about demo sign-in, two older ones (one archived, one linked to an earlier goal's agent worktrees), all placed in the main checkout on `main` of the demo project's identity, and a shared thread with a second author, Maya Chen, whose follow-up came from her checkout. `demo/agents/threads.mjs` writes them into the scratch copy (the journal, `project.json`, the sheet) and `run.sh` commits the sheet as Maya, so Step 1 opens with history and a thread that came through git.
- **Found in Dartea:** two `class` attributes on one element keep only the last (Elm merges them); worked around by one class string. Asked as R-D12.
- **Not done, with reasons:** guests on a live session see private threads too, as they see the whole log (private means not published to git; per-person reads need a person on `/ws`, the known "guests have the owner's rights"); unsharing removes the sheet here but cannot recall copies colleagues pulled; an event held back by redaction leaves a gap in the shared sheet; steering a running agent, forking an agent's session and resuming after a restart need teagent (R-T12 to R-T14); the Code screen's diff does not yet show the thread a commit names (the tool does).
- **Tests:** `test/pbt/chat` (qcheck): ULIDs read back, clocks only move forward, merge is commutative, associative and idempotent over three simulated machines and any arrival order, every register is held by its latest writer, a sheet reads back sorted and once each, `git merge-file --union` and a conflicted merge of two sheets read back as the CRDT merge, importing is idempotent and survives reopening, a published sheet never holds a known secret (UTF-8, quotes, split across lines, in context), token shapes are refused, a fork copies exactly the prefix and leaves the source alone, recall keeps a suffix within the caps on UTF-8 boundaries, migration is idempotent. `test/e2e/threads.mjs` (replay): the seeded history, the shared sheet and the migrated question; ask and two follow-ups (the follow-up's prompt carries the earlier turns); fork; search, rename, pin, share (the sheet, its order, the ignore rules, `merge=union`), export, archive; redaction and the token refusal; two people in one thread with presence and a live turn published under the guest's name; another machine's sheet imported; the folder moved and the core restarted with every thread intact; migration not repeated; the project's identity derived from the first commit; a new thread's origin; a goal from the thread linking it to the goal's and each agent's worktree; filtering by worktree and branch in the tool and the panel; `places`. The property tests also cover origins (the earliest `placed` wins, links are a set) and that a place is never absolute.

## 2026-11-21 · The network: an interpreter fabric, spaces with one authority, capabilities across nodes
A design, not built; the whole of it is `docs/network.md`. It builds on `docs/os.md` (accepted) and on the per-machine daemon being built now.
- **A node is a machine's `teaide` daemon** (one per machine, many projects). `teaide remote user@host` is the first link between nodes:
  - a person's own daemons sync over that SSH connection, so no daemon listens on the network;
  - only hosted fabric nodes and org relays get TLS listeners.
  - The cloud runtime is os.md's headless daemon (`teaide serve --headless`) on a node that stays up.
- **Interpreters, not machines** (the user's constraint). Computation on the network is the interpreted kinds of os.md's process table: `Agent`, `Question`, `Decision`, `Widget`, `Desktop`.
  - There are no VMs, microVMs, containers per user or machines per node, and we never sell them.
  - The interpreter is the sandbox: no ambient authority, budgets per process (os.md's steps, tokens and call rate, plus slices, retained heap and depth), and preemption at step boundaries through an OCaml 5 effect. Precedents: BEAM reductions, EVM gas and wasm fuel; Cloudflare Workers isolates as the contrast.
  - A misbehaving process is killed at its next yield (os.md's `Terminate`), and its neighbours share nothing mutable with it.
  - A "personal twin" is your processes living on a fabric node.
- **Native work is not interpreted.** Compilers, test runners, language servers and third-party stdio MCP servers stay pinned to a node the code's owner runs: their laptop, their own server or their CI.
  - They run under OS confinement: Seatbelt on macOS; bubblewrap with seccomp and Landlock on Linux. teagent's contained shell already does this.
  - A call from the fabric is a content-addressed action (the Bazel Remote Execution API's model). The hosted fabric never runs native code, and a node that offers toolchains under our operator does not certify.
- **One binary, four services** (processes, authority, toolchains, relay). The laptop, a home node, an org relay and a fabric node differ only in what is switched on.
- **Spaces with one authority.** Personal, team, org and shared spaces are per-space logs of signed events with ULID ids and hybrid clocks, as Ask threads (`core/chat`) already have, plus an author chain per replica for state-vector sync.
  - Each event kind declares in the schema whether it is **commutative** (folds anywhere, merges offline: comments, os.md's `layout.committed`, layer file versions, native work object events) or **sequenced** (takes effect at the position the space's one authority gives it: review decisions, consent answers, membership, grants, access).
  - The authority checks `Os.Org.allows` before placing an event that needs a right.
  - Precedents: Figma's server per document, Durable Objects, AT's PDS. Sync is y-protocols' state-vector handshake applied to logs, and a node holds only the spaces it is in.
- **What syncs where, following os.md's accepted decisions:**
  - The person's layer files under `~/.config/teaide/` and their arrangements sync across their daemons through the personal space. Two heads of a layer become a "merge your layer" proposal.
  - Native work objects stay in the org workspace's git as JSONL with a union merge, and the relay carries them live between commits.
  - Widget frames stay on the non-persisted display channel and are never replicated; a daemon may forward a surface to its own compositor.
  - Programs, trusted or not, are never sent to a browser.
- **Messages, not state, for shared Live programs** (Croquet's reflector is the space's authority). Effects run once, on the lease holder, and their results become messages.
  - Time and randomness are journaled host calls (R-T23, R-T32), float kernels must be bit-identical, and replicas compare model hashes.
  - The workspace program needs only its layers and arrangement synced: each daemon evaluates the same desktop.
- **Durable execution by replay** (Temporal; teagent's `--replay`/`--resume`). A movable process is a code hash, an image and a journal, named by its `process.spawned` event so it keeps its name when it moves. Memory images are never shipped.
  - Resident widgets restore from os.md's image-like snapshots plus their journal (R-T33). OnDemand widgets come back by `init`.
  - A lease per process with a fencing term keeps one node performing its effects, and `Irreversible` and `Egress` calls confirm the lease first.
  - In-doubt effects after a crash retry with an idempotency key or ask the person.
- **Object capabilities across nodes** (E, Spritely Goblins and OCapN): live references in CapTP sessions, macaroons for sturdy grants, and a revoker per grant held by its minter.
  - `Cap.t` is the network form of os.md's grants, checked again at the host on every exercise against `Os.Policy`.
  - Consent `once`, `always` and `deny` become a capability with `Uses 1`, a capability bound to the process, and no capability. os.md's access requests mint a capability on the approver's Allow.
  - Decision budgets are `Spend` caveats the person mints under the org's ceiling. Revoking an org's root is the kill switch.
- **Addresses.** `teaide://<space>/<ref>` is os.md's `teaide:<ref>` with a space as authority, plus `teaide://p.…`, `n.…`, `s.…` and `c.…` for people, nodes, spaces and code.
  - They designate and never authorize.
  - Code moves by BLAKE2b-256 hash; packs are already pinned by commit.
- **Commercial seams, no billing.** `Payer.t` is new. os.md's `Os.Meter.sample` gains payer, node, resident word-seconds, steps, exercises, stored and relayed bytes. `Node.operator` takes the place of `Os.Runtime.t`, and `Os.Transport.t` gains SSH.
  - We sell living processes: resident process-hours, fuel, storage and relay. The unit economics compare them against a machine per user.
- **Phases** build on the daemon and on os.md's OS-2, OS-5, OS-6 and OS-9:
  - N0: groundwork on one daemon. N1a: a self-hosted home node over `teaide remote`. N1b: the hosted fabric. N2: a team space on an org relay. N3: capabilities between people. N4: federation and end-to-end spaces.
  - qcheck properties: convergence under partitions, deterministic replay of Elm, migration equivalence, fencing, the capability laws, budget isolation, layer files converging, work objects merging through git, the authority enforcing roles, retention keeping audit events.
  - Demos: the laptop closes and the review waits in the morning; a teammate's agent asks mine through a capability; a new hire's home node and Welcome pack, across machines.
- **teagent requests R-T30 to R-T36** (the private request log): preemption, metering of memory, depth and kernel cost, deterministic kernels, a journal and snapshots for live programs, a module digest, sessions over a git tree, a host-answered shell. R-T14 (resume) becomes blocking for N1.
- **The author's decisions on its open questions** (same day; `docs/network.md` section 15.2):
  1. Topology approved: one authority per space, hub and spoke per org relay, federation later.
  2. Without a home node, the laptop is the personal space's authority (free tier). A home node, self-hosted or ours, gives full multi-device use.
  3. Agents follow the person by default. They hand off to the home node when the laptop sleeps, if there is one; otherwise they pause and resume from their journals.
  4. Overnight toolchain work defaults to the owner's CI when one is configured. We never run build machines.
  5. A hosted home node may hold the person's model key and integration tokens after one explicit consent. They are encrypted at rest and revocable at any time, and an org or enterprise policy can forbid it.
  6. OCapN's model now, with our own JSON wire format; Goblins interop later.
  7. Self-certifying person ids plus org SSO now; DNS handles later.
  8. Pricing units: process-hours, fuel, storage and relay. Free quotas are decided before launch.
  9. A self-hosted multi-tenant fabric is part of the Enterprise licence.
  10. End-to-end encrypted spaces come in N4, not in the first team release.
  11. Retention: audit events (decisions, consents, grants, membership) forever; verbose process journals 90 days; both configurable per org.
  12. Personal agents are invisible to the team unless shared.
  13. The hosted fabric is Linux only.

## 2026-11-21 · TeaIDE from a phone: device pairing, Web Push, the Mobile arrangement
- **Why a phone.** The loop is "agents write, people decide", and a decision does not need a computer: the phone is where a person approves, answers and steers while away from the laptop. Details and the threat model are in `docs/collaboration.md` ("Phones and tablets").
- **Pairing, not the launch link.** The owner opens Phones and tablets (the `mobile` header action), and the core mints an offer: 8 symbols of Crockford's base32 (40 bits, typed case-blind, dashes and O/I/L forgiven), valid once for 5 minutes, shown as a QR code (`qrc`, ISC, as an SVG data URI) of `<origin>/#pair=CODE`. The code travels in the fragment, so no request line, proxy or log ever carries it, and the page drops it from the address bar at once. The device names itself and taps Pair (a link preview cannot spend the code); `POST /pair` answers with a credential of its own: `tdc_` and 64 hex digits, minted so that it never equals or contains the launch token, set as an `HttpOnly; SameSite=Strict` cookie (`Secure` over HTTPS). The core keeps only its SHA-256 fingerprint in `.teaide/devices.json` (0600); who paired and who was revoked is in the log (`device.paired`, `device.revoked`). Typed refusals: `pairing_code_unknown`, `pairing_code_used`, `pairing_code_expired`, `pairing_locked` (five wrong codes in a row withdraw every live code), `pairing_unsaved`, `device_unpaired`, `credential_revoked`, `device_unknown`, `device_only`.
- **A device is a principal.** The server resolves every request to the launch token, an invitation, or a paired device by its cookie, so `/ws`, `/collab/*` and terminals accept a device without a token in any URL; a device acts for the owner (the relay vouches the owner for it). Only the launch token pairs; a device may revoke itself (`/unpair`, or `device.revoke` with its own id); revoking resolves a promise that closes every socket the device holds. Align with `docs/network.md` §9.1 when device keys land: the cookie becomes a device key, enrolment by code or QR stays as it is, events get signed by the device.
- **Reach.** The link uses the opted-in HTTPS origin (`TEAIDE_ORIGIN`, Tailscale Serve) when there is one; else `TEAIDE_LAN=<private IPv4>[:port]`, a second listener that admits only pairing and paired devices (never the launch token or invitations), plain HTTP and so warned about in the modal; else the loopback address, with a notice that only this computer can open it. `TEAIDE_LAN` refuses addresses outside 10/8, 172.16/12, 192.168/16 and 100.64/10. **Changed 2026-12-20:** an invite link is never a loopback one: with no address another computer reaches the core makes no link (`invite_unreachable`), and the Wi-Fi listener admits invite links too (its consent says so).
- **PWA.** `manifest.webmanifest` (standalone, `start_url` `/#/inbox`, g100 colours), icons drawn from Carbon's `cafe` glyph by `shell/kit/icons.mjs` (192, 512, maskable, Apple's 180, a 96 px monochrome badge), Apple's meta tags, and `sw.js`, registered only by a paired device in a secure context: network first for the shell's files (page, scripts, styles, fonts, icons), never data (`/device`, `/pair`, the log over the WebSocket). iOS installs from Safari's Share menu; Android Chrome offers Install over HTTPS.
- **Web Push** (`core/push`, `core/outbox`). VAPID (RFC 8292, ES256) and RFC 8291 `aes128gcm` with `mirage-crypto`, `mirage-crypto-ec` and `mirage-crypto-rng` (ISC and MIT; nothing hand-rolled); the RFC's own example is reproduced byte for byte. The VAPID key lives in the macOS login Keychain (account `push-vapid`) or, without one, in `.teaide/push/vapid.key` (0600); `TEAIDE_VAPID_STORE=file` forces the file. Subscriptions are allowed only for the known push services (FCM, Mozilla, Apple, Windows), so a client cannot make the core post to an arbitrary address, and the request follows no redirect (`Http.request ~redirects:Stay`). The outbox follows the log and pushes, per paired device and per its own notification choices (viewer `device:<id>`), what `agents.notifications` already folds: a question, a consent, a diff, a conflict (urgency high), an agent failing, a goal ending, an answer; a gone subscription is dropped (`push.unsubscribed {ending: expired}`), as is a revoked device's. `push.test` sends a test notification. iOS gets Web Push only in a Home Screen app on 16.4 or later, which the device page says.
- **The Mobile arrangement: Carbon's UI shell, not a bottom tab bar.** A touch screen or a window narrower than md gets the arrangement (`?arrangement=` overrides). Carbon documents the header with a hamburger and the side nav as an overlay for small screens, and has no bottom navigation; a fixed bottom bar also fights iOS Safari's own bottom toolbar and the home indicator. GitHub Mobile's and Linear's triage is kept where it matters: the inbox (the review queue) is the landing page and the header's Inbox and Notifications actions carry their badges, one tap from anywhere. Pages: Inbox; an item as a page of its own (question options, the consent card with Allow once, Always and Deny, a conflict, a diff); the diff's files, each as a unified diff (Myers' line diff in `Unified.elm`, drawn by `Patch.view`) whose lines wrap so the page never scrolls sideways, line comments that go to the agent with Ask for changes (GitHub Mobile's pending review); Goals and agents; Threads (the Ask threads, opened in the thread modal with its follow-up field); Start a goal with Goal or Ask and context picked by touch (the composer's @-mention sources in a search page); Notifications; Widgets as one lazy column; widget screens; This device (push, which notices, Unpair). Decisions sit in a sticky action bar like Carbon's modal footer; browser history follows the pages, so the system back gesture works. The phone follows the system's light or dark appearance with Carbon's g10 and g100 (`?theme=` overrides).
- **Touch instead of hover.** Diff line numbers are visibly links on touch (hover revealed them before); long-pressing a symbol in an editor with language features peeks its definition (`elements/js/press.js`), where ⌘/Ctrl + hover and ⌥F12 do it with a mouse; the file portal gained a Send for review button, since ⌘S needs a keyboard. Phones read code and edit it simply: the portal is read-only until Edit.
- **Widgets and screens on a phone** keep their own composition: cards stack in one lazy column, every table scrolls sideways inside its card below md (Carbon's data table on small screens), page actions wrap under the title, and dense controls (`sm`/`md` buttons, overflow menus, searches, chart toolbars) grow to Carbon's 48 px touch size inside the arrangement only. The 16 px page edge holds below md, where Carbon's grid has no margin.
- **Composable.** The arrangement is `Mobile.elm` with its own model and messages, `Phone.elm` (the device's standing and the pairing page) and `Devices.elm` (the owner's modal); `Main` only routes to it, and each page (`Mobile.inbox`, `item`, `change`, `goals`, `threads`, `compose`, `picking`, `alerts`, `settings`) is a public function a pack can compose. CSS is `shell/www/mobile.css`, scoped to the arrangement. Pages are composed of the shell's Carbon parts, so the arrangement can become a workspace pack once packs land.
- **Tests:** `test/pbt/devices` (11 properties: one use per code, expiry, replaced codes, codes typed any way, malformed input, revocation removes exactly one device's access, the credential never is or contains the launch token even when the first draw would, nor a code, lock-out, fresh device ids, the ledger restores holders and keeps no credential), `test/pbt/push` (17: RFC 8291's example, round trips, VAPID, the allow-list, the key file, delivery outcomes), `test/e2e/mobile.mjs` (iPhone 15 and Pixel 8 on Chromium with touch: pairing by QR link and by a typed code, refusals, the cookie, the fingerprint file, push subscribe and a test push decrypted from a fake push service, a goal with picked context, a push of the question delivered to the service worker over CDP, question, consent, a diff read, commented, sent back and accepted, an Ask thread, notifications, revocation cutting the socket), and `TEAIDE_LAYOUT_MOBILE=1 node layout.mjs` (every page at 390×844, 360×800 and 768×1024 with the layout rules plus touch targets of at least 44 px; diff line numbers and inline links are exempt).
- **Results** (2026-11-21, after merging main): `dune test --force` green; `mobile.mjs` 69/69; `layout.mjs` 2906/2906 on the workbench and, with `TEAIDE_LAYOUT_MOBILE=1`, 2053/2053 over 57 states of the Mobile arrangement at 390×844, 360×800 and 768×1024; `demo/check.sh` 162 widgets OK; `collab.mjs` 28/28, `assist.mjs` 48/48, `agents.mjs` 31/31, `gallery.mjs` green.
- **Not done:** Carbon's modal on a phone is full width but only as tall as its content (the container is in its shadow root without a part), so the thread, the portal and the owner's modal sit over the dimmed page; the portal on a phone has no language features (no hover, no peek), since `Widget.Editor` has no `assist`; collaboration presence starts on a phone only after pairing in the same page load; the LAN listener's port changes with the core's unless `TEAIDE_LAN` names one; the iOS Home Screen app keeps its own cookies, so pair from inside the installed app (type the code); charts and the editor keep their dark palettes in g10.

## 2026-11-21 · The `teaide` CLI, one daemon per machine, remote projects over ssh (gaps L1, L2, L5)
- **One daemon per machine and person, as a supervisor of per-project cores** (`core/node`, library `teaide.node`; `teaide daemon run|start|stop|status|attach`). The daemon keeps the registry of open projects, starts a core per project as its own process (the same binary, `teaide core FOLDER`), restarts a core that exits (at most five times in ten minutes), and answers the control protocol on a Unix socket (`$TEAIDE_HOME/run/daemon.sock`, 0600 in a 0700 folder; a lock file keeps it single). Why not one process with many workspaces:
  - the project's toolchain is applied with `putenv` for the whole process (`Toolchain.apply`), so two projects with different opam switches cannot share one process; telemetry and the hub's integration processes are per process too;
  - a crash, a stuck Lwt loop or a runaway language server takes down one project, not all of them;
  - the cost is memory: one OCaml runtime per open project (tens of MB), small next to its language servers, which exist per project anyway.
  - Align with `docs/network.md`: this daemon is the node. Its process table across projects is today the union of its cores' (each core already knows its own); a node identity and services come with N0.
- **Security stays per project.** Each core keeps its own random port, launch token and `Origin` check; the daemon only learns them from the core's first line. Nothing listens beyond 127.0.0.1. `node.open` hands the other project's owner link to whoever holds this project's socket, guests included, which is no wider than the terminal a guest already has (`docs/collaboration.md`: invite only people you would let type in your terminal).
- **The registry identifies a folder by device and inode**, with its real path for display: a symlink to an open project is the same project, a moved folder keeps its id and core (`Registry.open_` answers `Added`, `Known`, `Moved` or `Replaced`), opening and closing are idempotent, ids `p<n>` are never reused. The daemon saves the registry, its cores (pid, port, token, 0600) and its hosts; a restarted daemon adopts cores that still answer on their port and token, so `teaide daemon stop --keep-cores` (used when a remote is upgraded) loses no running agent.
- **The CLI is thin** (`core/bin/verbs.ml`): every project verb is a `tool.call` (or a protocol command for `send` and `permit`) that the daemon makes on its own WebSocket to the core, exactly as the shell does. Verbs follow Paseo's (#72–76): `open`, `close`, `ls`, `run`, `attach`, `logs`, `wait`, `stop`, `send`, `permit`, `threads`, `thread`, `usage`, `remote`, `hosts`, `disconnect`, `version`, `bundle`; `--json`; typed exit codes from the error codes (`docs/dev.md`). `teaide run` is headless: `agents.start_goal`, `agents.wait` until the goal ends (or stops at the person: exit 7, unless `--wait-person`), then `agents.timeline` as JSON. `send` to an agent waits for `agents.tell` (R-T12) and answers `unsupported` until then. `Cli.parse` is strict (unknown flags, bad ids and values are refused, never guessed) and `Cli.arguments` prints any command back.
- **Remote over ssh** (`teaide remote`, the Projects view's Connect; Cursor's Remote-SSH and Paseo's SSH transport as precedents). The local daemon runs the system `ssh` binary, never a library, and never sees a password (`BatchMode=yes`):
  - a ControlMaster per host (`ssh -M -N -S <run>/h<hash>-<n>`, a socket of its own for each connection, `ServerAliveInterval=5`), so the person's config, agent, ProxyJump (`--jump` adds `-J`) and `known_hosts` apply; an unknown key is the typed `host_key_unknown` until the person checks it or passes `--accept-new` (ssh's own accept-new);
  - install: `uname -sm` and the remote's `current/MANIFEST`; a different build of the same platform is streamed as a tar (`tar -h` of the bundle: `bin/teaide`, `bin/teaide-mcp`, `www/`), checked file by file with `sha256sum -c` or `shasum -a 256 -c`, moved into `versions/<build>` and pointed at by `current`; the manifest read back must hash to the build. Another platform takes a bundle made there (`teaide bundle`), else `binary_mismatch` says how;
  - the control channel is `ssh … exec $SHELL -l -c 'env … <home>/current/bin/teaide daemon attach'`: the login shell gives the remote's PATH (node, git, opam), `attach` starts the remote daemon detached (setsid, its own log) if none runs, and bridges stdin and stdout to its socket. Lines before the daemon's hello (a chatty login shell) are skipped; a protocol mismatch is `binary_mismatch`; an older remote daemon than the build just installed is stopped with `--keep-cores` and the new one adopts its cores;
  - requests to a host go through `Link`, a pure reconnect state machine: requests wait while the link is down, every unanswered request is sent again on each new connection, the remote daemon answers a repeated id from its first run (deduplication per link session), each answer reaches its asker once; backoff 0.25 s doubling to 10 s; `host_key_*`, `auth_failed` and `binary_mismatch` abandon the link with that answer;
  - the browser stays local: each remote project gets a loopback port here (`Proxy`) carried by an ssh forward to a private Unix socket (`ssh -O forward -L <run>/f….sock:127.0.0.1:<core port>`). The proxy rewrites `Origin` from its own origin to the core's, after refusing any other origin, so the remote core's token and origin checks are unchanged. The local port survives ssh drops; the shell's socket reconnects to it once ssh is back;
  - agents, language servers, terminals and toolchains run on the remote; a dropped connection leaves them running (the remote daemon and its cores are detached from the ssh session). Errors: `ssh_failed`, `host_unreachable`, `host_key_unknown`, `host_key_changed`, `auth_failed`, `binary_mismatch`, `install_failed`, `checksum_mismatch`, `daemon_unreachable`.
  - Align with `docs/network.md` §3.0: this ssh link is the first carrier between a person's daemons, and no daemon listens on the network.
- **The `node` integration** (`Node.Served`, hosted by every core like `agents`): `here`, `hosts`, `projects {host?}`, `worktrees {project?, host?}` (the main checkout, each goal's and agent's worktree from `git worktree list`, with branch, changes against the main checkout, the goal or agent from `agents.goals`/`agents.agents`, and the Ask threads started in or linked to it from `agents.threads {worktree}`), `thread {thread, project?, host?}`, `open`, `close`, `connect`, `disconnect`. Another project's or host's answer is asked of that project's core through the daemons, so the view never depends on another core's internals.
- **The Projects view** (`shell/src/Hosts.elm`, a side-nav place; Carbon tree view, structured list, data tables, text input, checkbox): hosts → projects → worktrees → threads and agents. A project opens in a new tab (remote ones through their local port); a worktree shows its branch, goal or agent, changes (files open in Code for this project), a terminal opened in it (`terminal.pty_open {cwd}`), and its threads, which open in the conversation. `Main.elm` gained the place, a message, the `hosts:` call prefix and three orders (navigate, open a file, open a thread); `connect.js` opens `http(s)` links from the `browser` port in a new tab. Carbon's `cds-tree-node` renders the slot for its children only if it had children when it was connected, so every host and project node starts with a placeholder child ("Reading projects…") that its real children replace.
- **Tests:** `test/pbt/node` (qcheck): destinations print and parse back (users, names, IPv4, bracketed IPv6 with zones, ports, absolute, `~` and relative paths, ssh config aliases), with written forms and refusals (`-oProxyCommand=…`, `@box`, bare IPv6); every command line round-trips, also with flags in any order and as `--flag=value`, and bad ones are refused; the registry on a real file system under random mkdir, ln -s, mv, open and close; the link never loses a pending call, never runs one twice and answers each once, under drops, failed dials, lost and repeated answers; an abandoned link answers every waiting and later call once. `test/e2e/remote.mjs`: see `docs/dev.md`.
- **Results** (2026-11-21, after merging main): `dune test --force` green (8 node properties among them); `remote.mjs` 39/39 through real ssh to a user-mode sshd (host key refused then accepted, ProxyJump alias, install with checksums, LSP hover and a terminal on the remote, a goal from an Ask thread, the ssh master killed and sshd stopped mid-goal, a call made meanwhile answered after the reconnect, the goal going on, worktrees and the agent worktree's thread in the Projects view, the local view listing the remote host and opening its project), and 35/35 on the stdio fixture; `agents.mjs` 31/31, `orchestra.mjs` 35/35, `collab.mjs` 28/28, `terminal.mjs` 51/51, `editor.mjs` 62/62; `demo/check.sh` 162 widgets build.
- **Open:** a remote core that restarts gets a new port and token, so its tab needs the new address (the proxy follows the port; a stable token would need the core to take one from the daemon); invite links minted by a remote core name its own port; per-project memory is not yet metered; the Projects view has no mobile layout of its own; Windows is not supported (Unix sockets, `uname`, POSIX shells).

## 2026-11-21 · Workspace packs: the Classic IDE as runtime Elm (OS-1 with the starter)
The look of the visual research (private) is not compiled into the shell: it is a **workspace pack**, Elm the core interprets like any widget, and the shell is its compositor (`docs/os.md` §1–4). The built-in screens stay the default; `?workspace=classic-ide`, or the palette's "Switch workspace: Classic IDE pack" (remembered per browser), runs the pack instead, and "Switch workspace: built-in screens" goes back.
- **Where packs live.** `packs/<name>/*.elm` in the TeaIDE repository for the packs TeaIDE ships (`teaide core --packs DIR`; the default is `_build/default/packs`, which dune copies; `demo/run.sh` passes the source folder, so saving a pack's file reloads it in a running demo), and `packs/<name>/` in a project, which wins over a shipped pack of the same module. Every file of a pack folder is a program the host builds and runs like a widget; the first time it does, it logs `pack.installed {widget, pack}`, so the built-in Widgets page, the side nav and the Bus `widgets` source leave pack programs out. The desktop is the module named after the pack in CamelCase (`classic-ide` → `ClassicIde`); the pack's other files are the widgets its views name (`IdeExplorer`, `IdeAgents`, `IdeReview`, `IdeWidgets`). This is OS-1's step towards OS-3: one program per pack, no layer stack yet; os.md's `core/os/starter/Starter.elm`, `.teaide/workspace/` and `~/.config/teaide/` layers replace the folder when the stack lands.
- **`Desktop`, the author library** (`core/widgets/lib/Desktop.elm`, compiled into the programs that import it), in os.md §2.1's shapes: `Desktop {views, layouts, status, header}`; `View {id, title, icon, mark, shows}` with `shows = Drawn (Widget msg) | WidgetNamed String | System Evidence | System Board`; `Layout {name, frame}`; `Frame {rail, foot, left, right, bottom, center}`; `Dock {grid : Maybe Grid, size, shown}`; `Grid = Split Axis (w, Grid) (w, Grid) (List (w, Grid)) | Stack before shown after` (a split has two parts or more by construction); `StatusItem {id, side, rank, shows = Fact {icon, text, tip, run} | Indicator …}`; `HeaderItem = Menu {…} | CommandCentre | LayoutMenu | ReviewQueue | NoticePanel | People`. Deviations, named: `foot` (rail items at its bottom), `mark` (the rail's dot or count), `center = Documents (List Ref)` instead of a grid of document stacks (the editor groups are the person's, see below), `Shows.Drawn` (a view the desktop draws itself), and no rules, commands, keys, routes, lenses or settings yet.
- **`Action`** (`core/widgets/lib/Action.elm`), the closed type of os.md §2.4 that both libraries share: `Show view | Hide view | Toggle view-or-dock | Open Ref | Palette prefix | Switch layout | Tell msg`, with `Ref = File | Line | Review diff | Hosted widget`. Everything but `Tell` runs in the compositor with no round trip; `Tell` is a message to the program that placed it. `Action` and `Desktop` are reserved module names.
- **New primitives in the `Widget` catalog** (typed Elm API, wire, renderer; every list keyed):
  - `split key axis panes` / `splitOn … toMsg`: panes `{key, extent = Pixels n | Share n, least, most : Maybe Int, body}` the person resizes. The shell draws `x-split`; its sizes are solved by `core/layout/geometry/split.ml` (`Geometry.Split.solve`, `drag`), OCaml that runs natively in the property tests and through Melange in the element, so the browser and the tests run the same code: kept sizes by pane key, each within its bounds, adding up to the length whenever the bounds allow, shut panes 0. A drag moves at frame rate inside the element (pointer capture, one `requestAnimationFrame` per move); letting go emits `split-resized` once, which the shell commits to the person's arrangement and, with `splitOn`, tells the program. Keys are scoped by the widget, so a split keeps its sizes wherever its widget is drawn. Arrow keys move a focused sash by 16 px (64 with Shift).
  - `row {icon, title, detail, meta, pick, run}`: the dense 24 px row of visual.md 2.8 (icon column, a `label-01` second line, a `code-01` fact at the right, `Picked` with a 3 px `$border-interactive` edge).
  - `callout kind label body`: a block with a 3 px support-colour edge on `$layer-01` (the agent pane's question).
  - `ruling (Accept diff | Return diff | Answer decision choice | Allow consent | Deny consent)`: **a decision only the person makes.** A program places it; the shell draws its words from the decision itself (the diff's file count, the question's option, "Allow once"), draws nothing once the decision is settled or when the choice is not one of the question's options, and sends it as the person's own command (`diff.accept`, `decision.answer`, `consent.answer`; Return opens the queue on that diff with the note focused). So no program can approve anything or disguise an approval (os.md §1.3 invariant 1, §6.3).
  - `composer placeholder`: the shell's goal composer (Goal or Ask, context tags, @-mentions, ⌘K) laid in a pane: a `cds-textarea` with Enter to send and Shift+Enter for a new line, an @ button and a primary send icon button.
  - `iconButton icon label action`, `act action label`: a ghost `sm` `cds-icon-button` with its tooltip, and a ghost text button, both running an `Action`.
  - `paneBar actions`: actions a widget gives the pane it fills; the shell lifts them into the pane's 32 px header.
  - Icons for the workbench (branch, bot, debug, chemistry, dashboard, terminal, renew, maximize, close, column, overflow, arrows, undo, add-comment, filter, meter, connect, notification, list, compare, open-panel, collapse-all, document/folder add, script, data base, table, warning--alt--filled as `AttentionIcon`), registered in `x-icon`.
- **Bus additions** (Rows): `trails` (each agent's steps, summary, rules, changed files and the person's answers), `staged` (each diff's claim, files with lines added and removed, verdict), `widgets` (each widget's build state and whether it is a screen; pack programs left out); decisions carry their `options`, goals their `budget`, `branch` and `ended`, agents their `parent`. Existing fields are unchanged, so every widget still builds.
- **The person's arrangement is data** (os.md §3): `layout.committed {viewer, layout, change}` with `change = resized {split, sizes} | folded {pane, fold} | picked {host, item} | arranged {groups: [{tabs, active}], focused} | marked {review, file, mark}`, written by the core-hosted `layout` integration (`core/layout/arrangement.ml`): `layout.commit {viewer, layout, change}` (changing; the shell's own call asks nothing, a widget's or an agent's would ask the consent card) and `layout.arrangement {viewer}` (reading, the fold). Sizes, shown docks and picks are per named layout; the open documents and their groups are one snapshot across layouts; review marks are per review. The shell applies a change at once and commits it once per gesture; it watches `mcp:layout/arrangement?{viewer}` and takes the fold only while no commit of its own is in flight. A key the program no longer has stays dormant and applies again if it comes back. The JSON is lists of named entries, because Dartea's `Json.Decode` has no `dict` (R-D11).
- **The compositor** (`shell/src/Chrome.elm`, `Arrange.elm`, `Review.elm`, `shell/www/workbench.css`, all new): it decodes the desktop and draws, with the arrangement on top, the 48 px header (project and branch `cds-header-menu`s, a command centre that opens the palette with `⌘ P` key chips, the layout menu, the review queue with the only badge, notifications, people), the 48 px rail of `lg` ghost icon buttons (the current one `is-selected` with a 3 px edge; picking the current one folds the dock away, VS Code's behaviour), the frame as `x-split`s (left dock, the editor area over the bottom panel, right dock; 1 px `$border-subtle-00` sashes with a 4 px hit area and 2 px `$border-interactive` after 110 ms on hover), docks as stacks (a 32 px header with the view's title and its lifted actions, or line tabs with gray count tags for the bottom panel; only the shown view of a stack is drawn, so a hidden view costs nothing, and a terminal shown again reattaches its session), and the 24 px status bar (`label-01` items with the header menu items' states; facts from the program, cursor, encoding, language, problems, the core connection and the bell from the shell). Chrome on `$background`, the editor area the one `$layer-01` surface, `cds--layout--size-sm cds--layout--density-condensed`; everything is scoped under `.wb`, so the built-in screens are untouched. Header menus close when an item is picked (`elements/js/menus.js`); Carbon's close only when focus leaves.
- **Editor tab groups host the real workbench** (`Code.workbench`): the same `Code` model, `x-editor` with LSP, ⌘-hover, peek, debugger and git marks; no page header and no side pane unless the person asked for references, problems or a hierarchy. Tabs gain a kind, `AsDocument`, for what a program contributes: a review (`review:<diff>`) or a widget (`widget:<name>`, a screen drawn with its page header hidden, its grid as panes split by hairlines and its tiles flat). Tabs drag within and across groups (HTML5 drag and drop; `elements/js/drag.js` allows the drop and marks where it lands at frame rate and tells the shell once with `tab-drop`). The groups and their tabs are the `arranged` snapshot, so a reload reopens them in order. An empty editor area shows the watermark of key hints (visual.md 2.16).
- **The review is a document, not a modal** (visual.md 2.12; the `Review` system view): a 40 px bar (files, `+N −M`, "Change n of m" with previous and next and F7/⇧F7, unified or side by side as toggled icon buttons, then the rulings Ask for changes and Accept N files), and one scroller of every file with a sticky 32 px `$layer-02` header (path with the name in bold, A or M, `+N −M`, Viewed, open the file). Diffs are `x-diff` in a new unified layout (`unifiedMergeView`, `code-02`, Carbon's `$syntax-*` tokens through a `HighlightStyle` in `elements/js/syntax.js`, 12 % line tints, 34 % for changed words, collapsed unchanged lines); the existing side-by-side layout stays the default for every other use. `x-review` (new) moves between changes across files and keeps the position in the page. A note the person returned an earlier version with shows as a thread under the first file. Viewed marks are the person's (`marked`) and fold the file away.
- **The agent's evidence** (the `Evidence` system view) follows the review in the active tab, else the latest pending diff: the agent's task, branch and tokens with Carbon's AI label, its claim, "Checked" (the steps it named as builds or tests), "Decided with you" (its questions and the person's answers, the rules it was given) and its steps. It reads only the log (`Board.Agent` now keeps every step).
- **The Classic IDE pack** (`packs/classic-ide/`): views Explorer, Search, Source control, Agents (review navigator), Run and debug, Tests, Widgets, Integrations, Settings, Problems, Terminal, Tests, Output, Agents (pane), Agent (evidence), Agents board; three layouts, **Code** (mockup a), **Review** (b) and **Screens** (c). Its own widgets: `IdeExplorer` (the tree with git letters, following the active file), `IdeAgents` (the goal with branch and budget bar, its agents as rows with status icons and tokens or `+N −M`, the picked agent's rules, steps and words, what waits as callouts with rulings, the composer), `IdeReview` (the goal's staged changes file by file, what else waits, what was decided), `IdeWidgets` (screens and widgets with their build state, opening as tabs). Other views name whichever project widget exists (`Search`, `SourceControl`, `Debugger`, `TestExplorer` or `TestRunner`, `Problems` or `Build`, `DevServer` or `Build` for Output, `Integrations`), read through `Bus.widgets`, and say how to add one when none does. Status: branch and sync from `git_status`, problems, agents running, "N need you", cursor, encoding, language, widgets live, tokens, the core, the bell. Switching a layout opens its documents (the latest pending review in Review, Overview or the first screen in Screens). Everything shown is real data: the log, the integrations, the editor; nothing is mocked.
- **What did not follow os.md yet** (and is in the parity list): native primitives are not in a flat surface layer, so an editor tab moved to another group recreates its `x-editor` (the collaboration room keeps its text, as before); resizing panes, toggling docks and switching layouts never re-parent the editor area. Placements (a view moved to another dock or stack), floating, maximize, Save as code and Reset are not built. Arrangements are keyed by the browser's viewer id, not by person and device. Pack programs still draw over the persisted log (OS-2's display channel), and a pack's model is one per core, so the agent picked in the agent pane is shared by everyone looking.
- **Carbon.** `@carbon/web-components` 2.66 ships an experimental `cds-resizer-*`; it is not used because sizes must be solved with bounds by the shared OCaml module and persisted by pane key, but the sash follows its look. `cds-icon-button` and `cds-ai-label` are now in the kit. The pack in the light theme is `?theme=g10` (the Mobile arrangement's `:root[data-theme="g10"]` from main); g100 stays the workbench's theme.
- **Speed** (`test/e2e/workspace-pack.mjs`, Apple M5 on power, headless Chrome at 120 Hz; the budgets of os.md §4.6):

  | What | Budget | The pack's views only | Step 1's 139 widgets loaded (`PACK_WIDGETS=all`) |
  | --- | --- | --- | --- |
  | Dragging a sash: frame interval p95 | ≤ 9.2 ms (120 Hz) | 9.2–9.3 ms, no long task | 9.1–9.2 ms, no long task (16.1 ms and one 75 ms long task while every hidden view of a stack was still drawn; drawing only the shown view fixed it) |
  | Messages to the core during the drag | 0, then one commit | 0 on the program path, one `layout.commit` on release; the editor's own language calls (1–4) and the terminal's resize on its pty socket are the native surfaces' own channels | the same |
  | Keystroke to paint in the editor inside the pack (p95) | < 16 ms | 8.7–9.8 ms (main-thread work p95 4.2–6.8 ms) | 9.5–9.8 ms (work p95 5.3–6.7 ms, max 12.9 ms) |
  | First render after a reload, the core settled | ≤ 1 s | 0.27–0.55 s to the Explorer's tree | 4.2–4.7 s: **fails**; the page is 94 % idle while the core, busy interpreting 139 widgets' views, streams the log with every widget frame; the budget needs OS-2 (frames off the log, hidden surfaces computing nothing), which this branch does not build |

- **Tests.** `test/pbt/layout` (qcheck): solved sizes stay within each pane's bounds and add up to the length when the bounds allow; kept sizes solve to themselves (a reload keeps them); a drag keeps the total and every bound, moves the sash by as much as the bounds allow towards the pull, and a reload after it restores the dragged sizes; a pane keeps its size by key when the program reorders panes; a pane the program adds takes room and leaves the others in bounds; an arrangement reads back from its JSON as itself; a viewer's arrangement is the fold of their commits only; the last commit of a key wins and keys it does not name keep their values; documents keep each tab once per group, the shown tab among them, and a focused group that exists. `test/e2e/workspace-pack.mjs` (41 checks): the workbench drawn from the desktop, rail switching and folding, the Explorer opening a file in the real editor, the breadcrumb and the status bar's language, ⌘-hover inside the pack, keystroke to paint, a tab dragged before another and kept across a reload, a sash dragged at 120 Hz with nothing on the program path and one commit, kept across a reload, the agent pane's goal, question and rulings, live status items, Accept in the review's bar, Viewed, the three layouts, first render, no page errors, no foreign requests. `layout.mjs` checks the pack's ten states (Code empty and with a file, Search, Source control, Tests, Widgets, the agent's question, the review tab, the Review and Screens layouts) at four viewports with `TEAIDE_LAYOUT_WORKSPACE=classic-ide`: 437 of 441 (the first run's four review-bar misses at 1280 and 1024 px are fixed: the bar wraps); the four left are the Source control widget's tables, made for a page, cut in a 17 rem dock (parity list). The built-in screens: 3126 of 3126 on Step 1 after merging main (the Phones header icon needs the rebuilt kit).
- **Found and not fixed:** after typing and an undo in `x-editor`, a late answer sometimes maps a position past the shortened document (`RangeError: Invalid position … in document of length …` from `Text.lineAt`, twice in four runs); the pack's test no longer undoes. After merging main, `workbench.mjs` "⌥F12 peeks the definition inline" answered one line low in 3 runs of 3 (main's open flake above, an undo in `lib/utils.ts` before the peek); it passed before the merge.
- **Parity list: what the pack needed before it was the default** (all done; the pack is the default since 2026-11-22, see "The Classic IDE pack is the default").
  1. **Done** (the pack's compositor, below): the surface layer of os.md §4.5 (an `x-editor` keeps its element when its tab moves to another group), placements (a view moved to another dock or stack), maximize and float, Reset and Save layout as code (OS-1's rest).
  2. **Done** (the pack's compositor, below): arrangements keyed by person and device, compacted in a layout store (os.md §3.5), instead of the browser's viewer id over the log.
  3. **Done**: OS-2's display channel (the first-render budget with 139 widgets, the display channel below); the agent picked in the agent pane is the person's (`Action.Choose` and `Widget.choice`, the pack's compositor below). Per-viewer surfaces for other per-person program state stay with OS-4.
  4. **Done** (see "The Classic IDE pack's content half"): Every built-in place reachable: the agents board and the review queue's conflict card in the pack (the board view exists, no rail item opens it yet), the Widgets gallery of cards as a document, Ask threads in a panel.
  5. **Done** (see "The Classic IDE pack's content half"): Dock-aware widgets: Source control, Search, Test Explorer and Debugger were made for pages; in a 17 rem dock their tables scroll sideways (container queries per os.md §4.2, or dock variants).
  6. **Done** (see "The Classic IDE pack's content half"; the decision toast in "Every suite through the pack's chrome"): The palette as visual.md 2.11's floating layer under the command centre; notifications to the status bar and toasts only for errors and decisions (2.14); `xs` tree rows in the Explorer (`Widget.fileTree` draws `sm`); file operations in the pack's Explorer (it has none; Step 1's Explorer widget does); Carbon's syntax tokens in the editor too (only the review has them).
  7. **Done** (see "Every suite through the pack's chrome"): The other suites drive the built-in chrome (`cds-side-nav-link`, `#code`, `#command-line`): shell, sandbox, editor, workbench, workspace, palette, assist, dream, perf, github, integrations-native and layout's default mode need pack-mode runs before the switch.

## 2026-11-21 · The peek one line low and the RangeError after an undo: their causes
- **The peek one line low was the page, not tsserver.** A tee on the language server's pipes (a `typescript-language-server` wrapper first on `PATH`) shows, in each failing run of `workbench.mjs`, `textDocument/definition` from `components/ui/button.tsx` written 4 to 17 ms before the `didChange` (version 4) that takes the two typed lines out of `lib/utils.ts`; tsserver answered correctly for the text it had (line 7). In a passing run the same `didChange` came 28 ms before the request. An edit reached the server only as a side effect of that file's own debounced calls (semantic tokens 300 ms, diagnostics 400 ms, inlay hints 500 ms, symbols 900 ms after the last change), so any request from another file in that window saw the older text; the test got faster and lost the race every time. Stamps, incremental sync and `Lsp_text.changed` were right.
- **The fix: one document layer for the page** (`elements/js/documents.js`, one registry for every `x-editor` with language features). Each view registers its buffer; a request first hands every other file's newest text to the server with `lsp_sync` and waits for those answers (the core runs each call on its own thread, so sending first is not enough), and a buffer is also synced 150 ms after its last change for calls that do not come from an editor (the palette, the hierarchy pane). The stamp now belongs to a state of the buffer, taken when that state appears in a view, not when a call leaves: a call that waits for the others no longer outranks a newer text, and CodeMirror's shared empty document can come back with a fresh stamp. When the last view of a file goes, `lsp_release` (after that file's calls are answered) sends `didClose`, so the server reads the disk again.
- **The core: a text on disk never replaces an editor's buffer** (`integrations/lsp_document.ml`, pure, a property test of its own). A document is held by the `Disk` or by an `Editor` at a stamp; an unstamped call (a hierarchy expansion without text, an agent, a widget) is answered from the editor's buffer instead of syncing the file on disk over it, and `lsp_release` closes only a buffer no newer than its stamp.
- **The RangeError after an undo was the ⌘-hover probe.** Pressing ⌘ for ⌘Z with the pointer resting over the editor (the pack's test had just hovered `cn`, then typed at the end, so the view scrolled the typed line under the pointer) started the 30 ms probe on a word of the typed line; the undo took that line away and the timer asked for its definition at the old offset: `placeOf` → `Text.lineAt(517)` in a document of 490. Reproduced by dispatching the ⌘ keydown and ⌘Z in one task. The probe now carries its document, the timer gives up when the document changed, and every request is built from the document its position belongs to (completion from `context.state`, hover from the document before the debugger's await, code actions from the asked document). Answers about an older state are dropped (diagnostics, hints, tokens, highlights, symbols, format) or mapped through the views' recent changes (`documents.since`: hover, signature help, same-file definitions, references and peeks).
- Tests: `test/scm/test_text.ml` walks random edit histories back and forth through `Lsp_text.changed` (multi-byte, astral, CRLF and lone CR), and checks `Lsp_document` against texts and disk reads arriving in any order and a release racing a reopened editor; `test/e2e/pbt.mjs` maps answers about older states across random edits, undo and redo, maps positions through random change sets, and runs the registry against a core with delayed answers in random order (a request sees every other open file's text from when it was asked or newer; a quiet page leaves the server with every open file's text). Taking the flush out of `ask` fails that property in a dozen cases. `workbench.mjs` keeps its undo before the peek and gains the ⌘-over-undone-text case; `workspace-pack.mjs` undoes its typed line again.
- Results on a loaded machine (load average 5 to 14, other agents' Chromes): `workbench.mjs` "⌥F12 peeks the definition inline" 8 of 8 (it failed 2 of 3 before the change with the tee on), the new ⌘-over-undone-text check 8 of 8 (it fails on the old page with the same `RangeError`), no page errors; `workspace-pack.mjs` with its undo back: no page errors; `editor.mjs` passes its functional checks in 3 of 4 runs (one run lost "Meta+hover on a module path", one the lint mark when tsserver took 3.8 s to publish); `layout.mjs` 3126 of 3126; `dune test --force` and `pbt.mjs` (11 of 11 at `PBT_COUNT=10`) pass. The keystroke-to-paint budgets (16 ms) fail at about 32 ms on this machine with the old page too (main-thread work stays at 3 to 8 ms), so they say nothing about this change.

## 2026-11-21 · The display channel (OS-2)
Widget frames left the persisted log for a display channel of their own (`docs/os.md` §4.4, spec §3). The findings that asked for it: every `widget.tree` and `widget.patch` was appended to `events.jsonl` (the Step 1 demo core grew to about 1.5 GB after a few hours), the shell applied a patch and then decoded the whole tree again, and the Classic IDE pack with Step 1's 139 widgets took 4.2–4.7 s to its first render against a 1 s budget, the page 94 % idle while the core streamed the log.
- **Protocol.** Replies gain `display.frame {surface, version, base, edits}` (a full tree is the one edit that sets the root, `base = 0`); commands gain `display.attach {surfaces: [{surface, have}]}`, `display.acks {acks: [{surface, version}]}` and `surface.visibility {surface, visibility: shown | hidden}`. A surface is a widget by its id; a pack's desktop is its program's widget. `widget.tree` and `widget.patch` are gone; the log keeps `widget.live {widget, shape: screen {title} | card, parts: [terminal | find_in_files | embed]}`, written when a build's first view draws and again only if the shape or the parts change. That is everything the shell used to read from trees: the screens in the side navigation, which screen holds a terminal or finds in files, and which widgets embed others. The Elm generator now writes encoders for records that commands carry.
- **Kernel** (`core/display`, new). The latest frames of every surface (the newest four, to diff from what an attaching compositor still holds) and, per socket, a lane per surface: hidden or shown, the version painted, at most one frame on its way. A new view goes out only to compositors that show the surface and have nothing of it unacknowledged; views computed meanwhile replace the pending one, and the ack sends the diff from the acknowledged version to the latest. An ack of any version but the one on its way is stale and changes nothing. Versions come from one counter per core seeded with its start time in microseconds, so a restarted core never gives a version an earlier core gave and a reconnecting page gets a full frame instead of a wrong diff. A frame's edits are `Wire.diff` from the painted tree, or the full tree when the edits would be longer. `Telemetry`'s `teaide.widget.trees` and `teaide.widget.patches` now count full and diff frames sent.
- **Host** (`core/widgets/host.ml`). A widget's first view after each build is drawn (for `widget.live`, and so its first frame is ready); afterwards its view is computed only when its model moved and some compositor shows it, and a widget shown again draws once. Before, the loop recomputed every widget's view every 0.7 s and on every log event. The model still follows its sources while hidden. Events resolve against the view the person saw (`Current` or `Behind`). Cheaper at startup and in the loop: the log's rows are folded once per log length instead of once per widget per pass; a source's digest is kept by the data's identity, so unchanged data is not serialized again for every widget; a running widget is rebuilt only when its source or an integration it imports changes (that integration's module, its mode or its link, so switching Jira to live still rebuilds the Jira widgets), not on every change of the hub; a broken one still retries on every change. Between two builds the host yields, so the server answers a page while the core builds its widgets. Measured on the soak project: all 144 programs (139 widgets, 5 of the pack) installed and live 7.0 s after the first event, and the log is 46 KB and stays there.
- **Shell.** `shell/www/display.js` (new, before `connect.js`): the last tree and version of every surface; a frame is applied by copying only along its edits' paths, so an unchanged subtree keeps its identity; every surface that changed within an animation frame goes to Elm in one delivery (`{tag: "frames"}`) and the delivered versions are acknowledged on the next animation frame; a frame whose base it does not hold makes it attach that surface again instead of applying it; on reconnect it attaches with every version it holds. Visibility: `<x-surface surface="Name">` markers (`display: contents`, nothing drawn) sit next to every drawn widget (a revealed card, a screen, a pack's shown view, a document tab, an embed); a surface is shown exactly while one of its markers is connected, counted per surface and reported once per change in a microtask, so lazy cards, stacks that draw only their shown view, folded docks and other layouts report themselves with no bookkeeping in Elm. `Board.Hosted` keeps the build state (`Building | Live | Broken`), the delivered tree, the shape and the parts apart.
- **Rendering from wire JSON, node by node.** `Widget.fromWire` decodes two levels; deeper nodes stay `Wired` (their JSON and path) and draw behind `Html.Lazy.lazy8` whose arguments are the wiring's fields, each kept from one view to the next: `Widget.Hooks` (the program's message constructors, a top-level constant in `Main`; a custom type, because a recursive type alias is not Elm), the widget, its scope, the folds, the widgets it may embed (`Dict.empty` unless its parts say it embeds) and the compositor. The path travels as its JSON text. Patterns that read a child's shape (a stack's labelled column, a page's header, a card's title, the fit of a table cell, the last part of a page) look through `Widget.peek`, which decodes a `Wired` node and a stack's first child. Workaround, recorded: a pack's own programs (desktop, IdeExplorer, IdeAgents, IdeReview, IdeWidgets) get the compositor, whose `ruled` and `composer` close over the shell's model, so their lazy nodes draw again with every view, as before; every other widget in the pack gets no compositor and skips. `Widget.whole` decodes a tree at once, as before, and is kept for comparison. `Main.hooks` and `Widget.wired` stay at the top level with one caller each: a local function is a new value on every view, and no lazy node would ever skip.
- **Keyed lists.** `Widget.keyed : List ( String, Widget msg ) -> Widget msg` and `Widget.keyedTable` (rows with keys) in the catalog, drawn with `Html.Keyed`; Auto keys a table by its rows' `id` when every row has a distinct one. Trees, canvases, splits and the file tree were keyed already. `Wire.diff` still splices arrays (R-T21 asks for keyed diffs with moves), which costs bytes, not identity.
- **Budgets** (os.md §4.6; Apple M5, headless Chrome; Step 1's widgets loaded). Before = base commit 45079ec.

  | What | Budget | Before | After |
  | --- | --- | --- | --- |
  | First render, Classic IDE pack, core settled, 139 widgets (`PACK_WIDGETS=all`): chrome / Explorer tree | ≤ 1 s | 4.2–4.7 s (decisions, workspace packs) | 342–475 ms / 343–475 ms over three runs |
  | First render, built-in shell, core settled, 140 widgets (`perf.mjs`): chrome / first card's content | ≤ 1 s | 134 ms / 279 ms (the trees came in the log's replay) | 127–231 ms / 238–372 ms over three runs |
  | Keystroke to paint, p95: pack / built-in editor | < 16 ms | 9.5–9.8 ms / 8.7 ms | 9.3–9.8 ms / 8.7–10.2 ms (main-thread work p95 4.4–5.8 ms / 2.7–2.9 ms) |
  | Sash drag in the pack: frame interval p95, long tasks, messages to the core | 120 Hz, 0, 0 then one commit | 9.1–9.2 ms, 0, 0 + 1 | 9.1–9.3 ms, 0, 0 + 1 (frame interval p50 8.3 ms) |
  | Rendering in the log while widgets refresh | 0 bytes | 96 KB a minute in the sandbox (`perf.mjs`), 184 KB a minute on the Step 1 soak | 0 bytes: the log did not grow at all in 60 s (`perf.mjs`) nor in 10 minutes of the soak, 204 frames delivered |
  | One leaf of a 150-item widget changes (`render.mjs`) | ≤ 1 ms render work | 30–32 ms (the whole tree decoded and drawn, as before) | 0.3–0.4 ms of script |
  | Core memory over a long run (`soak.mjs`, physical footprint) | stable | 288 → 336 MB from minute 2 to 10, 6.95 MB a minute (about 400 MB an hour, the 1.5 GB after a few hours); the log grew 1.47 MB | 256 → 266 MB from minute 2 to 12, peak 295 MB, slope 0.55 MB a minute (garbage-collector noise); the log stayed at 46 KB |

  On battery (the first runs of the day, the laptop at 1–8 %) the pack's keystroke p95 was 32 ms and the drag 33 ms per frame with one 73 ms long task: Chrome drew at 30 Hz (frame interval p50 33.3 ms) with main-thread work p95 6 ms; on power the same run passed 42 of 42.
- **Tests.** `test/pbt/display` (qcheck, against the real `Display` and a compositor the test plays, with random publishes, deliveries, paints, stale and repeated acks, shows, hides and reconnects): no surface ever has two frames unacknowledged; once acks come back every shown surface holds its latest tree; a hidden surface is sent nothing; a surface made visible is sent its current frame at once; a lane sends nothing while a frame is on its way and a stale ack keeps it on its way. `pbt.mjs` (fast-check) on `display.js`: applying `diff a b` to `a` gives `b`; every object off the edits' paths is the same object; each changed surface reaches Elm once per animation frame with its latest tree and exactly the delivered versions are acknowledged on the next; a frame whose base it does not hold is not applied and the surface is attached again; a surface is reported shown exactly while a marker is mounted, once per change. `render.mjs` (new; fast-check in headless Chrome over the shell's `Widget` compiled with `test/e2e/render/Render.elm`): a tree patched frame by frame draws the same DOM as the same tree decoded whole from a fresh copy, through keyed moves, inserts and deletes, and keyed items keep their elements; any widget tree, screens with page headers included, draws node by node exactly as whole (it fails if `peek` stops opening a stack's first child); a change inside one keyed item mutates only that item's elements; one leaf of a 150-item widget costs ≤ 1 ms. `perf.mjs` gains first render after a reload on a settled core, keystroke to paint in the editor with every widget mounted, and the log's growth while widgets refresh; `workspace-pack.mjs` holds the Explorer to 1 s and checks the log has no rendering; `soak.mjs` (new) runs the Step 1 demo for `SOAK_MINUTES` with a browser scrolling the Widgets page and bounds the slope of the core's memory after the warm-up (2 MB a minute; the old core grew 6.95).
- **Other budgets of `perf.mjs`** (three runs after, one before): initial load 219–234 ms of main-thread work (212); switching to Widgets 107–108 ms (79: the trees were already in Elm; now a revealed card asks for its frame, so it waits at its remembered height instead of collapsing the grid, which first measured 176–350 ms as more cards came into view and asked too); a widget's round trip 3–6 ms (13).
- **Suites.** `dune test --force` passes; `pbt.mjs` 11 of 11; `render.mjs` 6 of 6; `perf.mjs` 9 of 9 three times; `workspace-pack.mjs` with `PACK_WIDGETS=all` 42 of 42 three times; `layout.mjs` 3214 of 3214 built-in and 441 of 441 with `TEAIDE_LAYOUT_WORKSPACE=classic-ide` (the four Source control misses of the pack's entry no longer show); gallery 18 of 18, workspace 52 of 52 (its first run failed seven checks that read a page header the node renderer left `Wired` at a lazy boundary, which `peek` now opens and `render.mjs` now covers), agents 31 of 31, threads 43 of 43, mobile 69 of 69, collab 28 of 28; `demo/check.sh` 162 OK; `integrations-native.mjs` 452 of 457 in the full run: Notion 8 of 11 (the comment typed into the page did not reach Notion, then the click on Edit blocks timed out), Confluence 9 of 10 and Vercel 8 of 9 (a click on a page header's button timed out); those blocks alone (51 of 51, 32 of 32) and the full run's prefix from Jira to Vercel (189 of 189, every check) pass, so the five are left as flakes to watch. The suite's first run caught the rebuild on a switch to live, which a first version of the cache, keyed by every integration's module source, skipped (Jira, Linear and Slack's "rebuilt on the live integration"). Suites that resolve the build from the working directory (gallery, collab) take `_build/default` as their argument when run from the root.
- **Dartea.** R-D8 holds today (measured above); the request stays for the guarantee and a benchmark in Dartea. `Html.Lazy` stops at eight arguments, which the node renderer uses exactly.
- **teagent.** Each widget compiles the libraries again (`Widget`, `Bus`, `Feed`, `Auto`) and keeps its own copy of their code: 144 programs hold about 260–290 MB, the bulk of the core's memory (R-T22 for the compile time; R-T37 for sharing the compiled libraries).
- **Open.** The pack's own programs still draw again with every view (their compositor holds the shell's state); keyed `Wire.diff` (R-T21); frames are per widget, so a person's surfaces are not yet per person (OS-4); the timeline's past widget content needs snapshots (spec §7), not built.

## 2026-11-21 · The pack's compositor: the surface layer, placements, the layout store by person and device, choices per person
The compositor half of the Classic IDE pack's parity list (items 1, 2 and the per-person half of 3 in "Workspace packs" above), following `docs/os.md` §3.2–3.6 and §4.5.
- **The surface layer** (`shell/www/layer.js`, os.md §4.5). The views of the docks and every editor tab are surfaces: their bodies live in one flat keyed `<x-layer>` that Elm never re-parents, and the layout draws only empty `<x-slot surface="key">` boxes. layer.js positions each surface over the first shown slot of its key, relative to the layer, in the same frame: in the `ResizeObserver` callback when a slot resizes (a sash drag) and in a microtask after Elm adds, moves or hides slots. A surface whose slot is gone or hidden is hidden (`visibility` and `content-visibility: hidden`), never destroyed; the layer clips, so a stale surface never widens the page. An editor tab's key is its tab key; the first group (by id) that shows a tab owns the plain key and a copy in a later group is `tab:<key>@<group>`, so a tab dragged to another group, a layout switched and back, a dock toggled or resized keep the same `x-editor` with its undo history, selection, scroll and language server state. A view's key is `view:<id>`, so a terminal moved to another dock keeps its `x-terminal` and its pty. Stacking: docked surfaces have no z-index (under the sashes, their CodeMirror tooltips free), floating panels 2, floating views 3, drop zones 5. The built-in Code screen still draws its editors in place (`Code.Editing = InPlace | Slotted`). Precedent: VS Code's overlay webviews over placeholders.
- **Placements, maximize, float, Reset** (os.md §3.2–3.4). `layout_change` gains `placed {view, place: stacked {stack, index} | floating {x, y, width, height}}`, `unplaced {view}`, `maximized {pane: left | right | bottom | editors}`, `restored` and `reset` (drops the layout's sizes, docks, picks, placements and zoom; keeps review marks). `shell/src/Placement.elm` computes the effective docks from the program's grids and the person's placements: a placed view leaves its default stack for the stack it names (by key, or a dock's name for its first stack, a new stack in an empty dock), at an index, or floats; stacks and splits keep the keys the program's structure gave them, so picks and sizes still find them; an empty stack disappears and a one-part split becomes its part; a placement of a view the program no longer declares, or into a stack it no longer has, stays dormant and the view keeps its default (os.md §3.2's `apply` is total). It is pure Elm on lists, so the core's property tests interpret the same module with teagent (below). Gestures: a view's header (or its bottom tab) drags onto a stack's header or tab strip, or onto a dock's edge zone (`elements/js/drag.js`, one `view-drop` on the drop); the view menu (Move to the left dock, the right dock, the bottom panel; Float; Maximize or Restore; Reset location); a double click on a stack's header or tab strip maximizes its dock; floating panels (`x-float`) move by their header and resize by their grip at frame rate and commit once on release; the layout menu has Reset and Save as code; the palette has Toggle the maximized editor area, Toggle the maximized panel, Move <view> to <dock>, Reset the layout, Save the layout as code. Maximizing folds every other pane of the frame, so the person's sizes come back on restore and nothing is resized.
- **One commit per gesture.** `layout.commit {device, form, layout, changes}` is a command of its own (no longer a tool call per change), so a move (placed, picked, folded) is one logged event.
- **The layout store** (`core/layout/store.ml`, os.md §3.5). The socket's principal decides the person: the owner by the launch token, a guest by their invite (`principal` now carries the guest's person id), a paired phone as the owner on its own device id. A commit is logged as `arrangement.committed {person, device, form, layout, changes}`. The sheets (sizes, docks, picks, placements, zoom, review marks) are keyed by person and form of device (`desktop | tablet | phone`: connect.js reads it from the pointer and the width, `?form=` for tests), so they follow the person on every desktop and stay apart from their tablet and phone; the documents are keyed by person and device (the browser's viewer id). The fold is kept as a snapshot (`.teaide/layout/arrangements.json`, written after every 64 commits and after folding a tail at start, through a temporary file and a rename) and only the log's tail after its `seq` is folded when the core starts; a snapshot newer than the log is ignored. `layout.committed {viewer, …}` of older logs folds as the owner's on a desktop. `layout.attach {device, form}` answers `arrangement.loaded {sheets, documents}`, typed in `protocol/schema` (no hand-written JSON on either side), and every other socket of the same person gets it again after each commit, so two desktops follow each other. The `layout` integration (agents, widgets) reads and changes the owner's arrangement on a named device through the consent card. Not built: last-writer-wins registers with a hybrid logical clock for devices that commit offline (§3.5 "Sync"); the store is local to the core.
- **Save layout as code** (os.md §3.6). The compositor sends the effective frame in the wire shape of `Desktop.Frame` (`layout.save {pack, name, frame}`; a floating view goes back to its place before it floated, since a frame has none); the core parses it (`Layout.Frame.of_wire`, refusing a misshaped one with `layout_unreadable`) and writes a readable Elm program, `<Pack>Layout<Name>.elm`, whose desktop holds that one layout, into the person's layer of the pack: `$TEAIDE_CONFIG/packs/<pack>/`, else `$XDG_CONFIG_HOME/teaide/packs/`, else `~/.config/teaide/packs/` (os.md §2.2's person layer). The core now reads that folder with the project's and the shipped packs, so it builds the file like any program of the pack, and the compositor merges a layer's layouts over the pack's of the same name and adds new ones. The owner only (it writes the owner's files). Saving does not clear the arrangement; Reset does, and then the saved code is what shows. Not built: "Save as the project's layout" as a diff through review, naming a new layout from the menu (it saves under the current layout's name), and unloading a layer file deleted mid-session (the host keeps a program whose file went; OS-3's fallback chain).
- **A person's choice in a pack program** (the minimum for OS-4). A program's model is one per core, so the agent picked in the agent pane was everyone's. The choice now lives in the person's arrangement: `Action.Choose host item` is a local action committed as `picked {host, item}` in layout `""`, and `Widget.choice host fallback [(item, body)]` draws the body of the person's choice, else the fallback; a row whose action chooses is marked by the person's choice. IdeAgents sends every agent's thread and keeps no pick. What remains for OS-4: surfaces per viewer (an instance or a view per person, `PerPerson` of os.md §5.2) for state that is not a pick among things the program already draws, such as a person's draft or filter, and per-person focus.
- **The Elm generator** writes encoders for every variant and record a command reaches, not only the ones a command names.
- **Speed** (os.md §4.6; Apple M5, headless Chrome, Step 1's 139 widgets with `PACK_WIDGETS=all`; before = 45e090a, the display channel). Load average 6–8 throughout (other agents' Chromes and cores). The "after" runs were on battery once the laptop was unplugged; Chrome still drew at 120 Hz (frame p50 8.3 ms).

  | What | Budget | Before | After |
  | --- | --- | --- | --- |
  | First render, pack with 139 widgets: chrome / Explorer tree | ≤ 1 s | 303 / 308 ms | 292–361 / 294–363 ms over two runs |
  | First render, built-in shell (`perf.mjs`): chrome / first card | ≤ 1 s | 179 / 328 ms | 199 / 326 ms |
  | Keystroke to paint, p95: pack / built-in editor | < 16 ms | 10.5 / 9.0 ms | 9.4–9.6 / 9.1 ms |
  | Sash drag in the pack: frame p95, long tasks, messages to the core | 9.2 ms, 0, 0 then one commit | 9.9 ms, 0, 0 + 1 | 9.1 ms, 0, 0 + 1 |
  | Rendering in the log while widgets refresh | 0 bytes | 0 | 0 |
  | Native element identity after a move | the same `x-editor` / `x-terminal`, no new pty | recreated | the same, no new pty |

- **Tests.** `test/pbt/layout` (qcheck): `pbt_arrangement` (9: a viewer's arrangement is the fold of their person's commits on their form and their device's; compaction preserves the fold and a reopened store reads what it held; a snapshot newer than the log is not trusted; keys never leak across persons, forms and devices; maximize then restore; reset; a view is placed once and its latest placement wins; documents keep each tab once per group; old `layout.committed` folds as the owner's), `pbt_frame` (4: a frame reads back from its wire JSON; Save as code compiles with teagent and the layout it defines is that frame under that name, quotes, backslashes, control characters and UTF-8 included; a layout is written only inside the person's layer, a pack name like `../escape` refused; module names), `pbt_placement` (4, the shell's own `Placement.elm` interpreted by teagent: every view exactly once, the program's and the placed ones; every stack shows one of its views and every split has two parts or more; with no placements the docks are the program's under their keys; a view placed into a stack the program has lands there and the latest placement wins). `pbt.mjs` (fast-check, 2 new): layer.js places a surface over its first shown slot relative to the layer and hides it when there is none; through random slots coming, going, moving, hiding and renaming, every surface keeps its element and sits over its live slot. `workspace-pack.mjs` (75 checks, 33 new): a typed tab dragged to a second group is the same `x-editor` over its new slot and undoes what was typed before the move; a layout switch keeps it; the view menu moves the terminal to the right dock with the same `x-terminal`, no new pty and one commit; a bottom tab dropped on the left dock's header moves; the palette maximizes and restores the editor area and moves a view, Reset location puts it back; a double click maximizes and restores the bottom panel; Float and a header drag, kept across a reload; a second desktop of the same person gets the placements and not the documents; a tablet keeps its own arrangement and its maximize does not reach the desktop; an invited guest and the owner pick different agents in the agent pane; Save as code writes the layer, the core builds it, and after Reset the saved code shows.
- **Layout audit** (`TEAIDE_LAYOUT_WORKSPACE=classic-ide layout.mjs`): 437 of 441. The four misses are the Source control widget's change table cut in the 17 rem dock (parity item 5, dock-aware widgets): with changes in the copy the table draws a Discard and Stage column that does not fit. A first run also found the workbench 24 px too wide at 1024 px: a surface left at its place from a wider window widened the page; the layer now clips.
- **Suites.** `dune test --force` passes; `pbt.mjs` 16 of 16; `render.mjs` 6 of 6; `perf.mjs` 10 of 10; `workspace-pack.mjs` 75 of 75 with the pack's views and twice with `PACK_WIDGETS=all`; `layout.mjs` 3214 of 3214 built-in and 437 of 441 with `TEAIDE_LAYOUT_WORKSPACE=classic-ide` (above); `workbench.mjs` 63 of 63; `editor.mjs` 62 of 62 on its second run (the first lost the lint mark, the problem count and the problems pane while tsserver was slow to publish, a known flake); `mobile.mjs` 69 of 69; `threads.mjs` 43 of 43.

## 2026-11-21 · The Classic IDE pack's content half (parity list 4, 5, 6)
The places, widgets and polish the pack lacked before it can be the default; the compositor half (surface layer, placements, arrangements per person and device, the pack's model per viewer) is another branch's.
- **Density belongs to the compositor, not the widget** (visual.md section 3: the roomy direction is a setting, not a fork). `Widget.Hooks`, the drawing program's constant, now carries a `Density` (`Dense | Roomy`); the decoder stamps it into trees, tables, file trees and empty states, so the wired node renderer needs no ninth lazy argument. A pack draws `Dense`: trees and tables at Carbon's `xs` (24 px), empty states as text (`body-compact-01` title, helper text, the actions; visual.md 2.16). The built-in screens stay `Roomy`, as before. Carbon's tree view takes its size by attribute only, which is why CSS could not do it.
- **Dock-aware widgets by container queries** (os.md 4.2), not dock variants of each widget: `.wb-view` is a size container. In it fields, selects, choices and snippets take the 16 px inset of text; a grid keeps one column without its gutter; a row of fields wraps; long tokens break; a tree sits on `$background` with the background's hover and selected tokens. A table in a dock (`.w-table` is its own container) under 30 rem tightens its cells, lets its words break and its first column take what is left, keeps a row's controls on one line and clips a front-truncated path to a quarter of its width; under 20 rem the cells tighten again and controls may wrap. Chrome's lift of a page header now looks through wired nodes (`Widget.peek`; since OS-2 it missed every screen's header, so the Debugger's Start and the Test Explorer's Run all were lost in the dock): the header's subtitle (the search's "57 results in 24 files") becomes a muted line and its buttons a row under it, as VS Code's Run and Debug view does (after merging with the compositor half, the pane header also holds the view menu, and buttons with words there cut the title in a 17 rem dock).
- **Widgets changed for the dock, still good on a page:** Source control's rows act through icon buttons (Stage `add`, Discard `undo`, Unstage `subtract`, Mark resolved `checkmark`), its commit mode is a dropdown instead of three radios, Fetch, Pull, Push and Amend are ghost buttons; Search's matches Replace (`edit`) and Dismiss (`close`) through icon buttons. The catalog gains `RemoveIcon`. The Debugger and the Test Explorer needed nothing beyond the container queries and the lifted header.
- **Every built-in place in the pack.** `Action.Ref` gains `AgentsBoard`, `Gallery` and `Projects`; they open as documents of the editor area (the board's canvas fills its tab; the gallery is the built-in Widgets page's grid of lazy cards; the projects are the Projects view). `Desktop.Shows` gains `Opens Ref`, a view whose rail item opens a document instead of a dock (the pack's "Agents board" rail item), and `System Threads`, the Ask threads (`Threads.pane`, the header panel's content without its panel), placed in the bottom panel as VS Code places its panel tabs. The palette's navigation commands (Show Agents, Show Widgets, Show Projects, Show the Ask threads, a screen) open these in a pack instead of changing an invisible built-in place; the palette gains "Show Projects" and "Pair a phone or a tablet" for what only the built-in header offered. The project menu opens Projects and hosts; the Widgets panel opens the gallery; the agent pane opens the board and the threads.
- **The review queue's conflict card in the pack:** two rulings, `KeepBranch diff` and `TakeChange diff`, draw "Keep the goal branch" and "Take the agent's change" only while the conflict is open and send the person's own `merge.resolve`, as the queue's card does; the agent pane's conflict callout carries them (it pointed at the palette before). The queue's modal still opens from the header's badge.
- **The Explorer's file operations** (`packs/classic-ide/IdeExplorer.elm`, as Step 1's Explorer widget): New file and New folder typed in place in the selected folder, Rename and Delete (to `.teaide/trash`, after a danger modal) from the pane header's overflow menu, Reveal the active file, entries dragged onto folders; refusals show inline. The pane header holds four controls, as visual.md 2.3 asks.
- **Found by the file operations' property test, fixed:** deleting the same path twice within one millisecond moved the second into the first one's trash folder; a file over a trashed folder of the same name was refused, a file over a trashed file overwrote it. `Files.trash` now picks `stamp`, `stamp-1`, … until the target is free.
- **The palette drops from the command centre** in a pack (visual.md 2.11, `Palette.Placement = Centred | Dropped`): a 40 rem floating layer on `$layer-01` with Carbon's overlay shadow, 4 px under the header, centred under the command centre, the `lg` search, 32 px rows, a command's keys as chips at the right, the key hints as a footer, 150 ms entrance (a fade with reduced motion); Escape, a pick or a click outside closes it. The tool form keeps its Back and Run as `sm` buttons in the layer's footer. The built-in screens keep the Carbon modal.
- **Notifications** (visual.md 2.14): in a pack, routine news and cautions are said in the status bar beside the bell (`label-01`, a warning icon for a caution, 8 s then a 110 ms fade; under 80 rem the widget and token counts make room while it shows); only errors stay toasts. The notification panel is unchanged. Decisions that cannot wait already reach the person through the header's one badge, the rail's dot, "N need you" and the agent pane's callouts; an actionable toast for them is not built.
- **Carbon's `$syntax-*` tokens everywhere code is drawn:** the editor, side-by-side diffs, peeks, sticky lines and code in hovers now use `elements/js/syntax.js`'s `HighlightStyle` (only the review used it); One Dark's style is gone from the shell.
- **Tests.** `test/pbt/files` (qcheck): random sequences of create file, create folder, rename and delete on a real temporary directory through the workspace integration's own tools, against a model of the disk: every call answers done or refused with the code the disk explains (`exists`, `uncreatable`, `not_directory`, `unrenamable`, `unreadable`, `untrashable`), and `directory_tree` lists exactly the model's entries, in walk order and with their depths. It found the trash collision above. `render.mjs` (fast-check, headless Chrome with Carbon's kit and the shell's styles): widgets made for pages (tables of up to three columns of paths, tags, links and row actions, rows of controls, master-detail grids, empty states), drawn `Dense` in a `.wb-view` from 16 to 45 rem wide, draw every table row, scroll nothing sideways, and no box or line of text reaches past the dock's edge; its first runs found the empty state's long path and the header row that outgrew a narrow table. `workspace-pack.mjs` gains 22 checks (64): `xs` rows, syntax token colours, Search and Source control fitting the dock with results, the board, gallery, projects and threads, the dropped palette with chips and Escape, a caution said in the status bar and faded, and the Explorer's new file, rename and delete on disk.
- **Results** (Apple M5, headless Chrome): `layout.mjs` with `TEAIDE_LAYOUT_WORKSPACE=classic-ide` 617 of 617 over fourteen states (four new: the Debugger in the dock, the gallery with the threads panel, the agents board, the dropped palette; before this branch 437 of 441 over ten, the four Source control misses); the built-in screens 3214 of 3214 (a first run with the narrow-table rules on every container failed three cards at 1280 px whose short tokens were squeezed, so the rules apply in a pack's docks only); `workspace-pack.mjs` 64 of 64, also with `PACK_WIDGETS=all`; `render.mjs` 7 of 7; `pbt.mjs` 14 of 14; `dune test --force` green with `test/pbt/files`; gallery 18 of 18, workspace 52 of 52 (its Search checks press the new icon buttons), palette 24 of 24, agents 31 of 31, threads 43 of 43, scm 35 of 35, perf 9 of 9; `demo/check.sh` 162 OK; `layout.mjs` in the default (Classic) workspace 3565/3566 over 81 states, the one miss the gallery's table at 1024 px in the Code layout, as on main. The Classic pack under the same load (load average 15–22, other agents' cores and Chromes): `workspace-pack.mjs` passed every check up to the Explorer's Rename (95 of them; the two frame budgets missed on battery), where it stopped twice: the pane menu's Rename item lay under the editor tabs at that point of the journey (it opens above them in a fresh window; not resolved, not seen in the suite's runs on main); `perf.mjs` 6/9 at load average 20: keystroke to paint p95 9.1 ms, 0 bytes in the log, but switching to Widgets 302 ms of main-thread work and first render 1149 / 1292 ms against 1 s (a comparison run with main's shell against this core did not start; whether the load or the second stack the core builds explains it is not settled). Budgets: first render with 139 widgets 447 ms to the Explorer's tree (`PACK_WIDGETS=all`), 417–624 ms with the pack's views; keystroke to paint p95 9.7–10.1 ms in the pack, 8.7 ms built-in; a sash drag 9.1–9.2 ms per frame p95 with no long task; 0 bytes of rendering in the log.
- **Not done:** an actionable toast for a decision that cannot wait (2.14); the palette's group labels ("Recently used", "Commands", "Tools") and tools' reads/changes as words with the edit icon (2.11 asks for both; the tags stay); Search's results as VS Code's one-line file rows (the structured list stays, fitted to the dock); per-file hover actions in the Explorer (they are in the overflow menu); the conflict rulings have no end-to-end run (the replay script makes no merge conflict).
- **Dartea:** R-D20 (a `keydown` handler on an ancestor seemed to stop the one inside `Html.map`), worked around.

## 2026-11-22 · The workspace program (OS-3)
The Classic IDE pack's desktop is no longer the whole desktop: it is the starter of a stack of layers the core builds, hot-reloads and falls back from (`docs/os.md` §2, §19 OS-3).
- **The stack.** A layer is an Elm module exposing `layer : Layer.Layer msg`, an opaque value built with `Layer.make name (\context desktop -> …)`; the author library `Layer` (`core/layers/lib/Layer.elm`) also has `addStatus`, `withLayout`, `addCommand`, `bind`, `addRule`, `setting`, and `program`, which applies `[ ( path, layer ) ]` over a starter (`Layer.Base model msg`: init, update, subscriptions, a desktop drawn for a context, and the facts it knows). The starter is `packs/classic-ide/ClassicIde.elm`, which now exposes `starter`; its `main` is the starter alone. The core finds the layers (`Layers.Stack.discover`): the organization `<config>/org/Org.elm`, teams `<config>/org/teams/*.elm`, the role named in `<config>/profile.json` from `<config>/org/roles/`, the project `.teaide/workspace/` (`Project.elm` first), the person `<config>/workspace/` (`Personal.elm` first, then saved layouts), the person here `<config>/projects/<name>-<hash>/` (`PersonalHere.elm` first); modules that do not expose `layer` are their scope's helpers. It writes `ClassicIdeWorkspace`, the program that applies them, and runs it in the widget host like any widget, with its own surface; the shell draws that surface once it has a tree and the starter's own until then (and in `?safe=1`). Names that differ from os.md and why: the library is `Layer`, not `Workspace` (the files integration's module); the OCaml library is `core/layers`, not `core/os` (teagent has an `os` library); the person's main layer is `Personal.elm`, not `Person.elm` (teagent keeps `Person`, R-T60); `Layer.Layer` is a custom type because annotating a value through another module's alias of `Desktop msg` does not type-check (R-D40).
- **Context.** What the core knows reaches every program of the stack as the source `workspace.context` (the mode, each layer with its scope, file and state, the settings); the starter adds the agents running and needing the person and the branch. Focus, layout, viewport and model are per person or compositor and wait for OS-4; the desktop is one surface per core, so a guest sees the owner's person layers.
- **Settings** are not a field of the desktop but keyed JSON per scope (`settings.json` beside each scope's layers, the starter's beside it; `null` clears a key) with the organization's locks (`<config>/org/policy.json`), resolved by `Layers.Settings` (`over`, `resolve ~locks`) and given to layers in the context; `Layer.program` hides the status items `statusBar.hidden` names.
- **Hot reload, last good, fallback.** The host looks at the layer files every 100 ms and at once after an accepted proposal; when a source changed it builds the whole stack (compile, start, settle, feed, draw, read the desktop) apart from the running one. If that fails it runs the last good stack (kept in `.teaide/os/last-good/stack.json` across restarts), else the longest prefix that builds (`Layers.Stack.resolve`); the layer to blame comes from the compiler's report when it names one (two builds in all), else from building prefixes down from the top. A stack also fails when it binds ⌘P, ⌘⇧P, Escape or Space (`binds_system_key`) or draws something that is not a desktop. Logged: `workspace.built {stack, mode}`, `workspace.failed {scope, path, failure}`, `workspace.fell_back {fallback, stack}`. The starter shows "Project layer does not build" (or "Safe mode", "N layers off") in the status bar, and its new Workspace view in the bottom panel lists every layer with its state and the compiler's report.
- **Safe mode.** `teaide core --safe` builds the starter alone (`workspace.built {mode: safe}`, the layers said off); `?safe=1` and the palette's "Reload in safe mode" / "Leave safe mode" draw the starter alone in one window.
- **Commands, keys, rules.** `Desktop` gains `commands` (`{id, title, run, when}`), `keys` (`{chord {key, modifiers: Mod | Shift | Alt}, run, when}`) and `rules` (`{on: Started | Entered layout, run}`); `When` is `Always | InLayout | Unless | AllOf | AnyOf`. The starter declares 24 commands (layouts, views, docks, the board, the gallery) and 8 bindings (⌘B, ⌘J, ⌘⌥B, ⌘`, ⌘⇧E, ⌘⇧G, ⌘⇧D, ⌘⇧M). The palette lists the desktop's commands with the chord of the binding that runs the same action; the compositor resolves the bindings after its own keys, with no round trip; `shell/src/Rules.elm` fires rules on edges (once when the desktop first comes up, once each time the person enters a layout, never on a redraw or a reload).
- **Proposals.** The core-hosted `os` integration's `propose_layer {scope, source}` (person, person_here, project; org, team and role are refused) builds the proposed stack and the current one under the same data and logs `layer.proposed` with what differs, the status bar before and after, and the capability diff (integration modules newly imported, widgets newly placed, keys newly bound). The review queue's card ("Workspace change: adds the status item “Deploys: 2 running”") shows them with the source; Accept and Decline are `layer.accept` and `layer.decline`, the owner's own commands; Accept writes the file and pokes the host. The tool's access is Reads: it changes nothing until the person accepts, so an agent's call needs no consent card on top of the review; the same open source proposed again adds nothing.
- **Save layout as code** writes a layer (`Layer.withLayout`) into the person's layers instead of a pack program the compositor merged; `Placement.frozen` (moved from `Chrome.saved`) writes each stack with the person's pick and each split at the person's sizes.
- **Replay.** `demo/agents/taxonomy.json` gains the goal "Add a deploys status item", whose part calls `Os.proposeLayer { scope = "person", source = … }`; the replay log now keeps the harness's last message too (`last`), which is how a program that did not compile shows its report.
- **Measured** (Apple M5, headless Chrome, other agents' cores and Chromes running, load average 11–16): a person's layer saved by hand to the status item painted 89–240 ms over seven saves (on battery at 30 Hz: 133–201, 149–170 and 158–338 ms in three runs), against 500 ms; a broken project layer to the status bar saying so 203 ms (232 ms on battery; 404–463 ms before the report named the layer); Accept on the review card to the status item painted 112 ms (201–299 ms on battery); no page reload in any of them; the workbench never blank while a layer's file and the starter's file were deleted (0 samples of 16 ms without it). At load average 47 one run took 1,566 ms for its first save and 799 ms for the broken layer: the core's builds share the machine.
- **Tests.** `test/pbt/layers` (qcheck, 17 properties): the settings laws (associativity, identity on both sides, idempotence, top wins with clearing, lock wins, `resolved`, reading back); fallback against a model of building (2,000 cases: the whole stack, the last good one or the longest prefix that builds, the blamed layer, never empty unless the starter breaks) and with teagent on random stacks of good and broken layers (unparsed, mistyped, binding ⌘P, importing a missing module), with the states every program is told; discovery and `replaced`; rules interpreted from `Rules.elm` (Started once, Entered once per entry, nothing when the same layout is seen again); Save as code interpreted from `Placement.elm` (the saved frame shows each stack's pick and each split's sizes; the saved layer over a starter with no arrangement shows what the arrangement showed); the coverage check's second table on the starter interpreted for random contexts (every command and binding runs an Action naming a declared view or layout, none is `Tell`, none binds a system key, ids unique; the status bar says a layer is off exactly when one is). `pbt_frame` checks the saved layer compiles; `pbt_node` the `--safe` switch. `test/e2e/workspace-os.mjs` (47 checks, the done-when end to end).
- **Budgets** (os.md §4.6, on power, the same load): `PACK_WIDGETS=all workspace-pack.mjs` 97 of 97, first render 457 ms to the Explorer's tree, keystroke to paint p95 11.4 ms, a sash drag 9.3 ms per frame p95 with no long task and one commit; the pack's views only 507 ms to the Explorer; `perf.mjs` 10 of 10 (keystroke p95 8.8 ms, 0 bytes of rendering in the log). On battery Chrome drew at 30 Hz and every frame budget failed at 30–35 ms with main-thread work under 10 ms, as before this branch.
- **Suites.** `dune test --force` green (with `test/pbt/layers`); `workspace-pack.mjs` 97 of 97 with `PACK_WIDGETS=all` and 95–97 of 97 with the pack's views (misses: the 30 Hz frame budgets on battery, and once an agent's `git worktree add` failing at load average 13); `layout.mjs` 2950 of 2950 built-in and 617 of 617 with `TEAIDE_LAYOUT_WORKSPACE=classic-ide`; `render.mjs` 7 of 7; `pbt.mjs` 16 of 16; `palette.mjs` 24 of 24; `agents.mjs` 31 of 31; `workbench.mjs` 63 of 63 on power; `mobile.mjs` 69 of 69; `threads.mjs` 43 of 43; `demo/check.sh` 162 OK. `workspace-pack.mjs` now waits for the moved editor's surface to show before focusing it: at 30 Hz the click's frame came after the focus and Space opened the palette.

## 2026-11-22 · Every suite through the pack's chrome (parity list 7) and the decision toast
The last item of the Classic IDE pack's parity list: the suites that drove the built-in chrome (`cds-side-nav-link`, `#code`, `#command-line`) now do the same journeys through the pack's, and every journey that could not be done in the pack was a gap, fixed in the pack or its compositor, not in the test.
- **One switch for every suite.** `test/e2e/chrome.mjs` holds what differs between the two workbenches: going to a place or a screen (the side navigation, or the palette's "Show …" opening a document of the editor area), the composer (the header's command line, or the agent pane's), what the shell said (toasts, or the status bar's message), the tokens and the core's connection (header, or status bar), palette commands by name, the screens on offer, a dock view through its rail item. `TEAIDE_WORKSPACE=classic-ide|builtin` picks one; unset, a suite runs the shell's default and stops at once if the other chrome was drawn. A suite's checks and their names are the same in both modes. In a pack `#code` is the workbench and `#screen` the document in front (a screen, the gallery, the projects), so selectors inside a place hold in both. The live server hosts the packs when `TEAIDE_LIVE_PACKS` names them (its script then waits for a line on stdin, so the board is open before the first event); the sandbox hosts the built packs. `layout.mjs` in a pack walks the pack's own states, then the built-in walk through the pack's chrome, looking at cards and screens in the pack's Screens layout (`TEAIDE_LAYOUT_WORKSPACE` is gone).
- **Gaps found and fixed** (each because a suite could not do its journey in the pack):
  - The agent pane's composer had lost its `id`: Carbon's Lit elements take `id` as a property of their own and do not reflect it, so `Html.Attributes.id` set nothing; `attribute "id"` on `cds-*` elements.
  - The gallery's cards never drew in a pack: the shell forgot which cards had come into view whenever the built-in place was not the Widgets page; it keeps them while the gallery is an open document. Its cards now follow the editor area's width (one column under 75 rem).
  - A screen opened as a document had lost its page header with every action in it (the Debugger's Start, Search's Replace all, GitHub's and the integrations' header buttons): `Widget.page` takes the density, and Dense draws the header as a 40 px bar (what it says at the left, the actions as `sm` buttons at the right); `render.mjs` checks the bar keeps the words and every action at any document width.
  - The tokens in the status bar were compacted ("4.2k") with no exact count: the item's tip says the count.
  - The unread notifications had no number anywhere in a pack (the header's bell has no badge, visual.md 2.15): the status bar's bell carries it.
  - Presence said every person in a pack was on "Code", and following them did nothing: `x-people` reports the document in front (a file, the board, the gallery, a screen) and following opens it.
  - The Ask threads' pane in the bottom panel is `#threads-panel`, as the header's panel is.
  - `?workspace=builtin` was read as a pack named "builtin"; it names the built-in screens.
  - Palette options carry their command's id (`data-command`) and both palettes name commands with `.palette-name`, so suites find a command by its name.
  - From the parallel branches merged here: an Outline view under the Explorer and the editor's own diagnostics as the Problems view (`System Outline`, `System Problems`), the editor area's side pane with References and Hierarchy, the rail finding its stack inside a split (`Placement.holding`, property-tested), the status bar's problems count in words, Escape closing the dropped palette's tool form, editor surfaces carrying their group; the Explorer's Copy path and Copy relative path (menus with copy entries, `Widget.menuCopy`, property-tested in `render.mjs`), Find and Replace in files focusing their field in the Search view, a Timeline view in the bottom panel; and the integrations' and GitHub's journeys (see the results).
- **The decision toast** (visual.md 2.14, the rest of parity item 6). A question that blocks an agent, or a consent card, is an actionable Carbon toast in a pack while the agent pane, which shows it as a callout with its rulings, is out of sight (folded, or another view in its stack; `Chrome.visible`), so it repeats nothing the person sees and covers nothing they work in (the first version, always shown, covered the comment box of `collab.mjs` and an editor tab of `workbench.mjs`) (low contrast, "Review" opens the queue on it, "Not now" puts it away for the session); at most two show, newest first. They sit at the editor area's bottom right, as VS Code's do, through CSS anchor positioning (`anchor-name` on `.wb-editors`; without support they fall back under the header), inside the workbench's stacking context under the header's menus: never over the agent pane, the docks, the editor tabs or a header menu (each placement tried first failed a suite: the top right covered the second group's tabs and the layout menu). They take neither the focus (Carbon's `hasFocus` is on by default and closed every open menu when a toast arrived) nor Escape (Carbon's `closeOnEscape` hid a toast without telling the shell). Errors are toasts there too; news and cautions stay in the status bar. `workspace-pack.mjs` checks there is no toast while the agent pane shows the question, then with the pane hidden the toast, its place, that it leaves the focus alone, Review, and Not now while the question still waits.

## 2026-11-22 · The Classic IDE pack is the default
With the parity list done, the shell runs the Classic IDE pack when the address names no workspace. `?workspace=builtin` (or the palette's "Switch workspace: built-in screens", remembered per browser) runs the built-in screens, `?workspace=classic-ide` or "Switch workspace: Classic IDE pack" goes back; a browser that chose the built-in screens before keeps them. The choice is stored by name (`builtin` or the pack's), never as an empty value. Phones and tablets in the Mobile arrangement keep their own form whatever the workspace (`mobile.mjs` pairs and drives them in both). The e2e suites' default runs are now the pack's (`chrome.mjs`'s default); the suites that have no pack mode yet open the built-in screens explicitly (`chrome.builtinOnly`): preview, terminal, tests, scm, debug, debug-next, orchestra, remote, auto, gaps and soak.
- **Results after the switch** (Apple M5, headless Chrome; the branch with main's workspace program merged). The default runs are the pack's:

  | Suite | Default (the pack) | `TEAIDE_WORKSPACE=builtin` |
  | --- | --- | --- |
  | shell, sandbox, gallery | 15/15, 32/32, 18/18 | 15/15, 32/32, 18/18 |
  | agents, threads, assist, collab, mobile | 31/31, 43/43, 48/48, 28/28, 69/69 | the same |
  | workspace, palette, dream | 51/52 (the search typing budget, load), 24/24, 60/60 | 52/52, 24/24, 60/60 |
  | workbench, editor | 63/63 and 62/62 on power; on battery the keystroke budgets fail at about 33 ms (Chrome at 30 Hz, main-thread work 3–12 ms) | the same; editor's "breakpoints set elsewhere" flaked once ([2,7]) |
  | perf | 9/9 on power (first render 322 / 424 ms, keystroke p95 9.8 ms, 0 bytes in the log); on battery the keystroke budget | 8/9 on battery (the keystroke budget) |
  | workspace-pack, workspace-os | 104/104 on power (first render 382 ms with the pack's views, keystroke p95 9.7 ms, drag p95 9.1 ms, 0 bytes); 47/47 | (pack suites) |
  | github | 98/98 three times on the branch; 97/98 once after the merge (PR × Sentry × tests, its screen not yet drawn) | 98/98 in 3 of 6 runs: the Actions list redraws under the click on its run (a known flake, the unchanged suite too) |
  | integrations-native | 492/493 (Linear lost the core once at load 46; 24/24 alone) | 500/501 (the cross block's side-nav click; 11/11 alone) |
  | layout | 3565/3566 over 81 states: the pack's 14, then the built-in walk through the pack; the miss is the gallery in the Code layout at 1024 px, whose editor area is about 300 px (the same at the branch's base) | 3170/3170 over 72 states before the last merge; 3168/3170 after it (the Widgets page's Stripe billing card squeezes a column at 1440 and 1280 px; not looked into) |

  `render.mjs` 8/8 (two new properties: the dense page bar; menus with copy entries), `pbt.mjs` 16/16, `dune test` passes. Budgets of os.md 4.6 on power: first render ≤ 1 s with all widgets (`perf.mjs` with 140 widgets 322 ms to the chrome, 424 ms to the first card), keystroke to paint p95 9.7–9.8 ms, the sash drag 9.1 ms per frame with no message to the core until one commit, 0 bytes of rendering in the log.
- **Left:** the suites with no pack mode yet (above); the gallery's cards in the Code layout at 1024 px; the pack gallery's empty state and the Pin result still name "the side navigation"; the project's Problems widget has no tab in the bottom panel (the editor's diagnostics took it); a CodeMirror hover over the first lines of an editor paints under the header.

## 2026-11-23 · The Tiled pack: a second preset where everything is a tile
A second starter pack, `packs/tiled/`, beside the Classic IDE pack: TeaIDE as a tiling window manager (i3, sway, dwm, Hyprland, Zellij). No docks, no rail around an editor: the whole centre is a tiling of equal tiles (an editor, a terminal, a review, an agent's thread, a widget or a screen, the Explorer, what waits) over nine workspaces, laid out automatically, driven from the keyboard after a leader and with the mouse. `?workspace=tiled`, the palette's "Switch workspace: Tiled pack", or the layout menu's "Workspace: Tiled" selects it; it is remembered like the other workspaces.
- **A general primitive, not a tiled-only frame.** `Desktop.Center` gains `Tiles (List Space)` beside `Documents (List Ref)`: a `Space` is a name, a `Tiling` (`Tiled tiler axis | Monocle tiler axis`, tilers `Dwindle | Master | Even`), the tiles it starts with (`ViewTile id | DocumentTile ref`) and the kinds of document it takes (`Files | Reviews | Screens | Places`, i3's `assign`). Any pack may tile its centre and keep docks and a rail around it; a desktop with no header items has no header, one with an empty rail no rail. `Action` gains `Arrange Arrangement` (focus, swap and resize toward a direction, show and send to a workspace, promote, step, lay out, the next layout, monocle, the other axis, close, spawn a view in a new tile, open the next document in a new tile) and `Lead`; `Desktop.Modifier` gains `Leader` (a key after the desktop's leader, as tmux's prefix); `Trigger` gains `ChangeStaged` and `Ref` gains `NewestReview`, so a rule opens an agent's change for review when it is staged; the status bar's indicators gain the workspaces' tags, the layout menu, the focused tile's title, the review queue and the command centre (a desktop with no header still opens the palette and the queue with the mouse); `System` gains `Hints`, the desktop's keys as a tile. The core reads all of it (`Layers.Desktop`, `Layout.Frame`: a proposal's preview, the coverage check, Save as code).
- **The tiling model** (`shell/src/Tiling.elm`, pure Elm on lists, compiled into the shell and interpreted by the property tests). xmonad's and dwm's, not i3's free tree: each workspace is an ordered list of tiles with one focused (a zipper, so a focus that is not a tile cannot be written); its layout turns the order into splits (dwindle halves what is left at each step, alternating the axis; master puts the first tile beside a stack of the rest, 62/38; even gives equal parts; monocle shows the focused tile alone with a tab strip of the others); "split direction" is the layout's axis (columns or rows, master beside or above its stack, dwindle across or down first). A new tile goes before the focused one and takes the focus; a closed or sent focused tile gives it to the next, else the previous. Splits are keyed by workspace, layout and place, panes by position, so a dragged ratio stays with the place when tiles move. Why not a free tree: an automatic layout has nothing to normalise, every operation is total on a list, and the tree's invariants (two parts or more, positive weights, every tile once) hold by construction; the person still moves tiles anywhere (swaps, drops beside, promote) and keeps sizes per place.
- **The person's arrangement.** The tiling is one snapshot per sheet, `layout.commit` `tiled {spaces: [{space, tiler, axis, zoom, tiles, focus}], current}` (`core/layout/arrangement.ml` keeps workspaces 1–9 once each, every tile on one workspace once, the focus among its tiles), per person and form of device like every sheet; sizes stay `resized` per split; documents stay per device. Every gesture commits once: a key, a drop, a gap let go. The compositor's own session (the leader, the marked workspaces, where the next document opens) is never committed. The protocol generator now orders records and variants by what they name (`tile_space` is a record of variants inside a variant), instead of plain records, then variants, then the rest.
- **Tiles and surfaces** (`shell/src/Tiles.elm`). A tile is a 24 px title bar (icon, title, a file's folder, unsaved or read-only mark, the actions its content lifts, monocle and close) over an empty `x-slot`; the current workspace's tree is nested `x-split`s, so a gap is a sash: 120 Hz with nothing to the core until one commit, ⇧/arrow keys on it, and `split-nudge` for the keyboard's resize. Every tile's surface lives in the surface layer (os.md §4.5): a document tile's editor is its tab's (`Code.tiled`, `Code.Editing = Tiling`: every tab a surface, none hidden by its group); a view tile's is `view:<id>` (`view:terminal~2` for another terminal: a new shell). Surfaces of other workspaces' tiles and of those monocle hides stay in the layer, placed away and without their display marker (no frames for them), so nothing is ever recreated by retiling, switching workspaces or sending a tile away and back. The focused tile has a 1 px `$border-interactive` edge and a 2 px one atop its bar, drawn over its surface; gaps are the 1 px `$border-subtle-00` hairlines; the status line is the 24 px bar of visual.md 2.7.
- **Documents in tiles.** Code still holds the open documents (`Code.revealed` says which tab something asked to show); the compositor places it: a document already shown is focused where it is (switching workspace); one whose kind a workspace takes opens there, without moving the person, and marks that workspace's tag (i3's urgent workspace); a file opens in the focused editor tile, else the workspace's first editor tile (the keys tile counts as one: a file opened from it takes it over), else a new tile; "Open a file in a new tile" (⌘; O) and everything else (a review, a screen, a place) opens a new tile. So go to definition and the Explorer reuse an editor tile, as an editor group would, instead of filling the workspace. Closing a document tile closes its document.
- **Keys.** The leader is ⌘; (Ctrl+; elsewhere): no browser, macOS, CodeMirror or xterm binding uses it, and it is not a system key (os.md §6.3); then H J K L or the arrows focus, ⇧ swaps, ⌥ moves the edge (an arrow again within 0.7 s repeats, as tmux's repeatable keys), 1–9 and ⇧1–9 show and send, ↵ promote, Space next layout, D V C dwindle, master, columns or rows, S the other axis, M monocle, Tab and ⇧Tab step, X close, T terminal, O open in a new tile, E A W G / B R the Explorer, the agents, what waits, source control, search, the board, the newest review; ⌘1–3 show workspaces 1–3 (the editor-group keys of the Classic pack). While the leader waits, a which-key panel lists the next keys; the keys tile and the palette list them too. Elm's `Browser.Events.onKeyDown` cannot take a key before CodeMirror or xterm, nor prevent ⌥H from typing "˙" (R-D50), so `<x-leader>` (`shell/www/leader.js`, drawn by Chrome for a desktop that binds `Lead`) takes the leader and the next key at the window in the capture phase, by their place on the keyboard (`KeyH`, `Digit3`), and tells Elm.
- **The mouse.** A title bar dropped on another tile's middle swaps them; on an edge, before or after it; on a workspace's tag, sends it there (`elements/js/drag.js`, drop zones over the tiles while one moves, one event on the drop). A pointer pressed in a surface focuses its tile (`surface-focus`, never the focus moving by itself: an xterm that takes the focus back after its tile went to another workspace pulled the person there). Double-clicking a title bar is monocle.
- **Agents.** Workspace 2 (Agents) holds the agent's thread and composer (IdeAgents), its evidence and what waits (IdeReview), and takes reviews: the pack's rule `{ on = ChangeStaged, run = Open NewestReview }` opens a staged change's review there; when the person is elsewhere it lands without moving them and marks tag 2; "N need you" and the queue count stay in the status line, and a question while the agent tile is out of sight is the decision toast (`Chrome.visible` reads the tiling: the view's tile on the current workspace, or monocle's focused one).
- **Starters, stacks and Save as code.** The core builds a workspace program per starter pack it ships (`Host.workspace.starters = [classic-ide; tiled]`, each with its `<Starter>Workspace`, last good stack, `stack.json` for the default and `stack-<pack>.json` for others, and its own `workspace.context` by the asking widget's pack); the person's and the organization's layers apply over either starter. Save as code from the layout menu writes `TiledLayoutTiles.elm` with a `Tiles` centre (each workspace's name, layout, tiles in order, kinds; the focus and dragged sizes are not code); a layout saved over one starter (`<Starter>Layout<Name>`, marked by its header) applies over that starter only, so the Classic pack never gets a Tiles layout.
- **Mobile.** A phone and a narrow window keep the Mobile arrangement (`shell/src/Mobile.elm`), whatever the workspace, as for the Classic pack: its screens are the phone's own switcher. When a phone asks for the workbench (`?arrangement=workbench`), the tiled centre is monocle whatever the workspace's layout (the phone's form has its own sheets, so nothing is lost on the desktop): one tile under the strip of its workspace's tiles, the tags in the status line (names hidden under 40 rem).
- **Tests.** `test/pbt/layout/pbt_tiling` (qcheck, the shell's `Tiling.elm` interpreted by teagent, random sequences of every operation and of saving and reading back): every tile once on one workspace and nine workspaces; the tiles are what was opened less what was closed, a replaced tile giving way; the focus a tile of its workspace; the layout's rectangles inside the area, apart, adding up to it, each tile once (monocle: the focused one), with and without dragged sizes; directional focus comes back whenever the reached tile has one neighbour back there; a keyboard resize names a split and one of its sashes; layouts keep the tiles, their order and the focus; a tile sent away and back leaves the other workspace as it was and is focused again where it came from, in its place unless it was the last; the saved form reads back as itself. `pbt_arrangement` (a tiled commit keeps the latest tiling, workspaces once within 1–9, tiles once, focus among them; reset drops it), `pbt_frame` (frames with `Tiles` centres read back from the wire and Save as code compiles to that frame), `pbt_stack` (a saved layout applies over its own starter only), `pbt_coverage_tiled` (every command and binding of the Tiled starter runs an Action naming what the desktop declares, none a system key; the status bar says a layer is off exactly when one is). `test/e2e/workspace-tiled.mjs` (79 checks: the status line and the first workspace; first render; a file from the Explorer taking the keys tile over, a second one reusing it; keystroke to paint in a tile's editor; ⌘; then focus, swap, promote, the four layouts, the other axis, monocle with its switcher and its hidden surfaces kept away, step, master, two keyboard resizes each committed once, a new terminal with its own shell, close; workspaces shown, a tile sent away and back with the same `x-editor` and `x-terminal` and no new pty; a title bar dropped on a tile's middle, on its bottom edge and on a tag; a gap dragged at frame rate with nothing to the core and one commit; a reload keeping tiles, order, layout, focus, sizes and the file; the agent's goal, question, toast on another workspace, answer from the queue, the review landing on the Agents workspace and accepted in its tile; the board opened from workspace 1 landing on Screens and marking its tag; the palette's leader keys; Save as code built over the Tiled starter only, Reset to it; switching to the Classic pack and back; a phone in monocle; no rendering in the log; no page errors) and `TEAIDE_WORKSPACE=tiled layout.mjs` (14 states at four viewports: the first workspace, a file, four tiles, columns, rows, monocle, dwindle, master, the leader's keys, the agent's question and review, Screens, Checks, the palette).
- **Found on the way and fixed for every pack.** A split inside another split's block lost every `split-resized` after its first (R-D51: Dartea caches an event's route on its target and the cached route skips the target's own handler); `elements/js/define.js`'s `emit` drops the cached route, so a second drag of a dock's inner sash in the Classic pack commits too. A nested split's `split-resized` also bubbled into its parents' handlers, each committing the inner sizes under its own key; a split now takes only its own (`detail.key`). An element that takes the focus back by itself (xterm) moved the person to its tile's workspace: a surface focuses its tile on a pointer only.
- **Results** (Apple M5, headless Chrome; the power switched between battery and AC during the session). `workspace-tiled.mjs` 77/79 on AC before the last fix (the two misses were the second keyboard resize, then fixed: R-D51) and 77/79 after it on battery, where only the two frame budgets missed (Chrome at 30 Hz, frame p50 33.3 ms, main-thread work p95 9 ms). Budgets on AC: first render 769 / 782 ms to the tiles and the Explorer's tree (536 / 547 ms on another run), keystroke to paint p95 11.9 ms, a gap dragged at 9.3 ms a frame p95 with no long task, nothing to the core until one commit, 0 bytes of rendering in the log. `TEAIDE_WORKSPACE=tiled layout.mjs` 616/617 then fixed (a review's long title cut in the status line at 1280 px; the first run's columns starting from the master's kept sizes, 4 px too wide, fixed by drawing a new root split for a new layout). `pbt_tiling` 9/9 (several seeds), `pbt_arrangement` 10/10, `pbt_frame` 4/4, `pbt_stack` 4/4, `pbt_coverage_tiled` 2/2; `dune test --force` green; `pbt.mjs` 16/16; `render.mjs` 8/8; `palette.mjs` 24/24; `mobile.mjs` 69/69; `demo/check.sh` 162 OK.
- **After merging main (0672f54).** The core loads the organization's packs and builds a stack per starter; `Action` keeps `Lead`, `Arrange` and main's `Steps`. A starter other than the default is now built lazily: its program and its stack start only once a compositor shows its surface (`Host.wanted`, from `Display.shown` of `<Starter>` or `<Starter>Workspace`), so the Classic pack's startup and first render never pay for the Tiled pack. `perf.mjs` on power at load average 5–9, alternating builds: this branch 387 / 448 and 276 / 423 ms to the chrome and the first card, main 288 / 342 and 440 / 548 ms; switching to Widgets 161–183 ms on both (over its 150 ms budget on main too); keystroke p95 9.3–9.4 ms on both. The earlier 1149 / 1292 ms were the load (average 20). `workspace-pack.mjs`'s Rename step, a flake on main too, now opens the pane menu again until its item is visible and on top (the Explorer redraws its header while a new file settles).
  On battery at load average 6–26 after the merge: workspace-tiled 77/79 and workspace-pack 102/104 (default and `PACK_WIDGETS=all`; Rename passes; the misses are the 120 Hz frame and keystroke budgets, at 33–34 ms, which is battery throttling to 30 Hz); onboarding 52/52, queue-external 43/43, workspace-os 47/47, mobile 69/69; layout 3653/3654 (main's threads gallery cuts the "Applies to" header at 1024 px); tiled layout 616/617 twice, 1280 px clean, with the miss being one 1.5 s wheel check on a different state each run under load; `dune test` and `demo/check.sh` (163) pass.
- **Left.** Monocle draws the tile's own bar under the switcher (a little redundant); the which-key panel lists every leader command, grouped only by the keys tile; "Open X in a new tile" for views is `Spawn` (a terminal) or Show (the others focus their tile); a person's own leader cannot be rebound by a layer except by replacing the `Lead` binding; the arrangement keeps the focus per workspace but not a most-recently-used order (focus after a close goes to the next tile, as xmonad's); the Tiled pack shares the Classic pack's widgets by name (`IdeExplorer`…), so removing that pack folder leaves its views as hints; WebKit (Tauri) is not checked for the leader's capture listener.

## 2026-11-23 · External pull requests in the review queue
Step 1 of the product order: pull requests from GitHub land in the same review queue as TeaIDE's own agents' diffs, whichever agent or person wrote them, and the person rules on them there.
- **The core reads GitHub, not a widget** (`core/inbox`, the `inbox` library). `Inbox.Pulls` reads the open pull requests of the project's github.com remote through the `github` integration (the demo server or github.com: the same tools, `list_pull_requests` and `pull_request_read`'s get, get_files, get_commits, get_check_runs, get_status, get_review_comments, then `issue_read` for the linked issues) when GitHub connects and every `TEAIDE_QUEUE_EVERY` seconds (120). A widget would only run while someone looks; the queue must fill without anyone looking, and its writes must go through the same consent path whoever looks. The GitHub face of it is a widget: `demo/widgets/86-AgentPullRequests.elm` (the queue by agent, Refresh from GitHub, a row opens the review), over the core-hosted `queue` integration (`pulls {vendor, standing}`, `refresh`).
- **Which pull requests land:** every open one an agent wrote, and those of people or other bots that request the signed-in person's review; drafts wait. The repository is the project's github.com remote only, never the account's first repository: the queue asks for decisions, so it does not guess (the GitHub widgets still fall back for browsing). A pull request read and left out is remembered by its update time, so a refresh does not read it again.
- **Attribution is total and one** (`Inbox.Attribution`): from the author's account, `Co-authored-by` trailers of its commits, markers in its body, the apps of its check runs, its labels and its branch, the strongest kind of signal that names an agent wins in that order; a tie inside one kind goes to Claude Code, Codex, Cursor, Copilot, Devin in that order; with no signal the account decides between a person and another bot. The result is `attribution {vendor, signal, also}`: the signal that decided and every other one that agrees, so the evidence says how it was told. What tells each vendor:

  | Vendor | Account | Trailer | Body | Check app | Label | Branch |
  | --- | --- | --- | --- | --- | --- | --- |
  | Claude Code | `claude[bot]` | `noreply@anthropic.com`, a name starting with Claude | "Generated with [Claude Code]", `claude.com/claude-code`, `claude.ai/code` | `claude` | `claude`, `claude-code` | `claude/` |
  | Codex | `chatgpt-codex-connector[bot]` | `codex@openai.com`, Codex | `chatgpt.com/codex/tasks/` | `chatgpt-codex-connector` | `codex` | `codex/` |
  | Cursor | `cursor[bot]` | `cursoragent@cursor.com`, Cursor Agent | `cursor.com/background-agent`, `cursor.com/agents`, "Open in Cursor" | `cursor` | `cursor` | `cursor/` |
  | Copilot | `Copilot`, `copilot-swe-agent[bot]` | `…+Copilot@users.noreply.github.com` | `gh.io/copilot-coding-agent`, "Copilot coding agent" | `copilot-swe-agent` | `copilot` | `copilot/` |
  | Devin | `devin-ai-integration[bot]` | `…+devin-ai-integration[bot]@…` | `app.devin.ai/sessions/`, "Link to Devin run" | `devin-ai-integration` | `devin` | `devin/` |

  Who asked: a body's "Requested by @x" (Devin), else the author when a person opened it (an agent used locally, as Claude Code), else the first assignee that is not a bot (Copilot). The task: a "## Prompt" or "## Task" section or a "Prompt:" line, else the first linked issue; the task link is the vendor's session or task URL when the body has one.
- **One item per pull request, whatever order refreshes saw it in** (`Inbox.Queue`): the log keeps `pull.landed {snapshot}` (the whole parsed pull request), `pull.ruled` and `pull.ended`; the fold is a join: the newest snapshot by update time, then revision, then the whole snapshot; rulings accumulate; an ending stays. A refresh appends a snapshot only when it changes the fold, so repeats land nothing and the queue survives restarts as the fold of the log. A new revision after "Ask for changes" reopens the item, as a reworked diff does.
- **Rulings are GitHub reviews behind the consent card** (`Inbox.Write`): Accept approves, Ask for changes requests changes with the note as the review body, a note alone comments, each one `pull_request_review_write create` on the revision the person read (`commitID`), one-to-one and read back by `Write.ruling`. Every ruling asks the consent card, on the demo integration too, with the new asker `review` (the pull request); "Always" is never offered for it. Only the owner rules (`pull.rule` from the launch token, like `layer.accept`); it runs off the socket's loop so the card can be answered on the same socket, and the shell that ruled brings the card up itself. GitHub's review threads show as notes under their file and line; the person's own notes go as the review body (line comments would need a pending review and three writes, three cards).
- **The journal is the audit trail:** `pull.landed` (who asked, which agent and how that was told, the files it touches), `consent.asked`/`consent.answered` (the write and the person's answer), `pull.ruled {by, name, review}` (who approved and what GitHub answered). `test/e2e/queue-external.mjs` reads it back.
- **The same review, everywhere it is drawn.** The queue card (built-in screens and the pack's modal) shows the vendor tag with Carbon's AI label, how it was told, who asked, the task, branch, checks, linked issues and each file's patch with GitHub's threads (`Widget.ReviewDiff`), the note, Ask for changes and Approve. The pack opens it as the same review document as an agent's diff (`review:owner/name#n`): files, `+N −M`, "Change n of m", Viewed marks, the rulings (new `Ruling` cases `AcceptPull` and `ReturnPull`, drawn as "Approve on GitHub" and "Ask for changes"); a unified patch becomes one `x-diff` per hunk, its `@@` header above it (x-diff numbers from 1). The evidence view follows it: Written by (the signal and what agrees), Asked, Checked (each check run), Decided (rulings and GitHub's threads), Commits. The queue filters by agent (a content switcher: All, TeaIDE agents, then each vendor with its count); TeaIDE's own items come first, pull requests after, since they hold nothing up. The pack's review navigator (`IdeReview`, editable Elm) lists them by agent through the new `Bus.pulls`, and the Review layout opens one when no agent's diff waits. The phone's inbox takes them too.
- **Offline fixture:** the taxonomy world gains #102 (Claude Code used by a person: trailer and footer), #103 (Codex: task link, label, branch), #104 (Cursor: trailer, prompt section, links), #105 (Copilot: its account, its check app, an assignee who asked), #106 (Devin: its account, "Requested by", a failing check), after the existing pull requests so the GitHub screens keep their order; the demo server answers users' `type` and check runs' `app`, and `World.Github.checks` holds app check runs. `demo/run.sh --project taxonomy` adds the `github` remote so the demo's queue fills. Tests reach it as a live entry (`teaide-mcp github` over stdio), so every write asks the card and nothing touches github.com.
- **Seams:** OS-9's audit export reads these events as they are; OS-5's org policy can later decide which vendors may land or who may rule (`Pulls.rule` is the one place that writes). Shared queue (step 2) needs `pull.rule` from invited people; today it is the owner's.
- **Tests:** `test/pbt/inbox` (9 properties, 300 cases each): detection is total and sound (the deciding signal is in the metadata and names the vendor; a person or bot only with no agent signal), stable under any order of labels, commits and checks, precedence (the strongest kind wins, then the vendor order; an agent's own account wins whatever else is said); a pull request maps to a snapshot whose JSON and event round-trip; any refresh order and any repeat give the same queue, merge is commutative, associative and idempotent, `news` is exactly what changes the queue; a ruling maps to exactly one review and back. `test/pbt/core`'s consent property now covers rulings (never "always"). The e2e results follow.
- **Results** (Apple M5 on battery, other agents' suites running): `queue-external.mjs` 43/43 in the pack and 36/36 on the built-in screens; `dune test` passes (`test/pbt/inbox` 9/9); `agents.mjs` 31/31 in both; `workspace-pack.mjs` 104/104, then 102/104 on battery at 19 % (the keystroke and drag frame budgets, as on battery before); `github.mjs` 97/98 in both (PR × Sentry × tests: the triage card stays empty, three runs in a row, not yet bisected; the suite now also copies `86-AgentPullRequests.elm`, the prime suspect); `perf.mjs` 7/9 on battery (switching to Widgets, one widget update); `layout.mjs` did not reach its checks because personal layouts saved in `~/.config/teaide/workspace` replace the Explorer (to rerun with `TEAIDE_CONFIG` pointing at an empty folder).

## 2026-11-23 · Onboarding and native work objects (OS-8), Step 3 of the demo
A backend newcomer joins the Dream team and their first day happens inside the team's workspace (`docs/os.md` §12, §13, §19 OS-8): `demo/run.sh --step 3`, end to end in `test/e2e/onboarding.mjs` on the replay provider.
- **Joining.** The person's TeaIDE folder holds `profile.json` (`{person, role, team}`), written when they accept the organization's invite, and `org/`, the organization's workspace checkout (`docs/os.md` §8.2, file-backed until OS-6). The role names the role layer the workspace program applies (OS-3's `roles/<Role>.elm`). The core logs `member.joined` the first time a project's journal sees the person: the metric starts there.
- **The Welcome workspace** is layers, not a screen of the shell: the organization's `Org.elm` (the Dream team menu in the header, Handbook and Team board on the rail's foot, People beside the agent pane, palette commands) and the role's `roles/Backend.elm` (Welcome and Tour placed before the starter's layouts, so a new backend member starts in Welcome; First tasks and Welcome on the rail of every layout). Their widgets are the team's pack in the organization's workspace (`<org>/packs/dream-team/`: Welcome, Tour, FirstTasks, People, Handbook, TeamBoard), which the core loads after the shipped packs. They had to be pack programs: the shell gives compositor actions (`Show`, `Open`, `Switch`, `Choose`) only to pack programs, so a project widget's "Take the tour" was drawn disabled. A decision program that tailors the Welcome layer (os.md §12.2) waits for typed answers (R-T24) and OS-7; the role layer gives it meanwhile.
- **The tour** is a layout and a widget of notes: each stop's Next is `Action.Steps [Choose "Tour/step" next, Open (Hosted widget)]` (new: `Steps` runs several compositor actions in order, a `Tell` among them left out), so where the person is in the tour is their own pick, journaled in `arrangement.committed`, and "toured" is the pick of its last step. Nothing reaches the core but the commit.
- **Who owns what.** `git.git_owners {path?}`: the CODEOWNERS file GitHub would read (`.github/`, the root, `docs/`), every rule, the lines GitHub skips with why (`!` negations, `[…]` ranges, malformed owners, a dangling escape), the owners of the path by the last matching rule (a directory owns its subtree; `docs/*` only its children), and the ten most active authors under the path by `git log --numstat` (no merges, grouped by email). `integrations/codeowners.ml` parses GitHub's syntax totally (CRLF, a BOM, escaped spaces and `#`, trailing comments, UTF-8) and prints a canonical form. The People view joins the handles with the organization's `people.json`.
- **The mentor** is Ask mode with the team's context: the replayed program reads the code and the shared thread "Adding a route to dream-web" through `Agents.thread`, and the answer cites both. A source that is a shared thread's sheet (`.teaide/threads/<id>.jsonl`) now reads "Shared thread …" and opens the thread instead of the file. A question it cannot answer does not become a thread to the owner yet.
- **Access requests** are the organization's, so they live in its workspace: one sheet per request (`access/<id>.jsonl`; requested, allowed, denied), settled by the earliest answer, so cores that read the lines in any order agree. `onboarding.request_access {capability, reason}` is a reading tool, like `os.propose_layer`: it changes nothing until an approver answers, so a widget's call needs no consent card on top of the approver. Each core reconciles the sheets with its journal every 2 s: the requester's logs `access.requested`; a core whose owner the policy names an approver of the capability logs `access.asked`, a card in their review queue (`Board.Requested`, the queue's Allow and Deny, A and R, the phone's inbox); Allow and Deny are `access.answer`, the owner's own command (a guest, a phone or a non-approver gets `owner_only` or `not_an_approver`); Allow writes the grant into `policy.json`; the requester's core logs `access.granted` and turns the integration on (`Integration.Hub.choose`, on the side the policy names: `demo` in the demo, on the Dream world's Sentry). The approver is another session in the full sense: Maya Chen's own core, on the organization's workspace, with her own profile. A guest of the newcomer's core could not approve (it is not the owner), and should not: the approver is the organization's, not the project's.
- **Native work objects** (`core/work`): issues and boards as events with ULIDs and hybrid clocks (from `core/chat`), registers held by the latest writer by (stamp, id), links and comments that only grow, `imported {origin}` (the earliest counts), one sheet per object (`work/<id>.jsonl`, union merge). Threads stay `core/chat`'s. A Jira export (the issue search JSON, ADF read as text) or a Notion export (Markdown and CSV) dropped into the organization's `imports/` is imported on start and when it changes: Jira issues keep their keys and addresses (DREAM-12 stays the handle; the native id is derived from the site and the key, so importing again adds nothing), a link between exported issues becomes one native link (recorded from its outward side whichever side listed it), a link outside the export keeps pointing at Jira, and the project becomes a board with its statuses as columns; Notion pages become docs whose front matter keeps the page id and whose links to exported pages point at the imported docs. The `work` integration reads them (`issues`, `issue` with links both ways, `boards`, `docs`, `doc`) and changes them (`create_issue`, `update_issue`, `comment`, `move_card`, through the consent card from a widget).
- **Docs with live widgets.** A ```` ```widget Name ```` fence in a document draws that widget in place, embedded as `Widget.embed` does, and the core counts such a document as embedding, so the widget computes only while the doc shows. Arguments after the name are not passed: a widget is one process, not an instance per fence.
- **The metric.** `onboarding.progress` folds the journal (`Onboarding.Progress`): joined, toured, asked (a question answered), allowed (an access the person asked for granted), started (a goal), accepted (a change), merged (`diff.merged`, into the goal branch); the time to a first merged change is the first merge after joining minus joining. The organization keeps each member's time (`onboarding/<person>.json`), so the Welcome screen shows the team's median beside the newcomer's.
- **Demo data.** `demo/org/dream` (people, policy, the layers, the pack, docs, the Jira export DREAM-10 to DREAM-17 with links in and out, a Notion handbook of three pages, three earlier hires' times), `demo/projects/dream-demo/CODEOWNERS`, `demo/agents/onboarding.json` (the shared thread, the mentor's question, the goal DREAM-12: GET /users/:id in example/3-router with a 400 for an id that is not a number and an expect test that passes under dune test), `integrations/dream.ml` (the Dream world: Sentry issues of the team's service whose frames are Dream's real lines).
- **Found in Dartea:** two functions of one `let` that call each other leave every name of that `let` unresolved (R-D60).
- **Tests.** Property tests: `test/pbt/work` (8: objects converge whatever order and grouping the events arrive in, ledger union laws, every register held by its latest writer with links and comments only growing, sheets and their unions, JSON, a Jira import keeps every key as one native issue and importing again or reordered adds nothing, it keeps every link, a Notion import keeps every page id once and rewrites links to exported pages whatever the file order), `test/pbt/codeowners` (14: round trip, canonical text, CRLF and BOM, comments, negations and ranges as problems, malformed owners, totality on random bytes, last match wins, order, a regular-expression oracle for globs, directory patterns, `*` and `**`, the root), `test/pbt/onboarding` (4: access requests converge and settle by their earliest answer, access events read back, the metric is the first merge after joining minus joining). e2e: `onboarding.mjs` (52 checks).
- **Measured** (Apple M5, headless Chrome, on battery, other agents' cores running): the journey on replay, from `demo/run.sh --step 3` started: both cores up 2.1 s; the Welcome workspace drawn with the toolchain ready 11.2 s (Step 2's widgets building); the handbook's live widgets 11.9 s; the tour taken 14.4 s; the mentor's answer 16.0 s; access requested 16.3 s and granted from Maya's session 18.5 s (a 2 s poll of the organization's sheets on each side); DREAM-12 started, its change accepted and merged by 26.8 s (the agent runs `dune test` in its worktree); the metric shown 28.6 s. The newcomer's time to a first merged change in that run, from the journal: 24.5 s (20.1 s in another). On power the whole journey took 21.2 s. Budgets of os.md §4.6 in `workspace-pack.mjs`: first render 454 ms to the chrome and 456 ms to the Explorer's tree, keystroke to paint p95 9.5 ms, a sash drag 9.3 ms a frame p95 with no long task; `perf.mjs` with 140 widgets: first render 302 ms to the chrome and 358 ms to the first card, keystroke p95 9.2 ms, 0 bytes of rendering in the log.
- **Suites:** `dune test --force` green (with the three new property suites); `demo/check.sh` 162 OK (the team pack's widgets import `Work` and `Onboarding`, which the sandbox does not host; `onboarding.mjs` builds them); `onboarding.mjs` 52/52; `dream.mjs` 60/60 (Step 2 still starts and runs its goal); `threads.mjs` 43/43; `agents.mjs` 31/31; `workspace-os.mjs` 47/47; `workspace-pack.mjs` 104/104; `perf.mjs` 9/9 on power after a fix (two runs on battery at load average 24–35 missed "switching to Widgets < 150 ms" with 177 and 213 ms; Markdown now scans for widget fences only when the source holds one, and the run on power took 133 ms); `layout.mjs` 3565/3566 with an empty `TEAIDE_CONFIG` (the miss is the known gallery in the Code layout at 1024 px; with the real `~/.config/teaide` the suite could not start: other runs had saved a Code layout there without the Explorer). Step 1 still starts (`demo/run.sh --step 1`, 139 widgets). Most runs were on battery with other agents' cores running (load average 6–35); Chrome still drew at 120 Hz.
- **Not built:** the decision program that tailors the Welcome layer; "first build green"; a question the mentor cannot answer routed to the owner's thread; widget fences with arguments; invites and SSO from a directory; packs and the org workspace from git (OS-6: the demo's organization workspace is a folder both TeaIDE folders link to).

## 2026-11-23 · The shared review queue for a team (product order step 2) and per-person desktops (OS-4's essentials)
Step 2 of the product order: the review queue is the team's, not the owner's. Invited people and people who sign in through the organization's identity provider come into one core as themselves; approvers rule on everything that waits; every ruling is attributed in the journal and carried out under the organization's review policy. Each person's desktop applies their own layers. `demo/run.sh --step 4`; end to end in `test/e2e/team.mjs`.
- **The commercial seams are types** (`core/team`, `docs/os.md` §15). `Role.t = Guest | Member | Builder | Approver`; `Right.t = View | Comment | Ask | Start_goal | Steer | Rule | Answer_consent | Invite`, each with the least role that holds it, so the matrix is total and monotone by construction: a guest reads and comments, a member also asks the mentor, a builder also starts goals, answers agents' questions, stops goals and calls tools, an approver also rules, answers consent cards and invites. `Seat.t = Full | Member | Guest` bounds the roles it holds (`Member.make` refuses `Seat_too_low`; `Seat.for_role` is the cheapest that holds a role). `Permit.grant member right` returns evidence (`Permit.t`) or `Lacks {handle, role, right}`; the desk, the door and the server's dispatch take the evidence. `Right.needed` maps every protocol command to its right, so the kernel refuses with `not_permitted {right, role}` before any command runs, on `/ws` and on the collaboration feed. The task asked for "guests read"; the business plan and OS-9 give the Guest seat view and comment, and `collab.mjs`'s invited guest comments, so guests comment too and asking (which spends the member budget) is the member's step.
- **The roster is the source of truth** (`Team.Roster`): the organization's `people.json` (in its git workspace beside the layers and policy; `.teaide/team/people.json` for a local organization) with `seat`, `role`, `layer` (the role layer of the workspace program) and `github` per person; `active: false` is a person deprovisioned. Entries that do not read (a bad handle, an unknown role, a seat below its role, a handle twice) are left out and reported. The owner is the roster's entry for the profile's person, at least an approver (it is their machine).
- **Every socket is a known person** (`Team.Door`, `Server.principal = Launch | Member {member, person, entry} | Phone`): the launch token is the owner; an invite code or an SSO session token resolves through the roster to a `Member.t` (a departed person resolves to nothing); a paired phone is the owner's device. The collaboration relay's person (presence, comments, layouts) is the member's name, so presence stays shared. `member.admitted {person, name, role, seat, rights, github}` greets each socket and the feed, so the shell hides what a role cannot do (the queue's rulings, the invite button) while the core still refuses it.
- **Invite links with a role and an expiry.** `person.invite {name, role, hours}` (approvers; the modal's role and expiry selects) enrols the person in the roster with the role (the cheapest seat for it) and answers `invite.minted {person, name, link, invite, role, expires}`; the link carries `<id>.<secret>`. The book (`.teaide/team/invites.json`, mode 0600) keeps only the secret's SHA-256, so links survive restarts and a stolen book admits nobody; `invite.issued` and `invite.revoked {invite, by}` are journaled without the secret. `invite.revoke` (the modal lists live links with Revoke) closes the sockets that link opened, and the link never admits again; an expired one never admits.
- **SSO and SCIM** (`Team.Sso`, `core/organization`): `<org>/sso.json` names the issuer, the client and the groups that map to roles (`{"roles": {"eng-approvers": "approver", …}}`; the highest wins, none refuses the sign-in). `/sso/start` sends the browser to the provider's authorization endpoint (from discovery) with PKCE S256, state and nonce; `/sso/callback` exchanges the code, verifies the HS256 ID token with the client secret (issuer, audience, expiry, nonce; `none` and other algorithms refused), enrols or updates the person by email with the role, journals `member.signed_in {person, name, role, entry: sso {issuer}}` and redirects to `/?token=<session>` (sessions live in memory, like the launch token). `/scim/v2/Users` answers the provider's lookup by `userName` and deprovisions on `PATCH active=false` or `DELETE` with the SCIM bearer token: the roster marks the person departed, their invites are revoked, their sessions forgotten and their sockets closed, `member.departed {person, by: "scim"}`. HS256 rather than RS256: the client secret is already a shared secret, and the core has HMAC (digestif) but no RSA; RS256 with the provider's JWKS is the next step for real providers. The fixture provider is `test/e2e/fixtures/idp.mjs`; no real provider is ever called.
- **Secrets** (`Team.Vault`): the OIDC client secret (`sso-client`), the SCIM bearer token (`scim`) and each person's GitHub token (`github:<handle>`) live in the macOS Keychain (service TeaIDE, account `team:<name>`), or with `TEAIDE_TEAM_STORE=file` (tests, the demo, machines without a Keychain) in 0600 files under `.teaide/team/secrets/`. Never in the repository, the journal or the core's output; `team.mjs` checks the journal holds no token.
- **The shared queue** (`Team.Desk`, `Team.Review`, `Team.Policy`). Accept and Ask for changes on a diff, a layer proposal, an access request or a pull request need the `Rule` permit; the desk journals `review.ruled {item, by, name, role, verdict, stamp}` (the stamp a hybrid clock reading), folds each person's latest ruling per item (a pull request is ruled per revision), journals `review.stood {item, standing}` when the standing changes (`approved {by}`, `changes_asked {by}`, `waiting {have, need, owners}`) and carries the item out once approved, or at once when someone asks for changes: `diff.accepted`/`diff.returned` through the kernel, the layer written or declined, the access granted or denied (`Onboarding.Host.answer` now answers as the ruling person, who must be one of the capability's approvers). The policy is the organization's `policy.json` `"review"` list: `{"approvals": n}`, `{"owned_by": "@dream/web", "approvals": n}` (an item touching a path the project's CODEOWNERS gives to that owner needs n approvals, one of them by someone the owner names: `@handle`, `@login`, the email, or `@org/<their team>`; CODEOWNERS is parsed by the same `codeowners.ml` as `git_owners`), `{"independent": true}` (whoever asked does not count: the goal's asker from the new `goal.asked {goal, by, name}`, a pull request's "asked by" mapped through the roster's GitHub logins). "Agents may not merge to main without an approver" is the default here: only approvers rule, and with `independent` the person who set the agent going cannot approve its work alone. Layer proposals and access requests need one approval. The queue card shows each ruling (who, their role, "you") and the standing, and keeps a pull request open while it waits for more approvals.
- **GitHub under the ruling person's own identity.** A pull request ruling is written with the ruling person's token from the vault, through a connection of its own (`Integration.Hub.call_as`: the token in the environment of a server the core starts, or as the bearer of a remote one); the owner's rulings without a stored token go through the GitHub integration as configured, which is theirs. Anyone else without a connected GitHub is refused with `github_not_connected` and nothing is written; the pull request card offers "Your GitHub token" (`github.connect {token}`: the core asks `get_me` with it, keeps the token in the vault, writes the login into the roster for CODEOWNERS, journals `github.connected {person, login}`). Each person's ruling is their own GitHub review, and `pull.ruled.review` keeps what GitHub answered (the demo server now answers with the review's `user`, so it reads "APPROVED by maya-chen"). The demo server takes a token `demo_<login>` as that login; each identity's demo server is a process of its own with its own copy of the made-up world, so the owner's process does not see another person's review (real GitHub has one state).
- **Per-person desktops** (`docs/os.md` OS-4, the part this step needs). `Layers.Stack.viewer = Owner | Member {handle, layer}`: the owner's role layer comes from `profile.json` and their layers from `<config>/workspace/`; another person gets the role layer the roster gives them and their own layers from `<config>/people/<handle>/workspace/` (and `…/projects/<project>/`). The widget host builds a stack per starter and viewer, lazily, once a compositor of that person shows it (`<Starter>Workspace<Handle>`); the display channel aliases the surface a person's compositor asks for (`<Starter>Workspace`) to their program and sends its frames under the asked name (`Display.attach ~alias`), so the shell is unchanged. Save layout as code writes into the saving person's own folder (no longer owner-only). Picks were already per person (the arrangement); filters and drafts of the queue and the review note are the shell's, per browser. Not built here: surfaces per viewer for widgets (`PerPerson` instancing of os.md §5.2), per-person focus, presentations, the bus and plumbing (the rest of OS-4); a person's layers synced from their own machine (today they sit in the hosting core's config; the relay of `docs/network.md` carries them later).
- **What the relay adds later** (`docs/network.md`, hub-and-spoke per organization): today people reach the owner's core through an SSH tunnel or Tailscale Serve (`docs/collaboration.md`), and a second core (Step 3's approver) shares the organization through its git workspace. The per-org relay would carry the journal's team events (rulings, invites, sign-ins) between cores with capabilities instead of bearer tokens, let a person's own layers and arrangement follow them from their machine, and keep the queue when the owner's laptop sleeps. Nothing here depends on it: the rulings already fold in any order.
- **Tests.** `test/pbt/team` (qcheck, 12 properties): the role matrix is total and exactly the spelled-out table; monotone (guest ⊆ member ⊆ builder ⊆ approver for every right); seats bound roles and a role's seat is the cheapest; every command needs its kind's right; rulings fold to the same queue in any order and with repeats, each person's latest kept; policy need and standing are the same under shuffled paths, rulings and repeats; an oracle for approved, changes asked and waiting; invite links (expired and revoked never admit, a forged secret never admits, codes and the book read back); codes read only as 16 and 64 hex digits; the roster reads back, departed never admitted, low seats left out; ID tokens verify only HS256 with the secret, issuer, audience, expiry and nonce, and the highest mapped group gives the role; per-person desktop isolation on random layer files of three people (a person's layers never in another's stack, each their own role layer, three programs). `test/e2e/team.mjs` (40 checks in the Classic pack, 36 on the built-in screens, where the desktop checks do not apply): see the journey below.
- **The journey** (`team.mjs`, three browser contexts): Ravi (owner) invites Sam as a builder for a day; Maya signs in through the fixture provider and comes in as an approver from her groups; a visitor whose groups map to no role is refused; Sam opens his link; each sees three people; Ravi's desktop shows his layer, Maya's hers and not Ravi's, Sam's neither; Sam starts a goal (`goal.asked` names him); Sam's queue shows the agent's diff without Accept and his own socket gets `not_permitted` on Accept and on a consent card; the diff (asked by Sam, on `/src/http/`, which CODEOWNERS gives to `@dream/web`) waits after Ravi's approval ("Approvals 1 of 2") and is carried out by Maya's; the journal has who asked, the agent, and both approvers with their roles; Maya's Approve on Codex's #103 is refused until she connects her GitHub from the card, then asks her consent card and GitHub takes the review from maya-chen; a guest is admitted as a guest and refused on starting a goal and on Accept; Ravi revokes Sam's link and Sam's session loses the core; the provider deprovisions Maya over SCIM, her session closes, her token and a fresh SSO sign-in are refused.
- **Results** (Apple M5, headless Chrome, on battery throughout, 60 % down to 19 %, other agents' cores and Chromes running, load average 14–17 at the end): `team.mjs` 40/40 in the Classic pack (three runs) and 36/36 on the built-in screens (two runs); `dune test --force` green (34 suites, `test/pbt/team` 12/12); `collab.mjs` 28/28 in both; `queue-external.mjs` 43/43 and 36/36; `onboarding.mjs` 52/52; `threads.mjs` 43/43; `workspace-os.mjs` 47/47 (45/47 in a first run: the 500 ms hot-reload budgets at 539 and 636 ms on battery); `workspace-pack.mjs` 104/104; `mobile.mjs` 69/69; `layout.mjs` 3609/3610 with an empty `TEAIDE_CONFIG` (the known threads gallery at 1024 px); `perf.mjs` 8/9 (the keystroke budget at 32.5 ms: Chrome at 30 Hz on battery; a run at load average 17 also missed the first render and a widget update); `demo/check.sh` 163 OK. `demo/run.sh --step 4` starts the provider and the core, and a sign-in through `/sso/start` lands as Maya with `member.signed_in`. Not rerun here: the suites the parallel polish branch owns (workspace-tiled, workbench, editor, github, integrations-native).
- **Not built:** the per-org relay (above); billing and metering; RS256 ID tokens with the provider's JWKS; SCIM provisioning (only lookup and deprovisioning; people are enrolled by invite or at their first sign-in); access requests asked of every approver of a shared core (still the core owner's, as in Step 3); a person's own layers synced from their machine; `PerPerson` widget instances; one demo GitHub state across identities.

## 2026-11-23 · Switching to Widgets under budget again, the gallery at 1024 px, the small leftovers
A batch of known open items (the Tiled pack's polish moved to another branch, which builds Windows-style live tiles as `packs/tiles/`).
- **Switching to Widgets** (`perf.mjs`, < 150 ms of main-thread work; 79 ms before OS-2, 107 after, 161–183 ms on main lately). Profiled with a Chrome trace of the switch alone (`PERF_TRACE=<file>` now keeps one). What the switch cost, in a run of 124 ms: about fifteen Elm views of 3–7 ms each (one per message: the click, the revealed cards, every delivery of frames), each drawing the Classic pack's own programs again (the Explorer's whole file tree, the agent pane) and decoding the desktop twice; a click task of 24–30 ms that mounted all 141 card shells and styled and laid them out; a lazy card's scroll root found by reading every ancestor's style, which with off-screen cards skipped forced one small layout per card; and a stale frame for every revealed card (its model moved on while hidden), drawn and then replaced by the fresh one. The fixes:
  - **The compositor is kept** (`Main.Composing`): it was a new record on every view (and, once kept, a new `Just`), so every lazy node of the pack's own programs drew again with every view, the workaround recorded with OS-2. It is now built in `update` only when what it reads changes (the arrangement, what waits for a ruling, the agent pane's composer and draft, compared field by field: the runtime's generic `==` threw on a composer whose mention list opened, R-D81), and stored wrapped. The Explorer's tree and the agent pane now skip a view where nothing of theirs changed. The desktop is decoded once per view (it was decoded twice), and `main`'s `observed` no longer decodes it on every update (a strict tuple did).
  - **A docked view stays one lazy node**: a hosted widget's root is left `Wired` (not opened two levels in the view), `Widget.peek` opens one level and the first child, and Chrome's lift of a pane bar or a label draws the rest through `Widget.afterFirst`, a lazy node over the same wiring.
  - **Cards not yet revealed are not rendered** while off screen (`content-visibility: auto`, 36 rem before a card was ever drawn), and `lazy.js` finds a registered scroll root before it reads styles. A first version put it on every card: its paint and layout containment clipped a revealed card's modal and dropdowns to the card (`layout.mjs`'s Explorer delete modal), so a revealed card has none.
  - **The display channel withholds a stale frame** (`Display.behind`): the host marks a surface whose model moved while no compositor showed it; a compositor that shows it gets nothing until the host draws it again, then that frame once. Each revealed card now gets one frame instead of two.
  - The Tiled pack's palette offset no longer hangs a `:has()` on `:root` (it invalidated the whole document's style on insertions).
  - Found on the way: the pack's view dropped the starter's surface marker when the layered desktop's first frame arrived, so every later child moved up one and Dartea drew the whole workbench anew (`layout.mjs`'s wheel check held the Explorer's old scroller); the marker's place is now kept. `Widget.wiredAfterFirst`, like `Widget.wired`, stays at the top level with one caller: a local function would be a new value on every view and its lazy node would never skip.
  Measured with one probe before and after (a fresh browser context per switch, the Profiler sampling as in `perf.mjs`, seven switches, on battery, load average 5–10): median 118 → 84 ms; without the Profiler 99 → 65 ms. A trace of the switch after: the click task 18–20 ms (was 24–30), views of 1–2 ms where nothing of the pack changed, one frame per revealed card. Keystroke main-thread work p95 in the pack fell from 9.9 to 3.3 ms and idle work from 65 to 17 ms a second, as a side effect of the kept compositor. `perf.mjs` (on battery, load average 5–24): 9/9 with 111–148 ms for the switch (130–136 before these changes on the same machine).
- **The gallery at 1024 px** (`pack-gallery-threads`): the narrow-table rules of a dock (os.md 4.2) also apply to a table in a gallery card (`.wb-gallery`), a path in inline code may wrap there, and the columns past the first keep a fifth of the table each; the Rules card's Applies to and Size fit a 300 px editor area (columns 102/81/57 px; before 181/40/19, cut at the edge).
- **Small leftovers:** in a pack the gallery's empty state says screens are listed in the Widgets view and open from the palette's Show commands, and the Pin dialog says a pinned widget appears in the Widgets view and its gallery (`Pin.Shelf`); the project's Problems widget (or Build) has its own bottom-panel tab, Project problems, beside the open files' Problems; the icon set gains `commit` (a pull request's evidence drew its commits without one); an editor's tooltips keep inside its scroller (`tooltipSpace`), so a hover over the first lines opens below them instead of over the breadcrumbs and the header. The built-in Widgets page's PR triage card (its Sentry table's "touches app/api/…" tags, beside the pull requests' titles) overflowed its card at 1440 and 1280 px: a tag with words in a table cell may now wrap like text instead of keeping the column at its full width.
- **Tests.** `test/pbt/display` gains "a surface whose model moved on is sent nothing when shown until it is drawn again, then its new tree once" (drawn the same or anew) and random `behind` steps in every plan; "once acks come back, every shown surface holds its latest tree" holds for surfaces drawn from their model. `render.mjs`: "any widget tree … draws node by node exactly as whole" also draws both lifted into a dock (root unopened, peeked, without its first part); breaking `afterFirst` fails it.
- **Suites** (on battery all evening, other agents' cores and benchmarks running, load average 5–24): `dune test --force` green; `render.mjs` 9/9; `pbt.mjs` 16/16; agents 31/31; threads 43/43; palette 24/24; queue-external 43/43; github 98/98; onboarding 52/52; workspace 51/52 (the search typing budget, 98–131 ms at load 20, as before); mobile 24/25 ("the picker finds files by touch", once, load 23); workspace-os 43/47 and workspace-tiled 76/79 (their timing budgets at load 23); `layout.mjs` default (the Classic pack) 3610/3610 at the end (no page error, every wheel moves, the gallery at 1024 px fits); earlier runs 3520/3522 before the last fixes (the gallery passes; the two misses were the page error R-D81 caused and a wheel check in the first state), built-in 3211/3214 at the end (the PR triage card and the clipped modal fixed; the three misses were off-screen cards the browser skips, judged for stretching on content it had not laid out, which `layout.mjs` now leaves alone; not rerun after that change: the battery ran out). Not run this time: perf on power, workspace-pack (with `PACK_WIDGETS=all`), workbench, editor, `layout.mjs` with `TEAIDE_WORKSPACE=tiled`, `integrations-native.mjs` in either mode, `demo/check.sh`; the timing suites that failed at load 23 were not rerun quiet.
- **Dartea:** R-D80 (`==` compares a `Dict` inside a record by reference; harmless for the kept compositor, which then rebuilds).
- **Open:** the switch still mounts all 141 card shells in one task; Carbon's tabs, inline tags (the comments chip) and overflow menus each force a layout when they mount.

## 2026-11-23 · The Live tiles pack: a start screen of live tiles
The person asked for a "tiled" preset meaning tiles as a Windows start screen has them (Metro's live tiles), not a tiling window manager; the Tiled pack stays as its own preset under the display name "Tiling WM" (its id and `?workspace=tiled` unchanged). The preset asked for is a third starter, `packs/tiles/` (`?workspace=tiles`, the palette's "Switch workspace: Live tiles pack", the layout menus' "Workspace: Live tiles"): a start screen of live tiles in groups, in Carbon, every tile showing a live summary of its thing and opening it full screen. Carbon only: tokens, IBM Plex, Carbon icons and motion; no Microsoft names, logos or Segoe; the look is "Metro-like live tiles in Carbon", not a copy of Windows.
- **A general primitive.** `Desktop.Center` gains `Start (List Group)`: a group is a name and its pinned tiles, a tile a `Pin` (`ViewPin id`, `DocumentPin ref`, `CommandPin id`, `AgentPin goal`, `ThreadPin id`, `IntegrationPin name`) and a `Widget.TileSize` (`Small` 1×1, `Medium` 2×2, `Wide` 4×2, `Large` 4×4). `Action.Arrangement` gains `ShowStart`, `SwitchApp n`, `PinApp` and `AllApps`. A widget declares its own tile with `Widget.liveTile { badge, faces = [ ( size, frames ) ] } body`, a new constructor that every renderer draws as its body, so the Classic and Tiled packs draw such a widget unchanged and the core still reads a Screen through it (`widget.live`'s shape and parts come from the body). The core reads all of it (`Layers.Desktop`, `Layout.Frame`: previews, coverage, Save as code) and builds the third starter lazily like the Tiled one.
- **Horizontal or vertical: vertical.** Windows 8 scrolled its start screen sideways with a height-bound grid; Windows 10's full-screen Start scrolls down through fixed-width groups. TeaIDE takes the second: trackpads and wheels scroll down, and Chrome takes a two-finger sideways swipe for Back on a page that scrolls sideways; a group's width is fixed (six cells), so where a tile stands never depends on the window's height and a resize of the window never moves tiles between columns, only groups between columns (CSS grid, as many columns of groups as fit: three at 1440 px, two at 1024); and a phone is the same model, one column four cells wide (Windows Phone's start screen). The cell is 4 rem with a 4 px gap, so a medium tile is 132 px, wide 268 × 132, large 268 px.
- **The grid** (`shell/src/Mosaic.elm`, pure Elm on lists, compiled into the shell and interpreted by the property tests). A start screen is groups of tiles, each key once and no group empty (an opaque type built by `make` and the operations: pin, pin to a group, unpin, resize, move into a group at an index or into a new group, rename, remove a group whose tiles join the one before). A group is packed by first fit in its order, in 2×2 blocks read row by row and cell by cell inside a block, so small tiles fill a medium's block before the next one opens (Windows' behaviour) and the same tiles at the same width always give the same places; a resize that does not fit where the tile was reflows the group without losing a tile. `spot` says where a dragged tile lands under the pointer: over another tile, in its place (after it when dragging forward); over an empty cell, after the last tile read before it.
- **The compositor** (`shell/src/Start.elm`, `shell/src/Faces.elm`, `shell/www/start.js`, `shell/www/start.css`). On the start screen a 48 px bar (Start, the command centre, the queue, notifications, people, the layout menu, All apps) over the groups; a tile is the face of its size, its name and its badge, coloured by its kind with a Carbon tag colour mixed into `$layer-01` (22 %, 32 % on hover), so the same rule is quiet in g100 and g10 and text stays `$text-primary`. A tile's menu (right click, the context-menu key or its corner button; `cds-menu` at the pointer) opens it, resizes it, moves it to another group or a new one, or unpins it; a group's header renames it in place and its menu removes it; All apps lists every view, screen and widget, goal, change for review, thread, integration and palette command with a pin toggle. Dragging is `x-start`'s: past 6 px the tile is lifted, a copy follows the pointer through two CSS properties every frame, the cell under the pointer reaches Elm only when it changes, Elm moves the dragged key in the session's preview (the original groups kept, even one the drag emptied, so indices never shift under the pointer) and the others slide to their places by CSS transitions (moderate-02, 240 ms); nothing reaches the core until the drop commits once; a dashed place after the last group makes a new one; Escape cancels; the click that ends a drag is swallowed.
- **Live faces.** A widget's own faces when it declares them (the largest not larger than the tile), else an automatic summary of its wire tree (the first title, up to four figures from stats, big numbers and tables' row counts, then rows a few per frame); the shell's own things draw themselves from what it knows: the agents (running, what needs the person, the latest goals), an agent's goal (its state, its question, what its agents do), the Ask threads with the turns new since the person last opened each, problems, files (name, folder), changes for review, the board, the gallery, commands (title and key), integrations (tools). The terminal's tile shows its last lines, read once a second by `x-tail` from the terminal's element (`lastLines`, added to the terminal facade) with nothing sent anywhere. A widget's face is drawn behind `Html.Lazy` keyed by its tree, so a refresh of anything else draws nothing again, and carries that widget's display marker, so the core computes views only for widgets on tiles on screen. The pack itself declares the branch tile (its view `git`: changed files, ahead and behind, from `git_status`), and its views reuse the Classic IDE pack's widgets, which now declare live tiles: IdeAgents (running, need you, the latest goals) and IdeReview (what waits, by agent: TeaIDE's agents and each pull request's agent); `demo/widgets/131-SentryIssues.elm` declares its unresolved issues. Frames flip as a live tile peeks: each slides up and stays 5 s, staggered per tile by its place so the screen never moves at once, a CSS animation of transform and opacity on the compositor (no main-thread work, no long task); paused while dragging; with `prefers-reduced-motion` only the first frame shows. Badges are a `$background-inverse` count in the corner (what needs the person or is new), not Carbon's red badge, which means "act" and stays the queue's.
- **Apps.** A tile opens its thing full screen under a 32 px bar: back to Start, its icon, title and detail, the actions its content lifts (a view's pane bar), Pin to Start or Unpin, the switcher, close. A view's app is its surface `view:<id>`, a document's `tab:<key>` (every open document a surface, `Code.tiled`), an agent's goal the agents view picked on that goal (IdeAgents keeps the goal under the choice `IdeAgents/goal`, the latest by default, so the Classic and Tiled packs are unchanged), an integration the Integrations view; a command runs, a thread opens its conversation. The surfaces of recent apps stay in the layer, placed away and without their display marker, so ⌘Esc (Ctrl+Esc) back to Start and the ⌥Tab switcher never recreate an editor or a terminal. `x-start` takes the desktop's start keys at the window in the capture phase, before CodeMirror or xterm: ⌘Esc anywhere, ⌥Tab held steps through the recent apps and letting go of ⌥ opens one, as Alt-Tab does. A file opened from anywhere (the Explorer, the palette, go to definition) shows as an app.
- **The arrangement.** The person's start screen is one snapshot per sheet, `layout.commit` `start {groups: [{name, tiles: [{key, size}]}]}` (`Arrange.Started`), per person and form of device; the core keeps every key once across the groups (the first kept), no group empty, and reset drops it. Keys: `view:<id>`, `tab:<document>`, `command:<id>`, `agent:<goal>`, `thread:<id>`, `integration:<name>`. A key the desktop no longer has draws as a muted tile the person can unpin. The compositor's session (the app on screen, the recent apps, a drag, a menu, the switcher, All apps, a header being renamed, the turns seen per thread) is never committed. Save Start as code writes `TilesLayoutStart.elm` with a `Start` centre (each group's name and its pins and sizes), applied over the Live tiles starter only.
- **Agents.** A goal given from the start screen pins its agent's tile (`agent:<goal>`) in the group holding the agents; its question badges the agent's tile and the agents tile; while the agent is not on screen the question is the decision toast (bottom right of the start screen), as in the other packs.
- **Phone.** A phone keeps the Mobile arrangement whatever the workspace, as for the other packs (Mobile's screens are its own switcher of places); asked for the workbench (`?arrangement=workbench`), the start screen is one column of groups four cells wide, the cell a quarter of the width (container query units), and a tile opens full screen with the bar's back arrow, toasts at the bottom.
- **Tests.** `test/pbt/layout/pbt_mosaic` (qcheck, the shell's `Mosaic.elm` interpreted by teagent, random declared groups and up to 30 operations): every key once and no group empty after every step; the keys are what was pinned less what was unpinned; packing at widths 4–8 places every tile once within the width, apart, at its size, larger tiles on even cells, deterministically and the same alone as inside the start screen; resizes keep every tile placed; moves into a group or a new group land where asked and keep every other tile's group and order; `spot` is nothing exactly over the dragged tile, else an index in range, the hovered tile's own; ungroup keeps every key; rename trims; `make` keeps first occurrences and is idempotent. `pbt_arrangement` (a start commit keeps the latest groups, every key once, no group empty, reset drops it; the general generator keeps people and forms of device apart), `pbt_frame` (Start centres read back from the wire; Save as code compiles with teagent to that frame; malformed start screens are refused), `pbt_stack` (a start screen saved over `tiles` applies over that starter only), `pbt_coverage_tiles` (every command and binding of the Live tiles starter names what the desktop declares, none a system key). `test/e2e/workspace-tiles.mjs` (the journey below) and `TEAIDE_WORKSPACE=tiles layout.mjs`.
- **Results** (Apple M5, headless Chrome, load from the other agents' work; the power went from AC to battery during the session). On AC: `workspace-tiles.mjs` 64/64 with the default widgets and 64/64 with `PACK_WIDGETS=all` (first render 518 / 521 ms and 384 / 386 ms to the tiles and to a widget's live face; a tile dragged at 9.2–9.3 ms a frame p95 over 330 frames with no long task, nothing to the core until one commit; keystroke to paint p95 9.0–9.5 ms in an opened editor; 0 bytes of rendering in the log); on battery 62/64, the two frame budgets at 33–34 ms (Chrome at 30 Hz; main-thread work p95 7.9 ms). `TEAIDE_WORKSPACE=tiles layout.mjs` 485/485 over 11 states at four viewports (the start screen, a tile's menu, All apps, the Explorer, a file, the terminal, the switcher, the agent's question, Start with the agents' badges, what waits, the palette). Unchanged packs on AC: `workspace-pack.mjs` 104/104 and 104/104 with every widget (one run of the latter had one 50 ms long task during the sash drag; 104/104 again), `workspace-tiled.mjs` 79/79, `perf.mjs` 8/9 (switching to Widgets 209 ms of its 150 ms budget, over it on main too; first render 241 / 347 ms with 141 widgets, keystroke p95 13.6 ms, 0 bytes in the log), `render.mjs` 9/9, `pbt.mjs` 16/16, `mobile.mjs` 69/69, `palette.mjs` 24/24, `demo/check.sh demo/widgets/*.elm demo/widgets/dream/*.elm` 163 OK, `dune test --force` green (`pbt_mosaic` 9, `pbt_arrangement` 11, `pbt_frame` 7, `pbt_stack` 5, `pbt_coverage_tiles` 2).
- **Found on the way.** Carbon's `cds-menu` opened at a point has a 0×0 host (its list is positioned from the shadow root), and a submenu's items must carry `slot="submenu"`. `x-icon` draws only the glyphs it lists (`elements/x_icon.ml`) beside `icon.js`'s table: both gained pin, apps, switcher, grid, help and chart--network. Dartea's `Json.Decode` has no `keyValuePairs` (R-D100); teagent does not find a recursive function of a `let` used above it (R-T120).
- **Before merge (second round).** Tiles in a screenshot sat between places: a change of the default arrangement (widgets arriving) moved them by a 240 ms transition and the shot caught it, so the model and the drawing disagreed for a moment though `pbt_mosaic` held. Tiles now move by transition only while one is dragged (`.st-moving`); a data change or a menu's resize lands at once. Each tile carries its model cell (`data-place`), and `workspace-tiles.mjs` checks the drawing against the model over 24 seeded random resizes, moves, drags, unpins and pins (every box is its cell times its size on its grid, no two boxes meet, the groups drawn are the ones last committed), and on the phone. The default start screen is fewer, richer tiles in wide-and-medium rows: Agents (the agents and the review queue by agent, wide; threads and the board), Code (branch and terminal wide; Explorer, problems, tests, search, find), Project (an overview large when there is one; pull requests and Sentry wide, beside CI runs, onboarding or the widget list); no bare small icons, every tile named in a tooltip, labels short enough to fit ("Review queue", "Find anything"). CI runs and pull requests (GitHubKit, so `ActionsRuns` and the GitHub screens) and the pull request triage have faces of their own; Sentry shows its figures at medium and its issues from wide; the shell's medium faces are one figure over one note. A pinned terminal runs from the start at a real size, placed away, so its tile reads live lines without opening it. The start bar shows the desktop's facts (a person's layer's status items, layers that are off), so OS-4's per-person desktops show on the start screen; an app's bar keeps the review queue and the notifications.
- **After merging main (1d6272e, the team layer).** The core builds the three starters lazily per viewer (`Host.wanted (pack, viewer)`), so each person's own Live tiles program starts only when their compositor shows it. Results on AC before the laptop ran low: `workspace-tiles.mjs` 71/71 (first render 394 / 395 ms), with every widget 72/72; `team.mjs` 40/40, built-in 36/36; `TEAIDE_WORKSPACE=tiles team.mjs` passes every per-person desktop check (Ravi's, Maya's and Sam's own layers on their start screens) and stopped once at the queue step inside an app (since fixed: the app bar has the queue) and once at the invite modal while the machine slept; `workspace-pack.mjs` 104/104; `mobile.mjs` 69/69. On battery (10 %, the machine sleeping between runs): `workspace-tiled.mjs` 75/79 (the four budgets only), `perf.mjs` stalled after its keystroke check (34 ms on battery); `dune test --force` green (36 suites), `demo/check.sh` 163 OK. `TEAIDE_WORKSPACE=tiles layout.mjs` was 485/485 before the second round and was not run again after it.
- **After merging main again (50aef97, the polish and perf batch).** The start session sits beside the kept compositor; the start screen's follow-ups (a document shown as an app, a goal pinned, threads seen) run inside the recomposed update, and its faces read the model on every view, so they stay live. A live tile is now transparent at every depth the renderer opens a widget (a docked widget opened one level deep, main's lazy docked views, showed no pane actions behind IdeExplorer's live tile). The Explorer's tile counts the changed files and the tests' tile the last run (or that none ran yet). On AC: `workspace-tiles.mjs` 72/72 (first render 366 / 368 ms, drag 9.2 ms p95, keystroke 9.75 ms p95) and 72/72 with every widget; `TEAIDE_WORKSPACE=tiles layout.mjs` 485/485; `TEAIDE_WORKSPACE=tiles team.mjs` 40/40 and `team.mjs` 40/40; `workspace-pack.mjs` 104/104; `perf.mjs` 9/9 (switching to Widgets 131 ms); `render.mjs` 9/9; `dune test --force` green (36 suites); `demo/check.sh` 163 OK.
- **Left.** After a reload the terminal's tile waits for the reattached session's next output; tiles do not move with the keyboard (Tab reaches each tile, Enter opens, the context-menu key opens its menu; no arrow-key moves or keyboard drag); a group cannot be dragged as a whole; the automatic summary reads only the catalog's usual child fields (R-D100); the Actions runs and pull request triage widgets (GitHubKit) have no faces of their own yet, only the summary; the start screen's arrangement and an app's surfaces are checked in Chrome only (WebKit, for Tauri, not yet); in the Mobile arrangement a phone keeps Mobile's own screens, the start screen shows on a phone only with `?arrangement=workbench`.


## 2026-11-27 · Skills for agents and the design workflow
TeaIDE's agents should design well, not produce generic AI UI. They now get skills (guidance they read on demand, like Claude Code's), built-in design skills, a design workflow for visual work, tools to search design data, shoot the real UI and critique it, and the shots and findings in the review.
- **Skills are text, first-class, and never run** (`core/skills`). A skill is a folder with `SKILL.md` (front matter `name`, `description`, optionally `globs`) and reference files. `Skill.Manifest` parses the front matter into a name that is lowercase words joined by hyphens (at most 64), a one-line description (whitespace folded, at most 1024 bytes; YAML block scalars and quoted values read) and parsed globs; a file without front matter, an unterminated one, a stray line, a repeated key, a missing name or description, a bad name or a bad glob is refused with why, and `render` round-trips. Places, lowest first: TeaIDE's `skills/` (`TEAIDE_SKILLS` overrides), the person's `<config>/skills/`, the organization's `<config>/org/skills/`, the project's `.teaide/skills/`; by name the higher place wins and the lower one is listed as hidden; a folder that is not a skill (no `SKILL.md`, a folder named unlike its skill) is listed as rejected. A file request is a relative path without `..`, `.` or empty parts, whose real path (symlinks resolved) stays inside the skill's folder, is a regular file under 1 MiB and holds no NUL byte. No code path executes, imports or installs anything from a skill: unlike teagent's skills (Elm modules in `.teagent/skills` compiled into programs), TeaIDE's are only ever read as text, so a skill committed to a cloned repository adds prompt text, like `AGENTS.md`, and no new way to run code.
- **How agents use them.** Every agent's and question's prompt carries `<skills>`: each skill's name, source and description, and how to read one. A skill whose globs match the files the work touches comes in whole (24 KiB for all such skills), as `carbon-design` does for `widgets/**/*.elm`, `packs/**/*.elm` and `.teaide/workspace/**`; `design-workflow` comes in whole when the work is visual (`Design.Workflow`: a visual word in the task, or a `.css`, `.html`, `.tsx`, `.vue`, `.svelte`, `.elm`… file or `DESIGN.md` among the files). The agents integration reads them: `agents.skills`, `agents.skill {name}`, `agents.skill_file {name, path}` (`Agents.skill`, `Agents.skillFile` in a program). The widget maker, a single turn, writes with `carbon-design`'s text in its system prompt.
- **Built-in skills.** `impeccable` (pbakaus/impeccable 4.11.1, Apache-2.0): `SKILL.md` and `reference/**/*.md`, its front matter rewritten and a note at the top that it was changed and how its script commands map to TeaIDE (`impeccable shot` → `Design.screenshot`, the detector → `Design.critique`, the launcher's context → read `PRODUCT.md` and `DESIGN.md`); its `scripts/` (the launcher that downloads a checksum-verified engine, the live browser, the hooks) and font index are not shipped. `ui-ux-pro-max` (nextlevelbuilder/ui-ux-pro-max-skill 2.15.0, MIT): its references and the CSVs `design.search` reads (styles, colours, typography, UX guidelines, charts, products, 23 stacks), `SKILL.md` rewritten where it described the Python scripts; the Google Fonts index, icons, motion, landing, app-interface and React-performance data are not shipped. `carbon-design` (ours): Carbon g100 as TeaIDE uses it (surfaces and hairlines, the colour budget, the productive type set, the spacing scale, dense sizes, radius, motion), building a widget from the Widget library (patterns first, keyed lists, rows, pane actions, every state, dock-aware, live tile faces, words), and references for the tokens with their values, the library by purpose, packs and layers, and a critique checklist of what good TeaIDE UI looks like (from the visual research (private) and `docs/os.md` §4.2). `design-workflow` (ours): the five steps below, a `DESIGN.md` template and the calls.
- **Licensing.** TeaIDE may be closed-source and sold, so only Apache-2.0 and MIT material is vendored, each with its licence beside it (`skills/impeccable/LICENSE` and its `NOTICE.md`, which credits ehmo's MIT platform-design-skills for `ios.md` and `android.md`; `skills/ui-ux-pro-max/LICENSE`), and `THIRD_PARTY_NOTICES.md` at the root lists what was taken, from where, at which version, under which licence, and what TeaIDE changed (Apache-2.0 §4: the modified `SKILL.md` says so at its top). better-web-ui was not used: its licence forbids distribution in closed-source or paid products, and nothing of it is in TeaIDE. Carbon's token names and values come from `@carbon/*` (Apache-2.0), which the shell already ships.
- **The design workflow** (the person's process): when a goal touches UI the agent (a) states the product and context, (b) proposes two or three visual directions with references and picks one with reasons, (c) writes or updates `DESIGN.md` (colour, type, spacing, density, radius, tables, navigation, states, and a ```` ```tokens ```` block with `spacing:` and `type:` in pixels) before code, (d) implements, (e) shoots the real UI, critiques it against the skills and iterates at least once. It is a skill, so an organization or a project replaces it by writing its own `design-workflow`.
- **`design.search`** reimplements UI/UX Pro Max's search natively (`Design.Search`), so no Python is needed: an RFC 4180 CSV reader, BM25 (k1 1.5, b 0.75) over the same searched columns per domain, tokens lowercased with short words and stopwords dropped, the query's words deduplicated and sorted before summing (any order of the same words gives the same scores), results best first with ties in file order; `row` answers one row by its number. Chosen over letting the agent grep the CSVs: grep over quoted multi-line CSV rows returns fragments, and a ranked, deterministic answer with whole rows is what the skill's query contract assumes. The CSVs stay readable with `agents.skill_file`.
- **Screenshots** (`Design.Browser`): the machine's Chrome or Chromium (`TEAIDE_CHROME`, then the usual places), headless, driven over `--remote-debugging-pipe` through `/bin/sh` mapping its fds 3 and 4, so no port is opened and no Node or Playwright is needed at run time; a fresh profile, and a fresh tab per viewport with the device metrics set exactly (not a mobile viewport, which widens to fit its content); the load event, then until the DOM has been quiet for 600 ms (8 s at most). Every request is intercepted (`Fetch`): a `url` target (loopback http(s) only: localhost, 127.0.0.0/8, [::1], no userinfo, a valid port) loads only from loopback; a `file` target is served from a virtual origin out of the caller's own view of its tree (an agent's staged changes over its worktree, real paths kept inside it), with `Content-Security-Policy: default-src 'self' data: blob: 'unsafe-inline'` so its scripts reach nothing else, and every other request is refused and listed in the answer; a host-resolver rule fails every name but localhost. A `widget` target is the shell's `#/screen/<Name>` with the core's own token, recorded without the address. An agent's `url` call waits for the person's consent (the page's scripts run against a local server); a question (Ask) is refused it.
- **`design.critique`** runs `core/design/audit.js` in the page after it settles and judges what it measured in OCaml (`Design.Critique`): contrast per text against its composited background (WCAG 2; 4.5:1, 3:1 for 24 px or 18.66 px bold), hierarchy (nothing larger than body text, many texts at the top size, no headings, mostly bold), spacing and type sizes against the scale (Carbon's, or the `DESIGN.md` tokens block of the caller's tree, staged first), more than six sizes, text under 12 px, the page scrolling sideways, content cut off by overflow, truncation without a tooltip, an empty list with no empty state, which states the capture shows (always a `verify` finding naming what it does not show), targets under 24×24 and tight line heights. Severities: must fix, should fix, consider, verify.
- **The model sees its shots.** Each answer carries `<teaide-shot id="…"/>` per shot; the Claude provider sends the newest message's markers as PNG image blocks from `.teaide/design/shots/` (`Model.content`), so each shot is seen once, when it was taken; teagent's own messages are text only (R-T160).
- **Reviewers see them.** `design.shot {shot, agent?, target, width, height, label}` and `design.critiqued {shot, scale, findings}` are logged; the agent's evidence beside the review gets a Design section: each shot (`<x-shot>`, from `/shots/<id>.png` for whoever the session's token or a paired cookie admits, 403 otherwise, left out of the service worker's cache), its label, viewport and target, the tally by severity and each finding as a row. Before and after are the agent's labels, in order.
- **The demo** (`demo/agents/design.json`, generated by `node demo/agents/design/script.mjs` from the page's two versions and its `DESIGN.md`): "Design a deploy status page for taxonomy". The agent states the product, proposes a dashboard of KPI cards, a quiet Carbon tool page and a timeline, picks the tool page, reads `design-workflow` and `carbon-design`, searches `product` and `ux`, writes `DESIGN.md` and a first cut and critiques it at 1280×800 and 400×800 (helper text at 3.0:1, sizes and gaps off the scale, mostly bold, a clipped branch, 16 px buttons, an empty list, and a sideways scroll at 400 px), fixes it, and critiques again with no must-fix or should-fix findings. Each program's writes wait for the person as a diff; the second shows both critiques in the evidence. teagent makes a planner look at the workspace before it answers, so the replayed planner reads `README.md` first.
- **Found in teagent:** a fence inside a program's string literal ends the program (R-T161); each generated integration module has its own `ApiErr`, so a program maps each call's error to a `String` before chaining calls of different modules (the skills say so).
- **A widget's name.** An integration's module name cannot be a widget's, so Step 1's `Design` widget (the Figma and Miro handoff) is now `DesignHandoff`; a person's widget called `Design` has to be renamed the same way.
- **Tests.** Property tests: `test/pbt/skills` (9: the shipped skills all parse and `carbon-design` applies to a widget file; front matter round-trips through render and parse with any description and body; the description is one line; names; malformed front matter refused; precedence over any placement of names in the four places, with the hidden ones lower; a folder that is not a skill is rejected; a skill is never executed whatever scripts, hooks or package files it holds; a file request never leaves its folder through `..`, absolute paths or symlinks, and every listed file reads) and `test/pbt/design` (12: contrast symmetric and bounded, compositing, the DESIGN.md tokens block and `off`, loopback-only page targets and files that never climb out, shot markers round-trip, the critique's contrast, spacing, overflow, states and density findings against an oracle, the workflow's evidence, the model's message content, CSV round-trip, ranking deterministic and invariant to the query's order, found exactly when a searched word is shared, and every row of every shipped CSV reachable by its number and in the top ten for its own words). `test/e2e/design.mjs` 25/25.
- **Suites:** `dune test --force` green (38 property suites and `test_core`); `agents.mjs` 31/31; `onboarding.mjs` 52/52; `workspace-pack.mjs` 104/104; `layout.mjs` 3610/3610 (a first run had one wheel check of the code diff fail, 3609/3610; the second run passed it); `demo/check.sh` 163 OK.
- **Not built:** a shot of a widget an agent wrote but the person has not accepted (the core runs only accepted widgets; an agent shoots a page or a file of its tree); images for providers other than Claude (R-T160); trust by hash for a project's skills (they are text, read like `AGENTS.md`); a widget or palette view of skills like `74-Rules.elm`; the widget maker shooting and critiquing what it wrote (it is a single turn; the Live tiles' faces and docks are judged only by an agent's shots at those sizes).

## 2026-11-27 · A design pass on the workbench, and docs/design/DESIGN.md

The demo's faces (the Classic IDE main view, the review and its evidence, the agent pane, the queue, Live tiles, Step 3's Welcome and handbook, Step 4's shared queue) were captured at 1440 and 1024 in g100 and g10 and on a 390 px phone, critiqued against Zed, Linear, VS Code, JetBrains and Vercel, and the most visible faults fixed. `docs/design/DESIGN.md` is the design system on top of Carbon that the pass settled: the tokens each surface uses in g100 and g10, type per surface, spacing and density, layers and edges, components, motion, states and the anti-patterns we do not ship. `docs/design.md` stays the rulebook for the built-in screens and the widget grid.

- **One overflow menu per pane header.** A view's own `Widget.paneBar` menu (the Explorer's Rename, Delete, Copy path…) used to sit beside the dock's menu (move, float, maximize): two identical ⋮ side by side. The pane header now draws one menu, the view's items first, a divider, then the dock's (`Widget.menuEntries`, `Chrome.elm`). Tests that open the Explorer's menu through the pane header still find their items.
- **Overflow menus are `kind="ghost"`.** Carbon's v12 overflow menu defaults to `kind="primary"`, whose icon colour is `$text-on-color`: white, which happened to look right in g100 and left every ⋮ white on light gray in g10.
- **Content switchers are `low-contrast`** everywhere (the composer's Goal/Ask, the queue's source filter, Code's, Threads', the Mobile arrangement's, `Widget.switcher`): the default selected item is a `$layer-selected-inverse` block, the brightest thing on screen, brighter than the one primary button.
- **The review bar holds one line.** The decision is a Carbon button pair (secondary, primary, touching) at the bar's right end in its own box; "Change n of m" gives way first (under 46 rem of editor area) the bar wraps only under 44 rem, keeping the pair at the right, and in an editor area narrower than the pair itself (1024 px with both docks open) the pair takes the bar's width, half each. Before, "Accept 1 file" fell onto a line of its own under the bar at 1440 with the agent pane open.
- **The agent pane.** Its actions (board, threads, review layout) moved from a second row into the pane header in every state (the pack's root column now starts with the `paneBar` whether or not a goal exists); the composer is the root's last child, pinned to the pane's foot (sticky, and pushed down when the thread is short) so it never scrolls away; the agent's last words are not repeated when they equal a step or what waits. The empty pane (no goal) is drawn exactly as before: that state belongs to the first-run work.
- **Quiet zero.** The status bar's problems icons take their colour only above zero; "0 running" shows the idle `circle-dash`, "0 need you" a plain `checkmark`. Header text actions (Invite, Stop following, the project and branch menus) are `$text-secondary`, never link-blue.
- **Documents made of panes.** A screen in the editor area draws its grid over the hairline colour; a pane shorter than its row let that colour show as a gray block (the Welcome screen, the handbook). Panes now stretch to their row; a pane of prose takes the 16 px inset of a card; a list of rows stays flush. The page bar's description wraps to two lines instead of being cut; a Carbon page header kept by a shell place shown as a document (Projects) uses `heading-03`.
- **Smaller seams.** Markdown in a dock takes the 16 px inset its heading has; a table embedded in Markdown breaks column titles between words ("Versio / n" before); tree labels in docks never wrap ("[post / Id]" before); every clean editor tab carries its file kind's icon, as the document tabs did; a terminal in a dock drops its box and draws its sessions and tools as a 32 px strip on the chrome. Live tiles in g10 mix their tag colour at 40 % instead of g100's 22 %: g10's tag backgrounds are pastels, and at 22 % a tile melted into the page.
- **Not changed, on purpose.** Carbon's modal footer for the review queue; the editor's 13 px code (visual.md suggested `code-02`; that moves every editor, peek and diff measurement and is a change of its own); the board's fit (an experiment at 0.8 zoom made the Home screen's canvas cells end 3 px past their tiles in `layout.mjs`, so it was reverted); first-run and empty states, which another branch owns.
- **Checked** after merging main (1f4a33a), on AC: `layout.mjs` 3610/3610, `TEAIDE_WORKSPACE=builtin` 3214/3214, `tiled` 617/617, `tiles` 485/485, `TEAIDE_LAYOUT_MOBILE=1` 2053/2053; `workspace-pack.mjs` 104/104 with every widget (first render 418 / 466 ms, keystroke 10.2 ms p95, drag 9.2 ms p95, no long task); `workspace-tiles.mjs` 72/72 (256 ms, tile drag 9.2 ms); `workspace-tiled.mjs` 79/79 (298 ms, gap drag 9.9 ms); `perf.mjs` 9/9 (one widget update 7 ms, switching to Widgets 106 ms, 0 bytes of rendering in the log); `render.mjs` 9/9; `mobile.mjs` 69/69; `onboarding.mjs` 52/52; `team.mjs` 40/40; `demo/check.sh` 163 OK. `dune test --force` is green but for `pbt_files`, which fails the same way on d15aa43 with `PBT_SEED=980384175` ("delete b/a answered untrashable"); it is not this pass. With the machine's load average near 20 the first-render budgets missed by up to 50 % on this branch and on d15aa43 alike, so the numbers above are from a quieter run.
- **Left.** At 1024 px with both docks open the editor area is about 20 rem, so the review bar takes two lines (the docks' default widths do not adapt to the window); the Home screen's large live tile has no face of its own and shows only its icon; the board's canvas fits at 100 % and aligns top-left when the graph is taller than the document; dock forms (Source control) keep Carbon's `md` fields; the bottom panel's tab strip scrolls when its eight tabs do not fit.

## 2026-11-28 · One inset in every host, and geometry that is measured (D19, D20, D22)

A widget opened as an editor tab had its title flush to the pane's edge (Jira backlog's title at x=321 while its rows' text was at 337), a table header broke inside a word ("Severit / y"), and nothing measured geometry. A sweep of every widget in every host (Classic IDE tabs, docks, the bottom panel and the gallery; the Agents, Diff and Chat canvases; built-in screens and their cards; Tiling WM tiles; Live tiles' faces and apps; the phone) found the same family everywhere: before, `geometry.mjs` counted 216 inset and 117 left-edge failures in editor tabs alone.

- **Root causes.** Insets were descendant rules per host (`.wb-view .cds--stack-vertical > … { padding-inline: 16px }`), so they missed the editor tab's full-width narrow grid (no inset at all), doubled inside cards and the composer, and could not tell a full-bleed block from a column's text. Docks set `overflow-wrap: anywhere`, which headings and table headers inherited. Carbon pieces bring their own spacing (6 px under a checkbox, a step's glyph, a clamp's padding) that nothing reconciled.
- **One inset.** `workbench.css`, "The inset", documented in DESIGN.md §4 with a table per host: a pane sets `--wb-gutter` (16 px), the root column of its widget takes it as padding, each vertical stack passes it on as `--wb-flow`, and full-bleed blocks (rows, tables, pagination, accordions, trees, tabs, contained and structured lists, cards, grids of panes, splits, the composer) take it back as a negative margin and put their own text on the same edge. Cards, tab panels, grid columns and embedded widgets are panes of their own. On built-in screens and the phone a grid of columns that are not all cards runs to the edges, each column padded by the inset, 16 px apart.
- **Fixes by family.** Editor tabs and documents (D19: the title, fields and rows' text at pane+16 in every widget, a maker-made Todos included); docks and the bottom panel (no double padding in cards and the composer); headings, table headers, tabs, buttons and tags break between words only (D20); pagination, web-component tiles (`cds-tile`), steps and empty states (`clabs-empty-state`) keep the column; a card inside a card is a group (8 px block padding) instead of a second frame, so stacked groups no longer open 50–68 px holes; a page bar's clamped description keeps its room as margin, so no slice of a third line shows; a live tile's face drops a line or a row of figures that does not fit instead of cutting it mid-glyph ("109" and "Codex · 1" were sliced at the face's foot: `Faces.elm` now wraps a face's figures, its own and a widget face's stats, in one row element, every frame column-wraps so what does not fit moves out of sight whole, and a row of figures shows its first line); a widget drawn as a card inside a built-in screen's card spans its host; on built-in screens and the phone a grid of columns runs to the edges with each column padded by the inset (Discord, Zoom, GitHub, Google: lists and tables at 32 px before); after the chats merge, a transcript's turn passes the flow on, so its rows hang like every row and its words sit with the session title (they sat 16 px right of it), prose in an agent's thread sits on the thread's text edge (it touched the guide), and the chats rail hangs off the whole column and is exactly as tall as the canvas, so its header no longer scrolls away with a long transcript; checkboxes in a stack sit on its gap (14 px before); content switchers shrink their labels only in a narrow dock; the phone shows a card widget on `#/screen/<card>`, which `design.screenshot` and `design.critique` use.
- **Invariants, measured.** `test/e2e/geometry-probe.mjs` is the one probe (`layout.mjs`, `agent-first.mjs` and the new `geometry.mjs` run it): text keeps the inset and sits 8 px under the top; a column's blocks and a table's columns share one left edge; no word breaks inside a heading, a header, a tab or a button; a title's gap is on the scale; no text cut by its box or covered by a sticky or fixed bar; stacked siblings at most 48 px apart; a field's icon inside the field. `geometry.mjs` runs it on every widget in every host, writes 2x crops with DOM overlays (the guides at the inset and the top, numbered findings) and a crop around the first finding; `workspace-tiles.mjs` checks every frame of every face in g100 and g10, and `agent-first.mjs` that the rail's header stays in view with the transcript scrolled to its end (1440×600, 2000×1090). A covering bar is a sticky element or a fixed one shaped like a bar; a toast, a side panel, a dialog, the palette or a popup is not. `design.critique` checks the same on any page (`inset`, `alignment`, `word_breaks`, `clipped_text`, `gaps`, `field_icons`), with the inset read from DESIGN.md; properties in `test/pbt/design`.
- **Checked** on this branch after merging main (dece5a3, chats and D24), with the machine otherwise quiet: `geometry.mjs` Classic IDE 2059/2059 in g100 and g10, built-in screens 316/316, the phone 316/316, Tiling WM 183/183, Live tiles 295/295 (both themes); `agent-first.mjs` 86/86; `workspace-pack.mjs` (PACK_WIDGETS=all) 105/105 and `workspace-tiles.mjs` 74/74, first render 244–565 ms, keystroke to paint p95 9–10 ms; `perf.mjs` passes (switching to Widgets 144 ms of main-thread work); `mobile.mjs` 69/69, `onboarding.mjs` 52/52, `team.mjs` 40/40, `design.mjs` 25/25; `demo/check.sh` 163 widgets OK; `dune test` green. `layout.mjs`: default 4410/4412, `tiles` 539/540, `builtin` 3674/3677, `tiled` 686/687, mobile 2417/2420 (what is left is below). The gallery of 904 before/after 2x crops with DOM overlays and pixel diffs is in the run's scratch folder.
- **Left.** The start prompt's @-mention list opens downward and is cut by the layer (first-run.css); a deep Confluence tree label runs to 4 px of its column's edge (Carbon tree labels never wrap or cut); an explorer's picked row ends 16 or 64 px short of the pane in `layout.mjs`'s Live tiles and Tiling WM scenes (not reproduced outside them; a scrollbar's width at 16); on the built-in Widgets screen and the phone, a card that nests cards keeps their text 16 px in from its own text, and one card's "Crash site in this PR" table column is cut at the card's edge; the phone's consent arguments sit 16 px in from the page's text, and its diff page leaves 54 px under the page header; `workspace-tiled.mjs`' "the toast's Review opens the queue on the question" fails after the chats merge (the queue opens without the question's text; not traced, and no layout CSS is in its path) and its gap drag p95 sits on the 10 ms line.

## 2026-11-28 · Security review: workspace trust, rights beyond the command kind, the red team

- **Workspace trust** (`core/trust`, `docs/spec.md` §3). TeaIDE now opens real repositories, so opening a folder must run nothing that the folder brings until its owner says so. Until then only TeaIDE's own `workspace` and `git` servers start. The owner sees one Carbon modal that names what would run (integration programs, the model command, the allow-list, the toolchain, the `.venv` Python, builds and language servers), with **Not now** and **Trust and run**. The decision is the person's (`$TEAIDE_CONFIG/trust.json`), kept per real path and root commit, with a fingerprint of what would run (the list shown, the toolchain file, `_opam`, `.venv`). A change to it asks again, except TeaIDE's own writes (`Trust.rewrite`: seeding the catalog, switching an integration; the model setup must use it too). `TEAIDE_TRUST=yes` trusts at start, for the harness and `demo/run.sh`, whose folders are their own.
- **Rights beyond the command kind.**
  - A source reads only: a changing tool named as a source answers `not_readable`.
  - `node` and `terminal` sources need Steer, and so do terminal sockets. The LAN listener never opens a terminal.
  - Private state (`.git`, `.teaide/` but its settings) is outside the project for every file command and file tool.
  - The allow-list is a grammar (`Sessions.Command_line`), not a prefix.
  - Invites and new SSO people get handles nobody holds.
- **Not done, with reasons:**
  - A builder's direct tool calls still run without a card. That is the role as documented.
  - Secrets of the file store still live under `.teaide/` (git-ignored, refused by every tool).
  - Sockets keep their role until they reconnect.
  - The teagent and Dartea parts are R-T140 to R-T142, R-D120 and R-D121.
- **The red team, the findings and their tests:** `docs/security/red-team-2026-11.md`; the model: `docs/security/threat-model.md`. New suites: `test/e2e/trust.mjs` (16), `test/e2e/security.mjs` (36). New properties: `test/pbt/{trust,paths}`, `test/pbt/layers/pbt_proposal`, `test/scm/pbt_files_escape` and `test_pull_checkout`, plus additions to `pbt_sessions`, `pbt_node`, `pbt_team` and `pbt_log`.

## 2026-11-29 · After the security review: the simulator trusts like the core, a waiting card holds nothing back

- **The simulator honours `TEAIDE_TRUST`.** `test/sandbox` told the shell its folder was trusted but never recorded it, so its hub kept every integration but `workspace` and `git` off (8f316e2): the language server (hover, outline, F12, `@` symbols), the Jira demo's tools and their access tags went missing in `editor.mjs` and `palette.mjs`. `Trust.preset` grants the folder at start when `TEAIDE_TRUST=yes`, for the core and the simulator alike, and the simulator reports the real standing and grants like the core. `demo/check.sh` runs it in a config of its own with the variable set. `trust.mjs` checks that both start the language server (`lsp_document_symbols` answers), the terminal, the tests and the tool tags in a folder the variable trusts.
- **A waiting consent card held every widget back.** `Host.event` ran a widget's commands under the host's lock, so a card that waited for the person stopped every build, feed and event of every other widget. M7 (c43ae1a: "Always" frees one terminal command text) made that card come up again for the query tester's next query, and the maker's next widget "did not start within 30 s". The event now updates the model under the lock, runs each command outside it, and takes the answer back under the lock to the widget's model as it is then, unless the widget was rebuilt meanwhile. `maker.mjs` makes the regression board while the query tester's second card waits, then answers it.
- **Geometry:** a tile that fills one column of a grid row (a master-detail's detail) is measured with its row; a one-span trace in Traces' detail reached the right edge beside the list that reaches the left one (already so at aac0e97).

## 2026-11-29 · TeaIDE.app 0.1.0: a Swift launcher around the bundled core (Q1)

- **A Swift launcher, not Tauri.** One window with a WKWebView needs AppKit and WebKit only: `swiftc` builds it from
  `packaging/macos/Launcher` without an Xcode project, and it brings no third-party code into a closed product.
  Tauri's licence would do too, but it adds a Rust toolchain and a few hundred crates for the same window.
- **The bundle's layout.** The core and `teaide-mcp` sit in `Contents/Helpers` (a place for helper programs that a
  later Developer ID signature covers), the shell, packs and skills in `Contents/Resources`. `Node.Bundle.folder`
  finds each part beside the program (a macOS app's Resources, an installed tree, dune's `_build/default`), so the
  project cores the daemon starts from the same program find them too, with no variable to pass down.
- **The person's environment.** Started by launchd, an app gets `/usr/bin:/bin:/usr/sbin:/sbin`. The launcher reads
  the login shell's environment once (`$SHELL -l -i`, 10 s at most) and gives it to the core, so git, claude, opam and
  node are found as in a terminal; started by a process, it passes that process's own environment on. The start
  screen's footer shows the version and names what is missing (`node.here` answers `version` and `missing`).
- **What the app stops.** Its own core always: a process group of its own, SIGTERM, then SIGKILL after 3 s. A core
  left by a force quit is stopped at the next start. The daemon is stopped only when it runs the app's build, which
  the app compares from `teaide version` and `daemon status`. A daemon of another build (a development checkout's) is
  the person's: the app asks before stopping it.
- **The start screen never asks for trust.** Its folder, `$TEAIDE_HOME/launcher`, is TeaIDE's own state, whose one
  integration (git) the core writes at every start. A fresh Mac's first screen was the trust modal for that hidden
  folder.
- **Keys.** WebKit gives the page a key equivalent before the menus, so the menus hold only what a Mac app must
  (⌘Q, ⌘W, ⌘H, ⌘M, the Edit menu, reload, zoom, full screen) and none of the IDE's (⌘1, ⌘2, ⌘E, ⌘J, ⌘K, ⌘P, ⌘N,
  ⌘/). The smoke test sends them as real key events and checks both that the page receives them and what they do.
- **Not now:** a Developer ID signature, notarisation, auto-update, Intel, Windows and Linux. The app is signed ad
  hoc, and `docs/release.md` gives the first-launch steps for each macOS.

## 2026-12-02 · Widget asks and summon words, whatever composer and phrasing (D58, D62)

- **One way to ask for a widget.** The old `widget:` command made a widget into the project's `widgets/` folder with no
  chat. It is deleted, not kept beside the maker's chat. `widget: …` is now words like any other, and the hints read a
  leading surface label (`widget:`) as that surface whatever follows, so "widget: a test runner" is not sent to the
  planner for the word "test".
- **A word has one part in the ask.** A making verb next to a workspace surface (make, build, create, write, generate,
  and the Russian verbs) is the verb of the ask, so it is not also read as code. This is why "Build todomvc widget"
  went to the planner: `build` was both. Code words other than the verb still make the ask unclear.
- **Summon words do not depend on the composer.** From a chat that is not an arrangement, summon words start an
  arrangement goal of their own, exactly as from the start prompt. They are not offered as "another kind of work", and
  they never go to the chat's agent. An arrangement chat keeps them, so a pronoun ("hide it") means the panel it
  summoned last.

## 2026-12-02 · K1: the widget maker and the critic as a teagent session (D1, D55, D56, D58)

- **The maker is a session whose author is the host.** `Maker.made` runs `Session.solve`. The session's model is the
  maker itself: each turn of the "author" runs the maker's own step (its model turn, the build check, the trial, the
  shots and the critic) and answers with a Dartea program that only does `write "Name.elm" "<the module>"`, or with
  its final answer. teagent compiles that program, stages the write, and commits it through the session's OS. The
  maker's logic is an interpreter over one effect, `Writing { name; source; next }`; everything else it does happens
  inside the author's turn.
- **What the OS allows.** The session's OS is granted the one layer folder (`Widgets.Layer`: the person's
  `TEAIDE_CONFIG/widgets`, or the project's `.teaide/workspace/widgets` when the person asked for the team), with
  `Read` and `Write` only and no network. The project is not mounted. A module name is parsed (`Layer.Name`: a capital
  Latin letter, then letters, digits or `_`), and teagent's `Tools.Path` refuses `..`, absolute paths and tooling
  folders. A model that answers `module ../../x exposing (main)` gets "no module" back, and nothing is written.
- **Stop, budget and journal are the session's.** Stop on the goal or the agent and a budget stop resolve the
  session's `cancelled`. teagent's `stopping` cancels the author's turn or the program, refuses the commit, and journals
  `Ended "Stopped from outside."`. The hand-written race of D56 (`Lwt.pick` against the stop plus a 3 s grace) is gone.
  Any effect the maker starts checks the same promise first. If the stop comes at the very end, the session still ends
  as stopped. The author's turns carry the tokens of the maker's and the critic's model turns, so `Budget_tick` and the
  goal's budget come from the session's `spent`, as for agents. The session's events go to the agent's journal
  (`.teaide/log/agents/<agent>.jsonl`), as for agents.
- **Blueprints too.** `widget from <integration.tool>` and `Teaide.createWidget` write through `Layer.written`
  (teagent's `Tools.write` on the layer's OS) into the person's widgets. A name a widget in any folder already has is
  refused or numbered. Nothing in the core writes into a project's `widgets/` any more. A project's own widgets
  (`demo/widgets`, a repo's `widgets/`) still load.
- **Studio shots** go through `Tools.write` on an OS granted only `.teaide/design/shots`.
- **What is still outside teagent, in one module (`core/servers`):** the model turn (`Servers.Turn`, until R-T166 and
  R-T167 make it a metered call) and making a folder before it is granted (`Servers.Root`, R-T171). The author's turn
  is also host code: the build check, the trial, the shots and the critic are under the session's Stop and tokens, but
  they are not separate teagent calls in its journal. A host-written program needs a model-shaped `ask` today, with its
  8-program cap and its "guess" nudge (R-T170). `Tuning.Effort` therefore allows at most 6 attempts and fixes together.
- **Tests.** `test/kernel/reach.ml` (K0 for the maker) fails on any direct write, process or model call (`Out_channel`,
  `open_out`, `Unix.openfile`, `Lwt_process`, `Unix.create_process`, `Sys.command`, `Sys.mkdir`, `Sys.rename`,
  `Sys.remove`, `Yojson.Safe.to_file`, `Llm.`, `Model.turn`, and others) in `core/maker`, `core/studio`,
  `core/widgets/blueprint.ml` and `core/widgets/layer.ml`. On the code before K1 it finds 22. `test/pbt/maker` (qcheck)
  covers two properties:
  - whatever the replayed model answers (hostile names, prose, missing integrations) and whatever the fake host,
    studio and critic say, only the layer changes, every file in it is a module the model sent, byte for byte, and
    the project's `git status` stays clean;
  - a stop at any of the maker's calls, whether the call returns or hangs, ends it as `Stopped`, with no progress
    after the stop, the session's journal ending in its `Ended`, and the layer unchanged after it.

## 2026-12-02 · Integration secrets stay with their server; summons need no model (D60, D61)

A step towards K3 (`docs/kernel.md` §3) that adds no path around it.

- **A secret is resolved when its server starts, and only that server gets it.** The parsed configuration holds a
  live entry's `needs` as references (`Config.Secret`), never their values. The hub resolves them from the core's
  environment or the Keychain when it starts that stdio server, and hands them to that child only. Every other child
  gets the core's environment without any integration's `needs`. A server's own variables come last and are never
  shadowed by the core's. What the core reports of a server (its stderr) has its secrets blanked.
- **No program sees a secret.** A widget no longer passes a secret through its program (`Integration.remember` is
  gone). `Widget.secret` is a field that the shell draws and sends itself as the owner-only command
  `integration.secret`. The hub takes only a variable that the integration declares in `needs`. Agents, widgets and
  models never get the value, and neither does the journal.
- **Light supervision until R-T169.** A stdio server that ends is started again after 1, 2, 4… s, at most 60. Its
  status says why, and only its own module is missing meanwhile.
- **A summon by name needs no model.** `Agents.start` routes before it asks for a model, and a summon runs on
  `Model.absent`, which takes no turn. The start screen asks the same router through `agents.summon`, which starts
  nothing for words that name no panel. So the start screen never turns a mistyped folder into a goal.

## 2026-12-04 · The direction revised: the cloud that connects people, evidence per change, one budget

The direction: the cloud that connects people (introducing devices, relaying, a mailbox, sessions alive while
laptops sleep, history), evidence per agent change (a human approval by someone other than the author), and one
budget across vendors.
- **Collaboration is core and free, with no product limits** (`docs/collaboration.md`, "Sharing anything").
  Anything is shared as a kernel handle with rights. Limits exist only as configuration in the person's layer,
  project and org policy. IDE AirDrop pushes objects into another person's namespace.
- **Direct first, our relay second** (`docs/network.md` §11.5, decision 14):
  - discovery on the local network needs no server;
  - across the internet, devices meet through our rendezvous service, QUIC hole punching and a relay that cannot
    read what it carries;
  - drops for people who are offline wait in a mailbox;
  - phones always go through the relay or a home node.
- **Mobile is first-class** for all of it.

## 2026-12-04 · The project's toolchain says when it cannot build the project (D6)

- **The check: the libraries the dune files use, against the switch's `lib`.** `Toolchain.readiness` reads every
  `dune` and `dune-project` under the project (not `_*`, `.*` or `node_modules`), takes the `libraries` (with
  `re_export`, without `select`) and `pps` of each `library`, `executable(s)` and `test(s)` that is not `(optional)`,
  drops the project's own names, packages and `.opam` files, and looks for each library's root in the switch's folder
  (`lib/<name>/META` or `dune-package`, `lib/ocaml/<name>` or `<name>.cma` for the compiler's own). No process runs:
  a few hundred stats. `dune build @check` is the truth but takes as long as a build; `opam list --installed` costs a
  second and only covers what the `.opam` files declare. sqlgg's case was exactly that gap: `jsonkit`, `linol` and
  `ppx_deriving_hash` are in its dune files and not in `sqlgg.opam`.
- **Detection stays as it was, parsed.** `.teaide/toolchain.json`, then `_opam`, then the inherited switch. The file
  is read into `Toolchain.Config.t`: `{"opam_switch": "<name or folder>"}` or `{"command": ["nix", "develop", "-c"]}`,
  one field only; anything else is `toolchain_malformed {path, reason}`. A command prefix wraps dune in the ocaml
  integration and the terminal's commands; with it, or with no opam switch at all, readiness is `Unchecked`.
- **Where the person sees it.** A project goal, or a follow-up to one that codes, checks first; a switch that lacks
  libraries ends the goal at once as `goal.ended` `toolchain_missing {switch, missing}`, before a worktree or an agent.
  The goal's card on the Agents canvas shows a red callout, "No toolchain builds this project", with the missing
  libraries, `opam install --switch=<switch> …`, a switch of the project's own (`opam switch create . --deps-only`),
  and how to pin a package opam does not know. `ocaml.ocaml_toolchain` answers the same readiness. Workspace goals
  (widgets, arrangements, layers) do not check: they build no OCaml.
- **Limits.** A library whose findlib root is not its opam package's name (`oUnit` from `ounit2`) is named as the
  library; teagent's sealed shells see an opam switch's environment but not a command prefix; an `(enabled_if …)`
  stanza counts as needed.
- **Tests.** `test/ocaml/pbt_ocaml.ml`: the config read back for any switch or command, and a cut file refused with a
  reason; a fake switch holding a random subset of five libraries yields `Missing` naming exactly the others (an
  optional library's deps, a stale `_build` and the project's own names never count).

## 2026-12-04 · Lighter shell bundles for phones

- **main.js minified.** Dartea does not minify, so dune runs esbuild over its output (`--minify --format=iife`):
  3,054,148 → 1,589,007 bytes, 451 → 319 KB gzip (-9). Without the IIFE esbuild keeps the top-level names of a classic
  script (1.71 MB, 325 KB gzip). Nothing reads Dartea's names from outside (`globalThis.Dartea`, the ports' keys and the
  `$$aim` property survive), esbuild keeps every function's arity, which `$$curry` reads, and it brings no `eval`.
- **kit.js: Carbon was already per component, and nearly all are used.** Matching the `cds-*` tags of the shell, the
  elements and the packs against each component's elements left only `list`, `skeleton-text`, `tooltip` (bar
  `cds-definition-tooltip`), the shell's switcher, the callout notification and a few skeletons and variants unused:
  6,752,925 → 6,705,280 bytes, 1,296 → 1,288 KB gzip. Fonts were separate files already. Carbon is 3.7 MB because each
  component carries its own compiled stylesheet; the rest is x6 (526 KB), Carbon Charts (454), xterm (337), CodeMirror
  (about 600), Carbon Labs' empty state (138) and yjs (65). Loading those on first use is the next lever; the facades
  answer synchronously today (`chart.create`, the editor, the terminal), so it means async element set-up.
- **Dartea's selection idiom now fires once.** It needs a top-level row function whose last parameter is the item, a
  bare parameter compared with `item.field` in text or attribute holes only, every read of that parameter inside such a
  comparison, and the rows given as `List.map (row a b) items`. No list of the shell had that shape: selection reaches
  most lists as data (`pick` of a widget's row), and the rest compare against `model.chosen` inside a local closure over
  `List.indexedMap`. The palette's results (up to 60, moved by ↑ ↓) are now `option placement chosen numbered`, so
  `main.dartea.js` carries `$$aim0` and an arrow key rewrites two rows.
- **Smoke.** `palette.mjs` passes its first 21 checks with both bundles, the ↑ ↓ one included. Its `@` symbols check
  fails before and after this change alike (no outline in the sandbox's demo project).

## 2026-12-04 · The session screen is Room with Stage as its quiet default; TeaIDE knows itself

- **Room + Stage.** Three directions were mocked up (`docs/design/mockups/`, Stage, Stream and Room, at 390 and
  1440). The maintainer chose this combination:
  - A solo session opens as Stage: the composer is the hero, participants sit in a row, the current moment is large.
  - The Room unfolds when a second person joins or a change reaches review: faces with roles, the shared wheel and
    its queue, the diff with live cursors and comments that become instructions, and the evidence card filling in.
  - Stream's turn summaries are the record to scroll back through.
  - It is the starter pack's default only. Every part is an editable widget in a pack.
- **TeaIDE knows itself** (`docs/self.md`). A self map, derived from what is interpreted, names everything TeaIDE
  has or shows: refs, auto-derived names, what each thing shows now, what it can do, where it is. A name resolves
  without a model where possible: an exact or misspelt name, then pointing words, then content, then a model turn
  with a slice of the map. The map extends `core/layout/summoning.ml`'s panel catalogue to every kind.

## 2026-12-04 · K2: a goal's model turns go through teagent's model server, under the goal's job

- **teagent at 91c5cbe.** It brings handles (R-T163), jobs with quotas and kill (R-T164), roots outside the project and
  the model as a server (`Server.Model`, the first part of R-T166). Its new libraries `kernel` and `server` take the
  top-level names of two of ours, so `core/kernel` is now `core/commands` (`Commands`) and `core/server` is
  `core/listener` (`Listener`). Widgets pass an empty handle table to `Handler.interpret`, which keeps their calls as
  they were.
- **A job per goal.** `Agents.launch` makes a root job whose token quota is the goal's budget; a goal raised after its
  budget ran out starts with what it spent already charged. Its OS offers the model only; the agents' sessions keep
  their own OS and `cancelled`.
- **Every model turn of a goal is held and charged.** `Servers.Meter` wraps `Model.turn` in `Server.Model.served`. The
  planner, the parts and the layer agent (their sessions' `ask`), the arranger, the maker and its critic all ask
  through it. A turn holds its estimate plus at most 16,000 written tokens before it starts, the reply is cut to what
  was held (`Model.turn ~limit`: the API's `max_tokens`, and a replayed reply's output), and the job is charged what it
  used. One served model per conversation (cue and stable prompt), so from the second turn on the estimate starts from
  the last count. The stable prompt counts in the estimate.
- **The meter is the job's.** Each charged turn is journaled as a `budget.tick` of its agent at once, the maker's and
  the critic's included (D27); the session's own token count no longer makes ticks. The old check "spent ≥ budget, then
  stop" is gone: a turn that cannot hold its estimate and one token more ends the job with `Spent Tokens`, which stops
  the goal with `budget_spent`, so it ends `over_budget` and "Raise budget and continue" works as before (D9).
- **Stop is a kill.** Stop on the goal, a core restart or the budget kills the job, which ends a turn blocked on the
  model at once, and that turn's session ends as stopped. The arranger could not be stopped during its turn; now it
  ends `Stopped` (D55 and D56 for every goal, not only the maker's).
- **Host turns are journaled per goal.** The job's journal is `.teaide/log/goals/<goal>.jsonl`: each turn as a
  `model.turn` call keyed by its prompt's digest, with the reply, and a `killed` where a kill ended one. With
  `TEAIDE_REPLAY_GOALS` naming a folder of such journals, a goal's turns are answered from its journal and the model is
  not called, the planner's included (Q2). No UI for it.
- **Still outside teagent:** questions (`Agents.ask`, a direct `Model.turn` with no job) and the critic of the
  `design.critique` tool an agent or the person calls (`Studio.serve`, under an unmetered job). Cancelling one agent's
  turn (its own Stop or Retry) leaves what the turn held charged to the goal: R-T172.
- **Tests.** `test/pbt/core/pbt_meter.ml`: over any quota and any replayed turns whose input fits a token per two
  bytes, the job charges no more than the quota, the ticks are what the job charged, and once a turn is refused every
  later one is too; and Stop during a pending arranger turn (the first, or the second after one it could not read)
  ends the goal `Stopped` within 5 s, with no tick after the stop. Both fail with the kill or the cut removed.

## 2026-12-04 · K2b: questions, the critic and agent sessions under jobs

- **Questions.** `Agents.ask` runs its session with `Session.within` under a root job of its own: the session budget is
  its token quota, its turns go through `Servers.Meter` and are journaled in `.teaide/log/questions/<question>.jsonl`.
  A question whose job runs out fails as `ask_stopped` by `budget_spent`. There is still no Stop command for a
  question; its job is where one will land.
- **The critic of `design.critique`.** Inside a goal, `Studio.Agent` carries how the calling agent's job meters a
  model, so its turns are charged to that job and ticked to that agent. Called by the person, it runs under a root job
  of four times the longest reply, journaled in `.teaide/log/reviews/<shot>.jsonl`. `Servers.Meter.unmetered` is gone.
- **Agents.** Every agent gets a child job of the goal's job per attempt (a retry gets a new one), and its turns hold
  against it. A spent child ends the goal over budget as before. teagent 91c5cbe refuses a child job in another
  directory, and every agent works in its own worktree, so each session runs under a root job of its own OS, killed
  when the agent's child job ends, with its steps and shell commands copied up to the child after each session event
  (R-T173). Stop or Retry on an agent kills its session's job, which ends a pending turn by cancelling it, and then its
  child job; killing the child first would write a `killed` into the goal's shared journal mid-goal, which a replay
  would apply to whichever agent read past it. Stop on the goal kills the goal's job and every job under it. A killed
  session's `killed` events stay out of the agent's own journal, so a retry or a resume replays it without stopping
  at once. The maker and the arranger stop through their child job.
- **Journals.** `Servers.Journal` names a job's journal (a goal, a question, a review) and writes it; the agents no
  longer write the goal's.
- **R-T172 stays.** A turn cancelled by one agent's Stop or Retry still leaves what it held charged to the goal; with
  the child job killed instead, the refund would be dropped on the ended child. It is teagent's to fix.
- **Tests.** `pbt_meter`: for 1 to 3 parts of 0 to 2 programs each and a Stop after any number of turns asked (of the
  goal, or of one part and then the goal), no `budget.tick` comes after the stop, a stopped part ends within 5 s
  without a tick after its stop, every part ends, and the goal ends `Stopped`. It fails when an agent's Stop does not
  reach its session.

## 2026-12-04 · teagent ABI 6: channels, servers for the person and fetch, donations, supervision, resume and fork, host-written sessions

- **Vendored.** `vendor/teagent` moves from 91c5cbe to bac778a (ABI 6), its Dartea to fe44646. What broke in TeaIDE:
  four new `Value.tool` constructors (`Open`, `Duplicate`, `Send`, `Receive`), which the agents' handlers pass to the
  inner handler and name in their spans; `Handler.interpret` taking a `Kernel.Process.t`, which the widget host makes
  from an empty table; `Job.Exhausted`, `Driver.Crashed` and `` `Exhausted `` in `Server.Model.turn`'s error.
- **New ends, plain reasons.** A session whose world raises ends with `Crashed`: an agent shows it as `run_broke` with
  teagent's reason, as an exception in its run always did; a question fails as the model unreachable, with the reason
  in the fault's report (the shell's question view has no case of its own for it yet). A metered turn whose job is a
  donation that ran out ends as killed with "the donation ran out of tokens". A job of TeaIDE's that ends `Exhausted`
  does not end its goal over budget, since a donation's giver goes on; a question's job that ends so is stopped by its
  budget.
- **The maker is a host-written session (R-T170).** `Maker.made` passes `~author` to `Session.solve`: each module is a
  `Program` of the session and the end is its `Answer`; a program that does not compile is the maker's refusal. Gone:
  the `ask` that wrapped a program in a reply with a fence, the tokens threaded into those replies (`Servers.Turn`
  answers with text only, `Studio.criticism` and `Studio.preferred` carry no usage), and the cap of 6 on
  `Tuning.Effort`, which existed so every write fit in teagent's 8 programs. Kept: backquotes written `\u{0060}`, since
  teagent logs each program inside a fence and a replay reads it back with the parser of R-T161. The maker's property
  test now runs up to 6 attempts and 4 fixes, and one property runs 9 to 12 attempts that each write a program.
- **Folders that are not there yet (R-T171).** `Servers.Root` no longer makes a folder before it grants it. It grants
  the project's OS with one handle, `layer`, on the folder, and `Os.only [ Run ]`, so a program has no plain call:
  a folder outside the project (the person's `<config>/widgets`) is bound as the root `/layer` with `Os.binding`, one
  inside it (`.teaide/workspace/widgets`, the shot store `.teaide/design/shots`) is named by its path there. teagent
  makes the folder on the first commit. The maker's program is `writeIn layer "Name.elm" "…"`. A root may not overlap
  the project, so when the person's TeaIDE folder lies inside the project (a project opened at the home folder), its
  widgets are named as a folder of the project (`Servers.Root.placed`).
- **R-T172 and R-T173 stay.** bac778a still drops a cancelled turn's hold and a refund on an ended job, and
  `Os.within` still refuses a child job in another directory, so K2b's root job per agent session with its steps copied
  up stays. The maker's OS is now the project's, so only its `Run` offer, which the goal's OS lacks, keeps it from
  being a child of its agent's job.
- **Not used yet.** Channels (the wheel, `agents.tell`), carried handles (sharing), `Session.forked` and
  `Session.solve ~resumed`, `Handler.supervised` for integrations (K3) and `Job.donated`: `docs/kernel.md` §7 says
  how each lands.

## 2026-12-04 · The session screen built: Stage by default, the Room when someone joins or a change waits

- **One pure seat.** `ClassicIde.seat` reads the people present and the decisions: two distinct people or a change
  waiting for review give the Room, anything else the Stage. The Agents canvas shows `IdeRoom` or `IdeAgents`, and the
  other one waits in the right dock. A property test interprets the pack's own function.
- **Presence reaches widgets.** The collaboration relay hands the session room's awareness to the widget host
  (`Room.present_people`, `Relay.create ?present`, `Host.present`), deduplicated by person, so `Bus.people` carries
  each person's name, colour, role and where they are. A change of presence wakes the widgets as a new event does.
- **Evidence is folded from the journal, never typed in.** `core/widgets/evidence.ml` builds a card for every staged
  diff whose agent and goal are known: asker, writer and model, approvers by their latest ruling, standing and merge
  commit, comments on its files. "Not the author" is a constructor only `Evidence.approval` makes, and only when the
  asker is known and is another person; the card leaves a row out rather than guess (no Checks row, since agents'
  test runs are not journaled per change; no Roll back before a merge).
- **Approve and sign is the person's own ruling.** `Widget.Sign` is a new ruling the shell draws as "Approve and sign"
  and sends as the review queue's Accept, so policy (owners, independence) still decides what an approval carries.
- **Faces.** People are circles, agents squares, in `Widget.faces`, `Widget.spotlight` and `Widget.byline`; agents
  take cool colours only (blue replaced magenta), people warm ones.
- **Left for later.**
  - The shared wheel: who steers is the goal's asker, because `goal.followed` does not say who sent the words.
    TODO: journal the sender of each follow-up, then hand the wheel over through typed channels (R-T165).
  - The composer's "To:" chip: the placeholder already names the chat; addressing an agent by `@` stays as it was.
  - Live cursors and comments that become instructions to the agent.
  - The phone arrangement (`.mobile`) keeps its own screens; the Room and the Stage hold at 390 px in the workbench
    arrangement and in any narrow pane, by container queries.
  - Asking for a view by name is a workspace goal of its own, so the Room's heading falls back to that goal when
    nothing waits for review. In `team.mjs` the core places the summoned view and the right dock opens under its
    name, but its body stayed empty while the same session's canvas held the Room; a solo session shows it whole.
    Not chased here.
  - In a 320 px dock the composer's bar wraps ("New chat" breaks, the model link runs past); the composer was not
    made for a dock that narrow, in the Stage either.
- **Tests.** `pbt_seat` (the seat, and that both widgets compile), `pbt_evidence` (never "not the author" for the
  asker, approvers by latest ruling, roll back only once merged, writer and asker as journaled), `team.mjs` (the Room
  at 390 and 1440 with three people present: the card, nothing sideways, the geometry probe; summoning it by name in
  English and Russian), `agent-first.mjs` (the Agents canvas turns into the Room once the change waits). The geometry
  probe counts each track of a grid of several columns as a column of its own, so the Room's two columns are measured
  apart.

## 2026-12-04 · The Room fixed after the first look, and the shared wheel built

- **A colour of one's own.** People's faces are circles in one of five warm hues of Carbon's palette (`Widget.Warm`:
  orange, rose, coral, gold, clay); agents keep the cool ones. `Widget.warmth` hashes a person's id to a hue and gives
  the next free one to whoever would share it, so the hue follows who someone is, not where they stand, and up to five
  people never share one. Carbon's magenta and red were one colour on the dark theme, which is why two people looked
  alike; `cds-user-avatar` offers no warm hues of its own, so the shell draws the circle.
- **Everyone in the change is in the face row.** The Room's faces are the people present and everyone who took part:
  the asker, commenters, approvers, the wheel's holder and whoever has words waiting, each with their role (when
  present) and what they do or did.
- **Nothing is cut.** A line of code wraps inside its own box at every width, and the face row wraps rather than runs
  off. The change's column runs down to the composer, so no empty band opens under a short change.
- **Time ago, one way.** `Widget.ago` draws "Asked 31 min ago" with the shell's own `x-since` in its "ago" kind, as the
  conversation and notes do.
- **A crashed question says why.** `question_fault` gains `crashed { reason }`; teagent's plain reason reaches the
  conversation ("It broke while it worked: …") instead of "the model could not be reached".
- **The shared wheel.** `goal.followed` journals who sent it (`by`). A running goal's wheel is folded from the journal
  (`core/sessions/wheel.ml`): the asker holds it until someone with the steer right takes it (`wheel.taken`) or the
  holder hands it over (`wheel.handed`). Words said to a running goal are interjections (`wheel.interjected`, with the
  author and when); the holder's, and everyone's while nobody holds it, go straight in by policy, others' wait for the
  holder (`wheel.let_in`). This replaced the follow-up path for running goals: a follow-up sent to a running goal by a
  person is an interjection, so there is one way in; an MCP client with no person still gets `goal_still_running`.
  The listener stamps every `agents.*` tool call with the member who made it (`caller`), so the core never trusts a
  client's say about who speaks.
- **Into the running agent.** Each agent session gets a host channel granted as `steer` (teagent ABI 6). Words let in
  are written into its other end while the session runs, else when the goal's next session starts, and journaled as
  `wheel.reached`; the session's system prompt says how many wait, and its programs take them with `receive steer`.
- **A comment becomes an instruction.** "Make it an instruction" on a line comment (`agents.instruct`) puts its words,
  under its author's name, in the same queue, meant for the agent that wrote the change; once the goal has ended it is
  a follow-up to that agent. The comment then reads "Became an instruction to <agent> · 1st in the queue".
- **Widgets.** `Widget.wheel` (title, holder, what can be done, the queue) and the rulings `TakeWheel`, `HandWheel`,
  `LetIn` and `Instruct` are the pack's; the shell decides who sees which (the steer right, the holder) from the
  journal it already folds, and a person's layer can replace any of it.
- **Left for later.**
  - Handing the wheel offers only the people present; someone away cannot be handed it from the Room.
  - Who turned a comment into an instruction is not journaled apart from the comment's author.
  - A comment made an instruction after its goal ended starts a follow-up, and the Room does not yet mark that comment
    as done.
- **Tests.** `pbt_wheel` (through any sequence of taking, handing over, saying and letting in, the queue keeps the order
  words were said in and never loses or repeats one; only the holder lets words in), `pbt_seat` (a person's colour
  follows who they are and is distinct among up to five), `team.mjs` (at 390 and 1440: Mira, who only commented, in
  the face row; distinct warm colours; "Asked 3x min ago"; no line of code cut; her comment made an instruction in one
  click reaches the queue, 1st, journaled as hers; the geometry probe).

## 2026-12-04 · R-T173: agent sessions under true child jobs of the goal's job

- **Vendored.** `vendor/teagent` moves from bac778a to 18daad4 (`Os.moved`), its Dartea stays at fe44646.
- **One tree.** The goal's job holds the project's OS with every call, the usable APIs and the `steer` end (it held
  only `Model`). Each attempt of an agent gets a child of it whose OS is the goal's moved into the agent's worktree
  and narrowed to the agent's calls, and its session runs under a child of that, kept out of the goal's journal. The
  session's steps and shell commands are charged up the tree as they happen; the copy-up after each session event
  (`charged`, `mirrored`) and the root job per session are gone. An OS that cannot be moved gives a killed job that
  offers nothing.
- **Stop stays.** Stop or Retry on an agent kills its session's job, which cancels a pending turn, and then its child
  job, so no `killed` lands in the goal's shared journal mid-goal; Stop on the goal kills everything under it.
- **The maker stays on `Session.solve`.** Its OS binds the person's widgets folder as the root `/layer`, which
  `Os.moved` does not move into and no child of the goal's job may bind, so it keeps its handle and its job's end
  stops it, with its steps not charged.
- **R-T172 stays open.**
- **Tests.** Replay only: `test/pbt/core` (`pbt_meter`'s Stop properties), `test/agents`, `test/ocaml`,
  `test/pbt/maker`, `test/kernel`.

## 2026-12-04 · TeaIDE knows itself: the self map, refs and pointing words (docs/self.md steps 1–3)

- **One map, computed, never kept.** `core/self` computes one typed entry per thing (`ref`, `title`, `names`,
  `about`, `where`; `kind` is the ref's, `can` follows from `where`) on each phrase, from the journal and what the
  core sees now (`core/bin/seen.ml`). Nothing is registered by hand, so the map cannot go stale. The panel catalogue
  of `core/layout/summoning.ml` moved into it; the pack's hand-written English and Russian names stay as overrides.
- **Names from what is interpreted.** Module names split into words, the short name a widget's doc comment opens
  with, titles, an agent's title, a goal's text. Labels and figures go into `about`, not into names, so "show my
  layouts" does not hit a widget that happens to draw the word.
- **Resolution with no model, cheapest first.** A `teaide:` URI; a pointing word (focus, then what words named in
  this conversation, then elsewhere, then what people present have open: the first the verb can act on); "what Mira
  has open"; an exact name; a bare kind word stays with the model; a kind's word with a name, content words, a
  misspelling or a prefix within that kind; then a misspelling, a prefix or content words across the map. Two to four
  candidates ask one question with a button each.
- **Where things open.** Sessions and agents open through the layout's picks, so Undo takes them back; files, diffs,
  people and commands open in the shell from a new `open` arrangement op. A comment opens the file it is on. Only a
  guest's shell ignores `open`: arrangements are the owner's, and `goal.arranged` does not say whose words they were.
- **Presentations.** `Widget.presenting ref body` in the widget library; the shell makes it focusable (`ref.focused`)
  with a menu of Open, Ask about it, Start a goal with it and Copy its ref, also on right-click. The offers reach the
  shell through the widget hooks, so the person's own widgets present objects too, without the compositor's acts.
- **Left for later.** Drag and drop and sharing of refs; terminals, Ask threads and budgets as kinds; the model
  fallback with a slice of the map (step 4); the map as the `ui` server's directory (step 5); journaling who sent an
  arrangement's words, so only their shell acts on `open`.
- **Tests.** `test/pbt/self` (names resolve back, misspellings within the bound, pointing words, the person's layer,
  URIs round-trip in the core and in the shell's `Object.elm` interpreted by teagent), `pbt_summon` and
  `workspace-words.mjs` (four phrases and a presented object, on the replay model with no model turn).

## 2026-12-04 · Q4a: streaming providers, real usage, live thinking (D52, D10 in part)

- **Parse at the boundary.** `core/streaming` turns a provider's bytes into typed events: thinking, text, tool use,
  usage, the final result, a failure, and `Other` for any event it does not know, kept whole. `Lines` splits chunks at
  `\n` (and `\r\n`) whatever the chunking; `Claude_code` reads `claude -p`'s stream-json, `Messages` the API's SSE;
  `Reply` folds the events into the turn's text, thinking, usage and ending.
- **`claude` always streams.** For a `command` named `claude`, TeaIDE drops other output flags and adds
  `--output-format stream-json --include-partial-messages --verbose` (`--verbose` is required with `--print`).
  Another program streams with `"output": "stream-json"`; otherwise its plain text is the answer and its tokens are
  estimated.
- **The job is charged what the provider reports.** The usage of `claude -p`'s `result` (or the API's last
  `message_delta`) is the turn's: input, cache read, cache write, output. A turn whose usage is estimated says so:
  `budget.tick` carries `counted` (`reported` or `estimated`), and the agent pane shows `≈` and "estimated".
- **The `anthropic` provider** streams (`stream: true`) with `thinking: {type: "adaptive", display: "summarized"}`, and
  caches with three breakpoints: the system prompt, the conversation's first message, and the top-level automatic one
  for the conversation after it. Thinking blocks are not sent back in later turns' history.
- **Live thinking.** The running turn's thinking and text are a non-logged `thinking` source for packs, like
  presence; a version counter wakes the host loop per piece, so the live line has no gaps. The turn leaves the source
  in the same tick its `agent.thought` (final thinking and seconds) and `budget.tick` are journaled, so the section
  goes from open "Thinking" to closed "Thought for N s" without a frame between. Deltas are not journaled.
- **No live model calls.** Everything is built and tested on recorded streams (`test/fixtures/streaming`) and replay.
  Tests: `test/pbt/streaming` (on any chunking the deltas add up to the final text and thinking; a streaming command's
  job is charged exactly its reported usage; a plain one is charged an estimate and says so), `test/e2e/thinking.mjs`.

## 2026-12-04 · Opening by words is the speaker's, the first sharing verb, and the Room's gaps closed

- **Whose words.** Every way words reach the core now says who spoke them: `input.submit` takes the speaker from the
  socket (`Commands.handle ~by`), and the `agents` tools from the stamped `caller`. `goal.arranged` journals an
  `audience`: `speaker` (only that person's shells act on its `open` ops) or `everyone`; none when no person spoke
  (an MCP client), which keeps the old rule, every shell but a guest's. The shell's choice is one function,
  `Object.reaching`.
- **The first sharing verb.** Words that end in "everyone", "everybody", "всем" or "всех" ("open it for everyone",
  "покажи всем") reach everyone (`Self.Summoning.reach`); with nothing else named they point at the last thing named,
  as "it" does. Arranging by the model reads the same words.
- **Make it an instruction.** The wheel journals the person who clicked as `by`; the comment stays the source
  (`from_comment`), and the Room's queue reads "Ravi Patel · from Mira Sato's line comment". The `instruct` tool needs
  a caller now.
- **After the goal ended.** A comment made an instruction then starts a follow-up that journals it
  (`goal.followed.comment`); the evidence card's comment carries the follow-up (`followed`), and the Room marks it done
  with a link to the goal. Making it an instruction again is refused (`comment_instructed`).
- **Hand over to anyone who may steer.** `Bus.members` is the roster (handle, name, role, rights); the Room offers the
  wheel to every member with the steer right besides its holder, and the core refuses anyone else
  (`not_a_steerer`). A holder who is not here keeps it: the wheel says "The wheel waits for Mira Sato, who is not here
  yet" and their face "not here yet" until they arrive.
- **Roles from the roster.** `Bus.people` takes each person's role (and handle) from the roster, matched by name as the
  collab relay names people, the owner as the roster's owner; someone the roster does not list is a guest. The collab
  relay's own owner/guest is no longer shown as a role.
- **Live thinking in the spotlight.** The Room's spotlight shows the agent at the wheel (the one in a model turn, else
  the running one, else the change's writer) with its live thinking, folded to its last thought once the turn is over;
  the Stage's "is at work" spotlight does the same and also shows an agent thinking before its first step.
- **Left for later.** Arrangement ops other than `open` still change the owner's layout whoever spoke. The roster and
  the collab relay still know a person by name, not by one id. `thinking.mjs`'s check that the planner's section
  closes races the planner's row giving way to its part's (it fails now and then before this change too).
- **Tests.** `pbt_object` (on any shells and words, with or without a sharing phrase, named or pointed at: what words
  open reaches exactly the speaker's shells unless shared, the core's reading and the shell's `Object.elm` together),
  `pbt_seat` (both widgets compile), `team.mjs` (Sam reads "builder" in the Room at 390 and 1440; Mira's comment made
  an instruction by Ravi is journaled as his, from her comment; Sam hands the wheel to Mira while she is away and it
  waits for her until she arrives; Mira's "open NOTES.md" opens only in her shell, "покажи всем" in Ravi's and Sam's;
  the geometry probe at 390 and 1440), `workspace-words.mjs`, `thinking.mjs`.

## 2026-12-04 · TeaIDE as a platform people write software for

The maintainer asked that TeaIDE be like a real operating system: people, and the LLMs they ask, write software for it. That software includes canvases drawn with GLSL, filesystems and games, even games that turn the work itself into one. `docs/apps.md` is the design:
- An app is a pack with a manifest that is enforced as a ceiling.
- `llms.txt`, an app skill and an app-building MCP server let any model write, check, run and look at an app.
- A canvas surface primitive covers 2D and WebGL. Dartea compiles WebGL and GLSL since b435d2f; interpreted widgets need a `Canvas` value from teagent.
- Filesystem servers are mounted through namespaces.
- Gamification is an optional pack reading the journal.
- Apps are distributed through catalogs.

Security (R-T140–R-T142) comes before anything reaches people outside the team. `docs/roadmap.md` now indexes every ask of the maintainer with its design, what is built and what comes next.

## 2026-12-04 · Q4b: the repository map, `code.search`, models per step and the measurement (D10, D54 in part)

- **A lexical map, not tree-sitter.** `core/code` reads each file at its top level, line by line: OCaml (`let`, `type`,
  `module`, `val`, `external`, `exception`, `class`; an `.ml` with an `.mli` is one entry shown by the interface's
  `val`s), JS/TS, Elm, Python, Go and Rust, each definition with the line it starts on and its head as one line. No
  grammar to vendor and no build needed; `.cmti` files and merlin are left for later, since a project built with
  another compiler cannot be read by ours.
- **The files are git's.** `git ls-files --cached --others --exclude-standard`, never `.git/` or `.teaide/`; outside a
  repository, a walk that skips dot folders, `_build`, `node_modules`, `_opam` and `target`.
- **Ranked for the task, cut to a budget.** A file the words name by its path comes first, then by its file name, then
  the words in its name, folders, module and definitions, then how lately and how often the last 300 commits changed
  it, then how shallow it is. The first three entries show up to 30 definitions, the rest 12. The map never passes
  `map_tokens` (2 500 by default, a tuning knob), counted as the core estimates: four bytes to a token.
- **In the cached prefix.** A session's map is drawn once, from its own worktree, before its first turn, and goes into
  `Meter.turn`'s `stable` part: the `anthropic` provider marks it as a cache breakpoint, and `claude -p` sees the same
  prefix on every turn. The map stays the same for the whole session, so the conversation keeps its cache.
- **Incremental.** The index of each folder a session was mapped in is kept (at most eight); a refresh stats every file
  and reads again only one whose size or time changed, or whose time is within a second of when it was read (git's
  "racy" rule), keeping the outline when the digest is the same.
- **`code.search` is an integration the core hosts**, `code` with the tool `search`, so it reaches agents' programs the
  same way as every other integration (`Code.search { query } Code.searchOptions`, a `Reads` call that asks no one) and
  widgets with a typed answer. An agent's own call is answered in its worktree with its staged changes, and only when
  its OS offers `Read` or `Grep`; a hit in a path its OS hides or refuses is left out. ripgrep when `rg` runs
  (`--hidden --no-ignore-dot --no-ignore-parent`, never `.git` or `.teaide`), else the core's scan of git's files; at
  most 20 lines a file. A name is matched as a word with its case and its top-level definitions come first, marked
  `definition`; other lines are `use`, and a query that is not a name answers `text`.
- **Models per step.** Unless the person named a model for the session: the planner and the maker on Sonnet, the
  arranger and the critic on Haiku, the parts that change the project on the goal's model. `steps` in
  `.teaide/model.json` overrides them under the project's `agents.json` and the person's.
- **The slim brief** is the map and the goal: the planner is told to look through them and `Code.search` and read only
  the files the plan rests on, instead of reading the project.
- **The measurement.** Each run of a goal journals `goal.measured {turns, input_tokens, cached_tokens, output_tokens,
  seconds}` right before its `goal.ended`: the model turns charged, fresh input (cache writes among it), cache reads,
  output, and the seconds from launch. The agent pane shows the sum over the goal's runs as one muted line under its
  budget.
- **No live model calls.** Tests: `test/pbt/code` (the four properties), `test/pbt/tuning` (the stock steps),
  `test/e2e/repo-map.mjs` (replay on a small OCaml repository: the brief opens with the map, the planner runs on the
  planning model, its `Code.search` call returns typed hits with the definitions first and nothing ignored,
  `goal.measured`, the pane's line).

## 2026-12-04 · The shell on Dartea 58e461e: its own minifier, and selections it now aims

- **Pin.** `shell/dartea.pin` moves from 3428b35 to 58e461e: selections aimed through fields (`model.chosen`), local
  closures (lifted to the top level by the compiler) and `List.indexedMap` indices, and `dartea make --minify`.
- **main.js is `dartea make --minify`, not esbuild.** It wraps the program in a function (only `globalThis.Dartea` is
  global), keeps the `$$aim` property the elements read and the `/*! */` licence header, and writes
  `dartea.LICENSE.txt`, which is served beside `main.js`. `main.dartea.js` stays as the unminified build for debugging.
  The shell has one Dartea bundle: the phone and mobile surfaces are part of `Main.elm`.

  | main.js | raw bytes | gzip (-6) | gzip (-9) |
  | --- | --- | --- | --- |
  | before: 3428b35, esbuild `--minify --format=iife` | 1,635,278 | 329,929 (322.2 KiB) | 327,688 |
  | 58e461e output, esbuild as before | 1,640,640 | 331,016 (323.3 KiB) | — |
  | after: 58e461e `--minify` | 1,657,739 | 322,945 (315.4 KiB) | 321,161 |

  Dartea's minified output is 17 KB larger raw than esbuild's and 8 KB smaller gzipped.
- **esbuild stays in `shell/package.json`.** The shell's dune build no longer runs it, but `npm run kit` bundles the
  kit with it and `test/e2e/pbt.mjs` builds its fast-check bundle with it.
- **Selections now aimed** (`$$aim` in `main.dartea.js`):
  - the Composer's @-mentions (`index == mention.chosen`, ↑ ↓): the rows sat inside `if List.isEmpty offered`, so
    they were one subtree. Each case now draws its own list box and the rows are a bare `List.indexedMap`;
  - the start prompt's completions (Home's folders and projects, first-run suggestions): they compared
    `active == Just (offset + at)`. The rows are now numbered per group (`{ at, row }`) and compared with
    `pointed`, the active position or -1 for none;
  - the layout switcher (`name == layout.name`), aimed by the new compiler with no change;
  - the palette, as before.
- **Left as they are:**
  - the Files tree (`files.selected == Just branch.id`): a recursive keyed tree whose rows are
    `List.map … ++ nodes children`, over `Branch` values rather than records, with handlers decoded from the widget;
  - the Hosts tree (`model.selected == selection`): compares a custom type;
  - the awaiting reviews (`Maybe.map keyOf chosen` against `keyOf item`): a variant's key and a short list;
  - the Code tabs and groups (`tabKey tab == tabKey now` on a zipper), the Start and Tiling tiles (`List.filterMap`,
    a drag target), the Queue's rulings, the rail, the first-run opener and the documents' `front`: a few entries each;
  - comparisons in `update` (`Code.activePath model.code == Just path` and others): not views;
  - the packs (IdeAgents, IdeRoom, IdeDebugger, IdeTimeline): teagent interprets them and Dartea never compiles them.
    Their selection reaches the shell as data (`Picked`/`Unpicked` on a widget row).
- **What an aim spares.** A row is skipped only when its item is the same value as at the last draw. The palette,
  the prompt and the mentions rebuild their items in the view, so an arrow key still calls every row function.
  Keeping the items in the model is what would let the aims skip those calls.
- **Tests.** Full `dune build @default`; `node --check` on `main.js`, `main.dartea.js` and `kit.js`;
  `workspace-words.mjs` 44/44 and `team.mjs` 70/70. `palette.mjs` passes the same 21 checks as with the old bundle, ↑ ↓ included, and
  fails its `@` symbols check as before (no outline in the sandbox's demo project).

## 2026-12-04 · The shell on Dartea 2ff3f13: the start prompt aims through `Just`

- **Pin.** `shell/dartea.pin` moves from 58e461e to 2ff3f13 ("Aim through Just and helpers"): a row's key may be held
  in `Just` (`selected == Just item.id`), the selection side may be any expression over one captured value (a field
  chain, a function applied to it), and the compiler follows the comparison into a helper the row calls. The key is
  still the item, one of its fields or the index, and must be an `Int`, `Float`, `Char`, `String` or `Bool`.
- **The start prompt compares with `Just` again.** `config.completions.active == Just numbered.at` replaces the
  sentinel `pointed = Maybe.withDefault -1 active`; `main.dartea.js` aims it with a `pick` that unwraps the `Just`.
  The mentions, the layout switcher and the palette stay aimed as before.
- **Still not aimed:**
  - the Files tree. Two things stop it, and 2ff3f13 removes neither: the selection is passed down the recursive
    `nodes`, so it escapes the row function; and the tree is decoded again from the widget's JSON whenever the pack
    changes the selection, so every `Branch` is a new value and an aim could not skip a row even if it held;
  - the Hosts tree (`model.selected == selection`): the key is a custom type;
  - the awaiting reviews: the key is `keyOf item`, a function of the item, not a field;
  - the rail, the Start and Tiling tiles, the tile menu, the first-run opener, the Queue's rulings, the review's
    issues: lookups inside `Maybe.map`, `List.filterMap`, a tree or a list consed onto other rows; a few entries each.
- **Items in the model: not done.** A row is skipped only when its item is the same value (`===`) as at the last
  draw. None of the three lists has such items, and keeping them in the model is not a clean change:
  - the palette's entries come from `Context`, which the shell hands it at every draw (commands with their actions,
    tools, the outline, the active file, recent files), and each is wrapped in a fresh `{ index, entry }`;
  - the prompt's completions are built in `Main`'s view from Home's and first-run's facts, carry their `chosen`
    message, and are wrapped in a fresh `{ at, row }`;
  - the mentions rebuild `File` and `Problem` items each draw (the symbols, terminals and commits are kept).
    Keeping files as `Item` in `Mention` would let a `files` field hold a symbol.
- **Size.** `main.js` 1,658,298 bytes, 323,079 gzip -6 (315.5 KiB), 321,303 gzip -9.
- **Tests.** Full `dune build @default`; `node --check` on `main.js` and `main.dartea.js`; `workspace-words.mjs` 44/44,
  `team.mjs` 70/70; `palette.mjs` 21 passing and its known `@` symbols failure; `first-run.mjs` passes its start
  prompt checks (38/39: its phone step found no core listening, which the shell does not touch).

## 2026-12-04 · `claude -p` apart from the person's Claude Code, a cached prefix, and the acceptance holes (D64–D68, D70, D71)

- **TeaIDE's `claude -p` never loads the person's Claude Code setup (D64).** `core/claude` rebuilds the command line
  from the program alone. Of model.json's arguments it keeps only the model choice (`--model`, `--fallback-model`,
  `--effort`); everything else (`--settings`, `--append-system-prompt`, `--mcp-config`, `--plugin-dir`, `--add-dir`,
  `--agents`, `--tools Bash`, `--continue` and the rest) is dropped. It always adds `--safe-mode` (no CLAUDE.md, skills,
  plugins, hooks, MCP servers, custom commands or output styles), `--setting-sources ""` (no user, project or local
  settings), `--strict-mcp-config`, `--disable-slash-commands`, `--tools ""`, `--no-session-persistence` and
  `--exclude-dynamic-system-prompt-sections`, and sets `CLAUDE_CODE_DISABLE_CLAUDE_MDS=1` and
  `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1` over whatever the environment had.
  - **Not `--bare`.** On this machine (Claude Code 2.1.336) `--bare` reads only `ANTHROPIC_API_KEY` or an
    `apiKeyHelper`, never the OAuth login of a Claude subscription, which is how a developer may run it. `--safe-mode`
    leaves the login alone and turns off the same customizations.
  - **TeaIDE's prompt replaces Claude Code's.** `--system-prompt-file` carries the stable part of the prompt; the file
    is named by the text's digest in `$TMPDIR/teaide-prompts` (0600), so the same text is the same file and the same
    command line. Claude Code's default prompt, its environment section and its tool instructions are gone.
- **A byte-stable prefix (D64).** The system prompt of a `claude -p` turn is `stable` when the caller has one, else
  `system`; the rest of `system` and the conversation go on stdin. An agent's `stable` is now its repository map and
  teagent's own system prompt (the manual, the modules, the examples), both fixed for the session; the rules, skills
  and context that change as it reads, and steering, follow on stdin. The `anthropic` provider caches the same block.
- **Per-turn numbers (D64, D70).** `budget.tick` gains `cached_tokens` and `written_tokens` (the cache read and
  written; `input_tokens` stays the whole input), `model` (the model the turn ran on, `Model.chosen`) and `step`
  (`planner`, `part`, `maker`, `critic`, `arranger`, `question`, from the turn's cue). All four are optional on the wire,
  so older journals still read. `goal.measured.seconds` is now the working time; `waited_seconds` is the time some
  agent of the goal waited on the person (a question, a consent, a diff to review, a merge conflict, Keep),
  overlapping waits counted once.
- **A budget stop is the budget's (D66).** An agent killed because its job ran out of tokens or seconds is journaled
  `budget_spent`, decided from the job's own ending, which teagent resolves before the agent's session returns; the
  halt's cause, woken later, came too late and read as `person_stopped`. The goal's `over_budget` ending reads the same
  record. The Classic IDE card says "the next turn would pass the 400k token budget" when the goal stopped below it
  (teagent holds a turn's estimate before it starts), and shows spent of budget.
- **Why the one-line test cost 354k (D66).** The planner's two turns and the coding agent's five each sent 45–55k
  input. That input held Claude Code's own system prompt, the person's CLAUDE.md and the listing of their ~80 skills,
  on top of teagent's prompt and the map; two of the agent's five turns went to looking for the `ocaml-design` skill
  that only the person's CLAUDE.md names, and two more to compile errors. The isolation above removes the first part
  and the skill hunt. Left: teagent holds `bytes / 2` tokens before a turn, so the stop comes a turn early, and the
  budget counts a cache read like fresh input; both are teagent's (`Server.Model.turn`), to raise with its author.
- **Widget requests that mention data go to the maker (D65).** The hints read "a widget that …", "my widget showing …"
  (and the Russian "виджет, который / чтобы …") at the start, or a widget noun followed by such a word with a making
  verb anywhere, as a widget whatever follows: paths, database words or code words. "fix the widget that shows the
  tests" stays unclear.
- **A goal that changed nothing leaves no branches (D65).** When a goal ends with nothing merged and not over budget
  (which a raised budget continues), its agents' worktrees and the goal's are removed with `git worktree remove` and
  `git branch -d`, which refuse a tree with changes or a branch with commits the checkout lacks.
- **Every effect of a widget goes through consent and the journal (D68).** `Widgets.Host.called` runs a widget's
  call of a tool that changes something only through `Consent.gated`: the person's yes (asked, or given before for
  always, per widget and per terminal command), then an `integration.called` event, then the call. The demo side no
  longer skips this: TeaIDE's own "demo" servers for the terminal, git and tests run on this machine. Reads run at
  once and are not journaled. The Keep question names each such tool the widget's source calls ("It acts outside
  TeaIDE through Terminal.runCommand (Run a shell command …). Each new call asks you first and goes into the
  journal.").
- **Step lines describe the work (D67).** A model reply that answers a compile error is a fix of the agent's own
  program: its first line no longer becomes an `agent.step`.
- **The trust dialog and `goal.launched` quote arguments (D71).** `Trust.shown` quotes an argument that is empty or
  holds a character the shell reads, so `--tools ''` keeps its value. A folder whose model command had such an
  argument is asked about once more, since what it shows changed.
- **Tests, no live model runs.** `test/pbt/model/pbt_claude.ml`: whatever model.json passes, the command line holds
  the isolating flags once each, nothing else but the model choice and the stream flags, and the two environment
  switches; the prefix is the same bytes and the same file on every turn of a conversation for the same map.
  `test/pbt/core/pbt_widget_calls.ml`: no widget call that changes something runs without the person's yes or without
  its journal entry before it, and a read runs at once. `pbt_plan` gains the data-widget phrasings;
  `test/agents` the worktree removal; `agent-pane.mjs` the card's new title.

## 2026-12-04 · Where the phone's words go, a game that answers its keys, an integration that fails, one line per file (D63, D69, D72, D73)

- **D63, where the words go.** `shell/src/Aim.elm` names what the person chose (`Fresh`, `Following goal`) and what it
  is on the board now (`FreshGoal`, `FollowUp { goal, text }`). The phone keeps the choice in its route: `#/new` is a
  new goal, `#/reply/<goal>` a follow-up, and Start a goal, New chat and Ask always go to `#/new`; nothing falls back
  to the last goal. The composer shows the choice in a Sends to select ("A new goal", "Follow up: …") and says
  "Replying to “…”"; every goal on the Goals page has a Follow up button. A follow-up to a goal no longer on the
  board starts a new goal. The workbench reads its aim through the same `Aim.next`.
  On the workbench, with no goal picked, the composer follows up the latest goal only while it is still going; a
  finished goal is followed up only when the person picks it, so a new ask never lands as an old goal's next turn
  (decided 2026-12-05).
- **D63, Keep on a change.** A follow-up that changes a kept widget asks "Keep the change?" (Keep, Discard); Discard
  puts the widget back as it was. It no longer changes it in place with only Rewind to undo it.
- **D69, a game is driven.** `Widget.keys [ ( "ArrowLeft", msg ), … ] body` binds keys while the focus is in the
  body; the shell draws it as a focusable group and sends the bound key's message, never while a field has the focus.
  The host's sighting carries `pressed`: a press on a copy of the live widget, its commands dropped, so the widget
  the person sees never gets it. After a build the maker drives the widget as the ask says, with no model: for an
  arrow game (2048, Snake, Tetris, …) every arrow must be bound and pressing them must change the tree; for another
  game some key or button must change it. When it does not, the model gets one more attempt with what is missing,
  and a widget that still does not respond ends with a must-fix `behaviour` finding (a check of its own, not one of
  the page critique's). The carbon-design skill's widget reference names `keys`.
- **D72, an integration that fails.** `shell/src/Outage.elm` reads the integrations summary the shell already
  watches. A widget whose sources include an integration that is off, needs secrets, needs a sign-in, failed or is
  restarting shows, above its drawing or instead of its skeleton, a notification in plain words and what to do: the
  secret fields (kept as the Integrations panel keeps them), a sign-in link, the retry and when it comes. It is drawn
  in `drawn`, so a card, a screen and a pack's page show it alike, and in the card that has no tree yet.
- **D73, one line per file.** Source control's file rows put the name first and the folder after it, muted. In the
  Source control dock the table is a flex row per file: badge, name, folder, actions at the end; the folder gives
  way first and is cut at its start, then the name; under 20rem of its own (a container query) the folder goes.
  Actions on hover were tried and dropped: shown over the name, they took the clicks meant for it.
- **Tests.** `test/e2e/aim.mjs` (fast-check on the compiled phone composer: a Start never becomes a follow-up, a
  follow-up goes only to the goal shown); `mobile.mjs` at 390 starts a second goal after the first ended and follows
  up the first from its Goals tile; `sessions.mjs` answers the new Keep; `pbt_maker` replays a 2048 without keys
  (must-fix `behaviour`) and one with `Widget.keys` (none); `integrations-reach.mjs` shows a widget on a failing
  server at 390, 768 and 1440 with the geometry probe; `plain-repo.mjs` measures the Source control dock at 240,
  320, 390 and 1440 px.
- **Left.** No Hide for a widget whose integration fails: the shell has no hidden-widgets setting yet. Embedded
  widgets do not show the outage notice of their own sources (their host's card does when it reads the same
  integration). The board primitive D69 also asked for (square cells, a fill per value) is not done.

## 2026-12-04 · teagent 5030523: withheld state, space and manifest ceilings, steered questions (R-T140 to R-T142)

- **teagent moves to `5030523`** (with Dartea `fe44646` inside it). It brings R-T140 (`93675cd`), R-T141 (`d3dfb80`),
  R-T142 (`d5fc918`), canvas values (`e5b49d8`) and R-T160 (`5030523`: `Llm.message` is `{ role; parts }`).
- **TeaIDE's private state is withheld from every program it runs (R-T140).** `Servers.granted` is the one OS agents,
  the maker, questions, the critic and the meter start from: the project with `.teaide` withheld except `rules`,
  `threads`, `workspace` and `brief.md`, which agents read or propose changes to. The settings files stay withheld:
  `agents.json` holds the allow-list and budget, `model.json` the model and its command line, `integrations.json` and
  `toolchain.json` what runs on this machine, so an agent that could read or propose them could widen its own
  autonomy. A layer folder under `.teaide` that a program is bound to is excepted for that program only. teagent
  compares after realpath and in lowercase; `pbt_withheld` tries read, grep, write and edit through links and random
  case.
- **Space and the manifest (R-T141).** A widget's program gets 32 MiB of text and lists, a layer's 16 MiB; both are
  `agents.json` tuning (`widget_space`, `layer_space`). Past it the program stops with `too_large`, shown in words on
  the widget and to the maker. Agents' and the maker's session programs have no space knob in teagent yet (R-T175);
  their steps and token budget still end them. A widget's manifest is its imports: `listen` feeds, the calls of each
  hosted device module it imports, each `api.<Name>` it imports. `Handler.ceiled` refuses anything else before the
  consent card is reached (`pbt_manifest`, OS-5). Packs' declared manifests (`teaide-pack.json`) are still to come.
- **Steered questions always reach the person (R-T142).** The untrusted calls are every integration that is not
  TeaIDE's own server (`Integration.Hub.untrusted`: `slack` and `api.Slack` for an integration named Slack, not
  `workspace`, `git`, `terminal`, `agents`, `design` and the rest), plus `fetch`. A changing call whose arguments came
  from their answers is `Steered`: `Agents.answering` frees only `Plain` questions, the allow-list and "Always" never
  free a steered one, and its answer is never remembered. The consent card drops Always and says which sources steer
  it. An agent's steered changing call to an integration may ask twice: once as teagent's question, once on the
  integration's own card; both say the same thing.
- **D68's leftover.** A widget's `integration.set` and `integration.connect` now go through `Consent.gated` and the
  journal like every other changing call.
- **Why `agent-pane.mjs` failed 6 of 40.** Two real faults and replay numbers teagent cannot honour. The turn that
  pushed a goal past its budget was never charged: the meter called `charged` only while the job was alive, and
  teagent ends the job inside the same settle. Now the meter charges when the model answers, before teagent settles,
  so `goal.ended` says 500,620 of 400,000, not 20,320. That turn's reply was also lost: the session is cancelled
  before the driver journals it, so a resume asked the model again. Now an agent's reply that comes back after its
  job ended is appended to its journal (`Wrote`), and the resume replays it. Last, the replay script's part turns
  (385k, 250k, 6k input) shrank; teagent holds the next turn at the last turn's counted input plus the new text, so
  the third turn could never fit. The script now says 480k then 140k, which fits teagent's estimate and still
  crosses 80 % of the raised 800k. `thinking.mjs` picks the planner before it reads the planner's closed thought,
  since the stopped part's thread now has a turn of its own.

## 2026-12-04 · teagent 74826b7: attaching to the core's jobs (K6), cache reads at a tenth, canvas shaders checked

- **teagent moves to `74826b7`** (with Dartea `1ace675` inside it, which merges Dartea main `ea66374`). It brings
  attaching to a running kernel (`b48c06c`), the measured turn estimate with cache reads charged a tenth (`ba253c6`)
  and canvas shaders checked by `Dartea.Glsl` (`74826b7`, R-T174). R-T160 (`Llm.message` as `{ role; parts }`) was
  already adopted at `5030523`. R-T175 (space for session programs) is not in it and stays open.
- **One root job for the core (K6).** `Job.child` refuses a child whose OS is wider than its parent's, so the root
  holds the widest OS the core's work narrows: the project with `.teaide` withheld, the hub's APIs and the `steer`
  end (`Agents.widest`). Goals, questions and the person's reviews are its children (`Servers.Core.child`), named
  for what they run. The hub's APIs grow when an integration comes up after the core started; the next job that
  uses one does not fit, so the core makes a new root with the APIs as they are then and serves it at the same
  socket. A job no root can hold (none today) runs as a root of its own, as before. The socket is
  `.teaide/kernel.sock`, already out of git by `.teaide/.gitignore`; a project path too long for a Unix socket gets
  `teaide-<md5>.sock` in the runtime folder. A goal whose job is killed from outside ends as stopped by the person.
- **Cache reads count a tenth against a budget.** teagent's model server now charges a token read from the
  provider's cache as a tenth, rounded up, as providers price it. What TeaIDE shows against a budget uses the same
  weight (`Servers.Meter.charged`): the goal's spent tokens and its `over_budget` ending, a question's tokens, the Bus
  `agents` rows' tokens (the agent pane's budget card) and the shell's goal gauge. `budget.tick` and `goal.measured`
  keep the raw counts (`cached_tokens` apart), and the pack's measured line says "N cached, a tenth of it charged".
  The estimate is now the bytes per token measured on the conversation's past turns plus 10 % (bytes/3 before the
  first reply), a warm prefix a tenth when the provider caches. A cache miss can pass the budget by the rest of the
  prefix; the job then ends `Spent` after that turn. `pbt_meter` said a job is never charged past its quota; it now
  says a turn passes the quota at most once and nothing is answered after it. The replay numbers in
  `demo/agents/taxonomy.json` hold: `agent-pane.mjs` passes 40/40 (the part's 480k turn ends the goal at 500,620).
- **A widget's canvas reaches the host (R-T174).** `Widget.drawing` puts a `Canvas.gl` or `Canvas.draw` in a view.
  `Widgets.Host.displayed` parses it with `Canvas.of_value` (meshes checked, shaders parsed, linked and matched
  against the meshes by Dartea) and sends `["Drawing", Canvas.to_json canvas]` on the display channel; a canvas that
  fails is a `misshaped` widget failure with the checker's report. The shell does not draw it yet (`docs/apps.md`).
- **Dartea main's backend in teagent.** `Array` (JsArray kernels), `Json` `keys` and `problem`, and the three-part
  `Sub.Listen` are the interpreter's own: TeaIDE builds no subscription by hand (the host reads them through
  `Live.listening`), so nothing broke. `Auto.parse` now reads an object's keys with `Json.Decode.keyValuePairs`
  instead of splitting its encoding on quotes (R-D11 in the interpreter).

## 2026-12-04 · The shell on Dartea ea66374: rare screens as chunks, and three more selections aimed

- **Pin.** `shell/dartea.pin` moves from 2ff3f13 to ea66374: af1c248 ("Split rare screens into chunks", `Html.Split`),
  b33447c (GLSL checks as a library) and ea66374 (the minifier writes `!0`, `!1` and `void 0`).
- **`Html.Split.view placeholder screen argument`.** Under elm it is `screen argument`. Dartea moves what only `screen`
  reaches into `main.<name>.js`, named after the globals `screen` names, and main.js loads it by `import()` the first
  time the node is drawn, drawing `placeholder` until then. So each split's `screen` is the module's view, applied
  only to constructors (`Threads.view Threads.Pane FromThreads`) or a lambda over a tuple
  (`\( context, placed, shown ) -> Palette.view context { … } shown`), and whatever comes from the model is in
  `argument`. The chunk is then named after the view alone, and two places that draw one view share one chunk
  (Projects in the built-in screens and in a pack's document; the threads in the header panel and in a pack's pane,
  which became one `Threads.view` with a `Frame`; the notification panel in both).
- **Split** (`main.<name>.js`): the palette (`Palette.view`), the notification panel and its "Notify me when" settings
  (`Notices.view`), the threads (`Threads.view`), the phones (`Devices.view`), Projects (`Hosts.view`), an Ask thread
  (`Conversation.view`), and on a phone its threads, notifications and device settings (`Mobile.threads`,
  `Mobile.alerts`, `Mobile.settings`).
- **Kept in main.js:** Stage, the Room, the composer, the workbench chrome, the first-run prompt and the start
  surface, the phone's inbox, item, change, goals and compose screens, the Code screen and the review room.
- **Not split, and why:**
  - the review queue and the file portal. af1c248 leaves out a constructor that only a chunk builds when its module's
    code stays in main.js: `Widget.Input` (the queue's GitHub token and note fields) and `Widget.Editor` (the portal)
    are defined nowhere, and the queue threw `a.Input is not a function` in `team.mjs`. They stay in main.js until
    Dartea emits such constructors; `split.mjs` checks every name a chunk takes from a module against what main.js
    and the chunk define, so the next such split fails there and not in a person's browser;
  - the setup and model wizards, invites, the Activity Monitor, the journal and timeline, the layout editor and the
    debugger: they are pack programs (`packs/classic-ide`) that teagent interprets and Dartea never compiles into
    main.js; the widget kinds they draw are shared with Stage;
  - the keyboard map and the budget raise: small modals written inline in `Main`, a few KB together.
- **Skeletons.** `Skeleton.elm` holds the blocks (lines a quarter to all of their column wide, a 40 px field under its
  label, rows of one line 32 px high, items of two lines) as Carbon skeleton shapes (`.cds--skeleton__text`,
  `.cds--skeleton__placeholder`); each module draws its own skeleton in the screen's real frame: the palette's layer or
  modal, the header panel with its heading, the modal with its label, Projects' page header and two columns, the
  phone's page header with its title. `split.mjs` holds every chunk back and measures each skeleton with the geometry
  probe: the pack's palette and notification panel at 1440; the built-in screens' centred palette, phones and Ask
  thread at 1440 and, kept open while the window narrows, at 390; their threads and notification panels and Projects
  at 1440 (a phone has its own screens for them); the phone's threads, notifications and device settings at 390. All
  pass.
- **Serving.** `shell/www/dune` and `shell/dune` declare every chunk (the build fails on a declared chunk Dartea did
  not write); the core's static server serves `.js` as `text/javascript`, chunks included; the service worker keeps
  the chunks at install with main.js, so a paired phone opens them offline. Each chunk starts with the licence header
  naming `dartea.LICENSE.txt`, which is written beside main.js; the core's static server has no `.txt` type, so the
  browser gets a 404 for that file, as before this change (`core/listener/listener.ml`, outside this change).
- **Sizes** (`shell/www`, bytes):

  | | main.js raw | main.js gzip -6 |
  | --- | --- | --- |
  | before: 2ff3f13 | 1,670,719 | 326,195 (318.5 KiB) |
  | ea66374, no split (the minifier's `!0`, `void 0`) | 1,660,221 | 325,380 |
  | after: ea66374 with the chunks | 1,585,161 | 310,070 (302.8 KiB) |

  | chunk | raw | gzip -6 |
  | --- | --- | --- |
  | main.Palette.view.js | 19,434 | 5,456 |
  | main.Hosts.view.js | 21,824 | 5,955 |
  | main.Conversation.view.js | 14,597 | 4,041 |
  | main.Threads.view.js | 11,658 | 3,701 |
  | main.Devices.view.js | 10,191 | 3,179 |
  | main.Notices.view.js | 7,089 | 2,560 |
  | main.Mobile.settings.js | 5,957 | 2,384 |
  | main.Mobile.threads.js | 3,935 | 1,854 |
  | main.Mobile.alerts.js | 3,209 | 1,525 |
  | all nine | 97,894 | 30,655 |

  The first screen loads 16 KB less gzipped (5 %). The split screens are small because what they share with the
  first screen (the palette's entries and update, the widgets, the decoders) stays in main.js. Each chunk's header
  names every module of main.js (804 bytes raw). Splitting the queue and the portal too took 37 KB raw more out
  of main.js.
- **Selections now aimed** (`$$aim` in `main.dartea.js` and its chunks):
  - the start prompt's completions: a `Completion` carries its absolute `index`, the rows are `group.rows` themselves
    and `config.completions.active == Just row.index` aims them, with no `{ at, row }` record made per draw;
  - the Hosts tree's hosts: `selectedHost == Just host.id`, a `Maybe String` taken from the selection, in place of
    `model.selected == selection` on the custom type. The host row still captures `model.selected` for its projects'
    and worktrees' selections, so a change of selection redraws every host row (a handful); the projects and worktrees
    are not aimed (their rows are a helper's result);
  - the rail: `leftShown == Just viewId` compares the item itself, and the row calls `handlers.arrange` in place of the
    local `arrange`;
  - as before: the mentions, the layout switcher and the palette (now in its chunk).
  - Left as they are: the tiles (not a list) and `List.member` multi-select (not supported).
- **Tests.** Full `dune build @default`; `node --check` on main.js, main.dartea.js and every chunk (and as modules);
  `split.mjs` 34/34 (no chunk on either first screen; the palette and the notification settings fetch their chunk
  once, show the skeleton, then the screen; every skeleton passes the probe; every name a chunk takes resolves);
  `workspace-words.mjs` 44/44, `team.mjs` 70/70, `mobile.mjs` 75/75; `palette.mjs` 21 passing and its known `@`
  symbols failure.

## 2026-12-04 · The shell draws a widget's canvas (R-T174, docs/apps.md step 2)

- **Where the GL code lives: a custom element, not `elm-explorations/webgl`.** Dartea compiles `elm-explorations/webgl`
  since b435d2f, but a compiled `WebGL.entity` takes its shaders as `[glsl| … |]` literals checked at compile time and
  its meshes as typed records. A widget's shaders are strings that arrive at run time, with attributes named by the
  widget, so the compiled API cannot take them. `<x-drawing>` (`shell/www/drawing.js`, plain JS beside `layer.js`, no
  build step) is fed the canvas as JSON and calls WebGL itself. It keeps its state across rearrangement because it sits
  inside the widget's view, which is already a surface of the layer: moving the view to another dock moves the surface
  and never recreates the element (`drawing.mjs` checks `===`, and that the shaders were compiled once).
- **Parsed at the edge.** `shell/src/Drawing.elm` decodes `["Drawing", Canvas.to_json canvas]` into a typed canvas
  (modes, uniform kinds with their counts, segments, shapes, the pointer path) and the element gets it re-encoded, so
  it draws only what the host checked. A canvas the shell cannot parse shows the widget's usual "does not decode" text.
- **Frames.** One shader program per pair of sources per context, keyed by a 53-bit digest of both sources (and the
  sources compared on a hit); meshes uploaded as `Float32Array` buffers when their JSON changes; a frame sets the
  uniforms and draws. `Time` is seconds since the element first drew; the element asks for animation frames only
  when its picture reads `Time`, its clock runs and an `IntersectionObserver` says it is on screen (a surface placed
  away stops). The context keeps its drawing buffer (`preserveDrawingBuffer`), so a still canvas can be read back
  and shot; it is premultiplied, with straight-alpha shaders blended as `SRC_ALPHA, ONE_MINUS_SRC_ALPHA`.
- **Size.** As wide as its slot, as tall as the canvas says; the backing store follows the box times
  `devicePixelRatio` (a `ResizeObserver`, and a `resolution` media query for the ratio), each side capped by
  `MAX_RENDERBUFFER_SIZE`, `MAX_VIEWPORT_DIMS` and 16384. WebGL stretches clip space over the box; Canvas 2D keeps one
  scale. The width a widget gives only sets its coordinates; it does not know its slot's width.
- **Limits match the host.** A side over 16384 is refused as `Canvas.of_value` refuses it; meshes over 4,194,304
  numbers (the stock 32 MiB of widget space at the interpreter's 8 bytes a number) are not drawn. The host already
  fails a larger view with `Too_large`, so this is a backstop, and a tuned `widget_space` does not reach the shell.
  Canvas 2D images come from `data:` URLs only, so a picture never reaches the network beside the widget's manifest.
- **Pointer.** A new command, `widget.pointer { widget; path; pointer = { press; x; y } }`, beside `widget.event`
  (whose argument is a text): the core gives `Canvas.pointer` to the handler at the path (`Widgets.Host.pointer`,
  sharing `Host.delivered` with `event`), with the same right (View) as a press. The shell sends a press, a release
  and the moves while pressed, at most one a frame, never a hover, so a canvas does not stream to the core.
- **Reduced motion.** Under `prefers-reduced-motion` the clock stands still at once and a Play button (32 px, top
  right, Carbon's ghost icon button) starts it; Pause stops it again.
- **Context loss.** `webglcontextlost` is prevented and noted; on `webglcontextrestored` the programs and buffers are
  made again and the frame redrawn (`drawing.mjs` loses and restores it with `WEBGL_lose_context`).
- **The showcase: Agents' work** (`packs/classic-ide/IdeWork.elm`, view `work`, a tab of the bottom panel in Code).
  One ribbon per agent, oldest on top, the last 12; Carbon 50s for the four states (blue working, magenta waiting for
  you as the shell's "Needs you" tag, green done, red broken), a gray track per lane; a working ribbon shimmers
  slowly and a waiting one breathes, both on `Time`; done and broken are a short cap where the state was seen. The
  rows say only when an agent last started something, so the widget keeps each agent's changes of state as it sees
  them and stamps them with the newest `since` it has; legend tags count the states, and a press on a ribbon names
  its agent with its tokens. Queued and quiet agents count as working, stopped ones as done.
- **`dartea.LICENSE.txt` is served**: the static server knows `.txt` as `text/plain; charset=utf-8` (it was a 404).
- **Tests.** `drawing-json.mjs` (300 random canvases of both kinds decode in the shell and re-encode equal, in
  Chrome through `test/e2e/drawing/Drawn.elm`); `drawing.mjs` 27/27 (the licence served; at 1440 the bottom panel's
  canvas has coloured pixels read back with `readPixels`, a backing store of its box times the ratio, the legend's
  counts and the geometry probe; a press names the agent; the shaders compiled once; the clock runs; moved to the
  right dock it is the same element, redrawn at its width with its shaders; a lost context restored; reduced motion
  stops the clock and Play and Pause work; at 390 the same widget as a card of the phone's Widgets page draws inside
  the screen and passes the probe). `team.mjs` 70/70, `workspace-words.mjs` 44/44; the pbt suites of core, team,
  layers, layout, self, display and rows pass. The Classic IDE's workbench forced to 390 (`arrangement=workbench`)
  runs past the screen with its docks at their widths; a 390 screen gets the phone's arrangement, so the check uses it.

## 2026-12-04 · The shell on Dartea 21f3faa: the review queue and the file portal as chunks

- **Pin.** `shell/dartea.pin` moves from ea66374 to 21f3faa ("Carry constructors into split chunks"). A constructor
  that only a chunk builds is now defined in the chunk, so `Widget.Input` and `Widget.Editor` no longer keep the queue
  and the portal in main.js. Built alone, 21f3faa leaves main.js byte for byte as ea66374 made it; only the threads'
  chunk grows by 147 bytes (the constructors it builds itself).
- **Split.** The review queue (`Queue.view`, a lambda over `( openReview, ( at, arguments ), board )`) and the file
  portal (`Portal.view` applied to its actions, the portal as the argument) are `Html.Split` chunks,
  `main.Queue.view.js` and `main.Portal.view.js`, declared in `shell/www/dune` and `shell/dune` and kept by the
  service worker at install (its cache is now `teaide-shell-5`). `Queue.roleName` and `Queue.standingText` stay in
  main.js, which uses them.
- **Skeletons.** The queue: its modal (`#queue-loading`, label "Review queue", heading "What waits for you", large)
  with two lines and six rows. The portal: its modal (`#portal-loading`, label "File", the file's path as heading,
  which main.js has) with a half line and eight lines. Both pass the geometry probe at 1440 and, kept open while the
  window narrows, at 390.
- **Sizes** (`shell/www`, bytes, on this commit's main):

  | | main.js raw | main.js gzip -6 |
  | --- | --- | --- |
  | before: ea66374 | 1,596,328 | 312,788 |
  | 21f3faa, no new split | 1,596,328 | 312,788 |
  | after: 21f3faa, the queue and the portal split | 1,559,112 | 304,696 (297.6 KiB) |

  | new chunk | raw | gzip -6 |
  | --- | --- | --- |
  | main.Queue.view.js | 35,755 | 8,884 |
  | main.Portal.view.js | 5,097 | 2,143 |

  The first screen loads 8 KB less gzipped (2.6 %); eleven chunks now.
- **`split.mjs` on Dartea's stand.** It stayed on "Starting classic-ide" there, on an old build too. That screen is
  what the shell shows while the core has not drawn the pack, and the sandbox reads the packs from `<build>/packs`
  (`test/sandbox/sandbox.ml`): a build folder without `packs/` reproduces it exactly, chunks held or not. So it is the
  harness, not the split. `split.mjs` now stops at once with exit 2 and a message when `<build>/packs/classic-ide` is
  missing. On a dune build folder it passes in full. Left: the shell says "The core is building the workspace pack"
  forever when the core has no such pack; the core never says so.
- **Tests.** `split.mjs` 44/44 on a fresh build (34 as before; then in the pack an agent of the sandbox stages work,
  the queue's skeleton at 1440 and 390, `main.Queue.view.js` fetched, the queue drawn; Space on a diff, the portal's
  skeleton at 1440 and 390, `main.Portal.view.js` fetched, the portal drawn; no page errors), its check that every
  name a chunk takes resolves passing for both new chunks. `node --check` on main.js and every chunk.

## 2026-12-04 · `sandbox.mjs` green again: a held goal says so, the suite's project is a repository

- **Seen on main** (dcd0de0, ea66374): in the pack the command line's goal, Space on a diff opening the portal, the
  portal read-only, then a timeout that ended the run in E; on the built-in screens the command line's goal and the
  widget's redraw. The ⌘S checks follow the portal: when no diff's file opened, the suite never reached them.
- **The goal (our bug, and a stale suite).** The suite's project was a bare folder with no model, and a goal is held
  until the folder is a repository with a commit and a model is set (`FirstRun.waiting`). The hold is said only on the
  start surface and on a phone; from the header's command line or the agent pane's composer Enter did nothing at all.
  Now a held goal sent from anywhere else says "Not sent yet: your words stay in the field until <reason>; then send
  them." (a toast on the built-in screens, the status bar's message in a pack). The suite now makes its project a
  repository with a commit and a replay `model.json`, as `split.mjs` does; the sandbox's own scripted agents still
  answer the goal. The widget's redraw needed that goal, so it passes with it.
- **The portal (stale suite).** The sandbox's diffs often add a file, and Space on such a diff opens the portal on "No
  such file" (the text is the diff's, offered by "Show the text from the diff"). The suite then pressed Esc, which
  closes the portal and not back to the queue, opened the queue again at its first item and pressed J once, so it
  tried the second item forever. It now steps past every item it tried, and reads E's result with a timeout.
- **Tests.** `sandbox.mjs` 32/32 in the pack and on the built-in screens; the held goal's words checked by hand in
  both on a bare folder.

## 2026-12-04 · Agents' work names its ribbons: `Widget.labelled`

- **The need.** The ribbons had colours and no words: a person who does not tell magenta from red, or who glances,
  could not tell whose ribbon is whose or what it does. Each ribbon now carries its agent's title and a state word
  (working, needs you, done, broken) at its left.
- **Why not text in the canvas.** A GL canvas draws no text, and a Canvas 2D label column would need fixed colours:
  the chart is shown in g100 (the bottom panel) and in g10 (the phone's Widgets card, `drawing-work-390.png`), and no
  one gray reads at label size on both. Words belong in the page's own type and theme tokens.
- **`Widget.labelled { pitch, rows } body`** (core `Widget.elm`, the shell's `Widget.elm`, `.w-labelled` in
  `shell.css`): a grid of two columns, the rows beside the body's top. Each row is `pitch` CSS pixels tall, the same
  unit `<x-drawing>` uses for a canvas's height, so row *i* and lane *i* share a middle at any width. A row is a label
  (primary text, ellipsised, the row's `title` holds label and note whole) and a note (secondary text) in a subgrid
  column of its own, both in label-01, as Carbon Charts set their axes. The rows' column is as wide as its longest row
  and at most half the frame, so at 1440 nothing is cut and at 390 a long title gives way before its note and before
  the ribbons. The host carries it as any other widget, the `Drawing` in its body parsed as before. It is generic: any
  chart in lanes (a timeline per runner, a Gantt of jobs) can use it.
- **The chart.** Rows from the lanes shown (the last 12, oldest on top); the legend's "Waiting for you" became "Needs
  you", the shell's own word for an agent that waits for the person; the line under the chart now says a press gives a
  ribbon's tokens, since the names are there.
- **Tests.** `drawing.mjs` 29/29: at 1440 and at 390 five rows, "Plan the export · done" on top, each row's middle
  within 1 px of its lane's, every row left of the canvas and inside the screen, every note whole; the geometry probe
  passes at both. `docs/design/drawing-work-1440.png` and `drawing-work-390.png` redrawn.

## 2026-12-04 · The Classic workbench at any width: one region at a time

- **The hole.** With `arrangement=workbench` a window under 770 px kept every dock at its least width: at 390 the right
  dock sat at 530..770, the header's actions and the status bar's facts ran off the right edge.
- **Why one region at a time, not a sheet.** The phone route already has its own arrangement (the inbox, sticky
  decisions); a narrow workbench is someone who asked for the IDE. VS Code's and JetBrains' narrow answers (a dock
  over the editor) keep two regions fighting for 390 px. A switcher keeps every region at the whole width, which is
  what the geometry probe asks of a pane, and it is the maximize the frame already had (`zoomed`), driven by a picked
  region instead of the layout's arrangement.
- **How.** `Chrome.Span = Wide | Narrow FramePane`, in the shell's model, from connect.js's `(max-width: 48.12rem)`
  (told on change as `span`). Under `Narrow` the frame zooms the region in front, sashes lose their least widths, and
  a `cds-content-switcher.wb-fronts` lists the regions shown. Showing a view brings its dock to front, opening a file
  brings the editor area, a rail item brings the left dock (or hides it when it is already in front). In a canvas
  layout the code pane shows only with the editor area in front. CSS trims the header and the status bar to what fits.
- **Tests.** `test/e2e/narrow.mjs` 80/80: at 320, 390, 768 and 1440 nothing runs past the screen and every view in
  front passes the geometry probe; at 320 and 390 each region comes to front alone at the frame's width, a rail item
  and an opened file bring theirs; the Agents and Diff canvases at 390.

## 2026-12-04 · Acceptance run 2's holes: what the journal carries, what a turn reads back, what a card says (D74 to D82)

- **A journal line is always readable.** The journal is the core's memory and the wire's source, so one bad event
  must never stop either. A line is valid UTF-8 (bad bytes become U+FFFD) and at most 8 MiB; a bigger event, and on
  open any line that is too big, not UTF-8, not JSON or not an event, is kept whole in
  `.teaide/log/set-aside/<seq>.line` and replaced by `log.set_aside` at its seq, so the seq invariant holds and
  nothing is lost. The listener sends `frame_unsendable` for a frame it cannot send whole instead of closing.
- **A diff is text a person can read.** Ignored files never reach a diff (teagent 5a4d4dd fixed the staging; TeaIDE
  keeps `Staging.trackable` as a second fence until the bump). A binary or a file over 256 KiB is `unshown`: bytes and
  a sha256 digest per side, never its content; a diff carries at most 2 MiB of text.
- **The anthropic provider caches the conversation.** The system is the stable prefix alone, the varying text leads the
  last message, and breakpoints sit on the first message and the last reply, so a turn reads its predecessor back.
  `claude -p` keeps the transcript on stdin: `stream-json` input runs a turn per user message and `--resume` needs
  session persistence, which isolation keeps off. `claude -p` gets an allow-listed environment only.
- **The maker's prefix shows a whole widget.** `Maker.skeleton` is compiled by a property, so the example cannot rot;
  a `Live.` name that does not exist is answered with Live's real interface.
- **Fix rounds end when the findings stand still**, and findings reach the person in words (`Critique.plain`).
- **A consent card says what the call can do.** `consent.asked` carries `reach`, decided in the core by
  `Consent.reach`: reads only for a terminal command on a short known list, parsed word by word with no shell
  metacharacter outside quotes, so a doubtful command is always a change. A widget whose call waits says "Waiting for
  your yes" on every surface it is drawn on.
- **Small truths.** The self-review shoots a widget alone (`alone=<name>`); the phone's goal card answers its open
  question; a swipe on a key area is an arrow key; the stop dialog names a branch only when there is one; the trust
  list shows `Claude.command`, the words every run uses.
- **D81 is teagent's.** macOS `diff` copies a piped input to `/tmp`, which the contained shell cannot write; the fix
  is a writable temporary folder in teagent's Seatbelt profile.

## 2026-12-04 · teagent 5a4d4dd: cache life, how far past the budget, space for sessions (R-T175), ignored output kept out

- **teagent moves to `5a4d4dd`** (Dartea `1ace675` inside it, unchanged): `64ef66c` (cache life, overshoot, program
  space) and `5a4d4dd` (git-ignored shell output is not kept).
- **A prompt is warm for five minutes, on every provider.** `Server.Model.served` takes `~cache_life ~clock`, and a
  known prefix counts a tenth only if the turn that used it was less than `cache_life` seconds ago. `Model.cache_life`
  is 300 for each provider: the `anthropic` provider marks its breakpoints `ephemeral` with no `ttl`, which is
  Anthropic's five-minute cache; `claude -p` runs with no settings of the person's (`--setting-sources ""`), so on
  Claude Code's default; a `command` or a replay that reports no cache read never warms a prompt. If a cache lives
  longer than that, the estimate only counts a prompt in full sooner, which holds more and never passes the budget.
  The clock is `Unix.gettimeofday`. A property in `pbt_meter` with a fake clock: within `cache_life` a known prompt
  is estimated a tenth (rounded up), at `cache_life` and after it at full price.
- **How far past the budget, said once and journaled.** teagent's `Job.ending` is `Spent { counted; over }`.
  `goal.ended`'s `over_budget` carries `over`: teagent's figure for how far the charge that ended the goal's job
  took it past the budget (it counts other agents' turns still in flight at what they held). `budget.tick` carries
  `over` on the one turn whose charge took the goal's spent tokens past the budget, by TeaIDE's count. Both are absent
  when nothing went past, and in older journals. The Bus goal row has `over` (0 otherwise), and the Classic IDE's
  card says "Stopped: the last turn went 100k past the 400k token budget" when the spent tokens reached the budget;
  below it the card still says the next turn would pass it. The shell's goal ending adds ", the last turn went N
  past it".
- **Agent sessions get space (R-T175).** A goal's and a question's OS get `Os.spaced` from the new tuning
  `agent_space` (64 MiB, at least 1 MiB), beside `widget_space` and `layer_space`; every agent's job and session is
  a child of the goal's, so the maker's session runs in it too. The core's root holds `max_int` space, the widest,
  so a tuning above 64 MiB still fits under it (`Os.within` refuses a child with more space than its parent). A
  program past it ends with `Too_large`, which the model reads as "main grew too large: it made more than N bytes of
  text and lists".
- **Build output that git ignores stays out (D74's teagent part).** The contained shell leaves out of a command's
  changes every untracked file the project's `.gitignore` covers and ends the output with "teagent: not kept,
  because git ignores them: …". An agent's step lines are the model's own words (the first line of its reply or the
  goal it aims at), never a command's output, so that line reaches the model and the agent's journal, and
  `agent.touched` no longer lists those files. `Staging.trackable` stays as a second fence. `test/agents` runs a
  build in a goal's worktree with TeaIDE's OS and checks that `build/` and `*.o` output never reaches the changes
  while the source edit does.
- **`pbt_streaming` states the real charge.** "A streaming command's turn is charged exactly the usage it reports"
  had failed since `74826b7`: a turn is charged its fresh input, written cache and output plus a tenth of its cache
  reads, rounded up, and `Meter.spent` keeps the raw counts apart.
- **Tests.** `@test/pbt/core`, `@test/agents`, `@test/kernel`, `@test/pbt/maker`, `@test/pbt/model`,
  `@test/pbt/streaming`, `@test/pbt/tuning`, `@test/pbt/rows`, `@test/pbt/sessions`; `agent-pane.mjs` 40/40 (the
  goal ends 100,620 past its 400k budget, journaled in `goal.ended` and in the part's last `budget.tick`) and
  `team.mjs` 70/70, on replay.

## 2026-12-04 · Apps step 1: `app.json` as a ceiling, `teaide new app`, `llms.txt` and five examples

`docs/apps.md` step 1 is built ("The manifest, `teaide new app` and `llms.txt`").

- **An app is a folder with `app.json`.** Parsed strictly at the boundary (`core/apps`), printed back equal. A folder
  without one stays a plain widget with its manifest derived from its imports, so nothing that runs today changes.
- **The ceiling is the meet of two sides.** What the imports need and what app.json grants, both. Declaring more than
  the imports use grants nothing; importing more than app.json grants fails the load and names the right to add. We
  chose failing over silently narrowing, because an app whose import does nothing would look broken for no reason.
- **Consent does not block the load.** The rights are offered as one card on the first scan; a known author (`teaide`
  or the owner) runs with them at once, an unknown author's app runs narrowed (reads only) until the person allows.
  Each changing call still asks on its own card, so allowing the rights never approves a change. The card has no
  Always: the rights are the app's standing, and a changed app.json asks again.
- **Last good only for apps.** A plain widget that stops building still breaks as before; an app keeps its running
  program and says why (`widget.kept`).
- **One source for the examples.** `examples/apps/` is compiled into the core (`Widgets.Examples`): `teaide new app`
  copies the example of the kind, `llms.txt` quotes it whole, and the test replays it, so the page cannot show an
  example that does not build.
- **No faked servers.** The server and filesystem examples answer `Scheme` from their own view. Routing a scheme to an
  interpreted program (R-T166) and mounting it in a namespace (R-T168) are listed as left, not stubbed.
- **Words without a model.** "new app called …", "make a new canvas app …", "новое приложение …" are read in
  `core/self` before the widget maker's words.
- **Tests.** `@test/pbt/apps` (round trip, the ceiling property, words, every example and every new app replayed),
  `@test/pbt/node`, `test/e2e/new-app.mjs` 7/7.

## 2026-12-04 · The evidence pack: a sample for an auditor, from the journal alone

`docs/evidence.md` describes it; the code is in `core/evidence`.

- **The journal is the only source.** One record per staged change. The ask, the agents and their models, the files
  with line counts from the real hunks, the checks, the consents, the rulings, the merge and the rollback are each
  read from journal events, and the events are cited by their position. The journal had two holes, so it now
  carries two more things:
  - `agent.ran`: an agent's shell command and its exit code;
  - `consent.answered.by`: who answered. It is optional, so old journals still read.
- **Independence is a value, not a flag.** `Independent.t` is private, and `of_ruling ~asker ~operators` is its only
  constructor. Operators are people who took or were handed the wheel, interjected, or set the session, before the
  merge. When the journal does not name the asker, independence is `Absent Asker_unknown` and is not guessed. Only
  each person's latest ruling before the merge counts, so a withdrawn approval does not.
- **Exceptions come first.** A merge without independent approval, an "Always", a steered call that was allowed,
  and tests not run or failing are listed in the summary, each linking to its change.
- **A chain over the raw lines, re-derived on verify.** The pack hashes the journal lines as written, not a
  re-serialisation, so formatting cannot hide an edit. To verify, the pack is rebuilt from the journal's prefix of
  the same length, with the same scope, filters and generated time. The comparison is record by record, so an
  omitted or added record fails as surely as an edited event. We considered signing the head; that waits for an
  organization key on the relay.
- **Rollback without a revert event.** "Used" means a later merged change whose hunks are exactly the inverse.
  Anything else counts as not used, and its `git revert <commit>` is offered.
- **No model, no queue changes.** The surfaces are the CLI (`teaide evidence export|verify`), two palette commands,
  words read in `core/evidence/asked.ml` before a goal starts, and an "Export evidence" ruling on the evidence card.
  A canvas layout has no status bar, so the shell's routine messages now float over its foot (`.wb-canvas-said`).
- **Left.** Pull requests landed on GitHub (their reviewers are GitHub accounts), who accepted a change
  (`diff.accepted` has no "by"), and a signature on the head.
- **Tests.**
  - `@test/pbt/evidence`, four properties:
    - an independent approval never comes from the asker or an operator, and is present exactly when an
      outsider's ruling in force approves;
    - export then verify passes, also from the HTML, and one changed byte in a cited line fails;
    - the exceptions are exactly the expected sets;
    - the words name the month in English and Russian.
  - `test/e2e/evidence.mjs` 16/16 on replay: the card, the words, the palette, the CLI, counts against the
    journal, a tampered journal and A4 print.

## 2026-12-04 · Acceptance run 3's holes: reject, honest counts, reads, reach, a dock's pick, forms (D83 to D91)

- **A change can be rejected.** `diff.reject` and `diff.rejected` sit beside return and accept. Reject needs no
  note. It ends the change: the agent's `approve` answers `Discard`, the agent stops as the person's stop, and its
  worktree is removed. It needs the Rule right, as Return does. The stop dialog says what stopping leaves:
  what was accepted stays on the branch; otherwise the branch goes, with the files of the staged diffs it drops. The
  queue's merge view folds unchanged lines (margin 2) and folds again when the next diff replaces its documents,
  because CodeMirror folds only when a state is made.
- **Counts are a line diff.** `Staging.counted` is a Myers diff of a hunk's two sides after the common prefix and
  suffix, with the work bounded for huge sides. The rows and the Review tab count with it and never with spans.
- **A quoted here-document can read.** `Consent.reach` reads a command whose first line ends in `<<'TAG'` or
  `<<"TAG"` and whose body ends at the tag's own line. sqlite3's query on stdin is held to the same rule as its
  arguments: only `.tables`, `.schema`, `.indexes` and `.databases` among dot commands, and no SQL that writes files,
  loads extensions or vacuums. Anything else still changes. A terminal call's card asks "Run a shell command?" and
  shows the command whole, wrapped inside the card.
- **Local data is in reach.** The maker reads local files and databases through `Terminal.runCommand` and never asks
  for an integration for them. Its `Needs:` example is one nothing here can reach, and the brief's choice ties local
  and database words to the terminal's command.
- **A passing check is the test.** The coding agent's brief makes the project's build or test command the test of
  its change. Only the program's finish makes a step line. TeaIDE cuts teagent's "not kept" note from a shell
  result's output until teagent reports it apart (R-T177).
- **The dock's newest pick wins.** A pick in a split part of a dock (`left/0`) is also kept as the dock's pick
  (`left`), and the dock's pick wins in the part that holds it. So the arranger, which knows docks, and the person,
  who picks in parts, both show what they picked last. A page's `?layout=` stays a default, not a pick, so a later
  page without it opens on the pack's first layout. The arranger therefore misses a layout that only the address
  shows.
- **A widget form behaves like a form.** Enter in a form's text input submits it. Sending the form sends what was typed, then empties
  the form's inputs (`Typing.cleared`).
- **A set-aside line is news, once.** It is a quiet notice with Open, acknowledged by a `set-aside` pick in the
  person's arrangement, so it is journaled and shown once per person and device form.
- **Small truths.** A widget page with no title, subtitle or actions draws no header. What a key area holds stays
  inside it. The trust list shows the model of each step, not the command's `--model`. A terminal whose server is
  still starting tries again for 20 s.
- **Tests.** `@test/pbt/rows` (counts), `@test/pbt/core` (here-documents), `@test/pbt/maker` and
  `@test/pbt/brief` (D84 replays) and `@test/pbt/trust`. E2E: `reject.mjs` (new), `widget-form.mjs` (new), `journal.mjs`,
  `maker.mjs` (the D85 card at 1440, 390 and 320), `workspace-words.mjs` (D89), `team.mjs`, `mobile.mjs` and
  `agent-pane.mjs`.

## 2026-12-04 · Apps step 2 on teagent 66be9d6: app servers, mounts, fetch to listed hosts, offline mounts

`docs/apps.md`, "Servers, mounts and the network", describes it.

- **The bump.** teagent 29c20ad, 4416e24, 09f4e0e and 66be9d6. `Scheme` is teagent's module now, so TeaIDE's
  `Scheme.elm` is gone and the name is reserved; the two examples use `Scheme.server { scheme, init, answer }` with a
  three-value `answer`. `Tools.error` gained `Unavailable` (each place that reports a tool error says it), the
  ceiling gained `Hosts`, and `Tools.fetch` takes the hosts.
- **One registry of mounts, below the agents.** `Servers.Mounts` lives in the core's root (`Servers.Core.mounts`),
  so the widget host mounts and the agents' OS reads the same table. A mount answers through the registry by name,
  so a server that restarts keeps its root, and the registry hears every answer, so `Unavailable` becomes the
  mount's offline state without the host polling. SSH machines join it next, with an answer that closes over the
  connection and no widget.
- **The mounted OS is built once.** teagent compares served roots by identity, and a goal's OS must hold its
  parent's roots. Rather than build `Os.serving` per goal, `Servers.Mounts.granted` keeps the mounted base per
  project and set of APIs until the mounts change. We asked teagent for a root built once (R-T179).
- **Server and filesystem differ only in the handle.** A `server` app's handle reads, a `filesystem` app's reads
  and writes; both answer the same protocol, and writes reach the app only through `Tools.commit` after the diff
  is accepted. An app is mounted only once its rights are granted; until then its mount is offline and says why.
- **`scheme` in app.json.** Required exactly when `kinds` holds `server` or `filesystem`, lowercase letters and
  digits, and checked against the program's own `scheme` when the server starts. `teaide new app` derives it from
  the name.
- **Fetch through the manifest.** `Device.Fetch` is plugged into every widget; importing `Fetch` needs `Hosts`
  from app.json, and the host answers fetch with the hosts of the same grant, so the ceiling and the device cannot
  disagree. Withheld apps hold no hosts.
- **Offline on the card, not a new surface.** `mount.offline`/`mount.online` events carry the widget whose card
  shows them; the agent's step line is written when a failed read, write, edit or grep falls under an offline
  mount. The protocol event has an optional widget so a machine mount can use it.
- **A bug the bump surfaced.** The scan's consent offer was an eager `Option.fold ~none:` argument, so every scan
  offered each app's rights again; with mount events growing the log this looped. It now offers only when no card
  was asked.
- **Tests.** `test/pbt/apps/pbt_mounts.ml` (writes never reach the server before approval, all after, none when
  returned), the fetch property in `pbt_apps.ml`, the examples' replays, and `test/e2e/apps-served.mjs` 10/10 on a
  recorded model.

## 2026-12-04 · Design pass: the Stage and the Room brought to the maintainer's mockups

The live session screens read dull beside `docs/design/mockups/`. One pass, look only (CSS and view code; no core
semantics), measured first and checked by a separate critic. Shots and numbers: `docs/design/pass-2026-12-04/`.

- **The moment comes first.** On the Stage the spotlit question, consent or live line sits right under the faces,
  above the turns, so it is in view on the first screen at every width (at 1440 its first button went from y 1144 to
  505). The first answer is primary, the rest tertiary, all 48 px.
- **Agents' hues are saturated.** Cyan 30, teal 40, blue 50 and purple 40 on g100, 60–70s on g10 (`--w-cool-*`, as people's `--w-warm-*`), not
  the pale 20s of `$tag-color-*`, which read as one wash. Every face sits in a thin ring; the face the moment belongs
  to is ringed in its colour.
- **Type with hierarchy.** The goal's title is light `heading-06` (42/50) on a wide canvas, `heading-04` light on a
  phone; the person's words in a turn are light `heading-03`. A turn's agents have a 40 px head in the text colour.
  They are not boxed on `$layer-01` as in the mockup: rows hang one inset past the column with their faces on its
  edge (§4), and a box would break that edge.
- **The Room's bar is cells** from 64 rem (40 px face, name over what it does, hairlines between), under the title a
  status line (tag, branch, tokens). Evidence rows are denser (8 px), the card's head carries Carbon's `security`
  shield, Open the record and Approve and sign touch at 48 px with Export as a quiet line above them. Line numbers
  never break; a wrapped line of code continues past its sign.
- **Ghost actions on the canvas are text, not link-blue.** The 390 px header fits (it ran 23 px past the window).
- **Tests.** `team.mjs` checks the Room at 320, 390, 768, 1024 and 1440; `agent-pane.mjs` checks the header and the
  agent pane at the same widths; `mobile.mjs` adds 320.

## 2026-12-04 · SSH machines as part of the OS

`docs/collaboration.md`, "Machines", describes it.

- **A machine is a kind, not a panel.** `machine` joins the self map's kinds with `teaide:machine/<alias>`; the local
  one is `local`. Its card lives in the Projects panel, which already lists hosts, so no new surface was added.
- **The core proposes, the model never reads ssh's files.** `Machines.Known` reads `~/.ssh/config` and
  `~/.ssh/known_hosts` and nothing else under `~/.ssh`, keeps a value only when it is a plain name, user or port,
  and answers aliases and host names. A property test writes secrets into every place a config can hold them and
  checks none comes out.
- **Consent on the existing card.** `machine.connect` asks as an integration call (`machine`/`connect` with host,
  folder and what agents may do), so the consent card, the phone and the journal needed nothing new. The words path
  and an agent's own call share one flow (`Agents.reached`): ask where, ask consent, connect, and on an unknown host
  key ask once more before accept-new. A changed key is never offered.
- **The remote daemon serves the files.** A new control request, `files { folder; asked }`, carries one Scheme
  request to the remote daemon over the link the daemon already holds, and `core/node/files.ml` answers it there. A
  Search scans near the files, so a grep is one round trip. The local daemon refuses `files` for a host whose link is
  not up, which the mount reads as `Unavailable`.
- **One registry.** A machine is one more `Servers.Mounts` entry with no widget; the existing `mount.online`/
  `mount.offline` events and the agent's step line cover it. The core asks the daemon every two seconds how each link
  stands instead of adding a push channel from the daemon.
- **A handle name is lowerCamelCase.** teagent uses one name for the handle and the path, so `build-box` mounts as
  `/buildBox` until R-T182.
- **The palette ranks by kind of match first.** `shell/src/Ranking.elm`: a whole word, then a word's start, then a
  substring, then scattered letters, then recency and score within a kind. `>ssh` now puts "Connect to a machine over
  SSH" before `slack_search_messages`.
- **Out of scope.** Running commands on the machine (a Shell object later), a machine in `app.json`'s rights, an
  atomic commit of several files (R-T180), a search that says it was cut (R-T181).
- **Tests.** `test/pbt/machines` (no secrets out, the ssh config's reading, the palette's order), the machine words
  in `test/pbt/self`, and `test/e2e/machines.mjs` on `fixtures/fake-ssh.mjs` with a scratch HOME.

## 2026-12-04 · The code index: symbols from the language servers, kept on disk (Code index steps 1 and 2)

- **Through the `lsp` integration, not a server of our own.** A new tool, `lsp_file_symbols`, reads up to 100 files at
  once with `textDocument/documentSymbol` and closes again a file it opened (`Lsp_session.forget`), so an editor's
  buffers are untouched. It reads a language only when its server runs or is installed (never through npx, which
  would download); the core checks the same with `lsp_status` first, so a project with no server asks nothing.
  `workspace/symbol` was left: ocamllsp answers it from `.cmt` files, which need a build, and typescript answers
  nothing to an empty query.
- **Ranked by a lexical count.** The index keeps every file's words (identifiers, at most 2 000 a file), so a name's
  references are a table lookup. `textDocument/references` per symbol would be thousands of round trips and, on
  ocamllsp, needs the project's index built.
- **In the map.** A served file shows its top-level symbols, most used first, with the outline's signature when it
  has one, else the server's detail or its kind; a lexical file stays as before. A file's most used definition adds
  to its rank. The header says the source ("symbols from ocamllsp, lexical for the rest"). The order is total, so the
  same index draws the same bytes and the prompt cache holds.
- **On disk, keyed by content.** `PROJECT/.teaide/index/tree.json` (format 1) lists each file's path, hash
  (MD5 of its extension and text), size, time, when it was read and the server, with a root hash over paths and
  hashes; `objects/<ab>/<hash>[.<server>].json` holds what that text gives (outline, symbols, words). Writing adds
  missing objects, swaps the tree in by rename, and drops objects no file names. A restart stats every file, re-reads
  only those whose size or time changed (or are within a second of when they were read), and asks the servers only
  about hashes without symbols. A worktree's index is grafted from the project's, so an agent's map reuses the
  project's symbols for every file it did not change. `.teaide/` is git-ignored and hidden from agents.
- **Kept current by polling, not a watcher.** There is no file watcher in the core; every 20 s the core refreshes
  the project's index (a stat per file and `git ls-files`), asks for new symbols, and writes when the root hash or
  the number of served files changed. Sessions refresh their own before drawing the map.
- **Bounded.** 20 000 files (the first by path), 1 MB, 2 000 words and 1 000 symbols a file. Past 20 000 files the
  rest are not indexed: the map counts and shows only the indexed, `Code.symbol` misses them, `Code.search`'s text
  search still reads them. Here a file costs about 5 KB on disk (9.1 MB for TeaIDE's 1 705 files).
- **Agents.** `Code.symbol { name }` answers definitions from the index (kind, file, line, detail, the server or
  "lexical", references) without reading files, inside the agent's worktree and never from a hidden mount.
  `Code.search` marks a line as a definition when the index says so too, and orders files by symbol relevance (defines
  the name, then a symbol has it in its name, then uses it) after definitions. The brief names both.
- **Words.** "where is X defined", "find the definition of X", "go to definition of X", "найди определение X", "где
  определён X" read as `Defining` in the self map; the arranger opens `teaide:file/<path>#L<line>` (the shell opens a
  `#L` file ref at the line; `Ref.of_uri` drops the part), asks between two to four, and says when there is none. No
  model.
- **Measured** (ocamllsp on test54): TeaIDE, 1 705 files, 660 served: cold 11.5 s, warm start 0.23 s with nothing
  asked, 9.1 MB; sqlgg at 625bec7, 560 files, 126 served: cold 2.0 s, warm 0.03 s, 0.9 MB. The 2 500-token map is about
  10 000 bytes either way.
- **Tests.** `test/pbt/code`: the on-disk index round-trips, after a restart the changed file and only it is asked
  about, the same tree draws the same map byte for byte, symbols never come from ignored files or `.teaide`;
  `test/pbt/self`: the words with no model; `test/index` with ocamllsp on a small dune project (skips when no switch
  has ocamllsp), which also measures a folder given on its command line.

## 2026-12-04 · The maintainer's run: widgets wait for integrations, an opam switch offered once, picking from the question card

- **A widget waits, it does not fail (D92).** A widget imports an integration's module, and that integration may
  still be connecting. The host now asks the hub how the integration stands before building the widget
  (`Hub.absent`). Connecting means `widget.waiting` once, drawn as "Waiting for <integration> to connect", and the
  widget builds on the scan after the integration connects. Only an integration that is off or has failed gives a
  `widget.failed` (`integration_off`, `integration_failed`), so a toast always means a real failure.
- **TeaIDE offers a switch as TeaIDE (D93).** The offer is a consent card with a new asker, `teaide`, and a new call,
  `toolchain_switch`, so the phone, the journal and the evidence record handle it with no new surface. The card is
  asked once per project and call: the journal is the memory, and a denial is never asked again. Allowing it writes
  `.teaide/toolchain.json` through `Trust.rewrite`, so the folder's trust stays. Then the core adopts the switch and
  restarts the code integrations by name.
- **The choice is a pure function with a property.** `Switches.Switch.chosen` picks only a switch that has the
  server and whose OCaml every bound in the project's files admits. It prefers the switch `_build/log` shows, then
  the one holding most of the project's libraries, then the newest OCaml. A constraint with `|` is skipped rather
  than guessed. Integrations get advice through `Hub.noted` (notes on a card), not a new event.
- **Other languages, the cheap part only.** Language servers are also looked for in the project's
  `node_modules/.bin`, `.venv/bin` and `venv/bin`. Offering a Node or Python version the way switches are offered is
  left.
- **A question can lead elsewhere.** `decision.asked` has an optional `elsewhere`. `machine_form { choice }` means that
  picking that choice also opens the connect form, with its host field focused. A phone gets a `#/machines` screen
  for it. The core still treats "another…" as the person naming the machine themselves, so the agent's reply is
  unchanged.
- **Trust saves on a fresh HOME.** `Trust.grant` now makes `~/.config/teaide` with its parents. Before, a HOME with
  no `~/.config` could not save trust.
- **agent-first.mjs at 1024: the check and the look were each half wrong.** The picked agent's band hangs one inset
  past the column with its face on the column's edge. That is §4's rule for rows, but the probe counted only text
  and icons as a row's content, never a face, so it flagged the band. It now counts a painted mark too. The thread's
  thought lines had their rule 16 px left of the thread's steps and replies. They now sit on the thread's text
  edge. At 1440 the column with the chats' rail clipped both findings from view.
  The OCaml journey names a switch with ocamllsp in its `toolchain.json`, or skips with the reason. A waiting change
  turns the Stage into the Room, whose composer draws a beat later, so the test waits for it.
- **remote.mjs** was red before the SSH work. Two earlier changes broke it: the plan format became a typed json block
  (05a941a, 2026-11-27), and the remote test core then lacked trust (8f316e2, 2026-11-28). Both are fixed in the
  fixture and the test.

## 2026-12-05 · The self map's steps 4 and 5: a slice for the model, a `ui` handle for agents, three more kinds

- **Three more kinds.** `terminal` (polled from `terminal.pty_list` every two seconds; a terminal remembers the folder
  it started in, `/pty/new?cwd=`), `thread` (an Ask conversation, from `question.asked`) and `budget`
  (`teaide:budget/today` and one per goal). Spend counts as the meter does: input less cached, a tenth of cached,
  output. "покажи бюджет" opens the budget setting and says the figures in the reply, so a phone reads them too.
- **`can` and `where` are fields, not guesses.** `can` joins the verbs from where an entry lives, its program's `Msg`
  constructors (read from the Elm source when the widget host loads it) and the commands whose `takes` is it; `where`
  is a place and `Open of string | Closed`, open for whoever has it open. The presented object's menu shows them
  through `ui.entry`, the same answer an agent gets.
- **The slice is lexical and bounded, not embedded.** A score from shared words, stems (a small Russian/English
  glossary: тест/test, индекс/index, бюджет/budget …) and the kind word picks at most 2,048 bytes; it is sorted by
  kind and ref afterwards so the same map gives the same bytes and the prompt cache holds. Embeddings would cost a
  model call and lose byte stability for no gain at this size.
- **The model names, the core acts.** The answer is a ref and a verb, read strictly; the ops are built by
  `Summoning.acting`, the same function words use, so the model cannot ask for anything words could not. A refusal
  or `{"none"}` hands the words to the arranger unchanged, so nothing that worked before stops working. It is the
  arranger's step model (Haiku by default) at low effort.
- **The `ui` server is a hosted integration for now.** teagent's served roots answer `Scheme.request` with no caller,
  so a `/ui` directory cannot be narrowed per process (R-T183). The core hosts `ui` like `code`, and the agent's
  handler intercepts the call and narrows the map: the layer's `agents` kinds, no files mounted hidden, no presence.
  `ui.open` asks the consent card unless the person's autonomy frees `ui/open`, and lands as `goal.arranged` with Undo.
- **workspace-words.mjs failed at random, and the cause was in the core.** `Machines.Known` reaped `git remote -v`
  with a bare `Unix.waitpid`, and its `exception Unix_error` case could not catch what the binding above it raised:
  a SIGCHLD from another child (a terminal, an integration) during the wait broke the arranger's run with EINTR. It
  retries on EINTR now, and an error reads no remotes. The suite's `say` also takes the first arrangement after its
  words rather than the last one journaled, and fills the field whole before Enter; three runs in a row pass.
- **Tests.** `test/pbt/self`: the slice is bounded and byte-stable; a model answer naming a ref outside the slice is
  refused; an agent's handle never shows a hidden kind; the terminal, thread, budget and "what is open" words; the
  Sentry answer's ops. `test/e2e/workspace-words.mjs` replays the Sentry phrase through the slice turn and the new
  words with no model.

## 2026-12-05 · The IDE Store: signed packages, consent on install and on growth, signed catalogs from settings

- **A store is files, not a service.** It is a folder (or an https address) holding packages and an `index.json`. The
  index is signed and hash-chained like the evidence pack. A Git repository can host one today, and our cloud later,
  with the same format. Stores come from the setting `store.sources`, in the person's layer and the organization's.
  An organization's lock on that key pins its stores and blocks every other one, so no new policy concept was needed.
- **Packages are deterministic.** A `.teaapp` is a canonical ustar file (sorted, mode 0644/0755, uid/gid/mtime 0),
  and reading refuses any other form. The same folder gives the same bytes, so a hash names a version, and
  `examples/store` is checked to be fresh in `@runtest`.
- **The verdict is a type, not a bool.** `Verified of author | Unknown_author of author | Unsigned | Mismatch of …`.
  A key is vouched for by the stores the person reads, or by `<config>/apps/authors.json` (`teaide app keygen` binds
  the owner's key). A Mismatch is never installed.
- **Install is one consent card, `app_install`.** It is a new consent call, so the queue, the phone, the evidence
  record and the journal handle it with no new surface. Its key includes the version and the rights, so allowing
  one install never allows another. An update whose rights grow gets the card again, listing only the new rights. An
  update whose rights stay or narrow needs no card and keeps the grant. The grant is written to `install.json`, and
  the widget host reads it, so an allowed install never gets the older `app_rights` card as well.
- **Agents only propose.** The `store` integration's `install` and `update` are `Reads` tools whose effect is
  to put the card in the person's queue. An agent can find and propose an app, but only the person installs it.
  `remove` is a changing tool and is asked like one.
- **Storage is a handle.** Each app gets `<config>/apps/<name>/data`, bound as `/data` only into its own job's
  handle. A filesystem app's files are mirrored there before the write is answered, and replayed into its server at
  start. Paths are parsed, links are not followed, and a quota refuses rather than truncates.
- **No hand-rolled crypto, no new dependency.** ed25519 comes from mirage-crypto-ec and sha256 from digestif, both
  already used by the push service. The signing key lives in the Keychain on macOS or in a 0600 file, and nothing
  prints it.
- **The 2D canvas drew every fill black.** `drawing.js` read colours as `{red, green, blue, alpha}`, but the wire has
  sent `[r, g, b, a]` since the canvas module moved to teagent. Snake's board showed it. The colour now reads either
  form.
- **No public store yet.** `docs/store.md` says how one would be hosted (a Git repository of packages and a signed
  index, later our cloud). Creating it waits for the maintainer.


## 2026-12-05 · Live tiles, the palette, the header and toasts: one grid, one gutter, and D97 at its source

- **D97 was a definition jump, not the file list.** The TypeScript server (started through npx) answers a definition
  with its own `lib.dom.d.ts` in `~/.npm/_npx/…`. `Toolchain.holds` held absolute paths only inside the opam switch,
  so `file.open` replied `path_outside`; the shell toasted it red, the tab stayed in the saved arrangement (so every
  reload toasted again), and the active path became the palette's first recent entry and the Explorer tile's latest
  file. `holds` now also holds real paths under the npm cache's `_npx` folder (`npm_config_cache`, else
  `$HOME/.npm`), so library sources open read-only. A symlink out of the cache is resolved first and refused.
  Property: `test/pbt/libraries` (random rooted and relative paths, `..`, links; held exactly when the real path is
  under `_npx`; the workspace list never yields an absolute or `..` path).
- **Only what the person can act on toasts.** `path_outside`, `file_missing`, `file_binary` and `file_too_large` are
  cautions: said once in the status line, and inline in the tab, which already said it. Errors that stay lose their
  title ("Error" said nothing the icon did not); decisions are inline actionable notifications, 84 px instead of 122.
- **The palette opens where the field is.** CSS anchor positioning puts its 32 px field over the header's, left edge
  on left edge, as wide as the field and 30 rem at least, with two `position-try` fallbacks (right edge on the
  field's right edge, then the window less 16 px). It is `position: fixed` so the anchor in the header can be reached
  from the layer outside it. Rows put the name first in the UI face and the folder after it in dimmed mono, cut in
  the middle by two flex spans (the head shrinks 1000 times faster than the last segment), matched letters in 600.
  The palette and the Explorer tile drop any absolute, `~` or `..` path, so nothing outside the project is listed.
- **One grid on Start.** Groups are six cells wide and one empty cell apart, so every tile edge is on the same column
  lines; the count of groups per row comes from container queries on the screen (cells of 4 rem at least) and from
  the number of groups (`--st-count`), and the cell then grows to fill, capped at 7.5 rem, centred past that. The
  gutter is 8 px (`spacing-03`) everywhere; it was 4 px inside a group and 48 px between groups, and the right third
  of a 1440 window was empty.
- **Faces say one live thing.** The branch: name, files changed, where it stands against its upstream (the pack
  decodes `upstream` into `Untracked | Tracking | Gone` instead of zeros); the terminal: its last command and whether
  it is done or running with its last output line, from the same `lastLines` (no shell integration yet); tests: the
  last run's failed and passed counts from `tests_runs`; problems: counts and the first error's place
  (`Code.tally` returns it); the Explorer: the last file open (it repeated the branch's "No changes"); Search: the last
  query. "Find anything" left the default Code group: the field in the header is that.
- **The header is three regions.** Start's bar is a grid `minmax(max-content, 1fr) minmax(0, 32rem)
  minmax(max-content, 1fr)`, so the field is centred on the window at 1440 and 1920; "Start" is 600 weight.
- **Tests.** `test/e2e/tiles.mjs` measures the grid, the gutter, group titles on the grid's edge, the fill or the
  centring, one column on a phone, no wrapped tile line and no native tooltips at 320, 390, 768, 1024, 1440 and 1920;
  the palette on the field; its hints on one line; and D97 replayed through `editor-open` with a temporary HOME
  (no red toast, the library open, no outside path in the palette). `workspace-tiles.mjs` reads the 8 px gutter,
  names a tile by its face rather than a tooltip, and takes "Working tree clean" as the branch's live line.
- **A drag hit-tests the grid under the pointer first.** With groups in rows, a group's one-pitch tolerance reached
  into the group below; `start.js` now prefers a grid that contains the pointer and falls back to the tolerance.
- **Critique.** Two blind rounds (crop pairs in both orders, a pixel diff, a binary checklist); see
  `docs/design/tiles-2026-12-05/README.md` for the numbers and what each round confirmed.

## 2026-12-05 · teagent 1630702 vendored: one root per mount, notes, whole commits, cut searches, `/build-box`, `/ui` per caller

- **One root per mount, in every OS (R-T179).** `Servers.Mounts` builds a mount's root once, when it is mounted, with
  `Tools.served`, and `granted` puts that root into each OS with `Os.rooting`. The cache of mounted OSes per project
  and set of APIs is gone, and so is the case it existed for: a goal whose person skipped an API is a child of the
  core's root again, visible to `teagent --attach`. A re-mount with the same access and handle keeps the root and
  swaps only what answers it; a new access or handle builds a new root. An app's `/data` stays a directory root bound
  in that app's own OS: teagent compares directory roots by folder, so there is nothing to share.
- **The core keeps `/ui` (R-T183).** `Mounts.kept` mounts a read-only root no app or machine can replace (an app or a
  machine asking for `ui`, `steer` or `layer` is mounted offline with why). `Self.Directory.served` answers it: a
  folder per kind, a file per entry by its id, holding the entry's JSON, so `ls /ui/file` and `cat /ui/budget/today`
  work as R-T183 describes. The answer narrows per caller: `Named "person"` is the core's root (the person's own, what
  `teagent --attach` reaches) and sees the whole map; `Named <agent id>` sees the kinds the person's layer allows
  agents, no file that agent's OS mounts hidden and no presence (`Agents.for_agent`, looked up in `t.callers` while
  the agent runs); an unnamed caller is narrowed as an agent of the plain project OS. Each agent's OS is named with
  `Os.calling (Named <agent id>)`; a widget's `schemes.*` call is `Named "widget <name>"`.
- **Both narrowings stay, sharing one function.** The served root covers reading files under `/ui`. `ui.list`,
  `ui.resolve`, `ui.entry` and `ui.open` are integration calls, not file reads, and `open` needs the consent card, so
  the agent's handler still narrows them, with the same `for_agent`.
- **Notes are not in `out` (R-T177, R-T181).** TeaIDE's cut of teagent's "not kept" line is gone; `out` is what the
  command printed. Each call's `Tools.note`s become step lines (`Tools.noted`: "Not kept, because git ignores them:
  …", "The search of … stopped before the end …") and one `agent.noted` event with typed notes (`dotted`, `ignored`,
  `cut`). The evidence record derives `notes` from those events of the change's agents since its last staging, and
  writes the field only when there is one, so packs made before still verify: the schema stays `teaide.evidence/1`,
  which allows added fields.
- **The remote daemon commits whole (R-T180) and says when a search was cut (R-T181).** `Commit` writes each file to
  `<file>.teaide-commit`, then renames each into place with the old file kept as `<file>.teaide-was`; any failure
  renames the old files back, removes the new ones, the temporaries and any folder it made, and answers `Refused`.
  A removal of a missing file is nothing to do, so a commit resent after a reconnect lands the same. Search answers
  `Cut { found; why }` at 20,000 files or 2,000 matches, or when it skipped a file over 1 MiB that the glob names.
  A filesystem app answers `Commit` through its storage: read each file, write in order, put back on a refusal.
- **A machine keeps its name (R-T182).** It mounts as `/<alias>` as typed; an alias that is not a root name (leading
  digit, `@`, or one of the core's names) is `/machine-<alias>`. The handle is the lowerCamelCase name it had, and
  `machines.list` and `machine.connect` answer it beside the mount, so an agent knows to write `grepIn buildBox`.
- **Tests.** `test/pbt/node/pbt_remote_files.ml`: a commit through a served root over the remote daemon's JSON lands
  whole or not at all when a folder sits where a file goes or the link drops after any number of requests (it fails
  when the daemon answers `Unsupported` and teagent writes file by file). `test/pbt/core/pbt_notes.ml`: a replayed
  goal whose planner greps a mount that answers `Cut` and whose part builds into a git-ignored folder gets both step
  lines and both notes, with no not-kept line in any journal; `/ui` read by an agent never lists a kind its layer
  hides, and read by the person lists every kind. `test/e2e/machines.mjs` adds a fast-check property over the fake
  ssh link: a commit sent to the daemon while the link is cut at a random moment leaves the files all new or all old.
  `test/agents` checks that `out` has no note and the notes say it.

## 2026-12-05 · The visual reboot's frames: a Carbon rulebook, `Ui`, and law 0's ratchet

Decided 2026-12-05: other work paused for a full visual reboot, with no component outside Carbon's set. This step builds the guardrails, not the screens; the mock-ups come next.

- **The rulebook (`docs/design/carbon/`).** Carbon's site (read through llms.txt's `.md` pages), the web-components
  and IBM Products Storybooks, Carbon for AI, the shipped `@carbon/web-components` 2.66 and the vendored carbon-builder
  references, distilled into 444 numbered rules (308 checkable, 136 review), each with its source and, when a script
  can decide it, a Check line. `surfaces.md` maps every surface to its Carbon or IBM Products pattern and the example
  its mock-up copies (Settings a side panel, the bell the notifications panel, the review queue a wide tearsheet, first
  run an interstitial screen, Invite the dialog pattern with a form); `widgets.md` maps each `Widget` constructor to one
  component or pattern. Where the site and the shipped components disagree (default sizes, native titles), the files
  say both and pick one.
- **IBM Products is already in Carbon's web components.** 2.66 ships `cds-side-panel`, `cds-tearsheet`, the composable
  `cds-page-header`, `cds-notification-panel`, `cds-guide-banner`, `cds-interstitial-screen`, `cds-resizer-*` and
  more, so the IBM Products patterns need no second package; React-only ones (WebTerminal, the create flows, …) are
  composed from Carbon parts as `ibm-products.md` says. Deprecated pieces (the old PageHeader, Datagrid, Toolbar) are
  never used.
- **`Ui` in Elm (`shell/src/Ui.elm`, `shell/src/Ui/*.elm`).** Carbon's CSS grid classes, Stack classes and layer
  classes (what Carbon's React components render, all in our kit), not `cds-grid`/`cds-stack`: plain markup needs no
  script and the classes are verified in the kit. Nesting is typed: a `Grid` holds `Column`s, a `Column` holds
  `Block`s or a subgrid, a `Block` is a Stack, a Layer or a component; spans are variants per breakpoint (`SmHidden`..`Lg16`
  never exceed 4, 8, 16 columns), a gap is a `Step` of the spacing scale, and each component's `Size` holds only the
  sizes Carbon gives it (line tabs `sm`/`md`, contained tabs up to `lg`, the content switcher's `md` being no attribute).
  `Ui` takes no attributes from callers, builds one class string per element (Dartea keeps only the last `class`,
  R-D102) and passes titles as properties (several Carbon tags turn a `title` attribute into a native tooltip).
  `Ui.embed` is the one door for an IDE surface Carbon lacks and for views not yet moved. The kit gains the tags `Ui`
  uses and Carbon's ui-shell content styles.
- **Law 0's ratchet (`shell/law0`).** Counted per file in `@runtest`: classes that are not `cds--`, style attributes,
  raw `Html.div`/`Html.span` in `shell/src`, and lines of `shell/www/*.css`; only `shell/law0/allowed` (the `Ui`
  modules, later the widget renderer's pattern functions) is exempt. Baseline: own-class 1182, style 23, div 557,
  span 335, css 1737. A rise fails; a fall fails too until the baseline is lowered with `main.exe write`, which refuses
  to write a rise, so the counts only fall and every fall shows in a diff. Per file, so moving a class from one view to
  another is caught.
- **Tests.** `test/ui` compiles `UiCheck.elm` (every primitive) with Dartea and runs it in node through Dartea's own
  runtime over a small DOM, comparing each section's outline with Carbon's markup. `shell/law0/test_law0.ml` (qcheck):
  counts of generated views match their pieces, never inside comments or strings; a baseline holds against itself,
  one more own class rises, one fewer is stale; a written baseline reads back; an allowed function is skipped.
- **DESIGN.md.** §14's laws cite their rules and the rulebook wins over this page. §4 separates heights (Carbon's
  component sizes, set explicitly) from spacing. §7 defers to Carbon where it differs: the header is the 48 px UI shell
  with 48 px actions, toasts sit top right, the review queue becomes a tearsheet, Live tiles' 8 px gutter becomes the
  condensed mode. Law 12's 200 ms cap becomes Carbon's productive durations (up to 240 ms).
- **The maker.** `skills/carbon-design` gains ten compact widget rules with their ids, and the maker's prompt names
  them, so a first draft aims at one Carbon pattern per part.

## 2026-12-05 · Reboot step 1: the UI shell chrome and the Classic IDE's Code layout on Carbon

The first screen of the visual reboot, against `docs/design/reboot-2026-12-05/s1-code.html` and its siblings.

- **One `cds-header` for every layout (`Ui.Shell.header`).** The menu button, the product name, the header nav (the
  project and branch menus, the Agents and Diff modes as nav items with Diff's count in its label, the layout menu),
  then 48 px global actions with Carbon's tooltips: Search, the canvas layouts' code and panel toggles, the review
  queue, Invite (its header panel holds the people), Notifications, the user, the switcher (the workspace presets).
  The old header's command-centre field, mode switcher, people strip and preset menu button go; Live tiles keeps its
  start bar and the Tiling WM stays headless until their own steps.
- **The rail is `cds-side-nav` in rail mode.** Carbon's side nav has no dot, so a view that needs the person says so
  in its label; below md the rail goes and the header's menu button opens the side nav.
- **The regions stand in Carbon's resizer (`Ui.Ide.window`).** The frame's `x-split` gives way to nested
  `cds-resizer-grid`s (C-X-RESIZER-1): each dock a `cds-resizer-panel` beside the rest, a `cds-resizer-handle` between
  them (1 px, `$border-interactive` on hover, focus and drag; a keyboard separator with the arrow keys, Shift for large
  steps, a double click for the pack's width). Dragging the dock widths is a capability, not frame decoration: letting
  go commits the dock's px width once, per layout, under the split "frame" as before, bounded by the dock's least and
  most and at most half the split. During a pointer drag Carbon's own ratios lay the grid out; at rest the shell's kept
  widths do (`--ui-ide-start`, `--ui-ide-end`), so a clamped or reset width never leaves Carbon's ratio behind. The
  grid is keyed by its regions, so a dock folding in or out builds fresh handles (Carbon's handle finds its panels
  once, when connected). Docks are `cds--layer-two` Layers with a background, the editor area on `$background`. Below
  md the regions are the 2x Grid's full-width columns, one at a time. Views stay surfaces of the layer over `x-slot`
  boxes, so a view keeps its state as it moves.
- **Stacks and tabs.** A stack's bar is a `cds-contained-list` (`on-page`, `sm`) with its actions in the action slot,
  or contained `sm` tabs. Editor tabs are contained `sm` too, over a breadcrumb bar (a contained list in a `cds-layer`
  with the breadcrumb in its label slot and Split right as its action).
- **Notifications are `cds-notification-panel`.** New notices under "New", the rest under "Earlier", each a
  `cds-notification` of its kind's type; "Mark all read", "Do not disturb" (mutes every kind), the footer's "Open the
  review queue" and settings (a modal with the OS-notification permission and the per-kind choices). The panel closes
  itself on any click outside, so the bell's own click is told apart and the panel kept.
- **md is the header's narrow breakpoint; the window keeps 770 px.** Under 42 rem the header is down to five
  actions. The window shows one region at a time behind a 48 px low-contrast content switcher under 770 px (48.12 rem),
  where the rail, the docks and the editor no longer fit at their least widths: at 768 side by side squeezed the right
  dock and the editor below their content (the surface sweep rose on the agent pane, the question card, the review
  screen and a widget in a tab).
- **The agent pane is not redrawn yet.** Its composition (status indicator, budget progress bar, avatars, the question
  as an actionable notification, steps as a vertical progress indicator, the reply text area with Send and Stop goal)
  lives in `Widget`'s shared constructors and the composer; it is the next step. Agent spotlights and turns carry
  the AI label now (C-AI-GEN-1).
- Law 0 fell: own-class 1182 → 1128, div 557 → 541, span 335 → 322, css 1737 → 1666, style 23.
- **The status line and the Live tiles start bar name their items in Carbon tooltips** (`Ui.Content.tooltip`, a
  `cds-tooltip` whose content describes the trigger through `aria-describedby`), never a native `title` (C-COMP-4).
- **The widget host builds the workspace packs first.** It builds widgets one after another, and a widget whose start
  calls an integration that wants consent (the demo's AwsAlarms) waits there until the person answers; everything
  after it waited too, the workspace pack included, so the demo stayed at "building the workspace pack". The packs now
  come before the project's widgets; the widgets after a waiting one still wait for the answer.

## 2026-12-05 · The visual reboot, step 2: every widget constructor draws its Carbon pattern through `Ui`

- **The renderer.** `shell/src/Widget.elm` draws each constructor through `Ui`, by docs/design/carbon/widgets.md:
  `Table` and `KeyedTable` are one Carbon data table (`Ui.DataTable`: keyed rows, paged by ten with Carbon's
  pagination, `xs` rows in a dock and `sm` on a page, cells on one line, so a row is always a Carbon height and a table
  that cannot fit scrolls sideways inside its own box); `StructuredList` and `ContainedList` are Carbon's lists;
  `Grid` and `columns` are a nested 2x subgrid that follows its host's width (a container query, `ui-grid`); `Text`
  past six lines is a line and an accordion holding a code snippet; `Label`, `Heading`, `Stat` are Carbon type tokens;
  `Gauge` is the progress bar, `Status` and `Indicator` the icon indicator, `Tag` the tag, `Notification` the inline
  notification, `Tooltip` the definition tooltip, `Skeleton` a heading and a paragraph skeleton, `InlineLoading`,
  `Code` the code snippet, `Tile` and `Card` the tile, `EmptyState` Carbon Labs' empty state (a dense one with no
  picture), `Secret` the password input, `IconButton` and `Act` Carbon's buttons with explicit sizes; a button in a
  table cell is ghost (tertiary for an accent), never a column of links. The agent and collaboration constructors
  and the IDE surfaces keep their own drawing (widgets.md's rule for patterns Carbon lacks). No widget sets a native
  `title`; tables and lists no longer run past their column (widgets set no outer spacing, the host's inset holds).
- **New in the library, the old API unchanged.** `Widget.dataTable` (title, description, toolbar), `Widget.choiceTable`
  (radio rows; the pick goes under a host key like `Action.Choose`, so each person who looks sees their own),
  `Widget.tableSearch` (the toolbar's search, which filters the rows itself; `x-paged` counts only what it keeps) and
  `Widget.helpedSelect` (a select with helper text). The kit checks a selected radio row (Carbon 2.66 does not), keeps
  an empty state's title a property (Carbon Labs reflects it into a native tooltip) and its picture on the theme, and
  widens the toolbar search over Carbon's 150 ms; a row drawn after its table turned radio on takes the table's radio
  (Carbon tells only the rows it had). `cds-table` is a block, so it is the container its narrow rules ask about; a button
  in a cell gives its last pixel to the row's rule, so a row with a button keeps its Carbon height; an empty state that
  holds its title as the native attribute (drawn before its definition) gives it to the property.
- **Widget states.** Building is an inline loading line naming the widget over a skeleton; waiting for an
  integration is an empty state ("Waiting for Slack") with Turn on, which opens Integrations on that integration;
  a widget that does not build or stops is the block actionable notification with Open its file, the compiler report
  under it. The time bound on building and D99's "file is gone" come with D99's clock and messages (branch
  `worktree-agent-a8c703f6e9dba94e4`, not merged); the empty state takes D100's actions and its Hide link as they are.
- **Integrations.** One page: the integrations in a radio data table (a category filter above it replaces the row of 23
  tabs; the toolbar's inline dropdown would put the label beside its field, C-P-FORM-1), the picked integration's
  standing, mode as a select with what it means, "How it connects" as a structured list (the command it runs behind a
  definition tooltip on the program's name), and its tools in a data table with search and a ghost Make widget per row,
  each part in its own column of a subgrid as in the mock-up. A `DataTable`'s words and code stay on one line: a cell
  too narrow for them cuts them with Carbon's truncated text and its tooltip (the older `Table` keeps plain text). The category filter narrows the table and the detail together: a pick outside the filter falls back to
  the first integration shown. Under 30rem of its own width a table here is one 32 px line per row (D61 kept, on
  Carbon's rows): the first cell takes what is left; the tools drop what each does, and under 20rem their access too
  while an integration's state shows its icon.
  Opening an integration's tile picks it (`IdeIntegrations/integration`), so a full-screen tile titled Figma shows Figma.
- **Gallery.** Cards on `Ui` (a nested grid, a tile, its tags as Carbon tags) and the AI label on a widget an agent made
  (the board keeps `WidgetMade`'s widget and goal); the phone's Widgets page draws the same gallery.

## 2026-12-05 · Widget truth (D99, D100): a config folder's own widgets, and states that say where a widget is

- **The root cause.** The project's journal is shared, but a personal widget lives in the config folder that made it.
  A live run with a scratch config on the maintainer's sqlgg journaled `widget.made` and `widget.installed` for widgets
  whose files were in that scratch config, so the maintainer's Widgets list showed them green and their tabs as an
  endless skeleton.
- **Config identity.** Each config folder holds a stable id in `<config>/config-id`, written once (a draft file linked
  into place, so two cores starting together keep one id; a folder that cannot be written gets one from its real
  path). `widget.made` in the person's place and `widget.installed` of a widget from the config folder (its
  `widgets/` and its installed apps) carry `config` and `path`; `widget.made` also keeps the widget's `source`.
- **Where a widget stands** (`Widgets.Standing`) is computed by each core and never journaled, since it differs per
  config: a widget this core hosts is here; else an entry that names another config is "made in another config", one
  of this config is "file is gone", and an old entry with no config is gone only when its file was the project's,
  else another config's. `widget.dropped` (Drop, Remove, Hide) names the config that dropped it and hides it only
  there, until it is made again; a discarded new widget is dropped for everyone. The core's `widgets` source carries
  the standing; the Widgets list and Live tiles read it through `Bus.Built` (`Waiting`, `Gone`, `Elsewhere`), and the
  shell watches the same source to draw a widget's tab.
- **What the person sees.** A widget of another config: "Made in another config: <path>", with Copy here (from the
  journal's source or the other folder's file) and Drop. A gone file: "File is gone: <path>", with Restore when the
  journal kept the source, and Remove. Building is the inline loading line over a skeleton for 20 s, then "<name> did
  not arrive" with Remove. Waiting is the empty state "Waiting for Slack" with Turn on and a Hide link; Slack off says
  so at once, and after 20 s the state says why it is not connecting (a secret, a sign-in, a failure, a server that
  keeps ending). Turn on switches an integration that is off through `integration.use` (owner only), and otherwise
  opens Integrations on it. A widget failed with `integration_off` waits rather than failing, in the list and its tab.
- **Not taken from the paused branch.** Its `widget.gone` event journaled one config's view into the shared journal;
  standing replaces it. Its D96 work stays there.
- **widget-asks.** Game2048 failed since D69: the maker drives a 2048 with the arrow keys, and the replay's widget bound
  none, so the maker asked again and the one-turn script ran out. The fixture's game now binds the arrows.
- **The maker and the canvas.** The brief's primitives include `Canvas` (`draw`, `gl`, `onPointer`, its shapes), and
  the prompt says in one line that a game, an animation or a free drawing can use `Widget.drawing` with a `Canvas`.
  The design check flags a block repeated word for word (`repeated`: three copies a must-fix, two with content a
  should-fix), as when a widget drew "Field" three times.

## 2026-12-05 · The design gate's wave A: rules made structural in `Ui`, Carbon's own checkers as ratchets

The geometry sweep found the same faults on many surfaces: native titles, unsized components, spacing off the scale,
motion off Carbon's durations, toasts in three places, agent output without an AI label. Fixing each surface would let
the next one bring them back, so each rule is now held where views are built.

- **Native titles (C-COMP-4).** Law 0 counts a `title` metric in every module, `Ui` included: `attribute "title"`,
  `Html.Attributes.title`, an import that exposes it, and `property "title"` outside `Ui`. It stands at zero. A hint is
  Carbon's tooltip (`Ui.Content.tooltip`), a notification's title goes in its `title` slot
  (`Ui.Notification.title`), and an empty state's title is a property (`Ui.Products.emptyTitle`) that `kit.js` keeps
  from reflecting, now on the tearsheet header too. A shortcut is `aria-keyshortcuts`, not a tooltip.
- **Sizes (C-COMP-1).** Law 0's `unsized` metric counts a Carbon component that takes a size (the list
  `carbon-rules.mjs` checks) written with no `size` attribute; it stands at zero.
- **One toast host (C-P-NOTIF-4).** `Ui.Notification.toasts` is the only toast host, `#notices` at the top right, 64 px
  down and 16 px in. Every toast goes through it: a message (`toast`), a set-aside log line, a decision, a consent, an
  access request (`actionableToast`, keyed by what it is about). The workbench's anchored bottom-right host and the start
  screen's own are gone. A toast covers what is under it, as Carbon's do; the sweep puts the decisions away ("Not now")
  before it opens a launcher tile there.
- **AI labels (C-AI-GEN-1).** `Ui.Content.Maker` (`Made` or `AgentMade words`) and `Ui.Content.madeBy` draw the only
  `cds-ai-label`s: the question card, a turn, the review page's evidence and each of its files (a `Review.Sheet` has a
  maker: a person's changes are `Made`, an agent's diff, a pull and a brought branch are agent-made), the queue's
  question and pull, an agent's decision toast. The widget library gains `Widget.agentCallout`, a callout that relays an
  agent's words; the Classic IDE's agent pane uses it for a question, a consent, a change to review and a conflict.
- **One primary (C-BUTTON-1).** A ruling's buttons read `Lead`: the oldest open question, else the oldest open diff,
  consent, conflict or pull, else a goal's own call; a review page leads with its own item. Only the lead's call is
  primary.
- **Motion (C-MOTION-2).** The theme emits Carbon's six durations and six easings from `@carbon/motion` as custom
  properties, and the sheets use only those. A hold is a delay: the status line's message stays 8 s and fades in
  110 ms; a live tile's frames take turns every 5 s through `start.js` (`data-flip`), sliding in 240 ms, where a 10 s
  keyframe loop used to run.
- **Spacing and targets.** Carbon's checkbox keeps 6 px under itself (a lone one now keeps none, a group's stand 4 px
  apart); the agent's faces and the start screen's groups stand on spacing steps (the groups 48 px apart, the cells
  sized from that); the session settings button is blockified to its 32 px; the store's back link is a 24 px target
  with its focus ring inside; a face's status badge icon is 16 px. The probe no longer files Carbon's own data table
  padding (7 px over and 6 px under a sm or md row's cells, the row less its 1 px rule) under C-SPACE-1: that was a
  mismeasure of Carbon's component, not a spacing the shell chose.
- **Carbon's own checkers.** `test/e2e/carbon-tokens.mjs` runs `stylelint-plugin-carbon-tokens` (MIT, its recommended
  preset, Carbon custom properties accepted) over `shell/www/*.css`, against `carbon-tokens.baseline`. The sweep
  injects IBM's Equal Access engine (`accessibility-checker-engine`, Apache-2.0; not `accessibility-checker`, which
  brings puppeteer and a chromedriver) into every page and checks each surface's root with the `IBM_Accessibility`
  ruleset, against `accessibility.baseline`. Both may only fall. A potential violation (one a person must confirm,
  and which a panel's timing moves between runs) is not ratcheted; `SURFACES_JSON` writes it with every finding.
- **The sweep measures a resting, repeatable screen.** Transitions and finite animations under way, in the document
  and in every shadow root, are taken to their end before a surface is measured and again before the accessibility
  check (a notification panel caught in its entrance read as 1.6:1 text); live tiles are read in reduced motion, so
  each holds its first frame and the counts do not depend on the clock; a failure names the element that took the
  click.
- **Toasts at the top right cover what is under them.** A waiting decision's actionable toast stays until it is
  answered or put away, and at the top right it stands over the right dock's tab bar and over a diff peek's close.
  The sweep and the e2e tests put the toasts away (Not now: the decision stays in the review queue) before they reach
  under them, as a person does; where the stack should yield to the right dock is left to the mock-ups.
- **Start's groups stand 48 px apart** (`spacing-09`) instead of one empty cell (a cell plus a gutter, off Carbon's
  spacing scale, C-SPACE-1); the cells are sized from the gap, so the groups still fill the width (104 px cells at
  1440) and `tiles.mjs` checks the 48 px.
- **The numbers.** The Carbon sweep went from 372 findings to 66 (C-COMP-4 77, C-SPACE-1 95, C-AI-GEN-1 40,
  C-P-NOTIF-4 28, C-COMP-1 24, C-MOTION-2 12, C-ICON-1 8, C-COMP-9 8, C-SPACE-8 4, C-COLOR-11 4, C-BUTTON-1 4, all to
  0); what is left is C-GRID-21, C-GRID-11, C-GRID-10 and C-P-OVERFLOW-3, for the surfaces being rebuilt.
  `carbon-tokens.baseline` holds 196 findings (type 100, layer 67, layout 16, theme 13); `accessibility.baseline`
  holds 308 violations over 133 screens, most inside Carbon's own shadow DOM (an actionable notification's links, a
  table's rows, a content switcher's buttons); 2818 potential violations are listed, not counted.
- **The centre split.** The editors over the bottom panel are Carbon's resizer on the y axis (`Ui.Ide.stacked`, slots
  `top`, `handle-vertical`, `bottom`), as the docks are on x; the region put away keeps its place, not drawn. Its height
  is kept as before (`Resized "center"`). Other inner splits and the tiled centre keep `x-split`.
- **D105.** `team.mjs` clicked the queue's filter while the queue held no GitHub item yet: the strip shows only then,
  and the external pull requests land up to a minute after the start. It now waits for the switcher item itself,
  reopening the queue if it closed.

## 2026-12-05 · D109: a clock for widgets, a follow-up that never replaces a kept widget, a question that is an Ask

The maintainer typed three asks into an old SQLite goal (before 4c44302). The particles widget was named `ShopParticles`
from that goal's words and never built (`import Time`); the triangle rewrote `ShopTables.elm` in place; "which widget
was made last" became a third tab of it.

- **A clock.** Widgets are interpreted and have no `Time`, `Browser.Events` or `Process` kernel. `Widget.every ms msg
  body` and `Widget.onFrame msg body` (`core/widgets/lib/Widget.elm`) wrap a body in a `Ticks` node, bounded below at
  33 ms. The shell draws it as `<x-ticker>` (`shell/www/ticker.js`): animation frames, only while the element is on
  screen and the page visible, stopped once it leaves the document; each tick is a `widget.event` on the path to
  `onTick`. The core holds a tick back while no compositor shows the widget (`Display.shown`), within 33 ms of the last
  one, or while the one before is still being taken (`Widgets.Clock`, in `Widgets.Host.event`), so a page cannot make a
  widget burn the machine. Chosen over a subscription because widget subscriptions are teagent's (`Live.listen` only);
  R-T188 asks teagent for `Live.every` and `Canvas.onFrame` with the elapsed time. The brief's primitives name the clock
  in one line, the carbon-design widget reference and `docs/apps.md` say it.
- **A missing kernel in words.** `Maker.Kernel.missing` reads a build report that names `Time`, `Browser`, `Process` or
  `Random`; the retry tells the model what does that work in a widget, and a widget that still does not build ends
  "Particles did not build after 3 attempts: it uses Time, which widgets do not have", or with the report's first line.
- **New or change, from the words.** `Widgets.Aim.read` decides with no model: words that ask for a widget ("make a
  widget that…", "сделай виджет…", "another widget") make a new one; a kept widget is changed only when the words name
  it, point at it ("make it prettier", "его": the chat's widget, else the open one), or ask a change while the person
  has it open (the self map's `where` and focus). An open widget the words do not settle goes to one model turn (cue
  `resolution: …`, "change" or "new"); anything else makes a new widget. A fresh goal that names a kept widget changes
  it too. The decision is journaled as `widget.aimed` (`aim`, `by` words or model, `reason`) and is the maker's first
  step on a follow-up. A change still ends with "Keep the change?" (D63).
- **A name from the ask.** A new widget's brief is the person's ask alone, never the old goal's opening (the root of
  `ShopParticles`). The maker tells the model the names already kept, and a module that takes one is renamed from the
  ask (`Widgets.Layer.Name.derived`: its first words that say what it shows, Russian spelt in Latin letters), so a new
  widget never writes over a kept file.
- **A question is an Ask.** `Sessions.Words.read` gives `Question` for a question in English or Russian (a question
  word first, an auxiliary with a question mark, "… ли", "tell me", "explain"), never for a request put as one ("can you",
  "можешь", "how about"). To a goal that is not running, `Agents.send` answers `Questioned`; the roster starts an Ask
  thread with the goal as context and answers its id, and the shell opens the thread. A summon still wins, and a running
  goal still gets the words.
- **The maker's role.** `agent.spawned` carries `role` (`widget_maker`), the Bus `agents` rows carry it as "Widget
  maker", and the shell's board keeps it; the goal's title stays the ask. Drawing it in the pane is D108's.
- **Tests.** `test/pbt/core/pbt_clock.ml` (an interval never under 33 ms; ticks let in only while shown, 33 ms apart,
  one at a time; `Widget.every` and `Widget.onFrame` drawn with their bounded interval), `pbt_aim.ml` (an ask that
  names, points at and opens nothing never changes a widget; a named one is changed; an ask for a widget is new; the
  maintainer's three asks; a derived name is valid, free and holds no word only earlier turns had), `pbt_questions.ml`
  (questions in both languages, requests that stay work, a question to an ended widget or project chat starts no turn).
  `test/e2e/widget-follow.mjs` on the replay provider: ShopTables kept; the particles ask in its chat makes `Particles`
  with a brief free of the SQLite goal, which moves in the shell while shown and stands still while hidden; a triangle
  answered as `module ShopTables` lands in a file named from the ask and ShopTables stays byte for byte; the question
  starts an Ask thread and the goal gets no turn.
- **Left.** A question typed as a new goal (not a follow-up) still starts a goal. Words the question reader cannot
  settle stay a follow-up: there is no model fallback for questions yet. A frame's message carries no time (R-T188).
  Under `prefers-reduced-motion` a widget's ticker still runs.

## 2026-12-05 · A person's own click runs as them; a card that is needed waits at the control (D103)

- **The cause.** In the Classic IDE the maintainer picked a branch in Source control and the row showed a bare spinner,
  "Switch to klean2", for minutes: the built-in widget `IdeSourceControl` asked consent for `git_checkout`, and the
  card waited in the bell and a toast saying "An agent…", far from the click.
- **Who answers for a widget's call** (`Consent.answerer`). A changing call runs as the person, with no card, when all
  three hold: the widget is `Shipped`, a person's own input set it going, and that person may run changing tools
  directly. Otherwise the card stays. `Shipped` means a pack TeaIDE was started with (`--packs`; never the project's
  own `packs/` folder), so Source control's branch switch runs at once. The person's config folder (`Made`) asks like
  the project's folders, store apps (`Store.Installed`) and apps by anyone else (`Foreign`): the widget maker saves
  the widgets an LLM wrote there, and a widget's terminal call is `/bin/sh -c` with the person's full rights
  (`integrations/terminal.ml`), so a `Made` widget and one click must never run a shell string or delete a file
  unasked. No changing call is bounded enough to name as safe for `Made` today, so `Made` gets a card for every
  changing call; skipping it for typed, bounded changes waits on D111 (widget commands run Contained, plus typed
  commands). A person who may run changing tools holds the Steer right, as `tool.call` needs
  (docs/security/threat-model.md); a guest's click asks. A call steered by text from outside (a `fetch` or untrusted
  integration answer reached it) asks every time, as before. Agents keep their cards: they never reach this path.
- **How the core knows a call answers a person's event.** No token from the shell: the core already knows. The shell
  sends `widget.event` and `widget.pointer` only from a real input event (a click, a key, a form submit, typing), on
  the person's authenticated socket, which names them (`by`). The host runs that event's update, and every command it
  returns (and the commands their results return, up to the 64-step bound), with the audience `Person { by; control;
  reply }`, `control` being the path of the control in the widget's tree. `init`, a source the widget listens to and
  a timer run with `Nobody`, and so does an `onTick` the shell relays as a `widget.event` (D109's clock lets it in):
  a tick comes over the person's socket but is no input of theirs. A token the shell attached would add nothing the socket does not already prove, and an
  untrusted widget could not forge either.
- **The journal.** A call that runs as the person is `integration.called { asker: widget, by: person }`: the person
  is the actor, the widget the place. A card's call journals `by` as null after the answer, as before. Undo is
  unchanged: it never came from consent (a discard still goes to `.teaide/trash`).
- **The rights ceiling stands.** `app.json` and `Manifest.ceiled` decide what a widget may call before consent is
  asked at all; D103 changes who answers, never what is allowed.
- **The card names the real asker.** `consent.asked` carries `said`, made once in the core (`Consent`): "Source
  control wants to switch the branch to klean2", "Widget Flip wants…" when a widget has no title, "Agent Tidy the
  report wants…"; git's own calls have words (switch, create, delete a branch, commit, stage, push…), others say
  "call slack.send". A widget's title is its screen's title or the label its root column starts with. It also carries
  `control`, the path of the control that asked (null when no input did).
- **Where the card shows.** Inside the widget's own region, right after the item of the innermost column that holds
  the control (above the whole widget when no input asked): the Carbon callout, warning edge, "Waiting for your OK",
  the words, Allow and Deny (`Ui.Callout`). The bell, the push notification and the toast stay as pointers, titled
  with the same words.
- **No bare spinner.** `Widget.calling "Switch to klean2"` is a call in flight; the shell adds what it waits for, from
  the journal: "Waiting for your OK" while the widget's card is open, else "Waiting for git" (the integration of its
  last journaled call), and after 10 s why and how long ("git has not answered for 12 s", `x-overdue`). Source
  control, the Explorer and the Debugger draw their pending actions with it.
- **Tests.** A PBT drives `Host.called` over provenance, cause (a steerer's click, a guest's click, a timer, an
  agent), steering, answer and call (a branch switch, `terminal.run_command`, `files.delete_path`): only a `Shipped`
  widget, a steerer's click and a plain call run at once, journaled with the person; no `Made` widget's execution or
  deletion ever runs as the person; every other case asks once, with the real asker's words and the control's path,
  and runs only after the yes. `test/e2e/widget-consent.mjs`: a branch switch in Source control runs at once with no card; a project
  widget's call shows the callout under its button, the pending line and the toast say the same, and Allow runs it.
  `surfaces.mjs` measures the pending consent at the control.

## 2026-12-06 · Home is the default workspace, and the OS layer is drawn through Ui
Decided 2026-12-06: the home screen pack (`packs/home`, docs/home.md) is what a new person sees, and the OS layer is
turned into `Ui` so Law 0 holds.
- **The default.** The shell runs `Packed "home"` in a project when the address names no workspace. The launcher (no
  project yet, `launcher=1`) keeps the Classic IDE's start screen, Open a project with the workspace chooser: the Home
  pack imports a project's `Tests` integration, which the launcher does not have (Live tiles fails there the same way). A person who picked another
  workspace keeps it (the arrangement's `workspace` pick is followed as before). The starters keep their order
  (`core/bin/main.ml`), the order the last-good stack falls back through. The e2e suites that drive the Classic IDE name it in their
  address (`chrome.address` always sets `workspace`; `chrome.classicIde` for the suites that build their own address).
- **Law 0.** The OS layer's components are `Ui.Os` (the rounded widget card, the decision card, the dock and its tile,
  the agents pill, the app bar, the page strip with its grid and dots, the home indicator, the screen root) and
  `Ui.Chat` (the chat list row, the thread column, the composer). `HomeScreen.elm`, `Chats.elm` and Chrome's home root
  compose them with no class, style, div or span of their own. Their one sheet, `home.css`, is admitted as the OS
  layer's closed set by a new kind of allowance, `sheet <file>` in `shell/law0/allowed`, which both Law 0's CSS count
  and Carbon's token checker honour.
- **Chrome.home** applies a person's home edits through `Springboard.edited`, interpreted by the property test: the
  widgets taken off are gone, the ones put on are there once, and no page goes over its cells.

## 2026-12-06 · One notion of a chat, and every word in Chats is answered
Board G asked for what the threads list could not give: a state per chat, a thread's link to its agents' decisions,
live steps and the widget made. Findings the same day: a new chat spun forever on "Starting a read-only
session", and Chats could only ask read-only questions.
- **One notion.** `core/chats` folds the log and the Ask ledger. A goal and an Ask thread are both a chat. A goal whose
  context names a conversation (`Goal_contexted`, the earliest) belongs to that thread, every other goal is a chat of
  its own, so each goal and each decision shows in exactly one chat. `chat_state` is needs you (the decision, its
  question and answers), working (the step), done, failed or idle. A waiting decision wins over the goal's course, so a
  question asked late still shows. The thread (`chat_thread`) merges the person's words, the steps done, answers,
  failures and widgets by time. Property tests (`test/pbt/chats`): a decision shows in one chat at most and only while
  it waits; a chat needs you exactly when it has a live decision; answering takes it away everywhere and a second
  answer changes nothing; every goal and thread is one chat; a chat's thread agrees with its row.
- **Why it spun.** The composer sent `conversation.ask` over the collaboration feed socket. A refusal (no model) came
  back only as a toast, which the home screen hides, and the thread stayed "Starting"; with the feed socket closed the
  words were dropped. Now the composer sends `chat.say` on the main socket and the core always answers: `chat.opened`,
  a problem, or a trust ask. The shell says the refusal in place with the way out (the `.teaide/model.json` to write,
  Trust and run) and keeps the words.
- **Routing.** `chat.say` reuses the command line's chain (`input_submit` in `core/bin/main.ml`) and `Sessions.Words`:
  a question is a read-only Ask; anything else goes to Store, a new app, a widget blueprint, evidence or a goal. In a
  picked thread a question replies there and anything else starts a goal owned by the thread (`Converse.started`); in
  a goal chat the words follow up the goal (`Agents.send`). No new keywords. It needs Start goal.

## 2026-12-06 · MCP apps: a store app brings a pinned MCP server, and its install card covers the person's own calls
The IDE Store needed real apps built on well-known MCP servers, starting with Playwright. These servers are programs
that run on the person's machine, so the app's consent card has to say so.
- **A server is part of the app.** `app.json` may declare one `server`. `Apps.App.Server` parses it once: one registry,
  a valid package, an exact `x.y.z` version, and its network, browser and files as named states. An unpinned server
  does not parse, so it cannot be installed. It runs through `npx`/`uvx` and nothing is vendored. The card names the
  program and says TeaIDE does not sandbox it yet. That is honest about today, and sandboxing is a follow-up.
- **Its own integration, not the project's.** The hub gets the entry through `Hub.bring` with origin `Brought`. It runs
  from the app's data folder, `reload` leaves it alone, and Remove withdraws it, putting back a project integration of
  the same name if there is one. The project's `integrations.json` is never written.
- **Provenance `Serving name`.** A store app is `Foreign`, so before this every changing call it made (Playwright's
  navigate and click) asked a card, after the install card had already listed those rights. Now an installed app is
  `Serving name` when its grant is consented, it is still the same app, and it brings a server. A call to that one
  integration, made from the person's own input with a plain question, answers as the person, as in a `Shipped` widget
  (D103). Everything else asks: an unattended call, a steered one, a call to any other integration, and an agent's
  changing call through the same tools. The D103 property in `test/pbt/core` generates `Serving` too.
- **Growth.** A new program, host, any site, browser or data folder is growth. A version bump of the same package is
  not. The property found that a host the old version already reached was counted again, and that is fixed.
## 2026-12-05 · D111: a widget's commands run sealed, and a script is parsed for what it writes

- **The cause.** A widget's `terminal.run_command` ran `/bin/sh -c` in the project root with the person's full rights.
  QueryLab's 20-line script (`mktemp`, `cat >`, the project's binary, `rm -rf`) was tagged `reads` because it began
  with nothing a prefix check feared. Consent, the journal and the timeout were all that guarded it.
- **Contained, as agents' shell.** The core now runs a widget's one-shot command itself (`Terminal_call`,
  `core/contained`), through teagent's `Tools.contained`, the handler agents' `shell` uses:
  - an APFS clone of the project, with `.teaide` pruned;
  - Seatbelt that denies by default and lets the command write only into the clone and its scratch (`$TMPDIR`);
  - no outbound network, and the real root and secrets unreadable;
  - a kill after its seconds.
  The command is wrapped in the project's toolchain, and paths in its output read as the project's own.
  - `run_command` and `pty_run` (a transcript) run this way. `run_task` runs the command its task names.
  - `start_process`, `restart_process`, `pty_open` and `pty_write` are refused with the reason. Nothing contains a
    long-lived process, and no shipped pack starts one; the person starts it from the Terminal.
  - The terminal integration is no longer reached for these calls. The containment is modelled as a variant
    (`Terminal_call.t`: `Contained`, `Task`, `Typed`, `Refused`, `Passed`), with no flags.
- **What a run's writes become.** It depends on the call's reach (`Consent.reach`):
  - **reads:** what the run wrote is dropped. The answer lists it (`dropped`) and says so in a line.
  - **changes:** the writes are staged as the widget's diff, a new author `by_widget`, with
    `diff.staged { diff: "wN", author: widget, claim: "QueryLab ran …" }`. The answer names the diff
    (`staged: { diff, files }`). The person's Accept writes it to the project (`Tools.commit`, conflict-checked);
    Reject or Return drops it. The evidence record, review queue, board, phone and diff view know a widget as an
    author.
  - Consent stays as D103 has it.
- **A script is parsed for what it writes** (`core/reach`, `Shell_reach.of_script`). The parser understands words,
  quotes, `$var`, `${var}` and `$(…)` (read recursively), redirects, quoted here-documents, `;`, `&&`, `||`, `|` and
  `if/then/fi`.
  - The script reads only when every command is one TeaIDE knows reads: `ls`, `cat`, `grep`, `jq`, `git log`,
    `sqlite3 -readonly` with its query on stdin, and so on.
  - It reads only when every redirect goes to `/dev/null` or into a temp folder the script made with `mktemp -d`
    and exits if that failed. Only such a folder may be removed.
  - Anything else is a change, named for the card: a redirect into a path, `rm`, `mv`/`cp`, `mktemp` outside the
    temp folder, a git subcommand that writes, `sqlite3` that may write, a program TeaIDE does not know only reads,
    or shell it does not follow (backquotes, subshells, unquoted here-documents, `case`/`for`).
  - The card says why: "QueryLab wants to run a 13-line shell script; it runs _build/default/src/cli.exe, which
    TeaIDE does not know only reads".
- **What it costs.** QueryLab's Build button (`dune build`, a read by its words) now builds only in the clone:
  `_build` is git-ignored and dropped with it. A build that should land is a change, or a task the person runs from
  the Terminal.
- **Tests.**
  - `pbt_contained`: a widget's command journaled reads never writes the project tree or outside its copy, never
    reaches a loopback listener (nc, curl, `/dev/tcp`), and stages nothing, while a QueryLab-shaped run through a
    temp folder works. A changing command is staged as the widget's diff, lands on Accept and not on Reject.
  - `pbt_shell_reach`: reading scripts read; one writing line anywhere makes a change of its kind; noise never
    hides a later `rm`; QueryLab's script is a change.

## 2026-12-05 · D112: typed project commands, declared in the project's `.teaide/commands.json` (D111 step 3)

- **The cause.** QueryLab's consent card showed a 20-line shell script (`mktemp`, `cat > <<'SQL'`, the project's
  binary twice, `printf` markers, `rm -rf`): the person could not judge it, "Always" could never bind to a string that
  changes with every query, and the answer came back cut apart by markers. A widget that needs a project's CLI had
  only `terminal.run_command`.
- **Where declarations live: the project's `.teaide/commands.json`.** A command belongs to the project: its binary
  (`_build/default/src/cli.exe`), its paths and its flags. Every widget and agent of that project shares the same
  declaration. The other places do not fit:
  - a widget's `app.json` would let a widget grant itself a program, and agents could not reuse it;
  - the person's config folder follows the person to projects whose binary is elsewhere.
  `.teaide` is withheld from agents' file tools and pruned from every contained clone, so neither an agent nor a
  contained command can rewrite a declaration. Nor can a widget, which has no file writes. The person writes it, or
  commits it for the team.
- **A declaration.**
  ```json
  { "commands": { "sqlgg.generate": {
      "title": "sqlgg generate", "program": "_build/default/src/cli.exe",
      "arguments": ["-gen", "{gen}", "-dialect", "{dialect}", "-static-header", "-"],
      "parameters": { "gen": { "choice": ["xml", "caml", "cxx", "java", "csharp"] },
                      "dialect": { "choice": ["mysql", "sqlite", "postgresql"] },
                      "sql": { "input": "your query" } },
      "reach": "reads", "seconds": 60 } } }
  ```
  - A parameter is one of three kinds:
    - `choice`: one of its declared words;
    - `word`: one word that never starts with `-`, so it cannot become a flag;
    - `input`: text for the program's stdin, at most one per command, and never an argument.
  - Every `choice` and `word` parameter has a `{slot}` in `arguments`.
  - `reach` is `reads` or `changes`, `changes` when it is absent.
  - `Project_command.declared` parses the file into an abstract `t` and says why when it does not fit (an unknown
    slot, a parameter no argument takes, two inputs). `called` checks a call's arguments against the declaration
    and refuses one that does not fit before anything runs.
- **How it is reached.** The core hosts the declarations as the integration `commands` (`Integration.Hub.host`).
  - Each command is one tool (dots become underscores) with a typed answer: `{ stdout, stderr, exitCode,
    durationMs, timedOut }`, plus `dropped` or `staged`.
  - Widgets call it from the generated `Commands` module, e.g. `Commands.sqlggGenerateOnce (Encode.object [...])
    Ran`, which hands back a `Feed Commands.SqlggGenerate`. Agents call it as the tool `commands.sqlgg_generate`.
  - The widget host checks the file's mtime on each turn of its loop and hosts the commands again when it changed.
- **How it runs.** The core builds the command line from the declaration:
  - the program and every literal argument as declared, with a parameter's value only where its `{slot}` stands;
  - each element quoted by the core, and the input piped in from the shell's own `printf`;
  - stderr kept apart in a file in the run's scratch `$TMPDIR`, behind a marker made from a digest of the call.
  The line runs `Contained` (D111 step 1): an APFS clone of the project, Seatbelt, no network. Nothing a widget or
  model wrote is shell: `Tools.contained` takes one command line, so the core's quoted line passes through `/bin/sh`
  inside the sandbox. That is the one shell left, and it is not the "exec with argv, no shell" the ask named. A
  command declared `reads` keeps nothing it wrote: what it wrote is listed as `dropped`. One declared `changes`
  hands its writes to review: for a widget as its diff, `diff.staged` by `widget`; for an agent in its overlay.
- **Consent.** A widget's or an agent's call is a new consent call, `command_call { command, title, choices, input,
  reach, shape, arguments }`. The card says it in words, "QueryLab wants to run sqlgg generate (xml, sqlite) on your
  query, read only", and shows the command, its choices and the input's name, never a script.
  - `shape` is a sha256 of the program, the argument template, the parameters with their choices, and the reach.
  - "Always" binds to `(command, shape)`: the same command with any arguments is answered again, and a changed
    declaration asks anew.
  - Raw shell never gets "Always". The core never answers a terminal call from a grant (`Consent.asked`'s key is
    `None` for it), and the shell offers no Always button for one (`Board.bindable`). Amended 2026-12-14 (below):
    every shell card has Always, per read-only program or for the exact command.
  - D103 stands as it was: only a shipped pack's widget skips the card on the person's own click, and a `Made`
    widget still asks for every call.
- **The maker.** Its prompt now prefers a declared command (`Commands.<name>Once`). When a tool is needed and none is
  declared, it answers `Needs: a project command <name> running <program and arguments> with <input> on stdin, reads
  or changes`, and the person adds that declaration. It falls back to `Terminal.runCommandOnce` with one plain
  command only for a one-off read no command fits, and never builds a here-document script. The project-widgets
  skill says the same. The maker does not write `commands.json` itself: the declaration is the person's.
- **Tests.**
  - `pbt_project_command`:
    - argv and stdin reach a fixture program byte for byte, quotes, `$(…)` and newlines included, with stderr
      apart, and the project tree is untouched;
    - arguments that do not fit (a choice not declared, a word starting with `-`, a missing or unknown parameter)
      never run;
    - the card's words and shape do not move with the arguments;
    - a changing command's writes wait as the widget's diff.
  - `pbt_widget_calls`: Always answers the same command and shape again and nothing else, and a terminal call is
    never answered from Always.
  - `pbt_maker`: the prompt no longer makes a here-document script through runCommand the way to local data.
  - `test/e2e/widget-consent.mjs` with the fixture `test/e2e/fixtures/query-gen` (a QueryLab-like widget, its
    `commands.json` and a stand-in program): the card says the command in words, Allow runs it, the SQL comes back
    as given with stderr apart, and the file the program wrote never reaches the project.
## 2026-12-05 · Widgets held to Carbon's rules: a structural widget library, a sweep of every primitive, the maker measures Carbon

The maintainer's widget (a pane bar with one run button over a toolbar of two labelled selects over two columns) drew
its selects stretched to the full width, wrapped them under the next block, kept the toolbar one row high, and gave
the lone button no title. The widgets the maker writes were measured by the shell's own critique only, never by the
rulebook the sweep holds the shell to.

- **What a toolbar seats.** `Widget.toolbar` is Carbon's table toolbar (`Ui.DataTable.toolbar`, sm, named by what it
  holds) and seats only what Carbon's holds: a `select`, `dropdown` or `comboBox` as an inline dropdown
  (`Ui.Field.inlineChoice`, label on its left, as wide as its value), a `multiSelect` as an inline multiselect, a
  `search` as the toolbar's own search (`Ui.DataTable.searching`), buttons at its size (ghost; the accent tone
  primary), icon buttons, menus and copy. Anything else stands above the toolbar in a column. No API changed and every
  old widget compiles: a labelled field in a toolbar is drawn the inline way, a text field beside it.
- **Fields take the grid.** A run of two or more fields in a column is one field group in one grid column
  (`Ui.nestedGrid`: 8 of 16 columns on lg, 8 of 8 on md, 4 of 4 on sm, by the widget's own width); a lone field keeps
  its place (a kanban card's status dropdown stays inside its card); a row holding a field is grid columns that stack
  below 30 rem; a `form` is a field group in that one column, its fields 24 px apart, starting on the pane's edge.
  Every container wraps or stacks instead of overlapping (C-GRID-21); steps wrap to another row.
- **A pane bar of actions alone** on a page is the page bar: the pane's title with the actions on its right
  (`Widget.page` takes the hosted title). Elsewhere it is a table toolbar of them.
- **Tabs.** A label over 18 characters is a short name cut at a word with the whole label in a Carbon tooltip
  (`Ui.Content.shortName`), so a tab stays inside Carbon's 10 rem tab; the editor's document tabs use it too (a long
  "Review: …" tab). A widget's tab panel holds its content 16 px in, as Carbon's tab content does.
- **Made in another TeaIDE setup.** A widget of another config folder says so in plain words, its path in a Carbon
  tooltip in the Widgets list, with Remove there (a `RemoveWidget` ruling) and on its page. Both journal
  `widget.dropped` for this config; neither touches the other config's file.
- **The sweep.** `test/e2e/widgets/Primitives.elm` uses every primitive of `Widget` in the combinations people use;
  `Generator.elm` is the maintainer's toolbar. The sweep is a screen, so the gallery of cards leaves it out. The sweep opens them as tabs (`widget sweep`, `toolbar of selects`) and
  the sweep alone in a 20 rem left dock (`widget sweep in a dock`, a person layer; 20 rem is the narrowest dock that
  holds Carbon's 18 rem date picker and its gutters), at the four widths: 0 findings on all twelve screens. Their
  accessibility violations are all inside Carbon's own shadow DOM (a date picker's, a number input's, a radio
  group's, a progress step's ids and roles); a new surface enters the accessibility baseline once at its first
  counts with `--lower --admit=<names>`, never the geometry baseline.
- **Probe fixes, each a mismeasure of Carbon's own component**: an inline dropdown or multiselect is as wide as its
  value with its label on its left (not a field under 8 rem, not a label off its top); a date picker's height is its
  input's; an inline loading's spinner turns, so it is placed by its still frame; a line clamp's hidden lines are not
  wrapped lines (a truncated table cell).
- **The maker measures Carbon.** A shot of a widget alone runs `carbon-rules.mjs` and `geometry-probe.mjs` (embedded
  in `Design.Scripts`) on `.widget-alone`; its C-GRID-21, C-GRID-11, C-COMP-1 and C-COMP-4 become `carbon` findings
  (a new design check). The maker's trial shoots at 288 and 960 px, keeps them from the critic's dismissal, and a
  C-GRID-21 is must-fix: it sends the maker back as a compile error does. The person reads them in plain words, never
  the rulebook's ("carbon: Something runs past the widget's edge instead of wrapping or stacking (at 288 px wide)");
  the maker gets the rulebook's own lines as the places.
- **Carbon's spinner is decoration.** The kit marks an inline loading's SVGs `aria-hidden` (the words beside it say what
  it waits for), which IBM Equal Access read as an unlabelled graphic (`svg_graphics_labelled`).
- **The numbers.** Geometry: 66 findings, as before, and 0 on the three new surfaces at every width.
  `accessibility.baseline`: the old surfaces went from 308 to 306 (the integrations view's two toolbars are named
  apart); the new surfaces enter at 167, all in Carbon's own shadow DOM.

## 2026-12-11 · Chats across projects, step 1: actions as lines, attachments with the chat, trust asked in the thread
Building step 1 of the approved board (docs/home.md, "Chats across projects").
- **Actions are logged, not guessed from steps.** `agent.acted` (a teagent tool call, timed around the handler) and
  `question.acted` (an Ask's tool call, or a finished Codex `commandExecution` item) carry a typed `chat_action`: Read
  with its lines, Searched with its matches, Ran with its outcome (`done` in seconds, or `failed` with the exit code)
  and the last 8 KB of output. `Acted` parses them at the boundary; the shell only words them. A file in
  `question.touched` that no `question.acted` Read names (older logs) shows as a Read line without a count. `chat_steps` is gone,
  and so are the ◐/✓/▲/✕ glyphs in Chats; a chat's state is a plain word (`working`, `needs you`, `failed`).
- **Attachments are context of the turn.** `chat.say` takes uploads (name, media type, base64). `Attachments.kept`
  decodes, types and size-checks each (20 MB), and writes it once by digest to `.teaide/chat/attachments` of the main
  checkout, out of git and never among the person's files. The turn carries them as `of_attachment` context items, so
  they persist in the thread (Said turns) and the goal log (`goal.contexted`) with no new store. The page reads them
  from `/attachments/<file>` with its token or a paired device's cookie, sandboxed and `nosniff`.
- **Images reach the model on Ask turns, per provider.** Codex App Server gets `localImage` inputs (files under
  `$TMPDIR/teaide-images`), `claude -p` gets one stream-json user message with image blocks, the Anthropic API gets
  image blocks, and replay records the media and size in `received.jsonl`. Text files go in as their text, capped like
  other context. A goal turn names the attached file to the planner but does not send its pixels yet.
- **Trust is asked in the thread.** A refused message with an untrusted setup asks `trust.review` by itself; the reply
  now names the folder, and the shell draws the inline card. **Allow** grants exactly the runs shown and re-sends the
  waiting message, with no receipt line and no toast; **Not now** puts the words and files back in the composer. In the
  home workspace the startup trust dialog no longer opens; the classic IDE keeps it. The card lists what the folder
  would run (its model command, toolchain, integrations), because teagent's own shell calls are not gated by trust yet.
- **Where a chat runs is named.** The shell's workspace is project, name, path and checkout (`Main folder` on a branch,
  or a worktree with its branch), so the header, rows and the read-only **Runs in …** line never show a bare branch.
  Goal worktrees are read from their `teaide/<name>` branch. Choosing the checkout is step 2.

## 2026-12-11 · Chats across projects, step 2: a chat's project and checkout, General, filing, and where it all lives
The approved board "Chats across projects, one window" (docs/home.md) needs the core to know which project and
checkout each chat runs in, to move a chat between projects, and to list every project's chats in one window (step 3).
- **A project is a repository identity, not a folder.** `Projects.Project` (`core/projects`) is a git repository keyed
  by git's common directory, so the main folder and every worktree are one project; a folder without git; or General.
  General is a case of the type (its folder is the launcher's, `$TEAIDE_HOME/launcher`, never a person's project), so
  nothing special-cases it by name. A `Checkout` is the main folder or a linked worktree with its branch or detached
  commit, read from `git worktree list --porcelain`; bare and prunable entries are not checkouts.
- **Where places live: one journal per machine, not per project.** `$TEAIDE_HOME/chats/places.jsonl`
  (`Projects.Places`) holds, one JSON line each, a chat's checkout, how it was filed (unfiled, kept, arrived from a
  project by the model or the person, left for another project), a new chat's held first message, and the worktrees
  TeaIDE made and retired. A chat is keyed by its project's key and its session. Every core appends single lines and
  rereads the file when it needs it, so a move written by one core is seen by the other at once, and the window of
  step 3 reads one file for every project's places. Each core also writes its chat list to
  `$TEAIDE_HOME/chats/projects/<digest>.json` (`Projects.Listing`) whenever its rows are read: the launcher-level index
  step 3 lists from, without asking each core.
- **A thread lives in the store of the project it is in.** Conversations stay in each project's `.teaide/chat`
  journal (unchanged). Moving a thread re-homes it: its events are delivered into the destination's
  `.teaide/chat/inbox/` (one file, written whole and renamed), which the destination's store imports once and deletes,
  at open and on its 2-second watch; the source records the chat as left. The destination need not be running. A goal
  chat does not move: its work is in its project's worktree (`goal_stays`). Goals a thread started before the move stay
  with the project they ran in.
- **A new chat is held until it is filed.** `chat.new` makes a thread with only its title and holds the first message
  in the places journal, answers `chat.opened` at once, then files it: `in_project` goes to that folder; `unfiled` asks
  the model (a new `Filing` cue, replay collection `filings`) for one ```json block, `general`, `project` (a name or a
  folder) or `clone` (a link), parsed into `Projects.Filing.t` with no keyword list. A project name resolves against
  the opened projects, then the node tool `find_project`; one match files it, none or several leave it in General with
  the candidates (`filed_unresolved`). A link is cloned by the node tool `clone` into `$TEAIDE_PROJECTS` (default
  `~/Work`), `<folder>/<repository name>`. `chat.filed` logs the decision. The core where the chat lands sends the held
  message through the same path as `chat.say` (a question to Ask, work as a goal of the thread), once.
- **Keep it in General is evidence, not a flag.** `Places.returnable` gives General's folder only for a chat the model
  moved out of General; anything else is refused (`not_filed_by_model`).
- **Checkouts and worktrees.** `chat.place` picks a listed checkout (anything else is refused), makes a worktree for the
  chat (`git worktree add -b <branch> $TEAIDE_HOME/worktrees/<project>-<digest>/<branch> <base>`, the branch name
  parsed first), moves the chat, or keeps it in General. The choice applies from the next turn; earlier turns and a
  running agent keep theirs. A chat with no choice runs where its core runs.
- **Removal is a verdict with evidence.** `Ownership.verdict` returns `Remove removable` only for a worktree TeaIDE made
  for a chat whose work is merged (checked with `git merge-base --is-ancestor`, never taken from the caller) or
  discarded, and that has no uncommitted or untracked file; `Ownership.remove` takes only that evidence and runs
  `git worktree remove` without `--force`, then `git branch -d`. The person's worktrees are never removed.
- **Not yet:** the agents of a goal and an Ask question still read and branch from the core's own folder; running them
  in the chat's chosen checkout is the next step of the wiring. The screen (step 1) and the one-window list with
  same-window switching (step 3) are not part of this step.
- **Tests:** `test/pbt/projects` (porcelain read back, real repositories and worktrees, the removal rule and a real
  retirement on scratch repositories, the places journal against a reference fold, filing answers, the new wire
  messages, the inbox delivery, the per-project chat lists).

## 2026-12-11 · Chats across projects, step 2b: runs in the chat's checkout, trust before the agent's commands, the screen on step 2
- **The checkout is a run parameter, not a second core.** A thread still runs on its project's core. `Agents.ask` and
  `Agents.start` take `where` (`Core_folder` or a `Checkout`): Ask turns set the model's working folder
  (`Model.working_in`, used by the Codex App Server turn and by `claude -p` and command processes), grant mounts at the
  checkout and map that checkout's files. A goal's agents keep their worktree under the core's `.teaide/worktrees/`
  but branch it from the checkout's head (`Worktree.opened ~base:(At branch)`), so follow-ups reopen the same tree and a
  running agent keeps its checkout when the chat changes place. The checkout comes from `Places.runs_in`: the chat's
  last choice if git still lists it, else where the core runs.
- **Trust gates the agent's commands in TeaIDE, no teagent change.** The agents' tool handler reads each shell call with
  `Shell_reach`; `Trust.gate` returns `Runs` for reads and in trusted projects, `Asks` for the first changing command in
  an untrusted one, `Refused` after **Not now**. Asking appends `run.asked` (ask id, agent, commands, folder) and the
  turn waits on `run.answered`, so the chat state is `needs_run` and the card names the real commands; further commands
  of the same turn join the open ask. `run.answer` is owner-only; **Allow** trusts the project first (the listener's
  existing trust grant), then answers.
- **An unfiled chat moved by the model counts as arriving from General**, so **Keep it in General** is offered even when
  the model filed it into the project whose core holds it. `chat.filed` is shown as its own thread entry
  (`chat_filed_line`) right after the first message.
- **A held message carries its attachments.** The places journal keeps the held message's attachments beside its text;
  moving the chat copies their files into the destination's attachments folder before the thread is delivered, and the
  release sends text and attachments through the same path as `chat.say`.
- **A filed chat is a thread whose work is its goal.** The held first message goes through `chat.say` into the thread,
  so work starts a goal the thread owns; later work and **Send now** go to that thread's latest goal (`Agents.send`,
  as a goal chat did: follow, interject, ask), questions stay Ask turns of the thread. `chat_working` names the goal so
  the thread offers **Stop request**.
- **A filing that fails keeps the chat where it was opened**, with a line saying so, instead of sending it to General:
  until step 3 lists every project's chats in one window, a chat sent to General leaves this window unanswered, and a
  failure is not the model's decision.
- **An unfiled chat needs a usable model before it is opened**, because filing asks it; otherwise `chat.new` answers
  `model_not_configured` and the composer shows the way out without leaving an empty chat behind.
- **The record `chat_place` is now `chat_location`** on the protocol: its Elm record constructor shadowed the
  `chat.place` command's constructor. The wire is unchanged.

## 2026-12-11 · Chats across projects, step 3: one window, the window's core relays chats of other projects
TeaIDE is one window, never "TeaIDE within a project": the Chats list shows every project's chats, and a chat of any
project opens and works in the same page.
- **The window's core relays; the page keeps one origin and one token.** Whatever core serves the page is the window.
  For a chat of another project it opens a loopback socket to that project's core (the address and token come from the
  daemon's `open`, which starts the core when it is not running), one socket per page and project, and forwards the
  chat's commands and its thread's source there; the replies come back on the page's own socket. The page never talks
  to a second core, so a phone on the LAN or through the relay, and the Tauri desktop later, reach every project through
  the one address they already have. Rejected: the shell holding one socket per project core (a token and an origin
  per project for the person, ports the phone cannot reach, cross-origin pages).
- **Routed by the chat's project, typed.** The page names the project of every chat it acts on: a command for a chat of
  another project is `chat.relay { project; command }`, and its thread source is `relay:{"project":…,"source":…}`.
  `Relay.Command.of_protocol` parses the inner command into the closed set a chat needs (say, start, place, stop a
  goal or a question, answer a decision or a run, trust, the chat's model and model settings); anything else is
  refused (`relay_refused`). Only the owner (the launch token or a paired phone) relays; a member is refused. The project
  key is the one rows and threads carry in `place`; the page follows a thread whose filing says it left (`left` with
  `into`) to the project it went to, never guessing from words or folders.
- **One list from listings, the window's own rows and the journal.** `agents.window` merges this core's live rows, the
  other projects' listings (`$TEAIDE_HOME/chats/projects/`) and the places journal (`Projects.Window.merged`): a thread
  shows once, in the project the journal last filed it into; a thread that has left and is not yet in its new project's
  listing shows there already, from the row it left with. Every core now rewrites its listing when its chats change
  (log or store growth, at most once a second), not only when its rows are read, so a chat that finishes or needs you
  in another project changes the list within the window's 3-second source poll. `agents.projects` adds the projects
  that have chats in a listing.
- **General is answered.** A chat moved into another project (General included) starts that project's core through
  the daemon right after the move, so the held first message is released there and answered; General's core is the
  launcher folder's (a running launcher core is reused through its lock). The window shows the answer through the relay.
- **Opening a project by words stays in the window.** The opened project joins the list (the daemon registers it), the
  source chat says `Opened <name> — <path>` with **New chat in <name>** and **Stay in <project>**; a new chat there keeps
  **Back to chat**, which returns to the source chat and its draft. The page no longer navigates to another core's
  address.
- **Attachments of any project.** `/attachments/<file>` on the window's core also looks in the attachments folders of
  the projects it lists (file names are content digests), so pictures in a relayed thread load from the same origin.
- **Not built: the Home screen's agents and decisions of other projects.** The system layer, banner and pill read the
  window core's own journal feed; relaying a chat does not bring another core's journal, so they still show this
  project's agents only.

## 2026-12-11 · Opening a project by its name: the model looks, TeaIDE gives it tools
"open the sqlgg project" (typed in Russian) from a chat in alpha showed "TeaIDE could not ask the model where this chat belongs" and a
"Workspace not found" card asking for a path. A person would go and look; so does the model now.
- **No fixed search pipeline.** Words that open a project start an ordinary goal; the planner, told the person asks to
  open that project, finds it with the node integration's tools and opens or clones it through a tool, then ends with
  `no_work` naming what it opened. TeaIDE's own name matching (`suggest_workspace`) is left only for a planner that
  answers with the older navigation JSON. Rejected: TeaIDE searching in a set order (known projects, `~/Work`, common
  roots, Spotlight, GitHub) and choosing the card for each outcome, because nothing should be hardcoded.
- **The tools, typed.** `find_project` (a name or glob, matched against the folder and the origin remote's repository
  name, among known projects or under a folder), `folders`, `command` (one shell line from the home folder, 20 s),
  `ask_person` (a written question), `open_project`, `clone_project` (into `TEAIDE_PROJECTS`). Each call is read once
  into `Projects.Lookup.t`; the node integration interprets it and the agents' handler shows it: `agent.acted` lines
  `looked`, `listed`, `ran`, `cloned`, and `workspace.suggested` with `direct` for an opened folder, which the page opens
  in the window as before.
- **The person's yes stays in code, not in the model.** `clone_project` always asks in the thread ("Clone … into
  ~/Work/sqlgg?", **Clone to ~/Work/sqlgg**); `command` asks unless `Shell_reach` reads it as only reading (`mdfind`,
  `gh repo list|view`, `gh search repos|code` now are). `ask_person` exists because teagent's `Person.ask` needs answers
  to pick from; a written reply goes back to the same planner, so "somewhere in Home" makes it look again in the same
  goal.
- **Scratch runs never reach the person's folders.** `Projects.Scope` is `Person { home }` or `Scratch { roots }`
  (`TEAIDE_PROJECT_SEARCH_ROOTS`); every path a lookup names is placed by its real path, symlinks and `..` resolved,
  and refused outside the roots; `~` is the first root; a clone's source must be a local path inside them; `command`
  answers only from `TEAIDE_COMMAND_STUB`. A preview had opened `~/Home/puppetx`; qcheck properties in
  `test/pbt/projects` state the confinement and the parsing.
- **Opening words are navigation, never filing.** `Converse.settled` keeps a new chat whose first words open a project
  in the project it was started in, without the filing turn. The fallback of a real filing failure says "This chat
  stays in alpha." without blaming the model setup.

## 2026-12-11 · Where a thread's later words go
- **One typed decision, `Chats.destination`, routes a picked thread's later words:** `Navigation`, or `Within` the
  thread as `Follow_up` of a goal, `Answer`, or `Fresh`. `core/bin/main.ml` acts on it; a qcheck property in
  `test/pbt/chats` states the rule over generated thread histories, words and deliveries.
- **Navigation comes first.** Words that open a project (`Self.Summoning.opening_project`) always start a turn of their
  own through `Converse.started`, ahead of steering a running answer and ahead of any follow-up, so they navigate and
  the goal they make belongs to the thread. Sent as a follow-up, they started an unowned goal and nothing navigated.
- **The goal to follow is the thread's last work, not only a running goal.** It is the newest goal the thread owns that
  is not a navigation, whether running or ended, unless the person stopped it. So a queued follow-up after **Keep**
  updates the widget the chat last kept (`Agents.send`, as a goal chat did before step 2b), a navigation in between
  does not take the follow-up, and after **Stop request** the next words start fresh instead of resuming it. Step 2b's
  "only a goal still running" fixed navigation by losing follow-ups; the typed order keeps both.

## 2026-12-11 · A chat message is one model turn: no reading of words into reply or work
Live: "Write three paragraphs on how to boil eggs" (typed in Russian) in General was read as work, so the planner ran, its
narration ("This is a request for text… no agent tasks needed") showed in the thread, and searches ran over the empty General folder
before the paragraphs. The root is the filing turn's: TeaIDE decided the kind of turn in advance from the words.
- **Every message in a chat is one model turn with the tools.** Unless the thread's work is still running (its words go
  to that work, `Chats.Steer`), the message goes to the chat's ask turn (`Chats.Answer`), whatever it says: the model
  answers, reads with tools, moves the chat (`move_chat`) or starts work. `Chats.destination` reads no words;
  `Sessions.Words` and `Self.Summoning` no longer route chat messages.
- **Work starts only when the model asks for it.** The node tool `start_work` (`Projects.Lookup.Work`, no arguments)
  starts work on the person's words in this chat (`Converse.worked`): `work: "new"` (the default) or `"same"`, which
  goes on with the chat's last work unless the person stopped it (`Chats.continued`), such as changing a widget it
  made. The model chooses; TeaIDE does not guess. The asking turn ends with one short sentence. Opening, finding and
  cloning a project are work, so "open X" goes through it too. Steering goes to the turn that runs; Stop on the asking
  turn also stops the work it started (`Converse.stopped`).
- **A moved message is answered once.** When the chat moves, the source's reply to the handed message stays behind; the
  destination answers it again.
- **General takes the window's model on every relayed command,** not only when TeaIDE starts its core (`Relay.opened
  ~ready`, `Converse.readied`), so a model chosen after General's core started still reaches it.
- Replay: words that match no recorded question answer with a program that calls `Node.startWork`, new work when
  they match a recorded goal and the same work when they match only a recorded widget, then "On it."
- **Exception: a chat whose model runs natively (Codex).** Its turn has no TeaIDE tools, so it cannot call
  `start_work`; until it can, TeaIDE still reads its words: a question goes to its native turn, words that open a
  project start new work, anything else goes on with the chat's last work. Superseded the same day: every model
  first-class, below.
- Rejected: reading words into reply or work; TeaIDE guessing that new words follow up finished work; a keyword list.
  Not yet: native turns have no `move_chat`.

## 2026-12-11 · The model moves a chat: no filing turn
Decided 2026-12-11: the model thinks about the task first and moves the chat after; nothing about it is hardcoded. The
filing turn asked the model where a chat belongs before any work, then held the message while it moved; a lost release
left the page on "Finding where this chat belongs" with no Stop, and General had no model.
- **A new chat's first message is the ordinary turn, where the chat is.** New chat at the top is General's
  (`New_in_general`, `Projects.Placement.of_new`), so the shell sends it to General's core and it runs at once; a
  project's **+** is that project's. The window project is never a default.
- **The model moves the chat itself, with a typed tool.** `move_chat {project}` (`Projects.Lookup.Move`: a name, or a
  folder inside the scope) goes through the same move as **Change** (`Converse.moved`, arrival `Brought` by the model),
  noted in the places journal (`Places.moved`). The source goal stops; the destination's core takes the message and
  goes on in its checkout. The thread shows `Moved to sqlgg`, the board's sentence and **Keep it in General**
  (`chat_moved_line`, a `Moved` turn). A general question needs no tool and stays.
- **"Open X": a fresh chat moves, a chat with history stays.** When a goal that is a fresh chat's only turn opens a
  project (`Chats.opened`), the core moves the chat there; a thread says which it is (`chat_history`: fresh or spoken),
  and with history the window opens a new chat in X with **Back to chat**. The "New chat in X / Stay in Y" card is gone.
- **A move carries the chat's lines.** Words, actions (`Acted` turns; an opened project is `action_opened`) and
  answers of its ended goals go with the chat into the destination's journal, so the thread reads the same there.
- **Nothing waits silently.** A missing model is refused before anything is held (Model setup message); a moved message
  that its core does not take within a minute, or a core that cannot start, ends in words in the thread
  (`ask_not_started`). A core TeaIDE starts for a chat takes the window's model when it has none (`Model.adopted`), and a
  moved chat keeps its own (`Model.carry`).
- Rejected: a filing prompt before the work (a second model call that guessed from words alone); a keyword list.
  Deleted: `Projects.Filing`, `chat.filed`, the `filings` replay collection.

## 2026-12-11 · Tools on request: the model asks for the web mid-turn, the person answers in the thread
A General chat asked how to boil eggs; the model had no web, so it grepped the empty folder. A turn's tools were fixed at
its start, which was wrong. The model now asks for a capability it lacks while it works, TeaIDE asks the person in
the thread, and on yes the capability's tools work in the same turn.
- **Declared from the start, refused until granted.** teagent's OS, and so the call modules a program type-checks
  against, is fixed when a session starts; it has no way to add a module to a running one. So TeaIDE hosts two
  integrations every turn sees (`core/web`): `capabilities` with `Capabilities.request { capability, why }`, whose
  description is the catalogue (`web` now), and `web` with `Web.search { query }` and `Web.fetch { url }`. Both agents'
  handlers (a goal's and an Ask question's) read each such call once into `Capability.call` (`core/capability`; no
  keyword list) and gate it with the turn's `Capability.standing`: a web call answers "this turn cannot reach the web yet:
  call Capabilities.request…" until the person allows it, then runs; holding `Capability.allowed` is the evidence. The
  teagent request for the clean form is R-T189 (the private request log). Rejected: restarting the turn with a wider tool set (the
  maintainer asked for the same turn), and enabling Claude Code's own WebSearch/WebFetch in `claude -p` (its tools would
  bypass teagent's programs, its trust gate and the journal, and only for one provider).
- **Asked in the thread, typed and journaled.** `capability.asked { ask, asker (agent or question), capability, why }`
  makes the chat `needs_capability`; the card is board pj's new state ("Let the agent search the web?", the query,
  **Allow once**, **Always allow in <place>**, **Not now**). `capability.answer` (owner or paired phone; relayed for
  chats of other projects) appends `capability.answered { once | always | not_now }`, which wakes the waiting call. No
  receipt line follows an answer. **Not now** returns a refusal that tells the model to answer from what it knows and say
  it did not check; a second request in the same turn gets the same answer without asking again.
- **Always is remembered per place.** `Capability.Remembered` keeps `{place, capabilities}` in `capabilities.json` of the
  person's TeaIDE config (mode 0600, beside `trust.json`), keyed by the project's identity (`Projects.Project.key`: git's
  common directory, or General's folder). Every turn starts with what its place remembers, so the next chat in General
  searches without a card. Not built: listing and revoking it in Settings › Projects, which has no board and no screen yet
  (the run trust is not listed there either).
- **One line per action.** `chat_action` gains `web_searched { query, results, output }` and `web_read { url, words,
  output }`: `Searched the web for "…" — 5 results` (opens to the titles and addresses) and `Read example.com/eggs — 1,240
  words` (opens to the start of the text).
- **The search backend: no new secret.** `Web.backend` picks, in order: a stub file (`TEAIDE_WEB_STUB`, and always a stub
  in a scratch run with `TEAIDE_PROJECT_SEARCH_ROOTS`; a search or page it does not hold is refused, so tests never reach
  the network), a SearXNG-compatible JSON endpoint in `TEAIDE_WEB_SEARCH`, else Claude Code's own WebSearch run as
  `claude -p --tools WebSearch` on the person's existing login (the maintainer's provider), else none, and `Web.search`
  says how to get one. Rejected for now: the Anthropic API's server web search tool (it needs the API key, which only
  the `anthropic` provider has, and its results come inside a model reply), and scraping a search engine's HTML.
  `Web.fetch` is TeaIDE's own GET (libcurl, 120 s, the first 4 MB kept, text, HTML and JSON only): scripts, styles and tags are dropped,
  entities decoded, the first 24 000 characters go to the model.
- **Outside text stays outside.** Web answers are untrusted (`Hub.untrusted`), so teagent asks before a call grows from
  them. `Agents.answering` agrees to such a question only for a web call steered only by web calls, carrying no project
  content, in a turn that holds the web (so a search can lead to reading a result); a project-carrying web call is never
  auto-agreed as a call the core answers, because the web leaves the machine. A qcheck property in `pbt_egress` states it.
- **Codex's native turns keep Codex's own tools**; the capability gate covers turns TeaIDE runs through teagent
  (Claude Code, the Anthropic API, command models, replay).
- **Tests:** `test/pbt/web` (request parsing, addresses, a tool refused until granted and available after with Not now
  keeping it off, Always remembered per place only, readable text), `test/pbt/core/pbt_egress.ml` (the steered rule),
  `test/e2e/web-on-request.mjs` (General: card, Allow once, search and read lines, answer; Not now; Always, then a second
  chat asks nothing).

## 2026-12-11 · Chats polish: New chat stays in General, a chat keeps its model, one confirmation after opening
From a preview: "open the sqlgg project" (typed in Russian) from **New chat** landed in alpha, which had nothing to do with it; after the
replay missed, a follow-up asked to trust alpha and ran Claude Code; the opening was confirmed twice.
- **A chat from New chat is in General until the model files it, in every case.** Words that open a project are never
  filed, so the chat stays in General; a filing the model could not give (no model, a fault, an answer naming no place)
  also leaves it in General, with "This chat stays in General." `Projects.Filing.landing` is the rule: the project a
  filing names, else General. General's core answers it, so General's folder is now a git repository TeaIDE keeps (one
  empty commit, made when its core starts) and trusted by construction: a goal there gets a worktree like anywhere else,
  and nothing in it comes from a repository.
- **A chat keeps its model when it moves.** Moving a chat writes the model it had (its own choice, else the default it
  followed) as its choice in the destination (`Model.carry`), so a chat filed into General or another project is not
  answered by that project's default. Why: the maintainer's follow-up ran on whatever the window project's default was.
- **The person's own model choice needs no trust.** A chat's choice lives in TeaIDE's config, not in the folder, so
  `Model.read_for` does not gate it by the folder's trust; the folder's `.teaide/model.json` still is. Saving the model
  settings goes through `Trust.rewrite`, as the 2026-11 trust entry asked: a trusted project stays trusted. The trust
  card that asked "Let TeaIDE run code from alpha? … Claude Code for model calls" came from the settings save changing
  the fingerprint, not from any code of the project.
- **Words are read in any order and case.** Opening words are the verb, "project" and a name in any order ("sqlgg проект
  открой"), and the replay finds a recording by its words in any case and order (`Sessions.Words.unordered`); a real
  miss still says the replay has no turn for it.
- **One confirmation after opening a project: the model's.** The card after `Opened sqlgg — ~/Work/sqlgg` keeps only
  **New chat in sqlgg** and **Stay in …**; the sentence "sqlgg is open in this window" is gone, because the model already
  says it, in the person's language. Rejected: translating TeaIDE's line, or dropping it only when the model spoke.
- **A question stays once answered.** A decision or a written question (`ask_person`) is kept in the thread as the
  agent's words right before the person's answer.
- **Stop lives in the composer.** While a chat's agent works, Send becomes a square Stop in the same place (board pj,
  978d324a); the live line is a spinner and words only, and the composer keeps its placeholder, with no Send now button
  and no hint. Enter still queues, and Enter in the empty field sends the queue to the running agent. Why: the maintainer's
  "Stop drifts up the thread as it grows".
- **The live line never repeats the model.** A step that is the model's own words, or that the model has spoken after,
  shows as "Working": the words are already in the thread above. Why: the preview showed "Found one project, sqlgg,
  opening it." twice, once with a spinner, after the project had opened.

## 2026-12-11 · Folded action lines in the thread
Board pj (Chats.dc.html, approved by the maintainer 2026-12-11): consecutive action lines fold into one summary line.
- **The rule.** Two or more action lines in a row (no words of the agent or the person, no card between them) fold into
  one `<details>` whose summary counts each kind in order of first appearance, the first word capitalised: "Read 2 files,
  ran 1 command". A single action stays a plain line. An edit counts one line per file, so one edit of two files folds
  too. The fold is closed by default and opens to the original lines, each still opening to its output or diff.
- **While the agent works** the fold that is still growing stays as it is: it folds once it has two lines, its summary
  counts up as lines arrive, and it stays closed unless the person opened it (the browser keeps `open`; the shell never
  sets it). The live spinner line is never inside a fold. Why: the counts going up already say work is moving, and the
  board folds the same way with the spinner below.
- **Phrases.** `Steps.phrase` in `shell/src/Steps.elm` is the table; the line keeps its own verb.

  | Kind (protocol action) | Line verb | In a summary |
  |---|---|---|
  | `read` | Read | read N file / files |
  | `searched` (in files) | Searched | searched N time / times |
  | `looked` (for a project) | Searched | looked for N project / projects |
  | `listed` | Listed | listed N folder / folders |
  | `cloned` | Cloned | cloned N repository / repositories |
  | `ran` | Ran | ran N command / commands |
  | an edit, per file | Edited | edited N file / files |
  | a project opened | Opened | opened N project / projects |
  | `web_searched` | Searched the web | searched the web N time / times |
  | `web_read` | Read | read N page / pages |

  The board's "took 1 screenshot" has no action in the protocol yet; it joins the table with one.
- **Where it lives.** `Steps.fold` is pure Elm with no Html, so `test/pbt/layout/pbt_steps.ml` interprets the same module
  with teagent: folding keeps every turn once and in order, words split runs, a single line stays plain, and the summary
  matches the table. `Ui.Chat.thread` draws a fold as `details.ch-steps` (home.css; the summary is 44 px tall on a
  coarse pointer). `Ui.Chat.Action` carries its `Steps.Kind` instead of a verb string, so the line's verb and the
  summary's words cannot disagree.

## 2026-12-11 · Every model first-class: one tool surface, every transport
Decided 2026-12-11: Codex, Qwen or any other model must be supported in TeaIDE. A chat on Codex had no TeaIDE tools, so
TeaIDE still read its words into question, opening or work (the exception kept on 2026-12-11), and Codex's own web tool
went around the capability gate. Now no model is an exception.
- **One definition.** `Integration.Surface` turns the hub's integration tools (`Client.tool`: name, description,
  schema, access) into what every transport offers: the teagent call (`node.start_work`, the same name the generated
  call modules use, `Surface.call_name`) and the MCP tool (`node__start_work`, safe characters, each name once). The
  teagent manual and the MCP listing come from the same tools; nothing is described twice.
- **teagent-hosted models** (the Anthropic API, `claude -p`, command models, replay and now any OpenAI-compatible
  endpoint) call the tools in their programs, as before.
- **CLI agents that run natively** (Codex's app server) get the same tools over MCP. For a chat's turn the core opens
  `Integration.Mcp_host`, an MCP server on a socket of its own (mode 0600, temporary folder), and gives Codex
  `teaide-mcp chat <socket>`, which carries Codex's stdio to it, in the thread's config: `thread/start`'s `config`
  holds `mcp_servers.teaide` (`command`, `args`, `startup_timeout_sec`, `tool_timeout_sec` 3600, since
  `Capabilities.request` waits for the person) and `web_search: "disabled"`. Codex 0.174.0 accepts both: a probe with a
  scratch `CODEX_HOME` saw `mcpServer/startupStatus/updated` go to `ready`. Every Codex thread, planner turns and
  `codex exec` included (`-c web_search="disabled"`), has Codex's web search off and none of the person's MCP servers.
- **Gates applied once.** Each MCP `tools/call` is read into the surface's entry and arguments (`Surface.called`) and
  performed by the very handler a teagent program's `Call` reaches in an Ask turn: `start_work` and `move_chat` as
  before, `Capability.read` and the turn's standing for the web, scratch confinement (`Projects.Scope`) for the node's
  lookups, and a question's refusal of anything that changes. Rejected: Codex's dynamic tools (`item/tool/call`, an
  experimental API of the app server only, so no other agent could use it), and a second, MCP-only description of the
  tools.
- **No word reading for any transport.** `core/bin/main.ml` sends every chat message to the chat's turn; the Codex
  branch that read questions and opening words is gone. A Codex chat answers, calls `start_work`, `move_chat` or
  `Capabilities.request` like the others.
- **Qwen, or any model behind an OpenAI-compatible endpoint.** The `openai` provider (`configured_model`
  `openai_model { base_url, model }`) posts to `<base_url>/chat/completions` with streaming and usage
  (`Streaming.Chat_completions`); the key is optional (`openai-key` in TeaIDE's config, else `OPENAI_API_KEY`), so
  Ollama or vLLM on the machine need none. From a folder's `.teaide/model.json` it needs the folder's trust, because the
  endpoint is the folder's choice and receives the project's text; the trust card names it. A person's own chat choice
  needs none, as for the other providers.
- **Tests.** `test/pbt/integration/pbt_surface.ml`: MCP lists exactly the calls of teagent's generated modules with
  their schemas; an MCP call reaches the bound call (integration, tool, arguments) a teagent `Call` reaches; an unlisted
  tool reaches nothing; a capability call is gated the same way by either route. `test/pbt/streaming`: any chunking of
  a chat completion stream. `test/e2e/any-model.mjs` runs the same four chats (a general question, a fix in sqlgg, "открой
  sqlgg", a web question with Allow once) on replay, a fake Codex app server that calls TeaIDE's MCP server, and a fake
  OpenAI-compatible endpoint, all from one scenario (`test/e2e/fake-models.mjs`); `model-settings.mjs`'s fake Codex
  starts the worktree request through `node__start_work` over MCP.
- Not yet: a board for the OpenAI-compatible provider on the Model screen (it uses board J's fields: base URL, model,
  key); a `command` agent that speaks MCP itself (qwen-code) runs hosted, its reply read as a program, and does not get
  the MCP server.

## 2026-12-11 · Dictation: the microphone writes text, local first
Decided 2026-12-11: a microphone that attaches an audio player is wrong; as in Cursor, speech becomes text in the
composer that the person edits and sends. Then, after a cloud-first draft, the same as Paseo (its voice docs):
on by default, on this machine by default, the cloud optional.
- **Text at the caret.** `<x-chat-dictation>` (`shell/www/chat-dictation.mjs`) tells the app the press, with what the
  browser can hear with (its own recogniser, a recordable microphone, or neither: feature detection only, no user
  agent) and the draft split at the caret. `Chats.Dictation` is the state (`Silent`, `Preparing`, `Hearing`,
  `Recording` with the take's id once the microphone opens, `Transcribing`, `Unable` with why); the words go between the
  two halves with a space where needed, and a reply for another take is ignored. Typing, sending or another chat ends
  dictation (the take is cancelled). The microphone, Enter or Esc stops it. The audio-attachment path is gone
  (`chat-recorder.mjs`, `microphone.mjs`, the dialog, the `<audio>` thumbnail); file and image attachments stay.
- **Order.** `dictation.prepare` asks the core; `dictation.offered` answers `cloud` (the person set one), `on_device`
  (a recogniser and its model on this machine) or `nothing` (what is missing: a program, or a model). The page records
  for `cloud` and `on_device`, else uses the browser's recogniser if it has one, else shows the line. A browser
  recogniser that refuses service before any word (Brave's `webkitSpeechRecognition` exists but answers `network`) is
  not offered again.
- **Streaming.** `dictation.audio { take, step }`, `step` one of `start`, `chunk { number, pcm }`, `finish { chunks }`,
  `cancel`: the page sends 16 kHz mono 16-bit PCM every 0.5 s (it captures with `getUserMedia` and an `AudioContext`
  and resamples itself, so no codec is needed anywhere). The core (`Dictation.listen`) keeps the chunks by number, so
  order does not matter; once 1.5 s of new audio has come and no transcription is running, it transcribes the take so
  far and sends `dictation.heard { take, text, stage = partial }` (the first 30 s); on `finish` it waits for that run,
  transcribes all chunks and sends `stage = whole`.
- **On this machine.** First NVIDIA Parakeet TDT 0.6B v3 (multilingual, finds the language itself; Russian and English)
  through sherpa-onnx's `sherpa-onnx-offline` (`TEAIDE_SHERPA`, else on `PATH`, `/opt/homebrew/bin`, `/usr/local/bin`)
  with the model folder `TEAIDE_PARAKEET`, else `~/.cache/sherpa-onnx/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8`, else
  `<config>/parakeet/` of the same name (`tokens.txt`, `encoder`/`decoder`/`joiner` `.int8.onnx` or `.onnx`), run per
  clip with `--model-type=nemo_transducer`; its JSON line's `text` is the words. Chosen over a binding (there is no
  OCaml one; a C stub would tie the build to sherpa-onnx's shared libraries on every target) and over
  `sherpa-onnx-offline-websocket-server` (its binary protocol is untested here): the command line is the same on macOS
  and Linux and is tested with a stub. Its cost is loading the model per clip; keeping a server warm is the next step
  if that shows. Then whisper.cpp: `TEAIDE_WHISPER` names a `whisper-cli`-compatible program run per clip; otherwise
  `whisper-server` is started on the first clip (`-l auto`, a free port on 127.0.0.1), polled on `/health` until its
  model loads, kept warm and stopped with the core (`whisper-cli` per clip is ~10 s for large-v3-turbo, almost all
  loading); the model is `TEAIDE_WHISPER_MODEL`, else `~/.cache/whisper/ggml-large-v3-turbo-q5_0.bin`, else the first
  `ggml-*.bin` in `~/.cache/whisper` or `<config>/whisper/`.
- **Cloud, optional.** Used only when the person saves an endpoint as **Dictation** on the Model screen
  (`dictation.configure`; an empty base URL means this machine): `Dictation` posts `multipart/form-data` (`file`,
  `model`, `response_format=json`) to `<base_url>/audio/transcriptions` and reads `{ text }`, which covers OpenAI
  (`gpt-4o-transcribe`, `whisper-1`) and Groq (`whisper-large-v3-turbo`, `https://api.groq.com/openai/v1`). One typed
  setting, `dictation_setting` (`cloud { base_url, model, key }` or `on_device`), kept per person in TeaIDE's config
  (`dictation.json`, the key in `dictation-key`, mode 0600). A saved Groq or OpenAI base URL without a saved key takes
  `GROQ_API_KEY` or `OPENAI_API_KEY`; an API key in the environment alone never sends the voice anywhere.
- **Who.** Dictation runs on the owner's socket (the launch page or a paired phone); a guest's is refused, since it
  spends the owner's machine or key.
- **Protocol.** The schema's generators now accept a message with no fields (`dictation.prepare`).
- **Tests.** `test/pbt/dictation`: a saved endpoint reads back trimmed and wins; an empty base URL means this machine
  and a URL without a scheme changes nothing; whisper.cpp's lines become one line without its `[...]` markers; a take's
  chunks in any order reach a stub Parakeet as one WAV of all of them, partials first and the whole last.
  `test/e2e/dictation.mjs`: with nothing on the machine a fake browser recogniser writes at the caret and without one
  the line says why; a stub whisper.cpp wins over the browser and gets the streamed take; a fake cloud endpoint wins over
  both; never an `<audio>` element.

## 2026-12-12 · H4 milestone 1: the editor surface beside the chat, Changes file by file
Board H4 (Editor.dc.html v3, approved 2026-12-12). A chat opens one editor surface beside it; Changes is the everyday
path for an agent's edits, and the chat→Review route is gone.
- **Opening.** `Edited X` opens X's diff, `Read X` opens X, and the turn's `Changed N files · +a −d` line (⌘⇧G) opens
  Changes on the first undecided file. No question is ever asked. The lines are buttons inside the folded step groups
  too. The last turn's summary shows while the chat works if its changes are still undecided, since a staged diff keeps
  the chat Working until it is ruled.
- **Shape.** `shell/src/Surface.elm` owns the state and no classes; `shell/src/Ui/Editor.elm` draws it (`ed-*` in
  `home.css`). The views walked are `Trail` (`shell/src/Trail.elm`): a non-empty stack of `DiffOf {diff, path}` and
  `FileAt {path, line}`. Opening a view already shown does not push; File | Diff (⌘D) and ←/→ swap the top; Esc pops,
  and popping the last view is the chat. **Back to chat** in the app bar (`Start.WentBackFromEditor`) closes the
  surface from any depth, and Home closes it too. Desk and phone are one model: on a phone the surface is a full-screen
  sheet under the app bar, Accept and Discard sit in the file bar, and the review bar in the Changes panel.
- **Core: a chat's changes and rulings per file.** `agents.changes` (MCP `agents/changes`, a chat source like
  `agents/chat`) answers `chat_changes {session, files: [chat_change]}`; a `chat_change` is `{diff, file, status:
  added|modified|deleted, before, after, standing: undecided|accepted|discarded}`. `diff.file_rule {diff, file, ruling:
  accept|discard}` rules one file and logs `diff.file_ruled`; the diff settles once every file is ruled: accepted with
  the discarded files left out, or rejected when all were discarded. Unknown or already ruled files are refused
  (`diff_file_unknown`, `diff_file_decided`). `Staging.Verdicts.settle` folds the rulings, so a direct `diff.accept`
  (the Review app) also keeps the files already discarded. Accept all and Discard all in Changes send one
  `diff.file_rule` per undecided file. Relayed chats (other projects) relay `diff.file_rule`.
- **Team mode.** `diff.file_rule` needs the Rule right, as `diff.accept` does; it does not go through the judge.
- **Where the work lands.** A goal runs in `.teaide/worktrees/g<N>` and merges onto `teaide/g<N>`, not the main
  folder; the e2e checks that branch.
- **Files and Search** use the window core's `workspace/directory_tree`, `workspace/read_file` and `code/search`, so
  they serve only a chat in this window's main folder; for a linked worktree or another project the panel says why.
  Search reads the files on disk, so staged changes are not found until accepted.
- **Removed.** The chat's Open full diff → Review route and its remembered chat view (`connect.js`); the Review app
  (`view:agents`) stays for the whole queue.
- **Left for milestone 2.** Undo of a ruling (the core cannot take one back yet), Problems and Terminal, syntax colours
  in the diff, the AI lens line, comments on lines, the place switcher, Files and Search for other checkouts, several
  tabs, ⌘P.
- **Tests.** `test/pbt/layout/pbt_trail.ml` interprets `Trail.elm` and `Unified.elm` with teagent: the trail's depth
  follows a stack model, Esc presses to the chat equal the depth, j/k stay in range and undo each other, and hunks
  number lines in order, each holds a change, and applied to the old text give the new one. `test/pbt/verdicts` covers
  the per-file rulings. `test/e2e/changes-surface.mjs` drives a replayed sqlgg fix end to end at 1440 and 390.

## 2026-12-12 · A chat's new worktree by words, no tooling in the thread, a budget for every turn

From a live run: "open sqlgg in a new worktree from fresh master" moved the chat into sqlgg, then the planner narrated
its tooling ("shell is unavailable here", "looking for which Node calls exist") and searched the catalog until it
stalled.

- **`node.chat_worktree {base?, name?}`**, defined once in `core/node/served.ml`, so teagent and MCP alike offer it.
  The chat turn and work turns intercept it like `move_chat`; `Projects.Lookup` parses it into a typed request (base:
  the default branch or a branch git takes; name: after the chat or a branch). It goes down the same path as the
  person's `chat.place` `new_worktree` change: `Ownership.make` fetches first when base names a remote's branch, with
  the person's own git. With no base, the default is origin's HEAD, else origin/main, origin/master, main, master, else
  the branch the main folder is on. With no name, the branch is the chat's title as a slug, with -2, -3 when it is taken.
  The thread shows `Made worktree <branch> — from <base>` (Steps kind `MadeWorktree`, "made N worktrees"), and the
  header shows the worktree.
- **No internals in the thread.** The planner is told it plans and its agents run commands and git, so it never says a
  shell is unavailable; the planner and the parts are told never to narrate their calls. The chat turn names
  Node.chatWorktree beside Node.moveChat. Every prompt says: if no tool does what is needed, say in one sentence what
  is missing and ask.
- **Calls show as lines.** An integration call of a work turn or a chat turn (Node.projects, Git.status…) is a `Used
  <Module.call> — done/failed` line (Steps kind `Used`, "used N tools") with its answer folded under it. Catalog
  searches stay hidden: they are the model looking up its own tools.
- **A budget per turn** (`core/budget`): a turn makes at most 40 calls and 3 catalog searches; a reading call made
  again with no change since is not run ("You already called this…"); the second refused call, or the 40th call, ends
  the turn. An ended turn's next model call gets "say in one or two sentences what you did and what stopped you", and
  a program in that reply is dropped, so the chat ends in words (a planner in a no_work block). Over MCP the spent
  calls answer the same words. Channel and worktree operations do not count.
- **Tests.** `test/pbt/budget`: no call sequence runs past the cap or three searches, and no call runs twice with no
  change between. `test/pbt/projects` reads `chat_worktree` arguments. `test/agents/test_guard.ml` replays a model that
  keeps calling Catalog.search: its turn ends in one sentence. `test/e2e/chat-moves.mjs` asks for a worktree from
  fresh main and checks the fetch, the line and the header.

## 2026-12-12 · Autonomous edits by default
Decision: an agent's edits land on disk at once and the agent never waits for Accept, so people are not worn out by
asking. Staging and waiting stays as an opt-in.
- **Setting.** `Sessions.Settings.edits = Autonomous | Ask_before_changes`, from `"edits"` in `.teaide/agents.json`
  (trusted projects) with the person's `agents.json` over it; default `autonomous`. Config only: there is no settings
  list to put it in yet, and no per-chat `session.set` case, since letting edits land without asking would need the
  same consent as widening `allow`.
- **Writing.** In autonomous mode the agent's `approve` answers Apply at once; its `commit` first writes the project's
  changes into the chat's checkout (`run.root`) through `Staging.Landed.written`, version-checked and all or nothing,
  merged with `git merge-file` where the checkout holds other changes to the file (the person's own edits, or a file
  they discarded earlier). A change that does not merge writes nothing and the agent is told why. Then it logs
  `diff.staged` (the hunks as the checkout took them) and the new `diff.applied {diff, checkout, files: [{file,
  status}]}`, and commits and merges into `teaide/g<N>` as before, so the goal branch keeps the agent's history (a
  discarded file stays on the branch; the checkout is where the work lands).
- **Not waiting.** `diff.applied` takes the diff out of what waits for the person: `Sessions.Standing` (the chat ends
  without Accept; a later merge conflict still waits), the rows' waiting list, notices, and the shell's board
  (`Board.Applied`, so the Review queue does not offer it).
- **Rulings.** `diff.file_rule` on an applied diff: accept only records the ruling; discard restores the file's
  content before the chat's change (`Staging.Landed.ruled` → `carried`, a `Tools.commit` of the inverse change on the
  checkout), refused with `discard_outdated {diff, path}` when the file changed on disk since. Discarding a file also
  rules the later undecided applied changes of the same file in that checkout (they are undone with it); a later kept
  one refuses it. Accept all and Discard all send the files newest first. `diff.accept` on an applied diff settles it
  with nothing written; `diff.return` and `diff.reject` are refused with `diff_on_disk`. Rights are unchanged
  (`diff.file_rule` needs Rule).
- **Left.** Unshown files (binary or too large) are written but not listed, so they cannot be discarded from Changes.
  E2e suites that need an agent's diff to wait (Accept, Return, Reject, the review queue) write `"edits":
  "ask_before_changes"` into their project's `agents.json`: reject, evidence, sessions, mobile, design, plain-repo,
  apps-served, surfaces, agent-first, workspace-pack, workspace-tiled.
- **Tests.** `test/pbt/landed`: for random trees and edit sequences, discarding every file in any order restores the
  tree byte for byte; accepting never writes; a discard after an outside change is refused and writes nothing.
  `test/e2e/changes-surface.mjs`: the edits are on disk before any click, the turn ends without Accept, Discard puts
  `test/cte.sql` back on disk.

## 2026-12-12 · H4 milestone 2: Files and Search follow the chat's checkout

The editor beside a chat read Files and Search from the window's own project, so a chat in a linked worktree or in
another project (the usual case: the home workspace, a chat in sqlgg on its own branch) only said why not.

- **The chat's core reads its checkout.** Three reading tools of the `agents` integration take a chat (`goal` or
  `thread`): `chat_tree` (`chat_tree`: every file as git sees it plus the files the chat's agents added, with their
  folders, a folder right before what it holds, at most 20 000 files and how many more), `chat_file {path}`
  (`chat_file`: a file's text on disk) and `chat_search {query, limit}` (`chat_hits`, the agents' code index of that
  folder, with the chat's undecided and accepted changes read in place of the files on disk). The checkout is the one
  the chat's place names (`Converse.checkout`, the same `placing` the header uses); a vanished folder is the problem
  `checkout_gone`. `core/chat_files` holds it: a path is parsed with `Workspace.Path` against the checkout's real
  folder (never absolute, `..`, out by a link, or into `.git`/`.teaide`'s private state).
- **No new transport.** For a chat of another project the shell relays these three calls with `chat.relay`, like the
  chat's own commands; `Relay.Command` admits exactly them, and the relay hands their `tool.answered`/`tool.refused`
  back to the page. `Agents.found` (the code search over any folder) is now in the interface.
- **The shell** asks the chat's core for all three whatever the route, so the window's main folder is no longer a
  special case; only a General chat says it has no project files. The tree marks M/A/D for every change not
  discarded, as the board does; opening from the chat still lands on the diff.
- **Tests.** `test/pbt/paths`: a checkout answers only regular files under its folder for any path text, links and
  `..` included; its tree lists every added file once, under its folders. `test/e2e/changes-surface.mjs`: a chat in
  beta opened from sqlgg's window lists beta's tree with the changed file marked M, opens `docs/notes.md`, and Search
  finds the changed text.

## 2026-12-12 · Board K milestone 1: the Chat API, Eye Break end to end

Board K (approved desktop v3) lets any widget work with chats. Milestone 1 builds level 2 end to end with Eye Break.

- **Subjects and claims are types.** `core/chat_api` holds the subjects (`chat_subject` in the protocol, read from the action records a chat already keeps), `Seconds` (1 to 60) and `Height` (1 to 240) as smart constructors, where a widget appears, and what it listens to. `App.Chat.t` is the parsed `chat` section of app.json: `Deaf | Listening { events; reading = Blind | Words }`, so `reads` without `listens` cannot be written down; the parser refuses unknown fields, repeated claims and out-of-range numbers.
- **One consent card.** The chat rights are lines of the app's existing `app_rights` consent, not a second card. An app with a chat section does not list the "none" lines (Project files, Commands, Network), so the card reads as the board's three lines. Access is computed from the log (the answer to that consent, or a Store install with the same rights) minus a later `chat.access_removed`; the core says `chat.access_granted` once per change of rights.
- **The kernel withholds words.** The `chat` feed is the only source an app without `listen` may follow (`listen.chat` always passes the ceiling; the data says "no access" until the person allows). `Chat_api.Activity.fed` builds every event a widget gets and adds a turn's words only for `Words`. Property tests: no event a blind widget is fed carries the text, and a cover never lasts longer than the grant.
- **Where a widget shows is the root of its view.** `Chat.appear` wraps the view in `Appear`/`Covering`; the host compares it with the grant on every draw and journals `chat.appeared`/`chat.vanished`; a cover past its seconds is ended by the core. A widget that appears is drawn even when no surface shows it, so its clock runs.
- **Presence comes from the shell.** `chat.present {session}` is sent when the Chats app shows a chat or stops showing one; minutes add up only while a chat is shown. `TEAIDE_CHAT_MINUTE` shortens a minute for tests.
- **Deviations from the board.** The consent's lines are drawn as a list with boxes that are not separately switchable (the grant is the whole card); Apps with access to chats sits at the end of the chat list rather than in a Settings page; the cover's dot moves inside the widget's canvas, not over the whole screen.
- **Dartea.** A lambda parameter shadowing a local function compiled to the outer binding (R-D122); the shell avoids the shadowing.
- **Tests.** `test/pbt/apps`: the chat section round-trips through print and parse, seven kinds of flaw are refused naming a `chat.` field, the words property and the cover property. `examples/apps/eye-break/tests/replay.json` runs in `test_examples`. `test/e2e/chat-api.mjs` (replay, scratch home): Eye Break asks in the thread with the three lines, appears after 20 chat minutes, Start covers the screen with the chat underneath, a tap on Skip does not end it and a hold does, Remove access takes it out.

## 2026-12-12 · Board K milestone 1: level 1, Open with, and the Chat API for LLMs

- **Open with is a person's choice, carried by the log.** The apps that open a subject come with `chat.access_granted` (its `opens`), so the shell lists them only after the person let the app in; "Always open with" is `chat.opener` → `chat.opener_set`, folded per subject. The built-in Editor stays first and is the fallback.
- **The kernel decides what a widget receives.** `chat.open {widget, subject}` is kept per widget (`chat.handed` journals it); the `chat.opened` source gives it to the widget only while its app.json claims that subject and the person's access stands. `listen.chat.opened` passes the ceiling like `listen.chat`.
- **The shell builds the subject** from the change it already shows (checkout, path, before, after, standing), the same record `Chat_api.Subject.of_entry` reads in the core.
- **The tools live in the `agents` integration** (`agents.chat_subjects`, `agents.chat_sample`), not a `chat` integration: an integration's name is an Elm module a widget imports, and `Chat` is the widget library's. The subjects' fields are written once in `Chat_api.Subject` and read by the tool.
- **Deviations from the board.** The menu has no Terminal row and no "Make another widget open this…" yet; the widget beside the chat takes the editor's place rather than a separate pane.
- **Tests.** `examples/apps/tiny-editor/tests/replay.json` feeds `chat.opened`; llms.txt holds it whole. `test/e2e/chat-api.mjs` goes on: Tiny Editor asks with its line, Open with lists Editor then Tiny Editor, Tiny Editor opens the change beside the chat, Always makes a click on the line open it, and the phone shows the menu as a bottom sheet.

## 2026-12-12 · Prompt diet: a turn gets only what it needs

A live run showed every coding turn carrying about 15,700 words of system prompt, 12,700 of them the signatures of 59
modules, most of them demo doubles of integrations nobody had connected (Sentry, Gitlab, Datadog, Stripe, …); the
model then claimed work it had not done and passed over failures.

- **Connected means real.** `Integration.Hub.unconnected` names the integrations of others that are not connected for
  real: a `Demo_double` (its server answers made-up data, the default for 36 of the catalog's integrations) or
  `Not_connected` (off, failed, or waiting for a login or secrets). TeaIDE's own integrations, live ones and those an
  installed app brings are connected.
- **Listed, not removed.** The table keeps every module, so programs that import a demo double still compile (the demo
  worlds' recorded programs import Sentry and Slack). `Agents.listed` swaps teagent's printed listing for one without
  the unconnected integrations and without TeaIDE's modules a turn seldom needs (Ocaml, HttpTools, Design, Web,
  Machines, Machine, Layout, Apps, Store, Queue). It swaps the exact text of `Lang.Calls.source (Os.table os)`, so a
  teagent that prints it another way gets the whole listing as before. A proper way is asked as R-T190. Native chat
  turns (Claude Code over MCP) skip the demo doubles' tools too. Every model gets the same listing.
- **Catalog.search says what is missing.** An answer of `Catalog.search` ends with the unconnected integrations its
  words match, each a demo double (made-up data) or with no calls, and that the person connects one in Integrations.
- **One set of rules, said once.** Parts, planners and chat turns end with the same `standing_rules`: shells run in a
  copy of the checkout (only the project's files come back; worktrees, branches, `.git` and other folders a shell
  changes are thrown away and never reported as done, Node tools do them), say in one sentence when no tool fits,
  where the unlisted modules are, no narration. The part's own text lost what these rules now say ("Integrations are
  modules such as Sentry or Slack", "Write nothing outside your copy"); the planner's lost "git" from what its agents
  run in their copies, which contradicted the rule, and its second no-narration sentence.
- **The planner's briefing reads the goal.** The design workflow skill (about 1,000 words) was inlined into every
  planner turn, because its evidence was read from the planner's own instructions ("a widget, a panel, a view, a
  layout, a theme"). It now reads the person's goal.
- **Measured** with `node test/eval/prompt-words.mjs [build] [scratch]` (a core on a one-file OCaml fixture with the
  catalog's default integrations and a stand-in model, no tokens), in words:

  | Section | Part before | Part after | Planner before | Planner after |
  | --- | ---: | ---: | ---: | ---: |
  | Repository map | 96 | 96 | 96 | 96 |
  | teagent instructions (84 of them "From a shell") | 1,463 | 1,463 | 1,463 | 1,463 |
  | Module signatures | 12,173 | 1,541 | 12,127 | 1,495 |
  | Examples, skills and briefing | 638 | 638 | 1,670 | 638 |
  | TeaIDE's task text | 180 | 218 | 611 | 673 |
  | Total | 14,550 | 3,956 | 15,967 | 4,365 |

  The task text grew by the shell rule. On a real repository the map is about 1,500 words, as before.
- **Tests.** `test/pbt/core/pbt_listing`: for any set of call modules and any unlisted names, the unlisted modules'
  signatures leave the prompt, every other module and the text around the listing stay; with nothing unlisted, or on a
  prompt without teagent's listing, the text is unchanged.

## 2026-12-12 · Review or trust a chat's edits (board H4 v4)
The maintainer read the blue Accept as "is it waiting for Accept?" while autonomous edits are on disk already. Changes now
asks once per chat.
- **Protocol.** `chat.edits_choose {session, choice}` with `edits_choice = review_each | trust_chat | trust_all`, logged
  as `chat.edits_chosen` in the log of the core that holds the chat (relayed like `diff.file_rule`; needs Rule). The
  `agents.changes` answer (`chat_changes`) gains `review : edits_review = asked | file_by_file | trusted_chat |
  trusted_all`, resolved by the core, so every window watching the source sees a choice at once (the log grows) or
  within the watcher's three seconds (another project's core reading the person's config).
- **Where it lives.** A chat's own choice is its newest `chat.edits_chosen` of `review_each` or `trust_chat`;
  `trust_all` is the person's: `"edits_trust": "all_chats"` written into `<config>/agents.json` (`TEAIDE_CONFIG`),
  every other key kept, written next to it and renamed; a file that is not a JSON object is refused with
  `settings_unwritable` and left alone. `Sessions.Oversight.review`: the chat's choice, then the person's, then ask;
  `ask_before_changes` is always `file_by_file`. A chat moved to another project leaves its own choice behind in the
  old log and falls back to the person's.
- **Shell.** `Surface.Context.review` drives the strip (`Ui.Editor.trust`), rows with Discard alone
  (`Ui.Editor.Discarding`; an accepted file shows none, since the core refuses to discard it), the trusted review bar
  (`Ui.Editor.Trusting`, Review each) and the subtitle; ← → walk the listed files in either mode.
- **Sticky lines.** The File view's pinned lines used to be absolutely placed over the scroller and hid the lines
  under them (lines 3–5 of `sqlgg_stmt_cache.ml` under two pinned lines). They are now a block above the scroller in
  `.cm-editor`'s column, so the scroller gives up their height (CodeMirror's resize observer re-measures it), and they
  are the enclosing lines of the first line in view, so every pinned line is already scrolled out. The rows' count
  changes only with the scroll position, never with their own height, so the pin cannot oscillate.
- **Tests.** `test/pbt/sessions/pbt_oversight`: the precedence against a model for any log of choices in two chats
  (read back through JSON) with either edits setting and person choice; Trust all chats never changes a chat's own
  choice; Trust all chats over any `agents.json` reads back as trusted with every other key and the session settings
  kept, and a file that is not an object is left byte for byte. `test/e2e/changes-surface.mjs`: the strip, Trust this
  chat (no Accept, trusted subtitle and bar) and Review each bringing Accept back, Trust all chats in another
  project's chat seen by a second window and the phone's file bar, kept across a reload and applied to a new chat;
  and in a long nested file scrolled by two and a half lines, lines 1 and 2 are pinned, end where the scroller starts,
  and line 3 is the first line under them.

## 2026-12-12 · Cloud v0: one person, their devices, a blind relay
What was built and the threat model are in `docs/cloud.md`; how to run it is in `docs/dev.md`.
- **One account, no fake users.** This is the maintainer's call. A fresh server's first sign-in creates the account. Any other name is refused with `one_account_only`, and the schema refuses a second account too (`account.slot CHECK (slot = 1)`). Sign-in is a pseudo `Identity.Dev name` for local testing. `Identity` stays a variant so that OAuth providers can join it.
- **SQL in `.sql` files, generated by sqlgg.**
  - All of the server's SQL is in `cloud/server/sql/{schema,queries}.sql`.
  - A dune rule runs `sqlgg -gen caml -dialect sqlite` to make `cloud_sql.ml`. The store applies it as `Cloud_sql.Make (Sqlgg_sqlite3)`.
  - `test/pbt/cloud/no_raw_sql` fails the build if hand-written server code calls `Sqlite3.exec`, `prepare` and similar, or holds SQL text.
  - sqlgg quirks:
    - `LIMIT 1` makes a query return an option.
    - Query names take an `add_` prefix, because sqlgg names DDL functions `create_<table>`.
    - Foreign keys are table-level `FOREIGN KEY` clauses, because sqlgg cannot parse an inline `REFERENCES`.
    - They are not enforced yet, because sqlgg cannot parse `PRAGMA` either.
- **Licences.** We ship and link nothing copyleft, with one exception to settle.
  - sqlgg's generator is GPL-2.0. It runs only at build time and is never vendored. Its output is our code.
  - At run time we link only sqlgg's `impl/ocaml` traits and SQLite binding (`sqlgg.traits`, `sqlgg.sqlite3`), which are under `impl/UNLICENSE` (public domain).
  - `sqlgg.traits` requires `sqlgg.json_path`, which sits outside `impl/`. Settled by the maintainer (2026-12-12): we use it as it is. Its authors (the maintainer and one other contributor) are fine with that use, and sqlgg itself is not changed.
  - Dream pulls in LGPL libraries that carry the OCaml linking exception (caqti, ssl, lwt_ssl, zarith). That is allowed for static linking. OpenSSL and SQLite are linked dynamically.
  - The `kdf` package (HKDF) is BSD-2-Clause.
- **No Melange for the wire, for now.** `cloud/wire` is native, with Yojson, `Unix.inet_addr` and base64. In v0 both ends of every message are OCaml: the server and the `teaide` cores. The shell is Elm, and Melange is used only for custom elements (`elements/`, `core/layout/geometry`). The phone's browser will need the codecs when it talks to the cloud itself, with WebCrypto. They will then go to Elm, or `cloud/wire` will get `(modes native melange)` with its own JSON layer.
- **Dream loses back-to-back WebSocket messages.** With Dream 1.0.0 (httpun-ws), a burst of text frames from a client arrives only in part. Of 200 frames that Node's WebSocket sent at once, 119 arrived; sent 3 ms apart, all 200 arrived. So on `/link` a device sends one batch and waits for `taken` before sending the next. The relay now passes six page loads in a row and a `/ws` upgrade, where it used to stall after two.
- **Tests.**
  - `test/pbt/cloud/pbt_cloud_wire`: every codec survives JSON text; sessions read back as their own kind; names parse only within their bounds; any JSON gives a typed error, never an exception.
  - `test/pbt/cloud/pbt_cloud_store`: random sign-ins, enrolments, revocations and proofs (honest, another key's, replayed, for an unknown device) against a model, on a temporary SQLite database. A second account is never created. Exactly the live devices are listed, and no other account has any. A revoked device's session never authenticates.
  - `test/pbt/cloud/pbt_cloud_relay`:
    - The hub sends a frame only to the other end of its stream and never to a link that has left. Revoking a device drops all of its links. This property found that `Hub.revoked` sent presence to the revoked device's other links just before dropping them; it now removes them all first.
    - Seal and unseal round-trip. Tampered, replayed, reordered and foreign frames never open.
    - No plaintext of 8 octets or more passes through the hub.
    - The relay never carries more than the burst plus the rate over the time that passed.
  - `test/e2e/cloud.mjs`: a server and two cores (19 checks).
- **puppetx** gained `Systemd.service ?writable` (`ReadWritePaths=`) and `?listens` (a `Listens` claim, so firewall policies see the daemon's port). Both are on its branch `systemd-writable-paths`, which is not pushed.

## 2026-12-13 · Home is the only interface; the old one is deleted
Decided 2026-12-13: the old interface is not supported at all and is deleted; only the OS view stays.
- **Gone from the shell:** the built-in screens (side nav, the Code screen, the header's command line, the old Inbox, Board, Gallery and Projects screens), the old Mobile arrangement, `?theme=g10`, the Switch workspace commands, and the arrangement machinery only the old packs used (`Tiles`, `Tiling`, `Placement`, `Presets`, `Mobile`, `Diffing`, `Incoming`, `leader.js`, `mobile.css`, the `x-people` presence element). The theme is g100 everywhere.
- **Gone from the packs:** `packs/classic-ide`, `packs/tiled` and `packs/tiles`. The nine widgets Home shows (`IdeAgents`, `IdeReview`, `IdeExplorer`, `IdeSearch`, `IdeSourceControl`, `IdeDebugger`, `IdeTimeline`, `IdeWidgets`, `IdeIntegrations`) moved into `packs/home` under their names, since picks and layers name them. The core starts `home` alone; an old `?workspace=` value opens Home.
- **Kept:** every capability (collaboration, the review queue, agents, terminals, debugging, source control, widgets, integrations) and every protocol message. The shell still uses all 229 messages it used before, so the API parity baseline stays at 223.
- **Tests:** the e2e suites that drove the old chrome (70 of them, with `chrome.mjs`) and the layout property tests of the deleted modules are deleted. The Home suites stay: `workspace-home`, `devices`, `pwa`, `chats-window`, `changes-surface`, the chat suites and `store-mcp`, whose phone half now runs on Home. Suites that covered capabilities through the old chrome (agents, maker, sessions, terminal, debug, scm, editor, collab, team, store, a11y, the geometry sweep) are to be rebuilt over Home.
- **Law 0** fell from 3451 to 2344 (own-class 1051 → 718, div 475 → 319, span 304 → 213, css 1601 → 1080, style 20 → 14).
- The old mock-ups stay as the record.

## 2026-12-13 · Your devices: one device per key, one card per question, a project's copy of a shipped pack
The maintainer opened a clone of TeaIDE's own repo, so `packs/home/devices` loaded as a project pack and every sign-in asked on a card. Each press queued another sign-in and another card ("+8 more"), each answered sign-in enrolled a new device (`<name> 2` … `6`), and Revoke waited unseen behind the sign-in cards.
- **One device per key.** The server answers an enrolment whose signing key a live device of the account already has with that device, under its own name. A core signs in again with the keys `cloud.json` keeps, and signs in once at a time (sign-ins running together each made fresh keys before any wrote `cloud.json`). `<name> 2` is only for a name held by a device with other keys.
- **One card per question.** A widget's question identical to one of its cards still open (same call, same steering) waits on that card instead of adding one; the answer settles every call that asked it, and a different call's card waits behind it untouched.
- **The widget says what waits.** `Cloud.waiting` lists the widget's cloud calls waiting on a card; Your devices sends a call once while it is pending ("Signing in…", "Revoking…"), says "Waiting for your answer…" while its card is open, and drops a revoked row as soon as the revoke succeeds.
- **A project's copy of a shipped pack is Shipped only when it is the same bytes.** A widget of a project's `packs/<pack>` whose `app.json` and Elm files (or single file) equal the shipped pack's widget of the same pack and name gets `Shipped`, so a clean checkout of TeaIDE's repo behaves like TeaIDE. A copy changed by one byte, or any folder that only has the name (a stranger's `packs/home`), stays `Foreign` and asks: the same bytes are the same program TeaIDE ships, so no trust is gained that TeaIDE did not already give.
- **Rights come from provenance, never from app.json's words.** An app runs with its rights without a card only when it is Shipped (the same bytes as a shipped app), when the person already agreed to exactly these rights, or when they press Allow. `"author": "teaide"` (or the owner's handle) in a project's app.json earns nothing: anyone can write it. The author shown on the card is only a word (`Widgets.Rights`; a property test in `test/pbt/apps` tries app.json and Elm variants under every provenance).

## 2026-12-13 · The harness: runtimes used natively, TeaIDE around them
Decided 2026-12-13: take what is ready, build what is not; TeaIDE provides code organisation and the rest as the harness. The decision and its map are in [`docs/harness.md`](harness.md); the explainer is [`docs/design/harness.html`](design/harness.html).
- **Native runtimes.** Claude Code, the Codex app server and ACP agents keep their own sessions, resume, fork, compaction, subagents and steering. TeaIDE stops flattening the conversation into every turn: today Claude runs as `claude -p --tools "" --no-session-persistence`, and Codex runs one ephemeral thread per turn.
- **One rule for hands.** A runtime's own file and shell tools are off. TeaIDE's MCP server, performed by the owner's teagent handler under a job per agent and lane, is its only tool. When the model runs on the payer's machine, that MCP stream is relayed over the room's encrypted channel.
- **Ours:** lanes and checkpoints, the plan with leases, rooms, roles and one-chat scope, the queue with authors, agent-to-agent messages, consent, the journal, the spend ledger per person, out-of-credit handoff, replay tapes. Hosted models (API, OpenAI-compatible, replay) keep teagent's loop.
- **Order:** Codex threads made persistent; then Claude Code native; one tool surface; lanes; the relay; ACP; spend and handoff; tapes. New teagent request: R-T192, teagent's MCP server served by the host.


## 2026-12-13 · A brought agent's commits belong to its owner

A commit made by Asya's agent on Greg's computer has Asya as author and committer, and carries her signature. Her TeaIDE signs it remotely, so her key never leaves her device. Trailers record the host and the agent. The push stays Greg's decision. Details are in [git.md](git.md).

## 2026-12-14 · The secrets check and guest redaction

Board L's "Invite, secrets check" (M1) is built, with the redaction it promises behind it ("Asya sees [redacted]").
- **One reader, one function.** `Team.Veil` knows the project's secrets: files of secrets by name and token shapes in every text file, rescanned at most every 30 seconds, plus the values the integrations hold. `Veil.drawn Guest` maps every string a guest's bytes carry through `Chat.Redaction.hidden`; it runs at the guest's `/ws`, the collab feed and the brought relay's `down`. The owner's reader is `Owner`, and nothing changes for him.
- **The placeholder is `[redacted]`,** the board's word and `Chat.Redaction`'s, so a guest and a shared thread read the same.
- **Refusal, not redaction, where bytes cannot be read.** Yjs documents are binary, so a guest's collab document of a file of secrets, or of a file with findings, is refused (`hidden_from_guests`), as are file opens, saves, watches and comments on them. A brought agent's `lane.read` of one is refused in words.
- **Show lists, nothing more.** The board's only action is Show; every finding is always hidden from guests, so there is no "share anyway". Show lists each finding under the line.
- **Data, not a command.** The check is a live source (`people.secrets`, under the People right to invite) that the sheet listens to, for this chat and for the project, so it is there before the owner presses anything.
- **Our own patterns.** No third-party secret list is used.

## 2026-12-14 · The shared browser and point and explain

Boards I and I phone are built. The browser is the project's own Chromium, one profile per project in the app's data folder, driven over CDP by the core.
- **Frames are asked for, not pushed.** `browser.look {after}` answers with the next screencast frame (a JPEG data URL) once there is one newer than `after`; the shell asks again as each lands. A slow client gets fewer frames, never a backlog, and a widget reads the page the same way.
- **One command set for every hand.** The shell, widgets (`Browse.elm`) and MCP clients use the same `browser.*` commands; the agent's own selector tools (read, click, type, screenshot, console, network) and its open sit behind the Browser capability, asked per origin as "Allow for this goal".
- **A pin is a chat message.** `browser.pin` sends the person's words to the chat with the pick as two attachments: `pin-N.json` (selector, trimmed HTML, the computed styles that matter, the source when the dev server tells it, the box and the page) and `pin-N.png` (the crop), which the model receives as an image part. The pin is journaled (`browser.pinned`) and stays on the page as a numbered mark until its author or the agent that fixed it resolves it.
- **Fit: the page takes the window's size**. It was always 960 × 600, small in the middle of the app. Now the
  desktop app measures its stage and sends `browser.fit {width, height}`, so the page is laid out for that window and
  drawn at 1:1. There is one page, so the last desktop to open the app or change its size sets it, and everyone else
  sees it scaled into theirs; a phone and a guest never change it. `Browse.Viewport` keeps the size between 320 × 240 and 2560 × 1600.
- **The browser on screen is the chat's project's** (a page opened from General showed as `about:blank` in
  another project's window). Each project has its own Chrome, so the live panel and the app send `browser.*` to the core
  of the open chat's project through `chat.relay`; the relay marks the frames with their project, and the shell drops
  a frame of a project it has left. Pins are read with `browser.pins`, asked again when a frame's `pins` count
  changes, instead of from this window's log, which never had another project's.
- **Scrolling never queues**. A trackpad's 360 events in 20 s each waited for
  Chrome on the chat's socket, and the next frame's request waited behind them. `Browse.Hand` joins scrolls and moves
  while Chrome is busy, a relayed browser command no longer runs `git` to see whether the project needs a model, a message from Chrome is parsed once when it is whole instead of again with every piece of it, the queue keeps presses and keys in order, and browser commands answer without holding the socket. The
  screencast can drop the last frame of a burst, so the page takes one picture when the hand rests.
- **A click on the page takes the keyboard**. The window cancelled
  `pointerdown`, which also cancels the focus, so the page showed a caret and the keys went elsewhere. A key the page
  has no use for (Shift, a dead key) types nothing, and Ctrl and ⌘ chords stay with the window.
- **The clipboard is the person's, not the page's computer's.** `<x-page-hand>` over the picture hears ⌘C, ⌘X, ⌘V, ⌘A
  and ⌘Z. `browser.copy` answers what is selected, never from a password field, and the window puts it on its own
  clipboard; a paste goes as typed text, so Chrome undoes it together with the edits right before it.
- **Chrome starts with the first page,** not with the first look: an open window alone no longer runs one.
- **Marks follow their elements.** A new size or a scroll moves what was pinned, so each frame carries `marks`, where
  the open pins' elements are now, found again by their selectors; a pin whose element is gone has no mark.
- **Room colours mark whose.** Pointers, outlines and pins carry the person's room colour and name; guests get page frames and logs only through `Team.Veil.drawn Guest`.

## 2026-12-14 · D112 amended 2026-12-14: Always for read-only shell programs, per program, per project

Decided 2026-12-14: the Always button is always on the card, for every command. A
terminal card offered only Allow once, Deny and Review. It now always offers Always too, bound the way Claude Code's
"don't ask again for `cat` commands in this project" is.
- **A typed parse, not a check** (`core/shell_grant`, `Shell_grant.of_command`). A command in the plain shell it
  follows (words, quotes, assignments, redirects, joined by `|`, `;`, `&&`, `||` and newlines) is one of two things:
  - `Programs`: every simple command is a read-only program, with no assignment and no redirect but to `/dev/null`, a
    descriptor or from a file. The list: `ls`, `cat`, `head`, `tail`, `grep`, `rg`, `find`, `wc`, `sort`, `uniq`,
    `diff`, `git status|log|diff|show|branch`, `pwd`, `echo`, `which`, `file`, `stat`, `tree`, `jq`, `sed`, `awk`.
    Each is read for the flags that would make it write or run something: `find -exec/-delete/-fprint`, `sed -i` and
    its `w`/`e` commands and flags, `awk` with `system`, `|`, `>` or `@`, `sort -o`, `tree -o/-R`, `file -C`,
    `uniq` with an output file (`uniq - out` too), `rg --pre`, `git --output/--ext-diff`, `git branch` with a name. A
    long flag counts in any abbreviation (`sort --outp=f`). Unquoted globs are allowed only where a file name cannot turn into such a flag.
  - `Exact`: anything else (writes, `rm`/`mv`/`cp`, network, interpreters, `sudo`, package managers, `$(…)`,
    backquotes, subshells, here-documents). Always binds to that command, spelled canonically when the parse reads
    it (spaces and quoting do not matter, meaning does), else to its exact text. `rm build/x.o` always-allowed never
    allows `rm -rf /`.
- **The card.** "Always allow cat" (or "Always allow cat, grep" for a pipe), else "Always allow this command", in the
  places Always already had (after Allow once in the banner and the pill, as the ghost press in the Review sheet).
  The core sends the binding with the card (`consent.asked.binds`), so the shell does not parse shell.
- **The grant.** Per project: the log is the project's, and a shell Always answers any later call of the project's
  own agents and widgets whose programs were all granted (by one Always or several), or which is the same command. It
  is taken back with `consent.revoke` (`teaide permit c42 revoke`), logged as a second answer to that card,
  `consent.answered` with the grant `revoked`, which ends any Always. A new event would have been a message only the
  shell follows (the API parity ratchet). Not built: a list of the standing grants with Revoke in the UI, which waits
  for a board (Settings › Projects has none).
- **Rooms.** A lane's command (`lane.run`, a guest's brought agent or the room's agent) is asked as TeaIDE, never
  answered from the owner's Always, and its card still has none: the room's rule (`Asks me`, `Asks its owner`,
  `Allowed in its lane`) decides, so no guest's rights widen. A steered call still has no Always and asks every time.
- **Not done: "Allow for this chat".** A session-scoped grant needs a scope the grant model does not have for widgets
  and lane runs; an agent's "Always for this goal" is the nearest. Skipped.
- **Tests.** `pbt_shell_grant`: generated commands mixing read-only programs and forbidden parts, with every quoting
  style, pipes and substitutions, are bound per program only when made of read-only programs, and then to exactly
  those; an Always for `cat` never lets `rm`, a write or another program through; an exact grant never answers a
  different command and answers the same command however spaced or quoted; a program grant is offered only for the
  list; parse, print, parse is stable. `pbt_log`: the grant answers later calls of agents and widgets in the
  project, never a lane run, a steered call or after Revoke. `workspace-home.mjs`: the card offers Always allow cat,
  pressing it runs, a second `cat` runs with no card, and `rm` still asks with Always allow this command.

## 2026-12-14 · Board K, the running widgets: Eye Break leaves the thread for the bar

The maintainer found the Eye Break card dull: no chosen interval, and a card in every chat that had nothing to ask. The
new states of board K (approved 2026-12-14, desktop and phone) put a running widget in the app bar.

- **Two rights, and neither says where the person is.** `bar.knows: ["time.active"]` is the person's time in TeaIDE;
  `bar.shows: "above"` is showing above any app. A window says `person.active` every ten seconds while it has the
  focus and was touched in the last five minutes. The core counts the time between two words, at most 20 seconds, so a
  closed lid or a lost window adds nothing and two devices at once do not count twice (`Chat_api.Stay`).
- **The countdown is a moment, not a tick.** The source gives the widget "until this moment" while the person is here
  and "so much left" while they are not, so a running clock costs no messages; `<x-clock>` moves the digits on the
  screen. A widget names its round in the source (`bar.countdown:2:1200`), so a new round needs no command.
- **The root of the view says whether it waits or asks**, as `Chat.appear` does for the chats: `Bar.waits` and
  `Bar.asks` carry data (heading, words, answers), not a drawing, so the shell draws the same question as the card in
  the thread, the banner, the popover and the pill, each as the board has it.
- **The consent's title comes from the right** (`app_rights.reach`): "asks to remind you", "asks to sit in the bar",
  "asks to come into your chats".
- **Apps with access to chats moved from the chat list to Settings → Chats.** Remove from the bar hides a widget
  everywhere and keeps its access; the way back is there too.
- **A widget and an agent can do the same** (the API parity ratchet): the host module `Bars` (`Bars.place`, rights
  `"bars": "acts"`) and the MCP tool `bars__place`. It is apart from `Bar`, whose widgets need no host call.
- **Beside a system card.** A system decision keeps its place at the top; the reminder comes under it in an app and
  beside it on the home screen.
- **Not built**: the board's Change link (a grant is changed by removing the access and allowing again) and an item on the desktop's home screen, which has no app bar and no board for it. A countdown
  starts again with the core.
- **Tests.** `pbt_apps`: the `bar` section round-trips, the bar shows only what was granted, and a model of the
  person's time (gaps shorter and longer than a lease) holds the countdown's moment, its stand and its end.
  `chat-api.mjs` walks it on a desktop and a phone.

## 2026-12-14 · jsonkit: JSON codecs derived from the types, the first one

The maintainer asked to take JSON codecs and JSON Schema from the types with `jsonkit` (opam, MPL-2.0, never vendored)
instead of writing them by hand. The first step is `Projects.Ownership.made`, a record of the places journal.

- **The form.** New variants are `[@@compact_variants]` with `[@name]` on every constructor: `"quiet"` and
  `["cover", {"seconds": 20}]`, the form teagent writes. A type that derives `json` and `jsonschema` takes the shared
  attributes (`[@name]`, not `[@json.name]`). What is already written as `{"tag": …}` (the protocol, the journals)
  keeps its form and its hand-written or generated codec.
- **One reader, `Derived.read`.** jsonkit reads `Yojson.Basic` and raises; the core speaks `Yojson.Safe` and answers a
  `result`. `Derived.read` turns one into the other. Its fault carries no words of the data: jsonkit's message quotes
  the value, which may be a token.
- **The protocol.** The ppx calls `t_of_json` for a field of type `t` and has no attribute for another function. So the
  generator names the readers that answer a `result` `t_parsed` (`Protocol.session_ref_parsed`), and `t_of_json` is
  what a derived codec calls. `t_to_json` is written so that it fits both `Yojson.Basic` and `Yojson.Safe`, except for
  a type that carries raw JSON.
- **What to watch.** An `option` field is required unless it has `[@option]`; an unknown field is ignored unless the
  type has `[@@disallow_extra_fields]`; `1.0` is not an int, and an int too large for OCaml is refused. A module moves
  only with a property that what was written before reads the same.
- **Dependencies.** `teaide.opam` now also names what the core used without saying so (opentelemetry, mtime, trace,
  ocurl, ambient-context-lwt). jsonkit needs ppxlib 0.38 or newer. TeaIDE, its Dartea and its teagent build with 0.39.

## 2026-12-14 · Every JSON is derived; teagent at `5d7d2c6`

The maintainer's rule: all JSON through jsonkit's deriving, and everything a model sees through `[@@deriving jsonschema]`.
It is in `AGENTS.md`; the hand-written codecs move over module by module.

- **Unions reach agents as types.** `Integration.Bridge` passes `anyOf`, `oneOf` and `$ref` of a tool's argument to
  teagent with their definitions, so a derived variant is an Elm type in the agent's program (`Quiet`,
  `Cover { seconds = 20 }`) instead of JSON in a string. A property sends random values through: OCaml type, its
  schema, the Elm call, the JSON, the derived reader. A plain `object` argument stays JSON text, because recorded
  programs write it so. A type that refers to itself stays text inside.
- **The daemons' file protocol is derived** (`Node.Files`), so a machine's answers are written as
  `["Read", "a.txt"]`. `Control.version` is 2: two daemons of different versions say `binary_mismatch`.
- **Files under a mount are text from outside.** teagent says so for every served root (R-T184), and `Consent.steering`
  follows: a changing call after a file of a machine or an app was read is asked each time, and the card names the
  file. `Servers.Mounts.outside` leaves out what the core itself keeps (`/ui`).
- **`Scheme.Run` is refused** (`Unsupported`) until a machine's shell is built (R-T186).
- **A tool is one derived type.** `Integration.Hub.typed` takes the type's schema and reader (`Derived.arguments`): the
  model reads the schema, the reader refuses what does not fit with `malformed_arguments` and the reason, and the tool's
  code gets the typed value. An optional argument is `[@option]`, its words `[@description]`. The shared browser's tools
  moved first. Checked by listing all 323 tools over MCP before and after: the same, but for a `default` now said.
- **All the tools the core hosts are derived now**, with their answers and refusals. `layout`'s `form` and `changes` wait:
  they take `Protocol` types, which have no schema. A project's own commands keep the schema their `commands.json` says.
  - A closed set of words is a variant, so an agent's program names it: `Node.startWork { work = Just Node.New }`,
    `Design.search`'s `Design.Ux`. `Derived.One_of` makes one from a list a program already has (`Self.Ref.kinds`). The
    Elm generator numbers a constructor two sets of one module share (`Agents.Shared2`).
  - `Derived.Words` is a text that is not blank; `Derived.Foreign` is JSON passed on as it came.
  - `Integration.Offer` is a family of tools read as one call type, by the hub and by an agent's own turn alike: a room's
    and a lane's tools, the lookups of `node`, the self map.
  - A reader is stricter than the hand-written one was: a number sent as text, or a word outside its set, is
    `malformed_arguments`, where it was read, left out or refused under a code of its own.


## 2026-12-14 · One form for variants, everywhere, in one step

The maintainer's answer about JSON: the catch is how variants are written, and everything moves to one form at once. A
variant is jsonkit's compact form in the protocol, the journals, the saved files, the widgets, the MCP tools and the
tests: `"quiet"` without a payload, `["cover", {"seconds": 20}]` with fields, `["text", "hi"]` with one value.
`{"tag": "cover", "seconds": 20}` is gone. This replaces "what is already written keeps its form" above.

- **The protocol's OCaml types derive their codecs and schemas** (`protocol/schema/ocaml_out.ml` writes the types and
  `[@@deriving json, jsonschema]`, no codecs of its own). The envelopes keep their shape: an event is
  `{seq, ts, session, kind, payload}`, a command `{kind, payload}`, a reply `{"reply": {kind, payload}}`. A field that
  may be missing reads `None` and is written as `null`. `Protocol.x_name` is a case's word alone, so nothing takes JSON
  apart to learn it.
- **The Elm side is generated from the same schema**; `Protocol.constructorDecoder` in the shell and `Feed.constructor` in
  the widget library read a case's name for a reader that needs only that.
- **MCP tools take the derived schemas** (`Protocol.command_payloads`), so a variant is `anyOf` words and pairs.
  `layout`'s `form` and `changes` have their whole schema now. Of 323 tools 24 arguments read differently, all variants.
- **The core's own formats are derived types too:** chat, work and access events, author, places, project listings, the last
  good stack, arrangements, the wire of a brought agent, the errors of `core/integration`. The arranger's answer to the
  model is `{say, ops}` with the ops as the protocol writes them.
- **Files of before are converted once.** `core/older` follows `Protocol_schema` type by type, so a record's own field
  called `tag` and JSON that is not ours stay as they are. A store tries today's reader; a value it refuses is converted
  and read again; if any was, the file is written anew at once and the old one stays beside it as
  `NAME.before-variants`. A line neither reader takes is handled as before (`Log` sets it aside).
  - **Sheets shared through git** (chat threads, work events, access requests) and the inbox are converted on every
    reading and not rewritten for it: that would change every line in everybody's clone. A sheet takes today's form when
    something new is said in it, because the store writes a sheet whole, as it always did. A colleague with an older
    TeaIDE does not see lines of today's form, and their store leaves them out of a sheet it writes, so a team updates
    together.
  - **`.teaide/model.json` of a folder that is not trusted** is converted in memory only.
  - **Ids made from a text stay.** A Jira import names an event by the digest of its JSON, so the digest is taken of the form
    of before (`Older.before`): importing the same export again still adds nothing.
  - **Evidence packs made before still verify.** They hold the SHA-256 of journal lines; `Evidence.Pack.verify` checks the
    lines as they are, then as they were (`Older.event_before` gives every line back byte for byte).
- **Redaction follows the schema.** Keys called `tag` used to be left alone; now the constructor's place in
  `Event.Line.t_jsonschema` is, with the ULIDs. Every other string is scrubbed, also one that reads like a constructor.
- **`Control.version` is 3:** daemons of different versions say `binary_mismatch`. The wire of a brought agent has no version
  of its own.
- **What keeps a `tag`:** what others define (Sentry, Web Notifications), a record's own field (`browser_outline`,
  `browser_hit`, a pin), and the `git` integration's `texts`, an answer described by `Integration.Answer`, which has
  records and words but no variants.
- **Checks.** Properties: every named type of the protocol and every event, written the old way and converted, is today's
  JSON byte for byte, and today's stays as it is (`test/pbt/core/pbt_protocol.ml`); the same for the core's own formats,
  and a second opening of a store converts nothing (`test/pbt/older`). `test/agents/sqlgg-g71.jsonl`, a real journal of
  before, is read through the converter.

## 2026-12-18 · Waiting for you on Home's first page

Page 1 of Home is no longer empty by default. On a calm Home it is the prompt over the first screen of widgets, Waiting for you first ([board M](design/mockups/Waiting.dc.html)'s Home, at 1440 and 390). It stays optional: words remove or move the tile like any other. A pending decision or nudge still makes page 1 the prompt alone with the card rising (boards F and G), and with no widgets page 1 is the prompt alone. The page the person turned to is kept as page 1 or the n-th screen of widgets (`Springboard.turned`, `Springboard.shown`), so page 1 coming or going never moves them to other content. Board M's prompt is as wide as the grid, so while page 1 is the widgets G's banner sits at 140 px on every width, as it already did below 1360, and covers no control.

## 2026-12-18 · The cloud server records over OTLP, with the core's library and nothing secret

- **One telemetry stack.** `teaide-cloud` records through `core/telemetry` (`trace`, `opentelemetry` 0.91.1 and its
  ocurl exporter, all already linked into the core), not a second setup. `Telemetry.start` and the new
  `Telemetry.Server.start` share one `record` (SDK, sampling collector, GC ticker, flush at exit); a server has no file
  sink and exports every metric series every 10 s instead of only the moved ones, so a quiet server's gauges never go
  stale in a backend. `Telemetry.stop` drains the queue within 2 s; SIGTERM calls it before `_exit`.
- **Off unless an endpoint is set.** No `OTEL_EXPORTER_OTLP_ENDPOINT`, no telemetry. `--telemetry FILE` reads `OTEL_*`
  lines for the variables the environment leaves unset, so the hosted unit gets its endpoint and key from a file placed by
  hand (`site.exe --telemetry`, `Placed.file` 0600), like the sign-in config. puppetx's systemd unit has no
  `EnvironmentFile=` (it would need new Rocq proofs of what systemd reads), so the server reads the file itself.
- **Spans per route template**, sign-in steps, enrolment, device sessions, SQLite operations and relay open/close; frames
  are only counted. A request's `traceparent` is followed only when its caller records the trace (`Span.Incoming`):
  otherwise the server starts its own, so a caller cannot switch the server's tracing off. A core sends `traceparent`
  only from a span it records (`Telemetry.Context.recorded`), so a sign-in from the shell is one trace across both.
- **Privacy by construction and by test.** Attributes are routes, outcomes, providers, fixed failure reasons and the
  random account and device ids; free-form reports (a provider's error text, SQLite's message) stay in stderr. The
  property test drives every fake provider with generated people, client secrets, names and frames and looks for each
  secret in every exported protobuf body. The fake providers moved into `test/pbt/cloud/fake_idp.ml`, shared by both tests.
- **Backend:** Grafana Cloud's free tier (all three signals over OTLP/HTTP), Honeycomb's free plan as the alternative;
  nothing of either is linked in.

## 2026-12-18 · CI and releases on GitHub Actions

Asked by the maintainer: CI on every push, releases from a tag, and the cloud's deploy, on GitHub Actions
(`docs/release.md`, "CI and releases").

- **Every shipped platform runs the gates.** Linux amd64, Linux arm64 and macOS on Apple silicon each build `@default`
  with the shell and run `@runtest`; cross-platform is a hard rule, so none of them is optional. Only
  `workspace-home.mjs` runs as e2e, on Linux amd64 with replay agents: e2e is costly (lean testing), and no CI job ever
  calls a model.
- **The switch is written once.** `packaging/opam-packages` lists the packages at the maintainer's `test54` versions;
  `packaging/build-machine.sh` (moved from `packaging/linux/`, now Ubuntu or macOS) installs it on OrbStack machines and
  runners alike, and the CI cache keys on it. The shell's build order is `scripts/build.sh`, which `make app`,
  `make linux` and CI share.
- **The pinned Dartea is built, never downloaded.** `scripts/build-dartea.sh` clones `jongleb/dartea` at the pin and
  builds it with dune's cache off, so the binary is newer than its sources and `shell/pin/check.exe` accepts it; CI
  caches the whole checkout with its mtimes.
- **Linux builds natively.** `scripts/package-linux.sh` without `--assets` builds the shell too, so each runner builds
  its own architecture; the OrbStack path passes `--assets` and is unchanged.
- **A release can only publish from a tag.** The tag must equal `v` + `VERSION` and `CHANGELOG.md` must have its entry;
  a run by hand from a branch is always a dry run with the files as an artifact.
- **Apple signing has slots, not steps that run.** `TEAIDE_SIGN_IDENTITY` in `scripts/package-mac.sh` and the
  notarisation step wait for a Developer ID; until then the app stays ad hoc signed.
- **The cloud's runtime libraries are checked twice.** A fresh Ubuntu 24.04 host failed with `libev.so.4` missing:
  the site now installs `libssl3t64` too (it already had `libev4t64`, `libcurl4t64` and `libsqlite3-0` on this branch),
  `scripts/package-cloud.sh` stops when the server links a package the site does not install, and the deploy checks
  `ldd` on the host before it restarts the unit.
- **The deploy cannot lock the operator out.** The site's `--operator-key` file now takes several keys; CI renders it
  with its own key and the variable `CLOUD_OPERATOR_KEYS`, and refuses to deploy without that variable, since
  `authorized_keys` becomes exactly that list. `config.json` never passes through CI.
- **puppetx is pinned by commit** (`infra/cloud/puppetx.pin`), built in CI with Rocq and cached.
- **What the first runs found.** The shell's kit did not build on Linux: `elements/js/icon.js` imported
  `@carbon/icons/es/html/16.js`, whose folder is `HTML` (macOS's file system ignores case); fixed. On a macOS runner
  two property tests fail only for the runner's environment: `pbt_arrangement` runs out of files at launchd's soft limit
  of 256 (each `fresh ()` opens a log it never closes), and `pbt_maker` sees git 2.56's detached auto-maintenance drop
  `.git/objects/maintenance.lock` into its project. CI raises the limit and turns the maintenance off for `@runtest`;
  the tests themselves are left for their owners. The app is started by launchd with the same 256, so the core's own
  use of files deserves a look. Ubuntu's opam 2.1 needed most of an hour for the switch, so Linux takes opam 2.6.1's
  release binary, checked by its digest (`packaging/install-opam.sh`). On the Linux runners every test that runs a
  command in teagent's contained shell failed with `bwrap: loopback: Failed RTM_NEWADDR: Operation not permitted`:
  Ubuntu 24.04 sets `kernel.apparmor_restrict_unprivileged_userns=1`, so bubblewrap's namespace cannot set up its
  network. CI turns the restriction off for the job; a person on a stock Ubuntu 24.04 desktop has it on, so the
  contained shell needs an answer there (an AppArmor profile for bwrap, or a fallback that says why), a request for
  teagent through the maintainer. Three tests assumed macOS and now hold on Linux too: `pbt_withheld` read
  `.TeAide/RULES/style.md`, which names the real file only where case is ignored; `workspace-home.mjs` pressed Meta
  for ⌘[ and ⌘], which the shell reads as Ctrl on Linux (`ControlOrMeta` now); and on Linux arm64 `pbt_contained` and
  `pbt_project_command` died silently by SIGPIPE writing to a command that had already exited, so `Pbt.run` ignores
  SIGPIPE as `core/bin/main.ml` does.

## 2026-12-18 · The relay takes the streams in turn

Found when the maintainer tried the cloud through a public tunnel: one stream at a time crossed the relay, but a browser
opening a core asks for some thirty files at once, and every one after the large `main.js` waited behind it in the
link's single queue of 256 messages, missed its 15 s handshake and came back as 502.

- **The link's outbox** (`core/cloud/outbox.ml`) sends its own messages first, then one frame from each waiting stream
  in turn, at most 1 MiB of frame data a batch; a stream may have 64 frames waiting. A stream's frames and its close
  keep their order. Properties in `test/pbt/cloud/pbt_cloud_outbox.ml`: nothing lost or repeated, order per stream,
  own messages first, the streams in turn, the cap; each fails on a queue that breaks it.
- **A first sign-in on a fresh machine** failed when the config folder's parent did not exist yet (`~/.config` on a new
  Mac): the server had already enrolled the device. The credentials now make every missing folder
  (`test/pbt/cloud/pbt_cloud_account.ml`).

## 2026-12-18 · A closed peer never freezes the cloud server

Found when CI's Linux jobs failed `pbt_cloud_telemetry` ("the caller's trace id never reached a span", "never exported:
GET /sign-in/providers") while macOS passed. OTLP export from the server works on Linux; two other things did not.

- **The test's first request raced the server.** `Dream.serve` binds only after an asynchronous `getaddrinfo`, so on
  the Linux runners the first `GET /sign-in/providers`, the one that carries the caller's `traceparent`, met a closed
  port (`CURLE_COULDNT_CONNECT`) and its span never existed. The test now waits until both servers accept a connection,
  and its OTLP receiver retries an `accept` a signal interrupted instead of losing its thread.
- **With the race gone, the next flow froze the server.** When a `/link` peer's socket is reset before the server's own
  close frame goes out, Linux answers that write with `EPIPE`; Faraday reports it as `` `Closed ``, and httpun-ws 0.2.0's
  `Wsd.report_result` then closes its writer without dropping the bytes it holds, so Gluten's write loop asks to write
  the same four bytes again, forever, inside one Lwt callback: 100 % CPU and no request answered (about 200,000
  failed `writev` a second under strace). httpun's own HTTP writer drains on `` `Closed ``; httpun-ws does not, on its
  master either. Our core closes its link this way (its close frame, then the socket), so on the Ubuntu host a core
  leaving at the wrong moment could stop the whole server. `dead_peer` did not see it: a peer killed mid-send gets
  `ECONNRESET`, which ends the write loop.
- **The fix is upstream's release with one patch**: `httpun-ws.0.2.0+teaide` drains on `` `Closed `` as httpun does
  (`packaging/opam-overlay`, an opam repository of our patched releases; `build-machine.sh` adds it to the switch,
  `opam-packages` names the version, CI's switch cache keys on both). The maintainer's `test54` takes it once
  (`docs/dev.md`). Worth sending upstream, after which the overlay goes.

## 2026-12-19 · The shell's files go gzip-compressed and revalidated

Found when a second computer opened a core through the cloud relay: the first load took about 20 s, and every reload
sent the same ~10 MB again, because the listener sent each file whole with `Cache-Control: no-store`.

- **gzip** (`core/assets`): a browser whose `Accept-Encoding` lists gzip (or `*`) with a non-zero quality gets the
  text files (js, mjs, css, html, svg, webmanifest, txt) with `Content-Encoding: gzip` and `Vary: Accept-Encoding`;
  fonts and images go as they are. Each file is compressed once per version (path, modification time and size) and
  kept in memory. `decompress` (MIT) does it; camlzip is LGPL. `kit.js`: 7,508,754 bytes → 1,441,352, compressed in
  about 0.3 s once per build.
- **Revalidation:** the shell's files carry `Cache-Control: no-cache` and a strong `ETag` (modification time, size,
  and `-gzip` for the compressed body); a matching `If-None-Match` gets `304 Not Modified` with no body. Everything
  else (JSON, event streams, `/llms.txt`, the OAuth page) stays `no-store`.
- **The relay** forwards bytes unchanged, so both work through it: on one machine through the local relay `kit.js`
  took 2.7 s plain, 0.3 s gzip, and 2 ms as a 304. Properties in `test/pbt/assets/pbt_assets.ml`: the gzip round trip,
  a rebuilt file compressed again, tags across times, sizes and encodings, 304s, packed files, paths with `.` or `..`,
  and `Accept-Encoding` qualities; each fails on a mutation that breaks it.

## 2026-12-19 · The widget maker's answers never reach the chat

A maker's fix round answers with blocks of changes, and its ask to see tools with a `Show:` line; both streamed into the chat as agent messages (`<<<<<<< SEARCH (Widget.column…`, `Show: Terminal.startProcess, …`): the maker's meter streamed like a part's, and `Plan.public_message` stopped only at a fence, `{` or `[`. Every model turn of the widget maker (its drafts and fixes, the change-or-new question, the critic through Studio) now runs with the `Steps_only` delivery: what it answers is machine output the core reads, so people see its `step` lines and its summary, never the answer, whatever its format (a bare module, blocks, a `Show:` or `Needs:` line, the word change). As a second line, `Plan.public_message` keeps only the words before the first block, through `Edits.prose`, which holds back a last line that may still become a block's opening while the answer streams. Tests: `test/pbt/edits` (streamed answers with blocks show only the words before them), `test/e2e/widget-asks.mjs` (a bare draft that does not build, mended by blocks, and a `Show:` ask leave no agent message).

## 2026-12-19 · Strings where a type should be may only fall

The maintainer asked that no meaning stay in plain strings: a fixed set of values is a variant with `[@name]` for its wire
form, a string with rules an abstract type with a smart constructor, and that this hold across the whole code.

- **The ratchet** (`core/derived/by_string`), built like the one of JSON by hand: per file under `cloud`, `core`,
  `integrations` and `protocol`, it counts string literals in patterns (`| "open" ->`) and string literals a value is
  compared against (`=`, `<>`, `String.equal`, `String.starts_with ~prefix`, `String.ends_with ~suffix`). `@runtest`
  fails when a count rises or the baseline is stale.
- **The first baseline**: 2546 matched and 890 compared in 306 files. Most of it is the demo integrations' data, the
  CLI's verbs and the readers of other tools' output; it falls wave by wave as each area gets its types.
- **Allowed** with a reason are files whose strings are other people's words or formats only; none yet.

## 2026-12-19 · Widgets record and play sound through Audio

Asked for a dictaphone widget, the maker fell back to Terminal and sox. A device is a platform API behind the system consent sheet, so widgets get `Audio` (docs/apps.md, "Audio"). The microphone consent is a `microphone_call` with the clip's id, always asked on the system sheet (never answered for the person, never remembered). The recorder is a state machine over the log (`Clips.Recorder`: asking, opening, recording, stopped, denied, unavailable), and every capture step the device sends is checked against it, so no sound is kept without a yes and none is saved that was not captured. Capture reuses `<x-chat-dictation>` (a take id and an input from data attributes, and the inputs the OS names; the file did not grow, 169 counted lines) and the `dictation.audio` command, with the clip as the take: a `clip-` id goes to the widget's recorder, any other take to dictation. The log holds one event kind, `clip.changed`, which `Audio.recorder` follows, so the API parity ratchet holds with no new private message. A clip plays from a core-signed address, not with the page token, so playback adds no JS. While a clip records, the system bar carries Recording, the input and Stop recording as an asking item: a banner on the desktop, the island opening by itself on a phone; the board drew these in the page. Tests: `test/pbt/clips` (ids, durations, JSON, the machine, capture against the log; three mutants killed), `test/e2e/recorder.mjs` (1440 and 390).

## 2026-12-19 · A plan answers only its owner

The maintainer asked that neither Anthropic nor OpenAI ever have a claim on how TeaIDE uses a person's subscription.

- **The terms.** OpenAI's Sign in with ChatGPT terms (§3.1) forbid "using one user's subscription to fulfill another
  user's requests" and say "another user's activity must not trigger requests to the authenticated user's account";
  pooling or sharing ChatGPT plan usage is banned. Anthropic
  ([legal and compliance](https://code.claude.com/docs/en/legal-and-compliance)) forbids routing requests through
  Free, Pro, Max or Ultra plan credentials on behalf of others and intermediating Claude usage; its Consumer Terms say
  "you may not make your Account available to anyone else". An API key may serve the key owner's authorized users.
- **The type** (`core/backing`): `Backing.t = Plan of plan | Key of key`, read once where the model runs
  (`Model.backing`). `plan` is `Claude`, `Chatgpt` or `Program`; `key` is abstract, so only a reading makes the
  evidence that a model may answer others. Codex is read from `$CODEX_HOME/auth.json`: `auth_mode` "apikey", or an
  `OPENAI_API_KEY` with no mode and no tokens, is a key; "chatgpt", tokens, an unknown mode, or a missing or unreadable
  file is a plan. Claude Code is a key only when `ANTHROPIC_API_KEY` or `ANTHROPIC_AUTH_TOKEN` is set, or
  `CLAUDE_CODE_USE_BEDROCK` or `CLAUDE_CODE_USE_VERTEX` is on (`1`, `true`, `yes`, `on`); otherwise a plan. A
  `command` model is a plan (TeaIDE cannot see its account). The Messages API, an OpenAI-compatible endpoint (local or
  keyed) and a replay are keys. When unsure, it is a plan.
- **Bringing.** The guest's offer says its backing (`brought_backing` in the protocol: `claude_plan`, `chatgpt_plan`,
  `program_plan`, `api_key`), and Your agent shows "Codex · your ChatGPT plan · answers only you" or "· your API key".
  An agent on her plan is brought taking requests from no one but her, whatever her terms: the room's core sets its
  requests to Not taken before her device is asked, and keeps it as `Owner_only of plan`, which has no request mode and
  no "always" list, so Ask me, Allowed and Always are unrepresentable for a plan (Ask me for plans waits for a written
  answer from Anthropic and OpenAI). Only `On_her_key` keeps every mode. Her device checks again on `Bring_asked`: a
  plan with any other requests is refused there. Her terminal says "Your ChatGPT plan answers only you, so your agent
  takes no requests from others here. To let others ask it, sign Codex in with an API key: codex login
  --with-api-key." (for Claude: "... sign Claude Code in with an API key (Max, Ultra and Team include monthly API
  credits in Claude Console)."), and a request from anyone else ends in the room with "This model runs on Asya's
  ChatGPT plan, which answers only Asya. It answers others once Asya signs Codex in with an API key." before her
  device hears it.
- **The owner's side.** One rule, `Backing.answering backing ~asker:(`Owner | `Someone_else)`: the owner always, someone
  else only on a key, which the result carries as evidence. A guest's words never start a turn of the owner's plan:
  `chat.say` (a chat, a question, a goal, a steer, a queued message), `chat.start`, `chat.new`, `input.submit` and the
  `agents` integration's `send`, `start_goal`, `ask`, `reply` and `continue` from anyone but the computer's owner are
  refused as `plan_owner_only` ("This model runs on Greg's Claude plan, which answers only Greg. It answers others
  once Greg signs Claude Code in with an API key."). In a room, each queued message carries the person whose words
  started it, through every agent it passes; an agent of this machine on a plan takes the turn only when that person
  is the owner, and otherwise the turn ends with the same words in the room.
- **Unchanged.** A person's own chats, goals and agents on their own plan; an API-keyed model in rooms; every turn says
  whose account paid. Pooled models and "continue on a colleague's model" (board L) stay unbuilt for v1;
  if they come, they take a `Key` only.
- Tests: `test/pbt/backing` (any auth.json, any environment, any provider, the answering rule), `test/e2e/brought.mjs`
  (her Codex on her ChatGPT plan is brought owner-only and Greg's request to it is refused before her device hears it;
  on an API key, every mode as before).

## 2026-12-19 · TeaIDE's helpers run on keys in releases

Anthropic's terms allow an end user signing in to the unmodified Claude Code binary with their own subscription, and
ask products to use API keys, not route requests through Free, Pro, Max or Ultra plan credentials on behalf of their
users. TeaIDE's own helpers drove the person's `claude` (and `codex`) headless as a bare model, with TeaIDE's system
prompt and its tools off. The maintainer decided:

- **Release builds** (the dmg, the zip, the `.deb` and the tarball) run TeaIDE's own helpers only on an API key or
  another provider: the Anthropic API, an OpenAI-compatible endpoint (Groq, OpenRouter, a local model), a replay. A
  Claude or ChatGPT plan login is used only for the person's own Claude Code or Codex chat, in its own session.
- **Development builds** (every local `dune build`, the playground, the tests) keep running helpers on the developer's own
  plan, so they can test on it.
- **The build decides, not a setting or a variable**, so a downloaded app cannot be switched: `core/build` is
  generated from dune's `%{profile}`, `Build.Release` for `--profile release`, `Build.Development` otherwise. In a
  release build `Build.development` has no values at all (`type development = |`).
- **Evidence in the types.** `Model`'s providers are `Plan` (Claude Code, Codex, a program TeaIDE cannot see into) or
  `Key` (the Anthropic API, an OpenAI-compatible endpoint, a replay, none). `Model.helper build model` gives a helper
  for a key, and for a plan only with a development build's evidence; `Claude.run` (the bare `claude -p`) and Codex's
  `Ephemeral` thread take that evidence, so no code path runs them in a release build. `Model.turn` runs a plan with a
  chat in the chat's live session, and anything else as a helper: a plan there in a release build is the fault
  `helper_on_plan`, shown with **Set up a model**.
- **Where it shows.** A goal (the planner, its parts, the widget maker, the arranger), a raised budget or a follow-up on
  a plan login is refused before it starts with `model_not_configured` / `helpers_need_key`, the chat's blocked card
  "An API key is needed" with "TeaIDE's own helpers, like the widget maker, need an API key or another model provider.
  With Claude Max, Ultra or Team, a key is already paid for: Claude Console → API Keys." and **Set up a model**; a
  design review refuses with the same words. A chat's question in Claude Code or Codex keeps running on the plan.
- **Packaging** builds with `scripts/build.sh --release` and stops when `_build` holds a development build; CI builds
  the release profile on Linux arm64 and macOS after `@runtest`.
- Tests: `test/pbt/model/pbt_helpers.ml` (in a release build a plan login never satisfies a helper and a key always
  does; in a development build every model does, and a helper's turn on a program runs; a mutant that lets a plan
  through in a release build is caught).

## 2026-12-19 · Other bare values may only fall too

The strings and numbers ratchets left out the forms an audit found most (`List.mem flag [ "--json" ]`, `= Some "x"`,
`"goal:" ^ id`, char tests, `Lwt_unix.sleep 2.`, `f x true`) and what a deriver writes by hand. The maintainer asked for
ppx to the full and for every value with a meaning to have a type.

- **The ratchet** (`core/derived/by_value`), built like the others: per file under `cloud`, `core`, `infra`,
  `integrations`, `protocol` and `release` (`infra` is a data-only folder at the root for it), it counts five columns:
  `strings` (only what `by_string` does not), `chars`, `units` (a bare number given to a sleep or a timeout), `bools`
  (a `true` or `false` given to a function) and `derivable` (a hand `equal` or `compare`, a hand list of constructors or
  of word and constructor pairs). Printers stay with `by_string` and numbers with `by_number`.
- **Allowed** takes a file or a folder, a column and the reason: the shell, YAML, CODEOWNERS, route, JQL and test-output
  lexers, the terminal's decoder, and the WebSocket and Yjs decoders.
- **The first baseline**: strings 335, chars 1155, units 55, bools 226, derivable 42 in 279 files. Elm is not counted
  yet; a token scanner that skips files headed "Generated from" comes next.
- **Types beside it**: `Status.t` reads an HTTP status once at the edge (`[@@deriving enum, to_string]` gives each named
  status its number and reason phrase) and `Status.line` writes our servers' status lines; `Duration.t` is a span of
  whole milliseconds (`sleep`, `timeout`, `said`), so a wait and the text that names it come from one value.

## 2026-12-20 · Guests through the cloud, without an account

0.1.1 handed out invite links at `127.0.0.1`. The maintainer's rule: signed in to the cloud, an invite is a cloud link
that opens on any network; signed out, the Tailscale or Wi-Fi address, never loopback; with neither, no link, only Sign
in to invite from anywhere.

- **No guest account.** A guest has nothing to sign in to: the invite's secret is the credential. Asking guests to sign
  in would have given the cloud a name for every guest and made a link from a phone a sign-in flow first.
- **Doors, not keys in the directory.** The Mac announces each live invite as a door (`id`, `lock`, `expires`) in its
  `Serve`; the guest shows the cloud the door's key. Everything comes from the digest the core already keeps
  (SHA-256 of the secret) by HKDF-SHA256 with the salt `teaide guest v0`: the stream proof (`…invited`) and the door
  key (`…door`), whose SHA-256 is the lock. A plain hash of the secret as the proof was refused: the cloud would have
  needed only the digest to open a guest's frames.
- **Revoke is the cloud's too.** Revoking re-announces without the door; the hub drops that door's guests at once with
  `door_closed`, so a revoked guest's streams end even before the Mac's own check.
- **Rejected:** the cloud keeping invites (it would learn who invited whom, and revoke would need a second store),
  and the guest's page talking to the Mac's address directly (no address works on every network).

## 2026-12-20 · Model sources in two groups (board J)

- **Settings → Model** lists sources in two groups. **With a key**: Anthropic, OpenAI, OpenRouter, Qwen, DeepSeek,
  Gemini and Another OpenAI-compatible address. **Your own agent**: Claude Code, Codex and Any command. A development
  build adds **For tests** with Replay. Dictation stays below, as Voice.
- **A brand is a variant** (`Protocol.model_brand`), and `core/model_brand` gives each one its API address and the
  variable its own tools read the key from, each said once. `.teaide/model.json` keeps `provider: "openai"` with
  `brand` and `model` and no address, so a brand needs no trust, as Anthropic does not.
- **Keys stay on this computer**, as Anthropic's do: a brand's key goes to `keys/<brand>` in the project's model folder
  (mode 0600), and its variable is read when no file is there. The OpenAI-compatible address keeps `openai-key`.
- **Any command runs in a release build too**, for its owner's chats only, as Claude Code and Codex do: it is a plan
  (`Backing.Program`), so it answers only its owner, and TeaIDE's own helpers still need a key in a release build.
- **Rooms**: when the room's agent, or one you may add, is your own agent, Share → Agents says "… will answer the
  room's guests too. Connect only access whose terms allow that." The rule that a plan answers only its owner holds.


## 2026-12-20 · "A widget from Grafana" works for real

The Show HN ask ("Make a widget with my service's error rate and p95 latency from Grafana") went through the Store's
Grafana app, the maker and Home on replay, and three things stood in its way.

- **The maker never sees a demo double.** `Widgets.Host.outlines` leaves out the modules of integrations that are
  `Demo_double`, as the agents' listing has since "Connected means real" (2026-12-12). Before, the maker's brief chose
  Sentry, Datadog and PagerDuty doubles (made-up data) for "error rate" and "latency", and a fresh install's Grafana
  double answered a Grafana ask with made-up numbers. Programs that import a double still compile.
- **An ask that names a module gets that module's tools.** `Brief.Choice.asked`: when every word of a module's name
  is among the ask's words ("from Grafana"), the tools shown whole come from the modules it names only, the best eight
  by the same scores; the index still lists the rest for `Show:`.
- **Untyped answers are readable.** mcp-grafana declares no output schema, and the maker was told to draw such answers
  only with `Auto`, and on a misfit to use typed calls that do not exist. The prompt and the Garbled retry now allow
  `Feed.decode` of the fields its doc's example or the new pattern "A figure from an untyped answer"
  (`skills/project-widgets/reference/patterns.md`) shows; the pattern gives mcp-grafana 2.7.0's own answer shapes,
  taken from the real server in front of a fake Grafana API.
- A maker's `Needs:` now says "Install it from the Store and connect it" rather than "Add one from Integrations".
- **Tests.** `test/e2e/grafana-widget.mjs` (19 checks, replay, 1440): Grafana installs from the Store with one card,
  its Connect page takes the address and the token, a fake `uvx` checks it was asked for `mcp-grafana==2.7.0` with both
  and runs the demo Grafana server; the words typed on Home reach the maker with Grafana's Prometheus tools and no other
  module, Keep lands Service health in the person's own TeaIDE, Pin to home puts it on Home, and its tile draws 27.7
  5xx/s and a 760 ms p95. `test/pbt/brief`: an ask naming a module chooses only its tools.
- **Demo doubles are for development builds only.** `Integration.Hub.admitted` turns an integration whose use is
  `demo` off in a release build (`Build.current`), as Replay is dev-only; TeaIDE's own integrations (workspace, git,
  tests, terminal and the rest of `own`) run as before. A fresh release install's Waiting for you is empty instead of
  listing made-up Stripe, Linear and Sentry items. Development builds, the demo worlds and the e2e keep the doubles.
- **Grafana reports nothing to Grafana Labs.** mcp-grafana sends anonymous usage statistics unless told not to; the
  Grafana app (1.1.1) runs it with `--usage-stats=disabled`, and the example store is signed again with the test key.
- **Left for the maintainer:** a widget kept from Home's own prompt does not land on Home (only the chat's Pin to home
  puts it there).

## 2026-12-20 · A fresh install always reaches Home

- **What went wrong.** The release run from `_build_release/install/default/bin/teaide` stayed on
  "Starting home" for ever: the program there is a link, the core looked for its packs beside the link, found none and
  built nothing, silently. Run as `default/core/bin/main.exe` it found no `teaide-mcp` (only a folder named exactly
  `_build` was searched), so no integration started, and Home's `import Git` replaced the whole screen with a compiler
  report. Now the core looks beside the program and the file it links to, and in any `_build*` folder; the Home starter
  imports no integration module (its branch comes from `Layer.checkout`, which listens to git's status feed and gets
  `{error}` when git is off, missing or not a repository, so the tile says "Not available here"); the shipped starter
  is compiled into the core as the built-in Home, which runs when no starter file is found or none builds, the report
  logged as `workspace.failed` and `workspace.fell_back`; Home's stack builds at once instead of after the
  integrations' 10 s wait; the git integration answers `not_installed` instead of crashing when git is not on the
  PATH; and the shell says what it still waits for after 10 s, with Details, and shows a broken Home's report behind
  Details instead of across the screen. `test/pbt/layers/pbt_coverage`: the starter and the built-in compile with any
  set of integrations up; `test/e2e/fresh-install.mjs` is the matrix.
- **Without git.** Every git the core and `teaide-mcp` start goes through `core/git_program`, which looks git up on
  the PATH first and answers `Not_installed` instead of raising; worktrees, lanes and rooms carry it as `Git_missing`,
  so calling an agent into a chat says "git is not installed" and the chat goes on. `test/pbt/git_program` checks the
  lookup over any PATH and that no other source starts git by itself.
- **Children die with the core.** A `teaide-mcp` whose stdin another process still held lived on with parent 1 after
  its core was killed. Each server now also watches its parent and exits, running its clean-up, once it is gone.
- **Dartea's `Time.every` hands `update` a bare number** while `Time.posixToMillis` reads a boxed `Posix`, so the
  10 s wait never counted (NaN), pairing asks vanished a second after they came, and widgets were never marked late.
  The shell counts its own ticks: Home's wait in two-second steps, and a clock taken from the page's load time,
  advanced a second a tick and caught up by the core's events; the bug goes to Dartea upstream.
- **Left for teagent upstream:** a starter whose top-level value never ends (`{ starter | init = spin 0 }` with
  `spin n = spin (n + 1)`) hangs the whole core: teagent's `Interp` evaluates it outside the step budget, so the
  socket stops answering. The pack cannot fall back from inside a loop that never yields.

## 2026-12-20 · Home reads that ask

The home `command` ran `/bin/sh` with the person's rights and asked only when `Shell_reach` read the line as a change,
so an agent on Home could `cat ~/.ssh/id_rsa`, `env` or read a browser profile and send it to the model unasked. The
aim: close it without making the agent timid.

- **One more reading of the same parse.** `Shell_reach.exposure` walks the script `of_script` parsed, follows `cd`
  and `~`/`$HOME`, matches globs against the folders they name (a path that names nothing reads nothing) and resolves
  symlinks, and places every path a reading program is given:
  - **free:** a file of the open project, the projects folder, a project TeaIDE lists, or any git checkout under the
    home folder; the system outside the home folder; names and sizes anywhere (`ls ~`, `du`); what the system says of
    itself (`uname`, `date`, `whoami`, `which`); and `$HOME`, `$PATH` and the other login variables;
  - **asks first:** a secret place (`Shell_reach.Secret`: the folders and files teagent's sealed shell withholds, plus
    `~/.config/teaide`, `~/.teaide`, the browser profiles, `/proc` and any `.env*` file), a search through a folder that
    holds one (`rg x ~`), the environment (`env`, `printenv`, `set` or `export` alone, `$ANY_OTHER`, jq's `env`), the
    contents of a file elsewhere in the home folder, a `sqlite3` query that opens another file (`readfile`, `attach`),
    and a path it cannot place (a variable, `$(…)`, an unknown folder after `cd`).
- **The card is the one Home had.** "Run cat ~/.ssh/config on this computer? It reads ~/.ssh/config, where this
  computer keeps keys, sign-ins or what you browsed." with **Run it** and **Not now**, and no Always. A question turn
  shows the same card (a `capability_reading` ask) instead of refusing the line as a change; Run it runs it in the
  same turn.
- **One gate, in the hub.** A first fix covered only `command`; the next try, a question, went to
  `machines.known`, which read `~/.ssh/config` and told the model every HostName. So the check moved to the one place
  every tool call passes: `Integration.Hub`. `Hub.served` is abstract and built only with a `touches` (`Touch.t`:
  nothing, the project, a file's contents, a folder's names, a tree, a folder opened as a project, a shell line, the
  ssh aliases), so a new core tool cannot be written without saying what it opens. `Hub.gated` places that on the
  ground (`Shell_reach.exposure`, which now takes a file, a folder or a tree as well as a script) before `serve` runs,
  and a private read waits on the guard the caller set with `Hub.guarded`: the agent's turn asks with a decision card,
  a question with the capability card; with no guard (widgets, lanes, outside MCP clients, the core's own calls) it
  is refused. Calls an integration's MCP server answers pass the same gate, every string of their arguments placed
  both as a path and as a shell line (`Touch.named`).
- **`machines.known` tells aliases only.** The model gets each alias and where it was found, never the HostName, the
  host a connection reached or a name only `known_hosts` holds; "connect to my server" keeps working without a card,
  as ssh resolves the alias itself.
- **What can read outside the open project, and how it meets the gate:**
  - `node.command`: `Script`; a change or a private read asks, in agent turns and questions alike.
  - `node.folders`, `node.find_project`: `Names`; listing a secret folder asks.
  - `node.open_project`, `node.move_chat`, `node.open`: `Root`; opening a folder that is or holds a secret place asks.
  - `machines.known`, and the machines `ui.list` names: `Ssh_aliases`; reads `~/.ssh/config` and `known_hosts` itself
    and tells only aliases.
  - `browser.open`: `Page`; a `file:` address is the file it names.
  - `node.here`: says whether a model key is set, never its value; `Nothing`.
  - TeaIDE's own servers (`files`, `git`, `lsp`, `terminal`, `tests`, …) and app or integration servers: `Touch.named`
    on every call; `files` and `git` keep to the project themselves.
  - Project commands: `Project`, run in the sealed shell.
  - Every other core tool declares `Nothing` or `Project`.
- **Symlinks and `file:` pages.** `files.grep`, `search_files` and `directory_tree`, LSP and the context reader now
  resolve each path's real place and skip or refuse one outside the project, as `read_file` did. `browser.open` declares
  `Touch.Page`: a `file:` address is gated as the file it names, decoded as the browser decodes it (`%2E`, `localhost`,
  any case of the scheme), and its browser card names that file, not the origin `file:`.
- **The whole-registry test found one more:** `ui.list` (the self catalogue) told every machine of `~/.ssh/config` with
  its HostName. A known machine is now listed by its alias only.
- **A teagent model's shell meets the same gate.** teagent's sealed shell withholds a shorter list of its own, and its
  API takes no withheld places from the host: `Tools.withholding` and the `Hidden` mounts name paths of the project,
  and `reads` is an allow-list. So TeaIDE places each `Shell` line itself before teagent runs it (`Touch.Sealed`, in
  agent turns and in a room's lanes): its own copy of the checkout and its own environment are free, and a line that
  reads `~/.claude.json` or another secret place waits on the card (a guest's lane never reads one). A request to
  teagent (R-T198) asks for the host's list in the sandbox itself.
- **Still open:** `terminal.pty_screen` shows what the person's own terminals display.
- **Known limit:** a recursive search inside a project (`grep -r`) reads the project's own `.env`, as the project's
  agents can.
- **Tests:** `pbt_shell_reach`: no script whose words reach a secret place, the environment or a file outside the
  projects runs unasked, whatever project reads come before or after it; reads inside a project, a git checkout or the
  system never ask.
  `pbt_gate`: a declared read of a secret place, however it is named (`~`, absolute, `..`, a symlink in the project, a
  shell line), waits on the card and a No keeps its contents in; a server's call naming one in any string asks;
  project reads never ask; with no guard a secret read is refused before the tool runs. `pbt_machines`: nothing told
  holds a HostName or a `known_hosts` name. `test/e2e/secret-gate.mjs`, over the whole registry: with a home folder of
  marked secrets, fast-check calls every reading tool `teaide mcp` lists with every string pointing at them, and no
  answer carries a mark (a `machines.known` that told the address fails it). `find-project.mjs` checks the card in an
  agent turn (Not now) and in a question (Run it). `pbt_gate` also opens `file:` addresses of every secret place in
  four spellings; `pbt_files`: no reading tool of `files` follows a symlink, to a file or a folder, out of the project
  (it fails on the code before this change). secret-gate's homes hold such symlinks, and `file:` addresses are among
  its places.

## 2026-12-20 · Waiting for you with nothing connected

- **The first thing a fresh install shows is honest** (decided, board M `empty`): with no source connected, Waiting for
  you says "Nothing waits for you yet.", names Sentry, GitHub, Linear and Grafana, and offers one action, **Connect
  from the Store**. No count badge on an empty tile; a tile with nothing listed shows no "0" either.
- **Connected is the hub's word, not the feed's**: a source counts when its integration is there and not off, failed or
  connecting (`items` answers `connected`). Demo doubles are connected in a development build, so its demo world keeps
  its items; in a release build they are off and the empty state shows.
- **The Store gains an Integrations chip**: the apps whose page says what they bring to Waiting for you (`feeds`), so
  the action lands on exactly the apps that fill the tile.
- **A live tile's face acts**: its face is drawn with the shell's compositor, so a local action in a face (here, opening
  the Store) runs as it does in the opened widget; before, such a press did nothing.
- **Customizable as before**: Edit home removes and restores the tile (tested), and words follow or drop sources with
  Undo. Moving or removing a Home tile by words is not built yet; it is its own branch.

## 2026-12-20 · An invite's secret stays in the address

- **The link survives a hand-over** (decided, launch day): a guest's invite keeps `#invite=…` in the address after it opens, so a link opened in Telegram's or another app's browser and handed to Safari still lets the guest in. The fragment never reaches a server; the secret now sits in the browser's history, as with Zoom and Slack invite links. It lasts as long as the invite chosen in Share, and Revoke ends it at once. When the invite ends, the page removes it from the address and from storage.

## 2026-12-20 · Goals on your own agent, in its own session

- **No key needed for an edit or a widget.** In a release build with no key, a goal asked in a chat on Claude Code or
  Codex (the planner, its parts, the widget maker) runs as turns of that chat's own live session, the unmodified
  binary on the person's own sign-in, as the 2026-12-19 terms allow. `Model.worker` is `Own { model; runtime }` or
  `Helped helper`; a bare headless helper on a plan login (`claude -p`, an ephemeral Codex thread) still never runs in a
  release build. Each program call shows as a Used row, and Codex's goal turns run at medium effort, critics, the
  arranger and the resolver at low.

## 2026-12-20 · A press reaches the control the person pressed

- **The bug** (the maintainer's pass on the release build): a widget whose view redraws often (Dictaphone's level meter,
  `Widget.every 100`) answered clicks with a red toast, "The widget … did not take the event: the view holds nothing at
  this path". The core read an event's path in the view it had drawn last, while the shell's page showed an older
  one: a tick or a press on its way when the view changed shape found nothing there, or another control.
- **The event names its view**: `widget.event` and `widget.pointer` carry `version`, the display version of the tree the
  shell draws (`Board.Painted`). The host keeps each widget's last 32 views by version (`Widgets.Renders`) and reads the
  path in the one named; when that holds nothing there (the page draws a frame behind the tree the shell holds), in
  the newest older one that does. The message comes from the view pressed and goes to the model as it is now, as
  Elm's own handlers do. An event naming no version, or one no longer kept, is read in the newest view.
- **A stale event goes quietly**: a path no kept view holds is dropped without a word; only a control that is there
  and does not take the event (a function where the event carries nothing) still reports.
- Tests: `test/pbt/core/pbt_renders.ml` (a ticking program, presses on the page's view, the shell a frame ahead, late
  arrivals; it fails on newest-view reading and without the fallback), `test/e2e/widget-events.mjs` (a widget moving
  its button every 33 ms: 30 clicks, 30 land, no rejection; on the old build 15–19 land and the core rejects the rest).

## 2026-12-20 · Compound reads run unasked, and the gate asks before it runs

- **The shell reader reads compounds**: `for NAME in WORDS; do …; done` is unrolled, one copy of the body for each
  word with `$NAME` in its place (64 words at most; the list's own words stay as a `:` command, so a `$(…)` in them
  is still read). `if`/`[ ]`/`test`/`&&`/`||`/pipes were read already. `<anything> --version` alone is a read, and so
  are `opam switch list|show`, `opam list` and `opam show`. A compound of reads asks nothing; one `rm` in it still asks.
- **The command shows as code**: `decision.asked`, `capability.asked` and their chat states carry `command`, the
  line verbatim. The card draws it in `<code>`. An answered question stays in the thread as `chat_asked`, no longer
  as markdown, where `*` turned into italics.
- **The hub's gate asked after it ran**: `Hub.checked` built `Option.fold ~none:(run ()) …`, which runs the call
  before the question (and again on yes). The run now waits for the answer; Not now runs nothing.
- Tests: `test/pbt/core/pbt_shell_reach.ml` (generated loops/if/[ ]/&&/||/pipes of reads, secrets through a loop
  variable, `rm` anywhere, the maintainer's two lines), `test/pbt/integration/pbt_gate.ml` (never on Not now, once on
  yes; fails on the old gate), `test/e2e/shell-reads.mjs`.

## 2026-12-21 · A widget that does not do the ask is never ready

- **The bug** (the maintainer's pass): asked for a widget that takes input on the left and shows a project tool's output
  on the right, the maker wrote a stub with one `NoOp` message whose only screen said the function was unavailable.
  The project declared no command, and the maker's brief says to answer `Needs: a project command …` then; the model
  wrote the stub instead. The review measured only layout, so the chat said "no must-fix findings… Keep it?".
- **Its purpose is checked before its looks** (`Maker.Purpose`): a widget that listens to no source and has no handler
  anywhere in its view (`on…` fields of the Widget library: controls, keys, clocks) is `Still` and falls short with no
  model turn. One that stirs goes to a judge apart from its author (the critic's model, cue `critic: whether the widget
  … does what the person asked`) with the ask, the source and its first screen; the judge answers a `verdict` whose
  schema is derived (`[@@deriving jsonschema]`): `does`, or `falls_short` with what the person cannot do and what
  would make it possible. Falling short goes back to the model as a must-fix (step "Must fix: it does not do what you
  asked: …"); on the last attempt the widget is dropped, never announced or offered to keep, and the chat says what it
  lacks and what would make it possible. `Purpose.serves` is evidence only the maker makes: it stirs and the judge
  found it does the ask. A judge that does not answer leaves it `Unjudged`, and the Keep line says so.
- **No examples from runs in the maker's words**: the brief, the `project-widgets` skill and the apps guide name no
  particular tool; a project command is `<tool>.<verb>`.
- Tests: `test/pbt/maker/pbt_maker.ml` (motion over generated trees, the evidence table, the verdict's JSON, a still
  stub sent back on every attempt and never seen running), `test/e2e/widget-asks.mjs` (a stub sent back by its
  stillness and by the judge, never offered to keep, its chat plain).

## 2026-12-21 · D112 amended 2026-12-21: the agent proposes a project command, the person allows it, TeaIDE writes it

- **The cause.** On Nov 30 a widget around a project's own CLI (a query on the left, a generator's output on the right)
  worked through `terminal.run_command`. D112 replaced that with typed commands in `.teaide/commands.json` and said
  "the maker does not write `commands.json` itself: the declaration is the person's". So since Dec 5 such a widget
  needed a person to write JSON by hand, and in a project with none the maker could only say what was missing.
- **What changes.** The declaration is still the person's: their yes, not their typing. The agent proposes it, the
  person allows it, and the core writes it.
  - **The maker looks before it proposes.** When a tool is needed and `Commands` has none, the maker looks at the
    project read only (`Look: <path>` lines; a folder answers its entries as git lists them, a file its text, at most
    12 000 characters, inside the project only, `Chat_files`), at most six rounds. Nothing in its words names a
    tool, a language or a build system; it finds the program in the project's own build files, docs and sources.
  - **A typed answer, never free text.** It answers one JSON block of `Project_command.declaration`
    (`{ name, entry }`, the entry the same fields a person writes), whose schema the brief gives from
    `[@@deriving jsonschema]` on the type that reads it. `Project_command.proposed` reads it with `Derived.read` and
    parses the entry with the same parser `.teaide/commands.json` goes through: holding a `proposal` is evidence it
    would declare. One that does not fit goes back to the model with why.
  - **The card** (`consent_call` `command_proposal`, asked as the agent's consent; board
    `ConsentSheet.dc.html?proposal=draft`, approved 2026-12-21): "Add <title> to this project's commands?", the
    program and its arguments, each choice with its words, a word, the input, whether it only reads or changes files
    and its time limit, and behind a link the exact entry TeaIDE writes. Add command or Deny; no Always, so every
    proposal is asked.
  - **On Add command the core writes** (`Project_command.written`): it adds the entry to `.teaide/commands.json`,
    keeps every command there, refuses a name already declared and a file that would not read, writes through a temp
    file and a rename, reads the file back, and hosts `Commands` again. The maker goes on in the same session with the
    command in `Commands` and builds the widget. Deny writes nothing, and the chat says the command was not added.
  - **Every later call is as D112 has it:** sealed, in words, and asked; Always binds to the declared shape.
  - The file now also reads a parameter in the compact form TeaIDE writes (`["choice", [...]]`, `["word", "..."]`,
    `["input", "..."]`), beside the object form people wrote before.
- **The native session** reaches the same through TeaIDE's MCP tool `integration__declare`,
  with the same schema, `proposed` and `written`.
- **Threat model.** An agent still cannot write `.teaide`: its file tools withhold it and contained runs prune it. Only
  the core writes the file, and only on the person's yes to a card that shows the whole entry. A proposal widens
  nothing a run may do: every run is still contained (no network, writes only in the clone, a `changes` command's
  writes go to review) and asked. A proposal cannot replace a declared command.
- **Tests.** `test/pbt/core/pbt_project_command.ml`: a generated proposal that fits is written and reads back as
  proposed, every command declared before stays as it was, a second write of the same name is refused, a project with
  no file gets one; a proposal that does not fit (an unknown slot, the input as an argument, two inputs, no choices, a
  choice with no slot, seconds out of range, an unknown reach, a bad name, a missing field) is refused, and a refused
  write leaves the file byte for byte; the schema asks for every field. `test/e2e/command-proposal.mjs` (replay, no
  tokens): the maker looks, proposes, the card shows in words at 390 and 1440 with Deny and Add command and no
  Always, nothing is written before the answer, Add command writes the file through the core, the maker's next turn
  names the command, the widget builds and runs, the command answers sealed, and Deny writes nothing.

## 2026-12-21 · No Do it in a chat on your own agent

- **The bug** (the maintainer's pass on native-try): a chat on Claude Code answered "can you build the project?" by
  building it in its own session and reporting the failure; the reply offered Do it, and Do it started a goal through
  the planner, which failed the old way. Separately, the turn stopped at "library not found": its sealed
  `session__shell` has no network and writes only its copy of the project, so the package manager could not even
  look, and a call that changes the computer was refused with "call Node.startWork", which the same instructions
  forbid for code.
- **No Do it there**: a chat bound to a session of the person's own Claude Code or Codex (`Continuing` or
  `Branching`) is never offered Do it; it showed even after a finished, successful answer. Its agent acts itself, or
  asks in words and the person answers in words. A hosted chat keeps the offer. An offer already in a journal still
  works: on a build whose code edits run `In_session`, Do it in such a chat sends "Do it: <the question>" to that
  chat's own session (`chat.start` → `chat.say`), creating no goal; a hosted chat and a `Through_work` build start
  work as before. Apps and clones still go through `start_work`. A native chat builds widgets in its own turn
  when the widget tools are available. Continue on a paused goal and Retry act on an existing goal. A message
  after a goal ends is a turn of the session.
- **A turn asks before it changes the computer**: in that mode a call that changes something outside the project
  (`terminal__run_command`, any integration's changing tool) waits on the chat's existing card, "Run <command> on
  this computer?" with Run it and Not now, and runs on Run it. The instructions say the shell is sealed, send what
  needs the network or the computer there, and add one rule: when a build or a check fails, find the cause and fix
  it, or propose the fix and run it once the person agrees; never stop at reporting.
- Tests: `test/e2e/person-path.mjs` step 8 (a doubtful question answered in words with no Do it; the person's yes in
  words writes the file through the session's own tools, no `start_work`, no goal, still no Do it; a command on the
  computer waits for Run it and runs after it).

## 2026-12-22 · A greeting gets an answer, a follow-up stays in its chat, the reply follows the person's language

A person's first words on Home ("Hello, how does work?") started a goal in General. Its planner was told that a greeting
or a question is "no work", wrote that in its public update, was sent by the driver's guess check to look at General's
empty folder (Searched "^# ", 0 matches), and ended with "nothing to change". The reply came in Russian; the person's
question about it in the same chat went to Ask, which opened a second chat and left the first at "Sending".

- The planner answers a message that asks for no change: its reply to the person goes in `no_work`, never "there is no
  work". It is told where the chat is (General holds no project; a question there is about TeaIDE or anything else).
- In General a planner's first reply that reads as a plan is taken as it is: there is no project to look at, so the
  driver's "you have not looked yet" turn is cut short.
- A question to a goal that is not running is a turn of the same goal, planned, in the same chat (`Agents.followed
  ~heard:`Question`); `Agents.Questioned` is gone.
- Every prompt the person's reply comes from (the chat's turn on every transport, the planner) says to write in the
  language of the person's latest message, over any standing preference. A native Claude Code chat still reads the
  person's own `~/.claude` settings and CLAUDE.md, which TeaIDE does not strip.

## 2026-12-22 · Connect over SSH from Home's prompt; where the ssh hosts lead is the owner's own

"connect ssh" with a project open started a planner goal that asked which machine to connect to. Now Home's prompt
reads the words with the shell's existing reader (`Asked.connecting` over `Asked.read`, no new word list) and opens
board O's Connect over SSH sheet (`Ssh`, on `Ui.Sheet`), as ⌘K's Connect to a machine over SSH does.

- **Hosts.** `machines.ssh_hosts` resolves every Host of `~/.ssh/config` with `ssh -G` (with `-F` when `$HOME` is not
  the account's own), never by reading the file by hand. Its touch is `Touch.Ssh_hosts`: a call from the owner's own
  shell socket (`Listener.channel` is `Shell_socket`, principal `Launch` or `Phone`, under `Hub.owners_own`) reads it
  with no card while the call lasts; an agent's call asks the ordinary card; MCP, widgets, guests and work left behind
  get `Owner_only`. Nothing else the shell calls is guarded differently.
- **Connecting.** The daemon tells each host's stage (`Joining`: signing in, installing with the bytes on the host and
  the release's size from its HEAD, starting); the sheet polls `node.hosts`. The release downloads into a folder of its
  own whose script stops curl and removes it on TERM; `node.disconnect` while it connects kills it, so Cancel leaves
  the host as it was. After the install, Cancel only stops the start and says so.
- Not yet: the launcher's own prompt still uses its AHost field; "Last connected" and the TeaIDE version on a host are
  not kept, so the roomy view leaves those rows out; recent folders show for a connected host only, without git state.
- Tests: `test/pbt/integration/pbt_gate.ml` (every kind of caller), `test/pbt/listener/pbt_listener.ml` (only the
  owner's socket reaches the owner's path), `test/pbt/layout/pbt_asked.ml` (the reader), `test/pbt/machines` (ssh -G's
  lines), `test/e2e/ssh-sheet.mjs`.

## 2026-12-22 · A sound a press loads plays for whoever pressed

Founder's bug on 0.1.5: his wife, a guest of his chat, pressed a track in his Music player widget; the ask for the
preview's host went to him, he allowed it, and nothing played for anyone. Three causes, each fixed:

- **Nothing started the player.** `Media.load` only gave the widget an address, and `Media.sound` drew a paused
  `<audio controls>` for everyone. Now `media.load` from a press answers that press's socket alone with
  `info media_loaded {widget, address}`; the shell keeps it in `Widget.Local.played` (`Ui.Content.Start`), and the
  player's `x-media` (Melange, in `elements/x_controlled.ml`) starts it in the presser's browser, once per press.
  Everyone else sees the same player, paused. No new widget API: a widget that loads a sound on a press plays it.
- **A browser may hold it.** After an owner's approval the press is over, and a browser that plays sound only within
  a press (Safari; Chrome after five seconds) refuses. Then the player says "Press play to hear it." under it, until
  the presser presses play; one that cannot load says "This sound did not load here." Never a silent no-op. The
  wording has no board yet (DESIGN.md: it needs approval).
- **A guest never got the address.** The signature rode in `?key=`, which a guest's veil (`Chat.Redaction`, a named
  secret) turned to `[redacted]`, so her screen drew "This is not one of this widget's own addresses." The address is
  now `media/<widget>/<signature>/<URL, base64url>`, with no query.
- **Through the cloud.** A phone or a guest on app.teaide.dev could not load `media/…` at all. The core answers the
  same path on a cloud side (`Relayed`, `Invited`) with the URL in words instead of a redirect, and `x-media` asks it
  through `TeaidePhone.media` over the sealed stream, then loads the URL itself. Recordings (`clips/…?key=`) still do
  not reach a guest.
- The ask stays the owner's (15011e39): his widget, his host. When someone else pressed, it says so ("Asya pressed
  Music player: allow it to fetch data from audio-ssl.itunes.apple.com?"). One Allow once serves one press, which then
  completes for whoever pressed; Always for this widget, or the host in app.json, asks nothing next time.
- Tests: `test/pbt/clips` (the address opens only for its widget and signature, and the veil leaves it whole),
  `test/pbt/listener` (the Mac's screen is redirected, a cloud side told the URL), `test/e2e/widget-sound.mjs` (the
  guest's press plays in her browser, the owner's copy stays paused, and a browser that holds it asks for her press).

## 2026-12-23 · A chat's shell runs in its checkout

- **The bug** (the maintainer's pass): a chat in this repository ran `head docs/roadmap.md` for over 12 minutes with no
  answer. teagent's contained shell copies the whole project before every command, and the folder held 4.7 million
  files, 4.5 million of them in agents' nested worktrees. Stop marked the turn stopped and the copying went on: a call
  from the chat's own Claude Code or Codex arrives over MCP as a task of its own, which the turn's end did not reach.
- **Widgets stay on teagent; a chat runs in its checkout**, as Paseo, Cursor and Zed do. `Checkout_shell` runs
  `session__shell` in the chat's folder under Seatbelt, or bwrap on Linux: no network; writes only to the checkout and a
  temp folder of its own; `.git`, `.teaide` and the settings of agents and editors read-only; secrets, `.env` and
  TeaIDE's private state unreadable, as in the copy. A line `Shell_reach` reads as only reading may write nothing.
- **The agent keeps TeaIDE's tools**, not its own Edit and Bash: one set of rights, one Stop and one diff for every model.
- **git tells what a command changed**: the files that differ from `HEAD` are read before and after it, so nothing is
  copied and ignored files cost nothing. Each command's changes are a diff of their own, and Discard works on them. git
  gets 10 s; past that the command still runs and the agent says its changes cannot be discarded one by one. Changes
  inside submodules are not told.
- **Stop kills the command's process group** and still records what it wrote. A process that starts a session of its own
  (`setsid`) escapes the group.
- **On Linux** the command runs in a session of its own (`setsid`), since `dash` makes no process group without a
  terminal. bwrap can only cover a path that exists, so a settings file the checkout lacks (`.mcp.json`, `.envrc`) is
  held by an empty read-only one for as long as the command runs, and it is removed after.
- **Still in a copy**: a folder with no git commit, a changing command of a model on a key in a question, goals'
  workers and widgets' commands. Stop now ends the first two.
- **Stop reaches integrations too.** A call the turn no longer waits for sends MCP's `notifications/cancelled`; TeaIDE's
  own servers (`integrations/cancelling.ml`) end the command it runs. Before, the chat said Stopped and
  `terminal__run_command` went on.
- **A line that only reads asks nobody**, in `terminal__run_command` as elsewhere (`Consent.reach`); private files
  still ask. The agent is told to run every command with `session__shell` first, and to say in one sentence what it is
  about to do before its first tool call.
- **Nothing holds a message back.** The first message in this repository waited 42 s: the code index's pass held its lock
  while a language server listed every file's symbols. The pass asks the server outside the lock now. A turn of the
  chat's own agent waits at most 2 s for integrations that still connect and 0.5 s for the code map, then goes on
  without them; the map is there by a later message.
- Tests: `test/pbt/core/pbt_checkout_shell.ml` (generated scripts: the record equals the disk and putting it back restores
  it; the sandbox's edges; Stop, the time limit and leftovers), `test/e2e/chat-shell.mjs`.

## 2026-12-24 · Grooming a task: two models think it through before any work

- **Any two connected models**, picked in the chat's model menu under "Think a task through first, with". It holds for
  one message. A project with one model gets that model a second time, in a chat of its own. The agent can offer it
  (`groom_task`), once in a chat, and the person's own words start it too.
- **A person starts every round, and only Start changes code.** A round is two drafts written apart, one comparison and
  one written task (`core/groom`, `core/converse/grooming.ml`); an answer that cannot be read is asked for once more,
  then the round fails and says at whose seat. The seats' turns have only the tools that read
  (`Session_tools.reading`).
- **State is a snapshot in the log**: each step is a `groom.changed` event with the whole groom, the last one wins. A
  round under way when the core restarts is marked failed, never resumed.
- **Plans answer only their owner.** Every step that calls a model checks both models of the pair against who asks; a
  guest needs both on API keys.
- **Rooms and goals have no pair.** A room already holds several agents.
- Tests: `test/pbt/groom/pbt_groom.ml`, `test/e2e/groom.mjs` (a fake OpenAI-compatible endpoint with a fake Codex).

## 2026-12-24 · The code index lives in SQLite, and nothing holds a project's files

- **Why.** On a made-up project of 40 000 files the core grew to 1.2 GB, most of it the index: every definition and up
  to 2 000 words a file, as OCaml values. With the index in SQLite it stays at 190 MB, what it takes with no index.
- **SQLite for definitions** (`core/code/database.ml`, `index.ml`; the SQL in `core/code/sql`, checked by sqlgg). One
  file a project, `.teaide/index/code-1.db`, which also keeps its worktrees' files, so a text both have is read once. A
  damaged file is made anew; a folder that cannot be written gets a temporary one. The name carries the format.
- **ripgrep for words** (`uses.ml`). How often a name is used is counted when asked, for the names a symbol query answers
  with and those of the map's 40 nearest files. Releases ship `rg` beside `teaide`, so a server needs nothing
  installed; a developer's build takes the one on the PATH, else the core's own scan.
- **Looked at and left:** zoekt (a Go program of its own, wants ctags), tree-sitter's OCaml bindings (0.1.0, OCaml's
  grammar only), lmdb (keys and values only, so search by name would be ours to write), `ocaml-index` (OCaml only, after
  a build).
- **Three places read whole files of any size.** Beside a 600 MB dump: a search without `rg` took 1.9 GB, now 7 MB; a
  chat's changing command took 1.3 GB, now 4 MB, for `Checkout_shell` kept every untracked file's text while the command
  ran; and `git_changes` drew an untracked file's diff at any size. Now the scan leaves out files over 1 MB, a command's
  record keeps at most 64 MB and no file over 8 MB (a change to a larger one is not told), and a large untracked file
  shows as large.
- **Tests:** `test/pbt/code` and `test/pbt/core/pbt_checkout_shell.ml` hold the heap to a bound beside a 300 MB file and
  with 100 000 definitions, and make a damaged index anew.

## 2026-12-25 · A plan is a tool call, not Markdown

- **The plan comes from `node.plan`,** the same tool for every model: the whole list on each call, each step `todo`,
  `doing` or `done` with its words. TeaIDE times the steps from the log, so no model says how long it took.
- **A step is a variant with its words, not a record.** The bridge that gives tools to Elm programs hands a list of
  records over as a string of JSON; a list of variants arrives typed (`Node.Doing "Read the parser"`).
- **When the turn ends, nothing is left running.** A step the agent never finished goes back to not started.
- **Charts, metrics and next steps are fences,** read whole or not at all: a malformed or growing one stays text. Next
  steps are a closed set (apply, run tests, open a place), and what they start asks for permission as usual.

## 2026-12-25 · A core reads a project when somebody looks, never whole

- **Why.** On a server with a monorepo three cores took 14 GB in two and a half minutes, with no window open. On a
  made-up project of 600,000 files one core of 0.1.13 took 3.4 GB in 70 seconds. Three causes:
  - **Every read tool was called at start** (`Hub.opened`), to show the model an example answer: the whole tree, git's
    hotspots, which read every file in the history, a build. Now a tool that declares the shape of its answer is not
    called, and all of TeaIDE's own servers' tools declare it. A test starts each server and finds no call.
  - **The Explorer asked for the whole tree**, every three seconds, drawn or not. Now it asks for the root and the
    folders that are open (`open`), and one entry of each folder beside them, which shows that it opens.
    `directory_tree` with no `open` stops at 20,000 entries, nearest the root first, and enters no linked folder.
  - **Nothing rested.** A source is now read once while no compositor is attached (`Display.presence`,
    `Hub.attend`), again once one is, never twice at a time, and rests nine times as long as it took. The code index
    follows the same rule.
- **Looking is asking for a surface.** The daemon stays connected to each core to read its log, so a session counts as
  somebody looking only once it asks for a surface (`Display.standing`); counting every session kept git reading for good
  after the window closed.
- **Measured** on macOS, the same project: 77 MB for the core and 9 MB for git's server with no window, at most 140 MB
  with one. On Linux with three projects (600,000, 40,000 and 1 files), two windows opened and closed: 0.1.13 took
  4.8 GB, still growing, and 208 CPU seconds in 80; now 1.3 GB, level for two minutes, its largest core 407 MB, and
  under a tenth of one processor.
- **A host's older TeaIDE is never used in place of this one.** When this version has no release to put there, the
  connect fails with `binary_mismatch` and names the version the host holds; it used to run the old one silently.
- **A tree row that gains children is a new row** (`Widget.elm`): Carbon's `cds-tree-node` does not see children that
  come after it was drawn as a leaf.
- **Left:** the agent-facing `search_files` still walks up to 200,000 files a call.

## 2026-12-26 · What needs a project's code asks for it, wherever it is

Before a person lets TeaIDE run code from a folder, the core holds its servers back. Only a chat asked for that; the
terminal said "unreachable" for 20 seconds and a widget said its integration was off. The hub now tells a held server
(`Held`, `Untrusted`) from one that is off or not connected, and the shell answers it in one place (`Trust.elm`): the
system sheet, once something the person opened needs it. The home screen and the Editor ask nothing, and what is drawn
ahead behind another screen waits until it is on screen. Allow starts what waited, with no reload.

## The light theme (2026-12-27)

- **Roles, not steps.** `home.css` held about a thousand fixed colours. Each became a role with a dark and a light value, and the dark values are the old ones, so the dark theme did not change.
- **A cookie, because of ports.** The Mac app opens each project on its own port, and `localStorage` is per port. A cookie of 127.0.0.1 is not. `localStorage` stays as the second copy, for browsers that drop script cookies after a week.
- **Always dark.** The phone's pill and full-screen pictures keep the dark roles in either theme.
- **The Mac window** reads the page's `theme-color`, so no bridge was added.
