# Carbon: components

These are the checkable rules for every Carbon v11 component that the TeaIDE web shell uses. For each component the file gives what it is for and not for, the exact `size` values that `@carbon/web-components` 2.66 accepts with their pixel heights, the shipped default, and numbered rules. Every rule says whether a script can decide it (**checkable**: over the Elm view source that emits `cds-*` tags and attributes, or over the rendered DOM) or whether a human or critic has to look (**review**). Each component also has a `Reference:` line naming the official Storybook story or Carbon page whose composition the mock-ups should copy, not just its parts. The tag names, attribute names, enum values and defaults were checked against the shipped package at `shell/node_modules/@carbon/web-components` (version 2.66.0: `custom-elements.json`, `es/components/*/defs.js`, and the `@carbon/styles` layout defaults). Where Carbon's docs and the shipped component disagree, both are stated. Patterns (forms, dialogs, empty states and so on) are in `patterns.md`. Grid, spacing, type, colour, icons and motion are in their own files.

Sources:
- Carbon component docs (each has usage, style and accessibility pages; the `.md` versions were read via https://carbondesignsystem.com/llms.txt): https://carbondesignsystem.com/building-blocks/core/components/ + `ui-shell-header`, `ui-shell-left-panel`, `ui-shell-right-panel`, `data-table`, `structured-list`, `contained-list`, `tabs`, `content-switcher`, `modal`, `notification`, `form`, `text-input`, `select`, `dropdown`, `search`, `button`, `menu-buttons`, `menu`, `tag`, `tooltip`, `toggletip`, `loading`, `inline-loading`, `progress-bar`, `progress-indicator`, `tile`, `accordion`, `tree-view`, `code-snippet`, `breadcrumb`, `pagination`, `checkbox`, `radio-button`, `toggle`, `number-input`, `link`, `popover` (each with `/guidelines`, `/specifications` and `/accessibility`)
- Skeleton states: https://carbondesignsystem.com/building-blocks/core/patterns/loading
- Layering and the layer component: https://carbondesignsystem.com/building-blocks/foundations/color/guidelines and https://carbondesignsystem.com/building-blocks/foundations/color/overview
- Web components Storybook (story ids checked against https://web-components.carbondesignsystem.com/index.json): https://web-components.carbondesignsystem.com/
- Shipped package: `/Users/gleb/Home/teaide/shell/node_modules/@carbon/web-components` 2.66.0 (`custom-elements.json`, `es/components/*/defs.js`, `es/components/*/*.js`) and `@carbon/styles/scss/components/*` (`layout.use('size', $default: …)`)
- Vendored Carbon skill (Apache-2.0): `vendor/carbon-builder/references/implementation-guardrails.md`, `common-pitfalls.md`, `accessibility-rules.md`, `framework-rules.md`

## Summary: tags, sizes, defaults

Heights are the component's own control height. "unset → X" means the shipped element has no default value, and `@carbon/styles` then falls back to its layout default X. A `cds--layout--size-*` class on an ancestor can still change that fallback.

| component | tag | sizes allowed (`size=` → px) | default size (shipped) |
| --- | --- | --- | --- |
| UI shell header | `cds-header` | none; fixed 48 | 48 |
| Header action | `cds-header-global-action` | do not set; 48×48 | `lg` 48 |
| Header name / nav | `cds-header-name`, `cds-header-nav`, `cds-header-nav-item`, `cds-header-menu-button` | none; full header height 48 | 48 |
| Header panel, switcher | `cds-header-panel`, `cds-switcher`, `cds-switcher-item`, `cds-switcher-divider` | none; panel 256 wide, items 32 | – |
| Side nav | `cds-side-nav`, `cds-side-nav-items`, `cds-side-nav-link`, `cds-side-nav-menu`, `cds-side-nav-menu-item`, `cds-side-nav-divider` | none; panel 256 wide, items 32; `collapse-mode` fixed / rail / responsive | `collapse-mode="responsive"` |
| Data table | `cds-table` (+ `cds-table-head`, `-header-row`, `-header-cell`, `-body`, `-row`, `-cell`, `-expanded-row`) | `xs` 24, `sm` 32, `md` 40, `lg` 48, `xl` 64 | `lg` 48 (Carbon docs call `md` the default) |
| Table toolbar | `cds-table-toolbar`, `cds-table-toolbar-content`, `cds-table-toolbar-search`, `cds-table-batch-actions` | `sm` 32, `lg` 48 (match the rows) | search `lg`, batch actions `lg` |
| Structured list | `cds-structured-list` (+ `-head`, `-header-row`, `-header-cell`, `-body`, `-row`, `-cell`) | no `size`; rows 60, or `condensed` 36 | 60 |
| Contained list | `cds-contained-list`, `cds-contained-list-item` | `sm` 32, `md` 40, `lg` 48, `xl` 64 (rows); `kind` on-page / disclosed | unset → `lg` 48; `kind="on-page"` |
| Tabs | `cds-tabs`, `cds-tab` | line: `sm` 32, `md` 40 (`lg` 48 icon-only only); `type="contained"`: `sm`, `md`, `lg`; `vertical`: adds `xl` 64 | unset → `md` 40; `type=""` (line) |
| Content switcher | `cds-content-switcher`, `cds-content-switcher-item` | `sm` 32, unset/`md` 40, `lg` 48 (`xl` deprecated) | 40 |
| Modal | `cds-modal` (+ `-header`, `-heading`, `-label`, `-close-button`, `-body`, `-body-content`, `-footer`, `-footer-button`) | `xs`, `sm`, `md`, `lg` (responsive widths) | `md`; footer buttons `lg` |
| Notification | `cds-inline-notification`, `cds-toast-notification`, `cds-actionable-notification`, `cds-callout-notification` | no size | `kind="success"` (callout `info`) |
| Form | `cds-form`, `cds-form-item`, `cds-form-group` | no size | – |
| Text input | `cds-text-input` | `xs` 24, `sm` 32, `md` 40, `lg` 48 (`xl` in enum, not in Carbon spec) | unset → `md` 40 |
| Text area | `cds-textarea` | no size; min height 40, rows | – |
| Select | `cds-select`, `cds-select-item` | `xs` 24, `sm` 32, `md` 40, `lg` 48 | unset → 40 |
| Dropdown / combo box / multiselect | `cds-dropdown`, `cds-combo-box`, `cds-multi-select` (+ `-item`) | `xs` 24, `sm` 32, `md` 40, `lg` 48 | `md` 40 |
| Search | `cds-search` | `xs` 24, `sm` 32, `md` 40, `lg` 48 | unset → `md` 40 |
| Button | `cds-button`, `cds-button-set` | `xs` 24, `sm` 32, `md` 40, `lg` 48, `xl` 64, `2xl` 80 | `lg` 48 |
| Icon button | `cds-icon-button` | `sm` 32, `md` 40, `lg` 48 | `lg` 48 |
| Overflow menu | `cds-overflow-menu`, `cds-overflow-menu-body`, `cds-overflow-menu-item` | `xs` 24, `sm` 32, `md` 40, `lg` 48 | unset → `md` 40; items `md` |
| Menu, menu button, combo button | `cds-menu`, `cds-menu-item`, `cds-menu-item-divider`, `cds-menu-button`, `cds-combo-button` | `xs` 24, `sm` 32, `md` 40, `lg` 48 | buttons `lg` 48 |
| Tag | `cds-tag`, `cds-dismissible-tag`, `cds-selectable-tag`, `cds-operational-tag` | `sm` 18, `md` 24, `lg` 32 | `md` 24; `type="gray"` |
| Tooltip | `cds-tooltip` + `cds-tooltip-content` | no size; max width 208 (one line) / 288 | `align="top"` |
| Toggletip | `cds-toggletip` | no size; max width 288 | `alignment="top"` |
| Definition tooltip | `cds-definition-tooltip` | no size; max width 176 | `align="bottom"` |
| Loading | `cds-loading` | `type` regular 88 / small 16 | regular 88 |
| Inline loading | `cds-inline-loading` | no size (16 icon) | `status="active"` |
| Skeleton | `cds-skeleton-text`, `cds-skeleton-placeholder`, `cds-skeleton-icon`, `cds-*-skeleton` | same as the component it stands for | – |
| Progress bar | `cds-progress-bar` | `size` big 8 / small 4 | `big` |
| Progress indicator | `cds-progress-indicator`, `cds-progress-step` | no size; `vertical` | horizontal |
| Tile | `cds-tile`, `cds-clickable-tile`, `cds-selectable-tile`, `cds-radio-tile` in `cds-tile-group`, `cds-expandable-tile` | no size; minimum 2:1 | – |
| Accordion | `cds-accordion`, `cds-accordion-item` | `sm` 32, `md` 40, `lg` 48 | `md` 40 |
| Tree view | `cds-tree-view`, `cds-tree-node` | `xs` 24, `sm` 32 | `sm` 32 |
| Code snippet | `cds-code-snippet` | `type` inline / single / multi | `single` |
| Breadcrumb | `cds-breadcrumb`, `cds-breadcrumb-item`, `cds-breadcrumb-link`, `cds-breadcrumb-overflow-menu` | `sm` 16, `md` 18 (line height) | `md` |
| Pagination | `cds-pagination` / `cds-pagination-nav` | `xs` 24, `sm` 32, `md` 40, `lg` 48 / nav `sm`, `md`, `lg` | `md` 40 / nav `lg` 48 (Carbon docs say `md`) |
| Checkbox | `cds-checkbox`, `cds-checkbox-group` | no size; box 16 | – |
| Radio button | `cds-radio-button`, `cds-radio-button-group` | no size | – |
| Toggle | `cds-toggle` | unset (default) 24, `sm` 16 | 24 |
| Number input | `cds-number-input` | `sm` 32, `md` 40, `lg` 48 | unset → 40 |
| Link | `cds-link` | `sm` 16, `md` 18, `lg` 22 (line height) | `md` |
| Popover | `cds-popover` + `cds-popover-content` | no size; max width 352 | `caret` on |
| Layer | `cds-layer` | `level` 0–2 | 0 |

## C-COMP · General rules for every component

### C-COMP-1 · Set every size explicitly · checkable
Every tag in the summary table that has a `size` attribute carries one in the view source, even when the wanted value happens to be the default. The shipped defaults are not uniform: buttons, icon buttons, header actions, menu and combo buttons, data tables, table search, batch actions and pagination nav all ship at 48 px. Inputs, dropdowns, search, overflow menus, tabs and accordions fall back to 40 px, tags to 24 px and tree nodes to 32 px. A missing size therefore produces mixed heights.
Source: `@carbon/web-components` 2.66 `custom-elements.json` (defaults); `@carbon/styles/scss/components/button/_button.scss` (`$default: 'lg'`), `text-input/_text-input.scss` (`$default: 'md'`)
Check: in the Elm view, every `node "cds-…"` whose tag is listed with sizes has an `attribute "size"`; in the DOM, `document.querySelectorAll(sizedTags.join(','))` filtered by `!el.hasAttribute('size')` returns 0.

### C-COMP-2 · One control height per row · checkable
Interactive controls placed side by side in one row (a toolbar, a filter bar, a form row) share one height. Carbon pairs `sm` buttons with 32 px inputs and `md` buttons with 40 px inputs, and asks for one field height across a page.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Button sizes); https://carbondesignsystem.com/building-blocks/core/components/dropdown/guidelines (Sizing)
Check: in the rendered DOM, for each flex/grid row container, the `getBoundingClientRect().height` of its direct interactive `cds-*` children is equal (±0.5 px).

### C-COMP-3 · Never rely on the layout context for size · checkable
`@carbon/styles` resolves an unset size from the nearest `cds--layout--size-*` ancestor class. Moving a control into another container can therefore silently change its height. TeaIDE never uses those context classes, and it relies on explicit `size` (C-COMP-1) instead.
Source: `@carbon/styles/scss/components/*/_*.scss` (`layout.use('size', $default: …)`)
Check: source and DOM contain no `cds--layout--size-` or `cds--layout--density-` class on wrapper elements.

### C-COMP-4 · No native `title` tooltips anywhere · checkable
No element carries an HTML `title` attribute, and that includes `cds-*` hosts. Browser tooltips are not Carbon components. They appear after a long delay, cannot be styled with tokens, and in dense lists they cover the next row. Use `cds-tooltip`, `cds-toggletip` or `cds-definition-tooltip` instead. For truncated text, use the shipped `cds-truncated-text` (`type="tooltip"`, `lines`), which shows the full value in a Carbon tooltip. Carbon's docs still accept a browser tooltip for truncated tag, menu item, vertical tab, content-switcher and tree-node labels, but each of those pages also shows a Carbon tooltip for keyboard focus. TeaIDE uses that Carbon tooltip for both mouse and keyboard, which is a constraint stricter than Carbon. Watch out: several shipped elements map `title` to a host attribute, so writing `title=` on them creates a browser tooltip. The affected tags are `cds-inline-notification`, `cds-toast-notification`, `cds-actionable-notification`, `cds-callout-notification`, `cds-accordion-item`, `cds-checkbox`, `cds-toggle`, `cds-side-nav-link`, `cds-side-nav-menu`, `cds-header-nav-item` and `cds-dismissible-tag`. Pass the text as a `slot="title"` child where the tag has one (notifications, accordion item), or set it as a JS property (`Html.Attributes.property "title"`), never as an attribute.
Source: https://carbondesignsystem.com/building-blocks/core/components/tag/guidelines (Overflow content); `es/components/notification/inline-notification.js`, `accordion/accordion-item.js` (`property({ attribute: "title" })`)
Check: DOM `document.querySelectorAll('[title]').length === 0`, including inside open shadow roots; source has no `attribute "title"` and no `Html.Attributes.title`.

### C-COMP-5 · No free components · checkable
Every interactive or structural UI element is a `cds-*` element or Carbon markup from `@carbon/styles` (`cds--*` classes on the documented HTML). A `div` with a click handler, a hand-built card, list, pill or menu, or a re-drawn chip is not allowed when a Carbon component covers the job. If the needed Carbon package is missing, add it rather than cloning the component.
Source: `vendor/carbon-builder/references/implementation-guardrails.md` (§3 Package and dependency rules); `vendor/carbon-builder/references/accessibility-rules.md` (Non-interactive elements with click handlers)
Check: source: every `Html.Events.onClick` sits on a `cds-*` node, a native `button`/`a` with a `cds--` class, or an allow-listed host; DOM: no `div`/`span` with `onclick` or `role="button"` outside Carbon shadow roots.

### C-COMP-6 · Do not restyle Carbon internals · checkable
App CSS does not target Carbon's internal classes or shadow parts to change colour, size or spacing. When CSS is needed around components it uses runtime tokens (`var(--cds-spacing-05)`, `var(--cds-layer-01)`). SCSS variables like `$spacing-05` are undefined at runtime in a web-components app, and hard-coded hex, rgb or px values bypass the themes.
Source: `vendor/carbon-builder/references/implementation-guardrails.md` (§5 Styling and theming discipline); `vendor/carbon-builder/references/common-pitfalls.md` (Web Components styling 5)
Check: app stylesheets contain no selector matching `.cds--` or `::part(`, no `#[0-9a-f]{3,8}` or `rgb(` colour literal, and no `$spacing-`/`$layer` token outside `.scss` sources.

### C-COMP-7 · Do not add ARIA that Carbon already provides · checkable
Do not add `role="dialog"` to `cds-modal`, `role="alert"` around notifications, a second `nav` around `cds-side-nav` or `cds-breadcrumb`, or a manual `aria-current` or `aria-sort`. Duplicate roles break screen-reader announcements. An `aria-label` on a control with visible text must contain that text (WCAG 2.5.3).
Source: `vendor/carbon-builder/references/accessibility-rules.md` (Carbon handles this for you; ARIA use sparingly)
Check: source: no `attribute "role"` on `cds-*` nodes and no `nav` wrapping `cds-side-nav`/`cds-breadcrumb`; DOM: for elements with both text and `aria-label`, the label includes the text.

### C-COMP-8 · Theme class on the body · checkable
The document `body` carries exactly one Carbon theme class (`cds--white`, `cds--g10`, `cds--g90` or `cds--g100`), and Carbon styles load before the component modules.
Source: `vendor/carbon-builder/references/implementation-guardrails.md` (§7 Web Components project setup checklist)
Check: DOM `document.body.classList` has exactly one of the four theme classes.

### C-COMP-9 · Interactive targets are at least 24×24 · checkable
Every clickable target renders at least 24×24 px (WCAG 2.5.8). At 24 px, `xs` controls are the floor, so there are no smaller custom hit areas.
Source: `vendor/carbon-builder/references/accessibility-rules.md` (Target size, 2.5.8)
Check: DOM: every focusable element's bounding box is ≥ 24×24 px.

## C-SHELL · UI shell (header, header panel, side nav, switcher)

Use for: the product frame, meaning one header across the top, an optional left side nav for product navigation, and right header panels for global utilities. Not for: in-page navigation (use tabs) or a third navigation level.
Sizes: header 48 px high (`cds-header`, no size attribute). Header actions are 48×48 (`cds-header-global-action`; do not set `size`). Side nav and header panels are 256 px wide with 32 px items. Side nav `collapse-mode="fixed" | "rail" | "responsive"` (default `responsive`).
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-ui-shell--header-base-w-navigation-actions-and-side-nav (shell frame); https://web-components.carbondesignsystem.com/?path=/story/components-ui-shell--header-base-w-actions-switcher (utilities + switcher); https://web-components.carbondesignsystem.com/?path=/story/components-ui-shell--side-nav-rail-w-header (rail)

### C-SHELL-1 · One fixed 48 px header, content offset by Carbon · checkable
There is exactly one `cds-header`, and it renders 48 px high, spans the full viewport width and stays on top. Page content is pushed below it by Carbon's content offset (the `cds--content` container, 48 px top padding). A hand-tuned `margin-top` is not allowed.
Source: https://carbondesignsystem.com/building-blocks/core/components/ui-shell-header/specifications; `vendor/carbon-builder/references/common-pitfalls.md` (UIShell layout 11)
Check: DOM: one `cds-header`, computed height 48 px, width = viewport; no element styled `margin-top: 48px`/`3rem` as an offset.

### C-SHELL-2 · Header order runs from product to global · review
Left to right the header goes: hamburger (only when a collapsible side nav exists), header name, product links and menus, then the utilities. Left items concern the product and the far right is the most global. Header link labels are nouns, not verbs.
Source: https://carbondesignsystem.com/building-blocks/core/components/ui-shell-header/guidelines (Anatomy)

### C-SHELL-3 · Utilities sit flush right in a fixed order · checkable
Header action icons are right-aligned with no gaps between them. Search is the leftmost utility so it can expand without moving the others. Help is 4th from the right, notifications 3rd, account 2nd, and the switcher is always the rightmost with its own Switcher icon. Nothing goes to the right of the switcher.
Source: https://carbondesignsystem.com/building-blocks/core/components/ui-shell-header/guidelines (Placement); https://carbondesignsystem.com/building-blocks/core/components/ui-shell-right-panel/guidelines (Switcher)
Check: DOM: consecutive `cds-header-global-action` boxes touch (`next.left - prev.right === 0`); the last one in the header controls the panel containing `cds-switcher`.

### C-SHELL-4 · Header actions are labelled icon buttons that own one panel · checkable
Each `cds-header-global-action` has a 20 px icon, a `tooltip-text` naming the utility, and a `panel-id` pointing at its `cds-header-panel`. Only one header panel is expanded at a time, and it floats over the content, flush right and full height. Panel items have no selected state.
Source: https://carbondesignsystem.com/building-blocks/core/components/ui-shell-right-panel/guidelines (Expansion, Selected state); https://carbondesignsystem.com/building-blocks/core/components/ui-shell-right-panel/specifications
Check: source: each `cds-header-global-action` has non-empty `tooltip-text` (or `aria-label`) and `panel-id`; DOM: count of `cds-header-panel[expanded]` ≤ 1.

### C-SHELL-5 · Side nav: two levels, 32 px items, current page marked · checkable
Use the left panel when there are more than five secondary destinations or frequent switching between them. Links and sub-menus may mix, but there is no third level (use tabs in the page instead). Items are 32 px high in a 256 px panel, and the active link carries `active`, which Carbon renders as `aria-current="page"`. Do not use the `large` item variant in the IDE.
Source: https://carbondesignsystem.com/building-blocks/core/components/ui-shell-left-panel/guidelines (Behavior); https://carbondesignsystem.com/building-blocks/core/components/ui-shell-left-panel/specifications; https://carbondesignsystem.com/building-blocks/core/components/ui-shell-left-panel/accessibility
Check: source: no `cds-side-nav-menu` nested inside a `cds-side-nav-menu`, and no `large` attribute; DOM: side-nav item height 32 px, panel width 256 px, exactly one `[active]` link.

### C-SHELL-6 · Skip link and responsive collapse · checkable
`cds-skip-to-content` is the first focusable element. At narrow widths, header links move into the side nav above its own items behind the hamburger (`cds-header-menu-button`). They are not wrapped or hidden.
Source: https://carbondesignsystem.com/building-blocks/core/components/ui-shell-header/guidelines (Keyboard, Responsive behavior)
Check: DOM: first element in tab order is `cds-skip-to-content`; at 375 px width `cds-header-nav` is not displayed and `cds-header-menu-button` is.

### C-SHELL-7 · Switcher is for changing product, not navigation · review
`cds-switcher-item` entries change what occupies the shell (product, property or workspace). Dividers group parent and child domains and are not placed between every item. Product navigation never goes in the switcher.
Source: https://carbondesignsystem.com/building-blocks/core/components/ui-shell-right-panel/guidelines (Switcher item, Switcher divider)

## C-TABLE · Data table

Use for: organizing data a user scans, sorts, selects and acts on, including all of a user's resources. Not for: a spreadsheet replacement, nested complex displays, or a table inside a table.
Sizes: `cds-table size="xs" | "sm" | "md" | "lg" | "xl"` → 24 / 32 / 40 / 48 / 64 px rows and header. The shipped default is `lg` 48, while Carbon's docs call `md` 40 the everyday default. Toolbar and batch actions use `sm` 32 or `lg` 48. Modifiers: `use-zebra-styles`, `is-sortable`, `is-selectable`, `radio`, `expandable`, `batch-expansion`, `overflow-menu-on-hover`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-datatable-toolbar--default ; https://web-components.carbondesignsystem.com/?path=/story/components-datatable-batch-actions--default ; https://web-components.carbondesignsystem.com/?path=/story/components-datatable-expansion--default ; https://web-components.carbondesignsystem.com/?path=/story/components-datatable-pagination--default

### C-TABLE-1 · Header row and body rows share one size · checkable
The table sets `size` once, and header and body rows render at that height: 24, 32, 40, 48 or 64 px. Use `xl` only when cells are expected to hold two lines.
Source: https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines (Header and row height)
Check: DOM: all `cds-table-header-row` and `cds-table-row` heights equal the `size` value's px; `size="xl"` only when some cell has ≥ 2 text lines.

### C-TABLE-2 · Toolbar, batch bar and pagination match the rows · checkable
The toolbar height equals the row height: the small 32 px toolbar goes with `xs`/`sm` rows and the tall 48 px toolbar with `lg`/`xl`. The batch action bar also matches the rows, and an `xl` table uses the `lg` bar. Pagination matches too: `xl` uses `lg` pagination, and pagination sits directly under the table with 0 gap.
Source: https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines (Toolbar height, Batch action bar height, Pagination height); https://carbondesignsystem.com/building-blocks/core/components/pagination/guidelines (Data table size pairings, Placement)
Check: source: `cds-table-toolbar`, `cds-table-batch-actions`, `cds-table-toolbar-search` and the following `cds-pagination` carry the size paired with the table's (`xl`→`lg`); DOM: pagination top − table bottom = 0.

### C-TABLE-3 · Toolbar holds at most five global actions · checkable
The toolbar is only for whole-table actions (settings, filters, export, edit). It holds up to five visible actions as primary, ghost or icon-only buttons, and the rest go in an overflow menu or combo button. Search sits on the left under the title. It is either collapsed behind an icon or open and stretching to the actions.
Source: https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines (Table toolbar, Searching)
Check: DOM: visible interactive children of `cds-table-toolbar-content`, excluding search and overflow, ≤ 5.

### C-TABLE-4 · Row actions: inline under three, overflow at three or more · checkable
Each row has its own row-scoped actions. Fewer than three actions appear as inline icon buttons, and three or more go in a `cds-overflow-menu` whose size matches the row. While batch mode is active, row icon buttons and overflow menus are disabled.
Source: https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines (Inline actions, Batch actions)
Check: source: a row with a `cds-overflow-menu` has ≥ 3 `cds-overflow-menu-item`; DOM: while `cds-table-batch-actions[active]`, row action controls are `[disabled]`.

### C-TABLE-5 · Sorting shows one arrow and selection follows Carbon's order · checkable
With `is-sortable`, only the sorted column shows an arrow (ascending or descending), and the unsorted icon appears on hover only. Selection uses checkboxes, with a tri-state select-all in the header, or `radio` for single selection. In expandable + selectable tables, the expand chevron comes before the selection control.
Source: https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines (Sorting, Selectable, Expandable + selectable)
Check: DOM: at most one header cell with `sort-direction` other than `none`; in a row, the expand control's x < the selection control's x.

### C-TABLE-6 · Hover always on, zebra optional, skeleton for loading · checkable
Row hover stays enabled even on non-interactive rows. Zebra striping (`use-zebra-styles`) is an optional aid for horizontal scanning. Column titles are one or two words in sentence case and wrap to two lines before truncating with a Carbon tooltip. Loading uses `cds-table-skeleton`, not a spinner.
Source: https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines (Hover, Column titles, Loading, Alternating row color)
Check: DOM: no `cds-loading` inside or over a `cds-table` during initial load (use `cds-table-skeleton`); header cell text has ≤ 2 lines.

### C-TABLE-7 · Give the table space · review
Put the table in the main content area at the largest width the layout allows, so it does not truncate. Never squeeze it into a small card or nest it in another table. Batch expansion is off by default because expanding all rows defeats deferred loading.
Source: https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines (Placement, Batch expansion)

## C-SLIST · Structured list

Use for: read-only lists or a single choice from a few rows (plans, terms with definitions, comparisons) on a full page. Not for: nesting, multiple selection or large data (use the data table), or confined spaces (use the contained list).
Sizes: no `size` attribute. Rows are 60 px by default and 36 px with `condensed`. `flush` removes the side padding but is not allowed with selection. `selection-name` makes rows selectable.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-structured-list--default ; https://web-components.carbondesignsystem.com/?path=/story/components-structured-list--selection

### C-SLIST-1 · Only Carbon's two row heights · checkable
Rows render at 60 px, or 36 px with `condensed`. There are no custom paddings.
Source: https://carbondesignsystem.com/building-blocks/core/components/structured-list/specifications (Size)
Check: DOM: `cds-structured-list-row` heights are 60 px, or 36 px when the list has `condensed` (single-line content).

### C-SLIST-2 · Flush never combines with selection · checkable
`flush` alignment is for read-only lists. A selectable list keeps the hang alignment, and the background modifier works with hang only.
Source: https://carbondesignsystem.com/building-blocks/core/components/structured-list/guidelines (Alignment, Background)
Check: source: no `cds-structured-list` with both `flush` and `selection-name`.

### C-SLIST-3 · Selection is single and whole-row · checkable
A selectable list allows exactly one selected row, and the whole row is the click target. If multiple selection is needed, switch to a data table.
Source: https://carbondesignsystem.com/building-blocks/core/components/structured-list/guidelines (Selectable interactions)
Check: DOM: count of `cds-structured-list-row[selected]` ≤ 1.

### C-SLIST-4 · Short headers and at most three paragraphs · review
Column headers are one or two words in sentence case and wrap to two lines before truncating. Rows hold no more than three paragraphs.
Source: https://carbondesignsystem.com/building-blocks/core/components/structured-list/guidelines (Content)

## C-CLIST · Contained list

Use for: one-column lists inside cards, sidebars, panels and popovers, with optional inline actions, icons and search. This is the IDE's default list in side panels. Not for: more than one level of nesting (use the data table) or multiple column headers (use the structured list).
Sizes: `cds-contained-list size="sm" | "md" | "lg" | "xl"` → rows 32 / 40 / 48 / 64 px (the `xl` header stays 48). Unset falls back to `lg` 48. `kind="on-page"` (default) or `"disclosed"`, where the header is 32 px and rows are 48 px.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-contained-list--usage-examples ; https://web-components.carbondesignsystem.com/?path=/story/components-contained-list--with-actions ; https://web-components.carbondesignsystem.com/?path=/story/components-contained-list--disclosed

### C-CLIST-1 · Kind follows the context · checkable
A list on persistent surfaces (sidebar, card, panel) uses `kind="on-page"`. A list inside temporary, elevated surfaces (popover, toggletip, menu-like layers) uses `kind="disclosed"`.
Source: https://carbondesignsystem.com/building-blocks/core/components/contained-list/guidelines (Variants)
Check: source: every `cds-contained-list` inside `cds-popover-content`/`cds-toggletip` has `kind="disclosed"`; elsewhere `kind="on-page"`.

### C-CLIST-2 · Full container width; stacked lists 16 px apart or flush · checkable
A contained list spans the full width of its container. Stacked on-page lists are separated by 16 px (`$spacing-05`), and stacked disclosed lists touch (0 px).
Source: https://carbondesignsystem.com/building-blocks/core/components/contained-list/guidelines (Alignment, Placement)
Check: DOM: list width = parent content width; vertical gap between consecutive on-page lists = 16 px, between disclosed lists = 0.

### C-CLIST-3 · Rows share one structure; header stays fixed · review
Rows in one list share the same content structure. Titles are one to three words in sentence case, and item text is concise with no multi-paragraph rows. Decorative row icons use the text colour unless they are status icons. Headers may stick while rows scroll underneath.
Source: https://carbondesignsystem.com/building-blocks/core/components/contained-list/guidelines (Content, Non-interactive icons, Scrolling)

### C-CLIST-4 · Search and actions use Carbon parts · checkable
Header search is a `cds-search` (expandable or persistent). Row actions are `cds-icon-button`s with tooltips, matched to the row size. Extended row dividers are the default, and inset dividers are used only next to other divided components.
Source: https://carbondesignsystem.com/building-blocks/core/components/contained-list/guidelines (Search and filtering, Inline actions, Inset row dividers)
Check: source: interactive controls inside `cds-contained-list-item` are `cds-icon-button`/`cds-overflow-menu`/`cds-toggle`/`cds-link`, each with an explicit `size`.

## C-TABS · Tabs

Use for: switching between distinct, related views in the same context (pages of settings, panes in a panel). Not for: filtering the same content (use the content switcher), a linear process (use the progress indicator), or comparing groups side by side.
Sizes: line tabs (`type` unset) take `sm` 32 or `md` 40, with `lg` 48 only for icon-only line tabs. `type="contained"` takes `sm`, `md` or `lg`. `vertical` takes `sm` to `xl` (64; Carbon's vertical default). The shipped default is unset → `md` 40. The shipped element downgrades `xl` to `lg` on horizontal tabs. The tabs element also carries a `low-contrast` attribute.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-tabs--default ; https://web-components.carbondesignsystem.com/?path=/story/components-tabs--contained ; https://web-components.carbondesignsystem.com/?path=/story/components-tabs--icon-only ; https://web-components.carbondesignsystem.com/?path=/story/components-tabs--dismissable

### C-TABS-1 · Choose line or contained by the surface · review
Line tabs are standalone and suit pages or the inside of components such as modals and panels, where contained tabs are never used. Contained tabs are emphasized, sit on a layer and attach to a tab panel on the same layer token, which suits sub-page areas.
Source: https://carbondesignsystem.com/building-blocks/core/components/tabs/guidelines (Variants, Alignment within a component, Contained tabs)

### C-TABS-2 · Size per variant · checkable
Line tabs with text use `sm` (dense panels, dialogs) or `md`, never `lg`. Icon-only tabs may use `lg`. Contained tabs use `sm`, `md` or `lg`, and `xl` belongs to vertical tabs only.
Source: https://carbondesignsystem.com/building-blocks/core/components/tabs/guidelines (Sizing)
Check: source: `cds-tabs` without `type="contained"` and without `vertical` never has `size="lg"` unless every `cds-tab` is icon-only; `size="xl"` only with `vertical`.

### C-TABS-3 · One selected tab; at least two tabs · checkable
Exactly one tab is selected, usually the first. Non-dismissible groups have ≥ 2 tabs. Horizontal tabs never wrap: they scroll with arrow buttons.
Source: https://carbondesignsystem.com/building-blocks/core/components/tabs/guidelines (Formatting, States, Responsive behavior)
Check: DOM: exactly one `cds-tab[selected]`; non-dismissible groups have ≥ 2 `cds-tab`; the tablist's height equals one tab's height at every width.

### C-TABS-4 · Icons only at the right, icon-only tabs square with a tooltip · checkable
In tabs with labels, the icon sits to the right of the label. Icon-only tabs are as wide as they are high and show a Carbon tooltip naming the view. Do not mix tabs with and without icons in one group.
Source: https://carbondesignsystem.com/building-blocks/core/components/tabs/guidelines (Tabs with icons, Icon-only tabs)
Check: DOM: icon-only `cds-tab` width = height; each has an accessible name exposed through a Carbon tooltip, not `title`.

### C-TABS-5 · Labels one or two words; first label on the grid · review
Labels are short nouns. The first label aligns to the grid and to the text below it, not the tab container. Line tabs are auto-width. Grid-aware equal-width contained tabs are for four or fewer short labels.
Source: https://carbondesignsystem.com/building-blocks/core/components/tabs/guidelines (Alignment, Labels)

## C-SWITCH · Content switcher

Use for: alternate views of the same content (list or grid, All/Read/Unread). Not for: distinct sections (use tabs) or binary settings (use a toggle).
Sizes: `cds-content-switcher size="sm"` 32, unset/`md` 40, `lg` 48. `xl` is deprecated, and the element writes `md` onto its items when unset. Contrast: the default is high contrast, and `low-contrast` gives a quieter style.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-content-switcher--default ; https://web-components.carbondesignsystem.com/?path=/story/components-content-switcher--low-contrast ; https://web-components.carbondesignsystem.com/?path=/story/components-content-switcher--icon-only

### C-SWITCH-1 · Low contrast near buttons and in cards and modals · review
Use the default high-contrast style at the top of a page or page header, and `low-contrast` inside cards and modals and next to primary or secondary buttons. When in doubt, use high contrast.
Source: https://carbondesignsystem.com/building-blocks/core/components/content-switcher/guidelines (High and low contrast)

### C-SWITCH-2 · Equal-width segments · checkable
All segments have the same width, set by the longest label plus at least 16 px of trailing space. Icon segments are square. Text and icon segments are never mixed.
Source: https://carbondesignsystem.com/building-blocks/core/components/content-switcher/guidelines (Text width, Icon width)
Check: DOM: all `cds-content-switcher-item` widths equal (±0.5 px); icon-only items have width = height; no switcher mixes icon-only and text items.

### C-SWITCH-3 · Always one selection, placed above its content, never centred · checkable
Exactly one segment is selected. The switcher sits above the area it controls, aligned left or right with the content, never centred and never flush to a container edge. Labels are two or three-word nouns, and icon segments carry a Carbon tooltip.
Source: https://carbondesignsystem.com/building-blocks/core/components/content-switcher/guidelines (Anatomy, Alignment, Placement, Label text)
Check: DOM: exactly one selected item; the switcher's left edge equals its content column's left edge (or the right edges match) and is not centred.

## C-MODAL · Modal

Use for: a short, infrequent task or urgent information that must block the page, such as confirming a decision or reporting a blocking error. Not for: long or complex flows (use a full page or side panel), or non-urgent feedback (use notifications).
Sizes: `cds-modal size="xs" | "sm" | "md" | "lg"` (default `md`). Widths are responsive. At ≥1312 px: xs 24%, sm 36%, md 48%, lg 72%. Maximum heights: xs 48%, sm 72%, md 84%. Footer buttons (`cds-modal-footer-button`) default to `lg` 48. Attributes: `alert` (alertdialog), `prevent-close-on-click-outside`, `has-scrolling-content`, `full-width`, `loading-status`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-modal--default ; https://web-components.carbondesignsystem.com/?path=/story/components-modal--passive-modal ; https://web-components.carbondesignsystem.com/?path=/story/components-modal--danger-modal ; https://web-components.carbondesignsystem.com/?path=/story/components-modal--with-scrolling-content

### C-MODAL-1 · Size by content · checkable
Brief text goes in `xs` or `sm`, and tables and other complex components go in `md` or `lg`. If the body scrolls too much, use the next size up, and past `lg` use a full page. The body never scrolls horizontally.
Source: https://carbondesignsystem.com/building-blocks/core/components/modal/guidelines (Sizing, Max heights, Overflow content)
Check: source: every `cds-modal` has explicit `size`; DOM: `cds-modal-body` `scrollWidth <= clientWidth`.

### C-MODAL-2 · The variant decides the footer · checkable
- Passive: no footer buttons, closed by ×, Esc or a click outside.
- Transactional: secondary Cancel on the left and primary on the right, each 50% wide and full-bleed.
- Three buttons: each 25%, right-aligned, and only the rightmost may be primary.
- Acknowledgment: one primary on the right, 50% wide.
- Progress: ghost Cancel on the left, then secondary Previous and primary Next on the right.
- Danger: the primary is replaced by `kind="danger"`.
Source: https://carbondesignsystem.com/building-blocks/core/components/modal/guidelines (Modal variants)
Check: source: a `cds-modal-footer` holds 0–3 `cds-modal-footer-button`s; at most one has `kind="primary"`/`"danger"` and it is the last; with 2 buttons the first is `kind="secondary"`; with 1 button it is primary; a passive modal has no footer.

### C-MODAL-3 · Title is the action; buttons name the action · review
The title is a short verb phrase, and it equals the label of the button that opened the modal. The optional label above it gives context (for example, the object path). Action buttons use specific verbs (Add, Delete, Save), not "OK" or "Done". Exception: an acknowledgment modal's single button may say OK.
Source: https://carbondesignsystem.com/building-blocks/core/components/modal/guidelines (Title, Buttons)

### C-MODAL-4 · Focus: first input, else primary; destructive starts on Cancel · checkable
On open, focus goes to the first input. Without inputs it goes to the primary button, and a passive modal focuses ×. In a danger modal, focus starts on the non-destructive button. Focus stays trapped until close.
Source: https://carbondesignsystem.com/building-blocks/core/components/modal/guidelines (Focus); https://carbondesignsystem.com/building-blocks/core/components/modal/accessibility
Check: DOM: after opening, `document.activeElement` (through shadow roots) is the first form control, or the primary footer button, or the close button for passive, or the secondary button when the primary is `kind="danger"`.

### C-MODAL-5 · Validate inside; load inside · review
Invalid entries keep the modal open with inline field errors. A server failure shows a `cds-inline-notification` inside the body. A short wait shows inline loading on the primary button, and a long wait shows a loading overlay on the body with the primary disabled.
Source: https://carbondesignsystem.com/building-blocks/core/components/modal/guidelines (Loading, Validation)

### C-MODAL-6 · Body text 80% wide; only full-width components bleed · review
Body copy keeps a right margin, 80% of the width at larger breakpoints. Inputs and components span the full width. Tables and structured lists may bleed to the edges, but text never sits in the margins.
Source: https://carbondesignsystem.com/building-blocks/core/components/modal/guidelines (Alignment, Body content)

## C-NOTIF · Notification (inline, toast, actionable, callout)

Use for: telling users about a change in system status. Inline is for task-flow feedback near what it concerns. Toast is short, non-modal, time-based feedback. Actionable is inline or toast with one action. Callout is guidance that loads with the page and cannot be dismissed. Not for: critical, blocking decisions (use a modal).
Sizes: no size. Height follows the content, at most two lines. Toasts have a fixed width. `kind` (default `success`, callout `info`): `success`, `info`, `info-square`, `warning`, `warning-alt`, `error`. Other attributes: `low-contrast`, `hide-close-button`, `timeout`, and `inline` (for actionable).
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-notifications-inline--default ; https://web-components.carbondesignsystem.com/?path=/story/components-notifications-toast--default ; https://web-components.carbondesignsystem.com/?path=/story/components-notifications-actionable--default ; https://web-components.carbondesignsystem.com/?path=/story/components-notifications-callout--default

### C-NOTIF-1 · Status sets colour and icon · checkable
- Info (blue, information filled): extra information.
- Success (green, checkmark filled): a task completed.
- Warning (yellow, warning filled): a risky action.
- Error (red, error filled): a failure that may block progress.

A callout is info or warning only, never success or error. `kind` is always set explicitly because the shipped default is `success`.
Source: https://carbondesignsystem.com/building-blocks/core/components/notification/guidelines (Notification status)
Check: source: every notification tag has an explicit `kind`; no `cds-callout-notification` has `kind` `success` or `error`.

### C-NOTIF-2 · One contrast style per variant · checkable
Inline, toast and callout may each pick high contrast or `low-contrast`, but every instance of one variant in the product uses the same choice. When in doubt, use low contrast.
Source: https://carbondesignsystem.com/building-blocks/core/components/notification/guidelines (High and low contrast)
Check: across all views, for each notification tag the set of `low-contrast` presence values has size 1.

### C-NOTIF-3 · Dismissal per variant · checkable
- Inline: never auto-dismisses. It stays until closed or resolved, and the × is omitted when the message is critical.
- Toast: appears at the top right, stacks newest first with 8 px (`$spacing-03`) between toasts, and may time out after 5 s (`timeout="5000"`). The content stays findable elsewhere.
- Actionable: never times out, whether inline or toast.
- Callout: has no close button.
Source: https://carbondesignsystem.com/building-blocks/core/components/notification/guidelines (Dismissal, Toast placement)
Check: source: `cds-inline-notification` and `cds-actionable-notification` have no `timeout`; `cds-toast-notification` `timeout` is absent or 5000; DOM: toast stack is anchored top right with 8 px gaps.

### C-NOTIF-4 · One action, styled by host · checkable
An actionable notification has exactly one action button: ghost when inline, tertiary when toast. Callouts have no action button. Instead they sit next to the action they inform, above it.
Source: https://carbondesignsystem.com/building-blocks/core/components/notification/guidelines (Actionable, Callout actions, Callout placement)
Check: source: each `cds-actionable-notification` has exactly one `cds-actionable-notification-button` (or `action-button-label`); `cds-callout-notification` has none.

### C-NOTIF-5 · Short title, no period; body gives the fix · review
The title states what happened, and for errors it says what stopped, with no trailing period. The body is one or two sentences, does not restate the title, and always includes the user action for errors. Longer messages become an actionable notification with a "View more" link.
Source: https://carbondesignsystem.com/building-blocks/core/components/notification/guidelines (Content, Overflow)

### C-NOTIF-6 · Inline placement near the cause · review
Put inline notifications at the top of the content area or next to the item concerned. For forms, place them above the submit buttons, adding to (never replacing) field errors. Do not stack several callouts. When a callout and an inline notification coexist, the callout goes above.
Source: https://carbondesignsystem.com/building-blocks/core/components/notification/guidelines (Inline placement, Callout alignment, Callout placement)

## C-FORM · Form

Use for: grouping inputs a user fills in and submits. Not for: one-off settings that apply instantly (use toggles in place).
Sizes: no size of its own. Default inputs are 32, 40 or 48 px and stack 32 px apart. Fluid inputs are 64 px and stack flush.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-form--default ; https://web-components.carbondesignsystem.com/?path=/story/components-form-group--default

### C-FORM-1 · Default style: 32 px stack, flush to columns · checkable
In default-style forms the components stack 32 px apart, and inputs align flush to grid columns using the wide gutter. Two-column forms put 32 px between columns, and a row grows as a unit when one field shows an error.
Source: https://carbondesignsystem.com/building-blocks/core/components/form/guidelines (Styling, Alignment, Two column forms)
Check: DOM: vertical gap between consecutive `cds-form-item`s = 32 px; columns 32 px apart.

### C-FORM-2 · Do not mix default and fluid in one form · checkable
A form uses either default inputs or `cds-fluid-*` inputs. Fluid inputs stack with 0 px gaps on the condensed grid and carry help in tooltips, since they have no helper text.
Source: https://carbondesignsystem.com/building-blocks/core/components/form/guidelines (Styling)
Check: source: a `cds-form` contains either only `cds-fluid-*` inputs or none; DOM: gap between fluid inputs = 0.

### C-FORM-3 · Every field labelled; mark the minority · checkable
Every input has a visible label in sentence case, without a colon. If most fields are required, mark only the optional ones "(optional)". If most are optional, mark only the required ones "(required)".
Source: https://carbondesignsystem.com/building-blocks/core/components/form/guidelines (Labels, Optional versus required fields); `vendor/carbon-builder/references/accessibility-rules.md` (Required Carbon props)
Check: source: every input tag has a non-empty `label`/`label-text`/`title-text`; no label ends with `:`; only one of "(optional)" / "(required)" appears in a form.

### C-FORM-4 · Helper text persists; placeholders are optional hints · review
Helper text under the field explains format and is replaced by error or warning text when one is shown. Placeholder text is never the label and never holds required information. The tooltip next to a label is for non-essential context only.
Source: https://carbondesignsystem.com/building-blocks/core/components/form/guidelines (Helper text, Tooltip help, Placeholder text)

## C-INPUT · Text input

Use for: single-line free text that cannot be predicted from a list. Not for: choosing from known options (use select, dropdown or radio) or long text (use the text area).
Sizes: `cds-text-input size="xs" | "sm" | "md" | "lg"` → 24 / 32 / 40 / 48. Unset → `md` 40. `xl` exists in the shipped enum but not in Carbon's spec, so do not use it. Fluid (`cds-fluid-text-input`) is a fixed 64 px. Attributes: `label`, `helper-text`, `invalid` + `invalid-text`, `warn` + `warn-text`, `readonly`, `hide-label`, `inline`, `placeholder`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-text-input--default ; https://web-components.carbondesignsystem.com/?path=/story/components-text-input--read-only

### C-INPUT-1 · Label is required · checkable
Every `cds-text-input` has a non-empty `label`. `hide-label` is only for contexts approved as accessible, such as an inline table cell editor that has a column header.
Source: https://carbondesignsystem.com/building-blocks/core/components/text-input/guidelines (Labels); `vendor/carbon-builder/references/accessibility-rules.md` (Required Carbon props)
Check: source: `label` attribute non-empty on every `cds-text-input`; `hide-label` occurrences are listed for review.

### C-INPUT-2 · Errors use Carbon's invalid state · checkable
An error is shown with `invalid` plus `invalid-text`, which gives a red border, an error icon and the message replacing the helper text. A warning uses `warn` plus `warn-text`. Never show an error through colour alone or a custom border.
Source: https://carbondesignsystem.com/building-blocks/core/components/text-input/guidelines (Validation); `vendor/carbon-builder/references/accessibility-rules.md` (Error messages)
Check: source: `invalid` never appears without non-empty `invalid-text`, and `warn` never without `warn-text`; app CSS sets no border colour on inputs.

### C-INPUT-3 · Read-only, not disabled, for values to be read · checkable
Values the user may read and copy but not change use `readonly`, which stays focusable and keeps contrast. `disabled` is for controls that are unavailable for now.
Source: https://carbondesignsystem.com/building-blocks/core/components/text-input/guidelines (States)
Check: source: a field showing a user value with no edit path uses `readonly`, not `disabled` (lint: `disabled` together with a non-empty `value` is flagged for review).

### C-INPUT-4 · Width fits the expected content · review
Field width reflects the expected input length while still aligning to grid columns. Do not stretch fields just to fill space. Long values scroll inside the field.
Source: https://carbondesignsystem.com/building-blocks/core/components/text-input/guidelines (Placement, Overflow content)

## C-SELECT · Select

Use for: choosing one value from three or more options in a form that gets submitted. Not for: two options (use radio buttons), or filtering and sorting page content (use the dropdown).
Sizes: `cds-select size="xs" | "sm" | "md" | "lg"` → 24 / 32 / 40 / 48. Unset → 40. Fluid is 64. `inline` gives a borderless select for repeated selects in a form.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-select--default ; https://web-components.carbondesignsystem.com/?path=/story/components-select--inline

### C-SELECT-1 · Three or more options · checkable
A select has ≥ 3 `cds-select-item`s, not counting the placeholder. Two options become radio buttons.
Source: https://carbondesignsystem.com/building-blocks/core/components/select/guidelines (When not to use)
Check: source: each `cds-select` has ≥ 3 non-placeholder `cds-select-item` children.

### C-SELECT-2 · Label of one to three words; ordered options · review
`label-text` is one to three words. Options are alphabetical or in increasing order when that applies, otherwise ordered by frequency.
Source: https://carbondesignsystem.com/building-blocks/core/components/select/guidelines (Label, List order)

### C-SELECT-3 · Select is for forms, the dropdown for page actions · review
Use the select when the experience is form-based or mobile-heavy (native list). Use the dropdown to filter or sort content on a page.
Source: https://carbondesignsystem.com/building-blocks/core/components/select/guidelines (Select versus Dropdown)

## C-DROPDOWN · Dropdown, combo box, multiselect

Use for: choosing from predefined options to fill a form, filter or sort (dropdown). The combo box covers long lists or custom values, and the multiselect covers several choices. Not for: two options (use radio), nested or complex content, or actions (use a menu).
Sizes: `size="xs" | "sm" | "md" | "lg"` → 24 / 32 / 40 / 48 (default `md`), and menu items match the field. Fluid fields are 64 px with 64 or 40 px items. `type="inline"` places the dropdown inline with text (dropdown and multiselect only). The visible label is `title-text`, and `label` is the placeholder.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-dropdown--default ; https://web-components.carbondesignsystem.com/?path=/story/components-combo-box--default ; https://web-components.carbondesignsystem.com/?path=/story/components-multi-select--filterable

### C-DROPDOWN-1 · Items are the field's height · checkable
Menu items have the same height as the field, and items carry the same `size` as their parent.
Source: https://carbondesignsystem.com/building-blocks/core/components/dropdown/guidelines (Sizing)
Check: source: every `cds-dropdown-item`/`cds-combo-box-item`/`cds-multi-select-item` `size` equals its parent's; DOM: item height = field height.

### C-DROPDOWN-2 · Label is `title-text`, never only a placeholder · checkable
Every dropdown has a visible `title-text` on one line. The placeholder (`label`, for example "Choose an option") is optional and never holds key information.
Source: https://carbondesignsystem.com/building-blocks/core/components/dropdown/guidelines (Label text, Field placeholder text)
Check: source: `title-text` non-empty on each `cds-dropdown`/`cds-combo-box`/`cds-multi-select`, unless `type="inline"` with an `aria-label`.

### C-DROPDOWN-3 · Plain one-line options; scroll after six · checkable
Options are brief and alphabetical, with no decorative icons or images. Long options truncate with an ellipsis and a Carbon tooltip. A menu starts scrolling at the sixth option and shows half of the last visible item.
Source: https://carbondesignsystem.com/building-blocks/core/components/dropdown/guidelines (Option text, Overflow content, Scrolling behavior)
Check: source: dropdown items contain text only (no `svg`/`img` children); DOM: open menu `clientHeight` ≈ 5.5 × item height when there are more than 6 items.

### C-DROPDOWN-4 · Pick the variant by behaviour · review
Use a dropdown for one choice, a multiselect for several (checkboxes, "All" as the parent option, a count tag in the field), and a combo box for long or open-ended lists. The multiselect menu stays open while the user selects.
Source: https://carbondesignsystem.com/building-blocks/core/components/dropdown/guidelines (Variants, Multiselect, Combo box)

## C-SEARCH · Search

Use for: finding content in large sets at global, page or component level. Not for: small or simple content that fits one view.
Sizes: `cds-search size="xs" | "sm" | "md" | "lg"` → 24 / 32 / 40 / 48. Unset → `md` 40. Fluid is 64. `expandable` collapses search to an icon. Other attributes: `label-text` (hidden label), `placeholder` (default "Search"), `close-button-label-text`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-search--default ; https://web-components.carbondesignsystem.com/?path=/story/components-search--expandable

### C-SEARCH-1 · Size matches the neighbours · checkable
Search takes the size of the components beside it: a table toolbar's size, or the row of a contained list header. `lg` suits global or page-level search.
Source: https://carbondesignsystem.com/building-blocks/core/components/search/guidelines (Sizing)
Check: DOM: `cds-search` height equals the height of sibling controls in the same row (C-COMP-2).

### C-SEARCH-2 · Hidden label and a helpful placeholder · checkable
Every search has a `label-text` (screen-reader label) and a short placeholder that hints at the scope, for example "Search files". The clear (×) control appears after typing, and Esc clears.
Source: https://carbondesignsystem.com/building-blocks/core/components/search/guidelines (Placeholder text, Interactions); https://carbondesignsystem.com/building-blocks/core/components/search/accessibility
Check: source: `label-text` non-empty; `placeholder` set and not the bare default "Search" in scoped contexts.

### C-SEARCH-3 · Expandable search in the toolbar and header · review
Collapsed search is an icon that expands in place: in table toolbars, in contained list headers, and as the leftmost header utility. Open, persistent search spans from the left to the actions on the right.
Source: https://carbondesignsystem.com/building-blocks/core/components/search/guidelines (Placement); https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines (Searching)

## C-BUTTON · Button

Use for: triggering an action. Not for: navigation (use a link).
Sizes: `cds-button size="xs" | "sm" | "md" | "lg" | "xl" | "2xl"` → 24 / 32 / 40 / 48 / 64 / 80. The shipped default is `lg` 48. `xl` and `2xl` are only for buttons bleeding to the edge of modals, side panels and tearsheets. `kind="primary" | "secondary" | "tertiary" | "ghost" | "danger" | "danger-tertiary" | "danger-ghost"` (`danger-primary` is deprecated). Group container: `cds-button-set`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-button--default ; https://web-components.carbondesignsystem.com/?path=/story/components-button--set-of-buttons ; https://web-components.carbondesignsystem.com/?path=/story/components-button--ghost

### C-BUTTON-1 · One primary button per screen · checkable
A screen has at most one `kind="primary"` button, not counting the header, an open modal or an open side panel. A temporary flow that opens its own panel may briefly show a second. Not every page needs a primary button: content pages use tertiary and ghost buttons. Page headers use tertiary when the content below has a primary.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Variants, Primary button, Tertiary buttons for page headers)
Check: DOM: count of visible `cds-button[kind="primary"]` outside `cds-header`, `cds-modal[open]` and side panels ≤ 1; inside each open modal or panel ≤ 1.

### C-BUTTON-2 · Secondary only with a primary, only for the negative action · checkable
`kind="secondary"` appears only in a group that also holds a primary (or danger) button, and its label is the negative action (Cancel, Back). Several actions with nothing primary use tertiary or ghost buttons.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Secondary button, Button group combinations)
Check: source: every `cds-button[kind="secondary"]` has a sibling (same `cds-button-set` or modal footer) with `kind="primary"` or `"danger"`.

### C-BUTTON-3 · Allowed group combinations · checkable
- Two buttons: primary with secondary, tertiary, ghost or danger-tertiary; or danger with secondary or ghost; or two tertiary; or tertiary with ghost; or two ghost.
- Three buttons: primary with secondary + tertiary, secondary + ghost, two secondary, two tertiary, or tertiary + danger-tertiary; or three tertiary; or two tertiary + danger-tertiary.
- Never: two high-emphasis buttons, secondary without a primary, tertiary with danger-tertiary (unless a primary is present), primary with danger-ghost, or tertiary with danger-ghost.
- More than three actions go into a menu button.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Button group combinations, Button groups versus menu buttons)
Check: source: the multiset of `kind` in each `cds-button-set` is in the allowed list; group size ≤ 3.

### C-BUTTON-4 · Order and alignment depend on context · checkable
On full pages and in-page forms the group is left-aligned with the primary first (left). In dialogs, wizards and progressive flows it is right-aligned with the primary last (right). Inline notifications, inline field buttons and data tables are right-aligned. In stacked groups the primary is on top.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Alignment, Horizontally arranged groups, Vertically stacked button groups)
Check: source: in `cds-modal-footer` the primary/danger button is the last child; in an in-page form footer the primary is the first child.

### C-BUTTON-5 · Same size and width within a group · checkable
Buttons in one group share one `size`. Non-ghost buttons in a group share one width, set by the longest label. Labels are left-aligned and wrap to a second line rather than truncating.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Button sizes, Button width in button groups, Label alignment, Overflow content)
Check: source: one `size` value per `cds-button-set`; DOM: widths of non-ghost buttons in a group equal; no `text-overflow: ellipsis` on button labels.

### C-BUTTON-6 · Icons: 16 px, right of the label, all or none · checkable
An icon in a labelled button is 16 px (20 px only in expressive large buttons) and sits to the right of the label in the label's colour. Within a group, either every button has an icon or none does. Use default (outline) icons rather than filled ones, except for status icons. Use the launch icon when a button opens a new tab.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Button with icon)
Check: source: icons in labelled `cds-button`s use `slot="icon"` with a 16 px asset; within a `cds-button-set` the icon count is 0 or equal to the button count.

### C-BUTTON-7 · Verb + noun labels in sentence case · review
Labels follow {verb} + {noun} ("Create workspace") except common actions (Add, Cancel, Close, Delete, Done). Use sentence case and never a bare noun.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Button label)

### C-BUTTON-8 · Busy buttons are disabled with inline loading · review
While the action runs, the button shows inline loading and is disabled.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Loading)

## C-ICONBTN · Icon button

Use for: well-known actions with a recognizable icon, and dense toolbars. Not for: destructive actions (danger buttons always carry a label) or actions whose icon is ambiguous.
Sizes: `cds-icon-button size="sm" | "md" | "lg"` → 32 / 40 / 48. The shipped default is `lg` 48. `kind` is usually `ghost` (toolbars) or `primary`. Tooltip: a `slot="tooltip-content"` child, positioned with `align` (default `top`), with 100 ms enter and leave delays.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-icon-button--default

### C-ICONBTN-1 · Every icon-only button carries a Carbon tooltip naming the action · checkable
Each `cds-icon-button` has a non-empty `slot="tooltip-content"` child of one or two words describing what a click does. This is also its accessible name. This applies however well known the icon is. Header actions use `tooltip-text`, and overflow menus use `label` or a `tooltip-content` slot.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Tooltips for icon only buttons); https://carbondesignsystem.com/building-blocks/core/components/tooltip/guidelines (Text); `vendor/carbon-builder/references/implementation-guardrails.md` (§8 icon-only controls)
Check: source: every `cds-icon-button` has a child with `slot="tooltip-content"` and non-empty text; DOM: the inner button has a non-empty accessible name.

### C-ICONBTN-2 · No danger icon-only buttons · checkable
`kind="danger"`, `"danger-tertiary"` and `"danger-ghost"` never appear on icon-only buttons.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Danger buttons cannot be used in an icon only form)
Check: source: no `cds-icon-button` with a `kind` starting with `danger`.

### C-ICONBTN-3 · Keep Carbon's ghost colours · checkable
Icon-only ghost buttons keep the system icon colour token. Do not recolour them.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/guidelines (Colors of icon only ghost buttons)
Check: app CSS sets no `color`/`fill` on `cds-icon-button` or its icon.

### C-ICONBTN-4 · Toggle buttons expose their state · review
An icon button that toggles (pin, play/pause) exposes `aria-pressed` or changes its name with the icon.
Source: https://carbondesignsystem.com/building-blocks/core/components/button/accessibility

## C-OVERFLOW · Overflow menu, menu, menu button, combo button

Use for: hiding less-used actions in limited space. An overflow menu serves rows and cards, a menu button groups equal page-level actions, a combo button pairs one default action with alternatives, and a context menu opens on right-click. Not for: form values or filters (use the dropdown) or complex inputs (use a popover).
Sizes: `cds-overflow-menu`, `cds-overflow-menu-item`, `cds-menu-button`, `cds-combo-button` and menu items take `size="xs" | "sm" | "md" | "lg"` → 24 / 32 / 40 / 48. The overflow menu is unset → `md` 40 (items default `md`). Menu and combo buttons ship at `lg` 48. Menus are at least 160 px and at most 288 px wide. Danger items: `cds-overflow-menu-item danger`, or `cds-menu-item kind="danger"`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-overflowmenu--default ; https://web-components.carbondesignsystem.com/?path=/story/components-menu-button--with-dividers ; https://web-components.carbondesignsystem.com/?path=/story/components-combo-button--default ; https://web-components.carbondesignsystem.com/?path=/story/components-menu--default

### C-OVERFLOW-1 · Items are the trigger's height · checkable
Menu items take the height of the trigger: an `sm` trigger has 32 px items. `xs` items exist only for menus with no button trigger, such as context menus.
Source: https://carbondesignsystem.com/building-blocks/core/components/menu-buttons/guidelines (Height); https://carbondesignsystem.com/building-blocks/core/components/menu/guidelines (Height)
Check: source: `cds-overflow-menu-item` `size` = parent `cds-overflow-menu` `size`; DOM: item height = trigger height.

### C-OVERFLOW-2 · Item counts: up to 12 in overflow and context menus, under 5 in menu buttons · checkable
Context and overflow menus hold no more than 12 items. Menu buttons hold fewer than 5. Large sets are grouped with dividers. Submenus are only one level deep.
Source: https://carbondesignsystem.com/building-blocks/core/components/menu/guidelines (Number of items within a menu, Submenus)
Check: source: `cds-overflow-menu-body`/`cds-menu` children ≤ 12; `cds-menu-button` menus < 5; no `cds-menu-item` submenu nested two deep.

### C-OVERFLOW-3 · Danger items last, behind a divider · review
Destructive items use the danger style and are separated by a divider, usually at the end. Order items by sequence of use with the most frequent first. Permission-based items that the user can never perform are hidden, not disabled.
Source: https://carbondesignsystem.com/building-blocks/core/components/menu/guidelines (Ordering and grouping, Dividers, States)

### C-OVERFLOW-4 · Choose the trigger by scope · review
An overflow menu (ghost icon) affects a row or card. A menu button (primary, tertiary or ghost, with a caret) or a combo button (primary only) affects the page or a large object. In cards with more than three icon actions, the overflow takes the place of the third action.
Source: https://carbondesignsystem.com/building-blocks/core/components/menu-buttons/guidelines (Variants, Placement, States, Overflow menu in cards)

### C-OVERFLOW-5 · Overflow trigger has a tooltip label · checkable
Every `cds-overflow-menu` has a `label` or a `slot="tooltip-content"` child (for example "Options" or "Row actions"), which becomes its tooltip and accessible name.
Source: https://carbondesignsystem.com/building-blocks/core/components/menu-buttons/accessibility
Check: source: `cds-overflow-menu` has non-empty `label` or a `tooltip-content` slot child.

## C-TAG · Tag

Use for: labelling and categorizing items (read-only), user-created or filter values that can be removed (dismissible), selections that filter (selectable), and revealing more tags (operational). Not for: links to other pages, or tags that do several things at once.
Sizes: `size="sm" | "md" | "lg"` → 18 / 24 / 32. The default is `md` 24. `type` (read-only, dismissible and operational): `red`, `magenta`, `purple`, `blue`, `cyan`, `teal`, `green`, `gray` (default), `cool-gray`, `warm-gray`. The selectable tag has no colours.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-tag--read-only ; https://web-components.carbondesignsystem.com/?path=/story/components-tag--dismissible ; https://web-components.carbondesignsystem.com/?path=/story/components-tag--selectable ; https://web-components.carbondesignsystem.com/?path=/story/components-tag--operational

### C-TAG-1 · One variant per job · checkable
Use `cds-tag` for read-only labels, `cds-dismissible-tag` for removable values, `cds-selectable-tag` for toggled filters and `cds-operational-tag` to open an overflow of tags. A tag never wraps a link or `href`.
Source: https://carbondesignsystem.com/building-blocks/core/components/tag/guidelines (Variants, When not to use)
Check: source: no `a`/`cds-link` inside a tag and no `href` on tags; the deprecated `filter` attribute on `cds-tag` is not used (use `cds-dismissible-tag`).

### C-TAG-2 · Size by context · checkable
Use `sm` in condensed and inline spots such as table cells and list rows, `md` by default, and `lg` only beside 32 px components or as a page focal point. Do not put decorative icons on `sm` tags.
Source: https://carbondesignsystem.com/building-blocks/core/components/tag/guidelines (Sizing, Decorative icons)
Check: source: `size` set on every tag; no `slot="icon"` child on `size="sm"` tags.

### C-TAG-3 · Groups spaced 8 px · checkable
Tags in a group are 8 px apart horizontally and vertically, and the containers align with neighbouring text and components rather than hanging into the gutter.
Source: https://carbondesignsystem.com/building-blocks/core/components/tag/guidelines (Placement)
Check: DOM: gaps between adjacent tags in a wrapping group = 8 px.

### C-TAG-4 · Colour carries category, not status · review
Colours denote categories, with one colour per category used consistently. Status needs shape, icon and label as well (see C-P-STATUS in `patterns.md`). Titles stay under about 20 characters. Long user names truncate (start, middle or end) with a Carbon tooltip.
Source: https://carbondesignsystem.com/building-blocks/core/components/tag/guidelines (Tag colors, Title, Overflow content)

## C-TOOLTIP · Tooltip, toggletip, definition tooltip

Use for: a tooltip gives a brief, non-interactive hint on hover or focus, such as the name of an icon-only control. A toggletip opens on click and may hold links and buttons. A definition tooltip defines a term with a dotted underline. Not for: essential task information (use helper text), or interactive content in a tooltip (use a toggletip).
Sizes: `cds-tooltip` (with a `cds-tooltip-content` child): `align` defaults to `top`, enter delay is 100 ms and leave delay 300 ms, and max width is 208 px for one line or 288 px for several. `cds-toggletip`: `alignment` defaults to `top`, `button-label` defaults to "Show information", max width 288 px. `cds-definition-tooltip`: `align` defaults to `bottom`, `open-on-hover` is optional, max width 176 px.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-tooltip--default ; https://web-components.carbondesignsystem.com/?path=/story/components-toggletip--default ; https://web-components.carbondesignsystem.com/?path=/story/components-definition-tooltip--default

### C-TOOLTIP-1 · Only Carbon tooltips · checkable
Hints are `cds-tooltip`, `cds-toggletip`, `cds-definition-tooltip`, or the tooltip built into a component (`cds-icon-button`, icon tabs, copy button, header action). A native `title` is never used (see C-COMP-4).
Source: https://carbondesignsystem.com/building-blocks/core/components/tooltip/guidelines (Overview, When to use)
Check: DOM: no `[title]`; every hover hint element is one of the listed tags.

### C-TOOLTIP-2 · Tooltips are non-interactive and non-essential · checkable
A tooltip holds text only: no links, buttons or inputs. Interactive or longer help goes in a `cds-toggletip`, and critical information goes in persistent helper text.
Source: https://carbondesignsystem.com/building-blocks/core/components/tooltip/guidelines (When not to use)
Check: source: `cds-tooltip-content` contains no `a`, `button`, `cds-button`, `cds-link` or input tag.

### C-TOOLTIP-3 · Text length per kind · review
Icon-control names are one or two words. Definitions and instructions are full sentences in sentence case with punctuation, kept within 288 px (a few lines).
Source: https://carbondesignsystem.com/building-blocks/core/components/tooltip/guidelines (Text); https://carbondesignsystem.com/building-blocks/core/components/tooltip/specifications

### C-TOOLTIP-4 · Never cover what the user needs · review
A tooltip sits above, below, left or right of its trigger with the caret centred on it. Use `autoalign` to stay on screen, and never let it cover related content or a definition's neighbouring words.
Source: https://carbondesignsystem.com/building-blocks/core/components/tooltip/guidelines (Alignment, Placement)

### C-TOOLTIP-5 · Toggletip opens on click, closes on Esc or outside click · review
A toggletip toggles with click, Enter or Space and stays open until dismissed. Content scrolls vertically only if it must, and it is never used for required input (use a modal).
Source: https://carbondesignsystem.com/building-blocks/core/components/toggletip/guidelines (Interactions, Overflow content, When to not use)

## C-LOADING · Loading, inline loading

Use for: a spinner signals that a page or section is processing, typically after a submit, when the wait exceeds about 3 s. Inline loading shows a short process on one element (save, invite, refresh status). Not for: initial page or content loads (use skeletons), progress with known quantity (use the progress bar), or several spinners at once.
Sizes: `cds-loading type="regular"` 88 px (default) or `"small"` 16 px; `overlay` adds a blocking overlay. `cds-inline-loading status="inactive" | "active" | "finished" | "error"` (default `active`), with a 16 px icon.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-loading--default ; https://web-components.carbondesignsystem.com/?path=/story/components-inline-loading--ux-example

### C-LOADING-1 · Large spinner is centred over an overlay; small spinner is inline without one · checkable
The large indicator is centred in the viewport or component with a semi-transparent overlay that blocks interaction. The small indicator sits next to its trigger and never has an overlay.
Source: https://carbondesignsystem.com/building-blocks/core/components/loading/guidelines (Placement, Interactions)
Check: DOM: `cds-loading` without `small` has `overlay` or sits in an overlay container and is centred (±1 px); `cds-loading[small]` never has `overlay`.

### C-LOADING-2 · At most one loading indicator on screen · checkable
Never show more than one spinner at a time. Inline loading runs on only one item, except on initial load or refresh.
Source: https://carbondesignsystem.com/building-blocks/core/components/loading/guidelines (When not to use); https://carbondesignsystem.com/building-blocks/core/components/inline-loading/guidelines (When not to use)
Check: DOM: count of active `cds-loading` + `cds-inline-loading[status="active"]` ≤ 1 outside initial load.

### C-LOADING-3 · Inline loading replaces content in place, labelled by state · review
Inline loading takes the exact spot of what it replaces. Its label follows the state ("Saving…" → "Saved", or an error message), and finished lasts about 1.5 s before the next step. On error, show an inline notification or field error.
Source: https://carbondesignsystem.com/building-blocks/core/components/inline-loading/guidelines (Placement, Label, States)

### C-LOADING-4 · Related controls are disabled while loading · checkable
While loading runs, the triggering button and related actions such as Cancel are disabled.
Source: https://carbondesignsystem.com/building-blocks/core/components/inline-loading/guidelines (Interactions); https://carbondesignsystem.com/building-blocks/core/components/loading/guidelines (Small loading placement)
Check: DOM: a `cds-button` containing or adjacent to an active `cds-inline-loading` has `disabled`.

## C-SKELETON · Skeleton states

Use for: initial loads of container-based components (tiles, structured lists, tables, cards) and data text. Not for: toasts, overflow menus, dropdown items, modals themselves, or loaders. Action components rarely need one.
Sizes: same geometry as the real component. Tags: `cds-skeleton-text` (`type="heading"`, `paragraph`, `lineCount`), `cds-skeleton-placeholder`, `cds-skeleton-icon`, plus per-component skeletons such as `cds-table-skeleton`, `cds-text-input-skeleton`, `cds-tag-skeleton`, `cds-tabs-skeleton`, `cds-accordion-skeleton`, `cds-button-skeleton`, `cds-structured-list-header-cell-skeleton`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-datatable-skeleton--default ; https://web-components.carbondesignsystem.com/?path=/story/components-skeleton-skeleton-text--default

### C-SKELETON-1 · Skeletons only where Carbon allows · checkable
No skeleton is rendered for toasts, overflow menus, dropdown items, modals or loaders. Elements inside a modal may use skeletons, but the modal itself may not.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/loading (Skeleton states)
Check: source: no `*-skeleton` tag stands in for `cds-toast-notification`, `cds-overflow-menu`, `cds-dropdown-item` or `cds-modal`.

### C-SKELETON-2 · Skeleton geometry equals the loaded component · checkable
A skeleton occupies the same box as the content it stands for, so the layout does not jump when data arrives. For example, a table skeleton has the table's `size` and column count.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/loading (Progressive loading)
Check: DOM: bounding box of each skeleton container ≈ that of the loaded component (±2 px height); `cds-table-skeleton` row height = target `cds-table` size.

### C-SKELETON-3 · Short-lived, then replaced in batches · review
Skeletons show for a few seconds only. Load the structure and data text first, and then images, off-screen content and actions. Large media can be plain space of the final size.
Source: https://carbondesignsystem.com/building-blocks/core/patterns/loading (Skeleton states, Progressive loading)

## C-PROGRESS · Progress bar, progress indicator

Use for: a progress bar shows system progress on long or unknown operations of more than 5 s (download, upload, processing), and it is determinate when measurable. A progress indicator shows a linear user task of three or more steps. Not for: waits under 5 s (use loading), user-driven progress (use the indicator), or steps done in any order or with changing counts.
Sizes: `cds-progress-bar size="big"` 8 px (default) or `"small"` 4 px; `type="default" | "inline" | "indented"`; `status="active" | "finished" | "error"`. `cds-progress-indicator` (`vertical`, `space-equally`) with `cds-progress-step state="incomplete" | "current" | "complete" | "invalid"`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-progress-bar--determinate ; https://web-components.carbondesignsystem.com/?path=/story/components-progress-indicator--default ; https://web-components.carbondesignsystem.com/?path=/story/components-progress-indicator--interactive

### C-PROGRESS-1 · Bar width between 48 px and six columns · checkable
A progress bar is at least 48 px wide and at most six grid columns, never stretched across the whole window. Use `small` in cards, tables and side panels and `big` where there is room.
Source: https://carbondesignsystem.com/building-blocks/core/components/progress-bar/guidelines (Height, Width)
Check: DOM: `cds-progress-bar` width ≥ 48 px and ≤ 6 × column width at the current breakpoint.

### C-PROGRESS-2 · Label above, fixed; helper below; never text in the track · checkable
Every bar has a `label`, visually hidden only with `hide-label`. The label never changes during the process. Helper text (a percentage or "42/256 items") sits below or beside the bar. Error requires helper text. Text alignment is `inline` in tables, `indented` in side panels and dashboard cards, and default elsewhere.
Source: https://carbondesignsystem.com/building-blocks/core/components/progress-bar/guidelines (Anatomy, Text alignment, Labels)
Check: source: `label` non-empty on every `cds-progress-bar`; `status="error"` implies non-empty `helper-text`.

### C-PROGRESS-3 · Determinate never goes backwards · checkable
A determinate bar fills from 0 to 100 and never decreases or resets. An indeterminate bar may switch to determinate once progress is known.
Source: https://carbondesignsystem.com/building-blocks/core/components/progress-bar/guidelines (Determinate progress bar, Transitions)
Check: runtime: successive `value` attributes of one bar are non-decreasing.

### C-PROGRESS-4 · Steps: at least three, one current, vertical when possible · checkable
A progress indicator has ≥ 3 steps and exactly one `current`, with completed steps before it. Labels are one or two words, ideally verb + noun. Helper text marks optional steps or errors, and wraps rather than truncating.
Source: https://carbondesignsystem.com/building-blocks/core/components/progress-indicator/guidelines (When to use, States, Label, Alignment)
Check: source: ≥ 3 `cds-progress-step`; exactly one with `state="current"`; no `complete` step after the current one.

## C-TILE · Tile

Use for: flat containers that group related content, guide to a destination, offer choices, or hide and show detail. Tiles are the basis of cards. Not for: elevated secondary content (use modals, popovers or toggletips). Tiles carry no shadow.
Sizes: no size. The minimum height is a 2:1 width-to-height ratio. Tags: `cds-tile` (base), `cds-clickable-tile` (`href`), `cds-selectable-tile` (multi), `cds-radio-tile` inside `cds-tile-group` (single), `cds-expandable-tile` (`with-interactive` when it contains controls).
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-tile-feature-flag--clickable ; https://web-components.carbondesignsystem.com/?path=/story/components-tile-feature-flag--selectable ; https://web-components.carbondesignsystem.com/?path=/story/components-tile-feature-flag--expandable-with-interactive

### C-TILE-1 · No shadows, no elevation · checkable
Tiles sit on the page plane with no `box-shadow`. Use a layer token for contrast instead.
Source: https://carbondesignsystem.com/building-blocks/core/components/tile/guidelines (When not to use)
Check: DOM: computed `box-shadow` of every tile variant is `none`.

### C-TILE-2 · A clickable tile has one target · checkable
A clickable tile has no inner links or buttons. It shows an arrow icon (`$icon-interactive`) bottom right. Selectable tiles may hold an inner link only if it has its own target.
Source: https://carbondesignsystem.com/building-blocks/core/components/tile/guidelines (Clickable, Selectable)
Check: source: no `a`, `cds-link`, `cds-button` or `cds-icon-button` inside `cds-clickable-tile`.

### C-TILE-3 · Expandable mode depends on its content · checkable
An expandable tile without controls expands on a click anywhere. With controls it has `with-interactive` and expands only through its chevron button.
Source: https://carbondesignsystem.com/building-blocks/core/components/tile/guidelines (Expandable)
Check: source: a `cds-expandable-tile` containing interactive tags has `with-interactive`.

### C-TILE-4 · Groups share size in standard layout · checkable
In the standard layout every tile in a group has the same width and height. Masonry layouts vary one dimension only. Tiles keep a minimum aspect ratio of 2:1.
Source: https://carbondesignsystem.com/building-blocks/core/components/tile/guidelines (Sizing, Layout)
Check: DOM: tiles in a standard group have equal width and height; each tile height ≥ width / 2.

### C-TILE-5 · Links bottom left, buttons span the bottom · review
In base tiles, links go at the bottom left and buttons span the bottom width as calls to action.
Source: https://carbondesignsystem.com/building-blocks/core/components/tile/guidelines (Base alignment)

## C-ACCORDION · Accordion

Use for: progressive disclosure of sections that users do not read in full, especially in side panels and narrow spaces. Not for: content users will read entirely (use headings), or deep nesting (use the tree view).
Sizes: `cds-accordion size="sm" | "md" | "lg"` → 32 / 40 / 48 header height (default `md`). `alignment="end"` (default, chevron at the end) or `"start"`. `isflush` gives flush alignment.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-accordion--default

### C-ACCORDION-1 · Flush in panels; chevron at the end · checkable
In side panels and sidebars, use `isflush` so titles align with the surrounding text. The chevron stays at the end (`alignment` unset or `end`), and `start` is a rare tree-like exception. Keep one alignment per page.
Source: https://carbondesignsystem.com/building-blocks/core/components/accordion/guidelines (Flush alignment, Icon alignment)
Check: source: all `cds-accordion`s on one view share one `alignment` value; accordions inside side panels have `isflush`.

### C-ACCORDION-2 · Starts collapsed; several sections can be open · checkable
All items render collapsed by default, and users may open several at once. Content never scrolls inside one panel: the whole accordion scrolls, and never horizontally.
Source: https://carbondesignsystem.com/building-blocks/core/components/accordion/guidelines (States, Scrolling content)
Check: source: no `cds-accordion-item` has `open` in the initial model unless restoring user state; DOM: no panel has its own vertical scrollbar.

### C-ACCORDION-3 · Titles are headings · review
Titles are brief and descriptive and wrapped in the heading level that fits the page outline.
Source: https://carbondesignsystem.com/building-blocks/core/components/accordion/guidelines (Title)

## C-TREE · Tree view

Use for: navigating hierarchies more than one level deep, such as file systems. This is the IDE's file and outline tree. Not for: product navigation (use the side nav), single-level expansion (use an accordion or data table), or showing and hiding page UI.
Sizes: `cds-tree-view size="sm"` 32 px nodes (default) or `"xs"` 24 px. `cds-tree-node` has `label`, `selected` and `disabled`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-treeview--with-icons

### C-TREE-1 · Two node sizes only, stacked flush · checkable
Nodes are 32 px (`sm`) or 24 px (`xs`, for deep or dense trees) with 0 px between nodes.
Source: https://carbondesignsystem.com/building-blocks/core/components/tree-view/guidelines (Sizing, Stacking nodes)
Check: source: `size` is `sm` or `xs`; DOM: node row heights equal that value and consecutive nodes touch.

### C-TREE-2 · Icons on all nodes or none · checkable
If any node has an icon, every node at every level has one (for example folder for branches, document for leaves), so labels align. Labels on one level align vertically.
Source: https://carbondesignsystem.com/building-blocks/core/components/tree-view/guidelines (Node icons, Aligning icons); https://carbondesignsystem.com/building-blocks/core/components/tree-view/specifications
Check: source: within a `cds-tree-view`, either all `cds-tree-node`s have an icon slot child or none do.

### C-TREE-3 · Collapsed parent inherits the selection · review
When the branch holding the selected node is collapsed, that branch shows the selected state. Focus returns to the previously selected node, and arrow keys follow Carbon's tree keyboard model.
Source: https://carbondesignsystem.com/building-blocks/core/components/tree-view/guidelines (Selection indicator, Focus, Keyboard controls)

### C-TREE-4 · Long labels truncate with a Carbon tooltip · checkable
Over-long labels end in an ellipsis at the front, middle or end, and the full text appears in a Carbon tooltip, not `title` (see C-COMP-4).
Source: https://carbondesignsystem.com/building-blocks/core/components/tree-view/guidelines (Overflow content)
Check: DOM: truncated node labels (`scrollWidth > clientWidth`) have an associated `cds-tooltip`/`cds-definition-tooltip` and no `title`.

## C-SNIPPET · Code snippet

Use for: read-only code or commands the user copies. Inline snippets go in prose, single-line snippets hold one command, multi-line snippets hold blocks. Not for: editable code (use an editor surface or input).
Sizes: no size. `cds-code-snippet type="single"` (default), `"inline"` or `"multi"`. Other attributes: `hide-copy-button`, `feedback` (default "Copied!"), `tooltip-content` (default "Copy to clipboard"), `wrap-text`, and collapsed rows 3–15 by default.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-code-snippet--singleline ; https://web-components.carbondesignsystem.com/?path=/story/components-code-snippet--multiline ; https://web-components.carbondesignsystem.com/?path=/story/components-code-snippet--inline

### C-SNIPPET-1 · Type by length · checkable
Use `inline` within sentences and never let it span lines, `single` for one line (it scrolls horizontally), and `multi` for blocks. Terminal commands stay single-line with horizontal scroll.
Source: https://carbondesignsystem.com/building-blocks/core/components/code-snippet/guidelines (Variants, Single line, Multi-line)
Check: source: `type` set explicitly; `type="single"` content contains no newline; `type="inline"` content contains no newline.

### C-SNIPPET-2 · Copy gives feedback in a tooltip · checkable
The copy button confirms success in its tooltip with short feedback text, and focus stays on the button.
Source: https://carbondesignsystem.com/building-blocks/core/components/code-snippet/guidelines (Copy button tooltip, Copy to clipboard)
Check: source: when the copy button is shown, `feedback` is non-empty (default or custom).

### C-SNIPPET-3 · Long blocks collapse or scroll · review
Multi-line snippets over nine lines either use Show more / Show less (a ghost button) or scroll vertically. On a non-background layer, use the layer-aware token (`$field-02`) rather than custom colours.
Source: https://carbondesignsystem.com/building-blocks/core/components/code-snippet/guidelines (Multi-line overflow content, Light)

## C-CRUMB · Breadcrumb

Use for: showing the position in a hierarchy deeper than two levels and moving up. Not for: replacing primary navigation, single-level products, or multistep flows (use the progress indicator).
Sizes: `cds-breadcrumb size="sm"` (16 px line, `$label-01`, used in page headers and dense spots) or `"md"` (18 px line, `$body-compact-01`, the default, used when there is no page header).
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-breadcrumb--default ; https://web-components.carbondesignsystem.com/?path=/story/components-breadcrumb--breadcrumb-with-overflow-menu

### C-CRUMB-1 · Placed top left, under the header, above the title · review
The breadcrumb sits at the top left of the page, below the shell header and above the page title. Use one breadcrumb variant (location- or path-based) across the product.
Source: https://carbondesignsystem.com/building-blocks/core/components/breadcrumb/guidelines (Placement, Variants)

### C-CRUMB-2 · Current page omitted, or last and not a link · checkable
By default the current page is not in the trail. If it is included, it comes last, is not a link, and is marked `is-currentpage`, which Carbon renders with `aria-current`.
Source: https://carbondesignsystem.com/building-blocks/core/components/breadcrumb/guidelines (Modifiers); `vendor/carbon-builder/references/implementation-guardrails.md` (§8 Breadcrumb current item)
Check: source: only the last `cds-breadcrumb-link` may have `is-currentpage`, and that one has no `href`.

### C-CRUMB-3 · Never wraps; overflow keeps first and last two · checkable
The breadcrumb stays on one line. When space runs out, middle items fold into `cds-breadcrumb-overflow-menu`, keeping the first link and the last two visible (on small screens the overflow comes first, then one link).
Source: https://carbondesignsystem.com/building-blocks/core/components/breadcrumb/guidelines (Overflow content, Truncation)
Check: DOM: breadcrumb height equals one line height at every tested width; when an overflow menu exists, at most one link precedes it and two follow it.

## C-PAGER · Pagination

Use for: splitting large data. `cds-pagination` is the bar under a data table, and `cds-pagination-nav` pages on-page content. Not for: linear journeys (use progress controls and buttons).
Sizes: `cds-pagination size="xs" | "sm" | "md" | "lg"` → 24 / 32 / 40 / 48 (default `md`). `cds-pagination-nav size="sm" | "md" | "lg"`. The shipped nav default is `lg` 48 while Carbon's docs say `md`, so always set it.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-pagination--default ; https://web-components.carbondesignsystem.com/?path=/story/components-pagination-nav--default

### C-PAGER-1 · Pagination matches the table and touches it · checkable
Under a table, pagination uses the table's row size (`xl` tables use `lg`) and sits directly below it with no gap.
Source: https://carbondesignsystem.com/building-blocks/core/components/pagination/guidelines (Data table size pairings, Placement)
Check: see C-TABLE-2.

### C-PAGER-2 · Pagination nav floats under its content, right-aligned by default · review
Page navigation sits below the content it pages, aligned right (or left). Ellipsis overflow buttons appear between pages, never at the ends.
Source: https://carbondesignsystem.com/building-blocks/core/components/pagination/guidelines (Placing pagination nav on a page, Overflow content)

### C-PAGER-3 · Keep Carbon's labels · review
Keep the default "Items per page" and range texts unless a use case truly needs a change. At the small breakpoint the selects drop out, but totals and previous/next remain.
Source: https://carbondesignsystem.com/building-blocks/core/components/pagination/guidelines (Label text, Responsive behavior)

## C-CHECK · Checkbox

Use for: zero or more independent choices, filters, batch selection and agreeing to terms. Not for: mutually exclusive choices (use radio buttons) or settings that apply instantly (use a toggle).
Sizes: no size; the box is 16 px. `cds-checkbox` has `label-text`, `helper-text`, `invalid`, `warn`, `readonly`, `hide-label` and `indeterminate`. `cds-checkbox-group` has `legend-text`, `orientation` and group `helper-text`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-checkbox--default

### C-CHECK-1 · Every checkbox has a label in code · checkable
Each `cds-checkbox` has non-empty `label-text`, even when it is visually hidden with `hide-label`, as in table rows. A group of checkboxes uses `cds-checkbox-group` with `legend-text`, unless a parent group already labels it.
Source: https://carbondesignsystem.com/building-blocks/core/components/checkbox/guidelines (Checkbox labels, Group labels)
Check: source: `label-text` non-empty on each `cds-checkbox`; two or more sibling checkboxes are wrapped in `cds-checkbox-group` with `legend-text`.

### C-CHECK-2 · Labels wrap, never truncate · checkable
Labels are under three words where possible. Long labels wrap beneath, top-aligned with the box, and never truncate.
Source: https://carbondesignsystem.com/building-blocks/core/components/checkbox/guidelines (Overflow content)
Check: app CSS applies no `text-overflow: ellipsis` / `white-space: nowrap` to checkbox labels.

### C-CHECK-3 · Vertical groups; parent is tri-state · review
Arrange groups vertically when possible. A parent checkbox selects or clears all its children and shows indeterminate when only some are selected. Groups sit 32 px from the next component (24 or 16 px in dense forms).
Source: https://carbondesignsystem.com/building-blocks/core/components/checkbox/guidelines (Alignment, Placement, Nesting)

## C-RADIO · Radio button

Use for: exactly one choice from a small set in forms, settings or tables. Not for: multiple choices (use checkboxes) or long lists (use select or dropdown).
Sizes: no size. `cds-radio-button-group` has `legend-text`, `orientation`, `label-position`, `helper-text`, `invalid-text` and `warn-text`. `cds-radio-button` has `label-text`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-radio-button--vertical

### C-RADIO-1 · Radios always live in a labelled group · checkable
Every `cds-radio-button` is inside a `cds-radio-button-group` with a shared `name` and a `legend-text`, unless a parent group already labels it. Every radio has `label-text`.
Source: https://carbondesignsystem.com/building-blocks/core/components/radio-button/guidelines (Anatomy, Group labels)
Check: source: each `cds-radio-button` has a `cds-radio-button-group` ancestor and non-empty `label-text`.

### C-RADIO-2 · Nothing preselected by default; one selected at most · checkable
A group starts with no selection unless the use case defines a safe default, and it never has more than one selected radio.
Source: https://carbondesignsystem.com/building-blocks/core/components/radio-button/guidelines (States)
Check: DOM: per group, count of `cds-radio-button[checked]` ≤ 1.

### C-RADIO-3 · Labels wrap, never truncate; vertical when possible · review
Labels are under three words and wrap beneath the control when longer. Groups stack vertically when possible and sit 32 px from the next component.
Source: https://carbondesignsystem.com/building-blocks/core/components/radio-button/guidelines (Overflow content, Alignment, Placement)

## C-TOGGLE · Toggle

Use for: binary settings that take effect immediately and are reversible. Not for: changes that need confirmation, more than two options, or values applied on submit (use a checkbox with a button).
Sizes: `cds-toggle` unset (default) gives a 24 px switch, and `size="sm"` gives a 16 px switch with a checkmark. Attributes: `label-text`, `label-a` (on text), `label-b` (off text), `hide-label`, `read-only`, `checked`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-toggle--default ; https://web-components.carbondesignsystem.com/?path=/story/components-toggle--small-toggle

### C-TOGGLE-1 · Default toggle shows a label and state text · checkable
A default-size toggle has non-empty `label-text`, `label-a` and `label-b`, and the state text is three words or fewer, written as adjectives ("On" or "Enabled"). A small toggle may hide them, for example in table rows, but keeps an accessible label.
Source: https://carbondesignsystem.com/building-blocks/core/components/toggle/guidelines (Anatomy, State text, Language); `vendor/carbon-builder/references/accessibility-rules.md` (Required Carbon props)
Check: source: `cds-toggle` without `size="sm"` has non-empty `label-text`, `label-a`, `label-b` (≤ 3 words each); every toggle has `label-text` or `aria-labelledby`.

### C-TOGGLE-2 · A toggle applies instantly · review
Flipping a toggle applies the change at once, with no Save button. If a confirmation or deferred apply is needed, use a checkbox instead.
Source: https://carbondesignsystem.com/building-blocks/core/components/toggle/guidelines (When to use, When not to use)

## C-NUMBER · Number input

Use for: small numeric values adjusted in a few steps. Not for: large ranges (use a slider) or continuous values such as prices and lengths (use a text input).
Sizes: `cds-number-input size="sm" | "md" | "lg"` → 32 / 40 / 48. Unset → 40. Fluid is 64. Attributes: `label`, `helper-text`, `min`, `max`, `step`, `readonly`, `invalid`, `warn`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-number-input--default

### C-NUMBER-1 · Always a label and a default value · checkable
Each number input has a non-empty `label` and a starting `value` (usually 1, sometimes 0).
Source: https://carbondesignsystem.com/building-blocks/core/components/number-input/guidelines (Label, Default values)
Check: source: `label` and `value` present on every `cds-number-input`.

### C-NUMBER-2 · Helper text states the limits · checkable
When `min` or `max` is set, the helper text states the range. Error and warning messages replace the helper text. Label, value and helper stay within two lines.
Source: https://carbondesignsystem.com/building-blocks/core/components/number-input/guidelines (Helper text, Overflow content)
Check: source: a `cds-number-input` with `min` or `max` has non-empty `helper-text`.

## C-TEXTAREA · Text area

Use for: free text longer than a few words. Not for: single values (use a text input).
Sizes: no `size`. The minimum height is 40 px with no maximum, and the user resizes height only. `cds-textarea` has `label`, `helper-text`, `rows`, `max-count` with a counter, `invalid`, `warn` and `readonly`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-text-input--default (Carbon's text area guidance shares the text input page; there is no separate textarea story in the index)

### C-TEXTAREA-1 · Labelled, resizable vertically only · checkable
Each `cds-textarea` has a non-empty `label`. Height is at least 40 px, and width is set by the layout, not by the user.
Source: https://carbondesignsystem.com/building-blocks/core/components/text-input/guidelines (Text area sizing, Resize handle)
Check: source: `label` non-empty; DOM: textarea min height ≥ 40 px and computed `resize` is `vertical` or `none`.

### C-TEXTAREA-2 · Counters stop input at the limit · review
With a character or word counter, input stops at the limit and a message says so.
Source: https://carbondesignsystem.com/building-blocks/core/components/text-input/guidelines (Character counter, Word counter)

## C-LINK · Link

Use for: navigation to a page, a site, an anchor, email or phone. Not for: actions that change data or state (use a button) or images as links (use a clickable tile).
Sizes: `cds-link size="sm" | "md" | "lg"` → 16 / 18 / 22 px line height (default `md`). `inline` underlines it, and `visited` is opt-in.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-link--default ; https://web-components.carbondesignsystem.com/?path=/story/components-link--inline

### C-LINK-1 · Links navigate; buttons act · checkable
Every `cds-link` has an `href` (page, anchor, `mailto:`, `tel:`). A link with only a click handler and no destination is a button in disguise.
Source: https://carbondesignsystem.com/building-blocks/core/components/link/guidelines (When not to use, Links that trigger actions)
Check: source: every `cds-link` has non-empty `href`; no `cds-link` has an `onClick` without `href`.

### C-LINK-2 · Inline in prose, standalone otherwise; icons only standalone · checkable
Links inside sentences use `inline` (underlined) and take no icon. Standalone links have no underline at rest and may carry an icon in the link colour: launch for external, arrow right for internal. Size matches the surrounding text.
Source: https://carbondesignsystem.com/building-blocks/core/components/link/guidelines (Variants, Sizing, Icon indicator)
Check: source: no `cds-link[inline]` has an icon slot child.

### C-LINK-3 · Distinct, meaningful link text · review
Link text names the destination. Do not use the same text for different destinations on one page, and avoid generic "read more".
Source: https://carbondesignsystem.com/building-blocks/core/components/link/guidelines (Link text)

## C-POPOVER · Popover

Use for: the base layer for content above the page, such as filter panels, quick edits and disclosure content with controls. Not for: nesting (a popover in a popover) or content wider than four columns (use a modal).
Sizes: no size; max width 352 px, about four columns. `cds-popover` has `align` (top, bottom, left, right with -start/-end), `caret` (default true), `autoalign`, `open`, and `tabtip` (the `tabTip` property; it turns the caret off and aligns `bottom-start`) for toolbar-attached popovers. Content goes in `cds-popover-content`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-popover--default ; https://web-components.carbondesignsystem.com/?path=/story/components-popover--tab-tip

### C-POPOVER-1 · Never nested; one open at a time · checkable
No popover is inside another popover's content, and at most one popover is open.
Source: https://carbondesignsystem.com/building-blocks/core/components/popover/guidelines (Overview, Nesting)
Check: source/DOM: no `cds-popover` (or `cds-toggletip`) descendant of `cds-popover-content`; count of `cds-popover[open]` ≤ 1.

### C-POPOVER-2 · Tip by trigger: caret for icon buttons, tab tip for toolbars · review
Use a caret when the trigger has no visible down state, such as icon buttons, with the trigger 4 px from the container. Use no tip when the trigger shows a down state. Use a tab tip with 0 px gap, square corners and flush edges for toolbar or header triggers.
Source: https://carbondesignsystem.com/building-blocks/core/components/popover/guidelines (Variants, Alignment, Corners)

### C-POPOVER-3 · Width within 352 px and vertical scrolling only · checkable
A popover container is at most 352 px wide. If it must scroll, only the body scrolls vertically while the header and footer stay fixed, and nothing bleeds off the page.
Source: https://carbondesignsystem.com/building-blocks/core/components/popover/specifications; https://carbondesignsystem.com/building-blocks/core/components/popover/guidelines (Overflow content)
Check: DOM: open popover content width ≤ 352 px and fully inside the viewport; `scrollWidth <= clientWidth`.

### C-POPOVER-4 · Only Carbon's container colours · review
Popover containers use `$layer-01`, `$layer-02` or `$background-inverse`, with 2 px corners. Tab-tip popovers have straight corners.
Source: https://carbondesignsystem.com/building-blocks/core/components/popover/guidelines (Colors, Corners)

## C-LAYER · Layer

Use for: making layer-aware (contextual-token) components pick the right background, field and border tokens when nested on surfaces such as panel, card and card-in-panel. Not for: decoration or arbitrary greys.
Sizes: `cds-layer level="0" | "1" | "2"` (default 0; nested layers bump the level automatically, capped at 2). `with-background` paints the layer's background.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-layer--default ; https://web-components.carbondesignsystem.com/?path=/story/components-layer--with-background

### C-LAYER-1 · Nesting sets the level; never set `level` by hand · checkable
Levels come from nesting `cds-layer` elements, up to three deep, which map to the 01, 02 and 03 token sets. Writing `level` manually breaks the automatic system. Use `with-background` when the surface should visibly change colour.
Source: `vendor/carbon-builder/references/implementation-guardrails.md` (§8 Layer system); https://carbondesignsystem.com/building-blocks/foundations/color/guidelines (Using the layer component)
Check: source: no `attribute "level"` on `cds-layer`; nesting depth of `cds-layer` ≤ 3.

### C-LAYER-2 · Light themes alternate, dark themes step lighter · review
In White and Gray 10 themes, layers alternate between White and Gray 10. In Gray 90 and Gray 100, each layer is one step lighter. A component placed on a layer uses the next layer's tokens, for example a field on `$layer-01` uses `$field-02`. Layering is never faked with custom greys or shadows.
Source: https://carbondesignsystem.com/building-blocks/foundations/color/overview (Layering model); https://carbondesignsystem.com/building-blocks/foundations/color/guidelines (Applying layering tokens in a layout)
