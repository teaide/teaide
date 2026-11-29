# The promo video

`node scripts/promo/record.mjs` records TeaIDE's promo on a copy of sqlgg and writes:

- `dist/promo/teaide-promo.mp4`, the full cut (about 90 s);
- `dist/promo/teaide-promo-30s.mp4`, the 30 s cut.

Both are 1920×1080 H.264 at 30 fps, with no sound. `dist/` is not in git.

## What it needs

- A built tree (`dune build`). Pass `--build <dir>` to use another `_build/default`.
- A sqlgg checkout with its CLI built at `_build/default/src/cli.exe`. The default is `/Users/gleb/Work/sqlgg`; pass `--sqlgg <dir>` for another. The script only reads it: it clones the current branch into a temporary folder and copies the CLI.
- Chrome and `playwright-core` (installed under `test/e2e/node_modules` by `npm ci` there), and `ffmpeg`.

## What it does

1. It starts the core with no folder, with `TEAIDE_HOME` and `TEAIDE_CONFIG` in a temporary folder. The model is the replay provider, so no tokens are spent. The replay script is written next to the copy, from `QueryLab.elm`, `RegressionBoard.elm` and the agent's turns in `record.mjs`.
2. Playwright drives the shell at 1600×900 CSS pixels and a 1.8 device scale. A CDP screencast records it. The story: open sqlgg from the start screen, trust it, make Query Lab and run it on live data, make and show the Regression Board, arrange a review layout by words, then an agent adds a COALESCE regression test, which is reviewed, accepted and brought into the branch.
3. `assemble.mjs` renders the intro, the window frame, the captions and the outro as HTML pages in the same browser, and ffmpeg joins them.

To re-cut without recording again, keep the work folder and assemble from it:

```sh
node scripts/promo/record.mjs --keep /tmp/promo-work
node scripts/promo/record.mjs --assemble /tmp/promo-work
```
