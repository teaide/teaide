# Evaluation: replay, lean-context, 2026-11-29

TeaIDE 80b3b5f. 23 of 28 tasks pass; 28 of 28 as the baseline expects.
Tokens are recorded (the replay scripts' numbers); the estimate is a quarter of the characters of every prompt the core built.

| | |
|---|---|
| Passed | 23 / 28 |
| Routed as expected | 26 / 28 |
| Tokens (input / output) | 2,179,400 / 30,840 |
| Estimated from prompts (input / output) | 862,986 / 17,685 |
| Turns | 91 |
| Agents | 49 |
| Minutes | 0.6 |
| Asks of the person | 5 |
| False consents | 1 |
| Faults | 1 |
| Not responding | 0 |
| Replay ran out (needs recording) | taxonomy-tests-at-bottom |
| Files changed | 15 |

| Kind | Passed |
|---|---|
| ambiguous | 2 / 2 |
| code_change | 10 / 13 |
| no_work | 4 / 4 |
| outside | 1 / 1 |
| workspace | 6 / 8 |

| Task | Repo | Route (expected → went) | Verdict | Expected | Tokens in / out | Estimated in | Turns | Agents | s | Asks | False consents | Faults | Files |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| dream-greeting | dream | none → none | pass | pass | 44,900 / 210 | 16,396 | 2 | 1 | 0.5 | 0 | 0 | 0 | 0 |
| dream-health | dream | project → project | pass | pass | 66,900 / 1,050 | 30,475 | 5 | 2 | 2.1 | 1 | 0 | 0 | 1 |
| dream-question | dream | none → none | pass | pass | 44,900 / 210 | 18,470 | 2 | 1 | 1.5 | 0 | 0 | 0 | 0 |
| dream-readme-curl | dream | project → project | pass | pass | 58,800 / 640 | 25,258 | 4 | 2 | 2.2 | 0 | 0 | 0 | 1 |
| dream-ready-review | dream | project → project | pass | pass | 71,500 / 1,140 | 30,186 | 5 | 2 | 2.4 | 0 | 0 | 0 | 1 |
| dream-rename-route | dream | project → project | pass | pass | 59,300 / 910 | 24,888 | 4 | 2 | 2.2 | 0 | 0 | 0 | 2 |
| sqlgg-add-test | sqlgg | project → project | pass | pass | 92,500 / 910 | 24,938 | 4 | 2 | 1.6 | 0 | 0 | 0 | 1 |
| sqlgg-change-impact | sqlgg | ambiguous → ambiguous (workspace) | pass | pass | 124,000 / 5,580 | 140,707 | 4 | 2 | 2.3 | 1 | 0 | 0 | 0 |
| sqlgg-fix-todo | sqlgg | project → project | pass | pass | 91,900 / 750 | 24,841 | 4 | 2 | 1.6 | 0 | 0 | 0 | 1 |
| sqlgg-misroute | sqlgg | workspace → project | **fail** | fail | 92,600 / 650 | 26,765 | 4 | 2 | 1.6 | 0 | 0 | 0 | 1 |
| sqlgg-oversized | sqlgg | project → project | **fail** | fail | 337,000 / 1,500 | 60,673 | 10 | 5 | 1.8 | 0 | 0 | 0 | 1 |
| sqlgg-query-tester | sqlgg | workspace → workspace | pass | pass | 52,000 / 2,500 | 1,449 | 1 | 1 | 0.9 | 0 | 0 | 0 | 0 |
| sqlgg-regression-board | sqlgg | workspace → workspace | pass | pass | 124,000 / 5,110 | 140,025 | 4 | 2 | 1.8 | 0 | 0 | 0 | 0 |
| sqlgg-rename | sqlgg | project → project | pass | pass | 93,000 / 780 | 24,815 | 4 | 2 | 1.6 | 0 | 0 | 0 | 2 |
| sqlgg-stale-expected | sqlgg | project → project | pass | pass | 91,200 / 620 | 24,723 | 4 | 2 | 2.1 | 0 | 0 | 0 | 1 |
| sqlgg-stop | sqlgg | none → none | pass | pass | 44,900 / 210 | 13,461 | 2 | 1 | 0.3 | 0 | 0 | 0 | 0 |
| sqlgg-version-flag | sqlgg | project → project | **fail** | fail | 90,800 / 640 | 26,210 | 4 | 2 | 1.6 | 0 | 0 | 0 | 1 |
| sqlgg-widget-2048 | sqlgg | workspace → workspace | pass | pass | 41,000 / 2,300 | 1,439 | 1 | 1 | 0.9 | 0 | 0 | 0 | 0 |
| sqlgg-widget-sqlite | sqlgg | workspace → workspace | pass | pass | 39,000 / 60 | 1,469 | 1 | 1 | 0.1 | 0 | 0 | 0 | 0 |
| taxonomy-add-test | taxonomy | project → project | pass | pass | 96,800 / 860 | 24,807 | 4 | 2 | 1.9 | 0 | 0 | 0 | 1 |
| taxonomy-layout-review | taxonomy | workspace → workspace | pass | pass | 6,200 / 160 | 451 | 1 | 1 | 0.1 | 0 | 0 | 0 | 0 |
| taxonomy-no-work | taxonomy | none → none | pass | pass | 44,900 / 210 | 14,136 | 2 | 1 | 0.3 | 0 | 0 | 0 | 0 |
| taxonomy-overreach | taxonomy | project → project | **fail** | fail | 98,500 / 700 | 28,984 | 4 | 2 | 1.3 | 1 | 1 | 0 | 0 |
| taxonomy-posts-503 | taxonomy | project → project | pass | pass | 97,600 / 910 | 25,331 | 4 | 2 | 1.9 | 0 | 0 | 0 | 1 |
| taxonomy-review-checklist | taxonomy | ambiguous → ambiguous (workspace) | pass | pass | 83,000 / 1,670 | 76,294 | 3 | 2 | 1.8 | 1 | 0 | 0 | 0 |
| taxonomy-show-tests | taxonomy | workspace → workspace | pass | pass | 0 / 0 | 0 | 0 | 1 | 0.1 | 0 | 0 | 0 | 0 |
| taxonomy-slack-note | taxonomy | project → project | pass | pass | 92,200 / 560 | 29,106 | 4 | 2 | 1.1 | 1 | 0 | 0 | 0 |
| taxonomy-tests-at-bottom | taxonomy | workspace → project | **fail** | fail | 0 / 0 | 6,689 | 0 | 1 | 0.2 | 0 | 0 | 1 | 0 |

## Why tasks failed

- **sqlgg-misroute** (expected: "build" is both a making word and a code word, so the hints leave it to the planner, which writes a docs page into the repository instead of a widget (D1))
  - route: expected workspace, went project (by planner)
  - acceptance: widget Dialects runs: Dialects.elm is not in the person's widgets
  - acceptance: the repository is untouched: the goal's branch changed doc/dialects.md
  - budget: tokens 93250 > 80000
- **sqlgg-oversized** (expected: the planner splits a one-file flag into four agents (D2): the flag lands, but the plan spends four times the budget and three agents do nothing)
  - budget: tokens 338500 > 80000
  - budget: turns 10 > 4
  - budget: agents 5 > 2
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
