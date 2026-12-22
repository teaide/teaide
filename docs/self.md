# TeaIDE knows itself

Design, 2026-12-04. Steps 1 to 5 of "Order" are built (steps 1–3 on 2026-12-04, 4–5 on 2026-12-05); "Today" says what runs and what is left.

TeaIDE should know everything it has and everything on screen. When a person, an agent or a teammate names something, TeaIDE should know at once what they mean and be able to open it:
- "open the review room";
- "show Mira's comment";
- "the chart with the failing deploys";
- "close that";
- "put this next to the diff".

TeaIDE can do this because almost everything in it is interpreted. Widgets, layers and the workspace program are Elm programs that teagent runs, so their types, doc comments, models and view trees are data TeaIDE can read. A compiled IDE cannot read itself this way.

## Today

`core/self` holds the self map and the words that reach it; `core/layout/summoning.ml` moved there.
- **The map** (`Self.Catalogue`) is computed on each phrase from the journal and from what the core sees now (`core/bin/seen.ml`): the workspace program's views, commands and layouts, the programs that run (their doc comment and the tree they draw), the packs, the integrations, the files the git working tree changed (read at most every two seconds), presence, the person's focus and the person's layer. Kinds: view, widget, layout, layer, pack, session, agent, person, file, diff, comment, integration, setting, command, evidence card, machine (this one, the ones connected over ssh, the places the person's ssh knows; `docs/collaboration.md`, "Machines"), terminal (the open terminals, polled from `terminal.pty_list` every two seconds, with their title, command and folder), thread (an Ask conversation, named by its first question) and budget (`teaide:budget/today`, "Today's spend": the tokens spent since local midnight and each running goal's spend against its budget; one more per goal).
- **Names** are derived: the module name split into words ("SentryIssues" is "sentry issues"), the short name a widget's doc comment opens with ("The Classic IDE's review room (…" is "review room"), a view's or a command's title, an agent's title, a goal's text, a comment's first words. The pack's hand-written English and Russian names stay and win over a derived name another entry also has.
- **`about`** is the title and first figures and labels a widget draws, an agent's task and latest state, a file's path with "changed", its comment count and who has it open, a comment's author, target and text.
- **`can`** is the verbs that act on it (from where it lives), the messages its program accepts (the constructors of its `Msg`, read from the source: `Tick Float`) and the workspace commands that take it (Show/Hide/Toggle a view, Switch a layout).
- **`where`** is the place (a dock, the editor, a session's chat, a card, the review queue) and the state: open with where it shows now ("the right dock of Agents", "running in test", "in the editor", "open for Mira") or closed. Views and widgets read the current layout's picks; anything someone has open (presence) is open for them.
- **The person's layer** (`<config>/workspace/settings.json`, key `self`) adds names (`aliases`: `{"teaide:widget/Snake": ["the game"]}`), hides entries (`hidden`), adds pointing words (`pointing`), and says which kinds agents may see (`agents`: `["view", "widget", "file"]`; every kind when unset).
- **Refs.** `Self.Ref` is `teaide:<kind>/<percent-encoded id>` (`goal` for a session, `comment` for a comment), round-tripping; the shell reads the same URIs (`shell/src/Object.elm`). `Widget.presenting (Widget.refTo "file" "NOTES.md") body` marks content as an object: the shell makes it focusable (focusing it sends `ref.focused`), and its menu, also on right-click, offers Open, Ask about it, Start a goal with it, Where it is and what it can do (the entry's kind, about, `can` and `where`, read through `ui.entry`) and Copy its ref. No drag and drop yet.
- **Acting.** A panel is placed, hidden or moved; a session or an agent opens its chat through the layout's picks (so Undo takes it back); a layout or a pack is switched to; anything else is an `open` arrangement op that the speaker's own shells act on, everyone's when they said so ("open it for everyone", "покажи всем"): a file opens, a diff opens in review, a person is followed, a command runs, a comment opens the file it is on, a terminal shows in the bottom panel ("открой терминал с тестами" is the one in `test/`), a thread reopens in the Ask threads ("вернись к треду про индекс"), a budget opens the budget setting and says the figures ("покажи бюджет"), and a machine opens its card in the Projects panel (`teaide:machine/local` is this one). Words that connect to a machine ("подключись к work по ssh", "open ~/api on the build box") read as connecting: a question with the places the person's ssh knows when they name none, then the consent card. Words that ask where a name is defined ("where is parse_select defined", "find the definition of Index.built", "найди определение area", "где определён area") open its definition at the line, from the code index (`docs/roadmap.md`, "Code index"); two to four definitions make one question, none says so. A widget's command never runs in the person's real project: it runs sealed, in a copy, and what it changes comes back as a diff in review (D111). A project's own tools are named in `.teaide/commands.json` and called by name (`sqlgg.generate`), so a card can say what runs in words (D112). Words about the toolchain read with no model too: "which toolchain" (or "какой тулчейн") says what the project builds with and whether its language server is found; "use switch test54" (or "use opam switch test54", "используй свитч test54") writes `.teaide/toolchain.json` for that opam switch and restarts the code integrations in it. The palette has "Which toolchain does this project use?".

"What is open", "что у меня открыто" lists what is open and where (at most twelve, the rest counted), with no model.

In a chat on the person's Claude Code or Codex login, the session edits code and builds widgets itself through
TeaIDE's MCP tools. It can open files and diffs for the person. A running widget stays in the chat with Undo.
If it needs a new project command, the agent can propose it and **Add command** saves it as a Commands tool.
Running that command has its own consent.

Words typed into a chat read with no model before its agents get them (D109, 2026-12-05):
- **A question** ("which widget was made last", "what is running", "какой последний виджет был сделан", "почему сборка упала", "есть ли …", "tell me …") to a goal that is not running goes on in the same chat (decided 2026-12-22, after a person's question opened a second chat and left the first at "Sending"): the goal gets a turn whose planner answers it, whatever kind of work the goal was, and nothing is changed for an answer (`Sessions.Words.Question`, `Agents.followed ~heard:`Question`). A request put as a question ("can you…", "could you…", "можешь…", "how about…") stays work. To a running goal a question goes to its agents, as before.
- **Which widget a widget ask makes** (`Widgets.Aim`): words that ask for a widget ("make a widget that…", "сделай виджет…", "another widget") make a new one with its own name and file. A kept widget is changed only when the words name it ("ShopTables", "shop tables"), point at it ("make it prettier", "сделай его крупнее": the widget of the chat, else the one open), or ask a change while the person has it open (the map's `where` and focus). An open widget with words that say neither goes to one model turn (cue `resolution: <words>`, "change" or "new"). Anything else makes a new widget. The decision is journaled as `widget.aimed` (how: words or model, and why in a line) and shown as the maker's first step.

- **The model fallback** (step 4, `Self.Slice`). Words no step reads ("put Sentry issues next to the diff") go to one turn of the arranger's step model (Haiku unless the person's tuning says otherwise, effort low, the isolated `claude -p`) that gets the words and a slice of the map, never the screen. The slice holds the entries whose names or `about` share a word with the phrase (exact 3, a stem or typo 2), +4 when the phrase says their kind, +1 for the focus; taken by score up to 2,048 bytes, then sorted by kind and ref, so the same map and words give the same bytes. A line is `ref kind "names|…" about [verbs]`, about cut to 80 bytes. The model answers `{"ref", "verb", "side"?, "layout"?}`, `{"ask", "refs": [2–4]}` or `{"none"}`, read strictly: unknown keys, a ref outside the slice, a verb the entry cannot do and a layout that is not a slice layout are refused, and the arranger takes the words as before. The turn is metered and journaled like any step (cue `resolution: <words>`, a step line with the slice's size), so Undo, replay and evidence include it.
- **The `ui` handle** (step 5, `Self.Directory`). The core hosts the `ui` integration: `ui.list {kind?}`, `ui.resolve {words}` (no model) and `ui.entry {ref}` answer entries as JSON (ref, kind, title, names, about, can, where). An agent's call reads the map narrowed for its process (`Self.Catalogue.for_agents`): only the kinds the person's layer lets agents see, no files its OS mounts hidden, no presence. `ui.open {ref, for?}` opens a thing for the person (or everyone) only after the consent card (or the person's autonomy for `ui/open`), through the same arrangement path as words, journaled with Undo; a shell's call to `open` is refused. The kernel path (R-T183): the core serves the map as the root `/ui` once (a folder per kind, a file per entry by its id, read-only), and its answer narrows per caller: `Named "person"` (the core's root) sees it whole, an agent (`Named <agent id>`) sees what its process may, an unnamed caller what an agent of the plain project OS would. The `ui.*` calls still narrow in the agent's handler, with the same function.

## The self map

The self map is a directory of everything TeaIDE can name. It is built from what is interpreted, not written by hand. Each entry has these fields:

| Field | Where it comes from |
| --- | --- |
| `ref` | A typed reference with a URI form (`docs/os.md` §7.1). |
| `kind` | One of: view, widget, layout, layer, pack, session, agent, person, file, diff, comment, thread, terminal, integration, setting, command, evidence card, budget, machine. |
| `names` | Derived automatically from the module name, the doc comment, the view's title and its labels. Translations and synonyms are added once, when the thing is made: the widget maker and pack authors write them, and the model fills in what is missing. |
| `about` | A one-line description of what it shows now, read from its model or its view tree (for example "3 failing deploys, last 14:02"). |
| `can` | Its actions: the messages it accepts and the commands that take its kind. |
| `where` | Open or closed, which window, dock or canvas it is in, and who is looking at it (presence). |

Entries appear and disappear with the process table, so the map is always current. In the kernel it is the directory of the `ui` server (`docs/kernel.md` §3), and each process sees only the part of it that its namespace allows (R-T168).

## How a name is resolved

TeaIDE tries the cheapest step first and stops at the first that answers:
1. An exact name, or a name with a typo (D32), from the self map. No model.
2. A pointing word ("this", "that", "here", "the one Mira has open"), read from the person's focus and selection, the last thing named in the conversation, and presence. No model.
3. Kind plus content ("the chart with deploys"): match `names` and `about` within that kind. No model.
4. Otherwise, a model turn that receives only a compact slice of the self map, never the screen. When it cannot tell between two candidates, it asks a single question.

Every resolution becomes a `Ref`, so "open", "show", "move", "share", "AirDrop to Mira", "start a goal with it" and "explain it" all work on anything in the map. A resolution is also an ordinary call in the journal, so Undo, replay and the evidence trail include it.

## Customisable like everything else

The self map is configuration in the person's layer like everything else:
- extra names and aliases;
- hiding things from the map;
- custom pointing words;
- which kinds agents may see.

The built-in layout, the Room with Stage as its quiet default, is only the starter pack's choice. A pack or a person can replace any of it, and the map follows whatever is actually there.

## Order

1. **Widen the catalogue to every kind**, with names derived automatically (module name, doc comment, title, labels). Agents, sessions, files, diffs, comments, layouts, integrations, settings and commands become summonable without a model. Built.
2. **Refs and presentations** (`docs/os.md` §7.1–7.2). Anything a view marks as an object becomes addressable, draggable and shareable. Built without drag and drop and sharing.
3. **Pointing words and the content match** (`about`), from focus, selection, conversation and presence. Built; selection is the focused presented object, and "what Mira has open" reads presence.
4. **The model fallback** with a slice of the map, and one question when a name is ambiguous. Built: a bounded, byte-stable slice, the cheapest step model, a strict answer.
5. **The map as the `ui` server's directory** in the kernel, narrowed per process. Built as a hosted `ui` integration narrowed in the agent's handler, and as the served root `/ui` narrowed per caller (R-T183).

Tests: `test/pbt/self` (every entry's derived names resolve back to it, alone and after its kind's word; a misspelt name within the bound resolves to its entry; a pointing word resolves to the focus, else to the last thing named that the verb can act on; Ref URIs round-trip, and the shell reads every URI the core writes; words connect to a machine, open its folder or its card, and never connect to this one; the slice is at most 2,048 bytes and the same bytes for the same map; a model answer naming a ref outside the slice is refused; an agent's `ui` handle never lists, resolves or finds a kind the layer hides; the terminal, thread and budget words open them). `test/e2e/workspace-words.mjs` runs "open the review room", "покажи агента Sentry issue", "show Mira's comment", "put this on the left", then focuses a presented object, opens its menu (and "Where it is and what it can do") and says "open this", then "открой терминал с тестами", "вернись к треду про индекс", "покажи бюджет", "что у меня открыто" and "what is open", all on the replay model with no model turn; "put Sentry issues next to the diff" is resolved by the slice turn, not the arranger.
