# What we want, in one place

The maintainer's asks, with where each is designed and how far it is built. Updated 2026-12-11. Details live in the linked documents; this page is only the index.

**Priority 1 (decided 2026-12-06): the home screen and apps, [`home.md`](home.md).** It goes first; every other row stays. Since 2026-12-13 Home is the only interface: the built-in screens, the Classic IDE, Tiled and Live tiles packs, the old Mobile arrangement and g10 were removed (`decisions.md`), so the defects below that name them are moot unless they recur on Home.

| Ask | Design | Built | Next |
| --- | --- | --- | --- |
| TeaIDE as a real OS, software written for it by people and their LLMs; canvas with GLSL, filesystems, games, gamification | `docs/apps.md`, `docs/os.md` | A widget's canvas: `Widget.drawing`, shaders checked by Dartea on the host (R-T174), drawn by the shell in `<x-drawing>` (WebGL and Canvas 2D, pointer events, reduced motion); the Agents' work chart (it went with the Classic IDE on 2026-12-13); `app.json` as a ceiling with one consent card, `teaide new app` (CLI, palette, words), `llms.txt` and the `teaide-app` skill, five examples with replay tests; an app's server runs under its own job and is mounted as `/<scheme>` for every agent (writes through review), read by other widgets with `Schemes`, offline on its card and the agent's step line; fetch only to app.json's hosts (teagent 66be9d6) | Server commands, persisting a filesystem app, outside-text marks on mounts; `Widget.drawing` in the widget maker's prompt |
| Home screen and apps, an iPhone and Mac mix (decided 2026-12-06): a permanent home screen with a Mac-style dock of icons and live widgets above it (agents as live activities; one that needs you becomes its decision card in place). Every icon launches an app full screen: the editor, the terminal, review, chats, Slack and QueryLab are all apps. You switch apps by going home or with an app switcher. No overlapping windows. The home screen is a factory Elm program, interpreted like any widget, replaced only if we choose to. The programmer is an operator, not a typist | `docs/home.md` (priority 1), `docs/os.md` (the workspace program, the starter pack); mock-ups on the canvas "TeaIDE OS: minimal shell concepts", board F | Widgets, packs, the IDE Store, Slack Mode as widgets; the shell's chrome is still compiled | Design round 2 (home, an app open, the switcher, the phone), then the home screen as a shipped pack and today's surfaces as apps. The switcher key cannot be ⌘Tab, which macOS keeps for itself |
| Everything goes through teagent as the kernel | `docs/kernel.md` | K1, K2, K2b, K6 (`teagent --attach` on the core's jobs); teagent R-T12–14, R-T163–174 | K3 integrations as supervised servers, K4 commands in the journal, R-T175 space for session programs |
| Hugely collaborative sessions, no limits but configuration | `docs/collaboration.md` | Room and Stage, evidence card, shared wheel, interjections, comments as instructions, open by words for the speaker or for everyone | IDE AirDrop, live cursors, fork in the review room |
| TeaIDE knows itself and opens anything by words | `docs/self.md` | Steps 1–5: the self map with every kind (terminal, thread, budget too), `can` and `where`, refs, pointing words, content match, "what is open", the model fallback on a 2 KB slice, the `ui` handle for agents (list, resolve, entry, open with consent) | Drag and drop of refs |
| Mobile first-class, every surface at every width | `docs/collaboration.md` (Phones) | Room and Stage hold at 390 px | The phone's own screens, connecting through our relay |
| Peer to peer where possible, our cloud where not | `docs/network.md` §11.5, `docs/cloud.md` | LAN; cloud v0 for one person (CLI only): device keys, presence, `teaide cloud connect` direct first, then an end-to-end sealed relay; puppetx manifest for OrbStack | OAuth, "Add a device" (board), the phone's browser through the cloud with WebCrypto, iroh hole punching, TLS and hosting |
| The cloud that connects people, evidence per change, one budget | `docs/evidence.md` | Evidence card, budgets under jobs; the evidence pack: a sample by period as JSON and a printable HTML report, independent approval as a typed fact, exceptions with links, a hash chain that `teaide evidence verify` re-checks (CLI, palette, words, the card's Export evidence) | GitHub pull requests in the pack, who accepted a change, signing the pack's head |
| Fewer tokens, faster agents in real repos | the sqlgg dogfood notes (private) (Q4) | Q4a: streaming, real usage, prompt caching, live thinking; Q4b: repo map, `code.search`, a model per step, `goal.measured` | A live re-run on sqlgg to measure against D54's target (30 s, 40k tokens) |
| Safe work at your job over SSH | `docs/collaboration.md` (Machines, Remote access), the private request log | Consent cards, allow-lists; a machine as an object: words, proposals from the person's ssh with no secrets, consent, `/<alias>` mounted for agents (R-T178 on the remote daemon), offline on its card and the step line, plain errors for exit codes 10–13 | A Shell object for commands there, a machine in `app.json`'s rights; teagent R-T140, R-T141, R-T142 |
| A design that is not dull | `DESIGN.md`, `docs/design/mockups` | Carbon kit, Room and Stage | More passes against references |
| A fast shell bundle on phones | `docs/decisions.md` (bundles) | Dartea 21f3faa: its own `--minify`, eleven rare screens as `Html.Split` chunks with skeletons, the review queue and the file portal among them (main.js 299 KiB gzip with the narrow workbench, from 319), `$$aim` on the mentions, the palette, the start prompt, the rail and the Hosts tree | Items kept as values so aims skip rows |
| Chats as an integration point for ANY widget (decided 2026-12-12): widgets claim what they open or preview from a chat; with access, appear in every chat (Eye Break); always-on widgets in the bar | Board K `ChatApi.dc.html` (approved desktop, phone draft) | Milestone 1: level 2 with Eye Break, level 1 Open with with Tiny Editor, llms.txt § Chat API and the agents tools (2026-12-12, `docs/apps.md` The Chat API); the bar: Eye Break waits there and asks above any app (2026-12-14) | Previews, chat.say and changes.rule |
| JSON codecs and tool schemas derived from the types, not written by hand (decided 2026-12-14) | `jsonkit` 1.1 (`[@@deriving json, jsonschema]`), compact variants, which is the form teagent writes; R-T194 and R-T195 in the private request log. An opam dependency, never vendored, under MPL-2.0 (it is offered under LGPL-3.0 or MPL-2.0); what we ship names it and links its source | Every tool the core hosts, the protocol, the journals and the saved files with variants are derived, and a variant has one form everywhere; files of before are converted once (`core/older`, 2026-12-14) | The records still written by hand (devices, invites, trust, the daemon's envelopes) move one module at a time |
| The dogfood holes before new features | the sqlgg dogfood notes (private) | Most of D1–D62 | D10 (partly), the rest of the list |

## Decided 2026-12-20: rich answers in chats, the first big feature of 0.1.3

Board G's answer states (`docs/design/mockups/Chats.dc.html?answers=…`, all of them, the incident one included) are approved. They are built after the Show HN post, in 0.1.3. Sizes are estimates in hours.

- **Two fixes first** (built 2026-12-23). The kit lacked Carbon's data-table and link styles (`shell/kit/theme.scss`), so Markdown tables and links in answers were unstyled. The Home chat dropped `widget` fences. Both are part of the base below.
- **Base (the first seven states), built 2026-12-23** (`Document.elm` reads, `Ui/Answer.elm` draws; `rich-answers.mjs`, `markdown.mjs`)**:** tables through `Ui.DataTable`, code with its language, Copy and `$syntax-*` colours, headings and lists, `[!NOTE]`/`[!WARNING]` callouts, inline code and `path:line` links, live `widget` fences, `suggestion`/`diff` fences with Apply: 10–14.
- **chart, metrics, actions and steps, built 2026-12-25** (`Chart.elm`, `Metric.elm`, `NextStep.elm` read the fences; the plan is `node`'s `plan` tool, `question.planned` in the log, `core/chats/shown_plan.ml`). Their original estimates:
- **chart** (a `chart` fence over `Widget.chartWith` and `x-chart`): 3–4.
- **Grafana live panel** (a real panel in the Grafana app through mcp-grafana; the app is a placeholder today): 6–8.
- **alerts** (a block fed by `core/waiting/readers.ml`; checks the agent ran as a notification): 4–5.
- **metrics** (a `metrics` fence over `Widget.stat`/`Widget.metric`, deltas with a tone): 2–3.
- **cards** (pull requests, files, `@person` mentions expanded through the GitHub app, git and the room): 5–6.
- **actions** (an `actions` fence from a fixed set: run tests, open, apply; at most three, one primary): 3.
- **steps** (the agent's own plan events through `Widget.steps`, not Markdown): 2–3.
- **The prompt nudge** in `core/agents/agents.ml` (`instructed`, which asks for "plain text" today): a direct answer first, then tables for comparisons, headings only in long answers, fenced code with a language, and the new fences where they fit: 1.

## Asked 2026-12-18

- **First release this weekend:** the Mac app, Linux (Ubuntu first, then other popular distributions), the phone as a PWA, and a landing page (a draft first; domain and host later). Home, Chats and Editor match their approved boards at 1440 and 390 first.
- **Distribution without an Apple Developer ID for now:** an install script fetched with curl, and the disk image with the steps to open an unsigned app. Signing and notarisation come with a Developer ID.
- **JavaScript only as a thin adapter for Elm** (AGENTS.md): `shell/js_lines` counts hand-written JS per file, and the counts may only fall. After the release, move the logic of `lsp.js`, `git.js`, `debug.js`, `collab*.js`, `lens.js`, `connect.js`, `drawing.js` and `layer.js` into Elm or Melange.
- **Windows, after the release.** Not now, but nothing rules it out. The core's Unix ties, counted 2026-12-18: `Unix.fork` in 3 files, a pty in 1 (ConPTY on Windows), Unix sockets in 10 (Windows 10 has AF_UNIX), `/dev/null` in 10 (`NUL`), `Unix.kill` in 8 and `setsid` in 4 (job objects), `sh -c` in 8 (a shell per platform), file modes in about 59 (no-ops or ACLs). Plan: one `Platform` module the core calls for processes, terminals, sockets and paths, with a Unix and a Windows implementation; then a native build in CI. WSL2 can run the Linux build meanwhile.

## Asked 2026-12-14

- **MCP and widgets reach everything, collaboration included** ([mcp.md](mcp.md)): generated MCP tools from the protocol with a third parity column, one rights model with widgets, `teaide mcp` for agents outside TeaIDE, the person's own MCP servers proxied with consent cards, resources and prompts so agents know the API. A proof scenario: an agent builds a widget for shared access to Asya's agent.
- **A built-in browser where you point and explain, as in Cursor**: pick an element or drag a region on the page, write what is wrong, and the agent gets the selector, HTML, styles and a crop. Both people in a room can point. Board I (`Browser.dc.html`) gains the pick, picked and sent states first; it is still a draft awaiting the maintainer.
- **Then come back to collaboration and finish it (decided 2026-12-14).** After MCP and the browser, return to the room and settle what is open:
  - the cloud across the internet (GitHub OAuth? hosting through puppetx?) and invites between accounts;
  - a brought agent over the internet, not only on one Mac;
  - remote signing of a brought agent's commits;
  - credits and spend per person, or drop them;
  - the room's tails: two agent faces in the app bar, lanes in Changes, Breakout, "tests pass" on a checkpoint;
  - the Activity, chat menu, Pool and Tools boards (Pool and carrying a chat on a colleague's model take API keys only: a plan answers only its owner, decisions.md 2026-12-19);
  - the terminal prompt not withdrawn after a page answer.

## The order now (decided 2026-12-11)

Priority 1 stays the home screen and apps ([`home.md`](home.md) §8). Within it:

1. **Land what is built.** Chats delivery (queue, Send now, Stop), inline file changes, model icons, quick model switching (J), the Codex provider with steering and native Review, project discovery, the microphone consent. Then the side branches:
   - merge D111/D112 (a widget's terminal command runs contained; typed project commands) and the Carbon rules for widgets;
   - compare `chats-polish`, `h3-one-consent` and `review/chats-and-consent` with `main` and close what is superseded;
   - take the D96 WIP (open another project from anywhere) into step 2.
2. **Workspace navigation and H4, the editor app.** The demo path: from a chat, open `sqlgg`, work in Editor, come back to the chat and its draft. The drafts in `home.md` ("Workspace navigation and project identity", "Draft: chats across projects") are approved as boards first.
3. **H5, the phone.** Mobile is in the launch scope.
4. **H2 and H6.** Apps are widgets (the list of all apps, pin to the dock); the Store contract check at install.
5. **Later, unchanged from 2026-12-05:** mobile as a full IDE packaged with Tauri 2; the cloud served locally on `teaide-cloud` through puppetx; the `System` views and compiled chrome as widgets, then Settings. Performance (tiered execution, the optimising interpreter) is last, started only when the product is settled, and begun with a measurement.
6. **E2e cleanup, later (decided 2026-12-11).** Delete the suites written for the old interface; rewrite only what really matters for the new screens. Until then each step runs workspace-home and the suites it touches, through a Sonnet agent.

### Provider actions and steering

The chat stays anchored to its open project and conversation. It shows public messages, current work and a terminal answer or error. A message sent during work can steer the active turn when the provider supports it. Expose interruption and an explicit restart with the correction for providers that only support cancelling a turn. Keep the previous work and the correction in the same chat.

The composer and command palette consume one catalog of typed actions. Each action declares its arguments, scope and availability. TeaIDE actions such as opening a file belong to the shell. Provider actions are advertised by the active adapter for that model and mode. Bind shared actions such as Review to a supported provider operation, and keep provider-specific actions in their own namespace. A model can also handle ordinary requests such as “simplify this function” in the conversation. Only offer Simplify as a command when an adapter or installed skill advertises it.

Paseo's provider contract binds a correction to the active native turn. Herder passes the working directory when it creates or resumes a Codex thread and sends the person's prompt as a turn on that thread. These are useful precedents for carrying project and session identity through the adapter. [Paseo provider contract](https://github.com/getpaseo/paseo/blob/main/docs/providers.md) · [Herder Codex session](https://github.com/herder-sh/herder/blob/main/crates/herder-adapters/src/codex/session.rs)

## Conclusions from the live run on sqlgg (2026-12-04)

Three of five acceptance items passed (2048 at 1440, Stop, a plain repository). The failures share four causes:
1. **Fresh input, not the cache, is the cost (D64).** Every `claude -p` turn sent 24–55k fresh tokens and loaded the person's own Claude Code setup. Until the prefix is byte-stable and isolated, no other saving shows. D64 is first.
2. **The router guesses wrong, and the guess is expensive (D63, D65).** The phone's composer followed up an ended goal. A widget ask that names a database went to the planner and cost 193k. The destination should be decided before anything is spent: by the target (the person's layer or the repository), not by keywords. It should be shown as one chip the person can change ("a widget in your layer" or "a change to the repository") before the first turn.
3. **Budgets and effects must be honest (D66, D68, D70).** A budget stop was journaled as the person's. A widget ran `sqlite3` without consent or a journal entry. The journal did not say which model ran a turn. D68 closes before anyone outside the team uses TeaIDE.
4. **The self-check checks looks, not behaviour (D69).** A 2048 that is a table without arrow keys passed. The widget's trial should drive it (keys, clicks) against what was asked.

Order: D64, D68, D70, D66, D65 (in work). Then the destination chip, D63, D69, D72, D73. Then a live re-run of all five items and D54.

## Code index: what others do and what we do (2026-12-04)

- **Cursor** keeps a Merkle tree of file hashes on the client. It embeds changed files' syntactic chunks on its servers and stores them in turbopuffer, one namespace per codebase. A teammate's new clone is seeded from an existing index (clones are about 92% alike), and onboarding drops from hours to about 21 s.
- **Claude Code** keeps no index: the model greps, globs and reads as needed. An early version had embeddings and dropped them, because they go stale and chunking cuts code apart.
- **Herdr and Paseo** keep no index of their own. They run other agents (Claude Code, Codex), which search the way those agents do. Herdr has a community "project search" mod.
- **TeaIDE (Q4b):** a lexical repository map in the cached prefix and `Code.search` (ripgrep or our own scan). The index lived in the core's memory, at most 8 folders, refreshed per session. Since steps 1 and 2 below: symbols from the language servers and the index on disk.

Next, in order:
1. **Done 2026-12-04: symbols from the language servers** (ocaml-lsp and others), ranked by references (Q4's leftover).
   - The core asks the `lsp` integration which servers run or are installed (`lsp_status`), then reads the files in their languages that have no symbols yet with `lsp_file_symbols`, 50 a call (`textDocument/documentSymbol`, the file closed again).
   - Ranked by a lexical reference count, taken by ripgrep when asked (since 2026-12-24; the index held every file's words before); `textDocument/references` would be a round trip per symbol.
   - The map shows a served file's top-level symbols, most used first, with the outline's signature or the server's detail, and its header says "symbols from ocamllsp", "lexical", or both. A file's references also weigh its rank. The same index draws the same bytes.
   - Agents: `Code.symbol { name }` (kind, file, line, detail, where from, references, from the index); `Code.search` ranks files by symbol relevance after definitions; "where is X defined" and "найди определение X" open the definition with no model.
2. **Done 2026-12-04: keep the index on disk** in `PROJECT/.teaide/index/`, keyed by file hashes like Cursor's tree, so a restart does not rebuild it.
   - Since 2026-12-24 one SQLite file, `code-1.db`, read when asked and never held in memory (`decisions.md`); `tree.json` and `objects/` before.
   - On start the core loads it, re-reads only files whose size or time changed, and asks the servers only about new hashes; every 20 s it refreshes, asks, and writes when the root hash or the symbol count changed. A worktree's index reuses the project's by hash.
   - Bounded: the first 20 000 files by path, 1 MB and 1 000 symbols a file; past 20 000 files the rest are not indexed (the map and symbol queries miss them; `Code.search` still reads them).
   - Measured with ocamllsp (test54), no model:

     | | files (served) | cold | warm start | on disk | map |
     | --- | --- | --- | --- | --- | --- |
     | TeaIDE | 1 705 (660 by ocamllsp) | 11.5 s | 0.23 s, nothing asked | 9.1 MB, 1 697 objects | 10 000 bytes (15 files); whole 324 KB |
     | sqlgg 625bec7 | 560 (126) | 2.0 s | 0.03 s, nothing asked | 0.9 MB, 517 objects | 9 999 bytes (51 files); whole 39 KB |
3. **Share it through our cloud.** Collaborators and a teammate's new clone start from an existing index. This fits the bet that the cloud connects people. Code leaves the machine only with the organization's consent.
4. **Embeddings only for questions about meaning** ("where do we handle auth"), as an optional local or cloud index. Grep and symbols stay the default.

## Where TeaIDE keeps things

- **The project, `PROJECT/.teaide/`:**
  - `log/events.jsonl`: the journal;
  - `worktrees/`: the agents;
  - `chat/`, `collab/`, `design/`: shots;
  - `layout/`, `os/`: the last good desktop;
  - `model.json`, `integrations.json`, `project.json`, `brief.md`, `trash/`, `telemetry/`;
  - `workspace/`: project layers;
  - `index/`: the code index (`tree.json` and `objects/`), private like the rest and out of git.
- **The person, `<config>`** (`$TEAIDE_CONFIG`, else `$XDG_CONFIG_HOME/teaide`, else `~/.config/teaide`): their layers and settings, their widgets, their profile, and the organization's layers and policy.
- **In memory only:** the self map, rebuilt from the above, and the indexes of agents' worktrees.

## Queued (2026-12-04)

- **First: a full visual reboot (decided 2026-12-05).** Everything else is paused. The shell's look is rebuilt from zero on Carbon, not patched:
  - the chrome on Carbon's UI shell;
  - every surface on the 2x Grid;
  - the widget renderer drawing only Carbon patterns.
  - Our CSS (`shell/www/*.css`, ~1,600 lines) and our own classes in views go to zero, surface by surface, with a counter in the build.
  - The plan below is how.
- **First: one layout system for the shell and widgets (decided 2026-12-05).** The cause is that each of the 52 shell modules and each widget primitive lays itself out on its own. Carbon's 48 px form controls are squeezed into dense panels, and nothing checks every surface.
  1. **The gate:** the geometry sweep over every surface and state at 390, 768, 1024 and 1440 becomes a required test.
  2. **Closed component set (law 0 in `docs/design/DESIGN.md` §14).** Carbon components used by Carbon's guidelines, plus `Ui`. A build check refuses raw layout, own classes and styles in views.
  3. **`Ui` primitives** in the shell (Stack, Row, Field, Toolbar, ListRow, Table, Dialog, Section) on one grid: rows 28/32, gaps 4/8/12/16, two text sizes in panels, one inset for a widget body at every size, and a readable width cap. Ad-hoc spacing and flex in views are refused by a build check. The widget library's primitives (`structuredList`, `table`, `columns`, `line`) render through them.
  4. **Carbon as Carbon looks.** The reference is carbondesignsystem.com itself and Carbon's web-components Storybook, measured and not eyeballed: type sizes and weights (productive in panels, expressive in titles and the start screens), the 2x Grid and its gutters, layering tokens (`layer-01/02/03` so surfaces separate), the blue accent, pictograms and illustrations in empty and first-run states, and Carbon's UI shell for the header and side nav. Today 1,357 `class` attributes in the shell's views are only 502 Carbon classes, with 527 raw `div`s, so Carbon is mostly a coat of paint over our own layout.
  5. **Mock-ups first:** 4–5 key screens are drawn and approved by the maintainer before the migration.
  6. **A contact sheet:** every surface at four widths on one page, for the maintainer to mark.
  - New surfaces (Settings included) are built on `Ui` from the start.
  - **Generated widgets fit like built-in ones.** The shell and every widget use the same `Ui` grid.
    - **The widget library cannot express a bad layout.** No pixel sizes or free spacing. Containers are semantic (Section, Field, Row, Table, Toolbar), and the host, not the widget, owns the body inset, the gaps and the width cap. A table is always one shared grid.
    - **The maker's design check (`core/design`, `Design.Rounds`) runs the same geometry sweep as the gate.** It runs the made widget at dock, tile, tab and full-screen sizes, at 390 and 1440, with empty, long and huge data. A violation is a must-fix finding, so the widget is fixed before it is kept.
    - **The maker's skill and prompt** carry the `Ui` grammar and two or three model widgets, so the first draft already fits.
    - **Packs and layers** pass the same check when installed. **Store apps** may look like anything: at install they pass the contract check of `docs/home.md` §4 (home and the switcher work, the system layer stays ours, every width, basic accessibility), not this style check. An app that fails shows its findings on the consent card.
    - **The maker knows the canvas, without being pushed to it (decided 2026-12-05).** It drew Flappy Bird as a scatter chart, three times over, because its brief never shows `Canvas`.
      - Put the `Canvas` module among the brief's primitives, so the model sees `Canvas.draw`, `Canvas.gl` and `Canvas.onPointer`.
      - Add one neutral line to the prompt: a game, an animation or a free drawing can use `Widget.drawing`, and data uses the Carbon constructors.
      - Test that the brief for "make a game" shows `Canvas`.
      - The design check flags a block repeated verbatim.
      - **Done 2026-12-05** (decisions.md "Widget truth").
  - **Everything Carbon offers, used (decided 2026-12-05).**
    - **Carbon's own checkers join the gate:**
      - `stylelint-plugin-carbon-tokens` (MIT) on `shell/www/*.css` and the landing, so spacing, colour, type, motion and layout come only from tokens;
      - IBM Equal Access `accessibility-checker` (Apache-2.0) on every swept surface;
      - the Carbon MCP's `code_audit`, once IBM grants access.
    - **Carbon's packages instead of our own:**
      - `@carbon/ai-chat` and `@carbon/ai-chat-components` (Apache-2.0, Carbon's official AI chat: messages, steps, feedback, AI label, history) for the Agents pane and the Ask threads, if they run beside Dartea's virtual DOM. Evaluate first, as a spike;
      - `@carbon/ibm-products-web-components` for the patterns `@carbon/web-components` lacks: guide banner, coachmark, interstitial, big number, user avatar, edit in place, filter panel;
      - `@carbon/pictograms` for empty states and the start screen;
      - `@carbon/charts`, already in use.
    - **A coverage map** (`docs/design/carbon/coverage.md`): every Carbon and IBM Products component and pattern, and where TeaIDE uses it.
      - An unused one names the surface it would serve, or why none.
      - A hand-made element that Carbon has is a finding.
    - **All of Carbon's tokens:** the four themes (white, g10, g90, g100), the layer and contextual (density) tokens, productive motion in the shell and expressive motion only on the start screen and the landing, and the productive type set in the shell.
  - **The gate to zero (decided 2026-12-05).** After the chrome and widget branches, the sweep stands at 515: 133 native `title`, 128 off-scale spacing, 52 agent content without the AI label, 38 overflow or overlap, 35 off the 16 px inset, 30 components without an explicit size, 28 toasts not top right, then smaller rules. Two waves, at most two agents:
    - **Wave A, rule by rule, across the shell:**
      - `Ui` makes the rule impossible: no `title` attribute (a build check refuses it in `shell/src`), a size on every component, motion only from Carbon's tokens, one toast host at the top right, icons only at 16/20/24/32;
      - each rule's count goes to 0 and stays there, because the ratchet holds it.
    - **Wave B, surface by surface:**
      - the Agents pane as Carbon AI chat (below), which carries most of C-AI-GEN-1;
      - the start screen per mock-up s5;
      - the store app page, notifications, the switchers;
      - the gallery's remaining legacy widget blocks (the Sprint table's select cells).
    - Then review (s2), Settings (s3) and the phone (s6) are built on `Ui` with 0 from the first commit.
    - **Zero on the sweep is not the end.** `shell/law0` (own classes 1128, divs 541, CSS 1666 lines) goes to 0 the same way, and new surfaces enter the sweep as they are built.
  - **The Agents pane, migration step 2 (decided 2026-12-05).** Build it as Carbon's AI chat:
    - **A chat list:** goals and Ask threads in one list, newest first, with search, its status and its AI label. Today goals live on the Agents board and Ask threads behind a clock icon that the Classic IDE header lacks.
    - **Steps:** a vertical progress indicator. Repeated steps collapse ("Writing the widget" twice). The "Answered in N s" lines fold into one disclosure.
    - **Actions after a result** ("Open FlappyBird", "Place in sidebar", "Pin to Agents", "Hand off"): one Carbon button set at `sm` (one primary, the rest ghost), inside the pane's 16 px inset, not bare links against the rule.
    - **The maker's report:** plain words and a clean count, so no "1 texts" and no "-15px from the right edge".
    - **The sweep covers this state.** A finished goal with its result and actions, at rest and on hover. Today the ghost buttons are pulled out to the text's edge, so on hover their box crosses the pane's rule, and the four actions wrap onto two lines. The sweep never opened a finished goal, so none of this was counted.

- **What Herdr, Paseo and Cursor have that we lack (decided 2026-12-05).**
  - **A browser tab shared by the person and the agent.** The agent drives it through the Playwright MCP, which is already in the catalogue. The person watches the same page in a tab and can take over. The tab is an entry in the self map, so "open the preview next to the diff" works. (Cursor)
    - **Decided 2026-12-12:** a built-in browser widget on Playwright, minimal first and like Cursor's: the person can step in at any moment (take the page, then hand it back), and the agent inside TeaIDE clicks it comfortably (page snapshot, element refs, screenshots on demand). Board I (`Browser.dc.html`) and I phone are the drafts to finish and approve first.
  - **Outside CLI agents as they are.** Claude Code or Codex started in our terminals is picked up through its hooks: its status, "waiting for you" and done appear in the Agents list, and its changes go into the review queue. (Herdr, Paseo)
  - **A goal started by an outside event:** a Slack message, a Linear or Jira issue, a GitHub issue or comment, under the org's policy and budget. (Cursor, Devin)
  - **The cloud: sessions that live while the laptop sleeps, and the relay for phones anywhere.** Built now and run on our own machine first, in OrbStack Ubuntu machines, until the maintainer approves hosting. (Herdr's daemon, Cursor's cloud agents, Paseo's relay)
  - **Native mobile:** see the next item. (Paseo)
- **Tiered execution: interpreted first, compiled by Dartea in the background, nothing lost (decided 2026-12-05).**
  - **One source, two tiers.** The Elm source of a widget, pack or surface stays the truth.
    - **Tier 0** is today's path: teagent interprets it in the core, at once after any edit.
    - **Tier 1:** once a version builds and passes its trial, Dartea compiles it in the background into a module, and the program switches to it between two messages, with its model carried over.
    - Any edit drops it back to tier 0 until the new tier 1 is ready. The person never waits for a compile, and the LLM never loses the live, inspectable program.
  - **Where tier 1 runs:** in the client, in a Web Worker beside the shell, with only a message port.
    - The update, view and frame loop become local, so animations, typing and canvas frames make no core round trip.
    - Every effect (a tool call, a device, a write) is still a message to the core, so consent, capabilities, budgets and the journal do not change.
    - The core keeps a shadow state from the same messages, so follow mode, collaboration and agents still see the exact state.
  - **The same answer, proven.** A differential property test runs random message sequences through the interpreter and the compiled module and requires the same model and the same `Wire` tree. A program whose tiers disagree stays on tier 0, and the case is reported to Dartea or teagent.
  - **The cache is keyed by content:** the source hash, the library versions and the Dartea pin. A compiled module can never meet a library it was not built against, which also closes the D104 class: a stale core met new packs.
  - **Shipped packs** (Home, chrome) arrive precompiled in the release. The first frame of every open surface is cached as a `Wire` snapshot, so start is instant.
  - **Or the interpreter is the optimiser.** This path is cheaper and keeps one semantics, so it comes first; Dartea's tier is only for what is still slow after it.
    - **Closure compilation.** After the type check, teagent turns the tree once into OCaml closures, instead of walking the tree on every step. This is the usual 3–10× gain of staged interpreters.
    - **Purity gives memoised views:** a subtree whose inputs did not change is not recomputed (an automatic `Html.lazy`). Constants are folded and small functions inlined at load. The types known after checking unbox numbers.
    - **The same interpreter in the client.** teagent built with `wasm_of_ocaml` runs in a Web Worker, so frames and typing are local. It is the same code as in the core, so there are no two semantics to keep equal.
    - **Or most of Dartea and teagent made Melange-compatible (decided 2026-12-05).** The front-end (parse, type check, IR) and the interpreter then build to JS as well as native, so the client can check and evaluate a widget itself: offline on the phone, edits previewed before the core sees them, frames local. Effects stay descriptions sent to the core. Needs an audit of what ties them to native (Unix, Lwt, C stubs, ppx); `wasm_of_ocaml` needs none of that work, so the two are compared by a measurement first. Today nothing of a widget runs in the client.
    - These are teagent requests (the private request log), measured first: the interpreter against a compiled build on an animation, a 10k-row table and typing.
  - **Dartea asks** (to the private request log): compile one module against our widget libraries into a worker ES module with a message-port runtime and no DOM access; and export or import the model so a switch keeps the state.
- **The whole interface is the LLM's to reshape, inside Carbon's laws (decided 2026-12-05).**
  - **What exists:** the Home pack, arrangement ops by words, Room and Stage as the default, and widgets the maker writes.
  - **Next:** every surface of the shell becomes a pack, not shell code. That covers the Agents pane, start, Settings, the board, switchers and the review sheet. Then "make the agents pane a two-column chat", "put the queue on the left" or "a cockpit with one big terminal" is a change the LLM writes, like a widget, previewed and kept or discarded.
  - **The guardrail is the same gate:** the maker's trial runs the Carbon rules (`carbon-rules.mjs` geometry, tokens, accessibility) on the reshaped interface at the person's width and at a narrow one. A violation sends it back; it is never shown to the person as done. The `Ui` and `Widget` libraries cannot express what Carbon forbids, so the LLM is free inside the laws and cannot step out of them.
  - **Every reshape is journaled, per person, with Undo,** and can be shared as a layout in the store.
  - **A reshape may touch any part of the OS, not only what is drawn (decided 2026-12-05).** One reshape, written by the LLM from words, may change any of these together:
    - surfaces and layouts;
    - commands, keys and the palette;
    - status items and notifications (what interrupts, where and when);
    - rules and automations (on an event, do this);
    - how asks are routed (goal, Ask or widget), and agents' roles, briefs, models and budgets within the org's limits;
    - which integrations and devices a pack wires, and the bus channels between widgets.
    - devices called from any surface: a surface may ask for the microphone, the camera or the screen, through the device layer's consent card, with a visible "Recording"/"Sharing" tag and Stop while it is on.
    - Chats can record from a selected input with the browser device adapter. The consent sheet lists inputs the browser discloses, and **Allow once** asks the device's permission for one recording. Stop leaves a local clip for playback and download. Attaching that clip to a message is pending. Built 2026-12-19: personal widgets record and play sound with the `Audio` module behind the same sheet, with Recording and Stop recording in the system bar at every width (docs/apps.md, "Audio").
    - chat file uploads work on desktop and phone, including chats without a workspace. Images, files and voice recordings are part of the message for queued delivery and Send now. The composer shows model format limits before sending.

    All of it is data or programs in packs and layers, so a reshape is a pack change: previewed, kept or discarded, journaled, with Undo, and shareable in the store.
  - **What no reshape can touch is the kernel's guarantees,** and they are what make free reshaping safe: the journal, consent and capabilities, budgets, org policy, and the Carbon laws in `Ui` and `Widget`. The gate checks a reshape on every axis it touches: Carbon for what is drawn, capabilities and policy for what it calls, the trial and tests for what it does.
  - **One entity for every visible part: a surface (decided 2026-12-05).** A surface is anything on screen with a name in the self map: a view in a dock or the centre, the header, the rail, the status line and its items, the palette, a toast, a card, a sheet. Each surface has a source, and the LLM reshapes a surface by writing a widget and rebinding the surface to it, through the same gate and Undo.
    - **Sources then** (the removed Classic IDE pack, `view … (source)`; Home's are in `packs/home/Home.elm`):
      - `WidgetNamed` and `shipped` are interpreted widgets the LLM can already rewrite: Agents, Agents' work, Timeline, Project problems, Widgets, Integrations, Start, Projects, Setup, Review room, Terminals and Debugger;
      - `Drawn` is interpreted pack code: Settings, Terminal and Workspace;
      - `System` is compiled into the shell and **not** reshapable: Problems, Outline, **Agent (the evidence tab)**, Threads and Diff. `Opens AgentsBoard` is shell code too;
      - the chrome is compiled too: header, rail, status line, palette and notifications (`shell/src/Main.elm`, `Chrome.elm`).
    - **Goal: `System` and compiled chrome go to zero.** Each becomes a widget on primitives the shell keeps (the editor, the terminal, the diff, the canvas are native elements a widget embeds), so every surface can be reshaped and none is special. The order follows what people look at: Agent (evidence), Threads, the Agents board, Problems, Outline, then the status line, header and rail as a chrome pack.
- **A virtual workspace synced with GitHub (decided 2026-12-05).**
  - **Prior art:**
    - github.dev and vscode.dev with GitHub Repositories edit over a virtual file system backed by the GitHub API, with no clone; changes stay local until a commit, and there is no terminal;
    - Jujutsu (`jj`) makes the working copy a commit that is snapshotted on every change;
    - GitDoc and Obsidian Git commit and push on a timer;
    - Codespaces and Cursor's cloud agents work in a remote clone and push to branches.
  - **For TeaIDE: a project kind `virtual`:**
    - files are read lazily through the GitHub API (or any git remote) into an overlay held by the core: the journal plus the Yjs documents we already co-edit;
    - nothing is written to a local disk;
    - every save is a snapshot, like `jj`;
    - on a timer and on idle, the overlay is pushed as one WIP commit to a shadow branch (`teaide/wip/<person>/<branch>`), and the base is fetched, the overlay rebased on it, and conflicts shown in the review room;
    - "Finish" squashes the WIP into a clean commit or a PR.
  - **Running things needs real files:**
    - the overlay is materialised on demand into a worktree on the core's machine or in the cloud, for builds, tests, the terminal and agents;
    - agents keep their own worktrees, so their branches sync the same way.
  - **Why it fits:**
    - the phone and a fresh cloud machine open a repository in seconds, with no clone;
    - people on several machines share one live branch;
    - nothing is lost if a machine dies, because the WIP is already on the remote;
    - the journal says who changed what.
  - **Limits, said plainly:**
    - API rate limits mean a large repository falls back to a partial clone (`--filter=blob:none`);
    - secrets in the overlay must never reach the shadow branch, so they are filtered by the same rules as commits;
    - a shadow branch is visible to the repository's readers, so private WIP goes to a fork or a private ref (`refs/teaide/…`), not a branch.
- **MCP: a big, beautiful catalogue, and every other tool's setup imported (decided 2026-12-05).**
  - **What is built:**
    - integrations are MCP servers over stdio, Streamable HTTP and SSE, plus OpenAPI as MCP;
    - OAuth, bearer tokens and secrets from the Keychain;
    - the project's `.teaide/integrations.json`;
    - a curated catalogue of 103 (`integrations/catalog.json`), 44 of them with a demo mode;
    - typed answers, `Auto.tool` forms, Make widget per tool, consent per call and the rights ceiling.
  - **A list as big as anyone's:**
    - the official MCP Registry (`registry.modelcontextprotocol.io`) is a second source, synced and cached, beside our curated catalogue;
    - entries carry a trust tag: verified by us, from the registry, or unknown;
    - search, categories and "popular" are Carbon's data table and tile group.
  - **Icons:**
    - the registry's `icons` field;
    - otherwise the brand's mark from Simple Icons (CC0), cached locally, shown as a Carbon tile;
    - otherwise a Carbon pictogram for the category.

    Never a hot-linked image: the shell stays inside the core origin.
  - **In one style.** Every mark sits on the same footing:
    - drawn monochrome in `$icon-primary` at 32 px, inside the same Carbon tile with the same inset;
    - colour only where Carbon allows it, on the integration's own page header;
    - a mark that cannot be drawn monochrome falls back to the category pictogram.
    - The sweep checks it: an icon size, one colour per grid.
  - **One click on:** the consent card, then OAuth or the secret's field, then a live check with `tools/list`, then the integration's tools.
  - **Add any server:** paste a URL or a command; the transport and OAuth are discovered.
  - **Import and export:**
    - read Cursor's `~/.cursor/mcp.json`, Claude Desktop's config, Claude Code's `.mcp.json` and `~/.claude.json`, VS Code's `.vscode/mcp.json` and Windsurf's into `integrations.json`, showing what was found first;
    - export ours back in their format;
    - this joins the "Import from VS Code" step.
  - **Agents do it too:** `mcp.search`, `mcp.propose` and `mcp.add`, through the consent card ("connect Linear" is one goal).
  - **Servers as store apps:** an MCP server packaged as a store app of the kind `server` installs with the same signature check and rights.
- **The Agents board as a canvas pack, Miro-grade, and collaboration to the full (decided 2026-12-05).**
  - **The board becomes a pack, not shell code.** Today it is `shell/src/Board.elm`. It moves to a widget pack on the canvas primitive (`Widget.drawing`, the X6 canvas), so an LLM can generate, change or replace it like any widget, and words reshape it.
    - Its cards follow the Carbon rules: no raw JSON in a plan card, paths shortened with a tooltip, and the "Comment" box laid out on the grid, not over a card.
  - **From Miro:**
    - frames and sections;
    - sticky notes and connectors drawn by people;
    - comments pinned to any card;
    - reactions and voting;
    - a timer;
    - templates (a retro, a plan, a review);
    - grouping and lasso;
    - alignment guides;
    - present mode, where everyone follows the presenter's camera;
    - a recorded walkthrough, like Talktrack: a voice and cursor recording over the board;
    - the assistant's moves: cluster these notes, summarise this frame, turn notes into goals.

    These are Carbon components on the canvas, not Miro's look.
  - **Collaboration, what is built** (`docs/collaboration.md`): presence, live cursors, co-editing, comments, follow mode, shared decisions, shared Ask threads, threads through git, phones, agents as participants, the review room.
  - **Collaboration, what is missing:**
    - **One session chat** for the people and agents in it, with mentions, beside the Ask threads.
    - **Voice** (D45, designed).
    - **Follow mode that also follows the canvas camera.**
    - **A live session feed:** every journal event of the session, filtered and readable, in a view and as a typed `Bus` source. Widgets, agents (through `ui`, narrowed) and guests can read "everything happening inside". A screen stream is not needed: following replays the same state, not pixels, so it is exact and cheap.
    - **Session replay:** scrub the journal's timeline and watch what happened, who did what, and what each agent ran.
  - **Selling.** Live collaboration, the board, voice, replay and the feed for guests are the paid team tier. The local workspace stays free.
- **Language servers as data, and an import from VS Code (decided 2026-12-05).**
  - **Today:** five languages are hard-coded in `integrations/lsp_language.ml`: OCaml, TypeScript/JavaScript, Python, C/C++ and Elm. A server is found on PATH or in the project's toolchain, and a missing one gives an install hint. Nothing else can be added.
  - **Servers as data:** one registry with language, extensions, command, arguments, root markers and initialization options.
    - The built-ins become its defaults, and common ones are added: rust-analyzer, gopls, jdtls, kotlin-language-server, lua-language-server, zls, sourcekit-lsp, haskell-language-server, bash-language-server, yaml and json servers, marksman.
    - The project's `.teaide/lsp.json` and the person's settings add or override entries.
    - Words and the palette work: "use rust-analyzer for .rs files", "Add a language server…".
    - A missing server shows its install command with Install. Install runs it in a terminal after consent; then the server restarts.
  - **Import from VS Code:** "Import from VS Code…" in the palette or in Settings shows what it found and imports only what the person ticks.
    - the project's `.vscode/launch.json`: debug configurations become our debug adapter's;
    - `.vscode/tasks.json`: tasks become commands;
    - `.vscode/settings.json` and the person's `settings.json`: excludes, formatter, tab size;
    - `keybindings.json`: our keys;
    - the extension list (`code --list-extensions`): extensions map to the servers above, and the light or dark theme maps to g10 or g100.
    - It reads, never writes VS Code's files. Cursor and Windsurf keep the same layout, so they come for free.
  - **Agents do it too.** Every step is a tool on the `ui`/settings handle, not a screen only:
    - `lsp.list`, `lsp.add {language, extensions, command, …}`, `lsp.install {server}`, `lsp.restart`;
    - `import.scan {from: vscode|cursor|windsurf}`, which answers what it found, and `import.apply {items}`.
    - An agent's call goes through the same consent card and the person's autonomy, like any change to settings (`docs/self.md`, "Acting"). Installs run in a terminal the person can watch, journaled with Undo where it can apply.
    - So "set up Rust here" or "bring my VS Code setup over" is one goal: the agent scans, proposes, asks once, installs, restarts the server and checks with `lsp_status`.
    - The self map gets the kinds `language server` and `import`, so words find them.
  - **Asked again (decided 2026-12-12):** "ask the agent to set up a language server, and see it at once when I open the code".
    - Rocq joins the registry: `vsrocqtop` (VsRocq, MIT) for `.v`, found in the project's opam switch (puppetx's 4.14.0 already has it and `ocamllsp`).
    - The new Editor (board H4) shows what a server says: marks in the line, the message on hover, a Problems list, and "No server for .v · Install". These need states on `Editor.dc.html`, approved before they are built; the old `Code.elm` had them.
    - Order: the board states and the registry with `lsp.*` tools in parallel, then the Editor's marks.
- **Every machine configuration through Puppet, written with puppetx (decided 2026-12-05).** [puppetx](https://github.com/jongleb/puppetx) (`~/Home/puppetx`) is the maintainer's OCaml DSL for Puppet manifests, with a core proven in Rocq.
  - Providers exist for ssh, the kernel, accounts, time, upgrades, the firewall, systemd and nginx.
  - Rocq proves its policies for each site: firewalled, minimal exposure, no root login, sandboxed services, no lockout.
  - The cloud's machines are built this way, as are the relay, the session hosts and a self-hosted store: a site in `infra/` (an OCaml executable that writes `manifests/`), applied with `puppet apply`. They are tested first on OrbStack Ubuntu machines on the maintainer's Mac.
  - The proven policies are a selling point for the enterprise and evidence story.
  - Missing providers (Postgres, Caddy or certificates, the TeaIDE services) are asked of puppetx through the private request log ("puppetx" section). A puppetx session or subagent makes them on a branch of `~/Home/puppetx`, like Dartea.
- **Cross-platform everywhere (decided 2026-12-05).**
  - **Clients:** the browser, Tauri 2 desktop (macOS, Windows, Linux) and Tauri 2 mobile (iOS, Android) all run the same shell. Nothing is written for one platform only, except a thin native adapter behind the device layer.
  - **The core** runs on macOS and Linux today. Windows comes through WSL first, then natively. That needs the pty (ConPTY), paths and process groups.
  - **Secrets go through one interface:** the macOS Keychain, libsecret on Linux, the Windows Credential Manager, and the iOS and Android keystores.
  - **Devices:** screen, notifications, files, camera, share sheet, all through the one device layer's schema.
  - **CI builds and smoke-tests every target:** core on macOS and Linux, the shell in Chromium, WebKit and Firefox, the Tauri bundles. A feature that works on one platform only is not done.
- **Native clients and one device layer (decided 2026-12-05).** "Package for iOS through Tauri" and "make the OS abstract, so events from iPhones, Androids and desktops are all picked up".
  - **Clients:** Tauri 2 for iOS and Android (one project), and the Swift launcher on macOS. Each is a client of a core on the person's machine, reached through pairing plus Tailscale or a tunnel. A phone cannot run the core: iOS allows no processes.
  - **One device layer in the OS.** Every client is a `device` object in the self map, with typed events and capabilities in one schema whatever the platform:
    - events: push received or opened, share sheet in, deep link, app foreground or background, network change, clipboard, file picked, notification action, biometric unlock;
    - capabilities: notify, haptics, camera or photo pick, location (when allowed), open URL, keychain.
  - **Platform adapters** (Tauri plugins, Swift, the browser's Web APIs) map native events into that schema. Apps declare what they use in `app.json` and get one consent card. Agents and widgets reach devices like any other object ("send this to my phone", "when I share a link from the phone, file it"). The events are journaled like everything else.
  - **Screen sharing as a device, embeddable in a widget (decided 2026-12-05).**
    - **The `screen` device:**
      - the shell asks with `getDisplayMedia`. The consent card's Allow is the user gesture the browser requires, and the person picks a screen, window or tab;
      - natively it is the platforms' screen capture: ScreenCaptureKit on macOS, ReplayKit on iOS, MediaProjection on Android.
    - **`Widget.screen`:** a widget can show a live share in its body (the person's own, a teammate's in the session, a phone's) when its `app.json` declares `screen`.
      - Asked per session, never silently.
      - A Carbon tag shows "Sharing" with Stop in the header while anything is shared.
      - Nothing is recorded unless the person also says so.
    - **Between people,** it goes peer to peer (WebRTC) over the session's collaboration channel; the relay only signals.
      - It complements follow mode, which shows TeaIDE state exactly. Sharing is for everything outside TeaIDE: a browser, a simulator, a design tool.
    - **Agents:** with the person's yes, an agent may take a still frame of a share, as an image for its model (journaled, budgeted), never a continuous stream.
    - **Journal:** `screen.shared` and `screen.stopped` record who shared what and to whom.
  - In the kernel, a device can be a served root (`/devices/<name>/…`), so teagent's consent and outside-text rules apply.
  - The maintainer installs Xcode and Tailscale. A device on Apple's free signing stays installed for 7 days; TestFlight needs the paid programme.
- **The product name in one place (decided 2026-12-05).**
  - Every user-facing occurrence reads one brand constant, generated for OCaml and Elm like the i18n catalogs: the shell's header and title, the app bundle and display names, notifications, the CLI's help text, the landing page, the store.
  - Internal names (modules, the `teaide` binary, `.teaide/`) stay until a rename is decided. Then they move with a migration for existing projects' folders.
  - A build check fails on the literal name outside the constant in user-facing strings.
- **i18n: code only in English, other languages in locale files (decided 2026-12-05).** Code is English only; other languages are supported in the user interface through i18n, never in code. Today 48 code files hold Russian word lists for the no-model readers (`core/self/summoning.ml`, `core/route/route.ml`, `core/brief/brief.ml`, `core/sessions/words.ml`, `core/store/asked.ml`, `core/evidence/asked.ml`, `shell/src/Asked.elm`, …), and the tests type Russian phrases inline.
  - **Words are commands, not code.** The no-model readers stop holding word lists, stems and stop words in code. Code has a registry of commands with English ids and typed slots (`open.project {name}`, `layout.place {view, side}`, `machine.connect {host}`, `goal.stop`, `evidence.export {month}`). `locales/<lang>/commands.json` maps phrases to them, e.g. `"open project {name}"`, with one generic matcher for every language. Typo tolerance and pointing words ("this", "that") are part of the matcher and the catalog, not per-reader lists.
  - **Catalogs:** `locales/<lang>/ui.json` holds the interface strings, with CLDR plural forms (one/few/many/other) and named placeholders. English is a catalog like any other.
  - **Docs:** they show English phrases and say "in any catalog language". Quotes of the maintainer's own words in dogfood reports are given in English, marked "(typed in Russian)".
  - **Typed, no ppx:** a dune rule generates `I18n` modules for OCaml and for Elm from `locales/en/*.json`, the same way `Protocol.elm` is generated. A missing key is a compile error in both. The build fails if a locale lacks a key, has an extra one, or breaks a placeholder. One generator covers both languages, where a ppx would cover only OCaml.
  - **The matcher:** it reads every installed language's `commands.json` at once, so mixed phrases still work.
  - **Tests:** Russian phrases move to fixture files (`test/fixtures/phrases/ru.json`). Properties check that every catalog phrase resolves to its command with its slots, and that ru and en cover the same commands.
  - **Waiting for `locales/ru`:** the D96 phrasings that were not hardcoded: "открой проект sqlgg", "открой проект ~/Work/x", "переключись на teaide", "переключи на teaide", and the noun forms "проект", "проекта", "проекты".
  - **The person:** the interface language is set in Settings, defaulting to the browser's. The widget maker writes names and labels through the catalogs. Packs and apps can ship their own `locales/`.

- **Next (decided 2026-12-05): one Settings menu, with keys and providers (D102 first).**
  - **Opens from everywhere:** the gear, ⌘, , the palette ("Settings", "Keys and models") and the words "открой настройки" / "куда вставить ключ".
  - **Models:**
    - provider per project or for the person: Anthropic, the company's gateway, OpenRouter, Bedrock, Vertex, or Claude Code (`claude -p`);
    - the key for each, kept in the Keychain and never shown back;
    - which model each step uses;
    - a "Test connection" button that runs one tiny turn.
  - **Keys:** every secret TeaIDE holds is listed in one place by name and where it is used (the model, GitHub, Slack, …), with set, replace and remove. Never the value.
  - **The rest:** budgets, autonomy (what runs without asking), the toolchain, machines, the store's sources, the theme and density.
  - **Org policy:** a key or provider the org layer locks shows as locked, with why.
  - **Same everywhere:** one design at every width; on the phone it is a page per section.

- **Reshape any surface by words (decided 2026-12-05).** The Classic IDE's own panels are widgets, and the maintainer wants an LLM to change them easily: "remove the tokens line from the Agents panel", "redo the whole layout like this". Built today: the arrangement by words (place, hide, move, switch, save layouts), the layer model over the pack's desktop (`docs/os.md` §2, `Layer.make`), and `os.propose_layer`. Missing:
  1. **Widget options.** A widget declares its knobs (`Widget.option`: which fields, density, what to show). Words toggle them with no model ("hide tokens in Agents"), stored in the person's layer.
  2. **Fork a built-in widget into the person's layer.** The maker copies the pack's widget source as an override of the same name, edits it as asked, and shows the diff in review. Hot reload keeps the last good version, and "reset Agents to default" restores it. The pack's updates then show as a merge.
  3. **Recompose the whole layout.** "Rebuild the layout: agents on the left, diff in the centre, no Outline". One model turn writes a layer through `os.propose_layer`: shown as a preview first, accepted in one step, undone in one step.

- **Vendor teagent f9b6e14 (R-T184 to R-T187):**
  - Mounted text is outside text: pass `Os.untrusted os`.
  - Server tasks: app servers get `~tasks` under their manifest ceiling, so an S3 or SQLite example answers from a fetch. Several requests can wait at once (R-T187, keyed `answer`/`update`).
  - Remote shell: `core/node` answers `Scheme.Run` in a git worktree of the remote root, enforcing hidden paths, no network unless hosts are listed, and the time limit, and streams the output. The machine's consent card offers "run commands" separately from "write through review".
  - Comes after Settings and before i18n.
- **Vendor the next teagent once:**
  - c5744f3 (R-T179, `Os.rooting`): mount machines and apps from one root; stop rebuilding the OS per set of APIs.
  - 88fe1a8 (R-T177): drop TeaIDE's cut of the last line of `out`, and show the "not kept" sentences in the step line and the evidence.
  - Also take c90f38e (R-T181, cut searches; `unkept` is renamed `notes`), 8940dd3 (R-T182: `/build-box` keeps its name), 7b832bf (R-T180: atomic commit, which our remote daemon should answer) and 1630702 (R-T183: the caller, so `/ui` is narrowed per process by the kernel path).
  - Comes after the next design pass (decided 2026-12-05).
  - **Done 2026-12-05** at teagent `1630702` (`docs/decisions.md`, "teagent 1630702 vendored"): one root per mount in every OS, notes in the step line and the evidence, an atomic remote commit, cut searches, `/build-box` with a `buildBox` handle, and `/ui` narrowed per caller.

- **IDE Store, the app market (decided 2026-12-05).** People and their LLMs publish apps, and everyone finds, installs, updates and rates them from inside TeaIDE. It rests on:
  - app storage;
  - install with signatures;
  - updates that ask again when rights grow;
  - a catalog.

  See `docs/apps.md` (Order) and `docs/store.md`.

  **Built 2026-12-05.** Storage, signed packages, install and update with consent, signed catalogs from settings,
  the Store screen and `teaide app publish` are built. Left:
  - the public store's hosting and key, which the maintainer approves (`docs/store.md`, "How a public store would be
    hosted");
  - ratings;
  - key rotation and takedown.

0. **Done 2026-12-04 (`docs/apps.md`, "Servers, mounts and the network"). teagent 29c20ad, 4416e24, 09f4e0e, 66be9d6: apps step 2, plus R-T178 for SSH mounts.**
   - Scheme servers (R-T166), mounting from the manifest (R-T168), and fetch for widgets.
   - Breaking:
     - our Scheme.elm goes;
     - the examples move to `Scheme.server` with `init`, and `answer` returns three values;
     - `Tools.Root.backing` replaces `Root.directory`;
     - `Tools.fetch ~hosts` replaces `Tools.fetch workspace`.
   - App servers are mounted with `Os.serving`. app.json's network hosts go to `Device.fetched` and `Handler.Ceiling.Hosts`.
   - This comes first, because SSH machines are mounted the same way.
1. **Done 2026-12-04 (`docs/collaboration.md`, "Machines"). SSH from the interface, as part of the OS, not a side panel.**
   - A `machine` kind in the self map (`teaide:machine/<alias>`, `local` is this one); words with no model connect ("подключи меня по ssh", "подключись к work по ssh", "connect to build-box", "open ~/api on the build box"), open its card ("open the work machine", "что открыто на work").
   - `machines.known` proposes the person's ssh config aliases (Includes, no patterns, no Match), plain known_hosts names, machines connected before and ssh git remotes: aliases and host names only.
   - `machine.connect` for agents, words and the form, always through the consent card (host, folder, read or write through review); `teaide remote` underneath; the model gets only the alias and the mount.
   - The machine's folder is mounted as `/<alias>` in `Servers.Mounts`; the remote daemon answers List, Read with a version, Stat, Search near the files, Write and Remove (only through commit after review); offline when the link drops, on the card and in the agent's step line.
   - Plain errors for exit codes 10–13; the machine card with Disconnect; the palette's "Connect to a machine over SSH" and its form; the palette ranks whole words, word starts and substrings before scattered letters.
   - Left: a Shell object to run commands there; a machine in `app.json`'s rights. R-T179 to R-T182 are vendored (2026-12-05): one root per mount, an atomic commit, cut searches said as cut, `/build-box` kept as typed.
2. **A design pass against the mockups.** Put the live Stage, Room and phone screens next to `docs/design/mockups/` at 390 and 1440, and bring spacing, type, faces, cards and empty states up to them. A separate critic compares the pairs.
3. **Done 2026-12-04 (dogfood D92, D93; decisions.md). Holes from the maintainer's own run:**
   - **D92.** At start, IDE widgets compile before their integrations connect, so Problems, Terminals and Debugger fail with "module `Lsp`, `Terminal` or `DebugTools` not found" and come back about 26 s later. A widget should wait for its integration, not fail. **Fixed:** it waits as "Waiting for <integration> to connect" (`widget.waiting`) and builds when the integration connects. It fails plainly only when the integration is off or has failed.
   - **D93.** With no `.teaide/toolchain.json` and no `_opam`, the code integrations run in whatever environment TeaIDE started in, so `ocamllsp` is silently missing when that environment lacks the opam switch. TeaIDE should find the switches that have ocamllsp and the project's OCaml version, and offer "use opam switch test54?" once. It writes toolchain.json when the person says yes. **Fixed:** `core/switches` chooses the switch, and one consent card from TeaIDE offers it. The lsp card says what to install. The words "use switch X" and "which toolchain" also work. Language servers are also looked for in `node_modules/.bin` and `.venv`.
   - **D94.** On a cold start the code index's symbol pass holds the index lock, so a session starting in that window waits up to about 11 s on this repository before its map is drawn. Draw the lexical map at once, and swap in symbols when the pass ends (the cache prefix changes once).
   - **D95.** The index polls every 20 s because the core has no file watcher. Add one (FSEvents or inotify through the existing tools) and drop the polling.
   - **D96.** From a project in Live tiles there is no visible way to open another project. On a project core's address, `launcher=1` is silently ignored (the maintainer tried it): it should open the start surface, or the project page should offer a way there. ⌘O and "Open a folder…" exist only on the launcher (`?launcher=1`), and the project switcher only in the Classic IDE's header ("Projects and hosts").
     - Opening another project must work from every layout and on the phone: ⌘O, a palette command "Open a folder…", the words "открой проект ~/Work/x" / "open project sqlgg" (recent projects in the self map as a `project` kind), and a project switcher in every header.
   - **D97.** On the maintainer's teaide in Live tiles, Explorer's tile shows `lib.dom.d.ts` as the latest file, and an error toast says "The path is outside the project: ~/.npm/_npx/…/typescript/lib/lib.dom.d.ts".
     - A language server's file outside the project (here the TypeScript server's lib, through npx) leaked into the project's file list or recent files.
     - Such files should open read-only as library sources, or not be offered at all, never as a red error.
     - The Problems tile's 1 error should say what and where.
     - **Fixed 2026-12-05 (decisions.md).** The source was a definition jump: the TypeScript server, started through npx, answered with its own `lib.dom.d.ts` in the npx cache. `file.open` held absolute paths only inside the opam switch, so the core replied `path_outside`, the shell toasted it red, the tab stayed in the saved arrangement, and the active path became the palette's first "recent" entry and the Explorer tile's "latest" file. Now `Toolchain.holds` also holds real paths under the npm cache's `_npx` folder, so such a file opens read-only; the palette and the Explorer tile keep only project paths; and a file that cannot be opened is said in the status line and shown in its tab, not toasted. The Problems tile shows the error count and where the first one is.
   - **D98.** `test/pbt/integration/pbt_hub.ml` "a server that ends is started again with backoff" failed once under load (seed in the run of 2026-12-05) and passed three reruns. It is timing-bound: make the backoff clock injectable so the property is deterministic.
   - **D99** (**done 2026-12-05**, decisions.md "Widget truth"). The Widgets list comes from the journal's `widget.made` events, so it shows a widget whose file is gone as green. On the maintainer's sqlgg, Game2048, TodoMvc, ShopTables, TwentyFortyEight and SqliteTables were made by live acceptance runs that used a scratch config under the scratchpad, since deleted. Opening one shows an endless skeleton.
     - Fix: show a gone file plainly ("file is gone: <path>") and offer to drop the entry or make it again.
     - Live runs must never write widgets for the maintainer's project into a scratch config without saying so in the run's report.
     - The root cause (2026-12-05): a run with a scratch config used the maintainer's real project. The project journal is shared, so the scratch config's personal widgets leaked into the maintainer's list. Fix it at the root as well:
       - the list of personal widgets comes from the person's config folder. A `widget.made` event counts only for the config it names, so an entry from another config is shown as "made in another config: <path>", with Copy here and Drop;
       - personal-place events carry the config's identity (a stable id stored in the config folder), and the shell filters them by it;
       - test and live runs never open the maintainer's projects. They run on a fresh clone of the project in the scratchpad (`git clone --local`), so its `.teaide/` is theirs alone.
     - **Done:** each config folder has a stable id (`<config>/config-id`) that personal-place events carry; each core works out where a widget stands for its own config (`Widgets.Standing`, never journaled): "File is gone: <path>" with Restore and Remove, "Made in another config: <path>" with Copy here and Drop; old entries are this config's only when the core hosts them. A program that never arrives says so after 20 s.
   - **D100.** The Widgets list says "building" for a widget that is `widget.waiting` on an integration (the Slack widgets on sqlgg, whose Slack integration is in demo mode and never connects there).
     - Say "Waiting for Slack".
     - After a bound, say why it is not connecting, and offer to turn the integration on or hide the widget.
     - **Done 2026-12-05** (decisions.md "Widget truth"): the list and the tab say "Waiting for Slack", the tab says why after 20 s, with Turn on and Hide; test/e2e/widget-standing.mjs.
   - **D101.** At start IdeProblems journals `widget.failed integration_off`, then `widget.waiting`, then goes live (sqlgg seqs 1047, 1066, 1068). D92's check runs before the hub has registered the integration. Read the hub's state only after its integrations are listed.
   - **D102.** The `anthropic` provider reads its key only from `ANTHROPIC_API_KEY` in the core's environment (`core/model/model.ml`). The maintainer wants to use the company's key. Needed:
     - the key in the Keychain, set from the UI like integration secrets (`integration.secret`), never shown back;
     - `ANTHROPIC_BASE_URL` and custom headers for a company gateway;
     - Bedrock and Vertex for the direct provider. The `claude -p` path already passes these through its allow-list.
     - the org layer can pin the provider and forbid personal keys (policy).
     - OpenRouter as a named choice: base `https://openrouter.ai/api`, its key as a bearer token, and Claude model names mapped where OpenRouter needs its own ids. Do the same for the `claude -p` path (`ANTHROPIC_BASE_URL`, `ANTHROPIC_AUTH_TOKEN`, an empty `ANTHROPIC_API_KEY`). The model settings show which provider and key are in use.
   - **D103** (**done 2026-12-05**, decisions.md "A person's own click runs as them": only TeaIDE's shipped packs skip the card; the config folder, where the maker saves LLM-written widgets, still asks until D111) **(decided 2026-12-05).** In Source control the maintainer chose a branch. The row then showed a spinner, "Switch to klean2", for minutes.
     - Cause: the Classic IDE's own Source control widget asked consent for `git_checkout` (`consent.asked c1296`, asker `IdeSourceControl`). The card waits in the bell as "An agent wants your consent", far from the click, and the spinner never says it is waiting.
     - Fix:
       - a person's direct click in a built-in or person-installed widget runs as the person, with no card. The journal still records it, and Undo still takes it back;
       - a card that is needed (an agent, an untrusted app) shows inline at the control that asked, as the Carbon callout, with Allow and Deny, and names the real asker. "An agent" is wrong when the asker is a widget;
       - a pending action never shows a bare spinner: it says what it waits for, and after a bound it says why.
       - The sweep covers a pending consent at the control.
   - **D104 (2026-12-05).** After main was rebuilt, the maintainer's Widgets list failed: "I cannot find a `Bus.Gone` variant".
     - Cause: the daemon (`teaide daemon run`, started 09:41) kept serving a core from the old binary, while packs are read live from the repository. The new `IdeWidgets.elm` met the old core's embedded `Bus`.
     - Fix:
       - the launcher compares the running core's build id with the binary on disk. When they differ, it says "TeaIDE was updated" and offers to restart the cores, keeping the running goals (they resume from the journal);
       - a pack read live is compiled against the core it runs in, so a pack newer than its core is refused with a plain message ("this pack needs a newer TeaIDE; restart"), not a compiler report.
   - **D105 (2026-12-05).** `team.mjs` times out about one run in three on main and on branches. It waits for `#queue cds-content-switcher-item[data-filter="teaide"]` after opening the queue. The filter item renders later than `#queue`, or the queue reopens. Wait for the switcher, not the modal. Done (wave A): the strip shows only once the queue holds a GitHub item, and the external pull requests land up to a minute after the start; `filterTo` waits for the switcher item itself, reopening the queue if it closed.
   - **D106 (2026-12-05).** `workspace-pack.mjs` fails "Enter creates the file on disk and opens it" on main, then stops at "the pane menu never offered Rename".
   - **D107 (2026-12-05).** `agent-first.mjs`, the Agents canvas at 1024: "Hand off to a new agent" starts 196 px from the column's edge (g10, g100). It fails on main too. It is the finished-goal actions the sweep is to cover.
   - **D108 (decided 2026-12-05).** This is the acceptance list for the pane in wave B:
     - the goal title is a display size, clipped at the top of the pane;
     - the status tag, "1 agent" and the budget sit on different baselines, and the budget bar hangs under one of them;
     - the participants are 96 px avatars with a wide gap, a circle beside a square;
     - the AI label sits after the heading as a bullet ("Widget maker ▪ AI");
     - the selected agent row runs past the pane's right edge, with no inset;
     - eight "Answered in N s" lines are noise: fold them into one "8 answers" row;
     - "Writing the widget" appears twice;
     - the result text runs to the pane's edge, and it speaks in probe terms ("-15px from the right edge of the table"): say it in plain words;
     - the actions' ghost buttons start on the thread rail, and a hover box crosses it (D107). "Hand off to a new agent" wraps onto its own row;
     - there are two dividers at the end.
     - a running agent's thinking is streamed twice, in the spotlight card and in the thread below: one live place;
     - agents are named by the first words of the ask ("сделай виджет с" → "CC"), and the maker is "Widget for your TeaIDE" → "WT". An agent gets a role name ("Widget maker") and Carbon's AI avatar, not initials of a cut sentence;
     - the AI label floats alone in the middle of a row;
     - a new ask typed while an old goal is open became that goal's turn 2. The composer must say plainly which chat it adds to, and a new ask unrelated to the open goal asks "new chat or this one?";
     - the goal title is the whole ask with a long path: a short title, the path shortened with a tooltip.
     - "1 needs you" in the status line opened the bottom Agents tab on a finished goal, while what waited was TeaIDE's own consent to use the `4.14.0` opam switch for ocamllsp (c2309). It shown nowhere in reach. "Needs you" opens the waiting thing itself and says in words what it is;
     - in "Chat only", sending from the centre composer does not move the person into that chat: the new chat opens where they typed;
     - a pane's "…" menu has no Close, and the dock resizer's handle draws over the open menu;
     - the bottom panel's tabs run to ten ("Problems", "Project problems", …, "Agents' work", "Agents"), with two of them for agents: fold them into fewer, named for what they hold.
     The sweep opens this exact state (a finished goal with its steps and actions, at rest and on hover) at every width.
   - **D109 (decided 2026-12-05).** Three asks typed into an old SQLite goal (before 4c44302) went wrong:
     - the particles widget was named `ShopParticles` from the old goal's context, and it never builds: it imports `Time` (`Time.every 33`), and the widget runtime has no `Time` kernel ("UNKNOWN KERNEL Time.elm"). The maker kept failing the build and never said why in words. Widgets have no clock: there is no `Widget.every` or frame subscription, and the brief does not say so. Add a frame/tick primitive (`Widget.every ms msg`, `Canvas.onFrame`) to the runtime and the brief; a compile error naming a missing kernel is answered by the brief, not retried blindly;
     - the triangle widget overwrote the person's `ShopTables.elm` in place, because the ask became a turn of the goal that made ShopTables. A follow-up must not replace an unrelated kept widget: a new widget gets its own name and file, and "Keep the change?" (D63) is shown where the person looks;
     - a question ("which widget was made last") went to the maker as turn 2 and was cut by a core restart: a question is an Ask, not a goal turn.
     - **Done 2026-12-05** (decisions.md "D109"): `Widget.every ms msg body` and `Widget.onFrame msg body` are a widget's clock, drawn as `<x-ticker>` and let in by the core only while the widget is shown, 33 ms apart, one at a time; a build that imports `Time`, `Browser`, `Process` or `Random` is answered with the primitive and a failed build says why in words. `Widgets.Aim` decides new or change from the words (named, pointed at, open; the model only for an open widget the words do not settle), journaled as `widget.aimed`; a new widget's brief is the ask alone and a module name that is taken is renamed from the ask. A question to a goal that is not running starts an Ask thread. The maker agent carries the role "Widget maker". teagent R-T188 asks for `Live.every` and `Canvas.onFrame`.
   - **D110 (decided 2026-12-05).**
     - the side nav opens as an overlay without a scrim over a half-shown left dock, whose text is cut mid-word ("c-ide, …ce …our …own docks for"), beside a diff squeezed to a strip;
     - eight places and Integrations and Settings are one flat list: nothing says where you are or what each place holds;
     - under the narrow breakpoint the window shows one region at a time, yet three regions show at once here.
     Wanted: under the breakpoint one region fills the window, and the side nav is Carbon's overlay with a scrim that closes on a pick and takes you to that place full-screen. Places are grouped (Work: Explorer, Search, Source control; Agents: Agents, Board; Run: Run and debug, Tests; Make: Widgets), and the current one is marked. The sweep opens the side nav at 390 and 768 and fails on anything cut or showing behind it.
   - **D111** (**done 2026-12-05**, decisions.md "D111: a widget's commands run sealed" and "D112: typed project commands"; open: an agent's hub `terminal.run_command` is not contained yet, and the maker asks the person for a declaration rather than writing it) **(decided 2026-12-05).** A widget that needs a project's CLI could only build a shell string for `terminal.run_command`.
     - Problems:
       - the person cannot judge 20 lines of shell;
       - the call is tagged `reads` while the script writes (`mktemp`, `cat >`, `rm -rf`);
       - "always allow" is unsafe because the string differs each time;
       - the output is cut apart by `printf` markers.
     - Wanted: **typed commands.**
       - A project command is declared with typed arguments, e.g. `sqlgg.generate { gen, dialect, sql }`. It runs without a shell (exec with argv, the SQL on stdin, no temporary files) and answers a structure.
       - The maker declares such a command when a widget needs a CLI, and widgets and agents reuse it.
       - The consent card says it in words ("QueryLab wants to run sqlgg generate (xml, sqlite) on your query, read only"), and "always allow" binds to the command's fixed shape.
       - `terminal.run_command` classifies a script that writes (redirects, `rm`, `mktemp`) as a change, not a read.
     - **Sandboxed since 2026-12-05** (decided 2026-12-05). A widget's `terminal.run_command` used to run `/bin/sh -c` in the project root with the person's full rights (integrations/terminal.ml), guarded only by consent, the journal and the timeout, with `reach: reads` a guess from the text. It now runs Contained, as agents' shell does (APFS clone, Seatbelt, no network). An agent's `terminal.run_command` through the hub still runs in its worktree with the person's rights, behind its card.
       - Wanted: widget commands run through the same Contained handler: a `reads` call in the clone with no writes and no network, so the core enforces read-only;
       - a widget's changes land in the overlay and go through review like an agent's;
       - "always allow" only for typed commands.
   - **An intelligent view (decided 2026-12-05).**
     - **Today:** clicking the active rail item hides the left dock, `⌘1` toggles Agents, `⌘J` the panel and `⌘E` the code. Words work too: "hide the agents", "закрой левую панель". None of this is shown where the person looks.
     - **Wanted:**
       - every dock has a visible Close and Collapse in its header (Carbon icon buttons);
       - the layout adapts to what is happening: an agent that needs you brings its card forward, a finished goal shows its result, and idle docks collapse to the rail;
       - the person's focus widens the region they work in;
       - every adaptation is an arrangement op with Undo, and words override it ("keep the agents open").
     - It builds on Room and Stage, which already choose a quiet default, and on the self map.
   - **D113 (decided 2026-12-05).** Typed words are routed by hand-made keyword parsers before any agent sees them.
     - Today `core/bin/main.ml` (`input_submit`) tries `Store.Asked.read`, `Self.New_app.read`, `Widgets.Blueprint.asked` and `Evidence.Asked.read` in turn, each with its own English and Russian word lists. `Evidence.Asked` even lowercases Cyrillic by hand and lists Russian case forms ("доказательства", "доказательств", "доказательствах").
     - Problems:
       - brittle: a form missing from a list ("доказательствами", "выгрузи-ка") or any third language falls through to the planner;
       - false positives: a question ("how do I export evidence for this month?") runs the export instead of being answered;
       - routing is spread over several parsers, while `docs/kernel.md` §4 names the router as the only place that decides it;
       - natural-language words in code, against the English-only repo rule.
     - Wanted:
       - every such action is a typed command (palette and queue: "Export evidence…" with a period picker; open the Store; new app);
       - free text in any language goes to the router, which turns it into one typed call (`Evidence.export period`) through teagent, so no word list stays in the core;
       - the summon and widget words of D58/D62 move the same way.
     - Not now: after the demo, with the other dogfood holes.
