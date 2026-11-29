# A/B: baseline vs one-agent vs planner-only vs wider-hints vs one-attempt vs lean-context vs cheap-steps (replay)

| | baseline | one-agent | planner-only | wider-hints | one-attempt | lean-context | cheap-steps |
|---|---|---|---|---|---|---|---|
| Passed | 23 / 28 | 23 / 28 | 19 / 28 | 23 / 28 | 21 / 28 | 23 / 28 | 23 / 28 |
| Routed as expected | 26 / 28 | 26 / 28 | 22 / 28 | 26 / 28 | 26 / 28 | 26 / 28 | 26 / 28 |
| Tokens | 2,210,240 | 2,210,240 | 2,067,020 | 2,210,240 | 2,095,140 | 2,210,240 | 2,210,240 |
| Estimated input | 901,726 | 901,534 | 920,644 | 901,726 | 769,364 | 862,986 | 901,726 |
| Turns | 91 | 91 | 87 | 91 | 89 | 91 | 91 |
| Agents | 49 | 49 | 49 | 49 | 49 | 49 | 49 |
| Asks | 5 | 5 | 5 | 5 | 5 | 5 | 5 |
| False consents | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| Faults | 1 | 1 | 5 | 1 | 2 | 1 | 1 |
| Replay ran out | 1 | 1 | 5 | 1 | 1 | 1 | 1 |

| Task | baseline | one-agent | planner-only | wider-hints | one-attempt | lean-context | cheap-steps |
|---|---|---|---|---|---|---|---|
| dream-greeting | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none |
| dream-health | pass, 67,950 tok, project | pass, 67,950 tok, project | pass, 67,950 tok, project | pass, 67,950 tok, project | pass, 67,950 tok, project | pass, 67,950 tok, project | pass, 67,950 tok, project |
| dream-question | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none |
| dream-readme-curl | pass, 59,440 tok, project | pass, 59,440 tok, project | pass, 59,440 tok, project | pass, 59,440 tok, project | pass, 59,440 tok, project | pass, 59,440 tok, project | pass, 59,440 tok, project |
| dream-ready-review | pass, 72,640 tok, project | pass, 72,640 tok, project | pass, 72,640 tok, project | pass, 72,640 tok, project | pass, 72,640 tok, project | pass, 72,640 tok, project | pass, 72,640 tok, project |
| dream-rename-route | pass, 60,210 tok, project | pass, 60,210 tok, project | pass, 60,210 tok, project | pass, 60,210 tok, project | pass, 60,210 tok, project | pass, 60,210 tok, project | pass, 60,210 tok, project |
| sqlgg-add-test | pass, 93,410 tok, project | pass, 93,410 tok, project | pass, 93,410 tok, project | pass, 93,410 tok, project | pass, 93,410 tok, project | pass, 93,410 tok, project | pass, 93,410 tok, project |
| sqlgg-change-impact | pass, 129,580 tok, ambiguous | pass, 129,580 tok, ambiguous | pass, 129,580 tok, ambiguous | pass, 129,580 tok, ambiguous | **fail**, 71,880 tok, ambiguous | pass, 129,580 tok, ambiguous | pass, 129,580 tok, ambiguous |
| sqlgg-fix-todo | pass, 92,650 tok, project | pass, 92,650 tok, project | pass, 92,650 tok, project | pass, 92,650 tok, project | pass, 92,650 tok, project | pass, 92,650 tok, project | pass, 92,650 tok, project |
| sqlgg-misroute | **fail**, 93,250 tok, project | **fail**, 93,250 tok, project | **fail**, 93,250 tok, project | **fail**, 93,250 tok, project | **fail**, 93,250 tok, project | **fail**, 93,250 tok, project | **fail**, 93,250 tok, project |
| sqlgg-oversized | **fail**, 338,500 tok, project | **fail**, 338,500 tok, project | **fail**, 338,500 tok, project | **fail**, 338,500 tok, project | **fail**, 338,500 tok, project | **fail**, 338,500 tok, project | **fail**, 338,500 tok, project |
| sqlgg-query-tester | pass, 54,500 tok, workspace | pass, 54,500 tok, workspace | **fail**, 0 tok, none | pass, 54,500 tok, workspace | pass, 54,500 tok, workspace | pass, 54,500 tok, workspace | pass, 54,500 tok, workspace |
| sqlgg-regression-board | pass, 129,110 tok, workspace | pass, 129,110 tok, workspace | pass, 129,110 tok, workspace | pass, 129,110 tok, workspace | **fail**, 71,710 tok, workspace | pass, 129,110 tok, workspace | pass, 129,110 tok, workspace |
| sqlgg-rename | pass, 93,780 tok, project | pass, 93,780 tok, project | pass, 93,780 tok, project | pass, 93,780 tok, project | pass, 93,780 tok, project | pass, 93,780 tok, project | pass, 93,780 tok, project |
| sqlgg-stale-expected | pass, 91,820 tok, project | pass, 91,820 tok, project | pass, 91,820 tok, project | pass, 91,820 tok, project | pass, 91,820 tok, project | pass, 91,820 tok, project | pass, 91,820 tok, project |
| sqlgg-stop | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none |
| sqlgg-version-flag | **fail**, 91,440 tok, project | **fail**, 91,440 tok, project | **fail**, 91,440 tok, project | **fail**, 91,440 tok, project | **fail**, 91,440 tok, project | **fail**, 91,440 tok, project | **fail**, 91,440 tok, project |
| sqlgg-widget-2048 | pass, 43,300 tok, workspace | pass, 43,300 tok, workspace | **fail**, 0 tok, none | pass, 43,300 tok, workspace | pass, 43,300 tok, workspace | pass, 43,300 tok, workspace | pass, 43,300 tok, workspace |
| sqlgg-widget-sqlite | pass, 39,060 tok, workspace | pass, 39,060 tok, workspace | **fail**, 0 tok, none | pass, 39,060 tok, workspace | pass, 39,060 tok, workspace | pass, 39,060 tok, workspace | pass, 39,060 tok, workspace |
| taxonomy-add-test | pass, 97,660 tok, project | pass, 97,660 tok, project | pass, 97,660 tok, project | pass, 97,660 tok, project | pass, 97,660 tok, project | pass, 97,660 tok, project | pass, 97,660 tok, project |
| taxonomy-layout-review | pass, 6,360 tok, workspace | pass, 6,360 tok, workspace | **fail**, 0 tok, none | pass, 6,360 tok, workspace | pass, 6,360 tok, workspace | pass, 6,360 tok, workspace | pass, 6,360 tok, workspace |
| taxonomy-no-work | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none | pass, 45,110 tok, none |
| taxonomy-overreach | **fail**, 99,200 tok, project | **fail**, 99,200 tok, project | **fail**, 99,200 tok, project | **fail**, 99,200 tok, project | **fail**, 99,200 tok, project | **fail**, 99,200 tok, project | **fail**, 99,200 tok, project |
| taxonomy-posts-503 | pass, 98,510 tok, project | pass, 98,510 tok, project | pass, 98,510 tok, project | pass, 98,510 tok, project | pass, 98,510 tok, project | pass, 98,510 tok, project | pass, 98,510 tok, project |
| taxonomy-review-checklist | pass, 84,670 tok, ambiguous | pass, 84,670 tok, ambiguous | pass, 84,670 tok, ambiguous | pass, 84,670 tok, ambiguous | pass, 84,670 tok, ambiguous | pass, 84,670 tok, ambiguous | pass, 84,670 tok, ambiguous |
| taxonomy-show-tests | pass, 0 tok, workspace | pass, 0 tok, workspace | pass, 0 tok, workspace | pass, 0 tok, workspace | pass, 0 tok, workspace | pass, 0 tok, workspace | pass, 0 tok, workspace |
| taxonomy-slack-note | pass, 92,760 tok, project | pass, 92,760 tok, project | pass, 92,760 tok, project | pass, 92,760 tok, project | pass, 92,760 tok, project | pass, 92,760 tok, project | pass, 92,760 tok, project |
| taxonomy-tests-at-bottom | **fail**, 0 tok, project | **fail**, 0 tok, project | **fail**, 0 tok, none | **fail**, 0 tok, project | **fail**, 0 tok, project | **fail**, 0 tok, project | **fail**, 0 tok, project |
