# The promo video

`node scripts/promo/record.mjs` records TeaIDE's promo on a copy of sqlgg and writes:

- `dist/promo/teaide-promo.mp4`: the full cut (about 3 min). It holds the demo, the live demo, a run of shorter feature beats, four explainer cards and the outro.
- `dist/promo/teaide-promo-30s.mp4`: the teaser (about 35 s), with the Slack and TodoMVC beats.
- `dist/promo/teaide-explainer.mp4`: the explainer cards and the outro alone (about 20 s).

All three are 1920×1080 H.264 at 30 fps, with no sound. `dist/` is not in git.

## What it needs

- A built tree (`dune build`). Pass `--build <dir>` to use another `_build/default`.
- A sqlgg checkout with its CLI built at `_build/default/src/cli.exe`. The default is `/Users/gleb/Work/sqlgg`; pass `--sqlgg <dir>` for another. The script only reads it: it clones the current branch into a temporary folder and copies the CLI.
- Chrome and `playwright-core` (installed under `test/e2e/node_modules` by `npm ci` there), and `ffmpeg`.

## What it does

1. It starts the core with no folder, with `TEAIDE_HOME` and `TEAIDE_CONFIG` in a temporary folder. The model is the replay provider, so no tokens are spent. The replay script is written next to the copy, from `QueryLab.elm`, `RegressionBoard.elm`, `TodoMVC.elm` and the turns in `record.mjs`. The terminal runs a plain bash with a neutral prompt, so no host name shows.
   - Slack is the person's own workspace: the slack entry's demo slot runs `teaide-mcp slack --live`, which reads the bot token from the Keychain itself. Only `SlackApp` of `demo/widgets` is copied into the recorder's own `TEAIDE_CONFIG/widgets`, so a single widget calls the Slack Web API.
   - The recording posts one real message, "Hello from TeaIDE 👋" in #teadide, as its last step. It waits a minute before opening a channel and before posting, for Slack's rate limits on conversation history; the cut skips those waits. `--dry` types the message but does not send it, and the cuts end the beat there.
2. Playwright drives the shell at 1600×900 CSS pixels and a 1.8 device scale. A CDP screencast records it in three reels:
   - **The demo:** open sqlgg from the start screen and trust it; make Query Lab and run it on live data; make and show the Regression Board; arrange a review layout by words; an agent adds a COALESCE regression test, which is reviewed, accepted and brought into the branch.
   - **The features:** summon panels by name; switch to Live tiles by words, then to the Tiling WM; stage and commit your own edit; the branch picker; a goal that stops at its budget and goes on after a raise. The summons and the branch picker are recorded but left out of the cut: the live demo summons Widgets itself.
   - **The live demo:** a TodoMVC widget from one sentence, tried beside its Keep card (two todos added, one checked off, the Active filter), then kept; then Widgets → SlackApp in the Screens layout, #teaide, and the post (with its consent card, when one is asked).

   The full cut runs the demo, then the live demo, then the features. Query Lab and the ⌘2 review are already in the demo, so the live demo does not repeat them.
3. `assemble.mjs` renders the intro, the window frame, the captions, the explainer cards and the outro as HTML pages in the same browser, and ffmpeg joins them.

## Re-cutting and extending

To re-cut without recording again, keep the work folder and assemble from it:

```sh
node scripts/promo/record.mjs --keep /tmp/promo-work
node scripts/promo/record.mjs --assemble /tmp/promo-work
```

`--extend <work folder>` re-records only the features reel on an existing recording, and `--live <work folder>` only the live demo reel; both then assemble. They leave the other reels' footage as it was.
