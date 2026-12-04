# Live tiles, the palette, the header and toasts: before and after (2026-12-05)

These shots were taken on a clone of this repository in Live tiles, in headless Chrome at DPR 2 (scaled down here), the
same day. Numbers are CSS pixels, measured from the DOM (`getBoundingClientRect`); the pictures only confirm them.
The rules that came out of this pass are in [DESIGN.md](../DESIGN.md) §7 (Header, Toasts, Palette, Live tiles).
`test/e2e/tiles.mjs` checks them at 320, 390, 768, 1024, 1440 and 1920.

| | Before | After |
| --- | --- | --- |
| Gutter inside a group / between groups | 4 px / 48 px | 8 px / one empty cell (one pitch + 8 px) |
| Groups at 1440 | x 48–452 and 500–904: the right 37 % empty | x 32–663 and 777–1408: the width filled |
| Medium / wide tile at 1440 | 132 / 268 px | 205 / 418 px (98 px cells) |
| At 1920 | the same 132 px tiles at the left, about 1000 px empty | 120 px cells (the cap), grid centred: 132 px on each side |
| At 1024 | 132 / 268 px, right edge 904 | 141 / 290 px, right edge 992 (64 px cells, two groups) |
| Group title's text | 4 px right of its tiles' edge | on the edge (±1 px) |
| Header at 1440 | gaps of 8 px between boxes that read uneven; "Start" at 400; field 358–838, off centre | three regions 16 px apart; "Start" at 600; field 464–976, centred on the window |
| Palette at 1440 | 640 px wide at x 400, 42 px right of the field (358), 48 px field below the header's | its 32 px field exactly on the header's: x 464, y 8, 512 px wide |
| Palette at 1024 / 768 | 640 px at x 192, matching nothing | x 203 on the field's left edge, 480 px (30 rem minimum) |
| Palette rows | `code-02` mono paths, folder first (`demo/dune`) | name first in Plex Sans, folder after in dimmed `code-01`, matched letters in 600 |
| Palette hints | two lines | one line; gone under 30 rem |
| Decision toast | 448 × 122 | 448 × 84 (inline, action at the right) |
| `path_outside` and other file problems | red toast, the full path broken mid-segment | the status line and the tab; the message names the file |
| Tiles with only an icon | Tests, Search, Find anything | none: Tests shows the last run, Search the last query, Find anything left the default group |
| Repeated empty copy | "No changes" on Branch and Explorer; "goal" and "agents" twice | each tile says its own thing ("No questions / Ask anything", "All quiet / None running") |
| Terminal tile | a clipped prompt line | the last command, then Done or Running with its last output line |

The shots:

- Start at 1440: [before](before-start-1440.png) · [after](after-start-1440.png)
- Start at 1920: [before](before-start-1920.png) · [after](after-start-1920.png)
- Start at 1024: [before](before-start-1024.png) · [after](after-start-1024.png)
- Start at 390: [before](before-start-390.png) · [after](after-start-390.png)
- The palette at 1440: [before](before-palette-1440.png) · [after](after-palette-1440.png) · [after, with a query](after-palette-query-1440.png)
- The palette at 390: [before](before-palette-390.png) · [after](after-palette-390.png)
- The header at 768: [before](before-header-768.png) · [after](after-header-768.png)

Two blind critic rounds compared crop pairs in both orders, with a pixel diff and a binary checklist. Round 1
preferred the after shot in all seven pairs. It confirmed two problems in the after shots: cramped subtitles in 64 px
medium tiles, and the Branch tile's content starting lower than its neighbours (it flipped through frames of changed
files). Round 2 confirmed both fixed, and the version that fixed them was kept. Both rounds also flagged that on a
phone the consent toast covers the top of a group. The screen now scrolls an extra 10 rem when a toast shows, but the
toast still lies over whatever is under it.
