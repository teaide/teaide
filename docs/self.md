# TeaIDE knows itself

Design, 2026-12-04. Steps 1 to 3 of "Order" are built (2026-12-04); "Today" says what runs and what is left.

TeaIDE should know everything it has and everything on screen. When a person, an agent or a teammate names something, TeaIDE should know at once what they mean and be able to open it:
- "open the review room";
- "show Mira's comment";
- "the chart with the failing deploys";
- "close that";
- "put this next to the diff".

TeaIDE can do this because almost everything in it is interpreted. Widgets, layers and the workspace program are Elm programs that teagent runs, so their types, doc comments, models and view trees are data TeaIDE can read. A compiled IDE cannot read itself this way.

## Today

`core/self` holds the self map and the words that reach it; `core/layout/summoning.ml` moved there.
- **The map** (`Self.Catalogue`) is computed on each phrase from the journal and from what the core sees now (`core/bin/seen.ml`): the workspace program's views, commands and layouts, the programs that run (their doc comment and the tree they draw), the packs, the integrations, the files the git working tree changed (read at most every two seconds), presence, the person's focus and the person's layer. Kinds: view, widget, layout, layer, pack, session, agent, person, file, diff, comment, integration, setting, command, evidence card, machine (this one, the ones connected over ssh, the places the person's ssh knows; `docs/collaboration.md`, "Machines"). Not yet: terminal, thread (Ask threads), budget.
- **Names** are derived: the module name split into words ("SentryIssues" is "sentry issues"), the short name a widget's doc comment opens with ("The Classic IDE's review room (…" is "review room"), a view's or a command's title, an agent's title, a goal's text, a comment's first words. The pack's hand-written English and Russian names stay and win over a derived name another entry also has.
- **`about`** is the title and first figures and labels a widget draws, an agent's task and latest state, a file's path with "changed", its comment count and who has it open, a comment's author, target and text.
- **The person's layer** (`<config>/workspace/settings.json`, key `self`) adds names (`aliases`: `{"teaide:widget/Snake": ["the game"]}`), hides entries (`hidden`), and adds pointing words (`pointing`).
- **Refs.** `Self.Ref` is `teaide:<kind>/<percent-encoded id>` (`goal` for a session, `comment` for a comment), round-tripping; the shell reads the same URIs (`shell/src/Object.elm`). `Widget.presenting (Widget.refTo "file" "NOTES.md") body` marks content as an object: the shell makes it focusable (focusing it sends `ref.focused`), and its menu, also on right-click, offers Open, Ask about it, Start a goal with it and Copy its ref. No drag and drop yet.
- **Acting.** A panel is placed, hidden or moved; a session or an agent opens its chat through the layout's picks (so Undo takes it back); a layout or a pack is switched to; anything else is an `open` arrangement op that the speaker's own shells act on, everyone's when they said so ("open it for everyone", "покажи всем"): a file opens, a diff opens in review, a person is followed, a command runs, a comment opens the file it is on, and a machine opens its card in the Projects panel (`teaide:machine/local` is this one). Words that connect to a machine ("подключись к work по ssh", "open ~/api on the build box") read as connecting: a question with the places the person's ssh knows when they name none, then the consent card. Words that ask where a name is defined ("where is parse_select defined", "find the definition of Index.built", "найди определение area", "где определён area") open its definition at the line, from the code index (`docs/roadmap.md`, "Code index"); two to four definitions make one question, none says so. Words about the toolchain read with no model too: "which toolchain" (or "какой тулчейн") says what the project builds with and whether its language server is found; "use switch test54" (or "use opam switch test54", "используй свитч test54") writes `.teaide/toolchain.json` for that opam switch and restarts the code integrations in it. The palette has "Which toolchain does this project use?".

Still with a model: phrases that name nothing in the map, or name it in a way no step reads ("put Sentry issues next to the diff"). Two or more candidates ask one question with a button each; the model fallback does not get a slice of the map yet (step 4).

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
4. **The model fallback** with a slice of the map, and one question when a name is ambiguous.
5. **The map as the `ui` server's directory** in the kernel, narrowed per process.

Tests: `test/pbt/self` (every entry's derived names resolve back to it, alone and after its kind's word; a misspelt name within the bound resolves to its entry; a pointing word resolves to the focus, else to the last thing named that the verb can act on; Ref URIs round-trip, and the shell reads every URI the core writes; words connect to a machine, open its folder or its card, and never connect to this one). `test/e2e/workspace-words.mjs` runs "open the review room", "покажи агента Sentry issue", "show Mira's comment", "put this on the left", then focuses a presented object, opens its menu and says "open this", all on the replay model with no model turn.
