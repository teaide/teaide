# Carbon: Icons, pictograms and motion

UI icons (sizes, pairing with type, touch targets, colour, alignment, accessible names, and the Carbon-only tooltip rule for icon-only controls), pictograms (what they are for, minimum size, containers, colour, use in empty states), and motion (productive versus expressive, the six duration tokens, the six easing curves, choreography, reduced motion). Numbers are checked against `@carbon/motion` and `@carbon/web-components` 2.66.

Sources:
- https://www.carbondesignsystem.com/building-blocks/foundations/icons/guidelines.md
- https://www.carbondesignsystem.com/building-blocks/foundations/icons/code.md
- https://www.carbondesignsystem.com/building-blocks/foundations/pictograms/guidelines.md
- https://www.carbondesignsystem.com/building-blocks/foundations/pictograms/code.md
- https://www.carbondesignsystem.com/building-blocks/core/patterns/empty-states.md
- https://www.carbondesignsystem.com/building-blocks/core/patterns/status-indicators.md
- https://www.carbondesignsystem.com/building-blocks/foundations/motion/overview.md
- https://www.carbondesignsystem.com/building-blocks/foundations/motion/choreography.md
- https://www.carbondesignsystem.com/building-blocks/foundations/motion/code.md
- https://web-components.carbondesignsystem.com/?path=/docs/components-tooltip--overview, `components-toggletip--overview`, `components-definition-tooltip--overview`, `components-icon-button--overview`
- `shell/node_modules/@carbon/motion/scss/generated/_tokens.scss`, `_surfaces.scss`; `shell/node_modules/@carbon/styles/css/styles.css` (90 `prefers-reduced-motion` blocks)
- `shell/node_modules/@carbon/web-components/es/components/icon-button/icon-button.js`, `tooltip/tooltip.js`
- `vendor/carbon-builder/references/accessibility-rules.md`, `framework-rules.md` §4, `common-pitfalls.md` §5

### C-ICON-1 · Four icon sizes · checkable
Icons come only in 16, 20, 24 and 32 px; components use 16 px by default. One role keeps one size across the product (all toolbar icons the same size, all tree icons the same size).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/icons/guidelines.md; https://www.carbondesignsystem.com/building-blocks/foundations/icons/code.md
Check: every Carbon icon `svg` has width = height ∈ {16, 20, 24, 32}; icons in the same component role share one size.

### C-ICON-2 · Icon size follows the text · checkable
16 px icons pair with 14 px Plex, 20 px icons with 16 px Plex; 24 and 32 px are for places that need a larger glyph. Never scale an icon off its artboard to fit text.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/icons/guidelines.md
Check: icon adjacent to a text run: (14 px text → 16 px icon), (16 px text → 20 px icon).

### C-ICON-3 · Only verified Carbon icons · checkable
Use only icons from `@carbon/icons`, imported by exact name and size (`@carbon/icons/es/<name>/<size>.js`); confirm the name exists in the installed package before use, never guess it. No emoji, no other icon fonts or sets, no hand-drawn SVG glyphs. Status icons come only from the approved set in the status indicator pattern.
Source: `vendor/carbon-builder/references/framework-rules.md` §4, `common-pitfalls.md` §5; https://www.carbondesignsystem.com/building-blocks/core/patterns/status-indicators.md (Standardization)
Check: every imported icon path resolves under `shell/node_modules/@carbon/icons/es/`; no inline `<svg>` path data in shell templates outside Carbon icon helpers; no emoji code points in UI strings.

### C-ICON-4 · Touch targets of 44 px · checkable
Any interactive icon has a hit area of at least 44 by 44 px on touch; add padding, do not enlarge the glyph (Carbon's example: a 22 px icon centred in a 48 px target). On touch layouts use `lg` (48 px) icon buttons; dense desktop chrome may use `sm` (32 px) icon buttons.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/icons/guidelines.md (Touch targets)
Check: under `(pointer: coarse)` or at 320–671 px widths, every clickable icon's bounding box is ≥ 44 × 44 px.

### C-ICON-5 · Solid, single colour, same as its text · checkable
Icons are one solid colour with the same 4.5:1 contrast duty as text, and an icon beside a label takes the label's colour token. Icons have no interaction states of their own; hover, active and selected change the background behind them.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/icons/guidelines.md (Color)
Check: computed `fill` of each icon equals the `color` of its adjacent label; icon `fill` does not change on `:hover` unless its label colour also changes (secondary → primary).

### C-ICON-6 · Centre icons on text · checkable
Next to text, icons are centred vertically on the line, never baseline-aligned.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/icons/guidelines.md (Alignment)
Check: vertical centre of each inline icon box equals the vertical centre of its adjacent text line box ±1 px.

### C-ICON-7 · Decorative versus meaningful icons · checkable
Carbon icons are decorative by default (`aria-hidden="true"`). An icon that carries meaning on its own gets an accessible name (`aria-label` or `aria-labelledby`, which adds `role="img"`); an icon inside a labelled button stays hidden.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/icons/code.md (Focus and aria-label); `vendor/carbon-builder/references/accessibility-rules.md` (Images and icons)
Check: every `svg` in the DOM has either `aria-hidden="true"` or an accessible name; axe `svg-img-alt`.

### C-ICON-8 · Icon-only controls use Carbon's icon button with its tooltip · checkable
An action shown as an icon alone is a `cds-icon-button` (or the icon-only form of `cds-button`) whose label goes in the built-in Carbon tooltip (`slot="tooltip-content"`), giving both a visible hover/focus label and the accessible name. `cds-icon-button` defaults to size lg (48 px), so set `size` (see spacing.md).
Source: https://web-components.carbondesignsystem.com/?path=/docs/components-icon-button--overview; `shell/node_modules/@carbon/web-components/es/components/icon-button/icon-button.js`; `vendor/carbon-builder/references/accessibility-rules.md` (Required props)
Check: every button whose only content is an icon is a `cds-icon-button` with non-empty `tooltip-content`, and has an accessible name (axe `button-name`).

### C-ICON-9 · No native `title` tooltips · checkable
The browser `title` tooltip is not Carbon: it ignores theme and type, appears after a delay, and in lists it covers the next row. Use `cds-tooltip` (short label for an icon or truncated text, on hover and focus, no interactive content), `cds-toggletip` (opened by click, may hold links or buttons), or `cds-definition-tooltip` (definition of a term in text). Truncated text uses `cds-truncated-text`, not `title`.
Source: https://web-components.carbondesignsystem.com/?path=/docs/components-tooltip--overview; https://web-components.carbondesignsystem.com/?path=/docs/components-toggletip--overview; https://web-components.carbondesignsystem.com/?path=/docs/components-definition-tooltip--overview
Check: zero `title` attributes on HTML elements in shell templates and in the rendered DOM (allowed: `<title>` inside `svg`, `iframe[title]`).

### C-ICON-10 · Two-tone icons via the inner path · review
A few icons (for example filled warnings) have an inner path; colour it with the `[data-icon-path="inner-path"]` selector and tokens, keeping the outer and inner colours from the status palette.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/icons/code.md (Two-tone icons)

### C-PICTO-1 · Pictograms are illustrations, 48 px and up · checkable
Pictograms illustrate a concept (empty states, onboarding, interstitial screens, marketing tiles); they never replace UI icons and are never used as logos or in product-name lockups. Minimum size is 48 px; scale only at accepted increments of the original artboard.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/pictograms/guidelines.md
Check: pictogram `svg` elements are ≥ 48 px and their size is a multiple of 16 px; no pictogram inside buttons, menus or toolbars.

### C-PICTO-2 · Productive pictograms by default · review
Use productive pictograms (flat, simple) in product UI; expressive pictograms (gradients, transparency, depth) only where a strong graphic is wanted, only on backgrounds of value 80 and above or 20 and below, never on gradients, in the theme variant that matches the background (light, dark, monochromatic light, monochromatic dark).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/pictograms/guidelines.md

### C-PICTO-3 · Containers, clearance and colour · review
A container behind a pictogram is a circle or a square only, the pictogram is optically centred and never cropped, and clearance is at least a quarter of the scaled grid on every side. Pictogram colours must contrast with their ground: dark grounds 70 to 100, light grounds no darker than 10 to 20, tones from the same family or gray; swap assets between light and dark modes.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/pictograms/guidelines.md; https://www.carbondesignsystem.com/building-blocks/foundations/color/guidelines.md (Consider illustrations)

### C-PICTO-4 · Pictograms in empty states · checkable
In an empty state the image is optional and related to the situation, and its size follows the space; in tight spaces use text only. Elements are left-aligned as a block; the one exception is a small tile, where the image is centred above left-aligned text. Where several empty states can show at once, drop images and use a tertiary button. The empty state replaces the missing element (a table's headers and footer disappear).
Source: https://www.carbondesignsystem.com/building-blocks/core/patterns/empty-states.md
Check: an empty table renders no `thead`; at most one primary button among all visible empty states; empty states narrower than 320 px contain no image.

### C-MOTION-1 · Productive by default, expressive rarely · review
Productive motion (efficient, subtle) covers task UI: button states, dropdowns, disclosures, tables, data visualisations. Expressive motion (vibrant, visible) is reserved for significant moments: opening a new page, the primary action, a system alert or notification appearing, or when the movement itself carries meaning.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/motion/overview.md (Style)

### C-MOTION-2 · Six durations only · checkable
fast-01 70 ms (button, toggle micro-interactions); fast-02 110 ms (fades); moderate-01 150 ms (small expansion, short moves; Carbon's disclosure surface); moderate-02 240 ms (expansion, system communication, toasts); slow-01 400 ms (large expansion, important notifications); slow-02 700 ms (background dimming). Larger distance or size gets a longer step. The prebuilt CSS emits no `--cds-duration-*` properties, so plain CSS writes these literal values (or uses `$duration-*` in SCSS).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/motion/overview.md (Duration tokens); `shell/node_modules/@carbon/motion/scss/generated/_tokens.scss`
Check: every `transition-duration`/`animation-duration` in shell CSS and computed styles is in {70, 110, 150, 240, 400, 700} ms (or 0).

### C-MOTION-3 · Six easing curves only · checkable
Standard: productive `cubic-bezier(0.2, 0, 0.38, 0.9)`, expressive `cubic-bezier(0.4, 0.14, 0.3, 1)`. Entrance: productive `cubic-bezier(0, 0, 0.38, 0.9)`, expressive `cubic-bezier(0, 0, 0.3, 1)`. Exit: productive `cubic-bezier(0.2, 0, 1, 0.9)`, expressive `cubic-bezier(0.4, 0.14, 1, 1)`. No `linear`, no keyword easings, no bounce or spring curves.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/motion/overview.md (Easing); `shell/node_modules/@carbon/motion/scss/generated/_tokens.scss`
Check: every `transition-timing-function`/`animation-timing-function` equals one of the six curves (spinners in Carbon's own loading component excepted).

### C-MOTION-4 · Which curve when · review
Standard easing when the element is visible from start to end (expanding a tile, sorting rows); entrance easing when it appears; exit easing when it leaves for good (closing a modal or toast). An element that leaves but stays nearby to be recalled, such as a side panel, exits with standard easing.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/motion/overview.md

### C-MOTION-5 · Stagger and sequence · checkable
When many items enter, stagger them (Carbon's example: 20 ms per table row) and keep the whole entrance within 500 ms. Order: static shell (header, navigation) → static body (headings, text, images) → dynamic content (table rows, query results) → primary action → animated content (charts).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/motion/choreography.md (Sequence and stagger)
Check: for a staggered list, (item count − 1) × delay + duration ≤ 500 ms.

### C-MOTION-6 · Motion on the grid, consistent in meaning · review
Paths follow the grid and never run diagonally (stagger horizontal and vertical parts to get a rounded corner). The same meaning gets the same motion (a table row expanding and a dropdown opening both use productive entrance/standard, with durations scaled to size). A panel on a higher layer slides in and dims what is below; a panel on the same layer pushes content. Confirm and cancel may exit differently on purpose.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/motion/choreography.md

### C-MOTION-7 · Do not restyle component motion · checkable
Carbon components already contain their micro-interaction motion; we do not override their transitions. Product motion only coordinates how components enter, leave and relate on the page.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/motion/overview.md (Carbon in motion)
Check: no shell CSS rule sets `transition` or `animation` on a `cds-*` element, a `::part()` of one, or a `.cds--*` class.

### C-MOTION-8 · Purposeful and immediate · review
Every animation answers a need (feedback, orientation, progressive disclosure, guiding attention); user input gets immediate feedback, micro-interactions stay around 70 to 110 ms with eased-out deceleration, and large transitions keep a continuous element to guide the eye. Keyboard-driven, high-frequency actions are not animated.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/motion/overview.md (Evaluation checklist)

### C-MOTION-9 · Reduced motion and static fallbacks · checkable
Honour `prefers-reduced-motion: reduce` (Carbon's own CSS does so in 90 places): our transitions and animations are removed or reduced to opacity under it, and every state change can also be understood without motion.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/motion/overview.md (Adaptive interface motion design); `shell/node_modules/@carbon/styles/css/styles.css`
Check: with reduced motion emulated, no shell element has computed `animation-duration` or `transition-duration` > 0 except opacity fades ≤ 110 ms.
