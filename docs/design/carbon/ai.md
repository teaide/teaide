# Carbon: AI (Carbon for AI)

These are Carbon for AI's rules for marking, styling and explaining AI-generated content, restated for TeaIDE. TeaIDE is an agent product, so every rule is phrased for **content produced by an AI agent**: an agent's card or message, a review verdict, a generated widget or mock-up, a value an agent filled into a form, a file or table an agent wrote. The same rules apply whether one word, one cell, one card or a whole surface came from an agent. It covers the AI label, the explainability popover, AI presence styling on components, revert, visibility levels, the AI chat surface and the build-safety rules from the vendored Carbon skill. Tags and attributes were checked against `@carbon/web-components` 2.66 in `shell/node_modules`. Every rule says whether a script can decide it (**checkable**) or a human or critic must look (**review**). Component sizes and general rules are in `components.md`, and patterns are in `patterns.md`.

Sources:
- Carbon for AI: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (read via the `.md` link in https://carbondesignsystem.com/llms.txt; the old URL https://carbondesignsystem.com/guidelines/carbon-for-ai/ redirects here)
- AI label: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines, `/specifications`, `/accessibility`
- AI presence sections of component pages: https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines, `/form/guidelines`, `/modal/guidelines`, `/tile/guidelines`, `/text-input/guidelines`, `/dropdown/guidelines`, `/tag/guidelines`
- Web components Storybook (story ids checked against https://web-components.carbondesignsystem.com/index.json): https://web-components.carbondesignsystem.com/
- Shipped package: `/Users/gleb/Home/teaide/shell/node_modules/@carbon/web-components` 2.66.0 (`custom-elements.json`, `es/components/ai-label/*`, `es/components/tile/tile.js`, `es/components/ai-skeleton/*`) and the `ai-*` tokens in `@carbon/styles`
- Vendored Carbon skill (Apache-2.0): `vendor/carbon-builder/references/ai-chat-protocols.md`, `vendor/carbon-builder/references/implementation-guardrails.md`

## Shipped parts

| part | tag | key attributes (default) |
| --- | --- | --- |
| AI label | `cds-ai-label` | `kind` "" (default) / `inline`; `size` `mini` 16, `2xs` 20, `xs` 24, `sm` 32, `md` 40, `lg` 48, `xl` 64 (default `xs`); inline sizes `sm` 16 / `md` 18 / `lg` 22; `slot="ai-label"` (set automatically); `ai-text` ("AI"); `ai-text-label`; `button-label` ("Show information"); `alignment` (`top`); `autoalign`; `revert-active`; `revert-label` ("Revert to AI input") |
| Popover actions | `cds-ai-label-action-button` | `slot="actions"`; button `kind`, `size` |
| AI skeleton | `cds-ai-skeleton-text`, `cds-ai-skeleton-placeholder`, `cds-ai-skeleton-icon` | as the plain skeletons |
| Hosts with AI presence | `cds-tile` and tile variants, `cds-modal`, `cds-table` (table, header cell, row), `cds-text-input`, `cds-textarea`, `cds-number-input`, `cds-select`, `cds-dropdown`, `cds-combo-box`, `cds-multi-select`, `cds-checkbox`, `cds-checkbox-group`, `cds-radio-button(-group)`, `cds-tag` variants, date picker | a host that receives a `cds-ai-label` child sets its own `ai-label` attribute and switches to the AI styling |
| Chat button (preview) | `cds-chat-button` | `kind`, `size` (`lg`), `is-quick-action` |

`@carbon/ai-chat`, Carbon's full chat framework, is **not** installed in `shell/node_modules`.

## C-AI-GEN · Principles

Reference: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (Introduction, AI components)

### C-AI-GEN-1 · Mark every piece of agent-produced content · checkable
Anything an AI agent generated or recommended carries an AI label at the level where it appears. That includes a whole card, a section, a table column, a cell or one inline phrase. Human-authored content never carries one.
Source: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (Introduction); https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (When to use)
Check: in the view model every rendered item has a provenance field (`Agent`/`Human`); the Elm view emits a `cds-ai-label` child exactly for `Agent` items (DOM: each element marked `data-provenance="agent"` contains or is labelled by one `cds-ai-label`, and `human` items contain none).

### C-AI-GEN-2 · AI styling is never decoration · checkable
The AI look (the `ai-label` host attribute, the `--cds-ai-*` aura, border and popover tokens, AI skeletons) appears only where agent content exists. It is never used for branding, highlights, "new" badges or empty states.
Source: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (Don't use the Carbon for AI styling as decoration); https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (When not to use)
Check: app CSS references `--cds-ai-*` tokens only in rules scoped to `[ai-label]` hosts; DOM: every element with the `ai-label` attribute has a `cds-ai-label` child.

### C-AI-GEN-3 · Explanations stay out of the way until asked for · review
The explanation of agent output lives behind the AI label and opens on request. It does not interrupt the workflow, as modals or auto-opened popovers would, and does not crowd the content.
Source: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (Integrate explainability into the overall user workflow)

### C-AI-GEN-4 · Use the provided components, not look-alikes · checkable
The AI marker is always `cds-ai-label`, and AI-styled surfaces are the Carbon components listed above with a label inside. A hand-drawn "AI" pill, sparkle icon or gradient border is not allowed, because only the shipped component is contrast-tested in all four themes.
Source: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (Accessibility: AI label provides accessible AI visibility)
Check: source: no text node "AI"/"KI"/"IA" outside `cds-ai-label`; no custom gradient borders on cards.

## C-AI-LABEL · AI label

Use for: the indicator of AI presence, which is also the trigger of the explainability popover. The default kind goes on components and containers, and `kind="inline"` goes next to short text. Not for: a button that starts an AI action ("regenerate", "ask agent"), which needs its own UI icon, or decoration.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-ai-label--default ; https://web-components.carbondesignsystem.com/?path=/story/components-ai-label--inline-with-content

### C-AI-LABEL-1 · The label explains; it never acts · checkable
`cds-ai-label` only opens explainability. It is never the trigger for an agent action and never has custom click behaviour. Actions such as Regenerate or Accept are separate buttons with their own icons, or `cds-ai-label-action-button`s inside the popover footer.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Don't use the AI label as a trigger for AI actions; Don't modify AI label behaviors)
Check: source: no `Html.Events.on*` handler on a `cds-ai-label` node other than open/close tracking.

### C-AI-LABEL-2 · Size by neighbourhood · checkable
- Default labels range from `mini` 16 to `xl` 64 px. Next to ghost icon buttons, the label is one size smaller than the buttons, so a `sm` 32 icon-button row gets an `xs` 24 label.
- Inline labels match the text they sit in: `sm` with 12 px type, `md` with 14 px and `lg` with 16 px.
- Containers such as `cds-tile` force the label to `xs`.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Default sizes, Inline sizes); `es/components/tile/tile.js` (sets `size="xs"`)
Check: source: every `cds-ai-label` has `size`; inline labels have `kind="inline"` and a size matching the surrounding type token; DOM: a label in an icon-button group is exactly one size step below the buttons' `size`.

### C-AI-LABEL-3 · Consistent placement · checkable
- Containers (card, tile, modal, panel): top right, with margin and never flush to the edge.
- Inputs: right side, vertically centred.
- With other icons: the leftmost icon in the group. Icons that change size or position (expandable search, sort toggles) stay to its left.
- RTL layouts mirror all of this.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Placement)
Check: DOM: for container hosts, the label's box is in the top-right quadrant and offset ≥ 8 px from both edges; in an icon group, the label is the first icon after any expandable search or sort control.

### C-AI-LABEL-4 · Placement in tables · checkable
- Whole table generated: the label goes top right of the table header.
- A column: far right of the column header, with the sort icon to its left.
- A row: far left of the row, before selection and expansion controls.
- A single cell: an inline label to the left of the cell text.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (In data tables); https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines (AI presence)
Check: source: `cds-ai-label` appears as a child of `cds-table` (whole table), `cds-table-header-cell` (column), `cds-table-row` (row) or as `kind="inline"` inside `cds-table-cell` (cell), and never more than one of these for the same content.

### C-AI-LABEL-5 · Never disabled · checkable
The label stays enabled, with its hover and focus states, even when its host is disabled or read-only, because explainability must stay reachable. This covers agent output shown in a locked review.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (States)
Check: source/DOM: no `cds-ai-label` has `disabled`, and none sits inside an element with `inert`.

### C-AI-LABEL-6 · Text "AI", localized · review
The label text is the abbreviation for artificial intelligence: "AI" by default, localized where needed (KI, IA, ИИ). It is never replaced by the agent's name or a product mark. Name the specific agent inside the explainability popover instead.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Localization)

## C-AI-EXPLAIN · Explainability popover

Use for: the first layer of explaining agent output, opened from the label. The label's popover content goes inside `cds-ai-label`, with action buttons in `slot="actions"`.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-ai-label--default

### C-AI-EXPLAIN-1 · Every label opens an explanation · checkable
Every `cds-ai-label` has popover content. A label that opens nothing is not allowed.
Source: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (Use the AI label as the path to explainability); https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Explainability popover)
Check: source: each `cds-ai-label` node has at least one non-action child with text.

### C-AI-EXPLAIN-2 · Follow the four-part template · review
Content follows Carbon's template:
1. Overview: what the agent did and why, in a sentence or two.
2. Supporting details: model or agent, confidence, inputs used.
3. Artifacts and resources: sources, files or runs the output drew on.
4. Additional actions: for example "View run", "Open diff" or "Regenerate".
The popover is a summary, so deeper detail goes to a linked page or panel.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Explainability template)

### C-AI-EXPLAIN-3 · Behaves like a toggletip · checkable
The popover opens on click, Enter or Space and stays open until the user clicks or tabs away or presses Esc, which returns focus to the label. It auto-positions (`autoalign`) so it is never cut off. Tab moves into interactive content, and Tab past the last item closes it.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Opening and dismissing the popover, Popover orientation); https://carbondesignsystem.com/building-blocks/core/components/ai-label/accessibility
Check: DOM: after activating the label, the popover is open and fully inside the viewport; Esc closes it and `document.activeElement` is the label's button.

### C-AI-EXPLAIN-4 · Only Carbon's AI popover styling · checkable
The popover keeps Carbon's AI background and aura gradients (`--cds-ai-popover-background`, `--cds-ai-aura-start`/`-end`, `--cds-ai-border-start`/`-end`), 24 px padding and a 48 px footer. Do not restyle it.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/specifications (Explainability popover color, structure)
Check: app CSS contains no selector targeting the AI label's popover or shadow parts.

## C-AI-PRESENCE · AI presence on components

Use for: switching a Carbon component to the AI visual style because agent content fills it. The component works exactly as before, plus the label and popover.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-tile--with-ai-label ; https://web-components.carbondesignsystem.com/?path=/story/components-modal--with-ai-label ; https://web-components.carbondesignsystem.com/?path=/story/components-form--with-ai-label ; https://web-components.carbondesignsystem.com/?path=/story/components-datatable-withailabel--ai-label-with-selection ; https://web-components.carbondesignsystem.com/?path=/story/components-text-input--with-ai-label ; https://web-components.carbondesignsystem.com/?path=/story/components-tag--with-ai-label

### C-AI-PRESENCE-1 · Presence comes from a label child · checkable
A component becomes AI-styled only by containing a `cds-ai-label`. The host then sets its own `ai-label` attribute, and app code never sets that attribute or the AI tokens by hand.
Source: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (AI components: each AI component has an embedded AI label); `es/components/tile/tile.js` (`setAttribute("ai-label", "")` on slot change)
Check: source: no `attribute "ai-label"` written in Elm; DOM: `[ai-label]` hosts all contain a `cds-ai-label`.

### C-AI-PRESENCE-2 · Broad or focused, never both on the same content · checkable
If the agent produced the whole container (a whole agent card, form, modal or table), style the container and give it one label. If it produced only some parts, style only those components, each with its own label, and leave the container plain.
Source: https://carbondesignsystem.com/building-blocks/core/components/form/guidelines (AI presence); https://carbondesignsystem.com/building-blocks/core/components/modal/guidelines (AI presence); https://carbondesignsystem.com/building-blocks/core/components/data-table/guidelines (AI presence)
Check: DOM: no `[ai-label]` host has an `[ai-label]` descendant that marks the same content (a container label and per-field labels never coexist unless C-AI-VIS-2 applies, which needs review sign-off).

### C-AI-PRESENCE-3 · Only components with an AI variant get the styling · checkable
The AI variants exist for checkbox, data table, date picker, dropdown (and combo box, multiselect), form, modal, number input, radio button, select, tag, text input and text area, and tile. Agent content in any other component gets an inline or container label nearby, not custom AI styling. For tags, only read-only and dismissible tags may hold the interactive label.
Source: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (Component list); https://carbondesignsystem.com/building-blocks/core/components/tag/guidelines (AI presence)
Check: source: `cds-ai-label` children only under the host tags listed in "Shipped parts"; never under `cds-selectable-tag` or `cds-operational-tag`.

### C-AI-PRESENCE-4 · AI loading uses AI skeletons · review
While an agent is still generating content for an AI-styled surface, use `cds-ai-skeleton-text`, `cds-ai-skeleton-placeholder` or `cds-ai-skeleton-icon` in the place of the final content. Plain skeletons stay for non-AI content. This rule is from the shipped package and its Storybook; Carbon's usage pages do not document it yet.
Source: `es/components/ai-skeleton/*`; https://web-components.carbondesignsystem.com/?path=/story/components-skeleton-ai-skeleton--ai-skeleton-text

## C-AI-REVERT · Revert to AI

Use for: a field, value or selection the agent proposed and the user then overrode.
Reference: https://web-components.carbondesignsystem.com/?path=/story/components-text-input--with-ai-label ; https://web-components.carbondesignsystem.com/?path=/story/components-dropdown--with-ai-label

### C-AI-REVERT-1 · Editing agent content drops the AI style · checkable
Once the user edits an agent-proposed value, the AI styling is removed and the label turns into the revert icon button, `cds-ai-label` with `revert-active`. Edited content is human content.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Revert function); https://carbondesignsystem.com/building-blocks/core/components/text-input/guidelines (Revert to AI)
Check: model: an `Edited` provenance state renders `cds-ai-label` with `revert-active`; DOM: after input, the host's label has `revert-active`.

### C-AI-REVERT-2 · Revert restores the original output · checkable
Activating revert puts back the agent's original value with its styling and label. The original must therefore be kept until the user saves or discards. `revert-label` names the action, for example "Revert to AI input".
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Revert function); https://carbondesignsystem.com/building-blocks/core/components/ai-label/accessibility (Input interactions)
Check: model: the provenance type keeps the agent value in the `Edited` state (`Edited { agentValue, userValue }`), so revert is total; `revert-label` non-empty.

## C-AI-VIS · Levels of visibility

Reference: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Levels of visibility)

### C-AI-VIS-1 · Focused labels when instances matter · review
Use one label per instance when users must tell agent content from human content, need an explanation per instance, or must act on each instance. Examples: per-suggestion review, per-cell values, per-file changes.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Use a focused AI label)

### C-AI-VIS-2 · A broad label summarizes a section · review
Use one label for a section when per-instance detail is not needed. Combine broad and focused labels only when AI runs throughout and instances still need separate explanation or action. The broad popover then summarizes and the focused ones explain.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/guidelines (Use a broad AI label; Using both)

## C-AI-CHAT · AI chat

Use for: a conversational surface between a user and an agent (tasks, insights, documents). Carbon ships it as `@carbon/ai-chat`, which TeaIDE does not have installed today.
Reference: https://github.com/carbon-design-system/carbon-ai-chat ; https://web-components.carbondesignsystem.com/?path=/story/preview-chat-button--default

### C-AI-CHAT-1 · Use Carbon's chat package or Carbon components, never a hand-built chat look · review
A chat surface is built from `@carbon/ai-chat` once it is adopted, or until then from Carbon components (`cds-layer`, `cds-text-input`/`cds-textarea`, `cds-button`, `cds-chat-button` for quick actions, `cds-ai-label` on agent messages). Never use a custom chat skin. Agent messages follow C-AI-GEN-1 like any other agent content.
Source: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (AI chat, Assets); `vendor/carbon-builder/references/implementation-guardrails.md` (§3 prefer official packages)

### C-AI-CHAT-2 · Build safety for `@carbon/ai-chat` · checkable
When `@carbon/ai-chat` is adopted, do not import CSS from it (for example `@carbon/ai-chat/es/index.css`), because its styles are encapsulated. Load it client-only if any server rendering exists. Use complete official examples, not partial snippets.
Source: `vendor/carbon-builder/references/ai-chat-protocols.md` (Build safety, File completeness rule); `vendor/carbon-builder/references/implementation-guardrails.md` (§2 AI chat SSR build-safety)
Check: source: no import path matching `@carbon/ai-chat/.*\.css`.

## C-AI-A11Y · Accessibility of AI marking

Reference: https://carbondesignsystem.com/building-blocks/core/components/ai-label/accessibility

### C-AI-A11Y-1 · The label is a named, focusable button · checkable
The label is in the tab order with an accessible name that includes "AI" (Carbon's default is "AI - Show information", with the second part coming from `button-label`), plus `aria-expanded`. In inputs it adds a second tab stop after the field.
Source: https://carbondesignsystem.com/building-blocks/core/components/ai-label/accessibility (Keyboard interactions, Development considerations)
Check: DOM: each `cds-ai-label`'s inner button is focusable, its accessible name contains the `ai-text` value, and it has `aria-expanded`.

### C-AI-A11Y-2 · Users can always tell AI is involved · review
At every level a person can see that an agent is involved before acting on its output: a label, the AI styling and an explanation one click away. Never present agent output as human-authored.
Source: https://carbondesignsystem.com/building-blocks/foundations/carbon-for-ai (Accessibility)
