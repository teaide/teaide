# Design: how TeaIDE applies Carbon

TeaIDE uses IBM Carbon v11 in the g100 theme. It uses the web components (`@carbon/web-components`), Carbon CSS classes from `@carbon/styles`, `@carbon/icons`, `@carbon/charts`, and the Carbon Labs empty state. This page lists the Carbon guidance the shell follows, what we apply from each page, and where it lives in the code. When a screen looks wrong, check it against this list first. Before/after screenshots are in [`design/`](design/).

## Checklist

### UI shell
Guidance: [header](https://carbondesignsystem.com/components/UI-shell-header/usage/), [left panel](https://carbondesignsystem.com/components/UI-shell-left-panel/usage/), [global header](https://carbondesignsystem.com/patterns/global-header/)

- [x] **Screens live in a persistent `cds-side-nav`, not in the header nav.** Carbon recommends the left panel above five items, and TeaIDE has 2 places plus one entry per screen widget.
  - At ≥ 1056 px the side nav is 256 px wide and the content is offset by `16rem`.
  - Below that width, `cds-header-menu-button` opens it.
  - Items carry no icons: widget screens have none, and an icon on only some items is inconsistent.
  - The built-in places (Agents, Widgets) are separated from the screens by `cds-side-nav-divider`.
- [x] **Header layout.** Name, then the command bar (`cds-search`, size lg so it matches the 48 px header), then the utility icons pushed to the right.
- [x] **Utility icons are 20 px `cds-header-global-action`s with tooltips.** From the left:
  - find a file or a command (search; Space, ⌘P, ⌘⇧P)
  - problems in open files (`error--outline`, with a badge of errors and warnings; opens the Problems pane)
  - agents (bot, with a badge for running agents)
  - tokens (meter)
  - connection (connect, or `warning--alt` when the core is lost)
  - the review queue (notification, with a badge), rightmost
- [x] **Badge indicators appear only on header icons**, as Carbon allows.

### Page structure and the 2x grid
Guidance: [2x grid](https://carbondesignsystem.com/elements/2x-grid/usage/), [spacing](https://carbondesignsystem.com/elements/spacing/overview/), [page header (`cds-page-header`)](https://web-components.carbondesignsystem.com/?path=/docs/components-page-header--overview)

- [x] **Every place starts with a `cds-page-header`** (Agents, Widgets, every screen widget). Its parts:
  - the title;
  - a body-01 description in `cds-page-header-content-text`;
  - status tags under the description;
  - page actions on the right: primary for the main action, `danger-tertiary` for destructive ones, ghost for the rest.

  A screen without its own `Widget.page` gets a header from the screen title (`Widget.page` in `shell/src/Widget.elm`).
- [x] **The page header is full-bleed**, with `full-width-grid` set. Its title starts at 32 px: the 16 px grid margin plus the 16 px gutter.
- [x] **The body sits on the narrow grid** (`cds--css-grid--narrow`, full width, 16 columns at lg). Tiles hang into the gutter, so text inside a tile lines up with the page title at 32 px. Tiles are 16 px apart, columns and rows alike.
- [x] **A `Widget.grid` is a `cds--subgrid--narrow`.** It always has 16 columns at lg, 8 at md and 4 at sm, so spans count in sixteenths wherever the grid is nested (`.w-grid` in `shell.css`).
  - At md, spans of 6 or more become 8 (full width) and smaller spans become 4.
  - At sm every span is full width.
- [x] **Tiles in a row share their height** (Carbon tile guidance: groups share height and width).
- [x] **Spacing uses only Carbon tokens**: stack scales 3, 5 and 6, and `--cds-spacing-*` in `shell.css`. No raw pixel values.

### Colour and layers
Guidance: [color usage](https://carbondesignsystem.com/elements/color/usage/)

- [x] **Layers step up on the g100 background:** `$background` (#161616) → `$layer-01` tiles (#262626) → `$layer-02` controls. Every tile and card wraps its content in `cds--layer-two`, so inputs inside a tile use field-02.
- [x] **Colour comes only from tokens**, never hex. Text tones map to `text-secondary`, `link-primary` and the `support-*` tokens.
- [x] **Status colours mean status only** (the author's mapping): blue running, gray queued, green done, magenta waiting for you, red failed.

### Typography and density
Guidance: [type sets](https://carbondesignsystem.com/elements/typography/type-sets/)

- [x] **Productive type throughout** (`cds--type-*` classes):

  | Role | Token |
  | --- | --- |
  | Card and widget titles | `heading-compact-02` |
  | Node titles and labels | `heading-compact-01` |
  | Body text | `body-compact-01` |
  | Metadata | `label-01` |
  | Keyboard hints | `helper-text-01` |
  | Paths and code | `code-02` |

- [x] **Dense controls:**
  - Tables are `size="sm"`.
  - Buttons on canvas nodes and in table cells are `sm`.
  - Page actions and form controls are `md`.
  - Modal footers use Carbon's full-bleed buttons.

### Status, tags and icons
Guidance: [status indicators](https://carbondesignsystem.com/patterns/status-indicator-pattern/), [tag](https://carbondesignsystem.com/components/tag/usage/), [icons](https://carbondesignsystem.com/elements/icons/library/)

- [x] **Status is never colour alone.** A status tag carries a 16 px Carbon icon in `cds--tag__custom-icon` plus a word:

  | State | Icon |
  | --- | --- |
  | Running | `in-progress` |
  | Queued | `pending--filled` |
  | Done | `checkmark--filled` |
  | Needs you | `warning--alt--filled` |
  | Failed | `error--filled` |

  The text glyphs `● ○ ✓ ! ×` are gone. `Widget.statusTag` renders these tags; `statusList` uses `cds-icon-indicator`.
- [x] **Tags are `sm`** and spaced 8 px apart. Integration names on widget cards are outline tags (categories, not status).
- [x] **Icons are 16 px in content and 20 px in the header.** They come only from `@carbon/icons`, through `x-icon`; a name ending in `/20` selects the 20 px glyph.

### Data tables and overflow
Guidance: [data table](https://carbondesignsystem.com/components/data-table/usage/), [overflow content](https://carbondesignsystem.com/patterns/overflow-content/)

- [x] **Tables scroll sideways inside a narrow tile** (`.w-table`) instead of spilling out of it.
- [x] **Code:**
  - Short single-line code (32 characters or fewer) is an inline snippet that never wraps.
  - Longer single-line code is a `single` snippet that scrolls.
  - Multi-line code is a `multi` snippet.
- [x] **Row actions are `sm` ghost buttons**; destructive ones are `danger-ghost`.

### Dashboards, cards and charts
Guidance: [dashboards](https://carbondesignsystem.com/data-visualization/dashboards/), [chart anatomy](https://carbondesignsystem.com/data-visualization/chart-anatomy/), [tile](https://carbondesignsystem.com/components/tile/usage/)

- [x] **`Widget.dashboard` puts each metric (`cds-big-number`) in a tile**, so a KPI row is a row of equal tiles. Cards and tiles pass through unchanged.
- [x] **A card is a Carbon tile** (`cds--tile`): title (`heading-compact-02`), body, then a footer in secondary text pinned to the bottom. The tile stretches to the height of its row.
- [x] **Charts are `@carbon/charts`** in the g100 theme, 16 rem high, with the toolbar and legend in the same place on every chart.
  - A chart inside a hidden tab waits until it has a size before drawing (`elements/js/chart.js`).
  - The gallery's charts tab used to draw at zero width.

### Empty, loading and error states
Guidance: [empty states](https://carbondesignsystem.com/patterns/empty-states-pattern/), [loading](https://carbondesignsystem.com/patterns/loading-pattern/), [notifications](https://carbondesignsystem.com/components/notification/usage/)

- [x] **Empty states** use `clabs-empty-state`, with a short positive title and the next step in the body:
  - the board with no goals: "Give the agents a goal";
  - Widgets with none;
  - the finder with no match;
  - the review queue when nothing waits.
- [x] **Loading uses skeletons, not text:**
  - a widget that is building, or waiting for its first data (`Widget.live`);
  - the portal while the file opens.
- [x] **A card below the fold reserves a static block** until it scrolls into view (`x-lazy`). An animated skeleton that nobody sees cost about 30 ms of main-thread time per 400 ms.
- [x] **Widget errors are low-contrast inline notifications inside the widget's card:**
  - a compile failure shows "The widget did not build" plus the compiler report as a multi-line snippet;
  - a runtime failure shows "The widget stopped" plus the typed reason.
- [x] **Core problems and infos are toasts** at the top right, newest first, 8 px apart, with a close button. Each has a title by kind and the message as its subtitle.

  | Kind | Used for | Toast | Auto-dismiss |
  | --- | --- | --- | --- |
  | Info | infos | info | 8 s |
  | Caution | settled or outdated items, no changes, nothing configured | warning | 8 s |
  | Error | everything else | error | never |

### Modals: review queue, command palette, file portal
Guidance: [modal](https://carbondesignsystem.com/components/modal/usage/), [list box](https://carbondesignsystem.com/components/dropdown/usage/)

- [x] **Each modal has the same parts:** a label for the context ("Review queue · 1 of 3", "Project files", "File"), the heading, then the body. Footer buttons pair secondary with primary.
- [x] **Keyboard shortcuts are listed in helper text** at the end of the body, not inside button labels.
- [x] **Palette results** use Carbon's list-box menu markup: the highlighted item follows ↑/↓, and each option is `role="option"`. A tool carries an outline tag for its integration and a green `reads` or magenta `changes` tag; its form is Carbon inputs (`cds-text-input`, `cds-select`, `cds-toggle`, `cds-textarea`) with the schema's description as helper text and `invalid-text` for a missing or malformed argument; the footer pairs Back with Run.
- [x] **A tool's result** is drawn by Auto with the shell's widget renderer inside a large modal, a skeleton while it draws and `cds-inline-loading` while the tool runs.
- [x] **The consent card** is the queue's medium modal: label "Review queue · n of m", heading "Allow integration.tool?", who asks (muted text), a low-contrast warning inline notification ("It cannot be taken back."), the integration and tool as label-01 / body pairs, then the arguments drawn by Auto on `layer-02` (a skeleton until the core answers, a multi-line code snippet if Auto cannot draw them). The footer has three buttons, as Carbon allows: danger Deny, secondary "Always for this goal" (or "for this widget"), primary Allow once.
- [x] **The merge-conflict card** names the agent, lists the files as a Carbon unordered list, and pairs secondary "Keep the goal branch" with primary "Take the agent's change".
- [x] **The portal's mode** is a tag: "Read only" with the view icon, or "Editing" with the edit icon. Unsent edits raise a warning inline notification.

### Code screen
Guidance: [tabs](https://carbondesignsystem.com/components/tabs/usage/), [content switcher](https://carbondesignsystem.com/components/content-switcher/usage/), [tree view](https://carbondesignsystem.com/components/tree-view/usage/), [notification](https://carbondesignsystem.com/components/notification/usage/)

- [x] **A page header** titled "Code", with the active file's path as the description, error and warning counts as status tags, and "Go to symbol" as a ghost page action.
- [x] **Open files are dismissable line tabs.** An unsaved file shows the 16 px `circle--filled` icon before its name, as Carbon's tabs with icons do; the close button stays Carbon's.
- [x] **The side pane is a small content switcher** over Outline (a `cds-tree-view`, size xs), References and Problems (contained lists with clickable items; problems carry `error--filled` and `warning--alt--filled`).
- [x] **A save conflict is a low-contrast inline actionable notification** above the editor, with Overwrite as its action and Reload as a ghost button.
- [x] **Rename preview and code actions are medium modals** with the files or actions as a contained list; the footer pairs Cancel with Apply.
- [x] **Debugger and git in the editor.** Breakpoints are 10 px `support-error` dots in their own gutter (hollow when unbound or pending, square when conditional); the paused line has a `support-warning` tint and arrow; the condition prompt is a `cds-text-input`. Change marks are 3 px bars in `support-success` (added) and `support-info` (modified), a `support-error` wedge for deleted lines; the inline hunk is a `layer-02` block with `sm` ghost Stage and danger-ghost Revert. Blame is `text-secondary` after the line. While paused, the page header adds a "Paused at" tag and ghost Continue, Step over, Step into, Step out and Stop.
- [x] **Editor groups** sit side by side or stacked, each with its own dismissable line tabs; the focused group has a 2 px `border-interactive` top edge when there is more than one. A changes tab is named "file ↔ HEAD" or "file ↔ Index".
- [x] **Breadcrumbs** above each editor are a `sm` `cds-breadcrumb` without a trailing slash: folders and symbols are `cds-breadcrumb-link`s (a folder opens the palette on it, a symbol moves the cursor), the file name is plain text.
- [x] **The diff editor** is `@codemirror/merge` (side by side, or inline in one editor) in Carbon tokens: `support-error` for the old side and removed text, `support-success` for the new side, 3 px change bars in the gutter. Above it, a `label-01` line says what is compared, a `sm` content switcher picks Side by side or Inline, and a ghost "Open file". Each change carries `sm` ghost Stage and danger-ghost Revert, right-aligned above it.
- [x] **Peek** is a block inside the editor, 2 px `border-interactive` above and below, on `layer-02`: a `code` title (what, path:line, n of m), ghost Open and Close, a read-only editor with the target line in `highlight`, and a `sm` `cds-contained-list` of the places when there are several.
- [x] **Sticky scroll** pins up to five enclosing lines on `layer-01` with a `border-subtle-01` bottom edge, line numbers in `text-secondary`; a pinned line is a link to itself.
- [x] **Language decorations:** inlay hints are `layer-02` pills in IBM Plex Sans 11 px `text-secondary`; semantic tokens reuse the syntax theme's colours (types, functions, properties, namespaces), parameters in italics, deprecated names struck through; the occurrences of the symbol under the cursor get `layer-selected-01` (writes also a `border-strong-01` outline).
- [x] **The side pane's Hierarchy** is a `xs` `cds-tree-view` of callers, calls, supertypes or subtypes, each node "name file:line", expanded on demand; a server that cannot answer is a low-contrast info inline notification.
- [x] **⌘/Ctrl + hover is a link only where a definition exists**, as in VS Code: the symbol takes `link-primary` with an underline and a pointer, and a `layer-02` tooltip previews the definition (path:line, then up to ten highlighted lines); a symbol without a definition stays plain, and the ordinary hover is held back while the key is down.
- [x] **Inside the editor**, tooltips, the completion list, lint marks and the find panel use Carbon tokens (layer-02, support colours for diagnostics, IBM Plex Mono); the rename prompt and the find panel are `cds-text-input`s and ghost `cds-button`s.

### Workspace views: Search, Explorer, Timeline
Guidance: [search](https://carbondesignsystem.com/components/search/usage/), [tree view](https://carbondesignsystem.com/components/tree-view/usage/), [modal](https://carbondesignsystem.com/components/modal/usage/) (danger variant), [copy button](https://carbondesignsystem.com/components/copy-button/usage/), [overflow menu](https://carbondesignsystem.com/components/overflow-menu/usage/), [color](https://carbondesignsystem.com/elements/color/usage/)

- [x] **Search is a screen with a page header**: the summary ("12 results in 3 files") as the description, Replace all (primary) and Clear results (ghost) as page actions. The query is a `md` `cds-search`; Match case, Whole word and Regular expression are `cds-checkbox`es in a row; the replacement is a `md` `cds-text-input`; include and exclude are `sm` labelled text inputs side by side.
- [x] **Results per file**: the path as a link, the count as a gray `sm` tag, an overflow menu (Replace in file, Dismiss file); then a condensed structured list, one row per match: the line number as a link, the excerpt in `code-01`, `sm` ghost Replace and Dismiss.
- [x] **Matches use tokens only**: a match on `$highlight`; a replacement shows the match struck through on `support-error` and the new text on `support-success`, both in `text-inverse`.
- [x] **Empty and failed searches**: `clabs-empty-state` "No results"; a broken expression or glob is an error inline notification; Replace all asks in a small modal.
- [x] **The Explorer is a `sm` `cds-tree-view`** with `New file` and `New folder` as ghost buttons, an overflow menu (Rename, Delete, Reveal active file, Collapse all) and two `sm` `cds-copy-button`s (path, relative path) with their tooltips.
- [x] **Git status on tree entries is colour plus a letter**, never colour alone: M and R in `support-warning`, A and U in `support-success`, D and C in `support-error`, the letter in `label-01` at the row's end; a folder with changes inside takes the warning colour.
- [x] **Naming in place** is a `sm` `cds-text-input` in the node's row; a drop target gets a 1 px `focus` outline.
- [x] **Delete is Carbon's danger modal**: `cds-modal` with `danger` and `alert`, the confirm button `kind="danger"`, Cancel secondary.
- [x] **The Timeline** is a structured list (commit subject as a link, author and date in secondary text, the hash as inline code) over the picked commit's diff in `x-diff`.

### Canvases (agents board, screen canvases)
Guidance: Carbon has no canvas component; X6 renders the canvas, and everything on it is Carbon (see `decisions.md`).

- [x] **Nodes are Carbon tiles.** Agent and goal nodes are a fixed 20 rem wide, so dagre's columns line up; heights are measured.
- [x] **A goal node** has a flag icon, a "Goal" label, the goal text and an agent count.
  - A goal that live agents run shows its tokens against its budget as a small determinate progress bar ("12,340 of 400,000 tokens"), its branch with the `branch` icon and the number of merges, and "Stop goal" as a `danger-tertiary` `sm` button with `stop--filled`.
  - An ended goal replaces Stop with a status tag: green "Done, N diffs merged", warm-gray "Stopped" or "Stopped at the budget", red for a plan that failed.
- [x] **An agent node** has its status tag, the task, a detail line and its token count.
  - The token line also counts the files it touched; a running live agent has a ghost `sm` Stop at its end.
  - A stopped agent has a warm-gray "Stopped" tag with `stop--filled` and the cause as its detail; a fault is a red "Failed" with the typed reason.
  - When it waits for consent: "Wants to call integration.tool", Allow once (tertiary) and Review (ghost). A merge conflict: "Merge conflict in …" and Review.
  - When it needs you, it also shows the question with its options as tertiary buttons.
  - For a diff, it shows Accept (tertiary) and Review (ghost).
  - The board has no primary buttons; the primary action is the page header's "Review N".
- [x] **Edges are 1 px `border-strong-01`, drawn above nodes.** Their labels are pills (`layer-accent-01` with primary text) that bridge the gap between two tiles.
- [x] **Canvas tools:**
  - a dot grid;
  - a minimap of node outlines on `layer-01`, with a `border-interactive` viewport;
  - zoom in, zoom out and fit, as ghost `sm` icon buttons with tooltips.
- [x] **Screen-canvas nodes** that are not already tiles or stickies are framed in a tile, and scroll inside it.

### Terminal
Guidance: [tabs](https://carbondesignsystem.com/components/tabs/usage/), [button](https://carbondesignsystem.com/components/button/usage/), [search](https://carbondesignsystem.com/components/search/usage/), [color](https://carbondesignsystem.com/elements/color/overview/)

- [x] **`x-terminal` tabs are contained `cds-tabs`.** A split tab is labelled with both sessions ("zsh | zsh").
- [x] **The toolbar sits on `layer-01`:** a `sm` `cds-search` to find in the output, then `sm` ghost icon buttons with tooltips: `add` (new terminal), `split-screen`, `erase` (clear, ⌘K) and `close` (end the session).
- [x] **Terminal colours come from Carbon:**
  - background, text, cursor and selection from the g100 tokens (`background`, `text-primary`, `focus`, `highlight`);
  - the 16 ANSI colours from `@carbon/colors`: gray 80/60/20, red 50/40, green 40/30, yellow 30/20, blue 40/30, magenta 40/30, cyan 40/30, white.
- [x] **Type is IBM Plex Mono at 14 px** (the `code-02` size).
- [x] **Size.** On a screen the terminal fills the page; in a widget card it is 24 rem high.

## Checking a change
- `test/e2e/gallery.mjs` checks that every kit component in the gallery is defined and drawn. It also checks that the presentational parts are Carbon CSS markup: tags with icons, tiles, cards, subgrids, lists, notifications and skeletons.
- `test/e2e/perf.mjs` holds the budgets: initial load under 1 s, switching to Widgets under 150 ms, and a widget update under 50 ms of main-thread work.
