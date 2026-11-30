# The promo video

`node scripts/promo/record.mjs` records TeaIDE's promo on a copy of sqlgg and writes:

- `dist/promo/teaide-promo.mp4`: the full cut (about 2.4 min). It holds the demo, a run of shorter feature beats, four explainer cards and the outro.
- `dist/promo/teaide-promo-30s.mp4`: the teaser (about 30 s).
- `dist/promo/teaide-explainer.mp4`: the explainer cards and the outro alone (about 20 s).

All three are 1920×1080 H.264 at 30 fps, with no sound. `dist/` is not in git.

## What it needs

- A built tree (`dune build`). Pass `--build <dir>` to use another `_build/default`.
- A sqlgg checkout with its CLI built at `_build/default/src/cli.exe`. The default is `/Users/gleb/Work/sqlgg`; pass `--sqlgg <dir>` for another. The script only reads it: it clones the current branch into a temporary folder and copies the CLI.
- Chrome and `playwright-core` (installed under `test/e2e/node_modules` by `npm ci` there), and `ffmpeg`.

## What it does

1. It starts the core with no folder, with `TEAIDE_HOME` and `TEAIDE_CONFIG` in a temporary folder. The model is the replay provider, so no tokens are spent. The replay script is written next to the copy, from `QueryLab.elm`, `RegressionBoard.elm` and the turns in `record.mjs`. The terminal runs a plain bash with a neutral prompt, so no host name shows.
2. Playwright drives the shell at 1600×900 CSS pixels and a 1.8 device scale. A CDP screencast records it in two reels:
   - **The demo:** open sqlgg from the start screen and trust it; make Query Lab and run it on live data; make and show the Regression Board; arrange a review layout by words; an agent adds a COALESCE regression test, which is reviewed, accepted and brought into the branch.
   - **The features:** summon panels by name; switch to Live tiles by words, then to the Tiling WM; stage and commit your own edit; the branch picker; a goal that stops at its budget and goes on after a raise.
3. `assemble.mjs` renders the intro, the window frame, the captions, the explainer cards and the outro as HTML pages in the same browser, and ffmpeg joins them.

## Re-cutting and extending

To re-cut without recording again, keep the work folder and assemble from it:

```sh
node scripts/promo/record.mjs --keep /tmp/promo-work
node scripts/promo/record.mjs --assemble /tmp/promo-work
```

`--extend <work folder>` re-records only the second reel on an existing recording, then assembles. It leaves the demo's footage as it was.
