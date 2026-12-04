# Design pass, 2026-12-04: the Stage, the stream and the Room against the mockups

The maintainer found the live session screens dull beside `docs/design/mockups/`. This pass changes only the look (the
shell's CSS, the view code of `IdeAgents` and `IdeRoom`, two lines of `Main.elm` and `Widget.elm`). The mockups are
unchanged. The demo world is the replayed taxonomy goal: a Stage with Sentry's question and Slack's consent waiting,
and a Room with gleb and Mira present and the posts route change staged.

`before-*.png` were taken before the pass and `after-*.png` after it, at 1440×900 and 390×844 (the workbench
arrangement at 390). `*-full.png` is the whole Stage page, which shows the stream.

## What changed, measured

| | before | after |
|---|---|---|
| Agent faces (g100) | pale tag 20s: `#bae6ff #9ef0f0 #d0e2ff #e8daff` | cool: cyan 30, teal 40, blue 50, purple 40, `#82cfff #08bdba #4589ff #be95ff` (g10: 60–70s) |
| Face rings | none; an outline on the lit face | a 2 px cut, then a 1 px `$border-subtle-01` ring; the lit face has a 4 px ring in its colour |
| Stage title | 28/36, weight 400 (20/28 at 390) | 42/50, weight 300 (28/36 light at 390) |
| The moment (spotlight) at 1440×900 | top at y 1020, below the fold under the turns | top at y 317, under the faces; first button at y 505 |
| Its answers | two tertiary buttons, 32 px | primary then tertiary, 48 px (full width under 30 rem) |
| The person's words in a turn | 14/20, weight 400 | 20/28, weight 300 |
| A turn's agents | a grey label over the list | a 40 px head in the text colour over a hairline |
| Agent row badges | 16 px, covering the initials | 12 px, clear of them |
| Room status under the title | none | status tag · branch · `42.2k of 400k tokens` |
| Room bar at 1440 | 48 px faces, names under, wrapping to two lines | one line of cells: 40 px face, name over what it does, hairlines between |
| The holder of the wheel | not marked | ringed in their colour |
| Evidence rows | 12 px padding (73 px rows) | 8 px (65 px rows) |
| Evidence actions | two ghost buttons, link-blue, then a full-width primary, all 32 px | Export a quiet line; Open the record (secondary) and Approve and sign (primary) touching, 48 px, inside the card at every width |
| Evidence head glyph | none drawn (`task` was not in `x-icon`'s list) | Carbon's `security` shield |
| Ghost actions on the canvas | link-blue | `$text-primary` |
| Patch line numbers at 320 / 390 | wrapping digit by digit (cells 84 px tall) | whole, `code-01` |
| Wrapped code lines | continued under the `+`/`−` sign | continued past it |
| Header at 390 | 413 px wide, 4 items past the window | 390 px, none past |

The geometry probe finds no broken word, cut line or sideways scroll in either screen at 320, 390, 768, 1024 or
1440. Its one standing finding on the Stage (Stop goal's icon button hangs 8 px past its row on purpose) is
unchanged. Its edge findings on the Stage at 768 and 1024 (the picked agent's band and the thread's thought lines)
were there before this pass too, and `agent-first.mjs` fails on them at 1024 with and without it.

## The critic

Two rounds, each with a fresh critic that got only the pairs (mockup and live, in both orders), a pixel diff and a
binary checklist where "no defect" was allowed. The version kept is the last, after round 2's fixes.

Round 1 confirmed these defects, all fixed: the Export evidence line floated over the patch at 390 (it was
transparent inside the pinned action bar); the stacked answers had unequal widths at 390; wrapped code lines started
under the sign; the cyan and blue agents were too close (blue went from 40 to 50).

Round 2 confirmed these, all fixed: badges still covered agents' initials (the first fix had missed the row face's
badge); Approve and sign ran 12 px past the card at 390 (Carbon's button keeps 64 px for an icon); cyan and blue were
still close (cyan went from 40 to 30).

The pixel diff share against the mockups barely moved (stage 1440: 13.7% before, 14.5% after; room 1440: 17.4%,
18.6%). It is dominated by the differing demo data and the Room's layout, so it is not a fidelity score.

The critics also raised these, which were not changed:
- The header's presence avatars (purple G, teal M) do not use the people's warm colours. `x-people` takes its
  colours from collaboration presence, outside this pass.
- "Hand over to Mira" reads as text. It is a ghost action, as in the mockup.
- At 390 the Room's faces have no names under them. Under 36 rem the names wait in the faces' titles (DESIGN.md §13).
- The patch box has empty space under a short change. The change's column runs to the composer on purpose.
- The picked agent's band hangs 16 px past the column, past the list's hairlines. That is the house inset rule for
  rows (DESIGN.md §4).
- At 390 the pinned decision pair, with Export over it, covers the patch's last lines until the card scrolls in. The
  pair stays pinned to the foot on purpose.
- Evidence rows differ in height with their content, and the patch box ends lower than the card at 1440.

## What still differs from the mockups, and why

- **The Room is a centred 72 rem column**, not edge-to-edge panes with the title in the bar. Its grid and the
  evidence card's pinning were decided before (DESIGN.md §13). Making it a full-bleed workspace is a layout change.
- **The Stage has no seat arc, side change card or "To" chip in the composer.** Each one is a new widget, not a look
  change.
- **The stream has no avatar column for turns** and no "Turn so far" meter. The turn's agents keep the house
  inset rule: rows hang one inset past the column with their faces on its edge, so they are not boxed on `$layer-01`
  (a box breaks the edge invariant that `agent-first.mjs` checks).
- **The Stage title is `heading-06` (42/50), not the mockup's 54/64.** A goal's title is a sentence, not two words;
  at 54 px it took three lines in a 45 rem column.
- **Agents are cool only.** The mockup's pink Posts route 503 stays blue (decisions.md: agents cool, people warm).
