# The TeaIDE design guideline

TeaIDE is built only from IBM Carbon v11 in the g100 theme: the web components (`@carbon/web-components`), Carbon CSS-class markup from `@carbon/styles`, `@carbon/icons`, `@carbon/charts` and the Carbon Labs empty state. This page is the one rulebook for every screen of the shell and every widget, whoever writes it: a person, an agent or the model. Widgets are data (`core/widgets/lib/Widget.elm`); the shell draws them (`shell/src/Widget.elm`), so a widget gets these rules without knowing them.

When a screen looks wrong, check it against this page. `test/e2e/layout.mjs` checks the measurable rules on every screen and state at four viewports; before and after screenshots of past passes are in [`design/`](design/).

## 1. Principles

1. **Carbon first, nothing invented.** Every screen is a composition of documented Carbon components and patterns (section 5). When a need has no Carbon answer, follow the closest documented Carbon pattern and write the decision down in `decisions.md`.
2. **One scroll owner per region.** The header and the side nav never scroll with the page; the place under them is the one scroller; a surface that scrolls itself (editor, terminal, canvas) fills its box instead of being scrolled by a parent (section 2).
3. **One left edge.** Titles, type and the edges of containers start on one line, 16 px in from the place; text inside a container starts 16 px further in (section 3).
4. **Tokens only.** Every margin, padding and gap is a Carbon spacing token, every colour a Carbon colour token, every text style a Carbon type token (section 4).
5. **Nothing overflows sideways.** Rows wrap, cells shrink, long words break; wide tables and step indicators scroll sideways inside their own box. The page never scrolls sideways.
6. **Status is never colour alone**: always an icon and a word.
7. **Productive density**: compact type, `sm` controls in dense places, `md` for page actions and forms.

## 2. Layout and scroll model

Guidance: [UI shell header](https://carbondesignsystem.com/components/UI-shell-header/usage/), [UI shell left panel](https://carbondesignsystem.com/components/UI-shell-left-panel/usage/), [overflow content](https://carbondesignsystem.com/patterns/overflow-content/)

| Region | Box | Scrolls |
| --- | --- | --- |
| Header (`cds-header`) | fixed, 48 px high, full width | never |
| Side nav (`cds-side-nav`) | fixed, 256 px wide at ≥ 1056 px; below that an overlay opened by `cds-header-menu-button`, closed again by picking a screen or by narrowing the window | its own list, if it is longer than the window |
| Place (`.place`: Agents, Widgets, Code, a screen) | fixed under the header, beside the side nav | vertically, the page body; never sideways |
| Modal (`cds-modal`) | Carbon's sizes: `sm` confirmations, `md` forms and cards, `lg` review and results | the modal body; a list that is the modal's content (the palette's results) scrolls instead |
| Canvas node | the size the layout or the widget gives it | vertically inside the node; the canvas pans everywhere else |
| Toasts (`#notices`) | fixed, top right, under the header | never |

- `html` and `body` never scroll (`overflow: hidden`). The place is `overflow: hidden auto` with `overscroll-behavior: contain`, so a wheel at its end does not move anything behind it.
- **Two kinds of page.** A *document page* (a page header, then a body on the grid) is as tall as its content and the place scrolls it. A *workspace page* ends in a surface that fills the rest of the place: the Agents board, the Code screen, and any screen whose body is a canvas or ends in a terminal, a preview or an editor (`.w-page-canvas`, `.w-page-fill`). The place does not scroll; the surface pans or scrolls itself. A workspace surface is at least 24 rem high; below that the place scrolls the page instead of crushing it.
- **Embedded surfaces have a fixed block size and scroll themselves**: an editor (15 rem in a card, the whole group in Code), a diff (up to 22.5 rem in a card; in a modal it flows, so the modal body is its one scroller), a terminal and a preview (24 rem in a card), a canvas (30 rem in a card), a multi-line code snippet. They are regions of their own: the page around them scrolls, and the wheel goes to the innermost surface that can still move, as browsers do.
- **A card's body is bounded** (`.w-card-scroll`, 40 rem): a widget card on the Widgets page and every `Widget.card`, including a widget embedded in a screen's grid. Past that the body scrolls by itself, a region like an embedded surface, so one long widget never makes a page many screens tall. Tables and lists page long before they get there (section 6), so the bound is a safety net, not the way a widget shows a lot of data. Dropdowns, combo boxes and multi-selects open with Carbon's `autoalign` (fixed, Floating UI), so a menu is not cut by the card.
- **Canvases** (X6): dragging the background or the wheel pans; ⌘/Ctrl + wheel zooms. Over a node whose content can still scroll in the wheel's direction, the wheel scrolls the node (`elements/js/canvas.js`); at its end the canvas pans again. Nodes never scroll sideways.
- **Flex and grid children never grow past their track**: grid columns, subgrids, vertical stacks, tiles and notifications have `min-inline-size: 0`; flex panes of the Code screen have `min-inline-size: 0` and `min-block-size: 0`.
- **Breakpoints are Carbon's**: sm < 672 px, md 672–1055 px, lg ≥ 1056 px. The grid has 4, 8 and 16 columns; the side nav becomes an overlay below lg.

## 3. Grid, alignment and rhythm

Guidance: [2x grid](https://carbondesignsystem.com/elements/2x-grid/usage/), [spacing](https://carbondesignsystem.com/elements/spacing/overview/), [page header](https://web-components.carbondesignsystem.com/?path=/docs/components-page-header--overview)

- **Every page header and every body use the narrow 2x grid** (`cds--css-grid--narrow`, full width): 16 px margin, the gutter hung to one side. So the page title, its description, tiles, data tables, fields, tabs and bare type all start on one left edge, 16 px in from the place. Inside a container (tile, table cell, field, tab, list item) the text starts 16 px further in.
- **Page header** (`Widget.pageHeader`): the title, a body-01 description in `text-secondary`, status tags 16 px under it, page actions at the right (primary for the main action, `danger-tertiary` for destructive ones, ghost for the rest). A screen without its own `Widget.page` gets a header from its title.
- **The body** starts 16 px under the page header and ends with 48 px of space. Tiles are 16 px apart, in rows and in columns.
- **`Widget.grid` is a `cds--subgrid--narrow`**: 16 columns at lg, 8 at md, 4 at sm, so spans count in sixteenths wherever it is nested. At md a span of 6 or more becomes 8 (full width) and a smaller one 4; at sm every span is full width. A grid nested in a card or a canvas node follows its own width, not the window's: md's mapping below 50 rem (the narrowest page at lg, 66 rem less the side nav), sm's below 24 rem, so a span of 3 in a card never shrinks to a 130 px sliver.
- **A card keeps the height of its content**: a grid row is as tall as its tallest card, and the others end where their content ends instead of stretching into an empty block. Only a row made of plain tiles (KPI tiles, `Widget.dashboard`) shares its height, since its tiles hold the same kind of content. Compose rows of cards that are alike in size (section 6, dashboards).
- **A widget embedded in a grid cell is a card**: `Widget.grid [ ( 8, Widget.embed "Hotspots" ) ]` draws the widget in a tile titled with its panel's label, so a screen is composed from widgets without wrapping each one.
- **Stacks** are Carbon's (`cds--stack-vertical`, `cds--stack-horizontal`, `cds--stack-scale-*`):
  - items inside one group: 8 px (`scale-3`); a label and its value: 2 px (`scale-1`);
  - sections (a column whose children are panels, `Widget.panel`): 24 px (`scale-6`);
  - a card's title, body and footer, and the parts of a modal: 16 px (`scale-5`);
  - a horizontal stack wraps onto the next line instead of overflowing; a row of form fields shares the width.
- **A card has one title.** When a widget's root is a panel, the Widgets page uses the panel's label as the card's title instead of repeating it.

## 4. Tokens

### Spacing
Only these values, as `--cds-spacing-*` tokens (or Carbon components' own internals):

| Token | px | Used for |
| --- | --- | --- |
| `spacing-01` | 2 | a label and its value |
| `spacing-02` | 4 | icon to text, buttons in a toolbar |
| `spacing-03` | 8 | items in a group, toasts, the terminal's panes |
| `spacing-04` | 12 | inside dense rows |
| `spacing-05` | 16 | the grid margin, tile padding, between tiles, page body top, the place's surfaces |
| `spacing-06` | 24 | between sections |
| `spacing-07` | 32 | between groups of sections |
| `spacing-09` | 48 | the header's height, the end of a page |
| `spacing-08`, `10`–`13` | 40, 64, 80, 96, 160 | allowed, rarely needed |

Borders are 1 px, focus outlines 2 px, change bars 3 px; they are not spacing. `layout.mjs` fails on any margin, padding or gap that `shell.css` or an inline style sets off this scale.

### Type
Productive type throughout (`cds--type-*` classes):

| Role | Token |
| --- | --- |
| Page titles | the page header's own (`heading-04`) |
| Card and widget titles | `heading-compact-02` |
| Section labels, node titles | `heading-compact-01` |
| Body text | `body-compact-01` (`body-01` for descriptions) |
| Metadata | `label-01` |
| Keyboard hints | `helper-text-01` |
| Paths and code | `code-01`, `code-02` |

### Colour and layers
Guidance: [color usage](https://carbondesignsystem.com/elements/color/usage/)

- Layers step up on the g100 background: `$background` (#161616) → `$layer-01` tiles (#262626) → `$layer-02` controls. Every tile and card wraps its content in `cds--layer-two`, so inputs inside a tile use field-02.
- Colour comes only from tokens, never hex. Text tones map to `text-secondary`, `link-primary` and the `support-*` tokens; a preview frame sits on `background-inverse`, the light surface a web page expects.
- Status colours mean status only (the author's mapping): blue running, gray queued, green done, magenta waiting for you, red failed.

### Icons
16 px in content, 20 px in the header, only from `@carbon/icons` through `x-icon`; a name ending in `/20` selects the 20 px glyph.

## 5. Which Carbon pattern each screen uses

| Screen or widget | Carbon pattern | Guidance |
| --- | --- | --- |
| Shell | UI shell: header, side nav, header global actions with badges | [header](https://carbondesignsystem.com/components/UI-shell-header/usage/), [left panel](https://carbondesignsystem.com/components/UI-shell-left-panel/usage/), [global header](https://carbondesignsystem.com/patterns/global-header/) |
| Every place | page header over a body on the 2x grid | [2x grid](https://carbondesignsystem.com/elements/2x-grid/usage/) |
| Agents | page header with status tags and "Review N" as the primary action; a canvas of tiles; empty state | [tile](https://carbondesignsystem.com/components/tile/usage/), [empty states](https://carbondesignsystem.com/patterns/empty-states-pattern/) |
| Review queue: diff, question, consent, conflict | modal (`lg` for a diff, `md` otherwise) with label, heading, body and a footer of paired buttons | [modal](https://carbondesignsystem.com/components/modal/usage/) |
| Widgets | dashboard: a grid of tiles, half width at lg | [dashboards](https://carbondesignsystem.com/data-visualization/dashboards/) |
| Health, Metrics, Deploys, Incident, Cloud, Payments, Flags | dashboard: a row of KPI tiles (`cds-big-number`), then cards with data tables and charts | [dashboards](https://carbondesignsystem.com/data-visualization/dashboards/), [data table](https://carbondesignsystem.com/components/data-table/usage/) |
| Code | page header; dismissable line tabs; breadcrumb; a side pane behind a content switcher | [tabs](https://carbondesignsystem.com/components/tabs/usage/), [breadcrumb](https://carbondesignsystem.com/components/breadcrumb/usage/), [content switcher](https://carbondesignsystem.com/components/content-switcher/usage/), [tree view](https://carbondesignsystem.com/components/tree-view/usage/) |
| Search | search, checkboxes and text inputs as a form; results as a condensed structured list | [search](https://carbondesignsystem.com/components/search/usage/), [structured list](https://carbondesignsystem.com/components/structured-list/usage/), [form](https://carbondesignsystem.com/patterns/forms-pattern/) |
| Explorer | tree view with ghost actions and an overflow menu; danger modal for Delete | [tree view](https://carbondesignsystem.com/components/tree-view/usage/), [overflow menu](https://carbondesignsystem.com/components/overflow-menu/usage/), [modal](https://carbondesignsystem.com/components/modal/usage/) |
| Timeline, Source control, Changes | structured list over a diff | [structured list](https://carbondesignsystem.com/components/structured-list/usage/) |
| Run and Debug, Tests | sections of a form and lists, empty states | [form](https://carbondesignsystem.com/patterns/forms-pattern/), [contained list](https://carbondesignsystem.com/components/contained-list/usage/) |
| Step 2 screens (Overview, HTTP, Quality, Codebase) | dashboards: a KPI strip, large tiles, compact paged tables, each widget embedded as a card | [dashboards](https://carbondesignsystem.com/data-visualization/dashboards/), [data table](https://carbondesignsystem.com/components/data-table/usage/) |
| Step 2 widgets (Build, TestRunner, Packages, Routes, Requests, Todos, Hotspots, Types, Toolchain, Status, NextSteps, RouteTests, Modules, Licences, Churn, TypeUsage, LspLatency, Playground) | panels of KPI tiles, data tables, charts (donut, heat map, lollipop, line) and status tags; Libraries a canvas of tiles; Playground a form over the response | [data table](https://carbondesignsystem.com/components/data-table/usage/), [form](https://carbondesignsystem.com/patterns/forms-pattern/), [tile](https://carbondesignsystem.com/components/tile/usage/), [charts](https://carbondesignsystem.com/data-visualization/chart-types/) |
| Terminal | contained tabs with a toolbar of ghost icon buttons; fills the page | [tabs](https://carbondesignsystem.com/components/tabs/usage/), [button](https://carbondesignsystem.com/components/button/usage/) |
| Preview, Dev server | a toolbar (ghost icon buttons and a text input) over the page frame; fills the page | [button](https://carbondesignsystem.com/components/button/usage/), [text input](https://carbondesignsystem.com/components/text-input/usage/) |
| Home and screen canvases | a canvas of tiles | [tile](https://carbondesignsystem.com/components/tile/usage/) |
| Command palette | modal with a search and a list-box menu; a tool's form; its result in an `lg` modal | [modal](https://carbondesignsystem.com/components/modal/usage/), [dropdown/list box](https://carbondesignsystem.com/components/dropdown/usage/), [form](https://carbondesignsystem.com/patterns/forms-pattern/) |
| Core problems and infos | toast notifications | [notifications](https://carbondesignsystem.com/components/notification/usage/) |
| Phones and tablets (the Mobile arrangement) | UI shell on small screens: header with the menu button and global actions, side nav as an overlay; pages with a page header, contained lists, full-width `lg` buttons and an action bar like a modal's footer | [UI shell header](https://carbondesignsystem.com/components/UI-shell-header/usage/), [contained list](https://carbondesignsystem.com/components/contained-list/usage/), [button](https://carbondesignsystem.com/components/button/usage/) |
| Pairing a device (owner) and the pairing page (device) | `md` modal with the QR code, the code in `heading-04` mono and the link as a single code snippet; a tile with a form | [modal](https://carbondesignsystem.com/components/modal/usage/), [form](https://carbondesignsystem.com/patterns/forms-pattern/) |
| Ask threads: the thread and its history | `lg` modal for a thread; the history as a header panel with a search, a content switcher and a contained list with overflow menus; `sm` modals to rename, danger modal to delete | [modal](https://carbondesignsystem.com/components/modal/usage/), [UI shell header panel](https://carbondesignsystem.com/components/UI-shell-header/usage/), [search](https://carbondesignsystem.com/components/search/usage/), [contained list](https://carbondesignsystem.com/components/contained-list/usage/), [overflow menu](https://carbondesignsystem.com/components/overflow-menu/usage/) |
| Building, loading, failed widgets | skeletons, inline notifications | [loading](https://carbondesignsystem.com/patterns/loading-pattern/), [notifications](https://carbondesignsystem.com/components/notification/usage/) |

## 6. Components and screens

### UI shell
- [x] **Screens live in a persistent `cds-side-nav`**, not in the header nav: Carbon recommends the left panel above five items. Items carry no icons (widget screens have none). The built-in places (Agents, Widgets, Code) are separated from the screens by `cds-side-nav-divider`.
- [x] **Header layout.** Name, then the command bar (`cds-search`, size lg so it matches the 48 px header; it shrinks before anything else does), then the utility icons pushed to the right.
- [x] **Utility icons are 20 px `cds-header-global-action`s with tooltips**, from the left: find a file or a command; problems in open files (badge of errors and warnings); agents (badge for running agents); tokens; connection (`warning--alt` when the core is lost); notifications (`notification`, badge of unread); the review queue (`task`, badge), rightmost. Badge indicators appear only on header icons.
- [x] **The notification panel is a `cds-header-panel`** (24 rem, scrolls itself): heading-compact-02 "Notifications", a tertiary `sm` "Turn on OS notifications" while the browser has not decided (the permission is asked only here, never on load), recent events as a `sm` contained list with a blue `sm` "New" tag, then "Notify me when" checkboxes per kind. The header action is `active` while it is open.
- [x] **The command line's composer** drops under the command bar on `layer-01` while there is a draft or context (16 px padding, 1 px `border-subtle-01`): a `sm` content switcher Goal | Ask with helper text, the context as `sm` gray dismissible tags, and the @-mention list as the combo box's list-box menu laid in the panel (the highlighted item follows ↑/↓, each item an outline kind tag and its label). It never scrolls; the menu scrolls itself up to 18 rem.

### Status, tags and icons
Guidance: [status indicators](https://carbondesignsystem.com/patterns/status-indicator-pattern/), [tag](https://carbondesignsystem.com/components/tag/usage/), [icons](https://carbondesignsystem.com/elements/icons/library/)

- [x] **A status tag carries a 16 px Carbon icon in `cds--tag__custom-icon` plus a word:** Running `in-progress`, Queued `pending--filled`, Done `checkmark--filled`, Needs you `warning--alt--filled`, Failed `error--filled`. `Widget.statusTag` renders them; `statusList` uses `cds-icon-indicator`.
- [x] **Tags are `sm`** and spaced 8 px apart; a row of tags wraps. Integration names on widget cards are outline tags (categories, not status).

### Data tables and overflow
Guidance: [data table](https://carbondesignsystem.com/components/data-table/usage/), [overflow content](https://carbondesignsystem.com/patterns/overflow-content/)

- [x] **Long tables and lists page**: a data table, a structured list, a contained list or an accordion with more than 10 rows shows 10 and a `sm` Carbon pagination (10, 20 or 50 per page) right under it, matching the row height ("the pagination component is always placed at the bottom of the data table"). The shell does it (`x-paged` keeps the page while the widget's data changes), so no widget asks for it and none renders a thousand rows.
- [x] **Columns size by what they hold**: a column whose every cell is a single word (a name, a path, a tag, a number, a status, a button) keeps one line at its content's width; a column with any phrase wraps and shares the rest of the table's width, so prose gets the room. A single word over 20 characters (a path) is cut at its start with Carbon's front-line truncation and the whole text as its tooltip (`cds--text-truncate--front` plus `title`), at most a fifth of the table's width. Inside a phrase, a token over 20 characters (an id, a metric name, a URL, a migration name) may break anywhere (`overflow-wrap: anywhere` on that token only), so it never holds its column wider than the phrase's ordinary words; the other words still break only between words. Column titles wrap, as Carbon's column titles do.
- [x] **A half-width card holds three or four columns.** At 1280 px its table is 28 rem wide and Carbon's cells take 2 rem of padding each, so five columns leave under 4 rem apiece. When a row has more facts, stack the secondary ones under the main one in a column (`Widget.column [ Widget.text title, Widget.muted (service ++ " · " ++ created) ]`) instead of adding columns: a log line's service and host under its message, an alarm's metric under its name, a page's date under its title.
- [x] **A data grid** (six columns or more: a database table, every field of a record) keeps its columns and scrolls sideways inside its card, as Carbon's data table does; a table of up to five columns fits its card.
- [x] **Data tables, structured lists and step indicators scroll sideways inside their tile** (`.w-table`) only when they still cannot fit; `layout.mjs` fails on any cell that ends past its card's edge, so this is a last resort, not a layout.
- [x] **Code:** short single-line code (32 characters or fewer) is an inline snippet that never wraps; longer single-line code is a `single` snippet that scrolls; multi-line code is a `multi` snippet.
- [x] **Row actions are `sm` ghost buttons**; destructive ones are `danger-ghost`. Several actions in a narrow cell wrap.

### Dashboards, cards and charts
Guidance: [dashboards](https://carbondesignsystem.com/data-visualization/dashboards/), [chart anatomy](https://carbondesignsystem.com/data-visualization/chart-anatomy/), [tile](https://carbondesignsystem.com/components/tile/usage/)

- [x] **`Widget.dashboard` puts each metric (`cds-big-number`) in a tile**, so a KPI row is a row of equal tiles. Cards and tiles pass through unchanged.
- [x] **A card is a Carbon tile** (`cds--tile`): title (`heading-compact-02`), body, then a footer in secondary text. It is as tall as its content (its body bounded at 40 rem) and never grows past its column; a widget that is a panel gives the card its title once (a panel label equal to the card's title is dropped).
- [x] **Compose a dashboard by purpose, most important first** (Carbon: "place the most important at the top of the page and follow the F-pattern"; "the most important data should … occupy the largest area"): a full-width strip of KPI tiles, then large tiles (charts, graphs) side by side, then compact tables. Put cards of similar height in one row. A step with many widgets gives each purpose a screen of its own (a widget whose root is `Widget.screen`, embedding the others) instead of one stack of equal cards.
- [x] **Charts are `@carbon/charts`** in the g100 theme, 16 rem high, with the toolbar and legend in the same place on every chart. A chart inside a hidden tab waits until it has a size before drawing (`elements/js/chart.js`).

### Empty, loading and error states
Guidance: [empty states](https://carbondesignsystem.com/patterns/empty-states-pattern/), [loading](https://carbondesignsystem.com/patterns/loading-pattern/), [notifications](https://carbondesignsystem.com/components/notification/usage/)

- [x] **Empty states** use `clabs-empty-state` on the page's left edge, with a short positive title and the next step in the body: the board with no goals ("Give the agents a goal"), Widgets with none, Code with no file, the finder with no match, the review queue when nothing waits. Page-level ones are `lg`, ones inside a card `sm`; a card with an empty state stays as short as it is (cards do not stretch to their row), and an empty table is an empty state, not a header over nothing.
- [x] **Loading uses skeletons, not text**: a widget that is building or waiting for its first data, the portal while the file opens. A widget card on the Widgets page mounts only when it comes within half a screen of the viewport (`x-lazy`: an `IntersectionObserver` on the place, one per scroller); until then it is its title, its integration tags and a Carbon skeleton placeholder of its last measured height (32 rem before it was ever drawn), so the page does not jump. Offscreen skeletons do not animate (`content-visibility: auto`). A mounted card stays mounted while the page is shown; leaving the page forgets which cards were mounted, and the next visit mounts the ones near the viewport again at their remembered heights. Its comments button comes with the widget.
- [x] **Widget errors are low-contrast inline notifications inside the widget's card**: "The widget did not build" plus the compiler report as a multi-line snippet; "The widget stopped" plus the typed reason.
- [x] **Core problems and infos are toasts** at the top right, newest first, 8 px apart, with a close button: info (8 s), warning for settled or outdated items (8 s), error for everything else (stays).

### Modals: review queue, command palette, file portal
Guidance: [modal](https://carbondesignsystem.com/components/modal/usage/), [list box](https://carbondesignsystem.com/components/dropdown/usage/)

- [x] **Each modal has the same parts:** a label for the context ("Review queue · 1 of 3", "Project files", "File"), the heading, then the body. Footer buttons pair secondary with primary. Keyboard shortcuts are listed in helper text at the end of the body, not inside button labels.
- [x] **Palette results** use Carbon's list-box menu markup laid in the modal: the highlighted item follows ↑/↓, each option is `role="option"`, and the list is the modal's one scroller. A tool carries an outline tag for its integration and a green `reads` or magenta `changes` tag; its form is Carbon inputs with the schema's description as helper text and `invalid-text` for a missing or malformed argument; the footer pairs Back with Run. Its result is drawn by Auto inside a large modal, a skeleton while it draws and `cds-inline-loading` while the tool runs.
- [x] **The consent card** is the queue's medium modal: who asks, a low-contrast warning inline notification ("It cannot be taken back."), the integration and tool as label-01 / body pairs, then the arguments drawn by Auto on `layer-02`. Three footer buttons: danger Deny, secondary "Always for this goal", primary Allow once.
- [x] **The selection prompt (⌘K)** is a `sm` modal: label "Selection", heading "Ask agents about the selection", the selection as a dismissible tag, one text input, helper text, footer secondary "Start a goal with the selection" and primary "Ask agents about the selection".
- [x] **The Ask modal is the thread** (`lg`): label "Ask · read-only", the thread's title as heading, a teal Shared or gray Private tag and `x-watchers` for who else has it open; then each turn: a question under its author's `sm` tag in their Carbon colour (an answer under a gray "Answer · model" tag), a `label-01` time, context tags, the steps its session took as body-compact lines, the answer drawn as Markdown with "Sources" as an unordered list of `sm` links that open Code at the line and a ghost `sm` "Fork from here"; a failure is a low-contrast error inline notification; `cds-inline-loading` while a session answers. Turns are 16 px apart with a 1 px `border-subtle-01` between them. A `md` text input "Follow up" (Enter sends) and a tertiary `sm` Send end the body. Footer: secondary Close, primary "Make it a goal" (disabled until something is answered), which puts the thread into the command line as a context tag.
- [x] **The Ask threads history is a header panel** (`#threads-panel`, 24 rem like Notifications), opened by the `recently-viewed` header action, the ghost "Threads" action in the Agents page header or the palette: heading-compact-02 "Threads", a `sm` search, a `sm` content switcher (Recent, Pinned, Shared, Archived), a `sm` dropdown of the worktrees with threads, and a `sm` on-page contained list. A row is the title (heading-compact-01) with a 16 px `pin--filled` icon when pinned and a `sm` teal Shared tag when shared, a `label-01` line "time · who started it · n turns", a `label-01` line with the branch and worktree it started on and its linked agent worktrees, the authors' `sm` `cds-user-avatar`s, and a `sm` overflow menu in the item's action slot (Rename, Pin or Unpin, Archive or Restore, Share through git or Make private, Export as Markdown, danger Delete). Nothing to list is a `sm` empty state. Rename is a `sm` modal with one text input; Delete is Carbon's danger modal, saying whether the thread is deleted everywhere or hidden here.
- [x] **An agent tile lists the rules it was given** (16 px `rule` icon, label-01, `text-secondary`); a goal tile lists its context the same way with the `document` icon.
- [x] **The merge-conflict card** names the agent, lists the files as a Carbon unordered list, and pairs secondary "Keep the goal branch" with primary "Take the agent's change".
- [x] **The portal's mode** is a tag: "Read only" with the view icon, or "Editing" with the edit icon. Unsent edits raise a warning inline notification.

### Code screen
Guidance: [tabs](https://carbondesignsystem.com/components/tabs/usage/), [content switcher](https://carbondesignsystem.com/components/content-switcher/usage/), [tree view](https://carbondesignsystem.com/components/tree-view/usage/), [notification](https://carbondesignsystem.com/components/notification/usage/)

- [x] **A workspace page**: the page header ("Code", the active file's path, error and warning counts as tags, ghost "Show blame" and "Go to symbol"), then the groups and the side pane filling the place. The editor scrolls; the place does not.
- [x] **Open files are dismissable line tabs**; an unsaved file shows the 16 px `circle--filled` icon before its name.
- [x] **Editor groups** sit side by side or stacked, 8 px apart, each with its own tabs; the focused group has a 2 px `border-interactive` top edge when there is more than one.
- [x] **Breadcrumbs** above each editor are a `sm` `cds-breadcrumb` without a trailing slash: folders and symbols are links, the file name plain text.
- [x] **The side pane** (24 rem, at least 16 rem) is a small content switcher over Outline (an `xs` `cds-tree-view`), References, Problems and Hierarchy; it scrolls by itself.
- [x] **The diff editor** is `@codemirror/merge` in Carbon tokens: `support-error` for the old side, `support-success` for the new, 3 px change bars. Above it a bar that wraps: a `label-01` line saying what is compared, a `sm` content switcher (Side by side, Inline) and a ghost "Open file". Each change carries `sm` ghost Stage and danger-ghost Revert.
- [x] **Peek** is a block inside the editor on `layer-02` with 2 px `border-interactive` edges: a code title, ghost Open and Close, a read-only editor (a region of its own, as in VS Code) and a `sm` contained list of the places.
- [x] **Sticky scroll** pins up to five enclosing lines on `layer-01`, never wider than the editor.
- [x] **In the editor**, tooltips, completion, lint marks and the find panel use Carbon tokens; inlay hints are `layer-02` pills; occurrences take `layer-selected-01`; ⌘/Ctrl + hover links only where a definition exists. A save conflict is a low-contrast inline actionable notification; rename preview and code actions are medium modals.
- [x] **Debugger and git marks**: breakpoints are 10 px `support-error` dots; the paused line has a `support-warning` tint; change marks are 3 px bars; blame is `text-secondary` after the line.

### Workspace views: Search, Explorer, Timeline
- [x] **Search is a document page**: the summary as the description, Replace all (primary) and Clear results (ghost) as page actions; the query a `md` `cds-search`; Match case, Whole word and Regular expression as `cds-checkbox`es in a row; the replacement a `md` text input; include and exclude `sm` labelled inputs side by side. Results per file: the path as a link, the count as a gray `sm` tag, an overflow menu; one condensed structured-list row per match. Matches on `$highlight`; a replacement shows the match struck through on `support-error` and the new text on `support-success`. Replace all asks in a small modal.
- [x] **The Explorer is a `sm` `cds-tree-view`** with New file and New folder as ghost buttons, an overflow menu and two `sm` copy buttons. Git status is colour plus a letter (M, A, U, D, R, C) in `label-01`. Naming in place is a `sm` text input in the row; a drop target gets a 1 px `focus` outline; Delete is Carbon's danger modal.
- [x] **The Timeline** is a structured list over the picked commit's diff.

### Canvases (agents board, screen canvases)
Carbon has no canvas component; X6 renders the canvas and everything on it is Carbon (see `decisions.md`).

- [x] **Nodes are Carbon tiles.** Agent and goal nodes are 20 rem wide, so dagre's columns line up; heights are measured. Nodes on a screen canvas take the size the widget gives them; content that does not fit scrolls vertically inside the node.
- [x] **A goal node**: flag icon, "Goal" label, the goal text, an agent count; while it runs, its tokens against its budget as a small progress bar, its branch, "Stop goal" as `danger-tertiary` `sm`; when it ends, a status tag.
- [x] **An agent node**: status tag, task, detail line, token count; a ghost `sm` Stop while it runs; Allow once (tertiary) and Review (ghost) when it waits for consent; the question's options as tertiary buttons; Accept (tertiary) and Review (ghost) for a diff. The board has no primary buttons; the primary action is the page header's "Review N".
- [x] **Edges are 1 px `border-strong-01`**, labels are `layer-accent-01` pills. Tools: a dot grid, a minimap on `layer-01` with a `border-interactive` viewport, zoom in, zoom out and fit as ghost `sm` icon buttons.

### Terminal
- [x] **`x-terminal` tabs are contained `cds-tabs`**; the toolbar on `layer-01` holds a `sm` find field and `sm` ghost icon buttons (new, split, clear, close). Split panes are divided by a 1 px `border-subtle` line.
- [x] **Colours from Carbon**: g100 tokens for background, text, cursor and selection; the 16 ANSI colours from `@carbon/colors`. IBM Plex Mono at 14 px.
- [x] **Size**: on a screen the terminal fills the page (a workspace page); in a widget card it is 24 rem high.

### Phones and tablets (the Mobile arrangement)
Guidance: [UI shell header](https://carbondesignsystem.com/components/UI-shell-header/usage/), [2x grid](https://carbondesignsystem.com/elements/2x-grid/usage/), [button](https://carbondesignsystem.com/components/button/usage/)

- [x] **When.** A touch screen (`pointer: coarse`) or a window narrower than md gets the arrangement; `?arrangement=mobile|workbench` overrides. Its CSS is `shell/www/mobile.css`, scoped to `[data-arrangement="mobile"]`.
- [x] **Navigation is Carbon's small-screen UI shell**, not a bottom tab bar (Carbon has none, and a fixed bottom bar fights iOS Safari's toolbar and the home indicator). The header holds the menu button, the name and three 20 px global actions: Start a goal (`add`), Notifications (`notification`, badge) and the Inbox (`task`, badge), rightmost. The side nav is the overlay: Inbox, Goals and agents, Threads, Start a goal, Notifications, Widgets, the widget screens, This device.
- [x] **The inbox comes first** (GitHub Mobile and Linear): the review queue as a contained list, a row per item (title, who asks, an outline kind tag, `+n −n` for a diff); an item opens as a page of its own with a ghost `lg` back action, not a modal. Browser history follows the pages, so the system back gesture works.
- [x] **Touch sizes.** Every control is at least 44 px: buttons `lg` (48 px), the side nav's links 48 px, contained lists `lg`; widgets' dense controls grow to 48 px in the arrangement. Exempt: a diff's line numbers (a line of text, as in GitHub Mobile) and links inside prose.
- [x] **Decisions in an action bar** at the bottom of the place, sticky, on `layer-01` with a 1 px `border-subtle-01` top: two buttons side by side (Ask for changes, Accept), or a stack for three (Allow once, Always, Deny).
- [x] **A change reads file by file as a unified diff** whose lines wrap (`pre-wrap`), so the page never scrolls sideways; line numbers are links (touch has no hover) and open a comment under the line.
- [x] **The 16 px edge holds on a phone.** Carbon's grid has no margin below md and the narrow grid hangs its gutter; the arrangement sets the grid margin to `spacing-05`. Page titles wrap instead of truncating; page actions wrap under the title; toasts span the screen.
- [x] **Tables at phone width scroll sideways inside their card**, as Carbon's data table does on small screens.
- [x] **Themes.** The arrangement follows the system: g100 when dark, g10 when light (`?theme=` overrides).

## 7. Do and don't

| Do | Don't |
| --- | --- |
| Put a page in `Widget.page` and its parts in tiles, cards and the grid | Add margins or wrappers to line things up |
| Let the place scroll a document page; let a surface fill a workspace page | Size anything with `100vh` or `calc()` against the window |
| Give a fixed block size to an editor, diff, terminal, preview or canvas in a card | Put a scroller inside a scroller on the same axis in one region |
| Use `--cds-spacing-*`, `cds--stack-scale-*`, `cds--type-*`, colour tokens | Write px, rem or hex values for spacing, type or colour |
| Use `Widget.panel` for a section; one title per card | Repeat the card title inside the widget |
| Let rows wrap and cells shrink (`min-inline-size: 0`) | Let a table, a row of tags or a notification push its tile wider |
| Hand a table all its rows; the shell pages them | Render hundreds of rows, or page by hand in a widget that does not fetch by page |
| Put cards of similar height in one row | Put a short empty state next to a long table and expect them to line up |
| Use Carbon's empty state, skeleton and inline notification | Write "Loading…" or an error as plain text |
| Show status as an icon plus a word | Show status as a colour or a glyph alone |
| Pick the Carbon modal size by content: `sm` confirm, `md` form, `lg` review | Nest a modal in a modal or scroll a list inside a scrolling modal body |

## 8. Checking a change

- `test/e2e/layout.mjs` runs the demo (`demo/run.sh --project taxonomy`, or `TEAIDE_LAYOUT_URL` for one already running) and visits every screen and state: Agents empty and with the replay goal (tiles, each kind of queue card, the portal), Widgets with every card drawn, every screen, Search with results and its modal, the Explorer's danger modal, Code (a file, the side panes, sticky scroll, groups, peek, the diff editor), the command palette in every mode with a tool's form and result, toasts. At 1440×900, 1920×1080, 1280×800 and 1024×768 it asserts: no element scrolls on the same axis as a scrolling ancestor in the same region; no horizontal page overflow; margins, paddings and gaps set by `shell.css` or inline styles are on the Carbon spacing scale; the wheel moves every scroll owner; no text is clipped or spills out of a tile, a page header or a canvas node (a truncated text with its tooltip is allowed); every icon is drawn. The dashboard rules: no card in a grid row fills less than 40% of its height while a neighbour sets the row's height; no card is taller than 1.5 screens; no screen is taller than 4 screens (the Widgets gallery, which lists every widget, is exempt); no table cell ends past its card's edge or is cut by a sideways scroller; table columns line up across rows, and no text wraps over more than 3 lines in a column under a third of the table's width while a column beside it is half again as wide (a data grid of six or more columns is exempt from these two: it scrolls sideways). `TEAIDE_LAYOUT_STEP=2` runs it on Step 2. `TEAIDE_LAYOUT_MOBILE=1` walks the Mobile arrangement instead (`layout-mobile.mjs`: every page, empty and with the replay goal's items, a file of the change, a comment, the portal, an Ask thread, the widgets and every widget screen) at 390×844, 360×800 and 768×1024 with touch, adds "touch targets are at least 44 px", and lets every table scroll sideways below md. `node layout.mjs <dir>` also saves a screenshot of each state and viewport.
- `test/e2e/gallery.mjs` checks that every kit component in the gallery is defined and drawn and that the presentational parts are Carbon CSS markup.
- `test/e2e/perf.mjs` holds the budgets: initial load under 1 s, switching to Widgets under 150 ms, a widget update under 50 ms of main-thread work.
