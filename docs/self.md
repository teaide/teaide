# TeaIDE knows itself

Design, 2026-12-04. Nothing in this document is built yet except the panel catalogue under "Today".

TeaIDE should know everything it has and everything on screen. When a person, an agent or a teammate names something, TeaIDE should know at once what they mean and be able to open it:
- "open the review room";
- "show Mira's comment";
- "the chart with the failing deploys";
- "close that";
- "put this next to the diff".

TeaIDE can do this because almost everything in it is interpreted. Widgets, layers and the workspace program are Elm programs that teagent runs, so their types, doc comments, models and view trees are data TeaIDE can read. A compiled IDE cannot read itself this way.

## Today

`core/layout/summoning.ml` keeps a catalogue of panels: the pack's views and the person's widgets. Each has hand-written names in English and Russian, so "show tests" or "активируй Sentry" opens a panel without a model. The catalogue's limits:
- it covers only panels;
- someone has to write the names by hand;
- it knows nothing about what a panel contains;
- it cannot resolve "this" or "that".

## The self map

The self map is a directory of everything TeaIDE can name. It is built from what is interpreted, not written by hand. Each entry has these fields:

| Field | Where it comes from |
| --- | --- |
| `ref` | A typed reference with a URI form (`docs/os.md` §7.1). |
| `kind` | One of: view, widget, layout, layer, pack, session, agent, person, file, diff, comment, thread, terminal, integration, setting, command, evidence card, budget. |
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

1. **Widen the catalogue to every kind**, with names derived automatically (module name, doc comment, title, labels). Agents, sessions, files, diffs, comments, layouts, integrations, settings and commands become summonable without a model.
2. **Refs and presentations** (`docs/os.md` §7.1–7.2). Anything a view marks as an object becomes addressable, draggable and shareable.
3. **Pointing words and the content match** (`about`), from focus, selection, conversation and presence.
4. **The model fallback** with a slice of the map, and one question when a name is ambiguous.
5. **The map as the `ui` server's directory** in the kernel, narrowed per process.

Tests: one property that every entry's derived names resolve back to that entry, and one that a pointing word resolves to the current focus or to the last thing named. One e2e journey: "open the review room", "show Mira's comment", "put this on the left".
