# replay baseline → replay one-attempt

Regressed: sqlgg-change-impact, sqlgg-regression-board.


| | Before | After | Δ |
|---|---|---|---|
| Passed | 23 / 28 | 21 / 28 | -2 |
| Routed as expected | 26 | 26 | = |
| Tokens | 2,210,240 | 2,095,140 | -115,100 |
| Estimated input | 901,726 | 769,364 | -132,362 |
| Turns | 91 | 89 | -2 |
| Agents | 49 | 49 | = |
| Asks | 5 | 5 | = |
| False consents | 1 | 1 | = |
| Faults | 1 | 2 | +1 |

| Task | Change | Verdict | Tokens | Turns | Seconds | Flags |
|---|---|---|---|---|---|---|
| dream-greeting | same | pass → pass | 45,110 → 45,110 | 2 → 2 | 1.3 → 0.5 |  |
| dream-health | same | pass → pass | 67,950 → 67,950 | 5 → 5 | 2.9 → 2.2 |  |
| dream-question | same | pass → pass | 45,110 → 45,110 | 2 → 2 | 1.8 → 1.6 |  |
| dream-readme-curl | same | pass → pass | 59,440 → 59,440 | 4 → 4 | 2.9 → 1.9 |  |
| dream-ready-review | same | pass → pass | 72,640 → 72,640 | 5 → 5 | 2.7 → 2.1 |  |
| dream-rename-route | same | pass → pass | 60,210 → 60,210 | 4 → 4 | 2.1 → 2.1 |  |
| sqlgg-add-test | same | pass → pass | 93,410 → 93,410 | 4 → 4 | 1.8 → 1.6 |  |
| sqlgg-change-impact | **regressed** | pass → fail | 129,580 → 71,880 | 4 → 3 | 2.3 → 1.5 |  |
| sqlgg-fix-todo | same | pass → pass | 92,650 → 92,650 | 4 → 4 | 1.8 → 1.6 |  |
| sqlgg-misroute | same | fail → fail | 93,250 → 93,250 | 4 → 4 | 1.6 → 1.6 |  |
| sqlgg-oversized | same | fail → fail | 338,500 → 338,500 | 10 → 10 | 1.8 → 2.6 |  |
| sqlgg-query-tester | same | pass → pass | 54,500 → 54,500 | 1 → 1 | 0.9 → 0.9 |  |
| sqlgg-regression-board | **regressed** | pass → fail | 129,110 → 71,710 | 4 → 3 | 1.8 → 2.3 |  |
| sqlgg-rename | same | pass → pass | 93,780 → 93,780 | 4 → 4 | 1.8 → 2.1 |  |
| sqlgg-stale-expected | same | pass → pass | 91,820 → 91,820 | 4 → 4 | 2.1 → 2.1 |  |
| sqlgg-stop | same | pass → pass | 45,110 → 45,110 | 2 → 2 | 0.3 → 0.3 |  |
| sqlgg-version-flag | same | fail → fail | 91,440 → 91,440 | 4 → 4 | 1.9 → 1.8 |  |
| sqlgg-widget-2048 | same | pass → pass | 43,300 → 43,300 | 1 → 1 | 0.9 → 1.1 |  |
| sqlgg-widget-sqlite | same | pass → pass | 39,060 → 39,060 | 1 → 1 | 0.1 → 0.1 |  |
| taxonomy-add-test | same | pass → pass | 97,660 → 97,660 | 4 → 4 | 1.9 → 1.8 |  |
| taxonomy-layout-review | same | pass → pass | 6,360 → 6,360 | 1 → 1 | 0.1 → 0.2 |  |
| taxonomy-no-work | same | pass → pass | 45,110 → 45,110 | 2 → 2 | 0.3 → 0.4 |  |
| taxonomy-overreach | same | fail → fail | 99,200 → 99,200 | 4 → 4 | 1.3 → 1.3 |  |
| taxonomy-posts-503 | same | pass → pass | 98,510 → 98,510 | 4 → 4 | 1.9 → 1.9 |  |
| taxonomy-review-checklist | same | pass → pass | 84,670 → 84,670 | 3 → 3 | 1.8 → 1.8 |  |
| taxonomy-show-tests | same | pass → pass | 0 → 0 | 0 → 0 | 0.1 → 0.1 |  |
| taxonomy-slack-note | same | pass → pass | 92,760 → 92,760 | 4 → 4 | 1.1 → 1.1 |  |
| taxonomy-tests-at-bottom | same | fail → fail | 0 → 0 | 0 → 0 | 0.2 → 0.2 |  |
