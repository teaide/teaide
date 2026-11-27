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

`test/e2e/layout.mjs` (all four workspaces and the Mobile arrangement) checks spacing on the scale, no sideways overflow, one scroller per axis per region, clipped text and missing icons. `workspace-pack.mjs`, `workspace-tiles.mjs`, `workspace-tiled.mjs`, `mobile.mjs`, `team.mjs` and `onboarding.mjs` take a screenshot directory; look at the shots at 1440 and 1024 in g100 and g10 and at 390 on the phone before calling a visual change done, and keep the budgets of `docs/os.md` §4.6 (measure on mains power).

## 12. First run and empty states

The first screens: TeaIDE with no project (the launcher), a project before its first goal in each preset, and the empty
states the person meets before agents have done anything. Mode: Operate. The job: in a few seconds, open the right
project and give its agents a first goal, knowing what is missing (a repository, a model) and where the result will
come back (the review). Everything is IBM Carbon v11 (g100 and g10) and IBM Plex; nothing here is a new component.

Code: the launcher `shell/src/Home.elm`; the setup before the first goal `shell/src/FirstRun.elm` (drawn in the
Classic IDE's empty editor by `Code.workbench`, and with the goal composer everywhere else); the model's state
`shell/src/ModelSetup.elm`; styles `shell/www/first-run.css`; data from the core's `node` integration (`here`,
`recent`, `folders`, `clone`, `init_repository`, `suggestions`, `core/node/served.ml`).

### Principles

1. **One primary action per screen.** The launcher's is Open a folder (Carbon primary button); the setup's is the
   first step in the way (Make it a repository, else Set up a model), and Write a goal once nothing is. Everything
   else is tertiary, ghost or a row.
2. **States in words, with an icon.** A step is done (`checkmark--filled`, `$support-success`), in the way
   (`warning--alt--filled`, `$support-warning`) or still to do (`circle-dash`, `$icon-secondary`), and says so in a
   sentence. Yellow means something blocks the person, never "nothing yet".
3. **No zeros as content.** At rest the status bar keeps the branch, No problems, Agents, the model and the core;
   running, waiting, widgets and tokens appear when they are not zero, sync when the branch is ahead or behind. Live
   tiles say No goal yet, Nothing to review yet, No threads yet, No problems, No changes.
4. **Never invent.** A suggested goal quotes the repository: a failing test of the latest run, then a FIXME, TODO,
   HACK or XXX comment in a tracked file (code before tests before docs, one per file, at most three), always with
   its place (`TODO · src/sort.js:1`). No suggestion when the repository has none. Recent projects, branches, times
   and models are read from disk and the daemon; nothing is sample data.
5. **A missing piece is a step, not an error.** No repository, no first commit, no model: the setup says what is
   missing and offers the one action; a goal sent before the model is set waits in the composer with the reason.

### The launcher

`teaide` with no folder starts a core in `$TEAIDE_HOME/launcher` (no integrations) and prints an address with
`launcher=1`; the shell draws `Home.view` as the whole window. Composition, on `$background`:

| Part | What | Carbon |
| --- | --- | --- |
| Top line, 48 px | TeaIDE | `heading-compact-01`, `$text-primary` |
| Main column, `1fr` | the field; then This folder (when teaide started inside a repository), Recent | `cds-search` `lg` on `$field-01` |
| Aside, 19 rem (below the main column under 64 rem) | Start: Open a folder (primary), Clone a repository, Connect over SSH (tertiary), their keys; Model · the active project; Machines | `cds-button` `md`, full width |
| A recent project row, 48 px | folder icon, name over the folder it is in (`~/dev`, front-truncated) or what waits there (`task` icon, "1 question · 2 changes to review", then the first one's title); right: agents running (`in-progress`, `$support-info`), branch (`code-01`), when (`label-01`) in fixed tracks so they align down the list. The active row is `$background-selected` with the 3 px `$border-interactive` inner edge (section 7, Rows); a polite live region reads it out ("dream, ~/dev, 1 of 4") | `body-compact-01`, `label-01` |
| First ever (no projects) | No projects yet (`heading-03`), one sentence, then How a project works here: You give a goal, They ask when the choice is yours, You review what changed | rows with 16 px icons, no tiles |

The field understands what is typed: a project's name filters the list; a path (`/`, `~`, `./`) completes folders
(Tab completes, Enter opens); a repository URL (`https://`, `git@`, `ssh://`, `file://`, `….git`) offers to clone
it beside the latest project (the name gets -2, -3… when taken); `user@host` offers to connect over SSH. Keys:
⌘K and ⌘P focus the field, ⌘O folder, ⇧⌘G clone, ⇧⌘S SSH (each button's tooltip names its key), ↑↓ choose, Enter
open here, ⌘Enter open in a new tab, Esc clear. A project opened from the launcher replaces it in the same tab. The
field's placeholder names what it takes ("Project, folder, git URL or user@host"); how-to text is a hint line under it.

### Before the first goal

| Preset | Where | What |
| --- | --- | --- |
| Classic IDE | the empty editor area | Set up *name* for agents (`heading-03`), three steps between hairlines (Repository, Model, First goal), From this repository, four key hints (⌘I first); the repository and the model are said here only |
| Classic IDE | the agent pane | Give the agents a goal, one sentence, the composer ("What should change?") |
| Tiling WM, Live tiles, built-in screens | the goal composer | the repository step above the field, the model beside Send, the suggestions under it |
| Tiling WM | the first workspace's keys tile | Find a file, Run a command, Give the agents a goal, then the leader once and the keys after it |
| Live tiles | the start screen | faces in words for an empty project |
| Phone (Mobile arrangement) | the inbox, then the compose screen | Give the agents a goal, with Start a goal as the primary button; on the compose screen, why a goal would wait (a low-contrast inline notification) |

Keys: ⌘I gives the agent pane's composer the keyboard from anywhere (VS Code's and Cursor's chat key); the empty
editor lists ⌘I, ⌘P, ⇧⌘P, ⇧⌘F, ⌘T. The review panel before anything waits says what will: each change as a diff,
file by file, with what was checked, accepted or returned with a note.

### Tokens and type

| Surface | Type | Colour |
| --- | --- | --- |
| Launcher rows | name `body-compact-01`, path and facts `label-01`, branch `code-01` | `$text-primary`, `$text-secondary`; hover `$background-hover`, active `$background-selected` |
| Group labels | `label-01` | `$text-helper` |
| Setup title | `heading-03` (20/28) | `$text-primary` on `$layer-01` |
| Setup steps | title `heading-compact-01`, detail `body-compact-01` | detail `$text-secondary`; hairlines `$border-subtle-01` |
| Suggestions | goal `body-compact-01`, place `code-01` | `$text-primary`, `$text-secondary` |
| Model explanation, repository block | `body-compact-01`, JSON `code-01` on `$layer-02` | block on `$layer-01`, no border |
| Inline reasons | `label-01` | `$text-secondary`; a refused git step `$text-error` |

Focus is Carbon's 2 px `$focus` inside the element (rows, suggestions, buttons, the field). Contrast: every text
token above is Carbon's and passes AA on its layer in g100 and g10; placeholders carry no instructions.

### Spacing

Carbon's scale only. The launcher keeps one left edge: icons on the field's magnifier (16 px), text on the field's
text (48 px). Rows 48 px (`spacing-08`) with 8/16 px padding; 24 px (`spacing-06`) between the field and the list,
16 px between groups, 48 px (`spacing-09`) between the columns, 32 px between the aside's sections; the body starts
`clamp(24px, 12vh, 144px)` from the top. The setup column is 38 rem, 24 px between its parts, 16 px row padding.

### Motion

| Moment | Duration | Easing | Reduced motion |
| --- | --- | --- | --- |
| The launcher's body appears | 240 ms (`moderate-02`), opacity and a 4 px rise | entrance `cubic-bezier(0, 0, 0.38, 0.9)` | opacity only |
| The setup appears in the empty editor | 240 ms, the same | entrance | opacity only |
| How to set up a model unfolds | 150 ms (`moderate-01`) | entrance | opacity only |
| Row and suggestion hover | 70 ms (`fast-01`) background | standard `cubic-bezier(0.2, 0, 0.38, 0.9)` | none |

Nothing loops; loading is Carbon's skeleton (the recent list) or inline loading (Opening…, Cloning…).

### Copy

- Name the action, sentence case: Open a folder, Clone a repository, Connect over SSH, Make it a repository, Make the
  first commit, Set up a model, Write a goal. No slogans, no "AI", no exclamation marks.
- Say what will come before it comes: "When agents finish a change, it waits here as a diff…".
- A wait is a reason, not an error: a goal sent too early stays in the field under a low-contrast info notification,
  "Not sent yet · Your goal waits here until a model is set up."
- Set up a model unfolds next to the setup (focus moves to it; the control carries `aria-expanded`): the two
  `.teaide/model.json` lines with Carbon copy buttons, and whether `ANTHROPIC_API_KEY` is set where TeaIDE runs.
- Numbers only when they are not zero; counts carry their noun ("1 question · 2 changes to review").

### The model hook

`ModelSetup.decoder` reads the model as `node.here` and `node.recent` give it today (`state`, `provider`, `model`,
`command`, `script`, `key`: `not_needed`, `present` with its `variable`, `missing`), the shape `model.status` is
expected to answer. `setUpModel` in `shell/src/Main.elm` is the one function the key entry hangs on: today it
unfolds how to name a model in `.teaide/model.json`; wired to `model.configure`, it opens the provider, model and key
form. The setup's Model step and the composer's Set up a model both call it; the status bar's No model item shows
the agent pane, where they are.
