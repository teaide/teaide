# TeaIDE design system

TeaIDE is a tool people sit in for hours while agents write code and they review it. It should feel like Zed, Linear or the JetBrains new UI: dense, calm, exact, with colour spent only where it means something. It is built only from IBM Carbon v11 (web components, `@carbon/styles` markup, `@carbon/icons`, IBM Plex); this page is the layer TeaIDE adds on top: which Carbon tokens each surface uses, how dense things are, and what we never do. `docs/design.md` stays the rulebook for the built-in screens and the widget grid; `docs/research/visual.md` holds the research this page condenses. When the two disagree for a workbench surface (anything under `.wb`), this page wins.

Applies to: the workspace packs (Classic IDE, Tiling WM, Live tiles), the shell's documents (review, board, gallery, screens), the Mobile arrangement, and every widget drawn inside them.

## 1. Principles

1. **The work is the brightest thing on screen.** Code, a diff, an agent's answer. Chrome (header, rail, docks, status bar) sits one step darker and quieter than the editor area.
2. **One accent, five places.** `$interactive` / `$border-interactive` marks only: the active tab, the current rail item, the picked row, the one primary button of a view, and focus. Everything else is neutral.
3. **Status is an icon and a word.** Colour only ever repeats what the icon and the word say; at zero, nothing is coloured.
4. **Regions touch.** Hairlines, not gaps or shadows, separate panes. Shadows belong to things that float.
5. **Dense, not cramped.** Rows are 24 px, bars 32 px, the header 48 px; text never touches an edge: 16 px from a region's edge, 8 px between an icon and its label.
6. **Carbon first.** A need with no Carbon component follows the closest Carbon pattern and gets a line in `docs/decisions.md`.
7. **Both themes, always.** Every surface is checked in g100 (default) and g10 (`?theme=g10`, and the phone in light mode). No hex values; tokens only.

## 2. Themes and colour tokens

The shell sets `data-theme` on `<html>` (`shell/www/connect.js`); Carbon's theme CSS maps every `--cds-*` token. The tokens TeaIDE actually uses, with their values for reference:

| Role | Token | g100 | g10 |
| --- | --- | --- | --- |
| Chrome surface: header, rail, docks, bottom panel, status bar | `$background` | #161616 | #f4f4f4 |
| The editor area: editor, diff, review, documents, the agent's callouts | `$layer-01` | #262626 | #ffffff |
| Raised inside the editor area: review file headers, hunk bars, threads, key chips | `$layer-02` | #393939 | #f4f4f4 |
| Hairline between regions on chrome | `$border-subtle-00` (`--wb-line`) | #393939 | #e0e0e0 |
| Hairline inside a layer, floating edges | `$border-subtle-01` | #525252 | #c6c6c6 |
| Field underline | `$border-strong-01` | #6f6f6f | #8d8d8d |
| Accent (the five places) | `$interactive`, `$border-interactive` | #4589ff | #0f62fe |
| Focus ring | `$focus` | #ffffff | #0f62fe |
| Primary text | `$text-primary` | #f4f4f4 | #161616 |
| Secondary text: meta, details, status bar | `$text-secondary` | #c6c6c6 | #525252 |
| Helper text: watermarks, hints, line numbers | `$text-helper` | #a8a8a8 | #6f6f6f |
| Icons | `$icon-secondary`, `$icon-primary` on hover/selection | | |
| Row hover / picked on chrome | `$background-hover`, `$background-selected` | | |
| Row hover / picked inside the editor area | `$layer-hover-01`, `$layer-selected-01` | | |
| Fields: composer, command centre | `$field-01`, `$field-hover` | | |
| Status | `$support-success`, `$support-error`, `$support-warning`, `$support-info` | | |
| Code | Carbon's `$syntax-*` tokens (`elements/js/syntax.js`); in g100 the blue 50, red 50 and gray 50 ones take step 40 (`shell/kit/theme.scss`) | | |
| Live tiles' tints | `$tag-background-*` mixed 22 % into `$layer-01` | | |

Contrast: primary and secondary text pass WCAG AA on every surface in both themes; so do the syntax colours on `$layer-01` and on a diff's tinted lines (g100's blue 50 keywords fell to 4.0:1 on an added word, hence step 40); text in a tone (`tone-danger`) takes the `$text-*` token, never the `$support-*` one meant for icons; `$text-helper` passes AA on `$background` and `$layer-01` in both (g10: 4.6:1 on #f4f4f4), so it may carry hints but never a fact someone has to read to decide. Placeholder text is a hint only.

## 3. Type

IBM Plex Sans for interface text, IBM Plex Mono for code, paths, branch names, hashes, token counts and diff stats; never mono as decoration. Productive set only; no `heading-04` or larger inside the workbench, except the goal's title on the Agents canvas (§13), the one page title of the agent-first shell.

| Surface | Style |
| --- | --- |
| Pane and dock titles, panel tab labels (selected) | `heading-compact-01` (14/18, 600) |
| Rows, menus, buttons, body text in panes | `body-compact-01` (14/18) |
| A row's second line, meta at the right, status bar, key chips, callout labels | `label-01` (12/16) |
| Numbers at the right of a row (tokens, `+N −M`) | `code-01` (12/16) |
| The goal and the picked agent's task in the agent pane | `heading-compact-01`, wrapping, no truncation |
| An agent's prose, a handbook page | `body-01` / Markdown at 14/20 |
| A document's title (an issue, a handbook page) | `heading-03` (20/28) |
| Editor, diff, review, peek | Plex Mono 14/20 (`code-02`), Carbon syntax colours |
| Terminal | Plex Mono 14 px, ANSI colours from `@carbon/colors` |

Weight carries hierarchy, not size: inside a pane there are two sizes (14 and 12) and two weights (400 and 600). Bold is for titles and the file name inside a path (`app/api/posts/`**`route.ts`**), never for a whole sentence.

## 4. Space and density

Only Carbon spacing tokens (`layout.mjs` fails on anything else):

| Length | Token | Used for |
| --- | --- | --- |
| 2 px | `spacing-01` | between key chips, a label and its value |
| 4 px | `spacing-02` | icon buttons in a bar, a row's vertical padding |
| 8 px | `spacing-03` | icon to label, items in a group, a pane's top padding |
| 12 px | `spacing-04` | inside a callout, the composer's top |
| 16 px | `spacing-05` | the inset of every region's text, between groups |
| 24 px | `spacing-06` | between sections |
| 32 px | `spacing-07` | between groups of sections |
| 40, 48 px | `spacing-08`, `spacing-09` | the largest gaps in a page; never inside a pane |

In board J the no-model callout and the composer share the chat column's edge. Indent the callout copy, message field and model chip by 16 px. Use 12 px from the callout to the field and 8 px from the field to the chip. The callout uses 12 px vertical padding, 8 px from title to description and 12 px before its action.

Draft refinements in boards F and J place the desktop widget page's prompt on the same first two columns as the grid and keep the first page's 560 px prompt centered. The Home model chip labels the value as `Model: <name>`; Replay adds the helper `Uses recorded replies.`. The Editor file actions go in the local app bar, with `‹ Files` at the leading edge and `Close file` at the trailing edge.

Heights are not spacing (C-SPACE-7, C-SPACE-8): a row, a bar or a control is one of Carbon's component sizes, `xs` 24, `sm` 32, `md` 40, `lg` 48 px, set explicitly on every Carbon component, whose defaults differ (48 for buttons and tables, 40 for fields, C-COMP-1, C-SPACE-9). Rows and trees are `xs` (the status bar is 24 px too); pane headers, tab strips, review file headers and the terminal strip are `sm`; document bars (the review bar, a screen's page bar) are `md`; the header and the rail are Carbon's 48 px UI shell (C-SHELL-1). Controls in the workbench are `sm` (32 px) or `xs` (24 px); `md` only inside modals; `lg` only in the Mobile arrangement (44 px touch targets). One size per row (C-SPACE-10).

### Off the scale by design

Two kinds of spacing are not ours to set, and `design.critique`'s spacing check skips them by name (`unscaled` in
`core/design/audit.js`), so a widget is never blamed for them:

| Element | Values | Why |
| --- | --- | --- |
| CodeMirror's lines and line numbers (`.cm-line`, `.cm-gutterElement`, side padding only) | 6 px before a line, 2 px after; 5 px and 3 px around a number | CodeMirror's base theme; its measuring of lines and columns assumes it |
| Carbon's table cells (`cds-table-cell`, `cds-table-header-cell`, `.cds--data-table` cells, top and bottom padding only) | 7 px over the text, 6 px under | Carbon's row heights (24, 32, 40, 48 px with a 1 px rule) |

Their side padding in a table, and everything else inside an editor (the hunk bars, the peek, the sticky lines), is
ours and stays on the scale. Text in code views was 13 px, off Carbon's type scale; it is `code-02` (14/20) now, as the
review already was.

### Insets

Every widget is drawn in a pane, and a pane has one inset whatever hosts it. `test/e2e/geometry.mjs` measures these rules on every widget in every host (`geometry-probe.mjs`), and `design.critique` checks the first four on any page (`inset`, `alignment`, `word_breaks`, `clipped_text`, `gaps`, `field_icons`).

| Host | Pane | Side inset | Top |
| --- | --- | --- | --- |
| Classic IDE: left and right docks, the bottom panel, a floating view | the view (`.wb-view`) | 16 px | 8 px under the pane header or the tab strip |
| Classic IDE: a widget or a screen opened as an editor tab | the document (`.wb-document-page`) | 16 px | 8 px under the tab strip, or under its 40 px page bar |
| Tiling WM: a tile; Live tiles: an app opened full screen | the tile's or the app's surface | 16 px | 8 px under the tile's bar or the app bar |
| A card (the gallery, the Widgets screen, a screen's grid), a pane of a document's grid, a pane of a `Widget.split`, a panel of `Widget.tabs` | the card or the pane | 16 px | 8 px (a card's own padding) |
| Built-in screens and the Mobile arrangement | Carbon's narrow grid; a card inside it is a pane as above; a grid of columns that are not all cards runs to the edges, each column padded by the inset, 16 px apart | 16 px | Carbon's page header |
| A live tile's face | the face | 12 px (`spacing-04`) | 12 px |

1. **Text keeps the inset.** No line of text is closer than the inset to its pane's left or right edge, and the first line sits at least 8 px under the pane's top: nothing touches the tab strip. A band (a row's background, an accordion's or a list's hairline, a table) that reaches one side edge reaches the other.
2. **One left edge.** In a column of a pane, the title, its text, fields, buttons, notifications, callouts and charts start at the inset; full-bleed blocks (rows, tables, accordions, trees, line tabs, contained lists, cards and grids of panes in a document, the composer) run from edge to edge and put their own text on that same edge, 16 px in. So a title, the first row's icon, an accordion's heading and a table's first header line up within 1 px.
3. **Labels never break inside a word.** Headings, table headers, tab labels and buttons wrap between words; a label with no room for its longest word is cut with an ellipsis and carries its whole text as a title. Body text and table cells may break a long token (a path, an id) anywhere.
4. **Nothing is cut, nothing floats away.** No line of text is cut by a box that hides its overflow or lies under a sticky or fixed bar it does not belong to (text a scroller can bring back, or passing under the composer pinned in its own scroller, is not cut). A line clamp keeps its room as margin, never padding, so no slice of the next line shows under it; a live tile's face shows whole lines only: a line, or a face's row of figures (one element, its first line of figures shown), that does not fit drops out of sight whole (`workspace-tiles.mjs` checks every frame of every face in g100 and g10). Siblings stacked in one column show their content at most 48 px apart (`spacing-09`): a stretched grid track or a `space-between` column never opens a hole, unless a spacer or a block pinned to the column's foot says so. A field's icon lies inside the field, and the field inside its column.
5. **Gaps are steps of the scale.** A title and what follows it are a step of the spacing scale apart, 8 px in a dense pane (`spacing-03`) and 16 px on a built-in screen (`spacing-05`), never an odd value; rows touch each other; a widget's tab panel starts 8 px under its strip; checkboxes and radios in a column are its gap apart (Carbon's own 6 px under each is dropped).

The workbench applies them with one rule (`workbench.css`, "The inset"): the pane sets `--wb-gutter`, the column at the root of its widget takes it as its padding, and full-bleed blocks take it back as a negative margin; a nested column or an embedded widget passes it on, anything else (a card, a row, a cell) starts over. A pack or a layer that adds a host gives it the same custom property instead of paddings of its own, and a new empty or first-run state drawn in a pane gets the inset for free by drawing its content as a column.

## 5. Surfaces, layers and edges

- **Chrome** (header, rail, docks, bottom panel, status bar) is `$background`. **The editor area** (tabs, editor, review, documents) is `$layer-01`, one step brighter, the way VS Code's and Zed's editors sit in their chrome. Inside it, raised parts take `$layer-02`. Never a third level.
- Regions touch and a 1 px hairline divides them: `$border-subtle-00` on chrome, `$border-subtle-01` inside a layer. Sashes are invisible until hovered (2 px `$border-interactive` after 110 ms).
- **Documents built from panes** (a screen, the Welcome screen, the handbook) are a grid of panes over the hairline colour, with no gaps: every pane in a row stretches to the row, so the hairline colour never shows as a block. A pane that is a card has a 32 px header; a pane of prose takes a 16 px inset; a list of rows stays flush.
- **Radius**: none. Carbon's square corners everywhere, including tiles, chips and toasts. The only round things are status dots and avatars, and the OS layer below.
- **The OS layer is rounded** (decided 2026-12-06; part of the closed set). The home screen (`Desktop.Home`) and what belongs to the OS around apps (the dock, the pages' cards, the switcher's cards, the phone's pill and tray) are rounded, as in the approved mock-ups F, G and the phone: widget and decision cards 16 px (20 px on a phone), the dock 20 px (32 px on a phone), dock tiles 14 px, switcher cards 16 px (24 px on a phone), the pill 22 px (40 px open), the system banner 14 px, the chrome's small ghost buttons (Edit home, the app bar's Home, switcher and agents, Stop) 8 px and the add chips 16 px. Primary and secondary actions and every field stay square, as Carbon draws them. Inside an app everything is Carbon as above. The layer's shadows are the decision card's on the first page (`0 24px 64px rgba(0,0,0,.5)`) and the system banner's (`0 16px 48px rgba(0,0,0,.5)`).
- **Shadow**: `0 2px 6px $shadow` on what floats (the palette, menus, tooltips, toasts, floating panels, the which-key list). Nothing that is docked casts a shadow.
- **Callouts** (something waits for the person inside a pane): `$layer-01` block with a 3 px left edge in the status colour (info for a change to review, warning for a question or a consent, error for a conflict), a `label-01` line saying what waits, then the content and the decision. This is Carbon's inline-notification anatomy; we keep it square, never rounded.

## 6. Icons

Carbon icons through `x-icon` (`elements/js/icon.js` registers each glyph; add new ones there). 16 px in content, bars and the status bar; 20 px in the header; the rail draws 16 px glyphs in 48 px items. Icons are `$icon-secondary`, `$icon-primary` on hover or selection. Only status icons are coloured: `checkmark--filled` success, `error--filled` error, `warning--alt--filled` needs you, `in-progress` running (info), `circle-dash` idle or not run. A status icon at zero is `$icon-secondary` (or the idle glyph): "0 errors" is not red.

The OS navigation draft uses the same Carbon glyph wherever a destination or action recurs. Pair it with text when the target needs a name. Give icon-only controls an accessible name. In Chats, a workspace tile can use a Carbon tag color to identify its project across checkouts. Status remains a separate icon and word. Use text for choices authored for an individual conversation.

## 7. Components

### Header (48 px)
Every layout with a header draws the UI shell's one `cds-header` (`Ui.Shell.header`, C-SHELL-1 to C-SHELL-4, C-P-HEADER-1): the menu button, the product name, then the header nav: the project and branch as `cds-header-menu`s, the Agents and Diff modes as nav items (Diff's label carries the count of changes waiting, `Diff · 2`), the layout as a menu (`Layout: Code`, with Reset and Save as code). Flush right the 48 px global actions in Carbon's order, each a 20 px glyph with a Carbon tooltip below it (the last aligned right): Search (the palette), the code and panel toggles in the canvas layouts, the review queue, Invite (its header panel holds the people), Notifications (a badge counts the unread), the user (a panel with the name, role and GitHub login) and the switcher (the workspace presets). A count rides Carbon's `badge-indicator` slot. Below lg the header nav folds into the side nav as Carbon does; below md the header keeps five actions (the queue goes to the status line, the code and panel toggles to the region switcher); under 24 rem the product name goes. On Start the Live tiles bar keeps its own layout (`start.css`) until its reboot step.

### Rail (48 px)
The rail is `cds-side-nav` in Carbon's `rail` collapse mode under the header: one `cds-side-nav-link` per view with its 16 px glyph as the title icon and the view's name as its label, the active link Carbon's, a divider before the foot views. A view that needs the person says so in its label (`Agents · needs you`, `Problems · 3`): the side nav has no dot. Clicking the current view folds its dock. Below md the rail is gone; the header's menu button opens the side nav over the page.

### Docks and panes
The window is `Ui.Ide.window`: the shell's content region under the header and beside the rail (C-IDE-1). From 770 px, where the rail, the docks and the editor fit at their least widths, the regions stand side by side in Carbon's resizer (C-X-RESIZER-1): nested `cds-resizer-grid`s, each a dock (or the canvas layouts' code panel) beside the rest, the regions `cds-resizer-panel`s, and between each dock and the rest a `cds-resizer-handle`, a 1 px `$border-subtle` separator that turns `$border-interactive` on hover, focus and drag, with a 5 px hit area. The person drags it, or focuses it (`role=separator`, Tab) and moves it with the arrow keys (5 px, 25 px with Shift; Home and End to the ends); a double click puts the pack's width back. Letting go commits the dock's width in px once, per layout, as the frame's split did (`Arrange` keeps it under the split "frame"); a dock never takes more than half of what it splits, and its declared least and most widths bound what is kept. A region alone takes the whole width. Docks are Layers with a background (`cds--layer-two` in the grid's `cds--layer-one`, so `$layer-01`); the editor area stays on `$background`. A stack is a 32 px `cds-contained-list` (`on-page`, `sm`) whose label is the view's title, its actions up to four `sm` ghost icon buttons and one overflow menu in the action slot, or a strip of contained `sm` tabs with the actions beside it; then one scroller. **One overflow menu per pane header**: a view's own menu items come first, then a divider, then the dock's (move, float, maximize). A view's own toolbar actions (its `Widget.paneBar`) are lifted into the header, never drawn as a second row. A composer's field never sets its box's width (`grid-template-columns: minmax(0, 1fr)`), so a narrow dock keeps its send button inside.

### Rows
24 px (`--wb-row`), icon in a 16 px column, 8 px, title (`body-compact-01`, one line, ellipsis), an optional second line (`label-01`, `$text-secondary`), a fact at the right (`code-01`). Hover `$background-hover`; the picked row `$background-selected` with a 3 px `$border-interactive` inner left edge. Rows are Carbon's contained list items, tree nodes or table rows (C-CLIST, C-TREE, C-TABLE), and their hover and selected states are those components' own; a row drawn by hand goes with the reboot. Tree rows are Carbon's `xs` tree on `$background` tokens; labels never wrap. A row carries no native `title` tooltip: it drops under the pointer over the next row. A state the row's icon already shows is said on the second line under the name (`Building`), not as a right-aligned word column.

### Tabs
Editor tabs are Carbon contained tabs, `sm` (32 px), flush with the top of the editor area; under them a 32 px breadcrumb bar: a `cds-contained-list` in a `cds-layer` whose label slot holds a `sm` breadcrumb (folders as links, the file as the current page, then the enclosing symbols) and whose action slot holds Split right. A dock's tab strip is the same contained `sm` tabs. Every editor tab carries a 16 px icon: the file's kind (`script`, `code`, `data--base`, `settings`, `document`), or the document's (board, review, screen); an unsaved file shows `circle--filled` in its place and a read-only one `view`. No tab carries a native `title`.

### Buttons
Decisions are a Carbon button pair: secondary then primary, touching, at the right end of their bar (the review bar's "Ask for changes" / "Accept N files"). One primary per view. Toolbars use ghost icon buttons with tooltips naming the action and its key. A ghost text action is `$text-primary` on every screen (one zero-specificity rule in `shell.css`); the first in a column hangs 16 px so its label sits on the text edge, and a row made only of ghost actions hangs as a whole, so a wrapped second line keeps the same edge. In the workbench every WC control (field, dropdown, button, tabs) is 32 px; a modal keeps `md`. Overflow menus are `kind="ghost"` with an `$icon-primary` glyph (Carbon's default `primary` kind draws the glyph white, which vanishes in g10). Content switchers are always `low-contrast`: a selected item is outlined, never a white block.

### Editor and review
The editor area is `$background` in the workbench (C-IDE-1; elsewhere `$layer-01`); line numbers `$text-helper`, the current one `$text-primary`; change bars 3 px. The review is a document: a 40 px bar on one line (file count in 600 weight, `+N −M` in `code-01` success/error, "Change n of m" which gives way first in a narrow area, previous/next, unified/side by side, then the decision pair at the right), then every file in one scroller with a sticky 32 px `$layer-02` header (path in mono with the name in bold, status letter, `+N −M`, Viewed, open). Added and removed lines are tinted from `$support-success` / `$support-error`; collapsed runs are `$layer-02` bars in `label-01`. The bar wraps only below 36 rem.

### Agent pane
Header "Agents" with the board, threads and review-layout actions. Then the goal (title, `branch · agents · tokens of budget`, a small progress bar), the agents as rows (status icon, task, tokens or `+N −M`), the picked agent's thread (rules, steps as rows with a check, its last words in `body-01` unless they repeat a step or what waits), what waits as a callout with its decision, and **the composer pinned to the pane's foot**: it never scrolls away with the thread. The composer is a `$field-01` text area with a low-contrast Goal/Ask switcher above and an `@` and a primary send icon button below. The goal's status row aligns on one baseline: state tag, `1 agent`, and the budget's mono label at the right with its bar under it. Its figures line (turns, tokens in, cached, out, seconds) is tabular and wraps only between phrases, each separator ending a line. Under 28 rem the composer's state drops its reason and keeps the action ("Set up a model"), never a reason cut to "No mo…". A widget's call waiting for the person's OK is a warning callout inside the widget, right after the control that asked: "Waiting for your OK", the asker's words, Allow and Deny (D103); its pending line says what it waits for.

### Status bar (24 px)
`$background`, a hairline above, `label-01` items with 8 px padding and Carbon header-item states (hover `$background-hover`, 2 px inset focus). Left: branch, sync, problems, running agents, what needs the person; right: cursor, encoding, language, widgets, tokens, the core, the bell. A routine message shows for 8 s beside the bell and fades in 110 ms; errors stay toasts.

### Toasts
Only what the person can act on toasts. Errors that stay are one-line `cds-toast-notification`s with no title (the kind's icon says it is an error), the message as the subtitle; decisions that cannot wait are inline, low-contrast actionable notifications with the action at the right ("Review"), 84 px tall at 28 rem (they were 122 px). At most two, top right under the header as Carbon places toasts (C-P-NOTIF-4), never over the control that raised them. A problem the person cannot act on is not a toast: a file that cannot be opened (outside the project, missing, binary, too large) is said once in the status line and shown inline in its tab. Messages name a file by its name, never a whole path ("Not opened: lib.dom.d.ts is outside the project"). Routine events never toast. Every toast goes through the one host, `Ui.Notification.toasts` (`#notices`, top right, 64 px down and 16 px in, a phone's toasts its width): `Ui.Notification.toast` for a message, `actionableToast` for a decision, which carries Carbon's AI label when an agent asks it (`Ui.Content.AgentMade`). No surface positions a toast of its own. The host takes the pointer only on its toasts (`pointer-events` none on its box), so its empty column never covers a control under it. Live tiles' bar rises over the host while its menu is open, so that menu is never under a toast. A decision toast stays away while the agent pane or the Diff canvas is in sight: the one shows the decision, the other has its own decision bar where the toast would land. In the Home workspace there is no toast host: the system layer holds the same items (below, Home screen).

### Agent-made blocks
Everything an agent made carries Carbon's inline AI label (C-AI-GEN-1), and only through `Ui.Content.madeBy` with a `Ui.Content.Maker`: the question card and a turn, a callout that relays an agent's words (`Widget.agentCallout` in the widget library), the review page's evidence and each of its files, the queue's question and pull, and an agent's decision toast. No view writes `cds-ai-label` itself.

### Palette
Opens on the command centre: its own `sm` (32 px) field lies exactly over the header's, its left edge on the field's left edge, as wide as the field and 30 rem at least; if that runs past the window its right edge goes on the field's right edge, and with no room for either it takes the window less the 16 px gutter (CSS anchor positioning with two `position-try` fallbacks; without anchors it is centred, 40 rem). No heading. Rows are 32 px: a file's **name first** in `body-compact-01`, its folder after it in `code-01` `$text-secondary`, cut in the middle when long (the folder's head shrinks before its last segment), the matched letters in 600 weight with no background; commands and symbols read the same way, keys as chips at the right. One line of key hints (`↑↓ choose · ↵ open · > commands · @ symbols here · # everywhere · : line`), gone when the palette is under 30 rem. It lists only paths inside the project: a library file opened read-only (D97) never becomes a recent entry. Fades and moves 4 px in 150 ms.

**Quick model switching in board J.** The `Change model` command follows a programmer into any open app. The command leads to an explicit choice between the linked chat and the project default. Without a linked chat it opens the project choices directly. Give the desktop palette its existing 32 px command row, then 48 px rows for the two-line scope and model choices. On a phone, Commands in the app switcher opens the same flow in a bottom sheet. Use the OS sheet's handle and Carbon's 16 px content inset and 8 px gaps. A choice closes the palette and returns to the same app.

### Review queue (modal)
To become a wide tearsheet (C-X-TEARSHEET, `surfaces.md`) with the items in its influencer; until the mock-ups land, a Carbon `md`/`lg` modal: a label ("Review queue · 1 of 8"), the heading, a low-contrast source filter, the body, and Carbon's footer pair. It is the one place a decision is modal; everywhere else it is a callout or a bar.

### Live tiles
A start screen of square Carbon tiles on one grid. Its 8 px gutter (`spacing-03`) is not one of the 2x Grid's gutter modes; Carbon wins (C-GRID-7, C-GRID-9): the tiles take the condensed mode (1 px, each tile with a 1 px `$border-subtle` edge), and the mock-ups redraw it so. A group is six cells wide and groups stand 48 px apart (`spacing-09`, C-SPACE-1), the cells sized from that. As many groups stand side by side as fit with cells of 4 rem at least (1 under 58 rem, 2 under 89.5 rem, 3 under 121 rem, else 4), never more than there are groups; the cells then grow to fill the width up to 7.5 rem, and the grid is centred once they can grow no more (at 1440 two groups fill the width with 104 px cells; at 1920 the cells stop at 120 px and the grid is centred). The narrow form (a phone) has groups four cells wide, one column of them, two from 36 rem. The group name's text starts on the tiles' left edge (its hover band hangs 4 px out). Tiles carry no native tooltip. Each tile shows one live fact: the branch's name, its changed files and where it stands against its upstream; the terminal's last command and whether it is done or running with its last line of output (never a clipped prompt); the last test run's failed and passed counts; the errors and warnings with where the first one is; the last file open; the last search. An empty tile says one thing and its tile is the action ("No goal yet / Write a goal"); no two tiles say the same. A medium tile's heading fits on one line (12 characters at the 4 rem minimum); wide headings wrap at most once, balanced. A tile is its kind's tint mixed 22 % into `$layer-01` (hover 32 %), its name at the bottom left in `label-01`, a square inverse badge at the bottom right, its live content at the top. Faces flip every 5 s at the larger sizes; with `prefers-reduced-motion` they do not flip. A tile opens its thing full screen under a 32 px bar.

### Home screen (the OS layer)
`Desktop.Home`, composed by `shell/src/HomeScreen.elm` and `Chats.elm` only from the OS layer's components, `Ui.Os` (the rounded widget card, plain or an agent's live activity, the decision card, the dock and its tile, the agents pill, the app bar, the page strip with its grid and dots, the home indicator) and `Ui.Chat` (the chat list row with its standing, the thread column with its turns: the person's words, the steps done and the step being taken, an answer, the inline decision card, the widget card with Pin to home, what blocks a chat with the way out; the composer), styled by their one sheet `shell/www/home.css`, 1:1 to the mock-ups F (desktop, 1440), G (an app from the dock) and the phone (390). A dock of apps at the bottom (48 px tiles with an 11 px word under each; on a phone a floating tray of four 60 px tiles plus More, words as labels only) and pages of widgets above it, turned by swipe, the dots or ← →. The first page is the prompt (560 × 48 at 80 px, full width less 20 px on a phone) and, when an agent waits on the person, its decision card rising in the middle (620 × 220 at 300 px; 20 px margins on a phone); nothing else. Later pages hold the widgets on a grid of 4 columns (3 at 768 to 1023 px, 2 on a phone), 132 px rows (163 on a phone) and 16 px gaps; a page never holds more than its 12 cells (Small 1, Medium and Wide 2, Large 4). An agent is a live activity: its goal, its step, a word state and a bar of its token budget spent; an agent that needs the person is its decision card in place. An app opens full screen under a 52 px bar (Home, the switcher with the key it uses, the title, the agents at work); on a phone it zooms from the dock with no bar and the home indicator goes home (a hold opens the switcher). Status is a glyph and a word; magenta (#ff7eb6) is "needs you". Nothing moves by itself but the card's rise and the system banner's drop. **The system layer** (`Ui.Os.system`, `Ui.Os.banner`, `Ui.Os.pill`, `Ui.Os.agents`) is drawn over the screen and every app, and takes the pointer only inside its cards. It shows what waits on the person one item at a time, oldest first (`System`): consents ("▲ Needs you · QueryLab · system", Allow, Deny, Review), an agent's question inside an app (its options, Open chat), failures and notices. On a desktop that is G's banner, 380 px at the top right, 12 px under the app bar (under the prompt on the home screen below 1360 px), `#393939`, with "+N more" and ✕ to put it aside; nothing that needs an answer leaves by itself. On a phone it folds into the agents pill: the count in magenta with a magenta ring, and a tap opens the front card and the agents with Stop; it sits above the screen's header and never covers it or the composer. The app bar's agents open the same agents with Stop in the banner's place. An app's own surface lies in the surface layer, under the system layer, and no OS-layer rule reaches into it: it starts under the bar and lays out as it does in a Classic IDE tab. The top line holds the place, then a widget's sheet opener and Edit home: board L's account button (`Ui.Os.account`, 32 px, a 1 px `#525252` line, radius 8; Sign in, or the 24 px purple face and the name) opens that widget's `Widget.sheet` as the system sheet (`Ui.Os.widgetSheet`, 560 wide, 24 padding, blocks 20 apart), whose blocks are the sheet constructors (`lede`, `section`, `listing` with its inline confirm, `fact`, `obstacle`, `scan`, `presses`, `entryField`). On a phone the top line shows only in Edit home, and the sheet is a bottom sheet. Board L's People sheet opens from **Share** in the Chats app's bar (`OpenedByShare`; `Ui.Os.appBar`'s share: 32 px, a 1 px `#525252` line, radius 8, the share glyph and the word, the faces of who is here 4 apart at its left; on a phone a 44 px share glyph at the right of the chat's header). `oneOf` (`Ui.Os.choice`) is a choice of exactly one: a content switcher (40 px cells, a 1 px `#6f6f6f` line, the picked one `#f4f4f4` on `#161616`; two columns of 44 px on a phone), a dropdown (a 40 px `#393939` field with its chevron) or radios in a row (18 px rings 24 apart), an unavailable option drawn disabled in `#8d8d8d`. `pair` (`Ui.Os.pair`) sets two blocks side by side, the second 160 px, 16 apart, stacked on a phone. `linkField` (`Ui.Os.linkField`) is a 40 px field of the link in 13 px mono with a primary Copy (the copy glyph; Copied for 2 s), stacked with a 48 px Copy on a phone. `helper` is a 12/16 line in `#a8a8a8`. `hereNow` (`Ui.Os.hereNow`) is who is here on one line, 8 and 16 apart, each a 24 px face on their ink and their words in `#c6c6c6`. A face (`Ui.Os.person`) is 24 px (20 px in a chat's header and its row), the initial 12/16 600 in `#161616` on the person's ink (purple `#be95ff`, teal `#3ddbd9`, cyan `#82cfff`, green `#6fdc8c`, magenta `#ff7eb6`, blue `#78a9ff`, red `#ff8389`, gray `#c6c6c6`); a list row leads with one through `LeadPerson`. In a chat, those looking at it show as 20 px faces and "Asya is viewing" (12/16 `#c6c6c6`) in its header and as a 20 px face on its row.

### Tiling WM
No header and no rail: tiles split by hairlines, each with a 24 px title bar on `$background`; the focused tile has a 1 px accent edge and a 2 px accent line atop its bar; the status line carries the workspaces as tags, the current one selected with a 2 px underline.

### Narrow workbench
Under 770 px the window shows one region at a time at its whole width: the grid's columns all span sm 4, and a 48 px low-contrast `lg` content switcher above them names the regions shown (the left dock's view, the editor area or the canvas, the bottom panel's view, the right dock's view), each by its view's title. The switcher is the only control: a view picked in the side nav brings the left dock to front with its view, a file opened from anywhere brings the editor area, a view shown by name brings its dock. The rail is gone (the header's menu button opens the side nav); the header keeps five global actions; the status bar keeps the branch, the problems, the core and the bell. Above md nothing changes. This is not the Mobile arrangement: it is the same IDE, region by region, for a narrow window that asked for the workbench.

### Mobile arrangement
Carbon's small-screen UI shell; the inbox first; every control at least 44 px; decisions in a sticky action bar; a change reads as a wrapped unified diff; g100 or g10 from the system.

## 8. Motion

Carbon's productive motion only. `fast-01` 70 ms for hover and press, `fast-02` 110 ms for toggles, chevrons, sash highlights and the status message's fade, `moderate-01` 150 ms for the palette and menus, `moderate-02` 240 ms for panels and tile moves; easing standard `cubic-bezier(0.2, 0, 0.38, 0.9)`, entrance `(0, 0, 0.38, 0.9)`, exit `(0.2, 0, 1, 0.9)`. The only perpetual animations are a running agent's status icon and live tiles' flips. Nothing moves while the person reads a diff. `prefers-reduced-motion` turns slides into fades and stops flips. Drags run at frame rate and send nothing to the core until the drop (`docs/os.md` §4.6).

## 9. States

Every interactive thing has hover, focus (2 px `$focus` inset), active, disabled (Carbon's disabled tokens, never opacity on its own), and where it applies loading (Carbon skeletons for first loads, `cds-inline-loading` for actions, a small progress bar for known work) and error (a low-contrast inline notification in place, with what to do next). A picked thing is `$background-selected` plus the accent edge.

## 10. Anti-patterns we do not ship

- A white or inverse block as a selection (Carbon's default content switcher, `$layer-selected-inverse`): use `low-contrast`.
- Link-blue text in chrome or toolbars. Blue text is a link inside prose.
- Status colour at zero ("0 need you" in yellow, "0 errors" in red), or colour without an icon and a word; a count at zero at all ("0 ahead · 0 behind", "Installed · 0"): say "up to date with origin/main", or drop the count.
- Dead chrome: a commit form on a clean tree, a filter over nothing. The empty state says the one useful thing instead.
- A second toolbar row inside a pane when the pane header has room; two overflow menus side by side.
- A decision bar that wraps a primary button onto its own line.
- Gaps that show the hairline colour as a block; a card inside a pane; a tile inside a tile.
- Text flush against a region's edge; a tree label that wraps.
- A composer that scrolls out of view in a conversation pane.
- Big numbers and hero KPIs in the IDE (they belong on Live tiles' faces only); `heading-04` or larger in the workbench.
- Rounded corners, gradients, glows, glass, coloured shadows, emoji as icons (the OS layer of §5 alone is rounded, and the phone's tray alone is glass).
- Routine events as toasts; more than one badge in the chrome.
- Mono type for anything that is not code, a path, a number or an identifier.

## 11. Checking

`test/e2e/layout.mjs` (all four workspaces and the Mobile arrangement) checks spacing on the scale, no sideways overflow, one scroller per axis per region, clipped text and missing icons, and the insets of §4 on every pane in front at 1440 px. `test/e2e/geometry.mjs` measures the insets of §4 on every widget in every host (`TEAIDE_WORKSPACE=classic-ide|builtin|tiled|tiles`, `TEAIDE_LAYOUT_MOBILE=1`, `GEOMETRY_THEME=g10`) and, given a folder, shoots each pane's top-left corner at 2x: look at those crops, not at downscaled full screens, to judge an edge. `workspace-pack.mjs`, `workspace-tiles.mjs`, `workspace-tiled.mjs`, `mobile.mjs`, `team.mjs` and `onboarding.mjs` take a screenshot directory; look at the shots at 1440 and 1024 in g100 and g10 and at 390 on the phone before calling a visual change done, and keep the budgets of `docs/os.md` §4.6 (measure on mains power). An agent judging a screen does not judge it on downscaled full shots: `design.zoom` crops one element at twice the pixels with the critique's findings as numbered boxes, `design.diff` says which pixels and which elements' styles changed between two shots, and `design.review` asks a critic apart from the author, whose claims without a measurement stay `verify` until checked at their point. The critique runs axe-core and IBM Equal Access on the page; contrast is WCAG 2.x only (APCA is never shipped).

## 12. First run and empty states

What the person meets before anything has happened: TeaIDE with no project, a project just opened, and the empty
states before agents have done anything. Mode: Operate. The job: in a few seconds, give the agents a first goal (or
open the project to give it in), knowing what is missing (a repository, a model) and where the result will come back
(the review). Everything is IBM Carbon v11 (g100 and g10) and IBM Plex; nothing here is a new component.

### The launcher and project start surfaces

The launcher opens on Home with its dock. The project field takes the place of the agent prompt until a project is open. In the optional Classic IDE pack, the project start is
the canvas of **Agents** (§13) until the first goal. Its **Chat only** layout is a project variant whose centre is `Welcome "start"` (`core/widgets/lib/Desktop.elm`: the documents area, showing a view of the
desktop while no document is open), and that view is an ordinary pack widget, `packs/classic-ide/IdeStart.elm`:

```elm
view = \_ -> Widget.prompt "One change, in a sentence"
```

`Widget.prompt` places the shell's start prompt, as `Widget.composer` places the agent pane's composer;
`Widget.projects` places this machine's recent projects and `Widget.setup` what stands before the first goal. The
two variants are two more layouts of two more widgets:

| Layout (palette) | Widget | What is under the prompt |
| --- | --- | --- |
| Chat only (Start: Chat only); Agents' canvas before the first goal | `IdeStart` | nothing: one quiet line |
| Projects (Start: Projects) | `IdeProjects`: `Widget.column [ Widget.prompt …, Widget.projects ]` | the recent projects, 48 px rows |
| Setup (Start: Setup) | `IdeSetup`: `Widget.column [ Widget.prompt …, Widget.setup ]` | in a project: Repository, Model, First goal and the repository's goals; with no project: the ways to start, the model, the machines |

So everything the workspace does to a layout works here: the Layout menu and the palette switch them, the choice and
any dock shown on them are kept per person and device (the layout store), Save the layout as code writes them out,
and editing the widgets' Elm (or a layer's) changes them; Agents and Diff (§13), then Code, Review and Screens, are the
layouts for work in the Classic IDE pack. Projects default to Home. The launcher has no Layout menu
or project status bar. A phone's first inbox uses the same prompt component. A suite that drives the IDE asks for `layout=Code`
in the address, which counts until the person picks a layout.

Code: the prompt `shell/src/Prompt.elm`; with no project its answers `shell/src/Home.elm` (what was typed is read by
`shell/src/Asked.elm`, property-tested in `test/pbt/layout/pbt_asked.ml`); in a project `shell/src/FirstRun.elm`;
styles `shell/www/first-run.css`; data from the core's `node` integration (`here`, `recent`, `folders`, `clone`,
`init_repository`, `suggestions`).

### Principles

1. **The prompt is the hero; nothing competes with it.** No table, no checklist, no cards by default. At most one
   quiet line under the field. The variants add one block under the prompt, never beside it.
2. **One accent.** The field's focus outline is the only colour on the start; the send button turns primary only when
   there is something to send, and is disabled before.
3. **Never invent.** A completion in a project quotes the repository: a failing test of the latest run, then a
   FIXME, TODO, HACK or XXX comment in a tracked file (code before tests before docs, one per file, at most three),
   with its place (`TODO · src/sort.js:1`). None when the repository has none. Projects, branches, times and models
   are read from disk and the daemon.
4. **A missing piece is a line, not an error.** The quiet line's left is what is in the way of the next step, with its
   fix (Not a git repository yet · Make it a repository; No model yet · Set up a model), or else what will happen: "Agents
   make it on a branch; you review the diff" in a project, "Agents work on a branch; you review the diff" with none
   (the model is set per project, so nothing is in the way of opening one). A goal sent too early stays in the field,
   says why, and turns into Ready to send when nothing is in the way.
5. **No zeros as content.** The status bar at rest keeps the branch, No problems, Agents, the model and the core; with
   no project there is no status bar. Live tiles say No goal yet, Nothing to review yet, No problems, No changes.

### The prompt

| Part | Carbon | Measure |
| --- | --- | --- |
| Question | `heading-03` (20/28, 400), `$text-primary`: "What should change in *name*?" in a project, "Open a project" with none | 24 px (`spacing-06`) above the field |
| Field | a `body-02` (16/24) textarea on `$layer-01`, a 1 px `$border-subtle-01` edge with Carbon's `$border-strong-01` bottom edge (both inset, so text and rows share one edge); focus: a 2 px `$focus` edge inside, caret `$focus`; the placeholder in `$text-helper` (Carbon's `$text-placeholder` is 3.4:1 in g100 and 2.5:1 in g10, and here the placeholder is the invitation); grows with its text up to 40 vh | 16 px padding, two lines tall at rest; 44 rem wide at most |
| Tools, inside the field | ghost `sm` icon buttons with tooltips naming their keys: @ (a file, a symbol, a problem) in a project; Open a folder (⌘O), Clone a repository (⇧⌘G), Connect over SSH (⇧⌘S) with none | 8 px from the field's edges |
| Send | primary `sm` icon button, disabled while the field is empty (with no project: Open, enabled while a row is pointed) | bottom right; 48 px on a coarse pointer, as the tools and the line's link |
| Quiet line | `label-01`: the state in `$text-secondary` with its one link (`$text-primary`, underline in `$border-strong-01`), the keys in `$text-helper` | 12 px under the field, on its left edge; it never moves |
| Completions | rows on the surface itself under the line, no card: the source's 16 px glyph (a comment `code`, a failing test `error--outline`, an issue `chat`, a project `folder`), a `body-compact-01` title, then one trailing cell: a place in `code-01` or words in `label-01`, `$text-helper` (`$text-secondary` on the hovered and the pointed row), and a key; hover `$background-hover`; the pointed one `$background-selected` with the 3 px `$border-interactive` inner edge; a `label-01` group label | 40 px rows hanging 16 px past the column; they never scroll by themselves (one scroll owner per region): at most 3 goals, 5 recent projects or 8 folders, with "8 of N folders; type a name to narrow them" |

The column is 44 rem (704 px) at most, centred, its top `clamp(32px, 20vh, 256px)` below the header, on
`$background`; on a phone it is the page's width with the 16 px gutter. The field never moves when completions come
and go; measured at 1440 × 900 the block's centre sits at 43.5 % of the surface with a project's 3 goals, 42.3 % with
5 recent projects, 55.6 % with 8 folders and the hint, 32.9 % with no list. Measured (left edges, CSS px): question,
everything outside the field shares one edge: the question, the field's edge, the line, the list's label and the rows'
glyphs (368 at 1440, 160 at 1024, 16 at 390, where the column is 358 wide; measured 0 px apart). Rows hang: their
highlight reaches 16 px past the column on both sides, so their glyph and text stay on the edge and their places end
on the field's right edge. Inside the field (and inside a panel such as the model's explanation) text sits 16 px in.
A row's title is 28 px in (16 px glyph + 12). No word breaks across lines in any state.

With no project open, the focused empty prompt lists the five most recent projects as completions (not in Start:
Projects, whose list is right under it), and it reads what is typed (`Asked.read`): `@` and a name narrows the recent
projects; a path
(`/`, `~`, `./`, `../`) lists the folders there (Tab completes one, Enter opens it; the home folder and `/` are never
offered themselves; no row is pointed until a name follows the last / or @ or the arrows move, so Enter on `~/` opens
nothing nobody chose); a git URL (`https://`, `http://`,
`ssh://`, `git://`, `git@`, `file://`, anything ending in `.git`) offers "Clone owner/name" into the folder beside the
latest project (the name gets -2, -3… when taken); `user@host` offers to connect over SSH; other words match the recent projects. ⌘O,
⇧⌘G and ⇧⌘S put it in folder, clone and SSH mode; ⌘K opens the palette; ↑↓ choose, Enter opens here, ⌘Enter in a new
tab, Esc clears. In a project, while the field is focused and empty, the repository's goals are its completions (↓
points, Enter fills the field and adds the place as context); Enter sends; ⌘I gives the field the keyboard from
anywhere; ⌘P files, ⇧⌘P commands.

### Before the first goal, elsewhere

| Where | What |
| --- | --- |
| Start: Setup | Before *name*'s first goal (`heading-compact-01`, `$text-secondary`), three steps between hairlines (Repository, Model, First goal), each with its state in an icon and words and its one action in a fixed 11 rem track (the first step in the way is the primary button), then From this repository |
| The agent pane (Code) | Give the agents a goal, one sentence, the composer ("What should change?"); the repository step above the field, the model beside Send, the suggestions under it while nothing has been asked |
| Tiling WM | the first workspace's keys tile: Find a file, Run a command, Give the agents a goal, then the leader once and the keys after it |
| Live tiles | faces in words for an empty project |
| Phone | the inbox is the prompt until something waits (no page title, the page's 16 px gutter, no autofocus so the keyboard stays down); the compose screen says why a goal would wait |

The review panel before anything waits says what will: each change as a diff, file by file, with what was checked,
accepted or returned with a note.

### Motion

| Moment | Duration | Easing | Reduced motion |
| --- | --- | --- | --- |
| The prompt appears | 150 ms (`moderate-01`), opacity and a 4 px rise | entrance `cubic-bezier(0, 0, 0.38, 0.9)` | opacity only |
| The field takes the focus | 70 ms (`fast-01`), its edge to 2 px `$focus` | standard | none |
| Completions, the projects, the setup appear | 110–150 ms, opacity | entrance | opacity only |
| Set up a model unfolds | 150 ms, opacity and a 4 px rise | entrance | opacity only |
| Field edge, row and link hover | 70 ms (`fast-01`) | standard `cubic-bezier(0.2, 0, 0.38, 0.9)` | none |

Nothing loops; loading is inline (Opening…, Cloning…, Making it a repository…) or Carbon's skeleton rows.

### Copy

- The question names the project; the placeholder invites one action: "One change, in a sentence"; with no project
  "A project's name, a folder path or a git URL" ("Paste a folder path or a git URL" before any). Placeholders carry
  no instructions; the keys are in the quiet line and the tooltips.
- When nothing is in the way, the line says what happens next: "Agents make it on a branch; you review the diff".
- Name the action, sentence case: Open a folder, Clone a repository, Connect over SSH, Make it a repository, Make the
  first commit, Set up a model, Write a goal. No slogans, no "AI", no exclamation marks.
- A wait is a reason, not an error: "Not sent yet · It stays here until a model is set up; then send it.", then
  "Ready to send · Nothing is in the way any more: press Enter to send it."
- Set up a model unfolds under what opened it (focus moves into it, the control carries `aria-expanded`, Escape folds
  it and gives the focus back): the two `.teaide/model.json` lines as Carbon single-line code snippets, and whether
  `ANTHROPIC_API_KEY` is set where TeaIDE runs, with what to do when it is not.
- Numbers only when they are not zero; counts carry their noun ("1 question · 2 changes to review").

### The model hook

`ModelSetup.decoder` reads the model as `node.here` and `node.recent` give it (`state`, `provider`, `model`, `command`,
`script`, `key`: `not_needed`, `present` with its `variable`, `missing`), the shape `model.status` is expected to
answer. `setUpModel` in `shell/src/Main.elm` is the one function the key entry hangs on: today it unfolds how to name
a model in `.teaide/model.json` under the control that asked (the prompt's line, the setup's Model step, the agent
pane's composer, or the palette's Set up a model, which the status bar's No model opens); wired to `model.configure`
it opens the provider, model and key form there instead.

## 13. Agent-first shell

The default arrangement of the Classic IDE pack in a project (research in `docs/research/agent-first-ui.md`, the
directions and their critique in the gallery of the change that brought it). Mode: Operate. The job is a loop: give a
goal, watch the agents, review their diff, ask for changes or accept, and read the code underneath whenever a name
needs it. Everything here is a layout of ordinary pack views (`packs/classic-ide/ClassicIde.elm`), so the Layout menu
still offers Chat only, Projects, Setup, Code, Review and Screens, the Workspace items offer the Tiling WM and Live
tiles, and every dock and size is the person's.

### The canvas

`Desktop.Canvas view` is a centre that one view always fills (`core/widgets/lib/Desktop.elm`); the documents (files,
the board, screens) open in the **code panel** to its left instead, the dock `"code"`, hidden until the person summons
it or goes to a definition. Two layouts use it, and they are the two modes:

| Mode (header, key) | Canvas | Beside it |
| --- | --- | --- |
| Agents (`⌘1`), the default | `IdeStart` (the start prompt alone) until the project's first goal, then `IdeAgents`: the goal, its agents, the picked agent's thread under its row, the composer pinned to the canvas's foot | nothing; the evidence and the threads wait in the right dock, hidden |
| Diff (`⌘2`) | `System Diff` in two sections (below, The Diff canvas): Waiting for your review and Your changes | the agent's evidence (claims, checks, steps) in a 20 rem right dock |

Opening a review from anywhere in a canvas layout goes to Diff and picks it; opening a file opens the code panel. The
code panel's state is shared by both modes, so switching modes never moves it. A canvas layout has no rail and no
status bar: the header carries the modes, Code and Panel, and the routine message stays a toast.

### The conversation

One column, read top to bottom, every block on one left text edge and one right edge:

- **The goal**: its words light (300) as `heading-06` where the canvas is 48 rem or wider, `heading-04` below, `heading-03` under 23 rem (balanced when it wraps), its status as a Carbon tag (Running, Needs you,
  Done, Failed, Stopped) and a quiet stop at the right edge; under it the branch and the count of agents in
  `$text-secondary`, then the budget as a 4 px meter with its count (`42.2k of 400k tokens`, `code-01` figures) at the
  right; on a canvas under 30 rem the meter takes a line of its own under the branch.
- **The agents**: one list per turn under a head, its label (`Agents · 4`, `$text-primary`, semibold) on a 40 px line
  over a hairline, 48 px rows (`Widget.participant`) between hairlines (`$border-subtle-00`): the agent's
  face, a 32 px square in the agent's cool hue (below), its initials in `$text-inverse` (people are circles), its state's glyph
  a 12 px badge on the face's lower right, clear of the initials, cut out by a 2 px ring of the row's own tint;
  then the agent's title, the status
  word and the live line (`Needs you · Reading lib/db.ts · turn 2`) under it, its tokens or its diff (`+2 −1`) at the
  right edge. An agent's colour is its place in the goal, cycling cyan, teal, blue, purple (cool only, never a status colour:
  no red, yellow or green), so up to four agents of a goal never share one; a running agent's badge turns slowly.
- **The thread**: under the picked row only, indented to the titles behind a 2 px guide in the agent's colour
  (`$tag-color-*`); its steps are sentences and wrap whole; its actions end it on the steps' icon edge: the steps, the agent's words, the question or the consent waiting as a callout, and the agent's stop at the
  end. Picking another row moves the thread; the title is never repeated as a label.
- **Stops are quiet**: Stop goal and Stop agent are 32 px ghost icon buttons (`stop--outline`, a tooltip naming them);
  the danger colour waits in the confirmation that follows.
- **The composer**: one box, the field (`body-02`, two lines at rest; the placeholder asks for the next change and
  teaches `@`: "What should change next? Type @ to point at code…") above a bar with the @ mention, then Goal/Ask and
  Send together at the right; focus is the 2 px `$focus` edge of the whole box; Send turns primary as soon as there is
  something to send.
- **What a maker cannot do yet** is a callout, not a paragraph: a widget that needs an integration says which, that
  nothing was written, and offers **Open Integrations**; a widget that was made offers **Open <name>**.

With the code panel open the column stays centred in what the canvas has left, 45 rem at most and 16 px off its edges
at least; with a document open the canvas is about the column's width, so the column fills it. The canvas never shows a
dead band beside a pane.

### Chats

Every goal is a chat to go on with (`core/sessions`, the events `goal.followed`, `goal.rewound`, `session.set`,
`session.undone`, `session.marked`, `widget.made`), in the model people know from Claude, ChatGPT and Cursor:

- **The rail** (only where the canvas is 75 rem wide or more, in the band left of the column from the canvas's left
  edge, 18 rem at most, a hairline at its right; its list stays in view while the conversation scrolls, and never
  stretches): "Chats" as its header, **New chat** (a primary `sm` button with its glyph, ⌘N in its tooltip), the search
  field, then the chats newest first, pinned ones under Pinned: two-line rows at 40 px (the state's glyph, the title,
  the state as a word, how long ago in `label-01` at the right), every text 16 px in, the chat shown picked with the
  accent edge. A click shows the chat and continues it; an Ask thread opens.
- **New chat** (the rail's button, the composer's quiet link, ⌘N) shows an empty chat: nothing picked, "New chat" and
  one line of what happens, the composer's placeholder "A new chat: one change, in a sentence…". The empty start
  works the same.
- **The header**: the chat's title (`heading-03`) with Settings, Pin, Rewind (only once it ended and has a reply) and
  Stop at its right edge; under it, on one line, the state tag, the branch of a project chat and the agent count in
  `$text-secondary`, and a compact budget meter (16 rem at most) ending on the right edge. 8 px between them at every
  window height.
- **The transcript**, in reading order: the person's words as their turn ("You · 5 min ago", then the words in
  `body-01`, newlines kept); each turn the system takes as one block under a quiet label of who took it (Widget maker,
  Agents · 3, TeaIDE), its agents as rows with the picked one's thread under it, and what waits for the person (a
  question, a consent, a change to review, a conflict) inline in that block with its buttons, never only as a tag. What
  the chat did besides the person's words is one quiet line in `$text-helper` ("Handed off to a new agent", "Budget
  raised to 1.5M · continued").
- **The composer** replies in the chat shown: "Reply in “<title>”…". The person's words follow the chat's target,
  place, branch and worktree after any ending: a widget's maker changes the same file in place; a project chat gets one
  new agent that goes on from the planner on its branch; `@title` (or `@a7`) first sends them to one agent. Words that
  ask for another kind of work than the chat's (by the router's target) start nothing at once: one quiet question over
  the composer, "This asks for something new. Start a new chat for it?", with Keep it here and Start a new chat.
- **Rewind** asks in a small danger modal naming the words it takes back, then drops that turn's merges from the branch,
  puts a changed widget back as it was, and takes the turn out of the transcript. An ended agent offers "Hand off to a
  new agent".
- **The settings popover** (20 rem, Carbon's floating shadow, under its button on the right edge): Model (the
  project's own or one of `.teaide/agents.json` `models`), the budget of each turn, Tests and Builds that run without
  asking with the full list under them, where a workspace chat's work lands, and "Undo the change to …". Defaults come
  from `.teaide/agents.json` with the person's own `agents.json` over it. Plain words change the same settings ("raise
  the budget to 2M", "use a cheaper model", "let it run tests without asking"); every change is journaled and undoable,
  and one that lets more run without asking first asks one plain question in the transcript.
- **CLI**: `teaide send g3 "…"` (and `a7`), `teaide sessions [--query Q]`, `teaide rewind g3`.

### TeaIDE by words

Asks about TeaIDE itself are chats of their own whose turns change the person's arrangement at once (`Route` names
them, `core/layout/summoning.ml` and `arranging.ml` read them, the events `goal.arranged` and `goal.unarranged`):

- **By name, with no model**: "show the terminal", "open source control", "activate the Sentry panel", "hide it", "put it
  on the left" resolve against the catalogue (the pack's views and the person's widgets, English and Russian names) and
  apply in the same instant; anything else is one fast model turn that answers typed operations (place, show, hide,
  switch, save, delete, list, workspace).
- **Applied as arrangement changes** (`arrangement.committed`, pushed to every device of the person; nothing is missed
  when two commits land together), with **Undo** in the chat's block, which puts the touched sheets back.
- **Named layouts** are the person's own: "save the current layout as Отладка" or "make a layout for review…" makes one
  from the layout shown and shows it; it is in the Layouts menu and the palette (⇧⌘L opens it on "Switch to your
  layout"); "delete the Отладка layout" removes it.
- **A made widget** offers Open, Place in sidebar and Pin to Agents.
- **A new chat's empty composer**, while it has the focus, offers four quiet examples above it: Show the terminal, Move the
  explorer right, Make a layout for review, Switch to Live tiles; a press puts the words in the field.
- **The composer completes a panel's name**: after a verb (show, open, hide, close, покажи, открой, спрячь…) it offers
  up to five panels of the catalogue whose name starts with what follows ("show t" offers Terminal, Tests, Timeline); a
  press completes the words and leaves the caret after them. ⇧⌘L opens the palette on "Switch to your layout", the
  caret after it, except in the editor, where it selects every occurrence.
- **Motion**: a dock that opens fades in over 150 ms on Carbon's entrance curve, opacity only, so nothing moves under
  the pointer; none with reduced motion.
- **An agent's question** waits inline in its turn of the chat; outside Agents its corner notification names the agent
  and opens that chat.

### The Diff canvas

Two sections under Carbon line tabs on the review bar's 16 px edge, each tab with its count; the section picked is the
person's (`diff/section`) and opening any review picks Waiting for your review (`shell/src/Diffing.elm`):

- **Waiting for your review**: a list of what waits (40 px rows, the picked one with the accent edge, at most 4.5 rows
  before it scrolls), then the picked item's page. The items, in the queue's order: an agent's change (its review with
  Ask for changes and Accept), a merge conflict an accept ran into (Keep the goal branch, Take the agent's change), a pull
  request from GitHub, then each goal whose branch has commits the person's branch lacks: **Bring into <branch>**. Its
  page says where the agents wrote (their worktrees and branches), that each accepted change merged into the goal's
  branch and that bringing it in merges that branch into the person's checkout, then draws what merging brings
  (`git_preview`: the files since the two forked) as a review; the button merges (`git_merge`), and **Leave it on
  <goal branch>** takes it off the list for good (the person's `bring/left` marks). The Diff switch in the
  header counts exactly these rows (`Board.reviewing` and `git_incoming`); questions and consents wait in their chat,
  and a goal's end withdraws what its agents still asked.
- **Your changes**: the person's working tree from `git_changes`, file by file under Staged for the next commit and Not
  staged (a file partly staged stands under both), conflicts first. Each file's header stages, unstages or discards it;
  a file of several hunks lists them above its diff, each with its own Stage, Unstage or Discard; Discard asks first in a
  small danger modal and the file goes to `.teaide/trash`. The commit row (a message field and Commit N files, ⌘↵ in the
  field) stands between the bar and the files. TeaIDE's own state and the agents' worktrees never show here.
- **Both** are the same sheet (`Review.sheet`): the bar's counts, ⇧F7 / F7 (a stepped change stays current until the
  person scrolls, so stepping works when every change fits), Unified / Side by side, and every diff talks to the
  language server: hover, ⌥-click peek, ⌘-click definition.

### Branches

The header's branch picker (`Desktop.Sections`) lists **Your branches** (the current one marked; another one switches
to it) and **Agents' branches**, each labelled by its goal's words, never by `teaide/g…`; Show branches and Source
control follow. The **Branches** view (`IdeBranches`, words "show branches") says where agents write (a worktree and a
branch of their own), lists the person's branches and each goal's branch with its agents' branches and worktrees under
it; a goal opens Diff, where its accepted work waits to come in. The labels come from the core's `branches` source
(`core/widgets/rows.ml`), so the picker, the view and Diff say the same.

### Workspace presets

Every preset shows the same small switcher (`shell/src/Presets.elm`, a ghost menu button): beside TeaIDE's name in a
header (Agents, Diff and the Classic IDE's other layouts), at the start of the Tiling WM's status line, on the Live tiles
Start bar; below 90 rem it takes the place of TeaIDE's name. It names the preset on screen and lists Agents, Classic
IDE, Tiling WM and Live tiles. Moving is only ever
that pick (or the palette's Switch workspace), and a toast names the new preset and the way back. Layout menus hold
layouts only: on sqlgg the person landed in Tiling WM from the Layouts menu, whose "Workspace: Tiling WM" stood right
under "Save Screens as code".

### Keyboard map

The map is discoverable three ways: the header's switch and buttons name their keys, one quiet line under the canvas
names the panels' (`⌘E Code · ⌘J Panel · ⌘/ All keys`), and `⌘/` opens the whole map (the layout's bound commands,
then the shell's). The map stays inside the window and scrolls, its search field has the focus and keeps the rows (and
groups) whose words match, and Esc closes it from anywhere in it; the Tiling WM's leader panel scrolls too.

| Keys | What | Where |
| --- | --- | --- |
| `⌘1`, `⌘2` | Agents, Diff | the canvas layouts (elsewhere they focus editor groups 1–2, as before) |
| `⌘E` | the code panel: explorer and editor | everywhere; a no-op in a layout with no canvas |
| `⌘B` | the explorer; in a canvas layout it brings the code panel with it | everywhere |
| `⌘J` | the bottom panel (terminal, problems, output, tests, timeline, threads) | everywhere |
| `⌘K` | the palette (files, symbols, commands); `⌘P` files, `⇧⌘P` commands | everywhere, also from a field |
| `⌘I` | the composer | everywhere |
| `⌘/` | the keyboard map | outside the code editor, where `⌘/` comments a line |
| `Esc` | back: to where the last jump came from, else the bottom panel away, else the code panel away | outside text fields; in the code editor when nothing of its own took it (a completion, a peek) |
| `⌘[` | back | outside the code editor, where `⌘[` outdents |
| hover / `⌥`-click / `⌘`-click | a name's type / its definition peeked in place / its definition in the code panel | in a diff, through the language server |
| `⇧⌥`-click | the references, in the same peek | in a diff |
| click on a code span | a path (`lib/db.ts:12`) opens the code panel there; a name opens the palette on it among the language server's symbols | in an agent's words or a plan |
| `F7`, `⇧F7` | the next and the previous change | in a diff |

Checked against the shell's own keys (`⌘P`, `⇧⌘P`, `Space`, `Esc` are the system's and a layer may not bind them) and
the browser's: Chrome reserves only `⌘N`, `⌘T`, `⌘W`, `⇧⌘N`, `⇧⌘T`, `⇧⌘W`, `⌘Q` and tab cycling; `⌘1`–`⌘9`, `⌘E`,
`⌘J` and `⌘K` reach the page, which takes them. In the packaged app nothing is reserved.

### Panels and motion

| Moment | What moves | Duration and curve | Reduced motion |
| --- | --- | --- | --- |
| Agents ⇄ Diff | nothing: the canvas changes in place | instant; it happens a hundred times a day | the same |
| The code panel comes | the canvas glides right from where it stood and uncovers the panel under it, which never moves (`shell/www/layer.js`, one transform on the canvas surface, opaque to its left while it moves) | 240 ms (`moderate-02`), standard productive `cubic-bezier(0.2, 0, 0.38, 0.9)` | the canvas fades from 60 % in 110 ms in place |
| The code panel goes | the canvas glides left over where the panel stood | 150 ms (`moderate-01`), the same curve | the same fade |
| The bottom panel, the right dock | they appear in place; the canvas gives them its height | instant | the same |
| The keyboard map, the palette | fade and a 4 px drop | 150 ms, entrance productive | fade only |
| An agent joins, its live line moves on, a step lands in its thread | fades in rising 4 px (`@starting-style`; the live line is keyed by its text) | 150 ms, entrance productive | nothing moves |
| A running agent's badge | turns once every 2.4 s, the one perpetual motion on the canvas | linear | still |

The core hears of a panel once per gesture (the arrangement's commit), never per frame. Nothing moves while the person
reads: the diff keeps its scroll when the code panel comes and goes.

### Measured geometry

Measured with `test/e2e/geometry-probe.mjs` in `agent-first.mjs` (every text 16 px or more from its pane's edges, the
blocks of a column on one left edge within 1 px, no word broken across lines) and by hand at 1440 × 900 (CSS px):

| What | Where it stands |
| --- | --- |
| The conversation's column | 45 rem (720 px) at most, centred in the canvas: 360–1080 at 1440, 152–872 at 1024, the page's width less the 16 px gutter on a phone |
| Its text edge | 16 px inside the column (376 at 1440, 168 at 1024): the goal, its meta line, the agents' glyphs, the thread's steps, the callout's edge, the Goal/Ask switch and the composer's box |
| What hangs | rows' highlights reach 16 px past the text edge on both sides; the stop buttons' 8 px padding hangs past the right edge, so their glyph ends on it |
| The right edge | 16 px inside the column (1064 at 1440): the status tag's stop, the meter's count, the rows' tokens, the callouts and the composer's box all end on it |
| The composer | one `$layer-01` box (field and bar inside one `$border-subtle-01` edge, Carbon's strong bottom edge), 688 px wide at 1440, pinned to the canvas's foot with a 16 px fade above it |
| The key line | `label-01`, `$text-helper`, on the conversation's text edges under the composer (in Diff and on the start prompt, centred under the canvas), 12 px above the window's bottom edge; gone on a phone |
| The offer after the move | on the same text edges, 688 px at 1440, 16 px under the header |
| The start prompt | the start surface's 44 rem column (§12), text edge 368 at 1440 |
| The header's switch | centred in the space between the branch menu and the command centre (16 rem, 10 rem at least, 8 rem below 90 rem where the preset switcher stands in place of TeaIDE's name), never touching either |
| The code panel | the explorer 240 px (the person's after a drag), then the editor area and the canvas sharing the rest 5 : 4 (630 and 568 px at 1440), 320 px at least each; with no document open only the explorer comes, so an empty editor area never shows; the divider is a 1 px hairline that turns `$border-strong-01` under a resting pointer and `$border-interactive` only while dragged or focused |
| The editor in the code panel | the gutter 8 px off the panel's edge, the path above the code 32 px tall, no focus outline around the text (the caret is the focus) |
| Diff's evidence | a 288 px right dock |

### The session: Stage, and the Room it unfolds into

The session screen is the Agents canvas (decision 2026-12-04, mockups in `docs/design/mockups/`, after-shots
`docs/design/session-{stage,room}-{390,1440}.png`). It has two seats, a pure function of who is present and what waits
(`ClassicIde.seat`, a property test in `test/pbt/layers/pbt_seat.ml`): the **Stage** while one person works with the
agents, the **Room** once a second person is present (the collaboration session's presence, `Bus.people`) or a change
waits for review. Both are pack widgets (`IdeAgents`, `IdeRoom`), each the other's view in the right dock, and both
can be asked for by name ("show the stage", "open the review room", "открой комнату ревью").

- **Faces** (`Widget.faces`, one row): people first as circles (48 px, one initial), an 8 px space more than the faces' own gap (no hairline: between two faces it read as a third mark), then the goal's agents
  as squares in a cool hue of Carbon's palette (cyan 30, teal 40, blue 50, purple 40 on the dark theme, 60–70 on g10, as
  people's warm ones, never the pale `$tag-color-*`), their initials in `$text-inverse`; the state is a
  badge on the lower right, 4 px past the corner at every size (the head's 48 px faces and a row's 32 px one alike). Every face sits in a thin ring cut out of the surface (2 px of `$background`, 1 px of
  `$border-subtle-01`). A person's colour is one of five warm hues of Carbon's palette (`Widget.Warm`: orange, rose,
  coral, gold, clay; the 40s on the dark theme, the 70s on g10) and follows who they are, not where they stand:
  `Widget.warmth` hashes their id to a hue and gives the next free one to whoever would share it, so up to five people
  never share a colour and listing them in another order changes none (a property test in
  `test/pbt/layers/pbt_seat.ml`). Under each face its name (`heading-compact-01`)
  and what it does (`label-01`, the role for a person). The face the moment belongs to (who asks; in the Room, who holds
  the wheel) is ringed in its colour, 4 px. Where
  the row has under 36 rem the names wait in each face's title. The agents' rows in the conversation lead with the same
  squares.
- **Stage.** The goal title, the faces, then **the moment** (`Widget.spotlight`) right under them, in view on the first
  screen at every width: the waiting question with its answers (the first one primary, the rest tertiary, 48 px), a
  consent, a change to review or a conflict, else the live line of the running agent with its thinking as it streams
  (folded to the last thought once the turn is over), its words light `heading-04` (`heading-03` under 30 rem) on
  `$layer-01`, rising 4 px into place as it arrives; then the turns, the person's words light `heading-03`, the earlier
  turns collapsed into one accordion line each (Turn n · the words · the agents) and the latest open; then the
  composer, addressed by its placeholder to the chat.
- **Room.** The goal title in light `heading-05`, under it the goal's status tag, branch and tokens, the room bar (the faces of everyone in the change: the people present
  and those who took part, who asked, commented, approved or steer, each with their role and what they are doing or
  did, only what they did when they are away; then the agents, the one that wrote the change ringed), **the wheel** (handed
  to any member with the steer right, here or not), the agent at the wheel in the spotlight with its live thinking, the change
  as a unified patch with people's comments on their lines, and the **evidence card** (`Widget.evidence`): a 48 px head with the standing as a tag, then rows of
  what the journal proves (`core/widgets/evidence.ml`):
  - Asked by: the goal's asker (`goal.asked`) and "Asked 31 min ago" (`Widget.ago`, the shell's `x-since` in its "ago"
    kind, as every other "when" in the shell); only "Asked" and when if the journal has no asker.
  - Written by: the agent and the model its goal ran on when it was spawned.
  - Approved by: each person whose latest ruling on the change approves; ", not the author" only when the asker is
    known and is someone else (a property test in `test/pbt/rows/pbt_evidence.ml`).
  - Roll back: `git revert <commit>` once the change is merged, never before.
  - No Checks row: agents' test runs are not journaled per change yet, and the card never invents one.
  - Export evidence, a quiet ghost line; under it Open the record and **Approve and sign** (`Widget.Sign`, the
    person's own ruling through the review queue's accept), touching, 48 px, secondary then primary.
  Rows are dense: 8 px above and below, a 7 rem label column. The head's glyph is Carbon's `security` shield.
- **Widths.** From 64 rem the room bar is one line of cells, each a 40 px face with its name over what it does, the
  cells between hairlines; under it the faces wrap with their names under them. From 64 rem the change takes the left
  and the wheel and the card a 24 rem right column, the card held in
  view while the patch scrolls, and the change's column runs down to the composer, so no empty band opens under a
  short change. A line of code wraps inside its own box at every width, never cut, and its line numbers never break
  (`code-01` under 42 rem). Under 42 rem it is one column and the
  card's decision pair stays pinned to the canvas's foot until the card has passed; under 20 rem a card row puts its
  label above its value.
- **The wheel** (`Widget.wheel`, folded from the journal by `core/sessions/wheel.ml`): who steers the goal's agents,
  the asker until someone with the steer right **takes the wheel** or the holder **hands it over** to someone present,
  then the words waiting for the holder in order, each with its author's face, name and how long ago, and **Let it in**
  for the holder. The holder's words, and everyone's while nobody holds it, go straight in; anyone else's wait. A comment
  on a line of the change has **Make it an instruction**, which puts its words into the same queue as its author's,
  meant for the agent that wrote the change; the comment then says "Became an instruction to <agent> · 1st in the
  queue", "let in", or "it reached <agent>". Words let in reach the running agent mid-turn through its session's
  `steer` channel (teagent ABI 6), else its next session; every step is journaled (`wheel.*`). This is the only way in
  to a running goal: a follow-up sent to one becomes an interjection. A property test in
  `test/pbt/sessions/pbt_wheel.ml` replays the queue through taking and handing over.

### Moving people to it

A person whose Classic IDE arrangement remembers another of the pack's layouts is moved to Agents once on each
device, at that device's first load in a project after the upgrade (a new browser of the same person inherits the
person's layout and is moved like the first one), and told so once in one low-contrast inline notification at the top of the canvas, never
over the composer ("TeaIDE now starts on Agents", the old layout named as still in the Layout menu) with **Back to
<layout>** and **Keep Agents**, on the conversation's text edges; it goes by itself after 10 s or with the first goal
sent. Each device's move is the pick
`agent-first/<device>` (`moved:`, `seen:`), and Back to, or any other layout the person switches to themselves, is the
person's `agent-first` pick `kept:`, which stops the move on every device; all are journaled as `arrangement.committed` like every pick. A device is marked `seen:` at its first load
whatever it shows, so a layout picked on it later is never moved, and the person's own layouts never are.

## 14. Laws

Decided 2026-12-05: "there must be design laws". These hold for the shell, packs, layers, generated widgets and store apps alike. Each one is measured by the geometry sweep (`test/e2e/surfaces.mjs`: every surface and state at 390, 768, 1024 and 1440, each finding filed under its rulebook id, counted against `test/e2e/surfaces.baseline`, which may only fall). A violation blocks a merge, and in the widget maker it is a must-fix finding. Each law cites the rules of the Carbon rulebook (`docs/design/carbon/`) it stands on; where this page and the rulebook disagree, the rulebook wins.

0. **Only existing components, by their guidelines.** C-COMP-5, C-COMP-6, C-GRID-4, C-GRID-5, C-SPACE-5, C-COLOR-2, C-TYPE-8.
   - The shell, packs, widgets and apps are built only from Carbon:
     - its components, used as its usage guidelines and patterns say (forms, data table, modal, structured list, empty states, notifications, UI shell): `components.md`, `patterns.md`;
     - Carbon for IBM Products' patterns where one fits (page header, side panel, tearsheet, notifications panel, empty state), never a deprecated one: `ibm-products.md`;
     - its 2x Grid: `grid.md`;
     - its spacing scale, Stack and Layer: `spacing.md`, `color.md`;
     - its type sets and themes: `type.md`, `color.md`;
     - Carbon for AI on everything an agent made: `ai.md`.
   - Each TeaIDE surface is the Carbon pattern `surfaces.md` names for it, and its mock-up copies the reference example named there.
   - **No free components.** `Ui` (`shell/src/Ui.elm`, `shell/src/Ui/*.elm`) is not a TeaIDE layout system. It only names Carbon's own Grid/Column, Stack, Layer, UI shell and components in Elm, with nothing invented on top; a Column exists only in a Grid, a Stack's gap is a Carbon step, a size is one Carbon allows for that component. When Carbon has no pattern for something an IDE needs (a code editor, a terminal, a diff), that surface is placed in a Carbon grid region and follows Carbon's tokens, type and states inside (C-IDE-1 to C-IDE-6).
   - Views write no raw HTML layout, no `class` or `style` of their own, and no CSS. Only the `Ui` modules may (`shell/law0/allowed`).
   - The OS layer's sheet, `shell/www/home.css`, holds the closed set of its components (`Ui.Os`, `Ui.Chat`, and board J's `Ui.ModelSettings`). The home screen and Chats follow boards F, G and the phone. Model Settings follows board J. The CSS count and Carbon's token checker skip `home.css` through `shell/law0/allowed`.
   - A build check refuses anything else: `shell/law0` counts own classes, style attributes, raw divs and spans per view and lines of `shell/www/*.css` against `shell/law0/baseline` in `@runtest`, and fails when one rises. The counts only fall, to zero.
   - Two of its counts stand at zero and may never rise, in any module, `Ui` included (2026-12-05, wave A):
     - `title`: a native `title` (`attribute "title"`, `Html.Attributes.title`, an import that exposes it, and `property "title"` outside `Ui`). A tooltip is Carbon's tooltip, definition tooltip or icon button tooltip (`Ui.Content`); a notification's title goes in its `title` slot (`Ui.Notification.title`); an empty state's title is a property that `kit.js` keeps from reflecting (`Ui.Products.emptyTitle`).
     - `unsized`: a Carbon component that takes a size (the list `test/e2e/carbon-rules.mjs` checks for C-COMP-1) written without a `size` attribute.
   - Carbon's own checkers are ratchets too, whose counts may only fall: `stylelint-plugin-carbon-tokens` (MIT, its recommended preset) over `shell/www/*.css` (`test/e2e/carbon-tokens.mjs`, `carbon-tokens.baseline`), and IBM's Equal Access accessibility checker (`accessibility-checker-engine`, Apache-2.0, the `IBM_Accessibility` ruleset) over every surface of the sweep (`accessibility.baseline`; its violations, while a potential one is listed in the sweep's JSON and not counted).
   - A new component is a design decision with its guideline written in §7 before it is used.
   - Widgets already speak only the widget library. Each of its constructors renders exactly one guideline pattern (`widgets.md`).
   - **No private API:** whatever a built-in app does, a widget can do with the same rights. `shell/apiparity` holds the ratchet (`docs/dev.md`).
1. **Grid.** Every inset and gap is a step of Carbon's spacing scale (§4). Every row is a Carbon component size: 24, 32 or 40 px (48 on touch). C-GRID-1, C-SPACE-1, C-SPACE-3, C-SPACE-8, C-SPACE-9.
2. **One owner of space.** A container sets the gaps between its children (a Stack) and the host sets a surface's inset. A child never sets its own outer margin. C-SPACE-5, C-SPACE-14, C-GRID-11, C-GRID-12.
3. **Alignment.** C-COMP-2, C-SPACE-10, C-GRID-10, C-TABLE.
   - Controls in one row share their top and bottom, and text in one row shares a baseline.
   - A table's header and rows share every column's x.
4. **Containment.** Nothing reaches past its container or the viewport. Nothing overlaps except declared overlays (menu, popover, tooltip, toast). An overlay never covers the control that opened it. C-GRID-19, C-P-DIALOG-9, C-P-NOTIF-3.
5. **Inset.** C-GRID-2, C-GRID-11.
   - Every surface's content keeps the host inset: 16 px, or 12 px under 672 px.
   - Only bars and dividers touch a window edge.
6. **Readable measure.** C-TYPE-6, C-P-FORM-2, C-P-FORM-9.
   - A text column is at least 20 characters wide, or the row stacks.
   - Running text is at most 80 characters wide, and a form at most 640 px wide. Wider space goes to columns or stays empty, never to a stretched control.
7. **No truncation without the whole.** Text cut inside a control shows its whole value on hover and focus, through a Carbon tooltip, never a native `title`. A select never truncates its value: a description goes on a helper line. C-P-OVERFLOW-1, C-P-OVERFLOW-3, C-COMP-4, C-ICON-9.
8. **Hierarchy.** A panel uses one title size and at most two body sizes. A surface has at most one primary button. C-TYPE-2, C-TYPE-9, C-BUTTON.
   - A ruling's buttons read which call leads (`Lead` in `Main.elm`): the oldest open question, else the oldest open diff, consent, conflict or pull, else a goal's own; a review page leads with its own diff or pull. Only the lead's call is primary; every other call that would be is secondary.
9. **Every width.** A surface holds from 320 px to 2560 px with no sideways scroll. Below a row's minimum width the row stacks rather than shrinks. C-GRID-2, C-GRID-6, C-GRID-21.
10. **States.** Every surface that shows data has these states, and none of them lasts forever. C-P-EMPTY, C-P-LOADING, C-P-NOTIF, C-P-STATUS.
    - empty;
    - loading, bounded in time;
    - waiting, with what it waits for;
    - failed, with the reason and an action.
11. **Targets and focus.** C-COMP-9, C-ICON-4, C-COLOR-11.
    - A hit target is at least 24 px, or 44 px on touch.
    - A focus ring is visible, 2 px, and inside the container.
12. **Contrast and motion.** C-COLOR-15, C-COLOR-16, C-TYPE-15, C-MOTION-1, C-MOTION-2, C-MOTION-8, C-MOTION-9.
    - Contrast meets WCAG AA.
    - Motion uses Carbon's productive durations only (70, 110, 150 and 240 ms) and never runs on keyboard actions. Reduced motion is honoured.
    - The sheets name Carbon's six durations and six easings only through custom properties the theme emits from `@carbon/motion` (`--cds-duration-fast-01` … `--cds-duration-slow-02`, `--cds-easing-standard-productive` …). A hold is a delay, never a long animation: a status line stays 8 s, then fades in 110 ms; a live tile's frames stay 5 s each and slide in 240 ms (`start.js` says which frame shows).
