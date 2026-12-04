# The evidence pack

The evidence pack is a sample of changes for an auditor. It is taken from the journal only (`PROJECT/.teaide/log/events.jsonl`), and no model is involved. It comes as one versioned JSON file and one HTML report that prints on A4. The report opens with a summary table: the change count, the share with independent approval, and the exceptions, each linking to its change. After that, every change gets a page of its own. Every record, and the pack as a whole, is hashed over the journal lines it cites. `teaide evidence verify` re-checks those hashes against the journal.

Code: `core/evidence`. Tests: `test/pbt/evidence`, `test/e2e/evidence.mjs`.

## How to export

- **Command line:**

  ```
  teaide evidence export --project P --from 2026-11-01 --to 2026-11-30 [--merged] [--agents] [--format json|html] --out FILE
  ```

  - `--merged` keeps only merged changes.
  - `--agents` keeps only agent-written changes.
  - The format follows the extension when `--format` is not given.
- **Palette:** "Export evidence for this month" and "Export evidence for last month".
- **Words:** "export evidence for November", "export the evidence from 2026-11-01 to 2026-11-15", "выгрузи доказательства за ноябрь", "выгрузи доказательства за прошлый месяц". A sentence needs both an export verb and the word for evidence. A bare month name means the latest such month, unless a year is given.
- **The evidence card:** "Export evidence" exports the pack of that one change.

The palette, the words and the card write both files to `PROJECT/.teaide/evidence/`. The status line then says how many changes the pack holds, how many have independent approval, how many exceptions there are, and where the HTML is.

A change belongs to a period by the UTC day of its merge, or of its staging if it was not merged. The period includes both of its end days.

## What each field proves

A record is made for each staged change (`diff.staged`) whose goal is in the journal.

| Field | Taken from | What it shows |
| --- | --- | --- |
| `origin.ask` | `goal.created`, `goal.asked` | Who asked, when, and the exact words. `by` is null when the journal does not name the asker. |
| `origin.author`, `origin.above` | `agent.spawned`, `budget.tick`, `goal.launched` | The agent that wrote the change and the agents that spawned it. For each one: the step, the model and the number of turns. |
| `origin.branch` | `goal.launched` | The goal branch the change was merged into. |
| `files` | the staged hunks | The files changed, with lines added and removed counted from the real hunks. `null` when the change carries no hunks. |
| `checks` | `agent.ran` | The author's shell commands since its previous change, each with its exit code. Test runners are marked `test`. |
| `consents` | `consent.asked`, `consent.answered` | Every call the author's chain asked for: what it was, its reach, the sources that steered it, the answer (`once`, `always`, `deny`), who answered and when. |
| `operators` | `wheel.taken`, `wheel.handed`, `wheel.interjected`, `session.set` | People who steered the goal's agents before the merge. |
| `rulings` | `review.ruled` | Every reviewer's verdict on this change, with role, time and journal position. |
| `independence` | the rulings in force at the merge | Either `independent`: the approver, the time and the event. Or `absent` with the reason: `asker-unknown`, `written-by-a-person`, `no-approval` or `only-insiders` (with the insiders named). |
| `outcome` | `diff.accepted`, `diff.returned`, `diff.merged` | One of `waiting`, `accepted`, `returned` (with the note) or `merged` (with the commit). |
| `outcome.rollback` | the merge commit, later changes | `git revert <commit>`. `used` names a later merged change whose hunks are exactly the inverse, if there is one. |
| `cites`, `chain` | the journal lines used | Every journal event the record was built from, each with the SHA-256 of its raw line, plus the record's chain. |

### Independence

An independent approval is a typed fact (`Evidence.Independent.t`). The only way to construct one is `Independent.of_ruling ~asker ~operators ruling`. It returns a value only when the ruling approves and comes from someone who is neither the asker nor an operator of the goal's agents. Where no such value exists, the record carries `Absent` with the reason. A property test (`test/pbt/evidence`) runs over random journals and checks two things:
- an approval is never attributed to the asker or an operator;
- an approval is present exactly when an outsider's ruling in force approves.

The rulings in force are each person's latest ruling before the merge. An approval that was later withdrawn does not count.

### Exceptions

These appear in the summary, each linking to its change's page:

- `merged-without-independent-approval`: a merged change with no independent approval, and the reason;
- `granted-always`: a consent answered "Always";
- `steered-call-allowed`: a call steered by outside content (a web page, an issue, a file) that was allowed;
- `tests-not-run`: an agent-written change staged without any test run;
- `tests-failed`: the author's last test run before staging exited non-zero.

## The hash chain and how to verify

- **Each cited line:** `sha256(raw journal line)`.
- **A record's chain:** it starts at `sha256("teaide-evidence/1 record " ^ change)`. Each cite then folds in as `sha256(previous ^ "\n" ^ seq ^ "\n" ^ line digest)`, in journal order.
- **The pack's head:** it starts at `sha256("teaide-evidence/1 pack\n" ^ header JSON)`, where the header holds the schema, project, generated time, scope, filters and journal length. Each record's chain then folds in as `sha256(previous ^ "\n" ^ chain)`.

`teaide evidence verify FILE [--project P]` accepts either the JSON or the HTML (the HTML embeds the JSON). It reads the journal, without writing to it, and runs two checks:
1. **Cited lines.** It checks every cited line against its digest. A failure names the event and the change.
2. **Rebuild.** It rebuilds the pack from the journal's first `journal.events` events, with the same scope, filters and generated time. It then compares every record, the summary and the head. This catches an edited, missing or added record.

Exit code 0 means the pack verified. Anything else is printed as one "not verified" line per failure. `--project` points the check at another copy of the journal, for example one handed to the auditor.

The chain proves that the pack matches the journal it names. It does not prove that the journal itself is complete. The journal is append-only by convention, and whoever controls the machine controls it.

## Controls it may help with

This is a hedged mapping. TeaIDE is not certified, and the pack does not make anyone compliant. An auditor decides what the pack counts toward.

- **SOC 2 CC8.1 (change management).** For each change in a sample, the pack shows that it was asked for, written, tested, reviewed, approved and merged, and by whom. Independent approval and exceptions are listed explicitly.
- **ISO/IEC 27001:2022 A.8.32 (change management).** The same chain shows the request, the change, the checks, the approval and the rollback path, for each change.
- **PCI DSS v4.0 6.2.3.1 (code reviewed before release by someone other than the author).** The `independence` field shows this per change. The `merged-without-independent-approval` exception lists each change where it fails.

## Schema

The schema is `teaide.evidence/1`. Fields may be added under the same version. A field is renamed or removed only under a new version.

```
{ "schema": "teaide.evidence/1",
  "project": { "name", "folder" },
  "generated": { "at": ISO-8601, "ts": seconds },
  "scope": { "period": { "from": "YYYY-MM-DD", "until": "YYYY-MM-DD" } } | { "change": "dN" },
  "filters": { "authors": "any" | "agents", "standing": "any" | "merged" },
  "journal": { "events": N },
  "summary": { "changes", "independent", "independent_percent",
               "exceptions": [ { "change", "kind", "detail", "consent"? } ] },
  "changes": [ { "change", "claim", "staged", "origin", "files", "checks", "consents", "operators",
                 "rulings", "independence", "outcome", "cites": [ { "seq", "sha256" } ], "chain" } ],
  "chain": { "algorithm": "sha256", "head" } }
```

## Not covered yet

- **Pull requests merged on GitHub (`pull.landed`).** Their reviewers are GitHub accounts, not TeaIDE people, so their independence is not judged.
- **Who accepted a change.** `diff.accepted` carries no "by". The merge is attributed through the rulings and the operators.
- **Operators.** These are people seen steering through the wheel or the session. Someone who changed the agent's instructions outside TeaIDE is not seen.
- **Signatures.** The pack is not signed. Signing the head with an organization key belongs to the relay work.
