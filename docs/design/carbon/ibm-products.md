# Carbon: Carbon for IBM Products

What Carbon for IBM Products offers on top of Carbon core, component by component and pattern by pattern: what each is for, its key usage rules, its status in the IBM Products Storybook (stable, preview, preview candidate, deprecated, pattern, utility) and where we can get it as a web component. The big fact for TeaIDE: with Carbon v12 the valuable IBM Products components are being moved into Carbon core, and the installed `@carbon/web-components` 2.66 already ships most of them as `cds-*` elements (side panel, composable tearsheet, composable page header, notifications panel, guide banner, interstitial screen, options tile, edit in place, coachmark, user avatar, big number, truncated text, full-page error, add-select, resizer, action set). `@carbon/ibm-products-web-components` (0.53, `c4p-*` tags) holds the same set plus `c4p-about-modal` and `c4p-checklist`; `@carbon/ibm-products` (React, 2.104) is going into minimal maintenance. The detailed IBM Products usage pages live on an IBM-internal site; the public rules below come from the Storybook docs (MDX in the repo), the v12 migration page, the public v10 create-flows pattern, Carbon's core patterns and the shipped element sources.

Sources:
- https://ibm-products.carbondesignsystem.com/ (React Storybook; categories Components, Preview, Preview Candidate, Patterns, Utilities, Deprecated; `index.json`)
- https://ibm-products.carbondesignsystem.com/?path=/docs/overview-migration-to-carbon-v12--overview (source: `packages/ibm-products/.storybook/MigrationToCarbon/MigrationToCarbon.mdx`)
- https://ibm-products-web-components.carbondesignsystem.com/ (IBM Products web-components Storybook, `index.json`)
- https://web-components.carbondesignsystem.com/ (Carbon core web-components Storybook, `index.json`)
- https://github.com/carbon-design-system/ibm-products/tree/main/packages/ibm-products/src/components, `.../src/patterns`, `.../packages/ibm-products-web-components/src/components` (component MDX docs)
- https://www.npmjs.com/package/@carbon/ibm-products-web-components (0.53.0 tarball: `es/components/*`, `@element` tags)
- https://v10.carbondesignsystem.com/community/patterns/create-flows (public create-flows rules and widths)
- https://www.carbondesignsystem.com/building-blocks/core/patterns/empty-states.md, `.../core/patterns/status-indicators.md`, `.../foundations/2x-grid/guidelines.md` (grid influencers)
- `shell/node_modules/@carbon/web-components/es/components/{side-panel,tearsheet,page-header,page-header-deprecated,notification-panel,guide-banner,interstitial-screen,options-tile,edit-in-place,coachmark,user-avatar,big-number,truncated-text,full-page-error,add-select,resizer,action-set,card}/` (tags, attributes, defaults, sizes)
- `shell/node_modules/@carbon-labs/wc-empty-state` 0.22 (`clabs-empty-state`)
- `vendor/carbon-builder/references/implementation-guardrails.md` §1 and §3, `carbon-labs.md`

Story URL prefixes used below: React `https://ibm-products.carbondesignsystem.com/?path=/story/`, IBM WC `https://ibm-products-web-components.carbondesignsystem.com/?path=/story/`, core WC `https://web-components.carbondesignsystem.com/?path=/story/`.

### C-X-STATUS-1 · Status and availability decide what we may use · checkable
Use stable pieces, and preview pieces only where they are the named replacement; never a deprecated one. Take the element from `@carbon/web-components` 2.66 when it is there (`cds-*`), from `@carbon/ibm-products-web-components` (`c4p-*`) only if core lacks it, and treat React-only pieces as compositions of `cds-*` parts that follow the same guideline (or, last resort, a port). Availability: **core** = in installed `@carbon/web-components` 2.66; **c4p-wc** = only in `@carbon/ibm-products-web-components`; **React** = React-only.

| Name | Purpose | Status (IBM Products Storybook / v12 plan) | Availability (tag) |
| --- | --- | --- | --- |
| Tearsheet (composable, `preview__Tearsheet`) | Large dialog: header, nav, influencer, main, summary, footer | Preview → stable in v12 (core WC Storybook lists it under Components) | core `cds-tearsheet` + `-header`, `-header-content`, `-navigation-bar`, `-scroller`, `-body`, `-influencer`, `-summary-content`, `-footer`, `-stack`; also c4p `c4p-preview-tearsheet` |
| Tearsheet, TearsheetNarrow (legacy) | Same, monolithic | Deprecated → composable Tearsheet (`variant="narrow"`) | (do not use) |
| SidePanel | In-context panel for details, edit, create | Stable → core as-is in v12 | core `cds-side-panel` (c4p `c4p-side-panel`) |
| PageHeader (composable, `preview__PageHeader`) | Page title zone: breadcrumb bar, content, tabs | Preview → stable in v12 (core WC Storybook: Components/PageHeader) | core `cds-page-header` + `-breadcrumb`, `-breadcrumbs-set`, `-title-breadcrumb`, `-content`, `-content-text`, `-actions-set`, `-tags-set`, `-hero-image`, `-tabs`, `-scroller` |
| PageHeader (legacy) and core `page-header-deprecated` | Old page header | Deprecated → composable PageHeader | (do not use) |
| Datagrid (+ extensions) | Data-driven table on DataTable | Deprecated → Carbon core DataTable | React; replacement core `cds-table` family |
| DataSpreadsheet | Spreadsheet grid | Deprecated, no replacement | React (do not use) |
| EmptyState prebuilt patterns (EmptyState, NoData, NotFound, Error, Unauthorized, NoTags, Notifications) | Zero-data, no-results, error states | Pattern (EmptyStateV2 component deprecated) | React patterns; Labs `clabs-empty-state` installed; core WC example `examples-emptystate--*` |
| NotificationsPanel | Header flyout listing notifications | Stable → core in v12 | core `cds-notification-panel`, `cds-notification`, `cds-notification-footer` |
| Create flows: CreateModal, CreateSidePanel, CreateTearsheetNarrow, CreateTearsheet, CreateFullPage | Recipes for creating a resource | Components deprecated → patterns | Patterns (React and IBM WC Storybooks); built from core parts |
| Guidebanner | Collapsible banner of guide cards at page top | Preview candidate → preview in v12 | core `cds-guide-banner`, `cds-guide-banner-element` |
| UserAvatar | Initials, image or icon for a user | Stable | core `cds-user-avatar` |
| UserProfileImage | Old avatar | Deprecated → UserAvatar | (do not use) |
| AboutModal | Product name, version, legal | Deprecated as component → pattern | c4p-wc `c4p-about-modal`; compose on `cds-modal` |
| APIKeyModal | Create or edit an API key | Deprecated → "Generate an API key" pattern | React; compose on `cds-modal` |
| Cascade | Staggered entrance of children | Utility → Carbon Labs | React |
| Checklist | Onboarding task list with progress | Stable in c4p → Carbon Labs | c4p-wc `c4p-checklist` (+ `-group`, `-item`, `-chart`, `-icon`) |
| ConditionBuilder | Build property/operator/value rules | Preview candidate → stable in v12 (WC port later) | React |
| EditInPlace (inline edit) | Edit a value where it is shown | Stable | core `cds-edit-in-place` |
| ExportModal | Export/download dialog | Deprecated → Export pattern | React; compose on `cds-modal` |
| ImportModal | Import/upload dialog | Deprecated → Import and upload pattern | React; compose on `cds-modal` + `cds-file-uploader` |
| FilterPanel (+ accordion, checkbox, group, search) | Side filter panel | Deprecated → Carbon filtering pattern | React; compose |
| InterstitialScreen | First-run welcome, single or multi-step | Stable | core `cds-interstitial-screen` + `-header`, `-body`, `-body-item`, `-footer` |
| OptionsTile | Disclosure tile of related settings, optional toggle | Stable | core `cds-options-tile` |
| ProductiveCard, ExpressiveCard | Cards | To be deprecated → composable Card | React; replacement core `cds-card` family (preview in core Storybook) |
| GetStartedCard | Onboarding card | Preview candidate → becomes a Card pattern | React |
| RemoveModal | Confirm deletion | Deprecated → "Delete and remove" pattern | React; compose on `cds-modal` |
| Saving | Save status, manual and auto | Deprecated → Saving pattern | React; compose |
| StatusIcon, StatusIndicator, StatusIndicatorStep | Status glyphs, multi-step status | Deprecated → core status indicators | replacement core `cds-icon-indicator`, `cds-shape-indicator` (preview), `cds-progress-indicator`, `cds-inline-loading` |
| TagOverflow | Tag row with "+N" overflow toggletip | Stable → core in v12 (replaces TagSet) | React; compose |
| TagSet | Old tag overflow | Deprecated → TagOverflow | (do not use) |
| Toolbar | Generic toolbar | Deprecated, no adoption, not migrating | React (do not use) |
| WebTerminal | Terminal surface opened from the header | Component deprecated → WebTerminal pattern | React; port |
| Coachmark (composable) | Just-in-time hint anchored to a beacon | Preview → stable in v12 (core WC Storybook: Components/Onboarding/Coachmark) | core `cds-coachmark` + `-header`, `-body`, `-beacon`, `-tagline` |
| Coachmark, CoachmarkFixed, CoachmarkStack (legacy) | Old coachmarks | Deprecated → composable Coachmark + Coachmark patterns | (do not use) |
| Decorator family | Key/value decorators | Deprecated, no adoption | (do not use) |
| DelimitedList | Comma-joined list | Deprecated | (do not use) |
| DescriptionList | Term/description pairs | Deprecated | replacement core `cds-structured-list` |
| ScrollGradient | Fade showing more scrollable content | Utility → core utility in v12 | React; port |
| TruncatedText | Clamp to N lines, tooltip or expand | Utility, stable | core `cds-truncated-text` |
| TruncatedList | Show N items, expand rest | Utility → Carbon Labs | React |
| BigNumber | Large KPI value in small space | Preview candidate → preview in v12 | core `cds-big-number`, `cds-big-number-skeleton` |
| AddSelect (composable) | Choose items from flat or hierarchical sets | Preview → stable in v12 | core `cds-add-select` + `-body`, `-column`, `-row`, `-item-panel`, `-selection-summary`, `-selection-summary-item` |
| SingleAddSelect, MultiAddSelect | Old monolithic add-select | Deprecated → AddSelect patterns | (do not use) |
| FullPageError | Page unavailable (403, 404, custom) | Stable → core | core `cds-full-page-error` |
| HTTPError403/404/Other | Old error pages | Deprecated → FullPageError | (do not use) |
| Resizer | Draggable split between panels | Stable utility (from Labs) → core | core `cds-resizer-grid`, `-panel`, `-handle`, `-handle-pivot` |
| ActionSet | Footer button group for panels/tearsheets | Utility | core `cds-action-set` |
| InlineTip, NonLinearReading | Onboarding tips, layered reading | Preview candidate → Carbon Labs | React |
| Nav, SearchBar, StringFormatter, ActionBar, EditFullPage/EditSidePanel/EditTearsheet(Narrow)/EditUpdateCards | Assorted | Deprecated | replacements: `cds-side-nav`, `cds-search`, `cds-truncated-text`, page-header actions, side panel/tearsheet compositions |

Source: https://ibm-products.carbondesignsystem.com/?path=/docs/overview-migration-to-carbon-v12--overview; Storybook `index.json` categories; `shell/node_modules/@carbon/web-components/es/components/*` (`@element`/`carbonElement` tags); `@carbon/ibm-products-web-components` 0.53 tarball
Check: shell source contains no tag or import of a row marked "do not use" or deprecated (`c4p-tearsheet`, legacy `page-header-deprecated` import path, `UserProfileImage`, `TagSet`, ...); every `c4p-*` tag used has no `cds-*` equivalent in 2.66.

### C-X-STATUS-2 · One package, core first · checkable
Do not add `@carbon/ibm-products-web-components` for anything core already ships; the IBM Products packages are entering minimal maintenance after v12 and core gets the migrated, v12-styled versions. The React package is never used in the shell.
Source: https://ibm-products.carbondesignsystem.com/?path=/docs/overview-migration-to-carbon-v12--overview; `vendor/carbon-builder/references/implementation-guardrails.md` §3
Check: `shell/package.json` has no `@carbon/ibm-products`; `@carbon/ibm-products-web-components` appears only if some used `c4p-*` tag lacks a core equivalent.

## Tearsheet

### C-X-TEARSHEET-1 · Zones and variants · checkable
A tearsheet is a mostly full-screen dialog that keeps the page partly visible behind an overlay. Zones: header (title, description, label, actions), optional navigation bar under the header (tabs), optional influencer on the left (steps, filters), main body, optional summary on the right, footer actions. `variant="wide"` (default) or `"narrow"` (480 px dialog); influencer and summary exist only in wide and, on small screens or in narrow, are reached through side panels. The header collapses on scroll (opt out with `disable-header-collapse` on `cds-tearsheet-header`).
Source: `packages/ibm-products/src/components/Tearsheet/next/Tearsheet.mdx`; `shell/node_modules/@carbon/web-components/es/components/tearsheet/tearsheet.d.ts`, `tearsheet.scss.js`
Check: every `cds-tearsheet` has an explicit `variant`; `cds-tearsheet-influencer` and `cds-tearsheet-summary-content` never appear inside `variant="narrow"`; narrow dialog width computes to 480 px at ≥ 672 px.

### C-X-TEARSHEET-2 · Wide only for real complexity · review
Narrow: medium complexity, or what would be a modal whose content scrolls; group fields with section headers. Wide: two or more distinct steps (vertical progress indicator in the influencer, 256 px default, 320 px for long step labels), or one step with interactive selection, diagrams or tables. Never a wide tearsheet for a one-step, low-complexity task.
Source: https://v10.carbondesignsystem.com/community/patterns/create-flows
Reference: core WC `components-tearsheet--with-influencer`, `components-tearsheet--with-steps`, `components-tearsheet--narrow-tearsheet`.

### C-X-TEARSHEET-3 · Footer actions and stacking · checkable
Wide multi-step footer: primary "Next" (becomes "Create" on the last step), secondary "Back" (disabled on step one), ghost "Cancel"; narrow: primary action plus "Cancel". Buttons live in `cds-tearsheet-footer` (an action set), not in the body. Stacked tearsheets go through `cds-tearsheet-stack`.
Source: https://v10.carbondesignsystem.com/community/patterns/create-flows; `shell/node_modules/@carbon/web-components/es/components/tearsheet/`
Check: buttons of a tearsheet are descendants of `cds-tearsheet-footer`; on step 1 the Back button is `disabled`; nested open tearsheets are wrapped in `cds-tearsheet-stack`.

## Side panel

### C-X-SIDEPANEL-1 · Sizes, placement, modes · checkable
Side panels keep the user in the page while navigating, viewing details, editing or configuring. `size`: xs 256, sm 320, md 480 (default), lg 640, xl 1040, 2xl 1280 px (never narrower than 256 px, never wider than the viewport); `placement` right (default) or left. Slide-over floats above the page (`include-overlay` dims it); `slide-in` pushes the page content (point `selector-page-content` at it) and is a grid influencer that reduces the columns. `resizable` adds a Carbon resizer.
Source: `shell/node_modules/@carbon/web-components/es/components/side-panel/side-panel.d.ts`, `defs.js`, `side-panel.scss.js`; https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md (Slide-in side panels)
Check: every `cds-side-panel` has explicit `size` and `placement`; `slide-in` panels have `selector-page-content`; panel width equals the size table ±1 px.

### C-X-SIDEPANEL-2 · When a side panel is right · review
Use it for medium-complexity tasks where the page must stay visible and usable (a create side panel is 480 px with no overlay). Do not use it for high-complexity flows that need a progress indicator (use a wide tearsheet) or for one or two fields (inline or modal).
Source: https://v10.carbondesignsystem.com/community/patterns/create-flows; `packages/ibm-products/src/patterns/CreateSidePanel/CreateSidePanel.mdx`
Reference: IBM WC `components-sidepanel--slide-in`, `components-sidepanel--with-action-toolbar`; React `components-sidepanel--panel-with-second-step`.

## Page header

### C-X-PAGEHEADER-1 · Three zones, composed · checkable
`cds-page-header` holds three optional zones: the breadcrumb bar (`cds-page-header-breadcrumb` with `cds-breadcrumb`, `content-actions` and `page-actions` slots), the content zone (`cds-page-header-content` with `title`, `icon` slot, `contextual-actions` slot for tags/status, `cds-page-header-content-text` subtitle), and the tabs bar (`cds-page-header-tabs` with `cds-tabs`; tab panels live outside the header). Page actions collapse into an overflow menu as width shrinks; when scrolled, the title collapses into the breadcrumb bar.
Source: `packages/ibm-products-web-components/src/components/page-header/page-header.mdx`; `packages/ibm-products/src/components/PageHeader/next/PageHeader.mdx`; `shell/node_modules/@carbon/web-components/es/components/page-header/`
Check: no heading text or breadcrumb for a page outside its `cds-page-header`; `cds-tab-panel`-like content is not inside `cds-page-header-tabs`.

### C-X-PAGEHEADER-2 · On the grid · checkable
The page header follows the page grid (`full-width-grid` for the high-density IDE model, `narrow-grid` when the page uses narrow gutters). A hero image needs Carbon grid classes plus `within-grid`, and keeps 3:2 on small/medium and 2:1 on large screens. Breadcrumb-bar page actions default to md ghost buttons in React; in WC set `size` explicitly.
Source: `shell/node_modules/@carbon/web-components/es/components/page-header/page-header.js` (`full-width-grid`, `narrow-grid`); page-header MDX (hero image)
Check: `cds-page-header[full-width-grid]` matches `cds--css-grid--full-width` of the page body; every button in the header has a `size` attribute.
Reference: core WC `components-pageheader--tab-bar-with-tabs-and-tags`, `components-pageheader--content-with-contextual-actions-and-page-actions`, `components-pageheader--compact`.

## Datagrid (deprecated) → DataTable

### C-X-DATAGRID-1 · Use Carbon core DataTable · checkable
Datagrid is deprecated and React-only. Tables are `cds-table` with its toolbar, batch actions, expansion, selection, sorting, pagination and skeleton parts; size is set explicitly (default lg 48 px), and an empty table is replaced by an empty state (no header row).
Source: https://ibm-products.carbondesignsystem.com/?path=/docs/deprecated-datagrid--overview; https://www.carbondesignsystem.com/building-blocks/core/patterns/empty-states.md
Check: no `Datagrid`; every `cds-table` has `size`; an empty table renders no `cds-table-head`.
How we get it: core `cds-table`, `cds-table-toolbar`, `cds-table-batch-actions`, `cds-table-expanded-row`, `cds-pagination`. Reference: core WC `components-datatable-toolbar--small-persistent-toolbar`, `components-datatable-batch-actions--default`, `components-datatable-expansion--default`.

## Empty state

### C-X-EMPTYSTATE-1 · Anatomy and kinds · review
Optional image, a short title (phrased positively where possible: "Start by adding data assets"), a body that names the next action, then an optional primary action (button or link in the copy) and optional secondary link. Kinds: no data (first use), user action (no search results, task completed), error management (permissions, system issue, configuration needed), each saying why there is nothing and what to do, in plain words with no codes. One main action, no dead ends.
Source: https://www.carbondesignsystem.com/building-blocks/core/patterns/empty-states.md; `packages/ibm-products/src/components/EmptyStates/EmptyState.mdx`

### C-X-EMPTYSTATE-2 · Layout and size · checkable
Elements form a left-aligned block (small tiles: image centred above left-aligned text); in large spaces either a wider left margin or the block centred in the space, image above (wide images) or to the left (tall images). Prebuilt sizes are `lg` and `sm`; tight spaces drop the image. The empty state replaces the element it stands for. With several visible at once, use text only and tertiary buttons.
Source: https://www.carbondesignsystem.com/building-blocks/core/patterns/empty-states.md; `shell/node_modules/@carbon-labs/wc-empty-state/es/components/empty-state/src/empty-state.d.ts`
Check: at most one `kind="primary"` button across visible empty states; empty states in containers < 320 px wide have no image.
How we get it: compose `cds-stack` (gap 5) of a Carbon pictogram (≥ 48 px), heading-compact-02 title, body-01 text and `cds-button`/`cds-link`; or `clabs-empty-state` (`kind` error, noData, noTags, notFound, notifications, unauthorized; `size` sm/lg; `illustration-theme` light/dark), which is a Labs package already in `shell/package.json`. Reference: core WC `examples-emptystate--empty-state-in-ui`, `examples-emptystate--empty-state-pictogram`; React `patterns-prebuilt-patterns-empty-states-nodataemptystate--with-action-and-link`.

## Notifications panel

### C-X-NOTIFPANEL-1 · Header flyout with today / previous · checkable
Opened from a header global action (a numbered badge is allowed only on that 48 px button); lists notifications grouped "Today" and "Previous", with dismiss-all, a do-not-disturb toggle, an empty state, and a footer link to all notifications. Configure the labels (`title-text`, `today-text`, `previous-text`, `dismiss-all-label`, `empty-state-label`, `donot-disturb-label`).
Source: `shell/node_modules/@carbon/web-components/es/components/notification-panel/notification-panel.d.ts`; https://www.carbondesignsystem.com/building-blocks/core/patterns/status-indicators.md (Badge indicator)
Check: `cds-notification-panel` is triggered by a `cds-header-global-action`; its trigger badge text ≤ 3 characters.
Reference: IBM WC `components-notificationpanel--default`, `components-notificationpanel--empty-state`.

## Create flows (patterns)

### C-X-CREATE-1 · Choose the container by complexity · review
Inline for quick simple items. Modal for 1 to 2 fields or transitional creates; never more than 4 fields or a scrolling modal. Side panel (480 px, no overlay) for medium complexity with page context. Narrow tearsheet for medium complexity or a modal that would scroll. Wide tearsheet for two or more steps. Full page only when the product cannot be used until creation is done; it is rare and does not replace a wide tearsheet.
Source: https://v10.carbondesignsystem.com/community/patterns/create-flows; `packages/ibm-products/src/patterns/Create*/*.mdx`

### C-X-CREATE-2 · Buttons and steps · checkable
Modal, side panel and narrow tearsheet: primary "Create", secondary "Cancel". Wide tearsheet and full page: "Next" / "Back" / ghost "Cancel", Back disabled on step 1, Next becomes "Create" on the last step, sticky footer, vertical progress indicator on the left (256 px, 320 px for long labels); full-page buttons are 64 px. Cancel in a full page returns to the previous page.
Source: https://v10.carbondesignsystem.com/community/patterns/create-flows
Check: in multi-step flows, step 1 Back is disabled, last-step primary label is "Create"; full-page footer buttons have block-size 64 px; progress indicator is `cds-progress-indicator[vertical]` in the influencer.
How we get it: React components are deprecated; compose `cds-modal` / `cds-side-panel` / `cds-tearsheet` with `cds-progress-indicator`, `cds-form`, `cds-text-input`, `cds-action-set`. Reference: React `patterns-create-flows-createtearsheet--multi-step-tearsheet`, `patterns-create-flows-createsidepanel--create-side-panel`, `patterns-create-flows-create-modal--with-form-validation`.

## Guide banner

### C-X-GUIDEBANNER-1 · Page-top onboarding, collapsible · review
Sits at the top of a page or page-level tab to introduce foundational concepts; a collapsible banner holding a horizontally scrolling row of guide elements with next/previous controls. Use it for orientation on first visits, not for alerts (those are notifications). Preview status: allowed as the named replacement, set `title-text`, `collapse-text`, `expand-text`.
Source: `packages/ibm-products/src/components/Guidebanner/Guidebanner.mdx`; `shell/node_modules/@carbon/web-components/es/components/guide-banner/`
Reference: IBM WC `components-onboarding-guidebanner--collapsible`, `components-onboarding-guidebanner--few-insights`.

## User avatar

### C-X-USERAVATAR-1 · Initials, image or icon with a tooltip · checkable
Represents a user or group: initials from `name` on a coloured background (default `order-1-cyan`), an `image` with `image-description`, or a user icon. A `tooltip-text` names the person (Carbon tooltip, never `title`). Avatars in overflow use the TagOverflow pattern.
Source: `packages/ibm-products/src/components/UserAvatar/UserAvatar.mdx`; `shell/node_modules/@carbon/web-components/es/components/user-avatar/user-avatar.js`
Check: every `cds-user-avatar` has `name` or `image`+`image-description` and `tooltip-text`; explicit `size`.
Reference: IBM WC `components-useravatar--with-image`; React `components-tagoverflow--user-avatars-with-overflow-count`.

## About modal (deprecated → pattern)

### C-X-ABOUTMODAL-1 · Product info in a passive modal · review
Shows product name, version, copyright and licence (optionally links and technologies used), opened by the user and dismissible; no other task in it.
Source: `packages/ibm-products/src/components/AboutModal/AboutModal.mdx`; migration page (About modal deprecated, kept as example pattern)
How we get it: `cds-modal` (passive) with `cds-modal-header`, `cds-modal-body`, logo, `cds-link` list, legal text in `legal-01`; `c4p-about-modal` exists but we do not add the package for it. Reference: React `patterns-about-modal--with-additional-content`.

## Generate an API key (pattern)

### C-X-APIKEY-1 · Purpose, security, destination · review
The flow states what the key is for, its security implications and where it will be used; the generated key appears in a masked field with a "Show key" toggle, a copy action and an optional download (for example JSON); errors appear in the same dialog; editing is a separate variant of the same flow.
Source: `packages/ibm-products/src/patterns/GenerateAnAPIKey/GenerateAnAPIKey.mdx`
How we get it: `cds-modal` + `cds-password-input` (show/hide) + `cds-copy-button` + `cds-inline-loading` + `cds-inline-notification`. Reference: React `patterns-generate-an-api-key--generate`, `--instant-generate`.

## Cascade (utility, React-only)

### C-X-CASCADE-1 · Staggered entrance within motion limits · checkable
Children enter one after another. There is no element to import.
Source: https://ibm-products.carbondesignsystem.com/?path=/story/utilities-cascade--with-grid
Check: follows C-MOTION-5 (stagger, total ≤ 500 ms) and C-MOTION-2/3 tokens.
How we get it: CSS animation delays on grid columns using the entrance-productive curve and moderate-01/02 durations; no new component.

## Checklist (c4p-wc only, → Labs)

### C-X-CHECKLIST-1 · Onboarding progress list · review
Tracks onboarding tasks with states not started, in progress, complete; items can be clickable; a header shows progress. It is moving to Carbon Labs, so it is not a default choice.
Source: `packages/ibm-products/src/components/Checklist/Checklist.mdx`; migration page
How we get it: prefer composing `cds-progress-bar` + `cds-contained-list` with `cds-icon-indicator`/Carbon status icons; `c4p-checklist` only with an explicit decision. Reference: IBM WC `components-onboarding-checklist--default`.

## Condition builder (React-only, preview candidate)

### C-X-CONDITIONBUILDER-1 · Property, operator, value rows · review
Lets non-technical users build conditions without code: each condition is property + operator + value, combined with and/or, optionally nested.
Source: `packages/ibm-products/src/components/ConditionBuilder/ConditionBuilder.mdx`
How we get it: until the WC port lands, compose rows of `cds-dropdown` (property), `cds-dropdown` (operator), `cds-text-input`/`cds-combo-box`/`cds-date-picker` (value), `cds-icon-button` add/remove, all `size="sm"`, in a `cds-stack`. Reference: React `preview-candidate-conditionbuilder--condition-builder-hierarchical`.

## Edit in place

### C-X-EDITINPLACE-1 · Inline edit with save and cancel · checkable
Edits a single value where it is displayed; shows edit, save and cancel icon buttons with Carbon tooltips, supports `invalid`/`invalid-text`, `read-only` with a toggletip. Default `size` is sm; set it to match surrounding text.
Source: `shell/node_modules/@carbon/web-components/es/components/edit-in-place/edit-in-place.js`
Check: each `cds-edit-in-place` has `label-text` and explicit `size`.
Reference: IBM WC `components-editinplace--default`, `--invalid`, `--read-only`.

## Export and import (patterns)

### C-X-EXPORT-1 · Export or download in a modal · review
One dialog for export and download: file name, format choice, validation of the extension, progress, then success or error inside the same modal.
Source: `packages/ibm-products/src/patterns/ExportModal/ExportModal.mdx`
How we get it: `cds-modal` + `cds-text-input` + `cds-radio-button-group` + `cds-inline-loading`. Reference: React `patterns-export-modal--with-extension-validation`.

### C-X-IMPORT-1 · Import and upload in a modal · review
Brings data from outside: file drop or URL, accepted types stated, per-file status.
Source: `packages/ibm-products/src/patterns/ImportAndUpload/ImportAndUpload.mdx`
How we get it: `cds-modal` + `cds-file-uploader` (drop container, items) + `cds-text-input`. Reference: React `patterns-import-and-upload--standard`.

## Filter panel (deprecated)

### C-X-FILTERPANEL-1 · Use the core filtering pattern · review
FilterPanel is deprecated with no component replacement; filtering follows Carbon's core filtering pattern.
Source: https://www.carbondesignsystem.com/building-blocks/core/patterns/filtering.md; https://ibm-products.carbondesignsystem.com/?path=/docs/deprecated-filter-panel-filterpanel--overview
How we get it: a left panel or `cds-side-panel` holding `cds-search`, `cds-accordion` groups of `cds-checkbox`, applied filters as dismissible `cds-tag`s; tables use `cds-table-toolbar` filtering (core WC `components-datatable-filtering--default`).

## Interstitial screen

### C-X-INTERSTITIAL-1 · First-run screen, once · review
Shown the first time a user enters a new experience (first login, newly purchased capability), as a modal or full screen (`fullscreen`), with one or several steps and explicit start/skip actions. Not for repeated announcements.
Source: `packages/ibm-products/src/components/InterstitialScreen/InterstitialScreen.mdx`; `shell/node_modules/@carbon/web-components/es/components/interstitial-screen/`
Reference: IBM WC `components-onboarding-interstitialscreen--modal-with-multiple-steps`, `--full-screen`.

## Options tile

### C-X-OPTIONSTILE-1 · Grouped settings with a summary · checkable
A disclosure tile grouping related controls, showing a summary when collapsed, optionally with a toggle enabling the whole group; `locked` and `warn` states. Default `size` lg; set it explicitly. The 2.66 element declares no attribute names, so Lit lowercases them: write `titletext`, `lockedtext`, `warntext`, `defaultopen` (not kebab-case). Use it to avoid showing every setting at once.
Source: `packages/ibm-products/src/components/OptionsTile/OptionsTile.mdx`; `shell/node_modules/@carbon/web-components/es/components/options-tile/options-tile.js`
Check: each `cds-options-tile` has `titletext` and explicit `size`.
Reference: IBM WC `components-optionstile--default`.

## Cards

### C-X-CARD-1 · Composable Card replaces Productive/Expressive · review
ProductiveCard and ExpressiveCard are on the way out; new work uses the composable Card (core, preview): header, title, media, body, footer, actions as separate parts.
Source: migration page (Composable card); https://web-components.carbondesignsystem.com/ (Preview/Card)
How we get it: core `cds-card`, `cds-card-header`, `cds-card-title`, `cds-card-media`, `cds-card-body`, `cds-card-footer`, `cds-card-actions`/`cds-card-action`; where preview is not acceptable, `cds-tile` / `cds-clickable-tile`. Reference: React `components-cards-productivecard--with-overflow` (composition only).

## Delete and remove (pattern)

### C-X-REMOVE-1 · Confirmation scaled to impact · review
"Remove" moves information elsewhere and may be non-destructive; "delete" destroys. Say "remove" only when the action is reversible. High-impact deletion uses a danger modal ("Confirm delete") that states the action cannot be undone and asks the user to type the resource name; batch and connected-item variants list what else is affected; medium impact uses the danger modal without typing; low impact may skip confirmation. Success is confirmed with a toast notification.
Source: `packages/ibm-products/src/patterns/DeleteAndRemove/DeleteAndRemove.mdx`; React stories `patterns-delete-and-remove--*`
How we get it: `cds-modal` whose `cds-modal-footer` primary `cds-modal-footer-button`/`cds-button` has `kind="danger"` + `cds-text-input`; result: `cds-toast-notification`. Reference: React `patterns-delete-and-remove--high-impact-deletion`, `--low-impact-deletion`.

## Saving (pattern)

### C-X-SAVING-1 · Manual and auto save states · review
Manual save shows a button whose state goes to saving (inline loading) then saved or failed; auto save shows a status line (saving, saved with time, failed with retry).
Source: `packages/ibm-products/src/patterns/Saving/Saving.mdx`
How we get it: `cds-button` + `cds-inline-loading` (statuses active, finished, error) + `label-01` timestamp. Reference: React `patterns-saving--auto`, `patterns-saving--manual`.

## Status icons (deprecated)

### C-X-STATUSICON-1 · Use core status indicators · checkable
StatusIcon and StatusIndicator are deprecated; status follows the core status-indicator pattern (icon + shape + colour + label).
Source: https://www.carbondesignsystem.com/building-blocks/core/patterns/status-indicators.md
Check: no `StatusIcon`; status glyphs come from `cds-icon-indicator`/`cds-shape-indicator` or approved Carbon status icons (see color.md C-COLOR-18).
How we get it: `cds-icon-indicator`, `cds-shape-indicator` (preview), `cds-progress-indicator` for steps, `cds-inline-loading` for running work.

## Tag overflow

### C-X-TAGOVERFLOW-1 · "+N" tag opens a toggletip · checkable
When tags do not fit, show as many as fit and a "+N" overflow tag; clicking it opens a toggletip listing up to 10 more, plus a "View all" link to a modal when there are more than 10. Works for user avatars too. Replaces TagSet.
Source: `packages/ibm-products/src/components/TagOverflow/TagOverflow.mdx`
Check: overflow toggletip lists ≤ 10 tags and adds a link when hidden count > 10; tags never wrap to a second row unless the multiline variant is chosen.
How we get it: row of `cds-tag` (explicit `size`) measured by the IBM Products overflow handler pattern, the "+N" as an interactive `cds-tag` triggering `cds-toggletip`, "View all" → `cds-modal`. Reference: React `components-tagoverflow--tags-with-overflow-count`; IBM WC `Patterns/Item overflow`.

## Toolbar (deprecated)

### C-X-TOOLBAR-1 · No generic toolbar component · review
Toolbar is deprecated without replacement. Table toolbars are `cds-table-toolbar`; text editing toolbars follow Carbon's text toolbar pattern; other action rows are `cds-icon-button` (same size, Carbon tooltips) and `cds-overflow-menu` in a horizontal `cds-stack`.
Source: `packages/ibm-products/src/components/Toolbar/Toolbar.mdx`; https://www.carbondesignsystem.com/building-blocks/core/patterns/text-toolbar.md

## Web terminal (pattern, React-only)

### C-X-WEBTERMINAL-1 · Persistent terminal from the header · review
A terminal surface opened from a header global action that coexists with the page: the page content narrows while it is open (content wrapper), it has its own header controls (documentation links, actions, close).
Source: `packages/ibm-products/src/patterns/webTerminal/WebTerminal.mdx`
How we get it: port: a right `cds-side-panel` in `slide-in` mode (so page content narrows) opened by `cds-header-global-action`, terminal text in `code-02`, header actions as `cds-icon-button` with tooltips, width adjustable with `cds-resizer-*`. Reference: React `patterns-webterminal--with-actions`.

## Coachmark

### C-X-COACHMARK-1 · Just-in-time hint on a beacon or button · checkable
Coachmarks point at one spot to explain a new function; the trigger is a `cds-coachmark-beacon` or a button; content is `cds-coachmark-header` + `cds-coachmark-body`; `floating` coachmarks can be dragged and need `drag-aria-label`. Stacked and fixed variants are patterns built from it; legacy Coachmark, CoachmarkFixed and CoachmarkStack are deprecated.
Source: `packages/ibm-products/src/components/Coachmark/next/Coachmark/Coachmark.mdx`; `shell/node_modules/@carbon/web-components/es/components/coachmark/`
Check: the first child/trigger of each `cds-coachmark` is `cds-coachmark-beacon` or a Carbon button.
Reference: core WC `components-onboarding-coachmark--tooltip`, `--floating`; React `patterns-coachmark-stacked--coachmark-stack`.

## Scroll gradient (utility, React-only)

### C-X-SCROLLGRADIENT-1 · Fade at scrollable edges · review
A gradient fade at the edge that still has content to scroll, in either axis, signalling more content; it moves to core as a utility in v12.
Source: `packages/ibm-products/src/components/ScrollGradient/ScrollGradient.mdx`
How we get it: port: a pointer-transparent edge overlay from the container's own layer token to transparent, shown only while `scrollTop`/`scrollLeft` is not at the end. Reference: React `utilities-scrollgradient--scroll-gradient-x-and-y-axis`.

## Truncated text

### C-X-TRUNCATEDTEXT-1 · Clamp with a Carbon reveal · checkable
Clamps text to `lines` and reveals the rest by Carbon tooltip (`type="tooltip"`) or an expand/collapse link (`type="expand"`, with `expand-label`/`collapse-label`). This is the replacement for native `title` tooltips on truncated labels.
Source: `packages/ibm-products/src/components/TruncatedText/TruncatedText.mdx`; `shell/node_modules/@carbon/web-components/es/components/truncated-text/truncated-text.js`
Check: text with `text-overflow: ellipsis` or line clamping in our UI is inside `cds-truncated-text` (or a Carbon component that truncates itself); no `title` attribute.
Reference: React `utilities-truncatedtext--with-tooltip`, `--with-expand`.

## Big number

### C-X-BIGNUMBER-1 · KPI value in a small space · checkable
Shows a large value or numerator/denominator (`value`, `total`) with a `label`, locale-aware formatting, `fraction-digits`, optional `percentage`, `trending` arrow, truncation and skeleton. Preview: use for dashboard KPIs only.
Source: `packages/ibm-products/src/components/BigNumber/BigNumber.mdx`; `shell/node_modules/@carbon/web-components/es/components/big-number/big-number.js`
Check: each `cds-big-number` has `label` and `locale` (or inherits the app locale); loading state uses `cds-big-number-skeleton`.
Reference: IBM WC `components-bignumber--default`.

## Add and select

### C-X-ADDSELECT-1 · Composable add-select in a tearsheet · review
Single add-select: pick one item, optionally from a hierarchy, with an item panel to peek inside. Multi add-select: pick several, keep a running selection summary, support bulk actions, modifiers and global filters. Both are patterns built from the composable AddSelect parts, usually inside a tearsheet.
Source: `packages/ibm-products/src/patterns/AddSelect/MultiAddSelect/MultiAddSelect.mdx`; migration page
Reference: React `patterns-add-and-select-multiaddselect--with-hierarchy`, `patterns-add-and-select-singleaddselect--with-hierarchy-and-side-panel`; parts: core `cds-add-select`, `-body`, `-column`, `-row`, `-item-panel`, `-selection-summary`.

## Full-page error

### C-X-FULLPAGEERROR-1 · Unavailable page, not server outage · checkable
For a page the user cannot reach (`kind` 403, 404 or custom) with `title`, `label` and `description`; the UI Shell and breadcrumbs stay around it. Server connectivity failures are not this component (use an error empty state or notification).
Source: `packages/ibm-products/src/components/FullPageError/FullPageError.mdx`; `shell/node_modules/@carbon/web-components/es/components/full-page-error/full-page-error.d.ts`
Check: `cds-full-page-error` always has `kind`, `title`, `description`; it renders inside the shell content area, not replacing `cds-header`.
Reference: IBM WC `components-fullpageerror--error-404`.

## Resizer and action set

### C-X-RESIZER-1 · Split panes with Carbon's resizer · checkable
Resizable splits between panels use `cds-resizer-grid` with `cds-resizer-panel` and `cds-resizer-handle` (keyboard operable), not custom drag code; side panels get it via `resizable`.
Source: `shell/node_modules/@carbon/web-components/es/components/resizer/`; migration page (Resizer)
Check: no custom `mousedown`/`pointermove` resize handlers in shell code for pane splits.

### C-X-ACTIONSET-1 · Footer buttons through an action set · checkable
Button groups at the bottom of side panels, tearsheets and modal-like surfaces use `cds-action-set` so stacking, order and widths follow Carbon (primary at the trailing end, ghost "Cancel" leading).
Source: `shell/node_modules/@carbon/web-components/es/components/action-set/`; IBM WC `Utilities/ActionSet`
Check: two or more footer `cds-button`s in a panel are children of `cds-action-set` (or a component footer that wraps one).

## Labs-bound onboarding pieces

### C-X-ONBOARDINGLABS-1 · InlineTip, NonLinearReading, TruncatedList, GetStartedCard · review
These are React-only and moving to Carbon Labs or to patterns; do not build them as new components. Inline tips become a `cds-inline-notification` (info, low contrast) or a coachmark; layered reading uses `cds-toggletip`/`cds-definition-tooltip`; truncated lists use a `cds-contained-list` with a "show more" `cds-link`; get-started cards use `cds-card`/`cds-clickable-tile`.
Source: migration page (Moving to Carbon Labs; Deprecated); React stories `preview-candidate-onboarding-*`, `utilities-truncatedlist--truncated-list`
