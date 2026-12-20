# TeaIDE: specification for Claude Code

Nov 17, 2026 · @Mr

## 1. What we are building

An IDE in which a person does not write code. They watch agents write it and make decisions. The name is TeaIDE; the package, repository and directories are lowercase: teaide.

Principles that must not be broken:

- **The person reviews, not writes.** The main object on screen is a diff and the evidence for it. A whole file opens rarely, as a portal in the center of the screen. It can be edited by hand, but that is a fallback path, not the main one.
- **A programmable workspace.** The arrangement of the screen is a program the person and agents edit, layered from TeaIDE's starter pack, team packs, the project and the person. The default is the IDE of the visual research (private); the infinite canvas is one layout. Moving and resizing things is direct manipulation and never needs code.
- **The links are real.** The graph is built from LSP server responses. It is not drawn by hand and not guessed by a model.
- **Trust through evidence.** Code is not hidden. The person is shown what the machine has checked, and stops opening the code on their own.
- **Everything is a widget.** Built-in screens and widgets the user asks the model for are assembled from one catalog of primitives and written in one language.
- **Integrations are our own drivers, not MCP.** Each integration is a typed module with effect classes.
- **The look is Carbon** (as decided in `docs/design.md`); programs compose closed catalogs and cannot escape it.
- **The model decides, people approve.** Decisions are typed agent programs; consequential changes go through review or consent; without a model everything works deterministically.

## 2. Architecture and stack

The core is in OCaml; everything the person and the model write is in Dartea (an Elm dialect). The model is the same as a browser's: a native engine and a language that lives inside it.

| Layer | Language | Where it runs |
| --- | --- | --- |
| Core: daemon, LSP servers, sandbox, policy, journal, event log, widget interpreter | OCaml 5.4, dune | Native process |
| Compositor: layout geometry, input, focus, chrome catalog, surface layer of native primitives, `Widget` renderer | Dartea | Compiled to JS, in a webview |
| Built-in screens | Dartea, the same `Widget` primitives | In phases 1–4 compiled into the shell |
| Workspace program | Dartea, layers of `.elm` files | Interpreted in the core; only the finished desktop goes to the webview |
| Widgets from the model | Dartea, one `.elm` file | Interpreted in the core; only the finished `Widget` tree goes to the webview |
| Agent programs | Dartea | teagent interpreter in the core |
| Wrappers for imperative libraries: diff, terminal, large graph | OCaml via Melange and small JS facades to the libraries | In the webview |
| Application window | In phases 1–3 a browser on localhost, then Tauri with the core as a sidecar | Separate process |

TypeScript is not used in the project.

Existing repositories everything stands on:

- [jongleb/teagent](https://github.com/jongleb/teagent) — the agent: a typed program, permission checks at compile time, an interpreter into an effect tree, budget, journal, policy, sandbox, replay and rollback.
- [jongleb/dartea](https://github.com/jongleb/dartea) — an Elm-to-JS compiler without a virtual DOM: a template is cloned, and only the changed places are updated.
- [jongleb/meltea](https://github.com/jongleb/meltea) — not used in this project; the decision was made in favor of one language for UI and widgets.

**Effect boundary.** No generated code reaches the webview, and the webview has no access to the network, files or integration tokens. The shell receives a `Widget` tree from the core and sends input events back. Every widget `Cmd` originates in the core, passes through budget, journal and policy, and returns to `update` as a `Msg`. Only TeaIDE's own code is compiled into the shell; reviewed or trusted user and team code is interpreted in the core like any widget.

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
7. **Separate channels between core and shell.** The ordered log from section 3 is for what is persisted. Terminal bytes, LSP requests from the editor and cursors go through a separate non-persisted low-latency channel; they are not written to the log. Widget frames go through the display channel (section 3).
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

The persisted channel is an ordered event log over WebSocket in JSON. UI state is a fold of the log, so the same log gives the timeline, replay and later collaboration.

Next to the log run two non-persisted channels: the low-latency channel (section 2, item 7) and the **display channel**, which carries frames per surface, acknowledged and not persisted (`docs/os.md` §4.4).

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

Additionally for widgets and data sources: `source.patch` (rows of a `Bus` source changed), `widget.failed` (the file failed the type or permission check), `widget.live` (a build's first view drew: a screen with its title or a card, and whether it holds a terminal, finds in files or embeds other widgets). A widget's tree goes over the display channel as `display.frame {surface, version, base, edits}`, not the log.

For design (`docs/decisions.md`, "Skills for agents and the design workflow"): `design.shot {shot, agent?, target: page {url} | file {path} | widget {widget}, width, height, label}` (a screenshot kept in `.teaide/design/shots/<shot>.png`, served at `/shots/<shot>.png` to the session) and `design.critiqued {shot, scale, findings: [{check: contrast | hierarchy | spacing | type_scale | overflow | states | density | inset | alignment | word_breaks | clipped_text | gaps | field_icons, severity: must_fix | should_fix | consider | verify, summary, places}]}`.

For the workspace (`docs/os.md` §10): `layout.committed`, `workspace.built {stack, mode}` (the stack of layers that runs, each with its scope, file and source hash; `full` or `safe`), `workspace.failed {scope, path, failure}` (a layer that does not build: the compiler's report, a system key it binds, or a view that is not a desktop), `workspace.fell_back {fallback, stack}` (to the last good stack or to a prefix), `layer.proposed {proposal, scope, path, source, changes, before, after, capabilities}` (a proposed layer waiting in the review queue with its preview and capability diff), `layer.accepted {proposal, path}`, `layer.declined {proposal}`, `pull.landed {snapshot}` (a pull request from GitHub in the review queue: its revision and update time, author, branch, body, labels, `attribution {vendor, signal, also}`, who asked and the task when it says, checks, linked issues, commits, files with their patches, review threads), `pull.ruled {pull, revision, ruling, by, name, review}` (the person's approval, request for changes or comment as GitHub took it), `pull.ended {pull, ending}` (merged or closed on GitHub), `process.spawned`, `process.signalled`, `process.exited`, `usage.sampled`, `pack.installed`, `pack.removed`, `model.picked`, `decision.proposed`, `decision.applied`. For onboarding and the organization (`docs/os.md` §12, §13): `member.joined {person, name, role, team}` (the person the profile names, the first time this project's journal sees them: where the time to a first merged change starts), `access.requested {access, capability, reason, approvers}` (in the requester's journal), `access.asked {access, person, name, capability, reason}` (in an approver's journal: a card in their review queue), `access.granted {access, by}` and `access.denied {access, by, note}` (in both), `work.imported {source, path, objects, links}` (a Jira or Notion export of the organization's inbox, imported). For the team (`docs/decisions.md`, the shared review queue): `review.ruled {item, by, name, role, verdict, stamp}` (a person's Accept or Ask for changes on a diff, a layer proposal, an access request or a pull request's revision, with their role and a hybrid clock stamp), `review.stood {item, standing}` (the item's standing under the review policy when it changes: `approved {by}`, `changes_asked {by}`, `waiting {have, need, owners}`), `goal.asked {goal, by, name}` (who started a goal), `invite.issued {invite, person, name, role, expires, by}` and `invite.revoked {invite, by}` (never the secret), `member.signed_in {person, name, role, entry: launch | invite {invite} | sso {issuer}}`, `member.departed {person, by}`, `github.connected {person, login}`.

Every command needs the right its kind names for the sender's role (`core/team/right.ml`: view, comment, ask, start_goal, steer, rule, answer_consent, invite); otherwise the reply is the problem `not_permitted {right, role}`. Each socket is greeted with the reply `member.admitted {person, name, role, seat, rights, github, invitation}`; `invitation {host, project, folder, expires, scope}` comes only to someone who came in by an invite link, for the guest's Join card and top line. When that invite is revoked or runs out, the guest's socket gets the problem `admission_ended` and closes; a socket opened later with the same link gets the same problem at once. Commands from UI to core: `input.submit`, `decision.answer`, `diff.accept`, `diff.return`, `file.open`, `autopilot.set`, `widget.event`, `log.since`, `layout.commit`, `focus.set`, `display.attach`, `display.acks`, `surface.visibility`, `diff.accept`, `diff.return`, `layer.accept {proposal}`, `layer.decline {proposal}`, `pull.rule {pull, ruling}` and `access.answer {access, answer: allow | deny, note}` are rulings on the shared queue by a person with the approver role: each is journaled as `review.ruled`, answered with `info ruling_recorded {item, standing}`, and carried out once the policy is met (or at once when it asks for changes); `already_ruled` when the person gave the same ruling already. `pull.rule` asks the consent card with the asker `review` and writes one review to GitHub under the ruling person's own token (the owner's through the GitHub integration as configured; anyone else without a connected GitHub gets `github_not_connected`), answering `info ruling_written` for a comment or a `pull_*` problem; `access.answer` needs the policy to name the person an approver of the capability (`not_an_approver`). `github.connect {token}` keeps a person's GitHub token in the vault and answers `info github_saved {login}`. `integration.secret {integration, variable, value}` (owner only) keeps a secret that the integration declares in `needs` in the Keychain and starts that integration live. It answers `info secret_kept {integration, variable}` or `secret_refused {integration, variable, report}`. The value is never journalled, logged or sent anywhere else, and no widget program sees it: `Widget.secret` is a field that the shell draws and sends itself. On the collaboration feed, `person.invite {name, role, hours}` (approvers) answers `invite.minted {person, name, link, invite, role, expires}` and `invite.revoke {invite}` ends one. The core also serves `/sso/start` and `/sso/callback` (OIDC sign-in) and `/scim/v2/Users` (deprovisioning).

**Workspace trust** (`core/trust`, `docs/security/threat-model.md`). Until the owner trusts a folder, nothing it brings runs: only TeaIDE's own `workspace` and `git` servers start (every other entry of `.teaide/integrations.json` stays off, whatever program it names), a `command` model is refused with `model_not_configured {setup: setup_untrusted}`, the project's toolchain is not adopted and `.teaide/agents.json` is not read. The owner's computer (the launch token; not a paired phone) is greeted with `trust.asked {runs}`, the list of what trusting would let run; `trust.grant {runs}` (owner only, `owner_only` otherwise) trusts the folder only when `runs` is still what would run (otherwise the core asks again), answers `info {folder_trusted}` (or `trust_unsaved {path, report}`), and starts what the folder brings. The decision lives in `$TEAIDE_CONFIG/trust.json` (mode 0600), per folder (its real path) and root commit, with a fingerprint of what would run (the list in `trust.asked`, `.teaide/toolchain.json`, `_opam` and `.venv`); a change to it asks again (a budget in `agents.json` does not), except a write TeaIDE makes for the person (switching an integration). `TEAIDE_TRUST=yes` trusts the folder at start, in the core and the simulator (`test/sandbox`) alike (the e2e harness, `demo/run.sh` and `demo/check.sh`, whose folders are their own). The start screen's core (no project, `$TEAIDE_HOME/launcher`) never asks: that folder is TeaIDE's own state, whose one integration, git, it writes at every start.

**Rights beyond the command kind.** `source.watch` reads only tools marked as reading (a source naming a changing tool answers `{"error": "not_readable"}` and never runs it), and a source of the `node` or `terminal` integrations needs `steer`; so does opening a terminal socket (`/pty/*`), which the LAN listener (`TEAIDE_LAN`, plain HTTP) never opens, whoever asks. `file.open`, `file.save` and diffs refuse `.git/` and `.teaide/` (but its settings, `rules/`, `threads/` and `workspace/`) as `path_outside`.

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
    | Keyed (List ( String, Widget msg ))
    | Presenting Ref (Widget msg)
    | DropZone { accepts : List Kind, onDrop : Ref -> msg } (Widget msg)
    | StatusItem { icon : Icon, text : String, tip : String, onPress : Maybe msg }

type Tone = Normal | Muted | Accent | Ok | Attention
type State = Running | Queued | Done | NeedsYou | Failed
```

`Diff`, `Log` and `Graph` are rendered by custom elements from `elements/`; controls by Web Awesome elements; the rest by Dartea markup. `Keyed`, `Presenting`, `DropZone` and `StatusItem` come from the workspace design (`docs/os.md`): keyed lists, presentations of a `Ref`, drop targets and status bar items.

Next to `Widget` stands the **`Workspace` catalog** (`docs/os.md` §2.1): the closed set of things a workspace layer declares (views, layouts with their frames and docks, rules, commands, key bindings, status items, routes, lenses, settings). A layer composes it the way a widget composes `Widget`.

The `Widget` tree is serialized to JSON only as an internal format between core and shell. The model neither writes nor sees it: it writes Dartea.

The values below are the draft of the first mockups; the chosen look is Carbon, and its rules are in `docs/design.md`. Either way colors, fonts, radii and animations are defined as tokens in one module; no screen contains these values directly.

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

These are layouts of the starter pack (Code, Review, Screens, Canvas), not separate pages; the person rearranges them and team packs add more (`docs/os.md` §2.7). The mockups are on the [design canvas](https://claude.ai/artifact/KPsUVRhZf3Rn82bNqVCq4n); the data on them is made up for illustration.

| Screen | What is on it | How to get there |
| --- | --- | --- |
| Live graph | Symbol nodes and links from LSP, grouped by module. A pulse on nodes an agent is changing; a broken link is highlighted | Far zoom |
| Agents | The goal node and agent nodes: status, current step, diff size, tokens. A node with a question is highlighted and carries buttons | Working zoom |
| Diff | One hunk of a change side by side, below it the list of what LSP says is affected, "accept" buttons and a field for a note to the agent | Close zoom or a click on a node |
| File portal | The file in the center over a dimmed canvas; read-only by default, editing with the E key. Agent blocks are highlighted, with the answer to "why like this?" next to them | Space or search; Esc closes |
| Evidence card | Machine checks, behavior before and after, the argument between agent and reviewer, a blast-radius radar, one question with buttons | From the diff or from the queue |
| Decision queue | A deck of questions, the autopilot switch, a list of what was accepted without the person with rollback, the timeline | The "needs you" indicator |

Common to all layouts:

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
| How it looks, before and after | The agent's `design.screenshot` and `design.critique` shots with their findings (`design.shot`, `design.critiqued`), shown in the evidence beside the review |
| Blast radius | The graph from section 6 |

**Work from other agents.** Pull requests from GitHub land in the same queue, whichever agent or person wrote them (`docs/decisions.md`, "External pull requests in the review queue"): the same review document, rulings that become GitHub reviews behind the consent card, and an evidence view filled from what the pull request offers (who wrote it and how that was told, who asked, the task, checks, linked issues, commits, threads).

**Autopilot.** Decides which changes are accepted without the person. Implemented on top of the teagent policy layer.

| Level | Accepted on its own | Asks the person |
| --- | --- | --- |
| L1 | Nothing | Every diff |
| L2 (default) | All checks green and radius not above the threshold | Everything else |
| L3 | Everything that does not break the contract | A failed test, a changed public signature, an irreversible effect |

The radius threshold for L2 is an open question; start with 2 and tune in practice. Every auto-acceptance is visible in the list and is rolled back with one action. Irreversible effects are never accepted automatically at any level.

**Timeline.** A slider over the event log: the canvas state at any moment is the fold of the log up to that `seq`. Widget frames are not in the log, so a widget's content at a past moment needs snapshots (`docs/os.md` §10), built later.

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
- A widget belongs to a pack with a manifest; it is compiled against exactly the manifest's calls; it declares its instancing (shared or per person) and residency (`docs/os.md` §6.2, §9).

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

**Skills and design tools for agents** (core-hosted, `docs/decisions.md`, "Skills for agents and the design workflow"):

| Tool | Arguments | Answers |
| --- | --- | --- |
| `agents.skills` | none | every skill with its source, description, globs and files; the skills a later place hides; folders that are not skills and why |
| `agents.skill` | `name` | the skill's `SKILL.md` body, its source and its files; `unknown_skill` with the names there are |
| `agents.skill_file` | `name`, `path` | a file of the skill by its path inside the skill's folder; `outside_skill`, `no_such_file`, `not_text`, `too_large` |
| `design.search` | `domain` (`style`, `palette`, `typography`, `ux`, `chart`, `product`, `stack`), `query`, `stack` (with `stack`), `limit` (5, at most 50), `row` | BM25 over the domain's CSV of the `ui-ux-pro-max` skill, best first, ties in file order: each result's row number, score and columns; `unknown_domain` |
| `design.screenshot` | one of `url` (loopback http(s)), `file` (a path in the caller's tree), `widget` (a module name); `viewports` (up to four `WxH`, 1440x900 by default), `label` | each shot's id, size, label, the requests refused while drawing it and the marker that shows it to a model |
| `design.critique` | the same target, `viewport`, `label` | the shot, the scale it judged against (`Carbon` or `DESIGN.md`), findings by check and severity with where they are, and the checks that passed |

An agent's `design.*` call is drawn from its own worktree and staged changes and attributed to it; a `url` waits for the person's consent (the page's scripts run), and Ask refuses it. A served `file` reaches only its own tree; every other request is refused.

## 10. Collaboration

A shared canvas is synchronized not by state but by an ordered message log. `update` is pure and deterministic, so every participant gets the same state from the same log.

- Message order is set by one session host node (the owner's core or a small relay server).
- The second participant needs a client: the same IDE or a web viewer via a link. The web viewer is the same Dartea UI without a core and without the right to effects.
- Effects are executed only by the core of the participant who allowed them; consent is not transferred.
- Cursors and presence go through a separate non-persisted channel, not through the log.
- Arrangements, focus and per-person widget instances are per person (`docs/os.md` §3, §8.1).
- Organizations share a workspace repository of packs, layers, docs and policy (`docs/os.md` §8.2).

This is the last phase. Until then the protocol only must not be broken: no UI state outside the log, except the exceptions of section 14.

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

After phase 7 come the workspace OS phases of `docs/os.md` §19. Their labels are stable; the execution order is OS-1, OS-2, OS-3, OS-8, OS-4, OS-5, OS-6, OS-7, OS-9: onboarding moves right after the workspace program as the selling demo, and OS-5's least privilege lands before any third-party pack is installable (OS-6).

| Phase | What we do | Done when |
| --- | --- | --- |
| OS-1. Layout tree | One layout tree in the compositor replaces places, the side nav and the workbench zipper; docks, grid, floating, drag with drop zones; per-person arrangements; the surface layer; the starter's chrome still in the shell as data | The person drags the Sentry widget next to the editor, pins it, reloads, and it is there; the moved editor keeps cursor and undo; nothing reaches the core during the drag |
| OS-2. Display channel | Frames off the log; surfaces, versions, acks with one frame in flight, coalescing; rendering from wire JSON with `Html.Lazy`; keyed lists; visibility | 138 demo widgets mounted, 20 visible updating each second: every budget of `docs/os.md` §4.6 holds, and the log grows by 0 bytes from rendering |
| OS-3. Workspace program | The `Workspace` library; the starter interpreted in the core; layers; hot reload, last good, fallback, `--safe`; workspace changes through review; Save layout as code | An agent's new status item reaches the queue with its preview, is accepted and appears within 500 ms without a reload; a broken layer keeps the last good desktop |
| OS-8. Onboarding and native work objects | The Welcome pack, the Tour layout, the People view, access requests, the mentor, the time-to-first-merged-PR metric; Markdown docs with live widgets; native threads, issues and boards with import | Step 3 of the demo: a backend newcomer joins Dream, takes the tour, asks the mentor, gets Sentry access approved, and sees a good-first goal merged; the metric shows their time |
| OS-4. Namespace and plumbing | `Ref` with URIs; presentations and drop zones; context menus by kind; per-person focus; the bus; "Open with…" routes; lenses | A Sentry issue dragged onto the command line starts a goal with it as context; two people follow different files and each one's Types widget follows their own |
| OS-5. Processes and capabilities | The process table, the `os` integration, the Activity Monitor; supervision; manifests with narrowed call tables; install consent; permission diff | A looping widget is suspended from the Activity Monitor; a widget calling outside its manifest fails to build; an update that adds a tool asks for it and nothing else |
| OS-6. Packs and org workspaces | Packs from git with a lock; a catalog; the org workspace repo; role packs; "Propose my layout to the team" | A team pack with an Incident layout installs from a git URL through consent and review and appears for everyone; a member switches role pack and keeps their arrangement |
| OS-7. AI-native decisions | The first-launch model picker; decision programs; auto-or-propose; the coverage check as a gate; degradation | A Sentry error becomes a draft goal in the queue through a replayed decision program; with no model, every earlier OS scenario still passes |
| OS-9. Commercial seams | One local org; seats and roles checked by the kernel; policy; usage samples; audit export; `teaide serve --headless` | A guest can view and comment but is refused on Accept; a forbidding policy makes a pack fail to build; a headless core files a draft goal with no shell attached |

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
- [x] Where the collaboration relay lives and who pays for it. Decided 2026-11-21 (`docs/network.md` §11.2 and §15.2). Each space has one authority. A person's laptop or home node orders the personal space, and the org relay, hosted by us or self-hosted by an enterprise, orders team and org spaces. Hosting is paid for as living processes, storage and relay, never machines.
- [ ] License and openness of the IDE code.

## 14. Working rules for Claude Code

This specification describes intent; where it differs from the teagent and Dartea code, the code is right, and the discrepancy must be named to the author.

- **Read the repositories first.** Everything said here about the teagent and Dartea APIs is taken from their READMEs, not from the sources. Code examples in sections 4 and 8 are sketches with placeholder names.
- **Start with the spike** from section 12. Do not move to phase 1 until the spike result is written down and confirmed by the author.
- **One phase at a time.** Do not lay groundwork for later phases, except what the protocol from section 3 requires.
- **If Dartea or teagent lacks something, stop and ask for the change.** The author owns the compiler, interpreter, runtime and standard library and will extend them on request. This covers both bugs and missing features: you can always ask for anything; it is the normal path, not a last resort. Stop work on the blocked part and write the request in the private request log: what is needed, why, a minimal example, what exactly is blocked, and what can be done while the change is not ready. Do not work around the gap in the IDE code and do not write temporary stubs. A fork of Dartea or teagent is allowed only for something very IDE-specific and only by the author's decision; most likely it will not be needed.
- **All UI state is a fold of the log.** Exceptions: live geometry during a gesture, scroll positions, focus within a surface, selection.
- **Every new capability is a tool with a schema;** the coverage check enforces it (`docs/os.md` §11.3).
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
| Portable state | An agent can be put to sleep, handed to a colleague, moved to a server mid-task | `Model` is a pure value, a snapshot plus the log tail |
| Fuzzing before install | A crashing widget does not reach the canvas | Pure `update`, random message sequences |
| Ready Elm packages | Charts, layouts, animations without porting | Pure Elm packages install into Dartea; first close the standard library gaps, `Array` first of all |

"The IDE remakes itself" and "Permission diff on update" are no longer ideas: they are designed in `docs/os.md` §2 and §6.2.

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
