# Carbon: patterns

Carbon v11 patterns as checkable rules for the TeaIDE web shell: how components combine for forms, dialogs, empty states, notifications, loading, status, overflow, read-only and disabled states, disclosures, the global header, search, filtering, common actions, fluid styles, the text toolbar, login, data visualization and dashboards. Each rule names the `@carbon/web-components` 2.66 tag it applies to (tags were checked against `shell/node_modules/@carbon/web-components/es/components`). Component sizes and attributes live in `components.md`; this file covers how components are composed. One deliberate override: where Carbon's overflow-content page shows the native `title` browser tooltip for truncated text, TeaIDE uses Carbon's own `cds-tooltip` / `cds-definition-tooltip` / `cds-truncated-text`, because a native `title` covers the next row in dense lists and is not a Carbon component. Every section opens with a `Reference:` line naming the Carbon example whose whole composition a mock-up should copy (web-components Storybook story ids checked against the Storybook `index.json`); copy compositions only from web-components stories or carbondesignsystem.com examples, and never mix React-only examples into the web-components markup (`vendor/carbon-builder/references/result-validation.md`). Rules drawn from the vendored carbon-builder skill cite it as `vendor/carbon-builder/references/<file>.md`; its MCP-first workflow is not used.

Sources:
- https://carbondesignsystem.com/building-blocks/core/patterns/overview
- https://carbondesignsystem.com/building-blocks/core/patterns/forms
- https://carbondesignsystem.com/building-blocks/core/patterns/dialogs
- https://carbondesignsystem.com/building-blocks/core/patterns/empty-states
- https://carbondesignsystem.com/building-blocks/core/patterns/notifications
- https://carbondesignsystem.com/building-blocks/core/patterns/loading
- https://carbondesignsystem.com/building-blocks/core/patterns/status-indicators
- https://carbondesignsystem.com/building-blocks/core/patterns/overflow-content
- https://carbondesignsystem.com/building-blocks/core/patterns/read-only-states
- https://carbondesignsystem.com/building-blocks/core/patterns/disabled-states
- https://carbondesignsystem.com/building-blocks/core/patterns/disclosures
- https://carbondesignsystem.com/building-blocks/core/patterns/global-header
- https://carbondesignsystem.com/building-blocks/core/patterns/search
- https://carbondesignsystem.com/building-blocks/core/patterns/filtering
- https://carbondesignsystem.com/building-blocks/core/patterns/common-actions
- https://carbondesignsystem.com/building-blocks/core/patterns/fluid-styles
- https://carbondesignsystem.com/building-blocks/core/patterns/text-toolbar
- https://carbondesignsystem.com/building-blocks/core/patterns/login
- https://carbondesignsystem.com/building-blocks/core/components/ui-shell-header/specifications
- https://carbondesignsystem.com/building-blocks/core/components/modal/guidelines
- https://carbondesignsystem.com/building-blocks/data-visualization/overview
- https://carbondesignsystem.com/building-blocks/data-visualization/chart-anatomy
- https://carbondesignsystem.com/building-blocks/data-visualization/simple-charts
- https://carbondesignsystem.com/building-blocks/data-visualization/axes-and-labels
- https://carbondesignsystem.com/building-blocks/data-visualization/legends
- https://carbondesignsystem.com/building-blocks/data-visualization/color-palettes
- https://carbondesignsystem.com/building-blocks/data-visualization/dashboards
- https://charts.carbondesignsystem.com/
- https://web-components.carbondesignsystem.com/ (Storybook; story ids from its `index.json`)
- vendor/carbon-builder/references/implementation-guardrails.md
- vendor/carbon-builder/references/common-pitfalls.md
- vendor/carbon-builder/references/result-validation.md
- vendor/carbon-builder/references/charts-protocols.md
- vendor/carbon-builder/references/error-recovery.md
- vendor/carbon-builder/references/grid-system.md

## Forms (C-P-FORM)

Reference: https://web-components.carbondesignsystem.com/?path=/story/components-form--default (in-page composition); https://web-components.carbondesignsystem.com/?path=/story/components-modal--default for a dialog form

Applies to every group of inputs: settings panes, dialogs, side panels, dedicated pages. Anatomy: form heading, optional group headings, top-aligned labels, inputs, helper/placeholder/tooltip help, button group at the bottom.

### C-P-FORM-1 · Labels on top, short, no colon · checkable
Every input has a visible top-aligned label (Carbon offers no left-aligned labels) of one to three words in sentence case, never ending in a colon. Placeholder or helper text never replaces the label.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/forms
Check: every `cds-text-input`, `cds-textarea`, `cds-select`, `cds-dropdown`, `cds-combo-box`, `cds-multi-select`, `cds-number-input` has a non-empty `label` (or `title-text` for dropdowns); label text matches `/^[^:]+$/` and has 1-3 words; no input relies on `placeholder` alone.

### C-P-FORM-2 · One column, vertical rhythm in fixed steps · checkable
Forms are single-column; only 2-3 logically bound fields (city / state / zip) may share a row. Inputs are 40 px high by default; on dedicated pages put 32 px between inputs, in panels and modals 24 px or 16 px; section gaps step one size up (24 → 32, 32 → 40); 48 px between the last input and the button group.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/forms
Check: in the rendered DOM, inputs of one form share a single left x unless grouped in a row of at most 3; vertical gaps between consecutive fields ∈ {16, 24, 32} px and constant within one form; gap from last field to the first `cds-button` = 48 px (±1).

### C-P-FORM-3 · Buttons at the bottom, placement by context · checkable
Never pin form buttons at the top. In-page forms: buttons left-aligned, primary leftmost. Wizards and multistep forms: right-aligned, primary rightmost. Dialogs, side panels and forms in tiles: full-width button group bleeding to the bottom edge, primary on the right; if labels are too long, stack with primary at the bottom.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/forms
Check: the form's `cds-button` / `cds-button-set` is the last child in DOM order and its top y is greater than every input's bottom y; inside `cds-modal` or a side panel the primary is the last button; in an in-page form the primary is the first button.

### C-P-FORM-4 · Mark the minority: (optional) or (required) · checkable
If most fields are required, append "(optional)" only to optional labels; if most are optional, append "(required)" only to required ones. Use the same scheme across all forms of one kind in the product.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/forms
Check: within one form, label suffixes are either all "(optional)" or all "(required)", never both; the marked set is smaller than the unmarked set.

### C-P-FORM-5 · Validate on blur, server errors as inline notification · checkable
Client-side validation runs when a field loses focus and shows the message under the field via the component's `invalid` + `invalid-text`; the message disappears once the value is valid. Server-side errors after submit add a `cds-inline-notification kind="error"` at the top or bottom of the form plus field-level errors where possible.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/forms
Check: no field shows `invalid` before it has been blurred or the form submitted (test: render, focus nothing, assert zero `[invalid]`); a server error produces exactly one `cds-inline-notification[kind=error]` inside the form.

### C-P-FORM-6 · Primary button disabling and naming · review
Short server-validated forms may keep the primary disabled until requirements are met; long forms must not (error and button may not be visible together). After submit, disable the primary to prevent double submission and show `cds-inline-loading`. Label the primary with the specific task ("Create project"), never "Submit" or "OK".
Source: https://carbondesignsystem.com/building-blocks/core/patterns/forms

### C-P-FORM-7 · Choose the input by option count · checkable
Up to 5 options: radio buttons (one choice, one preselected, include "None" for a null option) or checkboxes (many), stacked vertically. More than 5 options: `cds-combo-box` (one) or `cds-multi-select` (many). A dialog form holds fewer than 5 inputs; more belongs in a side panel or page. Do not hide form fields in accordions or tabs inside dialogs or side panels.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/forms
Check: `cds-radio-button-group` and checkbox groups have ≤ 5 children; a radio group has exactly one `checked` child on render; `cds-modal` contains < 5 inputs and no `cds-accordion` / `cds-tabs`.

### C-P-FORM-8 · Help text has fixed roles · review
Helper text (below the label, always visible) holds need-to-know information and must not run longer than the field. Tooltips use the outlined information icon and hold only optional context, never essential information. Placeholders show a short anonymized format example. The first required field receives focus when the form opens, and the form is wrapped in a real `<form>`.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/forms

### C-P-FORM-9 · Page forms sit on the grid with spans per breakpoint · checkable
A dedicated-page form lives in its own `.cds--grid` (default 32 px gutter; condensed 0 px only for dense data entry), and every column sets spans for `sm`, `md` and `lg` so field widths follow the grid instead of fixed pixels. Dialog and side-panel forms use the box model and mini units instead.
Source: vendor/carbon-builder/references/grid-system.md
Check: every page-form column element carries `cds--col-sm-*`, `cds--col-md-*` and `cds--col-lg-*` classes (or `cds-column` with `sm`, `md`, `lg`); no `<cds-row>` element exists; no fixed `width: …px` on form fields outside modals and side panels.

## Dialogs (C-P-DIALOG)

Reference: https://web-components.carbondesignsystem.com/?path=/story/preview-dialog--passive-dialog, https://web-components.carbondesignsystem.com/?path=/story/preview-dialog--danger-dialog, https://web-components.carbondesignsystem.com/?path=/story/preview-dialog--non-modal, https://web-components.carbondesignsystem.com/?path=/story/components-modal--default, https://web-components.carbondesignsystem.com/?path=/story/components-modal--danger-modal, https://web-components.carbondesignsystem.com/?path=/story/components-modal--with-inline-loading

Applies to any `cds-modal` and to non-modal floating dialogs (find/replace style). Anatomy: header (optional label, title, close x), body, full-bleed action footer, overlay (modal only).

### C-P-DIALOG-1 · Pick the variant, then its buttons · checkable
Passive: no footer buttons. Transactional: secondary Cancel + one primary. Acknowledgment: a single primary. Progress: ghost Cancel on the left, secondary Previous and primary Next on the right; on the last step Next is renamed to the final action. Destructive or irreversible actions use a transactional danger modal (`cds-modal-footer-button kind="danger"`).
Source: https://carbondesignsystem.com/building-blocks/core/patterns/dialogs
Check: count `cds-modal-footer-button` per `cds-modal`: 0, 1, 2 or 3; at most one has `kind` ∈ {primary, danger}; when present it is the last button in DOM order; a 3-button non-progress footer has two `kind="secondary"`.

### C-P-DIALOG-2 · Footer geometry · checkable
Buttons are full bleed and attached to the bottom edge. One button sits on the right and spans 50 % of the dialog width; two buttons span 50 % each (Cancel left, primary right); three buttons span 25 % each, right-aligned. Cancel is always leftmost, the primary always rightmost.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/dialogs
Check: in the rendered DOM, each footer button's width / modal width ≈ 0.5 (1-2 buttons) or 0.25 (3 buttons) ±2 %; the last button's right edge equals the modal's right edge; footer bottom equals modal bottom.

### C-P-DIALOG-3 · Size to content, never a page in a modal · checkable
Use `size="xs"` or `"sm"` for short text, `"md"` (default) or `"lg"` for complex content such as a data table. Body scrolls vertically with header and footer fixed; no horizontal scroll ever. If `lg` is not enough, use a full page; never nest one modal in another.
Source: https://carbondesignsystem.com/building-blocks/core/components/modal/guidelines
Check: every `cds-modal` has an explicit `size` ∈ {xs, sm, md, lg}; at most one `cds-modal[open]` in the DOM at any time; modal body `scrollWidth <= clientWidth`; long bodies set `has-scrolling-content`.

### C-P-DIALOG-4 · Dismissal rules per variant · checkable
Passive modals close on x, Esc and click outside. Transactional, acknowledgment and progress modals close on the primary (after success), Cancel, x and Esc, but not on a click outside; Cancel discards all changes. The close x never submits data.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/dialogs
Check: every `cds-modal` that has a primary or danger footer button also has `prevent-close-on-click-outside`; no `cds-modal` sets `prevent-close` unless a submit is in flight.

### C-P-DIALOG-5 · User-initiated only; background events go to toasts · review
A dialog opens only as a direct or indirect result of a user action (clicking a button, closing a tab with unsaved work). System events not caused by the user (build finished, connection lost) use a toast notification instead. Use dialogs sparingly; repeated tasks belong on the page.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/dialogs

### C-P-DIALOG-6 · Focus in, trapped, and back · checkable
On open, focus moves to the first input or focusable element in the body (not to a footer button when inputs exist); focus stays trapped until close and then returns to the invoking element. Tab order: body elements, primary, secondary, close icon.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/dialogs
Check: after opening, `document.activeElement` (piercing shadow roots) is inside the modal body when the body has an input; after Esc, `activeElement` equals the trigger element.

### C-P-DIALOG-7 · Keep the body simple · review
Avoid links that leave the dialog, accordions and tabs that hide content, and data tables with batch actions or editing; prefer structured lists, dropdowns, tile groups or content switchers. Validate before closing: invalid entries keep the dialog open with inline errors; server failures show an inline notification inside the modal.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/dialogs

### C-P-DIALOG-8 · Loading inside a modal · checkable
If the action needs a short wait, show a loading overlay over the modal body with content disabled and the primary disabled; if it takes more than a few seconds, close and report progress elsewhere on screen.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/dialogs
Check: while a modal action is pending, the primary `cds-modal-footer-button` has `disabled` and the body contains `cds-loading` (with `overlay`) or `cds-inline-loading`.

### C-P-DIALOG-9 · Overlays stay out of the grid flow · checkable
Modals, side panels, toasts, tooltips and popovers float above the page; they are never placed as items inside grid rows or columns, where they would take space or be clipped by the column.
Source: vendor/carbon-builder/references/implementation-guardrails.md
Check: no `cds-modal`, `cds-side-panel`, toast stack container or `cds-toast-notification` has an ancestor matching `.cds--grid`, `.cds--row`, `[class*="cds--col"]` or `cds-column`.

## Empty states (C-P-EMPTY)

Reference: https://web-components.carbondesignsystem.com/?path=/story/examples-emptystate--empty-state-in-ui, https://web-components.carbondesignsystem.com/?path=/story/examples-emptystate--empty-state-pictogram

Applies wherever data can be absent: tables, lists, tiles, side panels, dashboards, full pages. Anatomy: optional image (pictogram/illustration), title, body, optional primary action (button or link in copy), optional secondary link.

### C-P-EMPTY-1 · Anatomy: title + body + one action · checkable
Every empty state has a short title (prefer a positive phrasing such as "Start by adding data assets"), a body explaining what will appear and how to fill it, and at most one primary action. A secondary action, such as documentation, is a `cds-link` below the copy. The image is optional and dropped when space is tight.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/empty-states
Check: an empty-state container has one heading element, one body paragraph, at most one `cds-button`, and secondary actions only as `cds-link`; no empty region renders with zero text.

### C-P-EMPTY-2 · Three kinds, each with its message · review
No data (first use, nothing yet): say what will be there and how to add it. User action (no search results, process finished): say why and suggest adjusting search or filters. Error management (permissions, system issue, configuration required, unsupported action): say why there is no data and the concrete next step. Never leave a dead end; never use jokes in error states.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/empty-states

### C-P-EMPTY-3 · Replace the component, do not sit inside it · checkable
An empty state replaces the element that would show data: an empty table renders no column headers, toolbar rows or pagination footer, so screen readers reach the message first. Search with no results replaces the underlying content.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/empty-states
Check: when the row count is 0, the view emits no `cds-table-head` / `cds-table-header-row` / `cds-pagination` and does emit the empty-state block.

### C-P-EMPTY-4 · Left-aligned block; small tile exception · checkable
Empty-state elements are left-aligned as one block, either with a wider left margin or with the block centered in the space. Only in a small tile is the image centered above the left-aligned text and action.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/empty-states
Check: computed `text-align` of empty-state title and body is `start`/`left`; title, body and button share the same left x (±1 px).

### C-P-EMPTY-5 · Several empty states at once: tertiary, text only · checkable
When several empty states can show together (dashboard widgets, multiple panes), their actions use `kind="tertiary"` so the screen does not gain several primaries, and repeated failures prefer text without illustrations.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/empty-states
Check: count `cds-button[kind=primary]` inside empty-state blocks on one screen; if there is more than one empty state, that count is 0.

### C-P-EMPTY-6 · Decorative images are hidden from assistive tech · checkable
Empty-state illustrations are decorative and carry no information; give them `alt=""` (preferred over `role="presentation"`).
Source: https://carbondesignsystem.com/building-blocks/core/patterns/empty-states
Check: every `img` inside an empty-state block has `alt=""`; inline SVG pictograms have `aria-hidden="true"`.

## Notifications (C-P-NOTIF)

Reference: https://web-components.carbondesignsystem.com/?path=/story/components-notifications-inline--default, https://web-components.carbondesignsystem.com/?path=/story/components-notifications-toast--default, https://web-components.carbondesignsystem.com/?path=/story/components-notifications-actionable--default, https://web-components.carbondesignsystem.com/?path=/story/components-notifications-callout--default

Applies to every message about status changes. Status: info (blue, information filled), success (green, checkmark filled), warning (yellow, warning filled), error (red, error filled). Types, from least to most disruptive: callout, inline, toast, actionable, banner, notification panel, modal.

### C-P-NOTIF-1 · Type by origin and urgency · review
Task-generated feedback about the area the user is working in uses `cds-inline-notification` placed there. System-generated messages not tied to one region use `cds-toast-notification`. Guidance shown before a task uses `cds-callout-notification`. Only critical, must-act messages use a `cds-modal`. Product-wide messages are banners; history of many system messages lives in `cds-notification-panel` behind a header action.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/notifications

### C-P-NOTIF-2 · Status maps to kind, never invented · checkable
Notification color and icon come only from `kind` ∈ {info, info-square, success, warning, warning-alt, error}; do not restyle notifications or build look-alike boxes. Callouts never use success or error (they precede the task).
Source: https://carbondesignsystem.com/building-blocks/core/patterns/notifications
Check: every notification tag has a `kind` from that set; `cds-callout-notification` has `kind` ∈ {info, info-square, warning, warning-alt}; no element outside `cds-*-notification` uses `--cds-support-*` as a background with an icon and text (look-alike).

### C-P-NOTIF-3 · Inline: near the item, short, never covering · checkable
Place inline notifications next to what they refer to (top or bottom of a form), keep the message under two lines, give a clear next step, and never overlay other content. Width follows the layout.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/notifications
Check: `cds-inline-notification` is in normal flow (computed `position` is static or relative); its subtitle renders in ≤ 2 lines (height / line-height ≤ 2).

### C-P-NOTIF-4 · Toast: top right, stacked, fixed width, three lines · checkable
Toasts slide in at the top right, newest on top; they keep their fixed width and never stretch to the content area; messages stay at three lines or fewer (drop the timestamp `caption` for the third line). A toast without an action may auto-dismiss via `timeout`; a toast with an action persists.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/notifications
Check: toasts are children of one top-right stack container; the first child is the newest; every `cds-toast-notification` has the same computed width; an actionable toast has no `timeout`.

### C-P-NOTIF-5 · Actionable: one action, two words, persists · checkable
An actionable notification carries exactly one action of at most two words: a ghost button when styled inline, a tertiary button when styled as a toast. It stays until the user acts or dismisses it. Omit the close button only when reading or acting is critical.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/notifications
Check: each `cds-actionable-notification` has one `action-button-label` (or one `cds-actionable-notification-button`) of ≤ 2 words and no `timeout`.

### C-P-NOTIF-6 · Contrast style matches priority, one style per type · checkable
High contrast (default) is for urgent or critical messages; `low-contrast` for supplemental, low-priority ones. Inline and toast may differ from each other, but all toasts in the product use one style, and all inline notifications use one style.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/notifications
Check: across the app, `cds-toast-notification[low-contrast]` count is 0 or equal to the total toast count; same for `cds-inline-notification`.

### C-P-NOTIF-7 · Callout: static guidance, sparing · review
Callouts load with the page, sit next to the action or field they inform, cannot be dismissed, and are not feedback. Avoid several on one page; drop the title when it only repeats the body.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/notifications

### C-P-NOTIF-8 · No timers on critical messages; users can limit noise · checkable
Error, warning and any critical toast never auto-dismiss (WCAG 2.2.4); provide a way to limit noncritical notifications (WCAG 2.2.3). Banners sit directly under the header, scroll with content, and only one shows at a time; only one notification modal at a time.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/notifications
Check: no `cds-toast-notification` or `cds-inline-notification` with `kind` ∈ {error, warning, warning-alt} has a `timeout` attribute.

## Loading (C-P-LOADING)

Reference: https://web-components.carbondesignsystem.com/?path=/story/components-datatable-skeleton--default, https://web-components.carbondesignsystem.com/?path=/story/components-inline-loading--ux-example, https://web-components.carbondesignsystem.com/?path=/story/components-loading--default, https://web-components.carbondesignsystem.com/?path=/story/components-progress-bar--determinate

Applies to any wait: initial page load, refetch, submit. Tools: skeleton states (`cds-skeleton-text`, `cds-skeleton-placeholder`, `cds-skeleton-icon`, `cds-table-skeleton`, `cds-*-skeleton`), `cds-loading`, `cds-inline-loading`, `cds-progress-bar`, progressive loading, Load more.

### C-P-LOADING-1 · Skeletons only for containers and data · checkable
Use skeletons for container and data components (tiles, structured lists, data tables, cards, text). Action components (buttons, inputs, checkboxes, toggles) normally need none. Never render a skeleton for a toast, overflow menu, dropdown item, modal or loader itself; content inside a modal may use skeletons.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/loading
Check: no skeleton element is a direct stand-in for `cds-modal`, `cds-toast-notification`, `cds-overflow-menu`, `cds-dropdown-item` or `cds-loading`; skeletons are replaced within a few seconds (no skeleton present after data arrives).

### C-P-LOADING-2 · Spinner vs progress · review
`cds-loading` and `cds-inline-loading` only say "busy". If the process takes more than a moment or two, show progress with `cds-progress-bar` (or a progress indicator for steps); past a few minutes, also send a notification when done.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/loading

### C-P-LOADING-3 · Full-screen vs inline loading · checkable
Use `cds-loading` with `overlay` only when the whole app is blocked (saving submitted data, an action that disables the app). When one component or action is processing, use `cds-inline-loading` next to it with `status` ∈ {inactive, active, finished, error}.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/loading
Check: at most one `cds-loading[overlay]` in the DOM; `cds-inline-loading` always has an explicit `status` and a `description`/label text.

### C-P-LOADING-4 · Progressive loading reserves space · checkable
Load the page in batches: structure and skeletons first, then images, off-screen content, interactive parts. Elements without skeletons are shown as reserved empty space of their final size, so nothing jumps.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/loading
Check: layout shift between the skeleton frame and the loaded frame is ≈ 0 (compare bounding boxes of top-level panes; CLS < 0.1).

### C-P-LOADING-5 · Announce busy and failure · checkable
Screen readers must learn that a region is loading, stuck or failed.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/loading
Check: a loading region has `aria-busy="true"` or contains `cds-loading`/`cds-inline-loading` (which render live regions); a failure renders a notification or `cds-inline-loading status="error"`.

### C-P-LOADING-6 · Long lists: Load more · review
Lists fed from a database or showing a small fraction of items extend with a "Load more" control or pagination instead of loading everything at once.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/loading

## Status indicators (C-P-STATUS)

Reference: https://web-components.carbondesignsystem.com/?path=/story/preview-status-indicators-icon-indicator--default, https://web-components.carbondesignsystem.com/?path=/story/preview-status-indicators-shape-indicator--default, https://web-components.carbondesignsystem.com/?path=/story/components-icon-button--with-badge-indicator

Applies to every status mark: agent/run/deploy states, health, priorities, unread counts, deltas. Variants and tags: icon indicator (`cds-icon-indicator`), shape indicator (`cds-shape-indicator`), badge (`cds-badge-indicator`), differential (icon + sign + label).

### C-P-STATUS-1 · Never color alone: three of four elements · checkable
A status uses at least three of symbol, shape, color and text; color is never the only cue, and indicator colors keep 3:1 against each other and the background. Use Carbon's indicator components, not hand-drawn dots.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/status-indicators
Check: every status mark is a `cds-icon-indicator` or `cds-shape-indicator` with a non-empty `label`; no bare colored `div`/`span` circle (border-radius 50 %, width ≤ 12 px, background a support color) without adjacent text.

### C-P-STATUS-2 · Fixed size and type pairings · checkable
Icon indicator: 20 px icon with 16 px type, or 16 px icon with 14 px type. Shape indicator: 16 px shape with 14 px or 12 px type (smaller pairing in dense lists).
Source: https://carbondesignsystem.com/building-blocks/core/patterns/status-indicators
Check: `cds-icon-indicator[size]` ∈ {16, 20} (default 16); `cds-shape-indicator[text-size]` ∈ {12, 14} (default 12); label font-size matches the pair.

### C-P-STATUS-3 · Kinds come from the shipped sets · checkable
Icon indicator `kind` ∈ {failed, caution-major, caution-minor, undefined, succeeded, normal, in-progress, incomplete, not-started, pending, unknown, informative}. Shape indicator `kind` ∈ {failed, critical, high, medium, low, cautious, undefined, stable, informative, incomplete, draft}. Do not reuse one shape with different colors for different meanings in one experience.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/status-indicators
Check: every `kind` attribute value is in its set.

### C-P-STATUS-4 · Left-aligned, indicator before label · checkable
In stacked lists and tables, indicators are left-aligned with their labels and placed before the text, so varying label length never shifts them.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/status-indicators
Check: in a column of indicators, all icon/shape left x are equal (±1 px); the indicator precedes its label in DOM order.

### C-P-STATUS-5 · Roll-ups use the worst status; limit the count · review
A consolidated status shows the highest-attention color of its children (green + yellow + red → red). Do not mark things that need no action; more than five or six indicators in view overwhelms. Palette meaning: red error, orange serious warning, yellow warning, green success, blue information/progress, gray draft/not started, purple outlier/undefined.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/status-indicators

### C-P-STATUS-6 · Badges: numbered only on 48 px header actions · checkable
A numbered badge (`cds-badge-indicator count=…`, capped at "999+") appears only on a 48 px `cds-header-global-action`; toolbar icon buttons use the dot badge (no `count`). Badges clear once the user acknowledges them.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/status-indicators
Check: every `cds-badge-indicator[count]` has an ancestor `cds-header-global-action`; badges elsewhere have no `count`.

### C-P-STATUS-7 · Differentials carry a sign · checkable
A delta shows "+" or "−", a caret or an arrow; color is optional, and when used, positive is green and negative red (except temperature data).
Source: https://carbondesignsystem.com/building-blocks/core/patterns/status-indicators
Check: numeric delta text matches `/^[+−-]/` or is adjacent to a caret/arrow icon.

## Overflow content (C-P-OVERFLOW)

Reference: https://web-components.carbondesignsystem.com/?path=/story/utilities-overflowhandler--default, https://web-components.carbondesignsystem.com/?path=/story/components-breadcrumb--breadcrumb-with-overflow-menu, https://web-components.carbondesignsystem.com/?path=/story/components-datatable-toolbar--with-overflow-menu

Applies to text or items that do not fit: long file paths, names, breadcrumbs, URLs, descriptions.

### C-P-OVERFLOW-1 · Where truncation is allowed · checkable
Truncate breadcrumbs, pagination, long URLs, description paragraphs and long user- or system-generated names. Never truncate page headers, titles, form labels, error or validation messages, or notifications.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/overflow-content
Check: no element with computed `text-overflow: ellipsis` is or is inside a heading `h1-h6`, `cds-*-notification`, a `label`, or an `invalid-text`/`warn-text` slot.

### C-P-OVERFLOW-2 · Pick front, mid or end truncation · review
End-line for ordinary strings and paragraphs; front-line when the text continues from an earlier location (deep paths where the end matters); mid-line when many strings share the same middle or the tail must stay visible. The ellipsis must stand for three or more hidden characters. Carbon's classes are `cds--text-truncate--end` and `cds--text-truncate--front`; mid-line needs script.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/overflow-content

### C-P-OVERFLOW-3 · Full text through a Carbon tooltip, never `title` · checkable
Truncated text must reveal its full value on hover and focus. Carbon's page shows the native browser tooltip; TeaIDE forbids `title` (it covers the next row) and uses `cds-truncated-text type="tooltip"`, `cds-definition-tooltip` or a `cds-tooltip` wrapper instead.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/overflow-content
Check: no element in the shell view has a `title` attribute; every element with `text-overflow: ellipsis` and `scrollWidth > clientWidth` sits inside `cds-tooltip`, `cds-definition-tooltip` or `cds-truncated-text`.

### C-P-OVERFLOW-4 · Bare ellipsis opens an overflow menu · checkable
When an ellipsis on its own replaces whole items (collapsed breadcrumb levels, hidden toolbar actions), it is a `cds-overflow-menu` listing the hidden items, not a tooltip.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/overflow-content
Check: a breadcrumb with collapsed levels contains `cds-overflow-menu` inside a `cds-breadcrumb-item`; no plain "…" text node acts as a control.

### C-P-OVERFLOW-5 · Show more instead of fades · checkable
For large overflow, use a "Show more" (and optional "Show less") control, or "Load more" when performance matters, instead of gradients, fades or inner scrolling.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/overflow-content
Check: no `mask-image` / `linear-gradient` fade overlay on text containers; expandable text uses `cds-truncated-text type="expand"` or a ghost `cds-button` "Show more".

## Read-only states (C-P-READONLY)

Reference: https://web-components.carbondesignsystem.com/?path=/story/components-text-input--read-only, https://web-components.carbondesignsystem.com/?path=/story/components-tag--read-only

Applies to inputs the user could edit in principle but cannot now: running process, lock held by a collaborator, missing permission. Anatomy: transparent field background, de-emphasized border, unchanged text color, signifier icons in `$icon-disabled`.

### C-P-READONLY-1 · Read-only vs disabled · review
Use read-only when the value is still meaningful and must be read (process running, locked by another user, view-only permission). Use disabled when the control is temporarily unavailable pending the user's own action. Never turn a disabled control into read-only, never use disabled for content that must be read, and never use read-only for static text that has no enabled state.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/read-only-states

### C-P-READONLY-2 · Use the component's read-only attribute · checkable
Set the component's own attribute rather than restyling: `readonly` on `cds-text-input`, `cds-textarea`, `cds-select`, `cds-checkbox`, `cds-radio-button-group`, `cds-number-input`, `cds-slider`, `cds-date-picker`; `read-only` on `cds-dropdown` and `cds-toggle`.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/read-only-states
Check: a non-editable field carries the correct attribute for its tag and does not carry `disabled`; no inline style overrides its background or border.

### C-P-READONLY-3 · Text keeps full contrast, signifiers dim · checkable
Read-only text keeps the enabled text color (at least 4.5:1). Field background becomes transparent (fluid inputs keep theirs), borders are de-emphasized, chevrons, calendar and close icons use `$icon-disabled`, and no `$interactive` color, hover state or underline remains.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/read-only-states
Check: computed color of the value text in a read-only field equals the enabled-state value color and has contrast ≥ 4.5:1 against its background.

### C-P-READONLY-4 · Navigable, not operable; arrow cursor · checkable
Read-only components stay in the tab order and are announced by screen readers, but their values cannot change. The cursor is the default arrow, not `not-allowed`.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/read-only-states
Check: read-only fields are focusable (tabIndex ≥ 0) and computed `cursor` is `default`; key presses do not change the value.

### C-P-READONLY-5 · Informative content, not instructions · review
Keep the same structure and spacing as the enabled state. Instructive text such as an empty dropdown's "Choose an option" is replaced by informative text (for example "None selected").
Source: https://carbondesignsystem.com/building-blocks/core/patterns/read-only-states

## Disabled states (C-P-DISABLED)

Reference: https://carbondesignsystem.com/building-blocks/core/patterns/disabled-states (examples under "Default disabled" and "Hidden"; no Storybook story exists)

Applies to controls blocked by unmet prerequisites. Three variations: default disabled, read-only, hidden.

### C-P-DISABLED-1 · Choose disabled, read-only or hidden · review
Default disabled: temporarily unavailable until a dependency or prerequisite is met; it never disappears. Read-only: content still matters (see C-P-READONLY). Hidden: the user lacks permission, so the control is not rendered at all and only appears when permission changes.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/disabled-states

### C-P-DISABLED-2 · Disabled look comes from the component · checkable
Disable with the component's `disabled` attribute so it uses Carbon's disabled tokens: no hover change and a `not-allowed` cursor. Do not hand-roll opacity on custom elements.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/disabled-states
Check: an element that looks disabled has the `disabled` attribute; no inline `opacity` / `pointer-events: none` on `cds-*` tags; computed cursor on disabled controls is `not-allowed`.

### C-P-DISABLED-3 · State styling never overrides Carbon internals · checkable
Disabled, read-only and selected looks come from component attributes and runtime tokens (`var(--cds-text-disabled)`, `var(--cds-icon-disabled)`, `var(--cds-border-disabled)`), never from inline `style` or selectors that reach into `.cds--*` internals or shadow parts to restyle a state. SCSS `$tokens` do not exist at runtime in web-component styles.
Source: vendor/carbon-builder/references/implementation-guardrails.md
Check: the Elm view emits no `style` attribute on `cds-*` tags for color, opacity or border; shell CSS contains no rule whose selector targets `.cds--` classes or `::part(...)` to set state colors; no literal `$` token names in runtime CSS.

### C-P-DISABLED-4 · Explain blocked primary actions · review
When a disabled control affects several items or the flow's primary action, show a `cds-inline-notification kind="warning"` that says how to enable it.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/disabled-states

### C-P-DISABLED-5 · Disabled is not focusable or announced; use read-only when it must be read · checkable
Disabled controls leave the tab order and are skipped by screen readers, so any information the user needs must not live only in a disabled control.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/disabled-states
Check: `cds-*[disabled]` is not reachable by Tab; fields whose value is shown to the user as data use read-only instead of `disabled`.

## Disclosures (C-P-DISCLOSE)

Reference: https://web-components.carbondesignsystem.com/?path=/story/components-toggletip--default, https://web-components.carbondesignsystem.com/?path=/story/components-popover--default, https://web-components.carbondesignsystem.com/?path=/story/components-combo-button--default, https://web-components.carbondesignsystem.com/?path=/story/components-menu-button--default

Applies to click-triggered popovers with content that may be interactive: profile menus, settings and filter menus, combo buttons, toggletips. Anatomy: trigger button + popover container. Tags: `cds-popover`, `cds-toggletip`, `cds-overflow-menu`, `cds-menu-button`, `cds-combo-button`, `cds-header-panel`.

### C-P-DISCLOSE-1 · Opened by click only, one at a time, no nesting · checkable
A disclosure opens only when the user clicks or presses Enter/Space on its trigger, never on hover or automatically. Only one disclosure is open on the page at once. Do not nest disclosures; fly-out submenus in a menu are the only allowed exception.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/disclosures
Check: at most one of `cds-popover[open]`, `cds-toggletip[open]`, `cds-overflow-menu[open]`, `cds-header-panel[expanded]` at any time; no `mouseenter` handler opens them; no open popover contains another popover.

### C-P-DISCLOSE-2 · Trigger and icon sizes · checkable
The trigger is a Carbon button of size `lg` 48 px, `md` 40 px or `sm` 32 px; a trigger icon is 16 px or 20 px.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/disclosures
Check: trigger computed height ∈ {32, 40, 48} px; its icon `svg` width ∈ {16, 20}.

### C-P-DISCLOSE-3 · Small: at most six columns wide · checkable
A disclosure never becomes a screen takeover; keep it at six grid columns or less and include only necessary content. Critical content or required input belongs in a modal, not a disclosure.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/disclosures
Check: open popover width ≤ 6 columns of the current grid (≤ 37.5 % of a 16-column page, ≤ 75 % of an 8-column one).

### C-P-DISCLOSE-4 · Focus, close and dismiss behavior · checkable
On open, focus goes to the first interactive element (first menu item in menus). Esc closes and returns focus to the trigger; clicking the trigger again or outside also closes. If a close x is used, it sits top-right in empty space, never inline with controls.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/disclosures
Check: after open, `activeElement` is inside the popover; after Esc, `activeElement` is the trigger and no popover is open.

### C-P-DISCLOSE-5 · Settings and filter menus apply with a button set · review
When live filtering is not feasible, settings and filter disclosures end with Reset and Apply buttons; Apply closes the menu and updates results. Keep at least 16 px between elements and do not overcrowd.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/disclosures

### C-P-DISCLOSE-6 · Combo button: text-only default action · checkable
A `cds-combo-button` shows the most common action as its text-only primary label; related actions live in its menu; neither the primary label nor the menu items carry icons.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/disclosures
Check: `cds-combo-button` has a non-empty `label` and its `cds-menu-item` children have no icon slot content.

## Global header (C-P-HEADER)

Reference: https://web-components.carbondesignsystem.com/?path=/story/components-ui-shell--header-base-w-navigation-actions-and-side-nav, https://web-components.carbondesignsystem.com/?path=/story/components-ui-shell--header-base-w-actions-switcher, https://web-components.carbondesignsystem.com/?path=/story/components-ui-shell--header-base-w-skip-to-content

Applies to the TeaIDE top bar and its panels. Anatomy: main menu (hamburger), header name, header links, sub-menus, utilities (global actions), switcher. Tags: `cds-header`, `cds-header-menu-button`, `cds-header-name`, `cds-header-nav`, `cds-header-nav-item`, `cds-header-menu`, `cds-header-global-action`, `cds-header-panel`, `cds-switcher`, `cds-side-nav`, `cds-skip-to-content`.

### C-P-HEADER-1 · 48 px header, 48 px square actions · checkable
The header is 48 px tall; the menu button and each global action are 48 × 48 px. The header is globally persistent and always in view.
Source: https://carbondesignsystem.com/building-blocks/core/components/ui-shell-header/specifications
Check: computed height of `cds-header` = 48 px; every `cds-header-global-action` and `cds-header-menu-button` is 48 × 48 px; the header stays at top 0 while content scrolls.

### C-P-HEADER-2 · Header name goes home; links stay in product · checkable
The header name only links to the product's home. Header links are product navigation: they never open a new tab or another domain. A header sub-menu label only opens its menu (on click, chevron up when open) and is never itself a link.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/global-header
Check: `cds-header-name[href]` is the app root; no `cds-header-nav-item[target=_blank]` and no external host in its `href`; `cds-header-menu` has no `href`.

### C-P-HEADER-3 · Utilities open panels, not pages · checkable
Global action icons (notifications, profile, switcher, settings) open a `cds-header-panel` or `cds-switcher`; they do not navigate directly. Each icon-only action has an accessible name.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/global-header
Check: every `cds-header-global-action` has `aria-label` (or `button-label-active`/`button-label-inactive`) and `panel-id` pointing at an existing `cds-header-panel`; none has an `href`.

### C-P-HEADER-4 · Product left, system right; narrow widths move them · review
Product links are left-justified, system links right-justified. On narrow screens product links move into the left `cds-side-nav` and system links into the right panel. Product switching uses the switcher.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/global-header

### C-P-HEADER-5 · No unbounded content in the side nav · review
The shell side nav holds a bounded set of sections; anything without an upper limit (user files, sessions, documents) goes into a drill-down page or panel, not into side-nav items. Drill-down pages show a breadcrumb above the title.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/global-header

### C-P-HEADER-6 · Skip link and labeled landmarks · checkable
The first focusable control is a "Skip to main content" link; regions use landmarks (banner, navigation, search, main), and multiple navigation landmarks each have a unique label. DOM order matches visual order.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/global-header
Check: `cds-skip-to-content` is the first focusable element and targets an existing `main` id; every `nav` / `cds-side-nav` has a distinct `aria-label`.

### C-P-HEADER-7 · Keep state and sense of place · review
Restore page state (filters, drill-down level) when the user returns, for example through the URL; warn before state is lost. The header also signals the active account and any special mode.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/global-header

### C-P-HEADER-8 · Content clears the fixed header through Carbon's shell classes · checkable
The header is `position: fixed`, so the page body must be offset by Carbon's own shell layout, not by a hand-written margin: content sits in an element with class `cds--content` after the header, which receives the 48 px block-start offset (and the side-nav inline offset of 48 px rail / 256 px expanded) from `@carbon/styles`.
Source: vendor/carbon-builder/references/common-pitfalls.md
Check: the main content element has class `cds--content` and follows `cds-header` as a sibling (or matches `div:has(.cds--header) ~ .cds--content`); no authored `margin-top`/`padding-top` of 48 px or 3rem on it; its top y equals the header's bottom y.

### C-P-HEADER-9 · Breadcrumb current page has no link · checkable
On drill-down pages the last breadcrumb item is the current page: it is marked current and carries no `href`.
Source: vendor/carbon-builder/references/implementation-guardrails.md
Check: the last `cds-breadcrumb-link` in each `cds-breadcrumb` has `is-currentpage` (or `aria-current="page"`) and no `href`; no other item has `is-currentpage`.

## Search (C-P-SEARCH)

Reference: https://web-components.carbondesignsystem.com/?path=/story/components-search--default, https://web-components.carbondesignsystem.com/?path=/story/components-search--expandable, https://web-components.carbondesignsystem.com/?path=/story/components-contained-list--with-persistent-search

Applies to global search, panel search, table search. Anatomy: optional scope filter, magnifier icon, placeholder, text field, clear x. Tags: `cds-search` (`size` xs | sm | md | lg), `cds-table-toolbar-search`, `cds-fluid-search`.

### C-P-SEARCH-1 · Pick basic, active or focused search · review
Basic: runs on Enter and routes to a results page (large, slow or unfamiliar data). Active: filters as the user types, no Go button, results in place (small data such as one page, tree or table). Focused: active results in the current scope plus an option to widen to everything.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/search

### C-P-SEARCH-2 · No visible label; icon and specific placeholder · checkable
Search fields show no visible label; the magnifier icon and a specific placeholder ("Search files and symbols") identify them. The label still exists for assistive tech via `label-text`.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/search
Check: `cds-search` has non-empty `label-text` and `placeholder`; the placeholder is not the default "Search" alone; no visible `label` element precedes it.

### C-P-SEARCH-3 · Always show the result count · checkable
Show the number of results for every search, including zero, and per scope when a scope filter exists. Zero results renders a "no results" empty state with a suggestion (adjust terms or filters), never a blank area.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/search
Check: after a query, a result-count text node exists near the field; with 0 results, the empty-state block from C-P-EMPTY-1 renders.

### C-P-SEARCH-4 · Slow searches show loading · checkable
If a search takes longer than a moment, show a loading indicator whose layout mirrors the empty state; resource-heavy searches show a `cds-progress-bar` with progress.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/search
Check: while a search request is pending, the results region contains `cds-inline-loading`, `cds-loading`, `cds-progress-bar` or skeletons.

### C-P-SEARCH-5 · Scope filter defaults to All · checkable
An optional scope dropdown allows one scope at a time and always includes an "All" (or "Any") option, selected by default.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/search
Check: a scope `cds-dropdown` next to `cds-search` has a first item "All"/"Any" and that item is the initial `value`.

### C-P-SEARCH-6 · Keyboard flow · checkable
Tab enters the field, Enter runs the query, arrow keys move through suggestions, Enter picks one and Esc leaves the suggestion list without selecting. In faceted results, focus stays on the toggled facet after results reload.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/search
Check: keyboard test: focus field, type, ArrowDown highlights the first suggestion, Esc closes the list with the typed value kept; after toggling a facet, `activeElement` is the same facet.

## Filtering (C-P-FILTER)

Reference: https://web-components.carbondesignsystem.com/?path=/story/components-datatable-filtering--default, https://web-components.carbondesignsystem.com/?path=/story/components-multi-select--filterable

Applies to narrowing any visible data set (tables, file lists, logs, galleries).

### C-P-FILTER-1 · Selection method sets the control · review
Single attribute: dropdown, inline dropdown or radio set. Several attributes: multiselect, inline multiselect or checkbox set. Several categories (size, color, price) sit vertically on the left or horizontally above the data, never inside a menu or dropdown.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/filtering

### C-P-FILTER-2 · Batch vs instant updates · review
Use batch filtering with an "Apply filters" button when the user picks across several categories or data returns slowly; use instant updates when filtering one category or expecting one selection.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/filtering

### C-P-FILTER-3 · Start all selected or all unselected · checkable
Within a category, filters start either all selected (user usually excludes a few) or all unselected (user usually wants one criterion), never a mix.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/filtering
Check: on first render, each filter category's checkboxes are all `checked` or all unchecked.

### C-P-FILTER-4 · Hidden filters show a count and a clear · checkable
When filters live in a drawer, dropdown or menu, the closed trigger shows how many filters are applied and offers clearing without reopening (for example a dismissible `cds-tag type="high-contrast"` with the count, or the multiselect's own count tag).
Source: https://carbondesignsystem.com/building-blocks/core/patterns/filtering
Check: with n > 0 applied filters, the closed trigger area contains the number n and a clear control with an accessible name.

### C-P-FILTER-5 · Clear per category and clear all · checkable
Each category can be reset to its default in one action; when several categories apply, one action clears all of them.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/filtering
Check: each category group has a clear control; with ≥ 2 categories there is one "Clear all filters" control.

## Common actions (C-P-ACTIONS)

Reference: https://web-components.carbondesignsystem.com/?path=/story/components-copy-button--default, https://web-components.carbondesignsystem.com/?path=/story/components-modal--danger-modal, https://web-components.carbondesignsystem.com/?path=/story/components-combo-button--with-danger

Applies to the standard verbs (add, cancel, clear, close, copy, delete, edit, errors, next, refresh, remove, reset) wherever they appear.

### C-P-ACTIONS-1 · Close is an icon, Cancel is a button · checkable
Close (dismiss a panel, window, menu or notification) uses the `close` icon at the top right and never a text button labelled "Close". Cancel uses a secondary button or a link and warns about any data loss.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/common-actions
Check: no `cds-button` whose text is "Close"; close controls are icon buttons with the Carbon `close` icon and an accessible name; Cancel buttons have `kind="secondary"` (or `ghost` in a progress modal) or are `cds-link`.

### C-P-ACTIONS-2 · Clear sits at the right of the field · checkable
Clear uses the `close` icon on the right side of a field, item or value; for controls with a default, clearing restores the default.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/common-actions
Check: clear icons inside input containers are right-aligned (their right edge within 16 px of the field's right edge).

### C-P-ACTIONS-3 · Copy confirms with a tooltip · checkable
Copy uses the `copy` icon and shows a "Copied" tooltip after the click; use `cds-copy-button` (or the code snippet's built-in copy) rather than a custom button.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/common-actions
Check: copy actions are `cds-copy-button` or `cds-code-snippet`; no custom button with a copy icon lacks feedback.

### C-P-ACTIONS-4 · Delete confirmation scales with impact · review
Low impact (easy to undo or recreate): delete at once. Moderate (cannot be undone, or many items): confirm in a danger modal that says what will happen. High (expensive to recreate, cascades): danger modal plus typing the resource name. Afterwards, return to the list, animate the removal and show a success notification; on failure, notify and restore.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/common-actions

### C-P-ACTIONS-5 · Remove is not delete, and stays quiet · review
Remove takes an item out of a list without destroying it; use a `subtract` icon or a non-primary button, and say whether the result is permanent. Reset reverts to the last applied values and is usually a link.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/common-actions

### C-P-ACTIONS-6 · Error copy length · checkable
Error messages explain what happened and how to recover: at most three lines in full pages and large modals, at most two lines in form fields.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/common-actions
Check: rendered `invalid-text` ≤ 2 lines; error text in modals and pages ≤ 3 lines at the container width.

### C-P-ACTIONS-7 · Action icons are real `@carbon/icons` exports · checkable
Each verb uses the Carbon icon by its exact export name, imported from `@carbon/icons/es/<name>/<size>.js`: add `add`, close and clear `close`, copy `copy`, delete `trash-can`, edit `edit`, refresh `renew`, remove `subtract`, reset `reset`, next `arrow--right`. Never guess an icon name or draw a substitute; if a name cannot be confirmed in the package, the icon is not used.
Source: vendor/carbon-builder/references/error-recovery.md
Check: every icon import path resolves to an existing file under `node_modules/@carbon/icons/es/`; action buttons contain only those icons for their verb; no inline hand-made `<svg>` paths in action buttons.

## Fluid styles (C-P-FLUID)

Reference: https://web-components.carbondesignsystem.com/?path=/story/components-fluid-components-fluidform--default, https://web-components.carbondesignsystem.com/?path=/story/components-fluid-components-fluidtextinput--default

Applies to fluid inputs (`cds-fluid-text-input`, `cds-fluid-select`, `cds-fluid-dropdown`, `cds-fluid-search`, `cds-fluid-textarea`, `cds-fluid-number-input`...), fluid forms (`cds-fluid-form`), fluid buttons and fluid containers.

### C-P-FLUID-1 · Not for productive, dense work · review
Fluid styles are for expressive or important moments in spacious layouts and simple tasks. Do not use them in hyper-productive surfaces, dense layouts, complex multi-section forms, or inside accordions; IDE panes default to the default style.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/fluid-styles

### C-P-FLUID-2 · Fluid inputs are 64 px with the label inside · checkable
Fluid inputs have a single height of 64 px with label and value inside the field, and a fluid width that hugs at least one container edge.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/fluid-styles
Check: computed height of each `cds-fluid-*` input = 64 px; its left or right edge touches its container edge.

### C-P-FLUID-3 · Stack flush, separated by a 3:1 border · checkable
Fluid components stack with 0 px gap horizontally and vertically and use condensed or narrow gutters; adjacent fluid components need a divider with 3:1 contrast. Never mix fluid and default inputs in one stack.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/fluid-styles
Check: vertical gap between consecutive `cds-fluid-*` siblings = 0 px; a `cds-fluid-form` contains no default `cds-text-input`/`cds-select`.

### C-P-FLUID-4 · Fluid buttons attach to an edge at 25/50/100 % · checkable
A fluid button's width is 25 %, 50 % or 100 % of its container and it hugs a container edge (usually the bottom); never place one mid-flow. Default inputs with fluid buttons inside a modal or side panel is the allowed hybrid. Groups of related default buttons (not ghost) should share one width.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/fluid-styles
Check: buttons whose width is a container percentage have width / container ∈ {0.25, 0.5, 1.0} ±2 % and touch the container's bottom or side edge.

## Text toolbar (C-P-TEXTBAR)

Reference: https://carbondesignsystem.com/building-blocks/core/patterns/text-toolbar (anatomy and responsive examples; no Storybook story exists)

Applies to editor toolbars above editable text (undo/redo, clipboard, formatting, paragraph, attach, link, search). Built from icon buttons, dropdowns, menus and an overflow menu.

### C-P-TEXTBAR-1 · Icon buttons with tooltips · checkable
Toolbar actions are `cds-icon-button`s (enabled, hover, focus, active, disabled states from Carbon); each shows a Carbon tooltip naming the action on hover and on focus.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/text-toolbar
Check: every toolbar control is `cds-icon-button` (or `cds-dropdown` / `cds-overflow-menu` / `cds-menu-button`) and each `cds-icon-button` has non-empty tooltip content; no `title` attribute.

### C-P-TEXTBAR-2 · One tab stop, arrow keys inside · checkable
The group has `role="toolbar"` with an accessible name; Tab enters and leaves it as one stop, Left/Right arrows move between controls, entry focus goes to the first enabled (or last focused) control; menus open with Enter and move with Up/Down.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/text-toolbar
Check: toolbar container has `role="toolbar"` and `aria-label`; exactly one child has `tabindex="0"`, the rest `-1`; ArrowRight moves `activeElement` to the next control.

### C-P-TEXTBAR-3 · Overflow when narrow; dropdowns for type choices · checkable
Typeface and size choices use the dropdown style; color and alignment open menus. When horizontal space runs out at a breakpoint, extra controls move into a `cds-overflow-menu` rather than wrapping to a second row.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/text-toolbar
Check: at 320, 672 and 1056 px widths the toolbar renders on one row (height constant) and hidden actions appear in a `cds-overflow-menu`.

### C-P-TEXTBAR-4 · Saving and search inside the text · review
Drafts save with an explicit "Save draft" button or autosave, chosen per use case. In-text search highlights matches and shows the match count in a tag in the search bar; the x clears it.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/text-toolbar

## Login (C-P-LOGIN)

Reference: https://carbondesignsystem.com/building-blocks/core/patterns/login (centered and split-screen layout examples; no Storybook story exists)

Applies to any sign-in surface (TeaIDE cloud accounts, collaborator join). Anatomy: title, optional create-account link, user ID field, progressively disclosed password, forgot link, optional remember ID, optional alternate logins, Continue button, optional help link.

### C-P-LOGIN-1 · "Log in", progressive, "Continue" · checkable
The title uses "Log in" (not "Sign in"). Ask for the user ID first with a primary "Continue"; the system then routes to SSO or shows the password step, which has a way back and a "Forgot password" link.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/login
Check: login heading text contains "Log in"; the first step renders one ID input and a primary `cds-button` "Continue" and no password field.

### C-P-LOGIN-2 · Do not leak which IDs exist · review
Do not flag an unknown ID before the password step is submitted; wrong ID and wrong password share one generic message ("Incorrect ID or password. Try again.").
Source: https://carbondesignsystem.com/building-blocks/core/patterns/login

### C-P-LOGIN-3 · Errors: inline on blur, server errors as notification · checkable
Empty or malformed fields show an inline error when they lose focus or when Continue/Log in is clicked, and clear once fixed. Server errors reload the step with the password cleared, focus on the ID field and stacked `cds-inline-notification kind="error"`.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/login
Check: after a server error, the password input value is empty, `activeElement` is the ID input and ≥ 1 `cds-inline-notification[kind=error]` is present.

### C-P-LOGIN-4 · Primary stays next to the input · checkable
With alternate logins, use default (not fluid) inputs and buttons so the primary stays directly under the ID field; never put alternate logins between the field and the primary, or at the top of the form. Keep marketing content separate from the login region.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/login
Check: in DOM and visual order, the primary `cds-button` immediately follows the ID input; alternate-login buttons come after it.

### C-P-LOGIN-5 · Landmark and keyboard · checkable
The login region is a landmark so screen readers jump straight to the fields, and the whole flow works with the keyboard.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/login
Check: the form sits inside `main` or an element with `role="region"`/`form` and an accessible name; Tab reaches ID, Continue, and links in order.

## Data visualization (C-P-DATAVIZ)

Reference: https://charts.carbondesignsystem.com/ (Carbon Charts demo site) and the live demos on https://carbondesignsystem.com/building-blocks/data-visualization/simple-charts

Applies to every chart, sparkline, meter or gauge in the shell (metrics, run timelines, usage). Anatomy of rectangular charts: title, axes, ticks, axis titles, legend, toolbar, zoom bar, graph frame, tooltip. Carbon's chart catalog covers simple (area, bar, line, scatter, donut, pie, gauge, meter, sparkline...), flow and spatial charts.

### C-P-DATAVIZ-1 · Insightful title, plain words · review
A chart title describes the main insight, not just the measure; titles, axis labels and legends use plain language without acronyms.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/chart-anatomy

### C-P-DATAVIZ-2 · Zero baseline for bars and areas · checkable
Bar and area (part-to-whole, comparison) charts start the numeric axis at 0. Line and scatter charts may crop the axis to show trends.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/axes-and-labels
Check: for bar/area chart configs, the numeric axis domain minimum is 0 (or ≤ 0 for negative data).

### C-P-DATAVIZ-3 · No interpolation over gaps; honest time axes · checkable
Never draw a line across missing data; label the start and end of the gap. Keep tick increments constant; show compression only as an axis break (sinusoidal line, 16 px; minimum 16 px on the X axis). Bold (semibold) the first label of a new day, month or year.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/axes-and-labels
Check: series with null values render as separate path segments; consecutive tick deltas on a time axis are equal.

### C-P-DATAVIZ-4 · Label directly; legend only when needed · checkable
Prefer labels on the data. A single series has no legend. Legends sit at the bottom by default (top, left or right by layout), show at most two lines before "View more", and never exceed 30 % of the chart height.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/legends
Check: charts with one series render no legend; legend height ≤ 0.3 × chart height.

### C-P-DATAVIZ-5 · Legend interactions · review
Hovering a legend item dims the other series to 30 % opacity; clicking isolates a series and marks it with a checkmark; selecting all resets. Hidden legends are discouraged; if hidden on mobile, a "View legends" control opens them.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/legends

### C-P-DATAVIZ-6 · Tooltips repeat both values · review
A chart tooltip shows the data point's value on both axes plus any relevant detail, and appears on hover and on keyboard focus of the point.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/chart-anatomy

### C-P-DATAVIZ-7 · Carbon palettes, in order · checkable
Categorical series use Carbon's categorical palette strictly in its published sequence (or a grouped palette when the count is fixed). Sequential data uses a monochromatic ramp (darkest = largest in light themes, lightest = largest in dark themes); diverging uses red-cyan for temperature and purple-teal otherwise; status uses the alert palette. Gradients never encode meaningful progression; add texture where color alone is not enough.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/color-palettes
Check: series colors equal the first n entries of the categorical palette tokens (`--cds-charts-*` / data-viz tokens) in order; no hex colors outside the palette in chart code.

### C-P-DATAVIZ-8 · Tiny slices and data access · review
In pie and donut charts, slices under 3° get a callout label; slices under 1° do not render, so the data must also be available in a table view. A KPI is a number plus a one-word description ("450 runs").
Source: https://carbondesignsystem.com/building-blocks/data-visualization/chart-anatomy

### C-P-DATAVIZ-9 · Charts come from Carbon Charts, built from an official example · checkable
Render every chart with `@carbon/charts` (1.27 is installed in `shell`; use its vanilla/HTML build, not a React wrapper) instead of hand-drawn SVG or another chart library. Start from a Carbon Charts demo variant and change only the data and options; chart types are `bar` (also for columns), `line`, `area`, `scatter`, `bubble`, `pie`, `donut`, `gauge`, `meter`, `radar`, `treemap`, `heatmap`, `combo`. Import `@carbon/charts/styles.css` once at the app entry, never through SCSS `@use`.
Source: vendor/carbon-builder/references/charts-protocols.md
Check: every chart root in the DOM has class `cds--cc--chart-wrapper`; no `<svg>` with axis ticks outside it; the charts stylesheet is imported exactly once in the entry module; no other chart package in `package.json`.

### C-P-DATAVIZ-10 · Unbuildable or truncated examples are reported, not filled in · review
If the chosen Carbon Charts variant lacks concrete data or options, pick another official variant rather than inventing missing options; never fabricate the missing part of an example and present it as Carbon's.
Source: vendor/carbon-builder/references/result-validation.md

## Dashboards (C-P-DASH)

Reference: https://carbondesignsystem.com/building-blocks/data-visualization/dashboards (presentation and exploration examples); charts from https://charts.carbondesignsystem.com/

Applies to overview and metrics screens. Two kinds: presentation (KPIs at a glance) and exploration (search, sort, filter, drill down).

### C-P-DASH-1 · Hierarchy by importance, F-pattern · review
Rank data by importance: the most important item gets the highest contrast and the largest area at the top left, and the rest follows the F reading pattern down to the least important.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/dashboards

### C-P-DASH-2 · Fewer metrics, more white space · review
Strip anything that does not help interpret the data; show non-essential information on demand. Use white space, not decoration, to separate and group.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/dashboards

### C-P-DASH-3 · One color per data set across the dashboard · checkable
A data set keeps the same color in every chart of the dashboard, and units never switch between charts (no metric/imperial mix).
Source: https://carbondesignsystem.com/building-blocks/data-visualization/dashboards
Check: a map of series name → color built from all charts on the screen has one color per name; unit suffixes for one measure are identical across charts.

### C-P-DASH-4 · Consistent chart layout · checkable
All charts share layout and spacing, and their legends sit in the same position relative to the plot.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/dashboards
Check: every chart on one dashboard has the same legend position value and equal inner padding.

### C-P-DASH-5 · Linked charts and quiet annotations · review
In exploration dashboards, filtering or zooming one chart updates related charts. Annotations mark trends, averages, peaks and valleys without covering data.
Source: https://carbondesignsystem.com/building-blocks/data-visualization/dashboards

### C-P-DASH-6 · One grid per logical group; narrow grid for tiles · checkable
The page heading, the KPI tile group, the chart group and the footer each sit in their own `.cds--grid`, so groups wrap independently. Tile and card groups use the narrow grid (16 px gutter); the default grid has 32 px; condensed (0 px) is only for dense tables. Rows that wrap get a vertical gap equal to the gutter (16 / 32 / 0 px) set with `row-gap` on the grid, not margins on columns. Headers and footers span `lg` 16.
Source: vendor/carbon-builder/references/grid-system.md
Check: tile containers have class `cds--grid--narrow`; computed `row-gap` of each grid equals its column gutter; no `margin-bottom` on column elements; a heading and a tile row never share one grid element.

### C-P-DASH-7 · Column spans for sm, md, lg that add up · checkable
Every dashboard column declares spans for `sm` (4 columns at 320 px), `md` (8 at 672 px) and `lg` (16 at 1056 px and up); spans in one row sum to the column count of that breakpoint (for example four tiles at `sm` 4 / `md` 4 / `lg` 4).
Source: vendor/carbon-builder/references/grid-system.md
Check: each column element has all three `cds--col-{sm,md,lg}-N` classes; spans per visual line sum to at most 16 (lg), 8 (md), 4 (sm); render at 320, 672 and 1056 px and assert no horizontal overflow.

### C-P-DASH-8 · Status and layers come from Carbon, not clones · checkable
KPI and status tiles use `cds-tile` with Carbon status indicators and the Carbon layer model (nesting sets the layer; do not force a level), rather than hand-built cards with custom backgrounds.
Source: vendor/carbon-builder/references/implementation-guardrails.md
Check: dashboard cards are `cds-tile` (or `cds-clickable-tile`, `cds-selectable-tile`); their background resolves to a `--cds-layer-*` token; no `cds-layer` sets `level` explicitly.
