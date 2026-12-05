# Carbon: TeaIDE's surfaces

Which Carbon component, Carbon pattern or Carbon for IBM Products pattern each TeaIDE surface is, and the Carbon example
its mock-up copies. An IBM Products pattern wins over a hand composition whenever one fits; a deprecated component is
never used (`ibm-products.md` gives each status). Rule ids point into the other files of this folder. Surfaces Carbon has
no pattern for are embedded by the C-IDE rules at the end.

Storybook references: "core WC" is <https://web-components.carbondesignsystem.com/?path=/story/>, "IBM WC" the IBM
Products web-components Storybook, "React" the IBM Products React Storybook at <https://ibm-products.carbondesignsystem.com/>.

## The frame

| Surface | Carbon | Rules | Copy this |
| --- | --- | --- | --- |
| The whole window | UI shell: `cds-header`, then `main.cds--content` holding one full-width 2x Grid (`Ui.Shell.view`) | C-SHELL-1, C-P-HEADER-8, C-GRID-15, C-GRID-20 | core WC `components-ui-shell--*` (header with side nav), C-GRID-23's layouts |
| Header | UI shell header: product name left, global actions right in Carbon's order, 48 px | C-SHELL-2, C-SHELL-3, C-SHELL-4, C-P-HEADER-1..4 | core WC UI shell "header base with actions" |
| Command centre in the header | Search pattern in the header, opening a panel, not a page | C-P-SEARCH, C-P-HEADER-3 | core WC `components-search--*`, `cds-header` with search |
| The bell | Notifications panel (`cds-notification-panel`) from a header action with a badge | C-X-NOTIFPANEL, C-P-STATUS-6 | IBM WC `components-notificationpanel--default`, `--empty-state` |
| All apps, layouts, people | Header panel (`cds-header-panel`) opened by its global action; the switcher only to change product | C-SHELL-4, C-SHELL-7 | core WC UI shell header panel |
| Rail | UI shell side nav in rail mode, two levels at most, the current place marked | C-SHELL-5, C-P-HEADER-5 | core WC UI shell side nav (rail) |
| Settings | Side panel (`cds-side-panel`, `md` 480 px, from the right); a settings task with steps is a tearsheet | C-X-SIDEPANEL, C-X-TEARSHEET | IBM WC `components-sidepanel--slide-in`, `--with-action-toolbar` |
| Docks, panes, tiles of the Tiling WM | Regions of the full-width grid (condensed gutter so regions touch), each a Layer with its own scroller | C-GRID-7..9, C-GRID-14, C-COLOR (layering), C-IDE-1 | core WC `components-layer--default`; C-GRID-23 "mixed gutter modes and subgrid" |
| A pane's header bar | Table toolbar: title, ghost icon buttons with tooltips, one overflow menu | C-TABLE (toolbar), C-ICONBTN, C-OVERFLOW | core WC `components-datatable-toolbar--with-overflow-menu` |
| Status bar | No Carbon component: a C-IDE strip of `label-01` items with header-item states | C-IDE-4 | none; the header's actions are its model |
| Narrow workbench | Content switcher (`sm`, low contrast) naming the regions, one region at a time | C-SWITCH, C-GRID-21 | core WC `components-content-switcher--low-contrast` |
| Mobile arrangement | UI shell with a responsive side nav; every control `lg` 48 px | C-SHELL-6, C-COMP-9 | core WC UI shell (responsive side nav) |
| Toasts | Toast notifications, top right, stacked, at most what the person can act on | C-P-NOTIF-4, C-P-NOTIF-8 | core WC `components-notifications-toast--default` |

## Pages and documents

| Surface | Carbon | Rules | Copy this |
| --- | --- | --- | --- |
| A screen (IDE Store, Widgets, Gallery, a pack's screen) | Page header (the composable `cds-page-header`) over a 2x Grid | C-X-PAGEHEADER, C-GRID-5, C-GRID-6 | core WC `components-pageheader--content-with-contextual-actions-and-page-actions`, `--compact` |
| IDE Store's catalogue | Page header with tabs, a grid of clickable tiles or cards | C-X-PAGEHEADER, C-TILE, C-X-CARD | core WC `components-pageheader--tab-bar-with-tabs-and-tags` |
| An app's consent on install | Transactional modal with a structured list of what it asks for | C-P-DIALOG-1, C-SLIST | core WC `components-modal--default` |
| Integrations' tool list | Data table (`sm`) with a toolbar search; in a pane narrower than its columns, a structured list | C-TABLE, C-P-FILTER, C-SLIST | core WC `components-datatable-toolbar--default`, `components-datatable-filtering--default` |
| Live tiles start screen | Tiles on one grid, square cells from the aspect-ratio set | C-TILE, C-GRID-17 | C-GRID-23 "2x Grid style models" |
| First run, before the first goal | Interstitial screen (full screen, steps) | C-X-INTERSTITIAL | IBM WC `components-onboarding-interstitialscreen--full-screen` |
| Tips on a surface the person opens first | Guide banner | C-X-GUIDEBANNER | ibm-products.md, C-X-GUIDEBANNER |
| Model setup, creating a project or a pack | Create flow: narrow tearsheet with a one-column form | C-X-CREATE, C-X-TEARSHEET, C-P-FORM | core WC `components-tearsheet--narrow-tearsheet` |
| Review queue | Wide tearsheet with an influencer listing the items, the decision pair in its footer | C-X-TEARSHEET, C-BUTTON | core WC `components-tearsheet--with-influencer` |
| An Ask thread opened from the bell | Side panel (`lg`), the thread as AI chat | C-X-SIDEPANEL, C-AI-CHAT | IBM WC `components-sidepanel--slide-in` |
| Threads history | Contained list with persistent search | C-CLIST, C-P-SEARCH | core WC `components-contained-list--with-persistent-search` |
| Phones and tablets, hosts | Passive or transactional modal (`sm`) holding a structured list | C-P-DIALOG, C-SLIST | core WC `components-modal--passive-modal` |
| A page that failed to load | Full page error | C-X-FULLPAGEERROR | ibm-products.md, C-X-FULLPAGEERROR |

## Dialogs and states

| Surface | Carbon | Rules | Copy this |
| --- | --- | --- | --- |
| Invite people | Dialog pattern: transactional modal (`sm`) with a one-column form, Cancel then Invite | C-P-DIALOG-1..4, C-P-FORM-1..5, C-MODAL | core WC `components-modal--default`, `components-form--default` |
| Delete or remove something | Remove pattern: danger modal, typed confirmation when the impact is high | C-X-REMOVE, C-MODAL | core WC `components-modal--danger-modal` |
| Generate an API key, a secret | API key pattern: modal with password input, copy button and inline loading | C-X-APIKEY | ibm-products.md, C-X-APIKEY |
| A widget or pane with nothing yet | Empty state, small, replacing the component: title, body, one action | C-P-EMPTY-1..4, C-X-EMPTYSTATE | IBM WC `components-notificationpanel--empty-state`; `clabs-empty-state` `sm` |
| A widget waiting for an integration | Empty state whose action connects it; never a spinner without end | C-P-EMPTY, C-P-LOADING-5 | as above |
| A widget that failed | Inline notification (error, low contrast) with the reason and one action; the component keeps its place | C-P-NOTIF-3, C-P-NOTIF-5, C-NOTIF | core WC `components-notifications-actionable--default` |
| A widget loading | Skeleton of the component it will be (table, list, text), bounded | C-P-LOADING-1, C-P-LOADING-4, C-SKELETON | core WC `components-datatable-skeleton--default` |
| A running action | Inline loading with what it waits for, then finished or error | C-LOADING, C-P-LOADING-2 | core WC `components-inline-loading--ux-example` |
| Status of a goal, an agent, a check | Status indicator: icon and word, colour only repeating them | C-P-STATUS-1..4 | core WC `cds-icon-indicator` stories |
| Saving a file or a setting | Saving pattern: inline loading then a quiet confirmation | C-X-SAVING | ibm-products.md, C-X-SAVING |
| Read-only file or field | Read-only state: the component's own `readonly`, text at full contrast | C-P-READONLY-1..4 | patterns.md, C-P-READONLY |

## Agents (Carbon for AI)

| Surface | Carbon | Rules | Copy this |
| --- | --- | --- | --- |
| The agent pane, the conversation | AI chat on Carbon components until `@carbon/ai-chat` is installed; every agent message carries the AI label | C-AI-CHAT-1, C-AI-GEN-1, C-AI-LABEL-1..3 | ai.md, C-AI-CHAT |
| An agent's card, evidence, a staged change | Card or tile with the AI label and its explainability popover (who, from what, how sure) | C-AI-LABEL, C-AI-EXPLAIN-1..3, C-X-CARD | ai.md, C-AI-EXPLAIN |
| What waits for the person in a thread | Actionable notification (warning for a question, info for a change to review) | C-P-NOTIF-5, C-AI-GEN-1 | core WC `components-notifications-actionable--default` |
| Review of agent-written code | Diff (C-IDE) whose files carry the AI label until the person edits them; editing drops the AI styling | C-AI-REVERT-1, C-AI-REVERT-2, C-IDE-2 | ai.md, C-AI-REVERT |
| A generated widget | The widget library's Carbon patterns (`widgets.md`) plus one broad AI label on the widget's surface | C-AI-VIS-2, C-AI-PRESENCE-2 | ai.md, C-AI-VIS |
| An agent's thinking | Accordion (closed once the turn ends), marked as agent content | C-P-DISCLOSE, C-AI-GEN-3 | core WC `components-accordion--default` |

## Surfaces Carbon has no pattern for

### C-IDE-1 · An IDE surface fills one grid region · checkable
The code editor, the terminal, a diff, the node canvas, a WebGL drawing and a served preview each fill exactly one region
of the surface's 2x Grid (a column span, or a resizer panel), edge to edge, with no padding of their own outside their
content. Source: grid.md C-GRID-14, C-GRID-19; ibm-products.md C-X-RESIZER.
Check: the custom element (`x-editor`, `x-diff`, `x-terminal`, `x-canvas`, `x-drawing`) is the only child of a
`cds--css-grid-column` or `cds-resizer-panel`, and its box equals that region's box.

### C-IDE-2 · Carbon tokens inside · checkable
Inside, they take only Carbon tokens: the region's layer background, `$text-*` and `$icon-*`, `$border-subtle-*` for
rules, `$focus` for focus, `$support-*` tinted for added and removed lines, Carbon's syntax tokens for code. No hex value.
Source: color.md.
Check: computed colours inside the element resolve to `--cds-*` custom properties; the element's stylesheet has no hex.

### C-IDE-3 · Carbon type inside · checkable
Code, terminal output and diffs are IBM Plex Mono at `code-02` (14/20) in editing views and `code-01` (12/16) in gutters
and margins; everything else inside (bars, hunk headers, line numbers) is Plex Sans `label-01` or `body-compact-01`.
Source: type.md.
Check: computed font family, size and line height of lines and gutters.

### C-IDE-4 · Carbon states and controls around them · checkable
Their bars, menus, find fields and decisions are Carbon components at the region's size (`sm` in the workbench): the
find field is a search, the actions are ghost icon buttons with tooltips, the decision is a button pair, a busy state is
inline loading or a skeleton, a failure an inline notification. The status bar is a strip of `label-01` items with the
UI shell header's item states (hover, 2 px inset focus). Source: components.md C-COMP-1, C-ICONBTN, C-P-LOADING.
Check: every control inside a C-IDE region is a `cds-*` element with an explicit `size`.

### C-IDE-5 · The terminal follows the WebTerminal pattern · review
The terminal is IBM Products' WebTerminal pattern: a region (or a right side panel in slide-in mode) with its actions as
icon buttons in a header, text in `code-02`, its width on a resizer. Source: ibm-products.md C-X-WEBTERMINAL.

### C-IDE-6 · Motion and focus · checkable
Nothing inside moves on keyboard actions; scrolling is the only motion while a person reads code or a diff; focus is
Carbon's 2 px `$focus` ring inside the region. Source: icons-motion.md C-MOTION; components.md C-COMP-9.
Check: no CSS transition or animation fires on a key event inside the element; the focus outline is 2 px `--cds-focus`.
