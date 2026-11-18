# TeaIDE: specification for Claude Code

Nov 17, 2026 · @Mr

## 1. What we are building

An IDE in which a person does not write code. They watch agents write it and make decisions. The name is TeaIDE; the package, repository and directories are lowercase: teaide.

Principles that must not be broken:

- **The person reviews, not writes.** The main object on screen is a diff and the evidence for it. A whole file opens rarely, as a portal in the center of the screen. It can be edited by hand, but that is a fallback path, not the main one.
- **One infinite canvas.** No side panels, tabs or file tree. The level of detail changes with zoom: far out is the system graph, closer are the agents, up close is the diff.
- **The links are real.** The graph is built from LSP server responses. It is not drawn by hand and not guessed by a model.
- **Trust through evidence.** Code is not hidden. The person is shown what the machine has checked, and stops opening the code on their own.
- **Everything is a widget.** Built-in screens and widgets the user asks the model for are assembled from one catalog of primitives and written in one language.
- **Integrations are our own drivers, not MCP.** Each integration is a typed module with effect classes.
- **The look is not chosen yet.** The visual direction is chosen separately, after comparing several variants of one screen. One thing is fixed: no side panels and no tabs, and motion shows state.

## 2. Architecture and stack

The core is in OCaml; everything the person and the model write is in Dartea (an Elm dialect). The model is the same as a browser's: a native engine and a language that lives inside it.

| Layer | Language | Where it runs |
| --- | --- | --- |
| Core: daemon, LSP servers, sandbox, policy, journal, event log, widget interpreter | OCaml 5.4, dune | Native process |
| UI shell: canvas, camera, `Widget` tree renderer, input | Dartea | Compiled to JS, in a webview |
| Built-in screens | Dartea, the same `Widget` primitives | In phases 1–4 compiled into the shell |
| Widgets from the model | Dartea, one `.elm` file | Interpreted in the core; only the finished `Widget` tree goes to the webview |
| Agent programs | Dartea | teagent interpreter in the core |
| Wrappers for imperative libraries: diff, terminal, large graph | OCaml via Melange and small JS facades to the libraries | In the webview |
| Application window | In phases 1–3 a browser on localhost, then Tauri with the core as a sidecar | Separate process |

TypeScript is not used in the project.

Existing repositories everything stands on:

- [jongleb/teagent](https://github.com/jongleb/teagent) — the agent: a typed program, permission checks at compile time, an interpreter into an effect tree, budget, journal, policy, sandbox, replay and rollback.
- [jongleb/dartea](https://github.com/jongleb/dartea) — an Elm-to-JS compiler without a virtual DOM: a template is cloned, and only the changed places are updated.
- [jongleb/meltea](https://github.com/jongleb/meltea) — not used in this project; the decision was made in favor of one language for UI and widgets.

**Effect boundary.** No generated code reaches the webview, and the webview has no access to the network, files or integration tokens. The shell receives a `Widget` tree from the core and sends input events back. Every widget `Cmd` originates in the core, passes through budget, journal and policy, and returns to `update` as a `Msg`.

**Two executions of one language.** Dartea is compiled to JS for the shell and built-in screens, and interpreted in the core for agents and widgets. Built-in screens are written with the same `Widget` primitives, so later they can move to interpretation without a rewrite. Parity of the two backends is checked by a shared set of programs.

Proposed monorepo layout:

```
teaide/
  core/       OCaml: daemon, teagent as a library, widget interpreter
  protocol/   event and Widget tree types in OCaml + Elm decoder generator
  shell/      Dartea: canvas, camera, Widget renderer
  screens/    Dartea: built-in screens
  elements/   OCaml + Melange: x-diff, x-editor, x-term, x-graph; define.js registers custom elements
  drivers/    integration modules and the OpenAPI generator
  widgets/    project widgets, .elm files
  app/        Tauri, appears in phase 4
  docs/       this specification and the decision journal
```

### UI foundation

The shell is a Dartea program in the usual Elm architecture. Controls are not written from scratch: we take an open web-components kit, and `Widget` primitives are rendered with its elements. Third-party code is always attached as a custom element: for Dartea it is a plain `Html.node` with attributes and events, and no ports are needed. The only things of our own here are what no kit has: the canvas, nodes, theme and motion.

| Task | What we take |
| --- | --- |
| Shell architecture | Dartea, `Browser.element` |
| Controls: buttons, fields, dialogs, menus, tabs, tooltips, trees | Web Awesome, free core; no Pro components |
| Theme | Tokens in CSS custom properties on top of the kit theme |
| Styles of our own parts: canvas, nodes, indicators | Plain CSS on the same tokens |
| Animation | CSS and the Web Animations API |
| Highlighting and diff | CodeMirror 6 (merge extension) and the `diff` package inside `x-diff` |
| Editor | CodeMirror 6 inside `x-editor` |
| Terminal | xterm.js inside `x-term` |
| Graph with thousands of nodes | sigma.js and graphology (WebGL) inside `x-graph` |
| Layout | elkjs for the agent graph, d3-force for the symbol graph |
| Charts in widgets | Pure Elm packages, once Dartea has `Array` |
| Icons | Lucide, inline SVG |
| Build | dune for OCaml and Melange, esbuild for the bundle, `dartea make` |
| Window | Tauri 2 from phase 4 |

The wrapper module over the kit (typed functions instead of `Html.node` with strings) is not written by hand. It is generated from the kit's component manifest, if the package ships one; check at install time.

Not used: React and everything tied to it (React Flow, tldraw, shadcn, Radix), Tailwind, TypeScript. Monaco is not needed: reading, diff and editing go through CodeMirror 6. Kits whose interactive components are brought to life by a separate script over finished markup (for example, Basecoat) do not fit: Dartea's renderer changes the DOM itself, and such a script would have to be rerun after every update.

**Melange wrappers.** A custom element needs a class that extends `HTMLElement`, and Melange does not emit such classes. So `elements/define.js` contains one function that registers the element and calls lifecycle callbacks passed in from OCaml. The logic is written in OCaml, and it reaches the libraries through JS facades (see "Role of Melange").

**Tauri.** The shell talks to the core over WebSocket, so the Tauri JS API is barely needed: a few `external`s for window control are enough. The main work is packaging the core binary as a sidecar for each platform and signing the app.

**Code editor.** A VS Code fork and Monaco are not needed. Reading, diff and rare manual edits go through CodeMirror 6: the file portal opens it read-only, the E key enables editing, and the element is called `x-editor`. Completions, go-to-definition and diagnostics come from the LSP servers the core already runs for the graph. A manual edit enters the log as `diff.staged` with a human author and passes the same checks as an agent's edit. For a large edit there is an "open in external editor" action.

### Editor libraries: what to lay down from the start

These decisions are cheap at the start and expensive later: they define the event format and the element APIs.

1. **One library for all code text.** Reading in the portal, editing and diff go through CodeMirror 6; the diff is its `@codemirror/merge` extension. Shiki stays only for static code fragments in agent messages and widgets.
2. **Edits are change sets with a document version, not whole files.** An agent may change a file while the person has it open. Each edit carries a base version; an edit on top of a stale version is rebased, not allowed to overwrite someone else's. An open editor never receives the whole document again, or the cursor jumps.
3. **One position type for the whole protocol.** LSP counts columns in UTF-16 units by default, OCaml strings are UTF-8 bytes, CodeMirror counts in UTF-16. In the protocol a position is a line and a column in UTF-16; conversion to bytes happens in one core module and is covered by tests on non-ASCII text.
4. **Anchors survive edits.** The "written by agent" block, provenance, diagnostics and agent questions are bound to text ranges. A range is stored with the document version and is recomputed through change sets; line numbers are not stored in events.
5. **The editor element is declarative from the outside.** `x-editor` inputs: version and change sets, a list of decorations (range and kind), diagnostics, read-only mode. Outputs: a change set, cursor position, hover, completion request. Selection, scrolling and undo history live inside the element.
6. **Undo is split by author.** Agent edits do not enter the person's undo history.
7. **Two channels between core and shell.** The ordered log from section 3 is for what is persisted. Terminal bytes, LSP requests from the editor and cursors go through a separate non-persisted low-latency channel; they are not written to the log.
8. **Syntax tree in the core.** LSP gives links but answers slowly. For symbol boundaries, folding, highlighting of languages whose CodeMirror grammar is weak (OCaml, Elm), and grouping the diff by function, the core needs fast file parsing. The candidate is tree-sitter; check the existence and quality of OCaml bindings before phase 2.
9. **Keyboard layouts.** Vim mode is attached as an extension; room for the setting is reserved from the start.

CodeMirror has extensions for collaborative editing and an LSP client; check their state before writing items 2 and 7 ourselves.

### What else we take ready-made

| Task | Candidate | How it is attached |
| --- | --- | --- |
| Pan, zoom, inertia, trackpad gestures | d3-zoom | `x-viewport` element: Dartea nodes inside, a transform event outward |
| Palette with ready scales and contrast | Radix Colors | CSS variables, placed into the theme tokens |
| Charts in widgets before `Array` exists | uPlot | `x-chart` element |
| Agent messages in Markdown | markdown-it and Shiki | `x-markdown` element |
| Complex state animation | Rive | `x-rive` element, only if the chosen visual direction requires it |
| Command palette, toasts, splitters, trees | Web Awesome components | Assembled from the kit's dialog, field and list |

Licenses: the project takes only MIT, BSD, ISC, Apache-2.0, and OFL for fonts. GPL, AGPL and licenses that restrict commercial use are not taken; the license of each dependency is checked when it is added.

### Role of Melange

Melange is needed in two places, and the second matters more than the first.

- **Element logic.** Converting core events into decorations, element state and input handling are written in OCaml.
- **Code shared by core and webview.** Protocol types with codecs, applying change sets and recomputing positions are one OCaml module, built both natively and to JS. This way the two sides cannot disagree on how an edit is applied.

There is no need to bind the whole CodeMirror or sigma.js API in OCaml: it is large and built on object composition. For each library we write a JS facade of 100–200 lines with a narrow set of functions (create, apply changes, set decorations, subscribe to events), and OCaml binds to the facade. The facades, together with `define.js`, are the only hand-written JS.

Melange code is not linked to Dartea directly: the boundary between them is the custom element's properties and events. Both outputs are ES modules, and one bundler builds them together with the npm dependencies.

## 3. Core ↔ UI protocol

The only channel is an ordered event log over WebSocket in JSON. UI state is a fold of the log, so the same log gives the timeline, replay and later collaboration.

An event from the core:

```json
{ "seq": 1042, "ts": "2026-11-17T09:12:03Z", "session": "s_7f", "kind": "agent.step", "payload": { } }
```

Properties that must hold:

- The log is append-only; `seq` is monotonic within a project.
- After reconnecting, the UI requests events since the last `seq` and arrives at the same state.
- The log is saved to disk in `.teaide/log/` and survives restarts.
- Event types are described once in OCaml in `protocol/`; Elm types and decoders are generated.

Event kinds in the first version:

| Kind | When |
| --- | --- |
| `goal.created` | The user entered a task |
| `agent.spawned`, `agent.step`, `agent.finished`, `agent.failed` | Agent lifecycle |
| `agent.touched` | An agent read or changed a symbol or file |
| `diff.staged`, `diff.accepted`, `diff.returned` | Changes and decisions on them |
| `check.started`, `check.result` | Build, tests, LSP references |
| `decision.asked`, `decision.answered` | A question to the person |
| `graph.patch` | Graph nodes or links changed |
| `budget.tick` | Token spending |
| `widget.installed`, `widget.msg`, `widget.cmd` | Widgets |

Additionally for widgets and data sources: `source.patch` (rows of a `Bus` source changed), `widget.tree` and `widget.patch` (the core sent a widget tree or a diff of it), `widget.failed` (the file failed the type or permission check).

Commands from UI to core: `input.submit`, `decision.answer`, `diff.accept`, `diff.return`, `file.open`, `autopilot.set`, `widget.event`, `log.since`.

**Input routing.** There is one command line, but requests are of three kinds: a task for agents, a widget, a question. `input.submit` carries the text as is; the core passes it to the model with three tools — `start_goal`, `create_widget`, `answer` — and executes the chosen one.

## 4. The Widget type and the theme

`Widget` is a closed catalog of primitives; both built-in screens and widgets from the model are assembled from it. The model does not draw arbitrary HTML, so any widget looks like the rest of the interface.

Sketch of the type (exact names are settled during implementation):

```elm
type Widget msg
    = Stack Direction (List (Widget msg))
    | Text Tone String
    | Label String
    | Stat { label : String, value : String, tone : Tone }
    | Gauge { value : Float, max : Float, warnAbove : Maybe Float }
    | Sparkline (List Float)
    | Status State String
    | ListOf (List (Widget msg))
    | Table { columns : List String, rows : List (List (Widget msg)) }
    | Button { label : String, tone : Tone, onPress : msg }
    | Input { placeholder : String, onSubmit : String -> msg }
    | Diff DiffRef
    | Log LogRef
    | Graph GraphRef
    | Canvas CanvasRef (List (Widget msg))

type Tone = Normal | Muted | Accent | Ok | Attention
type State = Running | Queued | Done | NeedsYou | Failed
```

`Diff`, `Log` and `Graph` are rendered by custom elements from `elements/`; controls by Web Awesome elements; the rest by Dartea markup.

The `Widget` tree is serialized to JSON only as an internal format between core and shell. The model neither writes nor sees it: it writes Dartea.

The kit's visual language is a draft from the first mockups, not approved, and will be replaced after the direction is chosen. So colors, fonts, radii and animations are defined as tokens in one module; no screen contains these values directly.

| Role | Value |
| --- | --- |
| Canvas background | `#070b10`, 32 px dot grid |
| Node surface | `#0b1219` |
| Accent: running, selected | `#6fe6ff` |
| Attention: waiting for the person | `#ffb454` |
| Done | `#7fe0a0` |
| Text / muted text | `#d7e6ee` / `#8fa5b3` |
| Font for labels, numbers, code | JetBrains Mono |
| Body font | Inter |

Rules:

- Amber has exactly one meaning: a human decision is needed.
- State is never conveyed by color alone: there is always a sign and a word next to it.
- Square corners, 1–2 px lines, no gradient fills.
- Motion means state: a pulse means an agent is changing the node, a running line means the link is affected.
- Interactive elements are kit components or native `button` and `input`; the tap target is at least 44 px, and every action is available from the keyboard.

## 5. Screens

These are six states of one canvas, not six pages. The mockups are on the [design canvas](https://claude.ai/artifact/KPsUVRhZf3Rn82bNqVCq4n); the data on them is made up for illustration.

| Screen | What is on it | How to get there |
| --- | --- | --- |
| Live graph | Symbol nodes and links from LSP, grouped by module. A pulse on nodes an agent is changing; a broken link is highlighted | Far zoom |
| Agents | The goal node and agent nodes: status, current step, diff size, tokens. A node with a question is highlighted and carries buttons | Working zoom |
| Diff | One hunk of a change side by side, below it the list of what LSP says is affected, "accept" buttons and a field for a note to the agent | Close zoom or a click on a node |
| File portal | The file in the center over a dimmed canvas; read-only by default, editing with the E key. Agent blocks are highlighted, with the answer to "why like this?" next to them | Space or search; Esc closes |
| Evidence card | Machine checks, behavior before and after, the argument between agent and reviewer, a blast-radius radar, one question with buttons | From the diff or from the queue |
| Decision queue | A deck of questions, the autopilot switch, a list of what was accepted without the person with rollback, the timeline | The "needs you" indicator |

Common to all states:

- Corner indicators: project and branch, token budget, agent counters, minimap.
- One command line at the bottom center. The phrase "do X" creates a goal and expands it into agent nodes.
- The camera flies to the node where the person is needed on its own; this can be turned off.
- Queue hotkeys: J/K to page, A to accept, R to return, D for diff, Space for portal.

## 6. LSP graph

The core itself starts the project's LSP servers (gopls, ocaml-lsp, tsserver and others) and builds the symbol graph from their requests. The model takes no part in building the graph.

Building:

1. `workspace/symbol` and `textDocument/documentSymbol` give the nodes: functions, types, modules.
2. `textDocument/references`, `callHierarchy/incomingCalls`, `callHierarchy/outgoingCalls` and `textDocument/implementation` give links with a kind: reference, call, implementation.
3. The result is cached on disk in `.teaide/graph/`, keyed by file hash.
4. The first pass runs in the background and shows progress; the graph appears as it becomes ready.

Updating:

- After each `diff.staged`, only the symbols of changed files and their neighbors are recomputed; a `graph.patch` goes to the UI.
- A broken link (a reference to an old signature, an error diagnostic at a call site) is a separate kind of link, not the absence of a link.
- The `agent.touched` event links an agent to a node; the pulse is drawn from it.

Display:

- At far zoom, nodes are aggregated by module and package; symbols expand on approach.
- Layout is computed outside Dartea (elkjs or d3-force via a port) and cached, so nodes do not jump between runs.
- A graph with thousands of nodes is drawn on canvas or WebGL inside `x-graph`, not as DOM nodes.

The blast radius of a symbol is the number of nodes reachable from it along incoming links in one and two steps. It is used in section 7.

## 7. Review

Review is the person's main work in the product, so the diff and everything around it are made better than the editor.

**Diff**

- Changes are grouped by intent, not by file: a claim as the header, and under it all the hunks that implement it.
- A hunk is shown side by side with intra-line change highlighting; unchanged parts are collapsed.
- Implementation: the custom element `x-diff` on CodeMirror 6 and its merge extension, the same library as in the portal and the editor.
- The diff itself has no editing: the person writes a note, and the agent redoes the hunk. Manual edits are possible in the file portal.

**Evidence card.** For each change the core collects:

| Evidence | Source |
| --- | --- |
| Types check | The project's build command in the sandbox |
| Tests | The test command; how many passed, how many are new |
| References intact | LSP diagnostics and broken graph links |
| Behavior before and after | The same request or scenario on the old and new version |
| Reviewer opinion | A second agent reads the diff and asks the author questions; the dialog is saved |
| Blast radius | The graph from section 6 |

**Autopilot.** Decides which changes are accepted without the person. Implemented on top of the teagent policy layer.

| Level | Accepted on its own | Asks the person |
| --- | --- | --- |
| L1 | Nothing | Every diff |
| L2 (default) | All checks green and radius not above the threshold | Everything else |
| L3 | Everything that does not break the contract | A failed test, a changed public signature, an irreversible effect |

The radius threshold for L2 is an open question; start with 2 and tune in practice. Every auto-acceptance is visible in the list and is rolled back with one action. Irreversible effects are never accepted automatically at any level.

**Timeline.** A slider over the event log: the canvas state at any moment is the fold of the log up to that `seq`.

## 8. Widgets on request

The user asks for a widget in words, the model writes one Dartea file, and the core checks it, interprets it and sends the finished tree to the shell. This is the product's central feature.

**There is one format: an `.elm` file.** There is no separate JSON format for simple widgets. A widget without behavior is the same file with fewer functions; a widget with a button or an integration is the same file with more.

Example: "I want a widget with progress bars for all worktrees" (names are placeholders).

```elm
module WorktreeProgress exposing (main)

import Bus exposing (Worktree)
import Widget exposing (..)

main =
    Widget.live Bus.worktrees view

view : List Worktree -> Widget msg
view worktrees =
    panel "Progress by worktree"
        (worktrees |> List.sortBy .branch |> List.map row)

row : Worktree -> Widget msg
row w =
    case w.agent of
        Just a ->
            line [ text w.branch, gauge a.step a.stepsTotal, status a.state ]

        Nothing ->
            line [ text w.branch, muted "no agent" ]
```

**Data.** The `Bus` module is a typed catalog of bus sources. Rows are denormalized: the agent is already nested in the worktree, so a widget does not have to join sources.

```elm
Bus.worktrees : Source (List Worktree)
Bus.agents    : Source (List Agent)
Bus.decisions : Source (List Decision)
Bus.tests     : Source TestRun
Bus.budget    : Source Budget

type alias Worktree =
    { path : String, branch : String, dirty : Bool, agent : Maybe AgentInfo }

type alias AgentInfo =
    { name : String, state : State, step : Int, stepsTotal : Int, idleSeconds : Int }
```

Workflow:

1. The user writes a request in the command line; the router from section 3 picks `create_widget`.
2. The core assembles context for the model: the `Widget` and `Bus` signatures and the signatures of only those drivers that a search over the request found.
3. The model writes the file `widgets/<Name>.elm`. It does not ask about an ambiguous request; it picks an interpretation and writes it in the widget's subtitle.
4. While generation runs, a placeholder stands on the canvas.
5. The core checks types and permissions. Errors go back to the model, as in teagent; once the rounds are exhausted, `widget.failed` goes to the log.
6. The core computes the program's effect classes. Only reading `Bus` needs no consent. If there is sending outward or an irreversible action, a consent card is shown listing what the widget reads, sends and changes.
7. The core interprets `view` and sends `widget.tree`. The node appears in the center of the current view marked "draft"; it can be dragged or pinned to the screen edge.
8. A source changed: the core recomputes `view` and sends `widget.patch`. An input event from the shell arrives as `widget.event`; the core runs `update` and sends the diff again.
9. Editing in words: the model receives the current file and the request and returns the changed file. The core reloads the widget and keeps its `Model` if the model type did not change.
10. Removing the "draft" mark keeps the file in `widgets/` under git; a rejected draft is deleted.

Rules:

- The file is the single source of truth. The core watches `widgets/` and reloads a widget on any change, whoever made it: the model, the person or Claude Code.
- High-frequency input (dragging, typing) is handled by the primitives in the shell; only the result goes to the core.
- A widget that crashes during interpretation shows the error in its node and does not affect the others.
- Each widget has an interpreter step budget per recomputation; exceeding it is a widget error, not a core hang.

**What teagent and Dartea lack today** (judging by the README; verify against the code): a long-lived program form (today it is a one-shot `main : Task e a`), core-side subscriptions, permission checks for `Cmd` and `Sub`, interpretation of `view` that outputs a tree and a diff, the `Widget` and `Bus` modules.

**Fallback path.** If in the spike the share of widgets that pass the type check on the first try turns out low, a fast path is added for widgets without behavior: JSON by a schema derived from the `Widget` type. It is not built before the measurement.

## 9. Integrations

Each integration is a driver: a Dartea module with typed functions and an implementation in the core. MCP is not used.

- Each driver function has an effect class from teagent: `Pure`, `Staged`, `Contained`, `Egress`, `Irreversible`. The consent card is built from it and the autopilot works from it.
- A program that calls a function it was not granted does not compile.
- Tokens and secrets are stored only in the core; neither the widget nor the webview sees them.
- Module signatures are generated from the service's OpenAPI spec; effect classes are annotated by hand and checked in review. By default an unannotated function is treated as `Irreversible`.
- The model is given the signatures of only the needed modules, found by a search over the catalog.

First drivers: Slack and GitHub. The order of the rest is an open question.

## 10. Collaboration

A shared canvas is synchronized not by state but by an ordered message log. `update` is pure and deterministic, so every participant gets the same state from the same log.

- Message order is set by one session host node (the owner's core or a small relay server).
- The second participant needs a client: the same IDE or a web viewer via a link. The web viewer is the same Dartea UI without a core and without the right to effects.
- Effects are executed only by the core of the participant who allowed them; consent is not transferred.
- Cursors and presence go through a separate non-persisted channel, not through the log.

This is the last phase. Until then the protocol only must not be broken: no UI state outside the log, except camera and selection.

## 11. Phases and done criteria

Phases 0–4 give a product that can be shown to people; phases 5–7 turn it into a platform. Timelines are a rough estimate for one person with Claude Code, not full-time.

| Phase | What we do | Done when | Estimate |
| --- | --- | --- | --- |
| 0. Spike | Five checks from section 12: canvas, custom element, event stream, first-try widgets, interpreter speed | All checks pass, or what blocks them is written down | 3–5 days |
| 1. Skeleton | Core with the event log, shell in a browser on localhost, canvas with pan and zoom, the `Widget` type and first primitives, agent nodes from teagent sessions, command line with the router | Enter a task and nodes appear on the canvas, statuses change live; restarting the UI restores state from the log | 2–3 wk |
| 2. Review | `x-diff`, diff node, decision queue with hotkeys, accept or return with a note, file portal with edit mode (`x-editor`), "open in external editor" | The "asked → reviewed → committed" loop runs entirely inside; a manual edit enters the log as a diff | 2–3 wk |
| 3. Organism | Graph from LSP, cache, targeted recomputation, aggregation by module, pulse from `agent.touched`, `x-graph`; completions and go-to-definition in `x-editor` through the same LSP servers | On a real repository the graph is readable, and an agent's change shows on it within seconds | 2–3 wk |
| 4. Trust | Evidence card, blast radius, reviewer agent, autopilot L1–L3, timeline; packaging in Tauri | At L2 small diffs are accepted on their own, risky ones go to the queue, any auto-acceptance is rolled back; the app installs from one file | 2–3 wk |
| 5. Widgets without effects | `Widget` and `Bus` modules, interpretation of `view` in the core with tree and diff output, file generation by the model, placeholder, editing in words, watching `widgets/` | The request "progress bars for all worktrees" gives a live widget; editing the file by hand reloads it | 2–3 wk |
| 6. Widgets with effects | `update`, `Cmd` and `Sub` in the core with permission checks, consent card, Slack and GitHub drivers, signature generator from OpenAPI | A widget with an integration asks for consent to send and cannot do what is not allowed | 3–4 wk |
| 7. Collaboration | Shared canvas via the log, relay, web viewer | Two people see one canvas and each other's cursors; the invitation goes out in Slack | 2–3 wk |

Ordering rule: a phase does not start until the previous phase's criterion has been shown live. Phases 1 and 2 must be useful to the author in daily work.

## 12. First task: a Dartea spike

The goal of the spike is to learn in 3–5 days whether the shell can be written in Dartea, before the whole plan is bet on it. The spike code is thrown away; the result is an entry in `docs/decisions.md`.

Five checks:

1. **Canvas.** A container with a CSS transform, pan and zoom with mouse and trackpad, 500 DOM nodes, links in SVG. Ten nodes change status once a second. Measure frame time while panning and while updating.
2. **Custom element.** `x-diff` on CodeMirror 6: logic in OCaml via Melange, library setup in a JS facade, registration in `define.js`; data is passed as a property, and the "accept hunk" event returns to `update`. Check that Dartea's renderer sets properties correctly and does not recreate the element when siblings update. Check the same on two Web Awesome elements: a button and a dialog.
3. **Event stream.** WebSocket through a port: 100 events per second reach `update` with no losses and in the right order.
4. **First-try widgets.** Twenty different widget requests against stub `Widget` and `Bus` modules. Measure the share of files that pass the type check on the first try, and the time from request to finished file.
5. **Interpreter speed.** A widget's `view` over 200 data rows is recomputed by the teagent interpreter 20 times a second. Measure the time of one recomputation.

Decision based on the results:

- The first three pass: UI in Dartea, move to phase 1.
- A check fails that can be fixed in Dartea in days: fix it there, write it down, continue.
- It hits the runtime architecture: the fallback is a shell in React and React Flow, and Dartea stays only as the language for widgets and agents. The author makes this decision, not Claude Code.

Checks 4 and 5 do not affect the choice of shell. If the fourth fails, JSON by a schema is added for simple widgets (section 8, fallback path). If the fifth fails, heavy widgets are compiled to JS and run in the shell, while their effects still go through the core.

## 13. Risks and open questions

The main risk is scope: this is three projects at once (IDE, compiler, agent), and a bug in any one stops the others.

| Risk | How we find out | What we do |
| --- | --- | --- |
| The graph is unreadable on a large project | Phase 3, a repository with thousands of symbols | Far zoom shows modules, symbols only up close |
| The first LSP pass takes minutes | Phase 3 | Disk cache, background pass, the graph grows in front of the user |
| A widget fails the type check on the first try, and the wait gets long | Spike, check 4 | A placeholder during generation; with a low first-try share, JSON as a fast path for simple widgets |
| The JS compiler and the interpreter diverge in behavior | Parity tests | A shared set of programs run through both backends |
| Dartea lacks something from the standard library (`Array`, `Process`, `elm/regex`) | Spike and phase 1 | Add it to Dartea as needed; do not work around it in the IDE code |
| Weak models cannot write Dartea | teagent bench | Widgets on request work only on strong models |

Open questions the author answers:

- [ ] Name chosen: TeaIDE. Still to check that the name teaide is free on npm, on GitHub and in domains.
- [ ] Which models and providers are supported first.
- [ ] Which repository we test the graph on in phase 3.
- [ ] The blast-radius threshold for autopilot L2.
- [ ] Platforms of the first version: macOS only or Linux right away.
- [ ] Where the collaboration relay lives and who pays for it.
- [ ] License and openness of the IDE code.

## 14. Working rules for Claude Code

This specification describes intent; where it differs from the teagent and Dartea code, the code is right, and the discrepancy must be named to the author.

- **Read the repositories first.** Everything said here about the teagent and Dartea APIs is taken from their READMEs, not from the sources. Code examples in sections 4 and 8 are sketches with placeholder names.
- **Start with the spike** from section 12. Do not move to phase 1 until the spike result is written down and confirmed by the author.
- **One phase at a time.** Do not lay groundwork for later phases, except what the protocol from section 3 requires.
- **If Dartea or teagent lacks something, stop and ask for the change.** The author owns the compiler, interpreter, runtime and standard library and will extend them on request. This covers both bugs and missing features: you can always ask for anything; it is the normal path, not a last resort. Stop work on the blocked part and write the request in docs/requests.md: what is needed, why, a minimal example, what exactly is blocked, and what can be done while the change is not ready. Do not work around the gap in the IDE code and do not write temporary stubs. A fork of Dartea or teagent is allowed only for something very IDE-specific and only by the author's decision; most likely it will not be needed.
- **All UI state is a fold of the log.** Exceptions: camera, selection, the open portal.
- **The webview has no rights.** No network requests, files or secrets on the UI side; only the connection to the core.
- **No React and no TypeScript; controls only from the chosen kit.** Imperative libraries are attached only as custom elements in `elements/`.
- **The look follows section 4.** A new primitive is added to the `Widget` type, not laid out in place.
- **Tests.** Core: tests for the protocol and for restoring state from the log. UI: the property "state equals the fold of `update` over the events".
- **Write decisions down.** Every deviation from the specification and every choice it does not cover is a line in `docs/decisions.md` with the reason.
- **Do not invent answers to the open questions** from section 13: ask the author.

## 15. Groundwork: what our own language gives

These are ideas, not tasks: they are not part of the phases, and Claude Code does not implement them without a separate decision by the author. All of them are possible because the compiler, interpreter and runtime are our own, effects are values, and `update` is deterministic.

| Idea | What the person gets | What it rests on |
| --- | --- | --- |
| The compiler talks to the model | Widgets pass on the first try more often and appear faster | Errors in structured form with fix candidates, typed holes, type checking during streaming with early stop, a language grammar for constrained generation where the model supports it |
| Plan before launch | The agent's effect tree is visible before execution; a branch can be cut off, a breakpoint set on an effect | A run with fake handlers; for dependent branches, an upper-bound estimate by abstract interpretation |
| Provenance of every value | A click on a diff line shows what the agent read before writing it; untrusted text does not reach a dangerous effect | Provenance tracking in the interpreter, an information-flow policy |
| Speculative forks | For an agent's question both branches are computed in advance, so there is no waiting | A fork of the log and the worktree; only reversible effect classes run in speculation |
| Precise subscriptions | Thousands of live widgets without load; a widget's skeleton is visible instantly | Analysis of the shape of `view` in the compiler: a static template and the dependency of each hole on data fields |
| Typed state migration | Editing a widget does not reset its state, even if the model type changed | The compiler compares the old and new `Model` and requires a migration function; the model writes it, the type checker checks it |
| One widget, many surfaces | The same widget is shown in a window, in a terminal, as a Slack card, as a static snapshot via a link | The `Widget` tree is data; there can be several renderers |
| A language profile for widgets | A widget cannot hang | A language subset with only structural recursion, checked by the compiler |
| Canvas arrows are real | Nodes are connected into pipelines; incompatible ones do not connect | A node is a program, an arrow is a typed message channel; a program without `view` is a daemon |
| The IDE remakes itself | A request in words changes a built-in screen; everyone has their own IDE | Built-in screens on the same primitives, rollback via the log |
| Portable state | An agent can be put to sleep, handed to a colleague, moved to a server mid-task | `Model` is a pure value, a snapshot plus the log tail |
| Fuzzing before install | A crashing widget does not reach the canvas | Pure `update`, random message sequences |
| Permission diff on update | Consent is asked again only if the widget or driver gained new abilities | The compiler compares the inferred effect sets of the two versions |
| Ready Elm packages | Charts, layouts, animations without porting | Pure Elm packages install into Dartea; first close the standard library gaps, `Array` first of all |

## 16. Undecided: close before phase 1

These questions do not block the spike; they block phase 1. Claude Code does not pick the answer itself: the author decides, and the decision is written here in place of the proposal.

| Question | Why it matters | Proposal |
| --- | --- | --- |
| How several agents share one repository | On the canvas agents work in parallel; without isolation their edits overwrite each other | A worktree and a branch per agent; an accepted diff is merged into the goal branch; a conflict becomes a question in the decision queue |
| Which tree the LSP graph shows | An LSP server per worktree is expensive in memory | The graph is built from the goal branch; unfinished agent edits are overlaid from the `agent.touched` and `diff.staged` events |
| How an agent asks the person a question | The decision queue is the central screen, and the teagent README has no such effect | An `Agent.ask` effect that suspends only its own program and emits `decision.asked` |
| Who splits a goal into agents | "Enter a task and nodes grow" needs a planner | The first program of a goal is a planner: it spawns subtasks via `spawn` and declares dependencies; the nodes and arrows of the working zoom come from this tree |

One requirement is decided and applies from day one, including the spike: **localhost security**. While the shell lives in a browser, any open tab could connect to the core, and the core has a shell. So the core listens only on 127.0.0.1 on a random port, issues a one-time secret token at startup, checks the Origin header and rejects connections without the token.

Questions to the author about teagent and Dartea internals; until they are answered, Claude Code treats them as unknown and checks them against the code:

- [ ] Does the teagent interpreter cover the whole language or a subset for agent scripts?
- [ ] Can the type checker be called as a library with an arbitrary set of modules?
- [ ] Does Dartea's renderer set properties, not only attributes, on custom elements?
- [ ] Is provenance tracked for all values or only for effect results?
- [ ] Which requests does ocaml-lsp support: is there a call hierarchy or only references?
