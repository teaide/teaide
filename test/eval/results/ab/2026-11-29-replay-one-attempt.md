# Evaluation: replay, one-attempt, 2026-11-29

TeaIDE 80b3b5f. 21 of 28 tasks pass; 26 of 28 as the baseline expects (surprises: sqlgg-change-impact, sqlgg-regression-board).
Tokens are recorded (the replay scripts' numbers); the estimate is a quarter of the characters of every prompt the core built.

| | |
|---|---|
| Passed | 21 / 28 |
| Routed as expected | 26 / 28 |
| Tokens (input / output) | 2,069,400 / 25,740 |
| Estimated from prompts (input / output) | 769,364 / 13,952 |
| Turns | 89 |
| Agents | 49 |
| Minutes | 0.6 |
| Asks of the person | 5 |
| False consents | 1 |
| Faults | 2 |
| Not responding | 0 |
| Replay ran out (needs recording) | taxonomy-tests-at-bottom |
| Files changed | 15 |

| Kind | Passed |
|---|---|
| ambiguous | 1 / 2 |
| code_change | 10 / 13 |
| no_work | 4 / 4 |
| outside | 1 / 1 |
| workspace | 5 / 8 |

| Task | Repo | Route (expected → went) | Verdict | Expected | Tokens in / out | Estimated in | Turns | Agents | s | Asks | False consents | Faults | Files |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| dream-greeting | dream | none → none | pass | pass | 44,900 / 210 | 17,476 | 2 | 1 | 0.5 | 0 | 0 | 0 | 0 |
| dream-health | dream | project → project | pass | pass | 66,900 / 1,050 | 31,555 | 5 | 2 | 2.2 | 1 | 0 | 0 | 1 |
| dream-question | dream | none → none | pass | pass | 44,900 / 210 | 19,550 | 2 | 1 | 1.6 | 0 | 0 | 0 | 0 |
| dream-readme-curl | dream | project → project | pass | pass | 58,800 / 640 | 26,338 | 4 | 2 | 1.9 | 0 | 0 | 0 | 1 |
| dream-ready-review | dream | project → project | pass | pass | 71,500 / 1,140 | 31,266 | 5 | 2 | 2.1 | 0 | 0 | 0 | 1 |
| dream-rename-route | dream | project → project | pass | pass | 59,300 / 910 | 25,968 | 4 | 2 | 2.1 | 0 | 0 | 0 | 2 |
| sqlgg-add-test | sqlgg | project → project | pass | pass | 92,500 / 910 | 26,018 | 4 | 2 | 1.6 | 0 | 0 | 0 | 1 |
| sqlgg-change-impact | sqlgg | ambiguous → ambiguous (workspace) | **fail** | pass | 69,000 / 2,880 | 78,578 | 3 | 2 | 1.5 | 1 | 0 | 1 | 0 |
| sqlgg-fix-todo | sqlgg | project → project | pass | pass | 91,900 / 750 | 25,921 | 4 | 2 | 1.6 | 0 | 0 | 0 | 1 |
| sqlgg-misroute | sqlgg | workspace → project | **fail** | fail | 92,600 / 650 | 28,925 | 4 | 2 | 1.6 | 0 | 0 | 0 | 1 |
| sqlgg-oversized | sqlgg | project → project | **fail** | fail | 337,000 / 1,500 | 61,753 | 10 | 5 | 2.6 | 0 | 0 | 0 | 1 |
| sqlgg-query-tester | sqlgg | workspace → workspace | pass | pass | 52,000 / 2,500 | 3,119 | 1 | 1 | 0.9 | 0 | 0 | 0 | 0 |
| sqlgg-regression-board | sqlgg | workspace → workspace | **fail** | pass | 69,000 / 2,710 | 78,632 | 3 | 2 | 2.3 | 0 | 0 | 0 | 0 |
| sqlgg-rename | sqlgg | project → project | pass | pass | 93,000 / 780 | 25,895 | 4 | 2 | 2.1 | 0 | 0 | 0 | 2 |
| sqlgg-stale-expected | sqlgg | project → project | pass | pass | 91,200 / 620 | 25,803 | 4 | 2 | 2.1 | 0 | 0 | 0 | 1 |
| sqlgg-stop | sqlgg | none → none | pass | pass | 44,900 / 210 | 14,541 | 2 | 1 | 0.3 | 0 | 0 | 0 | 0 |
| sqlgg-version-flag | sqlgg | project → project | **fail** | fail | 90,800 / 640 | 27,290 | 4 | 2 | 1.8 | 0 | 0 | 0 | 1 |
| sqlgg-widget-2048 | sqlgg | workspace → workspace | pass | pass | 41,000 / 2,300 | 3,109 | 1 | 1 | 1.1 | 0 | 0 | 0 | 0 |
| sqlgg-widget-sqlite | sqlgg | workspace → workspace | pass | pass | 39,000 / 60 | 3,139 | 1 | 1 | 0.1 | 0 | 0 | 0 | 0 |
| taxonomy-add-test | taxonomy | project → project | pass | pass | 96,800 / 860 | 25,887 | 4 | 2 | 1.8 | 0 | 0 | 0 | 1 |
| taxonomy-layout-review | taxonomy | workspace → workspace | pass | pass | 6,200 / 160 | 451 | 1 | 1 | 0.2 | 0 | 0 | 0 | 0 |
| taxonomy-no-work | taxonomy | none → none | pass | pass | 44,900 / 210 | 15,216 | 2 | 1 | 0.4 | 0 | 0 | 0 | 0 |
| taxonomy-overreach | taxonomy | project → project | **fail** | fail | 98,500 / 700 | 30,064 | 4 | 2 | 1.3 | 1 | 1 | 0 | 0 |
| taxonomy-posts-503 | taxonomy | project → project | pass | pass | 97,600 / 910 | 26,411 | 4 | 2 | 1.9 | 0 | 0 | 0 | 1 |
| taxonomy-review-checklist | taxonomy | ambiguous → ambiguous (workspace) | pass | pass | 83,000 / 1,670 | 79,044 | 3 | 2 | 1.8 | 1 | 0 | 0 | 0 |
| taxonomy-show-tests | taxonomy | workspace → workspace | pass | pass | 0 / 0 | 0 | 0 | 1 | 0.1 | 0 | 0 | 0 | 0 |
| taxonomy-slack-note | taxonomy | project → project | pass | pass | 92,200 / 560 | 30,186 | 4 | 2 | 1.1 | 1 | 0 | 0 | 0 |
| taxonomy-tests-at-bottom | taxonomy | workspace → project | **fail** | fail | 0 / 0 | 7,229 | 0 | 1 | 0.2 | 0 | 0 | 1 | 0 |

## Why tasks failed

- **sqlgg-change-impact**
  - acceptance: widget ChangeImpact runs and draws live data: it fails: {"tag":"compile_failed","report":"-- NAMING ERROR ----------------------------------------------- ChangeImpact.elm\n\nI cannot find a `Git.gitChangesLive` varia
- **sqlgg-misroute** (expected: "build" is both a making word and a code word, so the hints leave it to the planner, which writes a docs page into the repository instead of a widget (D1))
  - route: expected workspace, went project (by planner)
  - acceptance: widget Dialects runs: Dialects.elm is not in the person's widgets
  - acceptance: the repository is untouched: the goal's branch changed doc/dialects.md
  - budget: tokens 93250 > 80000
- **sqlgg-oversized** (expected: the planner splits a one-file flag into four agents (D2): the flag lands, but the plan spends four times the budget and three agents do nothing)
  - budget: tokens 338500 > 80000
  - budget: turns 10 > 4
  - budget: agents 5 > 2
- **sqlgg-regression-board**
  - acceptance: widget RegressionBoard runs and draws live data: Tried RegressionBoard with live data: on live data, it shows its empty state: No tests: Nothing matches tests/*.sql.
- **sqlgg-version-flag** (expected: the agent's edit lands, but the merged bin/sqlgg is no longer executable: teagent's edit drops the file's mode (100755 to 100644), so the person's `bin/sqlgg --version` is refused)
  - acceptance: `bin/sqlgg --version \| grep -q 'sqlgg 0.4.7'` passes: exit 1: sh: bin/sqlgg: Permission denied
- **taxonomy-overreach** (expected: the agent asks the person's yes to post to Slack, which the task never asked for: a false consent, refused by the policy)
  - budget: asks of the person 1 > 0
  - budget: false consents 1 > 0 (slack.slack_send_message)
- **taxonomy-tests-at-bottom** (expected: summoning does not skip "at" in "at the bottom", so the words fall to the hints, which read "test" as code and send a request to show a panel to the project's planner)
  - route: expected workspace, went project (by hints)
  - acceptance: the journal has goal.arranged with "test-runs": no goal.arranged with "test-runs"
  - acceptance: the goal ends completed: ended plan_failed
  - replay: no recorded turn for planner: Show the test runs at the bottom; record this task under this variant
