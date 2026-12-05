# Carbon: 2x Grid

How every TeaIDE surface is placed on IBM's 2x Grid: the 8 px mini unit, the five breakpoints, the three gutter modes, margins, the column hang, subgrids, aspect ratios, panels that influence the grid, and exactly which grid classes and elements the installed packages ship (`@carbon/styles` 1.119 with `@carbon/grid`, `@carbon/web-components` 2.66). Where the website is vague, the shipped SCSS/CSS decides. Note one deliberate deviation from the vendored carbon-builder skill: it recommends the flexbox classes `cds--grid`/`cds--row`/`cds--col-*`, but the prebuilt `@carbon/styles/css/styles.css` we load does not contain them (0 occurrences, `$use-flexbox-grid: false`), so we use the CSS Grid classes or `<cds-grid>`.

Sources:
- https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md
- https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md
- https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/code.md
- https://web-components.carbondesignsystem.com/?path=/docs/elements-grid--overview (stories `elements-grid--*`)
- https://web-components.carbondesignsystem.com/?path=/docs/components-ui-shell--overview
- `shell/node_modules/@carbon/grid/scss/_config.scss`, `_css-grid.scss`, `_flex-grid.scss`
- `shell/node_modules/@carbon/styles/scss/grid/_index.scss`, `scss/_config.scss`, `css/styles.css`
- `shell/node_modules/@carbon/web-components/es/components/grid/{grid,column,column-hang,defs}.d.ts`, `grid.scss.js`
- `vendor/carbon-builder/references/grid-system.md`, `implementation-guardrails.md`, `framework-rules.md`

### C-GRID-1 · 8 px mini unit · checkable
Every box dimension, margin and padding is a multiple of the 8 px mini unit; inside components the finer steps of the spacing scale (2, 4, 12 px) are allowed (see spacing.md). Margins and padding are always fixed mini-unit multiples, never percentages.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md
Check: every computed `margin-*`, `padding-*`, `gap` in the rendered DOM is in {0, 1, 2, 4, 8, 12, 16, 24, 32, 40, 48, 64, 80, 96, 160} px; author CSS uses `var(--cds-spacing-NN)`, not raw px.

### C-GRID-2 · The five breakpoints, exactly · checkable
sm 320 px (20rem, 4 columns, margin 0), md 672 px (42rem, 8 columns, margin 16 px), lg 1056 px (66rem, 16 columns, margin 16 px), xlg 1312 px (82rem, 16 columns, margin 16 px), max 1584 px (99rem, 16 columns, margin 24 px). The grid max width is 99rem. Layout media queries use only these thresholds; custom breakpoints are an exception that needs a written reason.
Source: `shell/node_modules/@carbon/grid/scss/_config.scss`; https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md
Check: every `@media (min-width|max-width: X)` in shell CSS has X in {42rem, 66rem, 82rem, 99rem} (or 672/1056/1312/1584 px); `getComputedStyle(grid).getPropertyValue('--cds-grid-columns')` is 4/8/16/16/16 at 320/672/1056/1312/1584 px.

### C-GRID-3 · Column spans add up per breakpoint · checkable
Within one grid row the spans at a breakpoint never exceed that breakpoint's column count (4/8/16), and the halving logic of the 2x Grid is preferred (16 → 8 → 4 → 2). Twelve-column (groups of three) layouts are legacy; use them only when content truly comes in threes.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md; `vendor/carbon-builder/references/grid-system.md`
Check: for each `.cds--css-grid` / `cds-grid`, sum of `grid-column` spans per visual row ≤ `--cds-grid-columns` at 320, 672, 1056 px.

### C-GRID-4 · CSS Grid classes only, no flexbox grid · checkable
Use the v11 CSS Grid: container `cds--css-grid`, children `cds--css-grid-column`. The legacy flexbox classes (`cds--grid`, `cds--row`, `cds--col`, `cds--col-lg-4`, `cds--offset-*`, `cds--no-gutter`, `cds--hang--start`) are only emitted when SCSS is compiled with `$use-flexbox-grid: true`; our prebuilt CSS has none of them, so they silently do nothing. Never invent `<cds-row>`.
Source: `shell/node_modules/@carbon/styles/scss/grid/_index.scss`, `scss/_config.scss` (`$use-flexbox-grid: false`); https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/code.md
Check: grep shell source for `cds--row`, `cds--col-(sm|md|lg|xlg|max)-`, `cds--offset-`, `<cds-row` → must be zero hits.

### C-GRID-5 · Grid markup: container, column, span · checkable
Plain markup: `<div class="cds--css-grid">` with children `<div class="cds--css-grid-column cds--sm:col-span-4 cds--md:col-span-4 cds--lg:col-span-8">`. The `cds--css-grid-column` class supplies the half-gutter margins; a span class alone gives no gutter. Element form: `<cds-grid>` with `<cds-column sm="4" md="4" lg="8">` (import `@carbon/web-components/es/components/grid/index.js`); `cds-column` also takes `span`, and specs `"N"`, `"N%"`, `"span:N start:S"`, `"span:N end:E"`, `"start:S end:E"`.
Source: `shell/node_modules/@carbon/grid/scss/_css-grid.scss`; `shell/node_modules/@carbon/web-components/es/components/grid/column.d.ts`
Check: every direct child of `.cds--css-grid` has class `cds--css-grid-column` (or is `cds-column` inside `cds-grid`) and at least one `cds--*col-span-*` class.

### C-GRID-6 · Responsive spans for sm, md and lg · checkable
Every layout column declares its span for sm, md and lg (xlg and max inherit lg unless the design says otherwise). Common sets: full width 4/8/16; halves 4/4/8; quarter tiles 4/4/4 (1, 2, 4 per row).
Source: `vendor/carbon-builder/references/grid-system.md`
Check: each grid column carries `cds--sm:col-span-*`, `cds--md:col-span-*`, `cds--lg:col-span-*` (or `cds-column[sm][md][lg]`); a bare `cds--col-span-N` is allowed only when the same span is intended at every breakpoint.

### C-GRID-7 · Three gutter modes, real numbers · checkable
Wide (default): gutter 32 px, each column has 16 px margin on both sides. Narrow (`cds--css-grid--narrow`, `<cds-grid narrow>`): leading margin 0, trailing 16 px, so containers hang 16 px into the gutter and adjacent boxes sit 16 px apart. Condensed (`cds--css-grid--condensed`, `<cds-grid condensed>`): gutter 1 px (0.0625rem). The carbon-builder phrase "condensed 0 px" is approximate; the shipped value is 1 px.
Source: `shell/node_modules/@carbon/grid/scss/_css-grid.scss`, `_config.scss` (`$grid-gutter: 32px`, `$grid-gutter-condensed: 1px`)
Check: `--cds-grid-gutter` computes to 2rem (wide/narrow) or 0.0625rem (condensed); columns in a narrow grid have `margin-inline-start: 0` and `margin-inline-end: 16px`.

### C-GRID-8 · Pick the gutter mode by content · review
Wide for separate items with separate destinations and for text-heavy areas; labeled fixed components (text inputs, dropdowns, any field with a label) MUST sit in wide mode. Narrow is the usual product choice: it lets headings outside containers align with text inside containers. Condensed is for pieces that form one picture (dashboards, overview tiles, portals). Mixing modes on one page is normal: forms in wide, tiles in narrow or condensed.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md
Check (partial, scripted): no labeled field (`cds-text-input`, `cds-dropdown`, `cds-select`, `cds-combo-box`, `cds-number-input`, `cds-textarea`) inside a `narrow` or `condensed` grid.

### C-GRID-9 · Condensed tiles get a 1 px subtle border · checkable
In condensed mode, tiles and cards carry a 1 px border in the layer's subtle border token so the 1 px gutter reads as a seam; the border is darker than the background in light themes and lighter in dark themes.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md
Check: children of a condensed grid that have a background have `border: 1px solid var(--cds-border-subtle*)` (computed width 1 px, color equal to a `border-subtle` token).

### C-GRID-10 · Type never hangs into the gutter · checkable
In every mode type stays on the column edge; only containers hang. When text sits outside a container in a narrow or condensed grid, shift it back onto the key line with `cds--grid-column-hang` (or `<cds-column-hang>`), which adds `--cds-grid-column-hang` (16 px narrow, 15.5 px condensed) of start margin. Never push a label into the gutter to line field text up with the columns.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md; `shell/node_modules/@carbon/grid/scss/_css-grid.scss`
Check: in narrow/condensed grids, the left edge of the first text glyph box in a non-container column equals the column's content-box left + `--cds-grid-column-hang` (±1 px); otherwise flag.

### C-GRID-11 · Boxes pad 16 px and type sits on the padding · checkable
Padding inside boxes is 16 px at all standard breakpoints, and type aligns to the inner edge of that padding (no extra text-box padding). With a 16 px padded container in narrow mode, inner text lands on the same key line as outer headings.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md
Check: tiles/panels used as grid boxes have computed `padding-inline: 16px` (`var(--cds-spacing-05)`); first text node left = box left + 16 px.

### C-GRID-12 · Row gap equals the gutter · checkable
When columns wrap, vertical spacing between rows equals the horizontal gutter: 32 px wide, 16 px narrow, 1 px condensed. Use the shipped `cds--css-grid--with-row-gap` / `<cds-grid with-row-gap>` (subgrid: `cds--subgrid--with-row-gap`), not margin-bottom on columns.
Source: `shell/node_modules/@carbon/grid/scss/_css-grid.scss`; `vendor/carbon-builder/references/grid-system.md`
Check: wrapping grids have computed `row-gap` 32/16/1 px matching their mode; no grid column has a non-zero `margin-block-end` used for row spacing.

### C-GRID-13 · One grid per logical content group · review
Each group that should wrap together (page header, a tile set, a form, a footer) gets its own grid; different groups never share one grid just because spans add up. Headers and footers span the full width (4/8/16).
Source: `vendor/carbon-builder/references/grid-system.md`

### C-GRID-14 · Nested grids are subgrids inside a column · checkable
A grid inside a grid is a subgrid: `cds--subgrid` (plus `cds--subgrid--wide`, `--narrow` or `--condensed`) placed inside a column, never directly in the outer grid. The column's span sets `--cds-grid-columns`, so the subgrid inherits exactly as many tracks as the parent column spans. A nested `<cds-grid>` becomes a subgrid automatically (mode from its `narrow`/`condensed` attributes).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md; `shell/node_modules/@carbon/web-components/es/components/grid/grid.js`; story `elements-grid--subgrid`
Check: every `.cds--subgrid` has a parent with class `cds--css-grid-column`; no `.cds--css-grid` is a direct descendant of a grid column (must be `.cds--subgrid`).

### C-GRID-15 · Width model: full width for the IDE · review
Above 1584 px the grid either stays 99rem wide and centered (editorial model), stays 99rem and left-aligned (product and docs model: `cds--css-grid--start`, `<cds-grid align="start">`), or spans the whole window (high-density model: `cds--css-grid--full-width`, `<cds-grid full-width>`, adding columns in pairs). A dense workspace like TeaIDE uses the high-density model; reading pages (docs, about) may use product and docs.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md (Style models)
Check (partial): workspace roots carry `cds--css-grid--full-width` or `full-width`; document pages carry `--start` or default.

### C-GRID-16 · Offsets with start/end, hiding with span 0 · checkable
Offset a column with `cds--col-start-N` / `cds--lg:col-start-N` and `cds--col-end-N` (or `cds-column lg="span:6 start:3"`), never with empty spacer columns. `cds--{bp}:col-span-0` hides a column at that breakpoint (`display: none`). Percent spans exist: `col-span-25|50|75|100` and `col-span-auto`.
Source: `shell/node_modules/@carbon/grid/scss/_css-grid.scss`; story `elements-grid--offset`
Check: no empty `div` grid columns used as spacers (column with no children and no `col-start`); offsets appear as `col-start-*` classes.

### C-GRID-17 · Aspect ratios from the set · checkable
Boxes that scale in both dimensions (tiles in catalogs and dashboards, media, previews) use 1:1, 2:1, 2:3, 3:2, 4:3 or 16:9, in portrait or landscape; the package also ships 1x2, 3x4 and 9x16. Use the `cds--aspect-ratio cds--aspect-ratio--16x9` classes; ratios may change at a breakpoint.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md; `shell/node_modules/@carbon/styles/css/styles.css` (`.cds--aspect-ratio--*`)
Check: elements with `aspect-ratio` or `cds--aspect-ratio--*` use only 1/1, 2/1, 1/2, 2/3, 3/2, 3/4, 4/3, 16/9, 9/16.

### C-GRID-18 · Fixed, fluid and hybrid boxes · checkable
Fixed boxes use the sizing scale 8, 16, 24, 32, 48, 64, 80 px and tile like text; fluid boxes take column multiples; hybrid boxes mix the two and ignore aspect ratios. Typical: header and toolbar are fluid width, fixed height; side panel is fixed width, fluid height; menu fixed width, content height; data table fluid both ways.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md
Check: toolbars/headers have fixed block-size in {32, 40, 48, 64} px; side panels have fixed inline-size from the side-panel size set (ibm-products.md).

### C-GRID-19 · Panels and overlays relative to the grid · review
All vertical panels run the full window height. Grid influencers (the UI Shell left nav, slide-in side panels) narrow the content: with the left nav the column count stays and columns shrink; a slide-in side panel may reduce the column count. Fixed panels sit outside the grid; floating panels (menus, dropdowns, tooltips, overlay side panels, modals, toasts) float above it, never take part in grid flow, and must be dismissible.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md; https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md; `vendor/carbon-builder/references/implementation-guardrails.md` §8

### C-GRID-20 · Content starts below the 48 px header via Carbon · checkable
The UI Shell header (`cds-header`) is fixed and 48 px tall. Page content goes in an element with class `cds--content` (top margin 3rem, padding 2rem) rather than a hand-written `margin-top: 48px`.
Source: `vendor/carbon-builder/references/implementation-guardrails.md` §8; `shell/node_modules/@carbon/styles/css/styles.css` (`.cds--content`)
Check: the main region under `cds-header` has class `cds--content` or a computed top offset coming from it; grep for literal `48px`/`3rem` top offsets in shell CSS outside Carbon → zero.

### C-GRID-21 · Hold at every width · checkable
Test each surface at every breakpoint boundary and in between: at least 320, 390, 672, 1056, 1312, 1584 and one width above 1584 px. Nothing overflows horizontally, nothing overlaps, every column lands on the grid.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md ("test designs and code at each of these standard breakpoints")
Check: geometry sweep at those widths: `document.documentElement.scrollWidth <= innerWidth`, no bounding-box overlaps between siblings, column left edges equal grid track lines ±1 px.

### C-GRID-22 · Visible key lines · review
Whatever the build (fluid, fixed or hybrid), the page shows shared vertical and horizontal lines on which many objects align; headings, field labels, table text and tile text start on the same few x positions. Product UIs lean on a four-column rhythm even when the content splits into two or three groups.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md; https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md

### C-GRID-23 · Copy these reference layouts · review
Before inventing a layout, copy one of these compositions and keep its regions: (1) UI Shell with header, actions and side nav, `https://web-components.carbondesignsystem.com/?path=/story/components-ui-shell--header-base-w-navigation-actions-and-side-nav` (screen regions: header, global side nav, content); (2) mixed gutter modes in one page, `https://web-components.carbondesignsystem.com/?path=/story/elements-grid--mixed-gutter-modes`, and subgrids, `...elements-grid--subgrid`; (3) a product page with page header over a full-width grid, `https://web-components.carbondesignsystem.com/?path=/story/components-pageheader--tab-bar-with-tabs-and-tags`; (4) the three style models (editorial, product and docs, high-density) pictured on the 2x Grid guidelines page.
Source: https://web-components.carbondesignsystem.com/?path=/docs/elements-grid--overview; https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/guidelines.md
