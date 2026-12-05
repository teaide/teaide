---
name: carbon-design
description: "How TeaIDE looks: IBM Carbon v11 in the g100 theme, its tokens, type sets, spacing scale, sizes and layers, and the Widget library that draws them. Read it before writing or changing a TeaIDE widget, a workspace pack or a layer, and before critiquing one."
globs:
  - "widgets/**/*.elm"
  - "packs/**/*.elm"
  - ".teaide/workspace/**/*.elm"
---

# Carbon in TeaIDE

TeaIDE is an IDE drawn only with IBM Carbon v11, theme g100 (g10 for comparison). A widget is data: a tree of
`Widget` constructors (`core/widgets/lib/Widget.elm`) that the shell draws with Carbon components, so a widget that
uses the library gets Carbon's tokens, sizes, density and both themes without knowing them. You never write CSS,
hex colours, pixel sizes or HTML in a widget. Good TeaIDE UI reads like a tool (Zed, VS Code Modern, JetBrains new
UI), not like a dashboard of cards.

## The visual world, fixed

- **Surfaces**: chrome (rail, panels, status bar) on `$background` (#161616); the editor area and a widget's pane are
  the one `$layer-01` step; file headers and inline threads on `$layer-02`. Regions touch, divided by 1 px
  `$border-subtle` hairlines, never by 16 px gaps or nested tiles. Shadows only on floating things (menus, the
  palette, tooltips, toasts).
- **Colour budget**: neutral grays almost everywhere. The accent (`$interactive`, `$border-interactive`) marks only
  the active tab, the current rail item, the selected row, the one primary button of a view, and focus. Status is a
  16 px icon plus a word, never colour alone: running blue `RunningIcon`, queued gray `NotRunIcon`, done green
  `SuccessIcon`, needs you yellow `AttentionIcon`, failed red `FailureIcon`. Tags are for categories, gray or outline.
- **Type (productive set, IBM Plex)**: panel and pane titles `heading-compact-01` (14/18 semibold); rows and body
  `body-compact-01` (14/18); prose `body-01` (14/20); meta, counts, status bar, key chips `label-01` (12/16); code and
  diffs `code-02` (14/20); paths, hashes, branch names and numbers in tables `code-01` (12/16). No `heading-04` inside
  the IDE. Mono for code, paths and numbers that line up; sans for everything else.
- **Spacing**: only Carbon's scale, 2 4 8 12 16 24 32 40 48 64 80 96 160 px (`spacing-01` to `-13`). A label and its
  value 2; icon to text 4; items in a group 8; inside dense rows 12; container padding and the one left edge 16;
  between sections 24; between groups of sections 32. Borders 1, focus 2, change bars 3.
- **Density (dense direction)**: rows `xs` 24 px (trees, lists, tables in panes), panel headers and tabs `sm` 32 px,
  status bar 24 px, buttons in panes `sm`, `md` (40 px) only in modals and forms that are the whole page. Panels 17 rem
  wide, the agent pane 25 rem.
- **Radius**: Carbon is square. No rounded cards, no pills except Carbon's own tags.
- **Motion**: productive only: `fast-01` 70 ms hover, `fast-02` 110 ms toggles, `moderate-01` 150 ms menus,
  `moderate-02` 240 ms panels. A running thing's inline loading is the one perpetual animation.

## Building a widget

1. **Start from a pattern**, then components: `Widget.page` (a document page: title, subtitle, actions, body),
   `Widget.masterDetail`, `Widget.form`, `Widget.feed`, `Widget.timeline`, `Widget.kanban`, `Widget.dashboard` (a
   strip of KPI tiles, use sparingly), `Widget.split` (panes the person resizes). `Auto.tool` draws any tool's
   answer first; customise only what the person asked for.
2. **Carbon before anything drawn by hand**: a table, a tag, a checkbox, a progress bar, tabs and buttons are
   constructors; never draw them with characters, emoji or plain text (`reference/widgets.md`, "Carbon has a component
   for it"). A picture of a tool is not the tool.
3. **Lists that change order carry keys**: `Widget.keyed`, `Widget.keyedTable`, tree branches with ids. A positional
   list is only for static structure.
4. **Rows**: `Widget.row { icon, title, detail, meta, pick, run }` is the dense IDE row (icon, title, a second line,
   a fact at the right). Prefer it to cards of one line each. Tables: `Widget.table` / `keyedTable`, few columns, the
   identifying column first, numbers short and with units.
5. **Actions**: the pane's own actions go to `Widget.paneBar [ Widget.iconButton icon label action ]` (ghost,
   icon-only, with a tooltip); one primary `Widget.button` per view for the decision; destructive actions confirm
   with `Widget.dangerDialog`. No blue text buttons in rows; row actions are icon buttons.
6. **Every state is designed**: loading (`Widget.skeleton n` for a first load, `Widget.loading Active "Saving"` for an
   action), empty (`Widget.emptyState NoData title text [ action ]`: in a pane it is text only, one line and one
   action), error (`Widget.notification Error title text` or `Widget.callout Error label [ ... ]`), partial data, and the long
   string (a 120-character branch name, a 6-digit count). Write the copy for each.
7. **Dock-aware**: a widget never knows where it is drawn. The same tree must read in a 17 rem dock, a half-width
   pane and a full page: the shell's container queries collapse grids to one column, inset fields like text and let
   tables give up width before they scroll. So: put the most important fact first in every row, keep tables to 2–4
   columns (move the rest to the detail), avoid `Widget.grid` spans that only work wide, and never rely on a fixed
   height.
8. **Live tile faces**: every widget wraps its body in `Widget.liveTile
   { badge, faces }`: `Small` (1×1) one figure, `Medium` (2×2) the figure and one line, `Wide` (4×2) the figure and two
   or three frames, `Large` (4×4) a short list. A face says something real (the count that needs you, the last run's
   result), never a decorative icon; the badge only when something waits for the person.
9. **Words**: sentence case everywhere, verbs on buttons ("Run tests", not "OK"), an ellipsis on what opens more
   ("Rename…") and on loading ("Running…"), no exclamation marks, numbers with units, times relative and short
   ("4 min ago"). Real data only: never invented figures, names or placeholder rows.

## Carbon's rules for widgets

TeaIDE's law 0: only Carbon's components, patterns, grid and tokens, nothing free. Each constructor is one Carbon
component or pattern (`docs/design/carbon/widgets.md`); the rule ids are in `docs/design/carbon/`.

1. **Compose a known pattern, not parts** (C-COMP-5): a list of things with facts is a table or a structured list; a
   page is a page header over a grid; a settings task is a form; nothing yet is an empty state; a failure is an inline
   notification with the reason and one action (C-P-EMPTY-1, C-P-NOTIF-3).
2. **One column of fields** (C-P-FORM-1, -2): labels above, short, no colon; the submit button at the form's foot.
3. **Buttons** (C-BUTTON): at most one primary per widget; secondary only beside it; ghost for the rest; danger
   actions confirm in a danger dialog (C-X-REMOVE).
4. **Icon-only actions** carry a tooltip naming the action (C-ICONBTN-1); never a native `title`, never text as a
   button (C-COMP-4).
5. **Status is icon and word** (C-P-STATUS-1): `Widget.status` or `Widget.tag`; colour only repeats them, and a zero
   is not coloured.
6. **Tables** (C-TABLE): the identifying column first, numbers right with units, row actions as icon buttons (three or
   more go in an overflow menu).
7. **Loading is shaped and bounded** (C-P-LOADING-1, -5): a skeleton of what will come for a first load, inline loading
   that says what it waits for during an action; nothing spins forever.
8. **Truncated text shows its whole** through a Carbon tooltip, never a fade or a native tooltip (C-P-OVERFLOW-3).
9. **Agent-made content is marked** (C-AI-GEN-1): what an agent wrote or decided carries the AI label; editing it drops
   the mark (C-AI-REVERT-1).
10. **No layout of your own**: no pixel sizes, gaps or widths; the host owns the inset, the gaps and the width cap, and
    `Widget.grid` spans follow the 2x Grid's 4, 8 and 16 columns (C-GRID-3, C-GRID-6).

## Before you call it done

Shoot it (`Design.screenshot { options | widget = Just "Name" }` with `options = Design.screenshotOptions`, or the
page or file you made) at 1440×900 and in a 17 rem dock-sized
viewport (about 400×800), critique it (`Design.critique`), fix what it finds, and shoot again. Check by eye: one left
edge 16 px in; hierarchy readable in grayscale; nothing overflows sideways; at most one accent per view; status as
icon plus word; every state has copy.

References (read with `Agents.skillFile { name = "carbon-design", path = "..." }`):
- `reference/tokens.md`: the colour, layer, type, spacing, size and motion tokens with values.
- `reference/widgets.md`: the Widget library by purpose, with the constructor to reach for.
- `reference/packs.md`: workspace packs and layers: the desktop, docks, views, status bar, commands.
- `reference/review.md`: what good and bad TeaIDE UI look like, as a checklist for critique.
