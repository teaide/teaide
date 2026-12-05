# Carbon: Typography

IBM Plex, the productive and expressive type sets, every type token with its size, line height, weight and tracking (computed from the shipped `@carbon/type` scale, where step n is `y(n) = y(n-1) + (floor((n-2)/4) + 1) * 2` from 12 px), which tokens TeaIDE uses in UI and which only on editorial pages, and how tokens are applied in web components. Sizes are px at a 16 px root; line height is given as px (ratio in the package).

Sources:
- https://www.carbondesignsystem.com/building-blocks/foundations/typography/overview.md
- https://www.carbondesignsystem.com/building-blocks/foundations/typography/style-strategies.md
- https://www.carbondesignsystem.com/building-blocks/foundations/typography/type-sets.md
- https://www.carbondesignsystem.com/building-blocks/foundations/typography/code.md
- https://www.carbondesignsystem.com/building-blocks/foundations/accessibility/color.md (large-text thresholds)
- `shell/node_modules/@carbon/type/scss/_styles.scss`, `_scale.scss`, `_font-family.scss`
- `shell/node_modules/@carbon/styles/css/styles.css` (`--cds-<token>-font-size|line-height|font-weight|letter-spacing`)
- `shell/node_modules/@carbon/web-components/es/components/heading/` (`cds-heading`, `cds-section`)
- `vendor/carbon-builder/references/accessibility-rules.md`, `implementation-guardrails.md` §5, `common-pitfalls.md` (CDN and fonts)

### C-TYPE-1 · IBM Plex only, from IBM sources · checkable
All text is IBM Plex: Sans `'IBM Plex Sans', 'Helvetica Neue', Arial, sans-serif`; Mono `'IBM Plex Mono', 'Menlo', 'DejaVu Sans Mono', 'Bitstream Vera Sans Mono', Courier, monospace`; Serif only for expressive quotations. Fonts come from the npm packages or the IBM CDN (`1.www.s81c.com`), never Google Fonts or another CDN.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/typography/overview.md; `vendor/carbon-builder/references/common-pitfalls.md` (CDN and fonts)
Check: computed `font-family` of every text node starts with `IBM Plex Sans` or `IBM Plex Mono`; no `fonts.googleapis.com`, `jsdelivr`, `unpkg` URLs in shell sources.

### C-TYPE-2 · Productive set for the product · review
Product UI uses the productive set: base size 14 px, styles ending in `-01`, fixed headings. The expressive set (base 16 px, `-02` styles, fluid headings) is for editorial and marketing pages and for rare "moments" in a product. Inside one task, component or region, stay in one set.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/typography/style-strategies.md; https://www.carbondesignsystem.com/building-blocks/foundations/typography/type-sets.md

### C-TYPE-3 · Utility and body tokens · checkable
label-01, helper-text-01, legal-01, caption-01: 12/16, 400, +0.32 px. label-02, helper-text-02, legal-02: 14/18, 400, +0.16 px (caption-02 +0.32 px). code-01: Mono 12/16, 400, +0.32 px; code-02: Mono 14/20, 400, +0.32 px. body-compact-01: 14/18, 400, +0.16 px; body-01: 14/20, 400, +0.16 px; body-compact-02: 16/22, 400, 0; body-02: 16/24, 400, 0.
Source: `shell/node_modules/@carbon/type/scss/_styles.scss` (body-compact-01 = body-short-01, body-01 = body-long-01)
Check: every text element's computed (font-size, line-height, font-weight, letter-spacing) tuple equals one token tuple from C-TYPE-3/4.

### C-TYPE-4 · Fixed (productive) headings · checkable
heading-compact-01: 14/18, 600, +0.16 px. heading-01: 14/20, 600, +0.16 px. heading-compact-02: 16/22, 600, 0. heading-02: 16/24, 600, 0. heading-03: 20/28, 400. heading-04: 28/36, 400. heading-05: 32/40, 400. heading-06: 42/50, 300. heading-07: 54/64, 300. They never change with the viewport.
Source: `shell/node_modules/@carbon/type/scss/_styles.scss` (heading-03..07 = productive-heading-03..07)
Check: as C-TYPE-3; headings in workspace surfaces resolve to one of these nine tuples.

### C-TYPE-5 · Pair body and heading by line height · checkable
Pair `body-compact-01` with `heading-compact-01`, `body-01` with `heading-01`; on expressive pages `body-compact-02` with `heading-compact-02`, `body-02` with `heading-02`. Mixing a compact body with a long heading (or the reverse) breaks the shared line rhythm.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/typography/style-strategies.md
Check: inside one component root, if a heading uses line-height 18 px the body uses 18 px; if 20 px then 20 px (and 22/24 for the -02 pair).

### C-TYPE-6 · Compact for UI lines, long for paragraphs · review
Single-line UI text (list items, table cells, menu items, control labels, tree rows) uses `body-compact-01` (14/18); running multi-line text (descriptions, docs, empty-state body, notification body) uses `body-01` (14/20). Field labels and helper text use `label-01` / `helper-text-01` (12/16).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/typography/type-sets.md

### C-TYPE-7 · Fluid and display styles stay out of containers · checkable
Fluid styles change size by breakpoint: fluid-heading-03 20/28 → 24/32 at max; fluid-heading-04 28/36 → 32/40 at xlg; fluid-heading-05 32/40 (400) → 36/44 (300) at md, 42/50 lg, 48/56 xlg, 60/70 max; fluid-heading-06 same sizes in 600; fluid-paragraph-01 24/32 (300) → 28/36 lg, 32/40 max; fluid-quotation-01 Serif 20/26 → 24 lg, 28 xlg, 32 max; display-01 (300) and display-02 (600) 42/50 → 54 lg, 60 xlg, 76 max; display-03 up to 84 px, display-04 up to 156 px. None of them may be used inside a container (tile, card, table, panel, modal); in TeaIDE they appear only on editorial pages.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/typography/type-sets.md ("Do not use these styles inside a container"); `shell/node_modules/@carbon/type/scss/_styles.scss`
Check: no text with computed font-size ≥ 36 px or a `fluid-*`/`display-*` token inside a `cds-tile`, `cds-modal`, `cds-side-panel`, `cds-tearsheet`, table or any element with a layer background.

### C-TYPE-8 · Only type tokens, never loose properties · checkable
Never set `font-size`, `font-weight`, `line-height` or `letter-spacing` individually with literal values. In SCSS use `type.type-style('body-compact-01')`; in web-component and plain CSS use the four emitted properties of a token together, e.g. `var(--cds-body-compact-01-font-size)` with its `-line-height`, `-font-weight`, `-letter-spacing`. The prebuilt CSS does not include `.cds--type-*` utility classes, so do not rely on them.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/typography/code.md ("Avoid directly setting individual CSS properties"); `shell/node_modules/@carbon/styles/css/styles.css`
Check: grep shell CSS for `font-size|line-height|font-weight|letter-spacing` with a literal value → zero; every font-size in the rendered DOM is in the scale {12, 14, 16, 18, 20, 24, 28, 32, 36, 42, 48, 54, 60, 68, 76, 84, 92, ...} px.

### C-TYPE-9 · Three weights · checkable
Use Plex Light 300, Regular 400 and SemiBold 600 only; SemiBold is for headings and short emphasis, never long text. `strong` maps to 600; 500 and 700 are not used.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/typography/overview.md; `shell/node_modules/@carbon/type/scss/_font-family.scss`
Check: computed `font-weight` ∈ {300, 400, 600} for all text; no paragraph longer than ~2 lines at 600.

### C-TYPE-10 · Italic only for named things · review
Italic is reserved for emphasising specific words in a sentence (titles of works, technical terms, device names, captions), never for whole blocks or as a state signal.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/typography/overview.md

### C-TYPE-11 · Neutral type colour · checkable
Running text is neutral: `text-primary` for content, `text-secondary` for supporting text, `text-helper` for helper text, `text-placeholder` for placeholders. Blue is for links and primary actions only; coloured text appears only in code, warnings, errors and other status messages (via `text-error`, support tokens).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/typography/overview.md (Type color)
Check: computed `color` of text nodes resolves to a `--cds-text-*`, `--cds-link-*` or `--cds-text-error` value of the active theme; no literal hex colours in text rules.

### C-TYPE-12 · Semantic heading levels · checkable
One `h1` per view; levels never skip (h1 → h2 → h3); levels follow structure, not looks (visual size comes from the token, level from the outline). Carbon web components ship `cds-section` + `cds-heading` that compute the level from nesting; prefer them over hand-numbered headings in nested surfaces.
Source: `vendor/carbon-builder/references/accessibility-rules.md` (Heading hierarchy); `shell/node_modules/@carbon/web-components/es/components/heading/`
Check: axe `heading-order`; count of `h1`/`[aria-level="1"]` per view equals 1.

### C-TYPE-13 · Expressive moments only where the page opens up · review
In a product, an expressive heading or paragraph is allowed only where content is not held in a container: a product home page, a page-level banner or page header lead. Everything inside panels, tiles, tables and dialogs stays productive.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/typography/style-strategies.md

### C-TYPE-14 · Code text in Plex Mono tokens · checkable
Code, terminal output, file paths and identifiers shown as code use `code-01` (12/16) inline in dense UI or `code-02` (14/20) in editors, terminals and code snippets, always in IBM Plex Mono.
Source: `shell/node_modules/@carbon/type/scss/_styles.scss`; https://www.carbondesignsystem.com/building-blocks/foundations/typography/overview.md
Check: elements with monospace computed `font-family` have font-size 12 or 14 px with line-height 16 or 20 px.

### C-TYPE-15 · Contrast thresholds depend on size · checkable
Text below 24 px regular (or below 19 px SemiBold) needs 4.5:1 against its background; larger text needs 3:1. Keep text tokens on their intended layers so the theme's guaranteed contrast holds.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/accessibility/color.md
Check: axe `color-contrast` on every rendered surface in all four themes.

### C-TYPE-16 · Type size and icon size travel together · checkable
14 px text pairs with 16 px icons and 16 px text with 20 px icons; 24 and 32 px icons only where larger glyphs are needed (see icons-motion.md).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/icons/guidelines.md
Check: an inline icon adjacent to a text node has width 16 when that text is 14 px, 20 when 16 px.
