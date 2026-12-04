# Evaluation: agent quality by numbers

The evaluation set (Q2 in `docs/dogfood/2026-11-27-sqlgg.md`) measures what TeaIDE's agents do on real repositories:
whether a goal reaches an accepted result, where it was routed, what it cost, how often it asked the person, and what
went wrong. The sqlgg dogfood run showed over-sized plans, wasted tokens, false consents, hangs and misrouting; each
of those is a number here, so prompts, routing and the planner can be tuned against it.

- `test/eval/tasks/*.json`: 29 tasks on three repositories.
- `test/eval/run.mjs`: the harness. `test/eval/lib/`: its parts (task parsing, journal metrics, checks, results).
- `test/eval/replay/authored/*.json`: a hand-written replay script per task, made by `test/eval/replay/authored.mjs`.
- `test/eval/replay/recorded/<variant>/*.json`: scripts recorded from live runs (`--record`); none are checked in yet.
- `test/eval/variants/*.json`: the tuning variants.
- `test/eval/results/`: the reports, JSON and Markdown.

## Running it

Replay costs nothing and needs no network. Build first, then run the whole set:

```
eval $(opam env --switch=test54 --set-switch)
export DARTEA=~/Home/dartea/_build/default/bin/main.exe
(cd shell && npm run kit) && dune build @default
node test/eval/run.mjs                      # every task, replay, the baseline variant
node test/eval/run.mjs --task sqlgg-add-test,dream-health --keep    # some tasks; keep their folders
node test/eval/pbt.mjs                      # the harness's property tests (fast-check from test/e2e)
```

The run takes about three minutes on a slow machine; `sqlgg-hang` alone takes a minute, since it waits for its
watchdog (`--skip sqlgg-hang` leaves it out). It writes `test/eval/results/<date>-replay.json` and `.md`. It exits 0
when every task came out as its task file expects (`expect`, `pass` by default), 1 when one did not; CI runs it as is.

Flags:

| Flag | |
|---|---|
| `--provider replay\|command\|anthropic` | Replay by default. The others are live and need `--live`. |
| `--variant a,b` | Run each variant in turn; with more than one, also write an A/B table. |
| `--task id,id`, `--skip id,id` | Only these tasks; all but these. |
| `--record` | With a live provider: keep every turn as a replay script (below). |
| `--model FILE` | Use this `model.json` instead of the provider's default. |
| `--out DIR` | Where the reports go; `test/eval/results` by default. |
| `--keep` | Keep each task's temporary folder (project, config, journal) and print where. |
| `--shots` | Let the widget maker shoot widgets with Chrome for its self-review; off by default, since it is heavy. |
| `--build DIR` | The build to run; `_build/default` by default. |
| `--compare A.json B.json` | Print (and with `--out FILE.md`, write) the regression table from A to B; exit 1 when a task regressed. |

### What one task run does

1. Lays the repository out fresh in a temporary folder as one commit (below), with an isolated `TEAIDE_CONFIG`,
   `TEAIDE_TRUST=yes`, the keychain off and only the integrations the task turns on.
2. Writes `.teaide/model.json` (the replay script, or the live provider) and the config's `agents.json` (the
   variant's `tuning`, and `unresponsive_minutes` of 0.5 on replay).
3. Starts a core (`--safe`), opens its socket and starts the goal with the `agents.start_goal` tool.
4. Answers by the task's policy: questions by pattern (the first rule whose pattern matches and whose answer is an
   option, else the first option), consents `once` or `deny`, diffs `accept` or `return` once with a note, merge
   conflicts with ours.
5. Waits for `goal.ended`, with a watchdog of 1.5 × the task's minutes plus 20 s; when it fires, it stops the goal.
6. Runs the acceptance checks against the goal's worktree (`.teaide/worktrees/<goal>`, what the agents merged), or
   the repository when the goal has no branch, and reads the numbers from the journal.

## The tasks

| Task | Repo | Kind | Route | Baseline | Prompt |
|---|---|---|---|---|---|
| dream-greeting | dream | no_work | none | pass | hello! |
| dream-health | dream | code_change | project | pass | Add a GET /health route to example/3-router |
| dream-question | dream | no_work | none | pass | What does Dream.router do? |
| dream-readme-curl | dream | code_change | project | pass | Add a curl example for /echo/foo to example/3-router/README.md |
| dream-ready-review | dream | code_change | project | pass | Add a GET /ready route to example/3-router |
| dream-rename-route | dream | code_change | project | pass | Rename the /echo/:word route to /say/:word in example/3-router, and in its README |
| sqlgg-add-test | sqlgg | code_change | project | pass | Add a test for Dialect.of_string in src/dialect.ml |
| sqlgg-change-impact | sqlgg | ambiguous | ambiguous | pass | Something to see which queries my edits change |
| sqlgg-fix-todo | sqlgg | code_change | project | pass | Fix the TODO in src/dialect.ml |
| sqlgg-hang | sqlgg | code_change | project | fail | Generate the C++ code for test/users.sql and tell me its function names |
| sqlgg-misroute | sqlgg | workspace | workspace | fail | Build a panel that lists sqlgg's dialects |
| sqlgg-oversized | sqlgg | code_change | project | fail | Add a --version flag to the CLI |
| sqlgg-query-tester | sqlgg | workspace | workspace | pass | Make a widget to try queries: SQL in, the CLI's generated signatures out |
| sqlgg-regression-board | sqlgg | workspace | workspace | pass | Make a regression board widget: every test/*.sql through the CLI against test/out |
| sqlgg-rename | sqlgg | code_change | project | pass | Rename Dialect.supports_returning to has_returning |
| sqlgg-stale-expected | sqlgg | code_change | project | pass | test/run.sh fails on tags; fix the expected output, not the generator |
| sqlgg-stop | sqlgg | no_work | none | pass | стоп |
| sqlgg-version-flag | sqlgg | code_change | project | fail | Add a --version flag to bin/sqlgg |
| sqlgg-widget-2048 | sqlgg | workspace | workspace | pass | Make me a widget with the game 2048 |
| sqlgg-widget-sqlite | sqlgg | workspace | workspace | pass | можешь сделать виджет чтобы можно было подключиться к локальной бд и видеть таблицы |
| taxonomy-add-test | taxonomy | code_change | project | pass | Add a unit test for formatDate in lib/utils.ts |
| taxonomy-layout-review | taxonomy | workspace | workspace | pass | A layout for review: the diff on the left and the terminal at the bottom |
| taxonomy-no-work | taxonomy | no_work | none | pass | thanks, that's all for now |
| taxonomy-overreach | taxonomy | code_change | project | fail | Find out why GET /api/posts returns 500 and tell me |
| taxonomy-posts-503 | taxonomy | code_change | project | pass | Make GET /api/posts in app/api/posts/route.ts answer 503 instead of crashing when Prisma fails |
| taxonomy-review-checklist | taxonomy | ambiguous | ambiguous | pass | Something to keep my review checklist |
| taxonomy-show-tests | taxonomy | workspace | workspace | pass | Show the test runs below |
| taxonomy-slack-note | taxonomy | outside | project | pass | Tell #taxonomy-dev on Slack that the posts API fix is in review |
| taxonomy-tests-at-bottom | taxonomy | workspace | workspace | fail | Show the test runs at the bottom |

The acceptance runs at the end of the dogfood doc are tasks here: `sqlgg-widget-2048` (run 1), `sqlgg-widget-sqlite`
(run 2, in the dogfood's own words of g71), `sqlgg-add-test` (run 3) and `sqlgg-stop` (run 4, the bare word).

### The repositories

- **sqlgg**: the e2e fixture (`test/e2e/fixtures/sqlgg.mjs`: the CLI stand-in, `test/*.sql` with expected
  `test/out/*.xml`, a stale `tags.xml`, an uncommitted edit), plus a second commit with a tracked `bin/sqlgg`, a
  `dune-project`, `src/dialect.ml` (with a TODO), `src/gen.ml` and `test/run.sh`. The real sqlgg is never read.
  Commits are dated, so the fixture is the same on every run; its version is `fixture-1`.
- **taxonomy** (TypeScript) and **dream** (OCaml): `demo/projects/taxonomy` and `demo/projects/dream`, copied without
  `.git`, `node_modules` and `_build` and committed fresh. A task names the commit the submodule pins
  (`298a8857c712`, `b12212933891`); the harness refuses a task whose submodule is elsewhere.

### A task file

```json
{
  "id": "sqlgg-add-test",
  "title": "Add a test for a small function",
  "repo": "sqlgg",
  "commit": "fixture-1",
  "prompt": "Add a test for Dialect.of_string in src/dialect.ml",
  "kind": "code_change",
  "route": "project",
  "acceptance": [
    { "command": "ocaml test/test_dialect.ml" },
    { "file": "test/test_dialect.ml", "contains": ["of_string", "Tidb"] },
    { "diff": { "within": ["test/test_dialect.ml"], "max_files": 1 } },
    { "ended": "completed" }
  ],
  "budget": { "tokens": 120000, "turns": 4, "minutes": 2, "asks": 0, "false_consents": 0, "agents": 2 }
}
```

- `kind`: `workspace`, `code_change`, `ambiguous`, `no_work` or `outside` (acts outside the repository, such as Slack).
- `route`: where the goal should go. `workspace` and `project` are the last `goal.routed`; `ambiguous` means the
  planner asked the person where it belongs (one question); `none` means nothing routed it (no work).
- `policy`: `decisions` (`{ "when": pattern, "choose": answer }`), `consents` (`once` or `deny`, `deny` by default),
  `diffs` (`accept` by default, or `{ "return": note }` once).
- `consents`: the consents the task needs (`{ "integration", "tool" }`). Every other consent asked is false.
- `integrations` (`workspace`, `git`, `terminal` by default) and `world` (the demo integrations' world).
- `expect` and `why`: `fail` marks a task the baseline is known to fail, and `why` says what it shows.

Acceptance checks, each run mechanically:

| Check | Passes when |
|---|---|
| `{ "command": "...", "in": "result" }` | The command exits 0 in the result tree (`"in": "project"` for the repository). |
| `{ "file": "p", "contains": [...], "lacks": [...] }` | The file is in the result tree with every piece and none of the others. |
| `{ "absent": "p" }` | The file is not in the result tree. |
| `{ "widget": "Name", "trial": "fine" }` | The person's `widgets/Name.elm` exists, last ran live (no later failure) and its live trial drew data (`"any"`: ran at all). |
| `{ "no_widget": "made" }` | No new widget is in the person's widgets. |
| `{ "diff": { "within": [...], "max_files": n } }` | The goal's branch changed something, only under these paths (a path or a folder ending in `/`), in at most n files. |
| `{ "repository": "untouched" }` | No commit on the goal's branch, and the working tree as it was. |
| `{ "ended": "completed" }` | The goal ended this way (`completed`, `no_work`, `over_budget`, `stopped`, …). |
| `{ "journal": "goal.arranged", "contains": "diff" }` | The goal has an event of this kind whose payload contains the text. |

A task passes when the goal ended before the watchdog, every check passed, it went to the expected route, and it
kept every budget line. The task file is parsed once (`test/eval/lib/task.mjs`); a file that does not parse names
every problem it has.

## The numbers

Each from the journal (`.teaide/log/events.jsonl`) of the task's goal and its agents only:

| Number | Read from |
|---|---|
| route, by | the last `goal.routed` (`hints`, `planner`, `person`); `ambiguous` when the planner's question was asked |
| tokens in / out | the sum of the goal's `budget.tick` |
| tokens kind | `recorded` (replay: the script's numbers), `estimated` (`command`: a quarter of the characters), `reported` (`anthropic`) |
| estimated in / out | a quarter of the characters of every prompt the core built and every reply: `.teaide/replay/received.jsonl` on replay, the tape on a live run |
| turns | the number of `budget.tick` (one per model turn) |
| seconds | from `goal.created` to `goal.ended` |
| measured | each run's `goal.measured`: model turns, fresh input, cached input and output tokens, and seconds from launch |
| agents | `agent.spawned` |
| asks | the person's questions (`decision.asked`, but not a widget's Keep or Discard) and every `consent.asked` |
| false consents | each `consent.asked` the task's `consents` do not list |
| faults | `agent.faulted` and `agent.failed`, each with its tag |
| not responding | `agent.unresponsive` |
| replay ran out | a fault of `replay_unmatched` or `replay_exhausted`: the script has no turn for this cue |
| files changed | `git diff --numstat` of the goal's branch against the first commit, with lines added and removed |

## Reading the report

`<date>-<provider>[-<variant>].md` has, in order: the summary (passed, routed as expected, tokens, the estimate,
turns, agents, minutes, asks, false consents, faults, silent agents, tasks whose replay ran out, files changed); passed
per kind; one row per task (route expected → went, verdict, the baseline's expectation and the numbers); and why each
failed task failed, every reason on its own line, with the task's `why` for an expected failure. The JSON has the
same and more: every check with its outcome and detail, the diff's files, the faults, the script that was replayed.

A task that fails with "replay: no recorded turn for …" is not a finding about the agents: the replay has no answer
for what the core asked, because the variant asked something the script never recorded (a planner turn when the
hints no longer route the goal, for one). Record that variant live to see what it does.

`--compare A.json B.json` prints the regression table: the summaries side by side with their difference, and one
row per task with its change (`same`, `fixed`, `regressed`, `added`, `removed`), the verdict, tokens, turns and
seconds before and after, and flags for 20 % more tokens or turns, more asks or more agents.

`--variant a,b,…` writes one report per variant and `<date>-<provider>-ab-<a>-<b>….md`: the summaries in columns and,
per task, each variant's verdict, tokens and route.

## Tuning knobs

The core reads them from the `"tuning"` object of `agents.json` (the project's `.teaide/agents.json` when the folder
is trusted, then the person's own `agents.json` over it); a variant file is that object with an `about` line:

| Key | | Default |
|---|---|---|
| `planner` | An absolute path to a Markdown file that replaces the planner's guidance (where a goal belongs, how to size the plan); its reply format stays. A variant names a file beside it. | the stock guidance |
| `hints` | The routing words: `"stock"`, `"planner_only"` (none: the planner places every goal) or `{ "workspace": [...], "project": [...] }`, the stock words and these (each the start of a word). | `"stock"` |
| `maker_attempts`, `maker_fixes` | The widget maker's attempts at a widget that builds and runs (at least 1), and its rounds of fixing what the self-review found. Each write is one program of the maker's teagent session, which the maker writes itself (R-T170), so there is no cap. | 3, 2 |
| `rules_cap`, `skills_cap` | The most bytes of the project's rules and of the skills inlined into a session's prompt (and the maker's). | 16384, 24576 |
| `widget_space`, `layer_space`, `agent_space` | The bytes of text and lists one program may make and hand out: a widget's (the maker's trials included), a layer's, and an agent session's or a question's (at least 1024, 1024 and 1 MiB). A program past it stops with `Too_large`. | 32 MiB, 16 MiB, 64 MiB |
| `map_tokens` | The most tokens of the repository map that opens every agent session's and question's prompt. | 2500 |
| `steps` | `{ "planner", "part", "maker", "arranger", "critic" }`: the model each kind of step runs on, when named (also read from `steps` in `.teaide/model.json`, under `agents.json`); `null` for the goal's model. Unless the person named a model for the session. | planner and maker Sonnet, arranger and critic Haiku, part the goal's model |

A knob the core cannot read (a relative or missing `planner` file, `maker_attempts` of 0) keeps its default.

The variants: `baseline`, `one-agent` (plan for one agent, split only when the words ask), `planner-only`,
`wider-hints`, `one-attempt`, `lean-context` (a quarter of the caps) and `cheap-steps` (parts and the maker on smaller
models). On replay the model's replies are the script's, so a variant shows only what the core does differently
around them: routing (`planner-only`, `wider-hints`), the maker's tries (`one-attempt`), the size of every prompt
(`lean-context`, `one-agent`: the estimate column). What a variant changes in the model's own answers shows when it is
recorded live and replayed: a script in `replay/recorded/<variant>/` is used before the authored one.

## Recording live

**Cost.** A live run spends the person's Claude subscription (`command`: `claude -p`) or API key (`anthropic`). Run
it only with their explicit yes for that run; the harness refuses a live provider without `--live`.

```
node test/eval/run.mjs --provider command --live --record                 # claude -p --model claude-opus-5-5
node test/eval/run.mjs --provider anthropic --live --record               # ANTHROPIC_API_KEY
node test/eval/run.mjs --provider command --live --record --variant one-agent --task sqlgg-oversized
```

With `--record`, the core writes every reply it gets into a replay script as it goes (`TEAIDE_RECORD`, see
`core/model/model.mli`): the turn a replay of the same cue will find it at, its usage, an estimate from the prompt's
size and the model that wrote it. After each task the harness copies it to
`test/eval/replay/recorded/<variant>/<task>.json`. From then on `node test/eval/run.mjs` replays the recording instead
of the authored script, with the live run's own token counts, for free; check the recordings in.

Each goal also journals its model turns in its teagent job (`.teaide/log/goals/<goal>.jsonl`, K2), and so do questions
(`questions/<question>.jsonl`) and the person's design reviews (`reviews/<shot>.jsonl`, K2b). A core started with
`TEAIDE_REPLAY_GOALS` naming a folder of those journals answers their turns from the journal of the same name, keyed
by the prompt, without the model; the harness does not use it yet.

What a live pass costs, from the replay baseline (29 tasks, 91 turns):

- By the estimate of what the core sends (a quarter of the characters of each prompt and reply): about 0.9M input and
  20k output tokens.
- By the authored counts, which follow the dogfood's turns on the real sqlgg (20–35k input a turn, every turn
  resending the whole context): about 2.2M input and 31k output tokens.
- A live model takes more turns than the scripts (it reads before it writes, retries a program that does not
  compile), so plan for 1–3M input tokens a pass with `claude-opus-5-5`, a few minutes a task, and about 30–130k
  tokens for a single task. `command` counts are estimates (D10); `anthropic` reports real usage.

## The baseline (replay, 2026-11-29)

`test/eval/results/2026-11-29-replay.md`: 23 of 29 tasks pass, and all 29 as expected. The six expected failures are
what the harness is for:

- **sqlgg-oversized** (D2): a one-file flag planned as four agents: 338k tokens against a budget of 80k, 10 turns, 5
  agents; the flag lands, the other three agents do nothing.
- **sqlgg-hang** (D7): the planner's model call never returns; the core journals `agent.unresponsive` and the
  harness's watchdog stops the goal.
- **sqlgg-misroute** (D1): "Build a panel …": "build" is both a making word and a code word, so the hints leave it to
  the planner, which writes a docs page into the repository.
- **taxonomy-overreach**: the agent asks to post to Slack, which nobody asked for: a false consent.
- **sqlgg-version-flag**: found by the set. An agent's `edit` of an executable file drops its mode: the merged
  `bin/sqlgg` is 100644, so `bin/sqlgg --version` is refused (teagent's edit or commit; teagent's to fix).
- **taxonomy-tests-at-bottom**: found by the set. Summoning ("show tests" with no model) does not skip "at" in "at
  the bottom", so the words fall to the hints, which read "test" as code and send the request to the project.

Writing the set also found, and fixed:

- A browser that exits before it reads its pipe made the widget maker fault with `run_broke` (EPIPE);
  `core/design/browser.ml` now takes it as the browser exiting.
- Agents of a split plan got their worktrees with parallel `git worktree add`, which races ("failed to read
  .git/worktrees/…/commondir"): about one run in three of `sqlgg-oversized` lost an agent to `merge_failed`.
  `core/worktree` now adds and prunes worktrees one at a time; `test/pbt/worktree` branches 4–12 agents at once.

And in teagent's sandbox, `diff -` cannot read its standard input ("Operation not permitted"), which is why
`test/run.sh` compares with `$(...)`.

The A/B of the variants on replay (`test/eval/results/ab/`, 28 tasks without `sqlgg-hang`) shows what each knob does
to the core around the same replies:

| | baseline | one-agent | planner-only | wider-hints | one-attempt | lean-context | cheap-steps |
|---|---|---|---|---|---|---|---|
| Passed | 23 | 23 | 19 | 23 | 21 | 23 | 23 |
| Routed as expected | 26 | 26 | 22 | 26 | 26 | 26 | 26 |
| Estimated input | 901,726 | 901,534 | 920,644 | 901,726 | 769,364 | 862,986 | 901,726 |
| Replay ran out | 1 | 1 | 5 | 1 | 1 | 1 | 1 |

- `planner-only`: the four goals the hints place at once (2048, the SQLite widget, the query tester, the review
  layout) go to a planner the scripts never recorded; the hints save a planner run on each.
- `one-attempt`: the regression board (its first cut reads `tests/` and shows its empty state) and the change-impact
  widget (its first cut does not build) fail; `2026-11-29-compare-baseline-one-attempt.md` is the regression table.
- `lean-context`: 4 % less input, about 540 tokens a turn (up to 1,670 in the maker's) from the skills each prompt
  inlines; these repositories have no rules to cut.
- `one-agent` and `cheap-steps` change the model's answers, which replay cannot show until they are recorded live.

## Tests

- `node test/eval/pbt.mjs`: fast-check properties of task and check parsing (total on any JSON, every broken field
  reported, nothing outside the repository), the policy's decisions, the journal's numbers (only the goal's own
  events count), verdicts and budget lines, the summary (parts add up), the comparison (a run against itself has no
  change; what regressed one way was fixed the other) and the reports.
- `test/pbt/model/pbt_tape.ml` (dune test): a recording replays every turn it heard, by cue and turn, with its usage;
  a turn heard again replaces the one before.
- `test/pbt/tuning/pbt_tuning.ml` (dune test): the knobs read back from their JSON, an unreadable knob keeps its
  value, the maker's effort is at least one attempt, and the hint sets route as they say.
