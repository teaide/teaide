# Carbon: Colour, themes and layers

The four Carbon themes, the layering model (background, layer-01/02/03, fields, borders) with its explicit and contextual tokens and the `cds-layer` element, inline theming and light/dark mode, interaction and focus tokens, text and icon tokens, contrast rules, and the status colours and indicators. Hex values are read from the installed `@carbon/themes` (via `@carbon/styles` 1.119) so a script can compare computed colours against them.

Sources:
- https://www.carbondesignsystem.com/building-blocks/foundations/color/overview.md
- https://www.carbondesignsystem.com/building-blocks/foundations/color/guidelines.md
- https://www.carbondesignsystem.com/building-blocks/foundations/color/tokens.md
- https://www.carbondesignsystem.com/building-blocks/foundations/themes/code.md
- https://www.carbondesignsystem.com/building-blocks/foundations/accessibility/color.md
- https://www.carbondesignsystem.com/building-blocks/core/patterns/status-indicators.md
- https://web-components.carbondesignsystem.com/?path=/docs/components-layer--overview
- `shell/node_modules/@carbon/themes` (token values for white, g10, g90, g100), `shell/node_modules/@carbon/styles/scss/_zone.scss`, `scss/_layer.scss`, `css/styles.css` (`.cds--white|g10|g90|g100`, `.cds--layer-one|two|three`)
- `shell/node_modules/@carbon/web-components/es/components/layer/layer.js`, `layer.scss.js`; `icon-indicator/`, `shape-indicator/`, `badge-indicator/`
- `vendor/carbon-builder/references/implementation-guardrails.md` §5, §7, §8; `accessibility-rules.md`

### C-COLOR-1 · Four themes, named by their background · checkable
White (`background` #ffffff), Gray 10 (#f4f4f4), Gray 90 (#262626), Gray 100 (#161616). The theme is applied by a class on `body` or a section: `cds--white`, `cds--g10`, `cds--g90`, `cds--g100` (all four are in the prebuilt CSS). `body` always carries one theme class.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/overview.md; `shell/node_modules/@carbon/styles/scss/_zone.scss`; `vendor/carbon-builder/references/implementation-guardrails.md` §7
Check: `document.body.classList` contains exactly one of `cds--white|cds--g10|cds--g90|cds--g100`; computed `--cds-background` equals that theme's value.

### C-COLOR-2 · Tokens only, no literal colours · checkable
Every colour in our CSS is a Carbon token (`var(--cds-text-primary)`, `var(--cds-layer)`, ...). Literal hex, rgb or named colours do not switch with the theme and are forbidden; component tokens (button, tag, notification, status) are used only by their own component.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/overview.md (Tokens, Component tokens); `vendor/carbon-builder/references/implementation-guardrails.md` §5
Check: grep shell CSS/TS styles for `#[0-9a-f]{3,8}\b`, `rgb(`, `hsl(` and colour keywords outside token fallbacks → zero; `--cds-button-*`, `--cds-tag-*`, `--cds-notification-*` appear only in matching component overrides.

### C-COLOR-3 · Layering model values · checkable
Light themes alternate White and Gray 10 per layer; dark themes go one step lighter per layer. White: background #ffffff, layer-01 #f4f4f4, layer-02 #ffffff, layer-03 #f4f4f4. Gray 10: #f4f4f4, #ffffff, #f4f4f4, #ffffff. Gray 90: #262626, #393939, #525252, #6f6f6f. Gray 100: #161616, #262626, #393939, #525252. Fields follow the same values (field-01 = layer-01 ...).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/overview.md (Layering model); `shell/node_modules/@carbon/themes`
Check: computed background of each surface equals `background` or a `layer-0N` value of the active theme; nesting depth of painted layers ≤ 3.

### C-COLOR-4 · Never darker than the ground in dark themes · review
In Gray 90 and Gray 100 a component is never darker than what it sits on, except in high-contrast mode; in light themes avoid midtones. A high-contrast moment (light thing on dark ground or the reverse) comes from `inverse` tokens (tooltips) or inline theming, never from ad hoc colours.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/overview.md

### C-COLOR-5 · Explicit layer sets pair by number · checkable
Explicit layering tokens end in -00 (base), -01, -02, -03 and are used as a set: a component sitting on `layer-01` uses `layer-02`-set tokens for its own surface; a field is itself a layer, so a field on `layer-01` is `field-02`, on `layer-02` is `field-03`, and its bottom border `border-strong-02`; `border-subtle-0N` pairs with the layer number it is drawn on (`border-subtle-00` on the base background). Text and icon tokens work across layers and carry no number.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/guidelines.md (Layering tokens)
Check: for each element with a `field-0N` background, its nearest painted ancestor uses `layer-0(N-1)` or `background` (N=1).

### C-COLOR-6 · Contextual tokens through `cds-layer` · checkable
Reusable surfaces use the unnumbered contextual tokens (`--cds-layer`, `--cds-field`, `--cds-border-subtle`, `--cds-border-strong`, `--cds-layer-hover`, ...) and are wrapped in `<cds-layer>`; nesting sets the level automatically (0, 1, 2 → layer-01, -02, -03, capped at 3) and `with-background` paints `--cds-layer-background`. Plain markup uses `cds--layer-one|two|three` with `cds--layer__with-background`. Never set `level` by hand; without `with-background` the layer only switches token context.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/guidelines.md (Contextual tokens); `shell/node_modules/@carbon/web-components/es/components/layer/layer.js`; `vendor/carbon-builder/references/implementation-guardrails.md` §8 (Layer System)
Check: no `cds-layer[level]` in source templates (the attribute is reflected at runtime, so check source, not DOM); nesting depth of `cds-layer` ≤ 3.

### C-COLOR-7 · `layer-accent` is not a layer · review
`layer-accent-01/02/03` (White theme #e0e0e0, Gray 100 #393939 at -01) is a supporting colour inside a component on that layer (unselected tabs, skeleton-like fills, contained-list headers), not an extra surface level.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/guidelines.md

### C-COLOR-8 · Inline theming for major shifts only · review
Wrapping a region in another theme class (for example a Gray 100 UI Shell header or side panel on a White page) is for high-contrast moments only; subtle shifts are handled by layers. Inlining White inside Gray 10, or Gray 90 inside Gray 100, is almost never right.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/guidelines.md (Inline theming)

### C-COLOR-9 · Light and dark mode from one token set · checkable
Ship one light theme (White or Gray 10) and one dark theme (Gray 90 or Gray 100), follow `prefers-color-scheme` until the user picks, and offer the choice in settings or the profile panel. Because every colour is a token (C-COLOR-2), switching the class switches everything; illustrations and pictograms are swapped or drawn on transparent grounds so they suit both modes.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/guidelines.md (Light or dark mode); https://www.carbondesignsystem.com/building-blocks/foundations/themes/code.md
Check: rendering each surface under `cds--white|g10|g90|g100` yields no element whose colours are unchanged between a light and a dark theme (except images that are explicitly mode-neutral).

### C-COLOR-10 · Interaction states use their own tokens · checkable
Hover uses `-hover` tokens (half a step: lighter for values Black to 70, darker for 60 to White) and nothing else; active uses `-active` (two full steps); selected uses `-selected` (one full step). Secondary text or icons switch to primary on hover and selection (for example an overflow menu: `text-secondary` on `layer` becomes `text-primary` on `layer-hover`). No opacity or filter hacks for states.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/overview.md (Interaction states)
Check: hover/active/selected rules in shell CSS reference `--cds-*-hover`, `--cds-*-active`, `--cds-*-selected`; no `opacity`/`filter: brightness` on `:hover`.

### C-COLOR-11 · Focus is visible and tokenised · checkable
Every interactive element shows a 2 px focus border in `--cds-focus` (Blue 60 #0f62fe in light themes, White in dark themes), with `--cds-focus-inset` (1 px, background-coloured) between border and element when needed for 3:1, and `--cds-focus-inverse` in high-contrast moments. Never remove Carbon's outline; a replacement is `outline: 2px solid var(--cds-focus)`.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/overview.md (Focus); `vendor/carbon-builder/references/accessibility-rules.md` (Focus visibility)
Check: grep for `outline: none|outline: 0` without a replacement → zero; tabbing through each surface shows a 2 px outline or box-shadow whose colour equals `--cds-focus` on every stop.

### C-COLOR-12 · Disabled is gray and inert · checkable
Disabled elements use gray-family disabled tokens (`text-disabled`, `icon-disabled`, `layer-*-disabled`, `border-disabled`, `field-disabled`) whatever their base hue, receive no hover or focus, and are exempt from contrast minimums (light themes White to Gray 50, dark Gray 90 to Gray 40).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/overview.md (Disabled)
Check: elements with `disabled`/`aria-disabled="true"` have computed colours equal to disabled tokens and no `:hover` style change.

### C-COLOR-13 · Blue means action · review
The core blue family is the single primary-action and link colour (`interactive`, `link-primary`, `button-primary`: #0f62fe in light themes; `link-primary` #78a9ff and `interactive` #4589ff in dark). Other hues appear sparingly and only with meaning (status, data visualisation, AI). The neutral grays carry the layout.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/overview.md (Color anatomy)

### C-COLOR-14 · Text and icon tokens by role · checkable
Text: `text-primary` (#161616 light / #f4f4f4 dark), `text-secondary` (#525252 / #c6c6c6), `text-helper` (#6f6f6f; #a8a8a8 in Gray 100), `text-placeholder` (40% primary), `text-on-color` (#ffffff, on coloured fills), `text-disabled` (25%), `text-error`, `text-inverse`. Icons mirror them: `icon-primary`, `icon-secondary`, `icon-on-color`, `icon-disabled`, `icon-inverse`. An icon next to text uses the text's role.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/color/tokens.md; `shell/node_modules/@carbon/themes`
Check: computed `color` of text and `fill` of icons resolve to the listed tokens of the active theme; an icon and its adjacent label have equal colour.

### C-COLOR-15 · Contrast minimums · checkable
Standard text 4.5:1; large text (24 px regular/light, 19 px SemiBold) 3:1; UI component boundaries, states and meaningful graphics 3:1 against adjacent colours; text over images or gradients must pass everywhere it can appear. Carbon's step table helps: from Gray 100, 4.5:1 needs Gray 50 or lighter; from White, Gray 60 or darker.
Source: https://www.carbondesignsystem.com/building-blocks/foundations/accessibility/color.md; https://www.carbondesignsystem.com/building-blocks/foundations/color/overview.md (Contrast ratios)
Check: axe `color-contrast` plus a non-text contrast pass (borders of inputs, focus rings, status shapes) in all four themes.

### C-COLOR-16 · Never colour alone · checkable
Meaning is never carried by colour alone: status needs at least two of colour, shape and symbol, plus a text label wherever space allows. Links in running text are distinguishable without colour (underline).
Source: https://www.carbondesignsystem.com/building-blocks/foundations/accessibility/color.md; https://www.carbondesignsystem.com/building-blocks/core/patterns/status-indicators.md (Accessibility)
Check: every element using a `support-*` colour has an accompanying icon/shape with a distinct path and a text label or `aria-label`.

### C-COLOR-17 · Status palette and meanings · checkable
`support-error` red (#da1e28 light, #fa4d56 Gray 100, #ff8389 Gray 90) = danger/error; `support-caution-major` orange #ff832b = serious warning; `support-warning` / `support-caution-minor` yellow #f1c21b = warning; `support-success` green (#24a148 light, #42be65 dark) = normal/success; `support-info` blue (#0043ce light, #4589ff dark) = passive information and progress; `support-caution-undefined` purple (#8a3ffc / #a56eff) = undefined; gray = draft, neutral, not started. These colours are for status only; the extended yellow/orange palette is reserved for data visualisation and some indicators.
Source: https://www.carbondesignsystem.com/building-blocks/core/patterns/status-indicators.md (Status color palette); `shell/node_modules/@carbon/themes`
Check: `--cds-support-*` tokens are used only inside status indicators, notifications, validation and charts.

### C-COLOR-18 · Status indicator variants and sizes · checkable
Icon indicator = icon + shape + colour + label: 16 px icon with 14 px text or 20 px icon with 16 px text. Shape indicator: 16 px shape with 14 or 12 px text, needs an outline (especially yellow and orange in light themes) and a label, placed before the label. Badge with number: only on the 48 px header icon button, at most three characters with the last a "+"; dot badge: toolbar icon buttons. Differential indicator: "+"/"−", caret or arrow, colour optional (green positive, red negative). Web components: `cds-icon-indicator`, `cds-shape-indicator` (both preview in the 2.66 Storybook), `cds-badge-indicator`.
Source: https://www.carbondesignsystem.com/building-blocks/core/patterns/status-indicators.md; https://web-components.carbondesignsystem.com/?path=/docs/preview-status-indicators-icon-indicator--overview
Check: icon indicators measure 16 px next to 14 px text or 20 px next to 16 px text; numbered badges appear only inside 48 px `cds-header-global-action`; badge text length ≤ 3.

### C-COLOR-19 · Status restraint · review
Show a status only when the user must notice or act; otherwise plain text. More than five or six indicators in view overwhelm. A consolidated status takes the highest-attention colour of its parts (green + yellow + red → red). Do not reuse one shape in different colours for different meanings within one experience. Stack indicators left-aligned with their labels.
Source: https://www.carbondesignsystem.com/building-blocks/core/patterns/status-indicators.md

### C-COLOR-20 · Translucent hover on the base layer · review
`background-hover` is a translucent gray (rgba(141,141,141,0.12) light, 0.16 dark) and `overlay` behind modals is rgba(0,0,0,0.6); use these tokens rather than inventing scrims or tints.
Source: `shell/node_modules/@carbon/themes`; https://www.carbondesignsystem.com/building-blocks/foundations/color/tokens.md
