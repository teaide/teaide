# Carbon: Spacing, Stack and component sizes

The spacing scale every margin, padding and gap must come from; how Carbon stacks items without margins (`cds-stack`); the legacy layout tokens we do not use; the component size scale (24 to 80 px) and the fact that Carbon web components do not share one default size, so every control gets an explicit `size`; and density. Values are taken from the shipped `@carbon/layout` and `@carbon/web-components` 2.66 where the website gives only principles.

Sources:
- https://www.carbondesignsystem.com/building-blocks/foundations/spacing/overview.md
- https://www.carbondesignsystem.com/building-blocks/foundations/spacing/code.md
- https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md (sizing scale, components)
- https://web-components.carbondesignsystem.com/?path=/docs/layout-stack--overview
- https://web-components.carbondesignsystem.com/?path=/docs/preview-preview-layout--overview
- `shell/node_modules/@carbon/layout/scss/generated/_spacing.scss`, `_fluid-spacing.scss`, `_layout.scss`, `_size.scss`, `_container.scss`, `_icon-size.scss`
- `shell/node_modules/@carbon/styles/css/styles.css` (`--cds-spacing-*`, `.cds--stack-*`, `--cds-layout-size-*`)
- `shell/node_modules/@carbon/web-components/es/components/stack/{stack,defs}.js`, `layout/layout.d.ts`, `layout/layout.scss.js`, `button/defs.js`, and the `this.size = ...` defaults across `es/components/*`
- `vendor/carbon-builder/references/framework-rules.md` §6, `implementation-guardrails.md` §5

### C-SPACE-1 · The spacing scale · checkable
Thirteen steps, multiples of 2, 4 and 8: spacing-01 2 px, 02 4 px, 03 8 px, 04 12 px, 05 16 px, 06 24 px, 07 32 px, 08 40 px, 09 48 px, 10 64 px, 11 80 px, 12 96 px, 13 160 px. The same scale serves inside components and between them.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/spacing/overview.md; `shell/node_modules/@carbon/layout/scss/generated/_spacing.scss`
Check: every computed `margin-*`, `padding-*`, `gap`, `row-gap`, `column-gap`, `inset` used for spacing is in {0, 2, 4, 8, 12, 16, 24, 32, 40, 48, 64, 80, 96, 160} px.

### C-SPACE-2 · Tokens as CSS custom properties at runtime · checkable
In web-component code and plain CSS, write `var(--cds-spacing-05)` (all 13 are emitted on `:root` by `@carbon/styles/css/styles.css`); SCSS `$spacing-05` exists only at compile time and produces nothing at runtime. No raw px or rem literals for spacing.
Source: `vendor/carbon-builder/references/framework-rules.md` §6; `shell/node_modules/@carbon/styles/css/styles.css`
Check: grep shell CSS/TS templates for `margin|padding|gap` declarations whose value is a number with `px|rem` and not a `var(--cds-spacing-NN)` → zero (allow `0`, `1px` borders, `auto`).

### C-SPACE-3 · No off-scale values · checkable
Values between steps (6, 10, 14, 20, 28 px ...) are not allowed; if a design seems to need one, the fix is a different step or a different component. Percentages are acceptable only to split a page (1/2, 1/3) or for min/max widths.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/spacing/overview.md (FAQ)
Check: same measurement as C-SPACE-1, reported per element with its selector.

### C-SPACE-4 · Tokens do not change with the viewport · review
Spacing tokens are fixed; responsiveness comes from choosing a different step at a breakpoint (for example 16 px at lg, 8 px at md), not from fluid values.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/spacing/overview.md (FAQ)

### C-SPACE-5 · Stack instead of child margins · checkable
Equal spacing between siblings comes from a stack, not from margins on the children. Web components ship `<cds-stack orientation="vertical|horizontal" gap="N">` where N is a spacing step 1 to 13 (gap="5" = 16 px); plain markup uses `cds--stack-vertical` or `cds--stack-horizontal` plus `cds--stack-scale-N`, which set `--cds-stack-gap`. A custom gap needs `use-custom-gap-value` and is a last resort.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/spacing/overview.md (Stacking); `shell/node_modules/@carbon/web-components/es/components/stack/stack.js`
Check: lists of sibling components with uniform spacing are wrapped in `cds-stack` or `.cds--stack-*`; `cds-stack[gap]` values are integers 1 to 13; `use-custom-gap-value` count is zero or each has a justification comment.

### C-SPACE-6 · Fluid spacing is editorial only · checkable
`fluid-spacing-01..04` (0, 2vw, 5vw, 10vw) belong to expressive, editorial pages; product surfaces use the fixed scale.
Source: `shell/node_modules/@carbon/layout/scss/generated/_fluid-spacing.scss`
Check: `--cds-fluid-spacing-*` and `vw`-based padding do not appear in workspace surfaces.

### C-SPACE-7 · Legacy layout tokens are not used · checkable
`$layout-01..07` (16, 24, 32, 48, 64, 96, 160 px) are v10 leftovers still present in `@carbon/layout`; the v11 site documents only the spacing scale. Use `spacing-05`, `06`, `07`, `09`, `10`, `12`, `13` instead.
Source: `shell/node_modules/@carbon/layout/scss/generated/_layout.scss`; https://www.carbondesignsystem.com/building-blocks/foundations/spacing/code.md
Check: grep for `layout-0[1-7]` in shell source → zero.

### C-SPACE-8 · Component size scale · checkable
Control and row heights come from one scale: xs 24 px, sm 32 px, md 40 px, lg 48 px, xl 64 px, 2xl 80 px (`$size-*`, and `--cds-layout-size-height-*`); the `$container-01..05` tokens are the same 24 to 64 px values. Tags are the exception with their own heights (sm 18, md 24, lg 32 px).
Source: `shell/node_modules/@carbon/layout/scss/generated/_size.scss`, `_container.scss`; `shell/node_modules/@carbon/web-components/es/components/layout/layout.scss.js`
Check: block-size of every button, input, select, dropdown trigger, table row, toolbar and header item is in {24, 32, 40, 48, 64, 80} px.

### C-SPACE-9 · Always set `size` explicitly · checkable
Defaults differ per component in 2.66: `cds-button`, `cds-icon-button`, `cds-copy-button`, `cds-combo-button`, `cds-menu-button`, `cds-table`, `cds-table-toolbar-search`, `cds-header-global-action` default to lg (48 px); `cds-dropdown`, `cds-tag`, `cds-modal`, `cds-pagination`, `cds-side-panel` default to md; `cds-menu`, `cds-tree-view`, `cds-edit-in-place` default to sm; inputs without a `size` render at 40 px. So a button next to a dropdown is 48 vs 40 px unless sizes are set. Every Carbon control in our markup carries a `size` attribute.
Source: `shell/node_modules/@carbon/web-components/es/components/*/` (`this.size = "lg" | "md" | "sm"` in each constructor)
Check: every `cds-*` element whose class declares a `size` property has a `size` attribute in our source templates.

### C-SPACE-10 · One size per row · checkable
Controls that sit side by side in a toolbar, filter row or form row share one size, and a data table's toolbar matches its row size. For dense IDE chrome, sm (32 px) is the working size; lg (48 px) is reserved for the shell header and touch-first layouts.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md (Components); https://www.carbondesignsystem.com/building-blocks/foundations/spacing/overview.md
Check: within each flex/grid row container, all interactive Carbon children have equal computed block-size.

### C-SPACE-11 · `cds-layout` is preview; do not depend on it · checkable
`<cds-layout size="xs|sm|md|lg|xl|2xl" density="condensed|normal">` and `<cds-layout-constraint size-min size-max size-default>` set a size and density context for descendants (density sets inline padding 8 px condensed or 16 px normal). They are marked preview; under the stability policy we set `size` on each control instead and may adopt `cds-layout` only after it is stable.
Source: `shell/node_modules/@carbon/web-components/es/components/layout/layout.d.ts`; `vendor/carbon-builder/references/implementation-guardrails.md` §1
Check: zero `cds-layout` / `cds-layout-constraint` elements in shell source until this rule is revised.

### C-SPACE-12 · Icon-to-label gap follows the size · checkable
Inside a control the gap between icon and label scales with size: xs 4 px, sm 8 px, md 8 px, lg 12 px, xl and 2xl 12 px (`--cds-layout-size-icon-gap-*`). Our own compositions of icon plus text reuse these values.
Source: `shell/node_modules/@carbon/web-components/es/components/layout/layout.scss.js`
Check: horizontal distance between an inline icon box and its adjacent label box is 4/8/12 px according to the row size.

### C-SPACE-13 · Space builds groups and hierarchy · review
Related items sit closer; more space around an element raises its importance; groups are separated by space before any divider line is added. Sections may be dense, but no page is dense everywhere: leave rest areas for the eye.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/spacing/overview.md (Designing with space)

### C-SPACE-14 · Horizontal spacing comes from the grid · review
Between columns, use the grid gutter (32 px wide, 16 px narrow, 1 px condensed), not ad hoc margins; inside a box use 16 px padding (spacing-05). Vertical rhythm between sections uses the fixed sizing scale (16, 24, 32, 48, 64, 80 px) as top or bottom margin of a box.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/spacing/overview.md (FAQ); https://www.carbondesignsystem.com/building-blocks/foundations/2x-grid/overview.md (Vertical rhythm)
