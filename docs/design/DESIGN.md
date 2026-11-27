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
| Code | Carbon's `$syntax-*` tokens (`elements/js/syntax.js`) | | |
| Live tiles' tints | `$tag-background-*` mixed 22 % into `$layer-01` | | |

Contrast: primary and secondary text pass WCAG AA on every surface in both themes; `$text-helper` passes AA on `$background` and `$layer-01` in both (g10: 4.6:1 on #f4f4f4), so it may carry hints but never a fact someone has to read to decide. Placeholder text is a hint only.

## 3. Type

IBM Plex Sans for interface text, IBM Plex Mono for code, paths, branch names, hashes, token counts and diff stats; never mono as decoration. Productive set only; no `heading-04` or larger inside the workbench.

| Surface | Style |
| --- | --- |
| Pane and dock titles, panel tab labels (selected) | `heading-compact-01` (14/18, 600) |
| Rows, menus, buttons, body text in panes | `body-compact-01` (14/18) |
| A row's second line, meta at the right, status bar, key chips, callout labels | `label-01` (12/16) |
| Numbers at the right of a row (tokens, `+N −M`) | `code-01` (12/16) |
| The goal and the picked agent's task in the agent pane | `heading-compact-01`, wrapping, no truncation |
| An agent's prose, a handbook page | `body-01` / Markdown at 14/20 |
| A document's title (an issue, a handbook page) | `heading-03` (20/28) |
| Editor, diff, review | Plex Mono 13 px, Carbon syntax colours |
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
| 24 px | `spacing-06` | row height (`--wb-row`), the status bar, the breadcrumb |
| 32 px | `spacing-07` | bar height (`--wb-bar`): pane headers, tab strips, review file headers, the terminal strip |
| 40 px | `spacing-08` | document bars: the review bar, a screen's page bar |
| 48 px | `spacing-09` | the header, the rail's width and items |

Controls in the workbench are `sm` (32 px) or `xs` (24 px); `md` only inside modals; `lg` only in the Mobile arrangement (44 px touch targets).

### Insets

Every widget is drawn in a pane, and a pane has one inset whatever hosts it. `test/e2e/geometry.mjs` measures these rules on every widget in every host, and `design.critique` checks the first three on any page.

| Host | Pane | Side inset | Top |
| --- | --- | --- | --- |
| Classic IDE: left and right docks, the bottom panel, a floating view | the view (`.wb-view`) | 16 px | 8 px under the pane header or the tab strip |
| Classic IDE: a widget or a screen opened as an editor tab | the document (`.wb-document-page`) | 16 px | 8 px under the tab strip, or under its 40 px page bar |
| Tiling WM: a tile; Live tiles: an app opened full screen | the tile's or the app's surface | 16 px | 8 px under the tile's bar or the app bar |
| A card (the gallery, the Widgets screen, a screen's grid), a pane of a document's grid, a pane of a `Widget.split`, a panel of `Widget.tabs` | the card or the pane | 16 px | 8 px (a card's own padding) |
| Built-in screens and the Mobile arrangement | Carbon's narrow grid; a card inside it is a pane as above | 16 px | Carbon's page header |
| A live tile's face | the face | 12 px (`spacing-04`) | 12 px |

1. **Text keeps the inset.** No line of text is closer than the inset to its pane's left or right edge, and the first line sits at least 8 px under the pane's top: nothing touches the tab strip. A band (a row's background, an accordion's or a list's hairline, a table) that reaches one side edge reaches the other.
2. **One left edge.** In a column of a pane, the title, its text, fields, buttons, notifications, callouts and charts start at the inset; full-bleed blocks (rows, tables, accordions, trees, line tabs, contained lists, cards and grids of panes in a document, the composer) run from edge to edge and put their own text on that same edge, 16 px in. So a title, the first row's icon, an accordion's heading and a table's first header line up within 1 px.
3. **Labels never break inside a word.** Headings, table headers, tab labels and buttons wrap between words; a label with no room for its longest word is cut with an ellipsis and carries its whole text as a title. Body text and table cells may break a long token (a path, an id) anywhere.
4. **Gaps are steps of the scale.** A title and what follows it are a step of the spacing scale apart, 8 px in a dense pane (`spacing-03`) and 16 px on a built-in screen (`spacing-05`), never an odd value; rows touch each other; a widget's tab panel starts 8 px under its strip.

The workbench applies them with one rule (`workbench.css`, "The inset"): the pane sets `--wb-gutter`, the column at the root of its widget takes it as its padding, and full-bleed blocks take it back as a negative margin; a nested column or an embedded widget passes it on, anything else (a card, a row, a cell) starts over. A pack or a layer that adds a host gives it the same custom property instead of paddings of its own, and a new empty or first-run state drawn in a pane gets the inset for free by drawing its content as a column.

## 5. Surfaces, layers and edges

- **Chrome** (header, rail, docks, bottom panel, status bar) is `$background`. **The editor area** (tabs, editor, review, documents) is `$layer-01`, one step brighter, the way VS Code's and Zed's editors sit in their chrome. Inside it, raised parts take `$layer-02`. Never a third level.
- Regions touch and a 1 px hairline divides them: `$border-subtle-00` on chrome, `$border-subtle-01` inside a layer. Sashes are invisible until hovered (2 px `$border-interactive` after 110 ms).
- **Documents built from panes** (a screen, the Welcome screen, the handbook) are a grid of panes over the hairline colour, with no gaps: every pane in a row stretches to the row, so the hairline colour never shows as a block. A pane that is a card has a 32 px header; a pane of prose takes a 16 px inset; a list of rows stays flush.
- **Radius**: none. Carbon's square corners everywhere, including tiles, chips and toasts. The only round things are status dots and avatars.
- **Shadow**: `0 2px 6px $shadow` on what floats (the palette, menus, tooltips, toasts, floating panels, the which-key list). Nothing that is docked casts a shadow.
- **Callouts** (something waits for the person inside a pane): `$layer-01` block with a 3 px left edge in the status colour (info for a change to review, warning for a question or a consent, error for a conflict), a `label-01` line saying what waits, then the content and the decision. This is Carbon's inline-notification anatomy; we keep it square, never rounded.

## 6. Icons

Carbon icons through `x-icon` (`elements/js/icon.js` registers each glyph; add new ones there). 16 px in content, bars and the status bar; 20 px in the header; the rail draws 16 px glyphs in 48 px items. Icons are `$icon-secondary`, `$icon-primary` on hover or selection. Only status icons are coloured: `checkmark--filled` success, `error--filled` error, `warning--alt--filled` needs you, `in-progress` running (info), `circle-dash` idle or not run. A status icon at zero is `$icon-secondary` (or the idle glyph): "0 errors" is not red.

## 7. Components

### Header (48 px)
Name; project and branch menus; the command centre (`$field-01`, 30 rem at most, key chips at the right) opens the palette; then the layout menu, the review queue (the only badge in the chrome), notifications, people. Header text actions (Invite, Stop following, the menus) are `$text-secondary`, brighter on hover: never link-blue.

### Rail (48 px)
16 px glyphs, a 3 px `$border-interactive` bar on the current item, an 8 px `$support-warning` dot when something in that view needs the person. Labels are tooltips. Clicking the current item folds its dock.

### Docks and panes
A stack is a 32 px header (`heading-compact-01` title 16 px in; up to four `sm` ghost icon buttons; one overflow menu) or a 32 px tab strip, then one scroller. **One overflow menu per pane header**: a view's own menu items come first, then a divider, then the dock's (move, float, maximize). A view's own toolbar actions (its `Widget.paneBar`) are lifted into the header, never drawn as a second row.

### Rows
24 px (`--wb-row`), icon in a 16 px column, 8 px, title (`body-compact-01`, one line, ellipsis), an optional second line (`label-01`, `$text-secondary`), a fact at the right (`code-01`). Hover `$background-hover`; the picked row `$background-selected` with a 3 px `$border-interactive` inner left edge. Tree rows are Carbon's `xs` tree on `$background` tokens; labels never wrap.

### Tabs
Carbon line tabs, 32 px, flush with the top of their region, a hairline under the strip. Every editor tab carries a 16 px icon: the file's kind (`script`, `code`, `data--base`, `settings`, `document`), or the document's (board, review, screen); an unsaved file shows `circle--filled` in its place and a read-only one `view`. The selected tab is `heading-compact-01` with the 2 px accent underline.

### Buttons
Decisions are a Carbon button pair: secondary then primary, touching, at the right end of their bar (the review bar's "Ask for changes" / "Accept N files"). One primary per view. Toolbars use ghost icon buttons with tooltips naming the action and its key. Overflow menus are `kind="ghost"` with an `$icon-primary` glyph (Carbon's default `primary` kind draws the glyph white, which vanishes in g10). Content switchers are always `low-contrast`: a selected item is outlined, never a white block.

### Editor and review
The editor area is `$layer-01`; line numbers `$text-helper`, the current one `$text-primary`; change bars 3 px. The review is a document: a 40 px bar on one line (file count in 600 weight, `+N −M` in `code-01` success/error, "Change n of m" which gives way first in a narrow area, previous/next, unified/side by side, then the decision pair at the right), then every file in one scroller with a sticky 32 px `$layer-02` header (path in mono with the name in bold, status letter, `+N −M`, Viewed, open). Added and removed lines are tinted from `$support-success` / `$support-error`; collapsed runs are `$layer-02` bars in `label-01`. The bar wraps only below 36 rem.

### Agent pane
Header "Agents" with the board, threads and review-layout actions. Then the goal (title, `branch · agents · tokens of budget`, a small progress bar), the agents as rows (status icon, task, tokens or `+N −M`), the picked agent's thread (rules, steps as rows with a check, its last words in `body-01` unless they repeat a step or what waits), what waits as a callout with its decision, and **the composer pinned to the pane's foot**: it never scrolls away with the thread. The composer is a `$field-01` text area with a low-contrast Goal/Ask switcher above and an `@` and a primary send icon button below.

### Status bar (24 px)
`$background`, a hairline above, `label-01` items with 8 px padding and Carbon header-item states (hover `$background-hover`, 2 px inset focus). Left: branch, sync, problems, running agents, what needs the person; right: cursor, encoding, language, widgets, tokens, the core, the bell. A routine message shows for 8 s beside the bell and fades in 110 ms; errors stay toasts.

### Toasts
Errors (stay) and decisions that cannot wait (actionable, low contrast, "Review"); at most two; bottom right of the editor area, never over docks, tabs or menus. Routine events never toast.

### Palette
Drops from the command centre, 40 rem, no heading, `sm` rows with key chips at the right, a footer of hints. Fades and moves 4 px in 150 ms.

### Review queue (modal)
Carbon `md`/`lg` modal: a label ("Review queue · 1 of 8"), the heading, a low-contrast source filter, the body, and Carbon's footer pair. It is the one place a decision is modal; everywhere else it is a callout or a bar.

### Live tiles
A start screen of square Carbon tiles on a 4 rem grid with 4 px gaps, grouped under `heading-compact-02` group names. A tile is its kind's tint mixed 22 % into `$layer-01` (hover 32 %), its name at the bottom left in `label-01`, a square inverse badge at the bottom right, its live content at the top. Faces flip every 5 s at the larger sizes; with `prefers-reduced-motion` they do not flip. A tile opens its thing full screen under a 32 px bar.

### Tiling WM
No header and no rail: tiles split by hairlines, each with a 24 px title bar on `$background`; the focused tile has a 1 px accent edge and a 2 px accent line atop its bar; the status line carries the workspaces as tags, the current one selected with a 2 px underline.

### Mobile arrangement
Carbon's small-screen UI shell; the inbox first; every control at least 44 px; decisions in a sticky action bar; a change reads as a wrapped unified diff; g100 or g10 from the system.

## 8. Motion

Carbon's productive motion only. `fast-01` 70 ms for hover and press, `fast-02` 110 ms for toggles, chevrons, sash highlights and the status message's fade, `moderate-01` 150 ms for the palette and menus, `moderate-02` 240 ms for panels and tile moves; easing standard `cubic-bezier(0.2, 0, 0.38, 0.9)`, entrance `(0, 0, 0.38, 0.9)`, exit `(0.2, 0, 1, 0.9)`. The only perpetual animations are a running agent's status icon and live tiles' flips. Nothing moves while the person reads a diff. `prefers-reduced-motion` turns slides into fades and stops flips. Drags run at frame rate and send nothing to the core until the drop (`docs/os.md` §4.6).

## 9. States

Every interactive thing has hover, focus (2 px `$focus` inset), active, disabled (Carbon's disabled tokens, never opacity on its own), and where it applies loading (Carbon skeletons for first loads, `cds-inline-loading` for actions, a small progress bar for known work) and error (a low-contrast inline notification in place, with what to do next). A picked thing is `$background-selected` plus the accent edge.

## 10. Anti-patterns we do not ship

- A white or inverse block as a selection (Carbon's default content switcher, `$layer-selected-inverse`): use `low-contrast`.
- Link-blue text in chrome or toolbars. Blue text is a link inside prose.
- Status colour at zero ("0 need you" in yellow, "0 errors" in red), or colour without an icon and a word.
- A second toolbar row inside a pane when the pane header has room; two overflow menus side by side.
- A decision bar that wraps a primary button onto its own line.
- Gaps that show the hairline colour as a block; a card inside a pane; a tile inside a tile.
- Text flush against a region's edge; a tree label that wraps.
- A composer that scrolls out of view in a conversation pane.
- Big numbers and hero KPIs in the IDE (they belong on Live tiles' faces only); `heading-04` or larger in the workbench.
- Rounded corners, gradients, glows, glass, coloured shadows, emoji as icons.
- Routine events as toasts; more than one badge in the chrome.
- Mono type for anything that is not code, a path, a number or an identifier.

## 11. Checking

`test/e2e/layout.mjs` (all four workspaces and the Mobile arrangement) checks spacing on the scale, no sideways overflow, one scroller per axis per region, clipped text and missing icons, and the insets of §4 on every pane in front at 1440 px. `test/e2e/geometry.mjs` measures the insets of §4 on every widget in every host (`TEAIDE_WORKSPACE=classic-ide|builtin|tiled|tiles`, `TEAIDE_LAYOUT_MOBILE=1`, `GEOMETRY_THEME=g10`) and, given a folder, shoots each pane's top-left corner at 2x: look at those crops, not at downscaled full screens, to judge an edge. `workspace-pack.mjs`, `workspace-tiles.mjs`, `workspace-tiled.mjs`, `mobile.mjs`, `team.mjs` and `onboarding.mjs` take a screenshot directory; look at the shots at 1440 and 1024 in g100 and g10 and at 390 on the phone before calling a visual change done, and keep the budgets of `docs/os.md` §4.6 (measure on mains power).
