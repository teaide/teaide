---
name: project-widgets
description: "Recipes for widgets about the person's own project: typed integration answers as a Feed, every state of a source, Carbon tables with toolbars, trees, code panes and diffs, split views, opening a file at a line, running a project command through the terminal integration, and a live tile face. The widget maker reads it before writing a widget."
globs:
  - "widgets/**/*.elm"
  - ".teaide/workspace/widgets/**/*.elm"
---

# Project widgets

A project widget shows something of the person's repository: its files, its tests, its build output, its changes. It
reads the project only through the integrations (Workspace, Git, Terminal, Tests, Lsp), never by guessing, and it
looks like a part of the IDE: a pane of Carbon components, dense, calm, with the one fact the person came for first.

## Taste, in eight rules

1. **The first fact first.** Decide what the person checks in five seconds (3 tests fail; 12 files changed; exit 1) and put
   it in the first line, in words and a number. Everything else is detail under it.
2. **Carbon before anything drawn by hand.** Every control is a standard one: `Widget.table` for rows, `Widget.tag` or
   `Widget.status` for a state, `Widget.checkbox`, `Widget.progress`, `Widget.tabs`, `Widget.search`. Never a table of
   pipes, a board of characters, a checkbox of brackets, emoji for status or a button made of text: the self-review
   flags them as `hand_made`. A picture of a tool is not the tool.
3. **Real data only.** Show what the integrations answered, with units; never invent figures, names or examples, and
   never fill a view with placeholder rows.
4. **Every state is designed,** each with its copy: loading (a skeleton shaped like the content), empty (what is
   missing, in one line, and one action), error (what happened, what to do, the detail folded away), partial, and the
   long string (a 120-character path, a 6-digit count). No dead end: every state offers the next step.
5. **Status is an icon or a tag with a word,** never colour alone. Green, red and yellow mean pass, fail and needs you;
   everything else is gray. At most one accent per view: the one primary button.
6. **Few columns, identifier first.** Tables and rows keep 2–4 columns that read in a 17 rem dock; the rest goes to
   the detail. Counts and paths in mono (`Widget.code` cells line up). Long lists page or filter before they scroll far.
7. **Words of a tool.** Sentence case; buttons a verb and an object ("Run all tests", "Accept new output"); an
   ellipsis on what opens more ("Rename…") and on loading ("Running…"); no exclamation marks, no "Click here", no
   filler words (seamless, powerful, robust). Times short and relative.
8. **Calm motion.** Nothing animates but a running thing's inline loading; never animate what a key or a click does a
   hundred times a day.

## Typed answers, every state

Each integration module declares a record type for the answers it knows (`Workspace.DirectoryTree`,
`Terminal.RunCommand`, `Git.GitChanges`) and two typed calls per tool: `nameLive arguments ToMsg` (a `Sub`, for a
tool that only reads; the answer arrives again whenever it changes) and `nameOnce arguments ToMsg` (a `Cmd`). Both
hand your `update` a `Feed T`. Keep the Feed in the model and draw all four of its states:

```elm
type Msg
    = Listed (Feed Workspace.DirectoryTree)

subscriptions _ =
    Workspace.directoryTreeLive (Encode.object []) Listed

files feed =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 4

        Feed.Refused error ->
            Widget.notification Widget.Error "Workspace refused" (Feed.reason error)

        Feed.Garbled report ->
            Widget.notification Widget.Error "The answer did not fit" report

        Feed.Ready tree ->
            case List.filter (\entry -> String.endsWith model.suffix entry.path) tree.entries of
                [] ->
                    Widget.emptyState Widget.NoData "No matching files" ("Nothing in the project ends in " ++ model.suffix ++ ".") []

                found ->
                    Widget.keyedTable [ "File", "Folder" ] (List.map (\entry -> ( entry.path, [ Widget.text entry.name, Widget.muted entry.path ] )) found)
```

Never write `Decode.field` for a typed answer: the record type is the contract, and a wrong guess about its shape is
what the core's trial catches and sends back. A tool with no answer type (most vendors' MCP servers, Grafana's among
them) hands you a `Decode.Value`: see "A figure from an untyped answer" in `reference/patterns.md`. An empty state says what is missing in one line and,
when it helps, one action; it is not an error.

## Running a project command

A command-line tool the project declares in `.teaide/commands.json` is a typed call of the `Commands` module
(docs/decisions.md, D112): a command named `<tool>.<verb>` is `Commands.<tool><Verb>Once`. Its arguments are the
declared choices and words, its input goes to the program on stdin, and the core runs it sealed, in a copy of the
project with no network: a command declared `reads` keeps nothing it wrote, one declared `changes` hands its writes to
the person as a diff. The answer is `{ stdout, stderr, exitCode, durationMs, timedOut }`. Run it when the person
presses something, never in `init`: the first run asks the person in words (the widget, the command's title, its
choices and its reach), and "Always for this widget" binds to the command's declared shape.

```elm
Run ->
    ( { model | run = Feed.Waiting }
    , Commands.<tool><Verb>Once
        (Encode.object [ ( "<choice>", Encode.string model.choice ), ( "<input>", Encode.string model.input ) ])
        Ran
    )
```

```json
{ "commands": { "<tool>.<verb>": {
    "title": "<tool> <verb>", "program": "<path of the program, from the project's root>",
    "arguments": ["<flag>", "{<choice>}", "-"],
    "parameters": { "<choice>": { "choice": ["<one>", "<another>"] },
                    "<input>": { "input": "<what the person types>" } },
    "reach": "reads" } } }
```

When the tool you need is not declared, propose the declaration instead of building a shell script: look at the
project first, then answer the typed proposal your brief describes. The person sees it in words and TeaIDE writes it
on their yes; you never write `.teaide/commands.json` yourself. Only for a
one-off read no command fits, fall back to `Terminal.runCommandOnce` with one plain command (`/bin/sh -c` in a sealed
copy of the project; stdout and stderr together in `output`); a script of here-documents, temp files and redirects
shows the person "it runs a program TeaIDE does not know only reads" and never gets "Always". Show a run as it
stands: `Widget.loading Widget.Active "Running…"` while it runs, the exit code as a tag
(`Widget.tag Widget.Green "exit 0"` or `Widget.Red`), and the output in `Widget.code`.

Sound is the `Audio` module, never Terminal, `sox`, `ffmpeg` or any command-line recorder. `Audio.record` puts the
system's sheet in front of the person (it names the widget, lets them pick a microphone, and asks again for each
recording); while it records the system shows Recording and Stop recording. Clips stay in the widget's own folder.

```elm
subscriptions _ =
    Sub.batch [ Audio.recorder GotRecorder, Audio.clips GotClips ]

-- update: Record -> ( model, Live.attempt Asked Audio.record ); Stop -> ( model, Live.attempt Stopped Audio.stop )
-- view: case model.recorder of Audio.Recording took -> Widget.tag Widget.Red ("Recording " ++ Audio.clock took) ...
--       List.map Audio.player model.clips
```

## Parts that read like an IDE

- **Tables**: `Widget.keyedTable [ "Name", "Kind", "Line" ] rows`, the identifying column first, few columns, short
  cells; a `Widget.toolbar` above it with a search, a filter and the count; `Widget.table` only for rows that never move.
- **Trees**: `Widget.tree "Files" [ Widget.folder "test" "test" [ Widget.file "test/a.txt" "a.txt" ] ] Picked`.
- **Code**: `Widget.code text` for output, signatures and generated code; `Widget.editableEditor path language text Edited Saved`
  for text the person edits (⌘S calls `Saved`); `Widget.codeDiff path "xml" expected actual` for expected against actual.
- **Open a file at a line**: `Widget.act (Action.Open (Action.Line "test/a.txt" 3)) "test/a.txt:3"` with
  `import Action exposing (Action(..), Ref(..))`; the shell opens it at once.
- **Status**: a tag with a word (`Widget.tag Widget.Green "pass"`, `Widget.tag Widget.Red "fail"`), never colour alone.
- **Choices**: `Widget.select "Format" [ "one", "another" ] model.format PickedFormat`; in a `Widget.toolbar`
  it is drawn inline (label on its left, as wide as its value), in a `Widget.column` or a `Widget.form` it takes its
  width from the grid, and fields in a `Widget.line` are grid columns that stack in a dock. Never set widths: the
  shell lays fields on Carbon's grid.
- **Split**: `Widget.split "tester" Widget.Across [ { key = "input", extent = Widget.Share 1, least = 240, most = Nothing, body = left }, ... ]`
  puts the input left of its result in a tab; in a dock it stacks.
- **Pane actions**: `Widget.paneBar [ Widget.iconButton Widget.RefreshIcon "Run again" (Action.Tell Run) ]`.

## Errors with line numbers

A tool that prints `file:line: message` or `Error: line N: message` gets one row per error: the line as a link that
opens it (`Action.Line path n`), the message in the second column. Count them in the panel's title ("2 errors"), and
keep the rest of the output under `Widget.details "Output" (Widget.code output)`.

## A live tile face, always

Wrap the body in `Widget.liveTile` so the widget is a live tile on the Live tiles start screen: `Small` says the first
fact (a number and its word), `Medium` adds one line, the badge only when something waits for the person
(failures, conflicts). A face says something real, never a decorative icon. `reference/patterns.md` has the whole
recipe beside the tables with toolbars, every state, code panes and split views.
