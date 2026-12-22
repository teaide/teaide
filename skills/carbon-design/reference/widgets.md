# The Widget library by purpose

The `Widget` library module is the catalog; every constructor draws a Carbon component or pattern. A widget is a
`Live.program` whose view returns `Widget msg`; data comes from `Bus` sources and integration modules (`Jira`,
`Git`, `Tests`…), and actions are `Action` values or the widget's own messages. Reach for a pattern first; drop to a
component only when no pattern fits.

## Whole views

| You need | Constructor | Notes |
| --- | --- | --- |
| A document page | `page { title, subtitle, actions, body }` | title, a body-01 subtitle, actions at the right (one primary) |
| A full-height view of its own | `screen title body` | a screen opens as a tab; its body fills it |
| List on the left, the chosen item on the right | `masterDetail master detail` | collapses to one column in a dock |
| Panes the person resizes | `split key axis panes`, `splitOn` | the shell keeps the sizes; hairlines between panes |
| A strip of KPIs | `dashboard [ metric …, stat … ]` | use only for 2–5 figures that belong together |
| A form | `form fields submitLabel onSubmit` | fields in one column; one submit |
| A feed or history | `feed entries`, `timeline moments`, `timelineWith` | newest first; times relative |
| A board of columns | `kanban lanes` | one lane per status |
| A conversation | `conversation posts` | an agent's or a thread's messages |
| A canvas of placed cards | `canvas nodes edges` | only when position means something |

## Containers

`panel title children` (a titled section; sections are 24 px apart), `column`, `line` (a wrapping row), `grid [ (span,
body) ]` (spans in sixteenths; avoid spans that only work wide), `columns`, `card title body footer` (a widget's card on
a page, not inside panes), `tile`, `clickableTile`, `tabs`, `tabsWith`, `tabsOn`, `tabNav`, `accordion…`,
`switcher…` (prefer line tabs or icon toggles in panes), `details summary body`, `sticky support text`.

## Rows, lists and tables

| You need | Constructor |
| --- | --- |
| The dense IDE row: icon, title, a second line, a fact at the right | `row { icon, title, detail, meta, pick, run }` |
| A list whose order changes | `keyed [ (key, widget) ]` |
| A table | `table columns rows`; `keyedTable columns [ (key, cells) ]` when rows move |
| Read-only rows of facts | `structuredList`, `keyValue [ (name, value) ]`, `keyValueWith` |
| Checks with a state each | `statusList checks` |
| A tree | `tree label branches onSelect`, `branch`, `folder`, `file`, `iconBranch`, `changed` (source-control letters) |
| The project's files | `fileTree { … }` |
| Search results | `excerpt`, `replacedExcerpt`, `findInFiles`, `searchable placeholder onQuery items` |
| Paging | `pagination { page, size, total } onPage` (tables and lists page long before they scroll far) |

## Text and figures

`heading` (a section heading), `text`, `muted` (secondary), `toned tone text`, `label`, `code` (inline mono),
`markdown`, `link`, `externalLink`, `copy`, `tooltip`, `avatar`, `tag color text` (categories only), `labelTag`,
`stat name value`, `tonedStat`, `metric name number`, `tonedMetric tone name number unit`, `gauge`, `progress label
done total`, `steps`, `chart kind title points`, `chartWith … marks` (`@carbon/charts`, sized to its pane).

## State

| State | Constructor |
| --- | --- |
| A first load | `skeleton lines` |
| An action in progress, done, failed | `loading Active "Saving"`, `loading Finished "Saved"`, `loading Errored "Not saved"` |
| Something running, queued, done, failed, waiting | `status state note` (icon plus word), or the status icons in a `row` |
| Nothing to show | `emptyState NoData title text [ action ]` (`NotFound`, `Unexpected`, `Unauthorized`, `NoNotifications`, `NoTags`) |
| An error in place | `notification Error title text`, `callout Error label [ … ]` |
| Something that needs the person | `callout Warning label [ … ]`, or `ruling` (decisions only the shell draws) |

## Actions

`button label msg` (the one primary of a view), `tonedButton tone label msg`, `iconButton icon label action` (ghost,
icon-only, tooltip), `act action label` (a ghost text action), `paneBar [ iconButton … ]` (the pane's header actions;
the shell puts them in the pane's 32 px bar, with the pane's title), `toolbar items` (Carbon's table toolbar: a
`select`, `dropdown`, `comboBox` or `multiSelect` in it is drawn inline, label on its left; a `search`, buttons, icon
buttons and menus sit in it; any other field stands above it, so put text fields in a `form` or a `column`), `menu`,
`menuOf`, `menuButton`, `dialog`,
`dangerDialog` (destructive, Carbon's danger button), `breadcrumb`.

`keys [ ( "ArrowLeft", Move Left ), … ] body`: what is played with the keyboard (a game, a board) takes its keys while
the person's focus is in it. A game binds its controls here and every press changes the model: the maker drives the
widget the way the ask says (arrow keys for 2048, Snake, Tetris) and a game that does not respond is a must-fix.

A project's command-line tool is a typed call of the `Commands` module, not a shell string. Draw its run with
`loading Active "Generating"` while it runs, the exit code as a `tag`, and stdout and stderr in `code`. The consent
card says the command in words: the widget draws nothing for it (project-widgets, "Running a project command").

`every ms msg body` and `onFrame msg body`: a widget's clock. `msg` comes every `ms` milliseconds, or on each frame the
screen draws, never faster than every 33 ms and only while the widget is on screen. Widgets have no `Time`,
`Browser.Events`, `Process` or `Random`: an animation steps its model on each frame, a clock counts its ticks.

## Inputs

`field`, `textInput`, `textArea`, `search`, `select`, `dropdown`, `comboBox`, `multiSelect`, `radio`, `checkbox`,
`toggle`, `controlledToggle`, `number`, `slider`, `date`. Labels always visible; errors next to the field.
A press is read in the view the person pressed on, which may predate their last keystroke: keep a field's text in
the model and read it there in `update`, never bake it into a button's message (`onPress = Send`, not
`onPress = Send model.text`).

## Native surfaces

`editor`, `editableEditor`, `diff`, `codeDiff`, `reviewDiff`, `terminal`, `terminalNew`, `preview { url, title }`,
`embed name` (another widget, drawn as a card in a grid). They fill their box and scroll themselves.

## Live tiles

```elm
Widget.liveTile
    { badge = if failed > 0 then Just failed else Nothing
    , faces =
        [ ( Widget.Small, [ figure ] )
        , ( Widget.Medium, [ figure, lastRun ] )
        , ( Widget.Wide, figure :: failures 2 )
        , ( Widget.Large, [ Widget.column (figure :: failures 5) ] )
        ]
    }
    body
```

Each face lists frames the tile flips through. Small says one number with its word; Medium adds one line; Wide two or
three frames; Large a short list. The body is what opens when the tile is pressed and what draws everywhere else.

## Density and docks

The compositor sets density (`Widget.Density`): in a pack, tables and trees draw `xs` rows and empty states drop
their illustration. Container queries reflow a widget made for a page into a 17 rem dock. Design for both: first
fact first, short labels, no fixed heights, no wide-only grids.

## Carbon has a component for it

Never draw with characters or plain text what a constructor draws. The self-review measures these and flags them as
`hand_made`; the critic asks the same of anything else drawn by hand.

| Drawn by hand | The component |
| --- | --- |
| A table of pipes, or of text aligned with spaces | `table` / `keyedTable` |
| A board or a box of `+--+`, `┌─┐` or `#` | `grid` of `tile`s, or a `table` |
| A bar of `███░░░` | `progress`, `gauge`, or a `chart` |
| `[x]` and `[ ]` | `checkbox`, or a status icon with its word |
| ✅ ❌ ⚠️ 🟢 for a state | `status`, a status icon in a `row`, or `tag` with a word |
| A tab bar of links | `tabs`, `tabsOn`, `tabNav` |
| A button made of text or a link | `button` (the one primary), `iconButton`, `act` |
| A heading made of bold text | `panel` title, `heading`, `page` |
| A separator of `----` | nothing: regions touch, divided by the shell's hairlines |

## Patterns, annotated

`skills/project-widgets/reference/patterns.md` has each of these as working Elm with the reasons beside it:

- **A table with a toolbar**: `toolbar [ search, select, the count ]` over a `keyedTable` of 2–4 columns, the
  identifier first; `emptyState NotFound` with "Clear the filter" when the filter finds nothing; `pagination` past 50
  rows.
- **Every state of a source**: one function over the four `Feed` states; `skeleton n` shaped like the content;
  `callout Error` with what happened, what to do, and the raw detail under `details`; empty as one line and one
  action; partial data said in one muted line.
- **A code pane**: a `line` of facts (language tag, exit tag, duration, `copy`) over `editor path language text`;
  `codeDiff` for expected against actual.
- **A split view**: `split key Across [ pane, pane ]` with keys and least widths; the run as the pane's `paneBar`
  action or the one primary button.
- **A live tile face**: `liveTile { badge, faces }` around the body: Small one figure and its word, Medium one more
  line, the badge only for what waits for the person.
