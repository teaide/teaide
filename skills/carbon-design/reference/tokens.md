# Carbon tokens as TeaIDE uses them

Values are Carbon v11's for the g100 theme (the shell's default) with g10 where it differs in kind. A widget never
names these: the shell maps the Widget library onto them. Write them in `DESIGN.md`, in CSS of a project's own web UI,
and when you judge a screenshot.

## Layers and colour (g100)

| Token | Value | Where |
| --- | --- | --- |
| `$background` | #161616 | chrome: header, rail, panels, bottom panel, status bar |
| `$layer-01` | #262626 | the editor area, a pane's content, tiles where a tile is right |
| `$layer-02` | #393939 | file headers in a review, inline threads, controls on `$layer-01` |
| `$layer-hover-01` / `$background-hover` | #333333 / rgba(141,141,141,0.16) | hover on the surface the element sits on |
| `$layer-selected-01` / `$background-selected` | #393939 / rgba(141,141,141,0.24) | the selected row |
| `$border-subtle-00` / `-01` | #393939 / #525252 | hairlines between regions, on `$background` / `$layer-01` |
| `$border-interactive` | #4589ff | the active tab's underline, the current rail item's bar, a splitter while dragged |
| `$interactive` | #4589ff | the one primary action |
| `$focus` | #ffffff | 2 px inset focus ring |
| `$text-primary` | #f4f4f4 | text |
| `$text-secondary` | #c6c6c6 | descriptions, folders in breadcrumbs, secondary columns |
| `$text-helper` / `$text-placeholder` | #a8a8a8 / #6f6f6f | hints, empty-state bodies, line numbers |
| `$text-disabled` | rgba(244,244,244,0.25) | disabled, never by opacity on the element |
| `$link-primary` | #78a9ff | links in prose only |
| `$icon-primary` / `$icon-secondary` | #f4f4f4 / #c6c6c6 | icons; file icons are secondary until the row is hovered or selected |
| `$support-error` | #fa4d56 | failed, errors |
| `$support-success` | #42be65 | done, passing, added lines |
| `$support-warning` | #f1c21b | needs you, caution |
| `$support-info` | #4589ff | running, information |

g10 (light) swaps the steps: `$background` #ffffff for content and #f4f4f4 for chrome; `$text-primary` #161616. A
design that only works on dark fails half its viewers; check `?theme=g10`.

Contrast: body text on its surface at least 4.5:1, large text (24 px, or 18.66 px bold) and icons 3:1. On g100,
`$text-helper` (#a8a8a8) on `$layer-01` (#262626) is about 6.4:1; `$text-placeholder` (#6f6f6f) on #262626 is about
3.0:1, so placeholder grey never carries information.

## Type (productive set, IBM Plex Sans and Plex Mono)

| Token | Size / line height | Weight | Use |
| --- | --- | --- | --- |
| `label-01` | 12 / 16 | 400 | meta, counts, status bar, key chips, table headers' captions |
| `helper-text-01` | 12 / 16 | 400 | hints under fields |
| `code-01` | 12 / 16 | 400 mono | paths, hashes, branch names, numbers in tables |
| `body-compact-01` | 14 / 18 | 400 | rows, body text in panes |
| `body-01` | 14 / 20 | 400 | prose (an agent's message, a description) |
| `heading-compact-01` | 14 / 18 | 600 | panel, pane and section titles |
| `code-02` | 14 / 20 | 400 mono | the editor, diffs, snippets |
| `heading-compact-02` | 16 / 22 | 600 | a card's or a widget's title |
| `heading-03` | 20 / 28 | 400 | a document page's title |
| `heading-04` | 28 / 36 | 400 | page headers of document pages only; never in the IDE's panes |
| `heading-05`+ | 32 / 40 and up | 300–400 | marketing and onboarding pages, never in the workbench |

The scale's sizes: 12, 14, 16, 18, 20, 24, 28, 32, 36, 42, 48, 54, 60, 68, 76, 84, 92 px. A view uses three or four of
them. Body text is never under 12 px.

## Spacing

| Token | px | Use |
| --- | --- | --- |
| `spacing-01` | 2 | a label and its value |
| `spacing-02` | 4 | icon to text, buttons in a toolbar |
| `spacing-03` | 8 | items in a group |
| `spacing-04` | 12 | inside dense rows |
| `spacing-05` | 16 | container padding, the grid margin, the one left edge |
| `spacing-06` | 24 | between sections |
| `spacing-07` | 32 | between groups of sections |
| `spacing-08` | 40 | rarely |
| `spacing-09` | 48 | the end of a page, the header's height |
| `spacing-10`–`13` | 64, 80, 96, 160 | page-level whitespace on document pages |

Not spacing: borders 1 px, focus 2 px, change bars 3 px.

## Sizes and density

Layout size contexts `xs` 24, `sm` 32, `md` 40, `lg` 48 px; density `condensed` (8 px inline padding) or `normal`
(16 px). TeaIDE's dense direction: chrome `sm` with `xs` rows, buttons in panes `sm`, `md` only in modals. Targets:
an icon button is at least 24×24 (`xs`), 32×32 where the pointer is coarse; phones use `lg` 48.

## Icons

`@carbon/icons` only: 16 px in content, 20 px in the header. Status icons are the only coloured icons.

## Motion

Productive: `fast-01` 70 ms (hover, press), `fast-02` 110 ms (toggles, chevrons), `moderate-01` 150 ms (menus,
tooltips, the palette entering), `moderate-02` 240 ms (panels, toasts). Easing standard `cubic-bezier(0.2, 0, 0.38,
0.9)`, entrance `(0, 0, 0.38, 0.9)`, exit `(0.2, 0, 1, 0.9)`. `prefers-reduced-motion` turns slides into fades.

## Radius and elevation

Square corners (0) on every container and control; Carbon tags are its one rounded shape. Elevation `0 2px 6px
$shadow` only for overlays: menus, the palette, tooltips, toasts.
