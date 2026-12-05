# sqlgg showcase: widgets and a demo script

sqlgg is a real OCaml project: an SQL-guided code generator with a CLI, several dialects, generated OCaml, C++, Java, C# and XML, migrations, cram and regression tests, and its own LSP. The widgets below show what TeaIDE is for on a project like it. People build their own tools inside the IDE by asking. Agents change the generator and the person reviews the change with evidence. The workspace rearranges itself by words.

**Data sources:**
- the files and workspace integration;
- the terminal integration, which runs the already built `_build/default/src/cli.exe` and `test/run.sh`;
- git;
- tests;
- the review queue.

Nothing needs a network.

## The widgets

| # | Widget | What it shows | Data | Why it impresses |
|---|---|---|---|---|
| 1 | **Query Lab** | SQL on the left. On the right, the generated code for `-gen caml / cxx / java / xml`, switched by tabs, plus the parameters with their types and the row type. A dialect switch (mysql, postgresql, sqlite, tidb). Errors appear inline at their line. | terminal: `cli.exe -gen … -dialect …` on stdin | The project's core loop, live, in one panel. |
| 2 | **Dialect Matrix** | A grid of the project's queries × dialects. Each cell is ✓, or ✗ with the reason (e.g. "on_conflict is not supported in mysql") and the `-no-check` that would lift it. | terminal, once per dialect; files | Portability at a glance. Nobody has this view today. |
| 3 | **Regression Board** | Every `test/*.sql` run through the CLI and compared with `test/out/*.xml`: passed, failed, new. Picking a failure shows the expected vs actual diff, with "Accept new output". | terminal: `test/run.sh` or the CLI per file; files | Confidence before and after a change. |
| 4 | **Change Impact** | For the current change (the person's own or an agent's diff), which queries' generated code changes and how: a diff per query and per language. | git diff + CLI on both sides | Shown **beside the review** as evidence, so a generator change is reviewed by its effect. |
| 5 | **Nullability Lens** | For a query, each result column with nullable or NOT NULL and the reason (LEFT JOIN, aggregate, COALESCE, a WHERE refinement), compared with `main`. | CLI XML output on both sides | sqlgg's subtlest feature (its `not_null_refine` and `agg_window_cardinality` tests), made visible. |
| 6 | **Query Catalog** | Every named query (`-- [sqlgg] name=…`, `-- @name`): name, category (DQL/DML/DDL), parameters, file:line, with filters and search; a click opens the code. | files | The project's API surface on one page. |
| 7 | **Schema Map** | Tables from `CREATE TABLE`: columns, types and keys, plus which queries read or write each table. Shown as a compact graph or a list. | files + CLI | Answers "what touches this table?" before you change it. |
| 8 | **Migration Studio** | Pick a base and a target schema → `-diff` gives the up and down SQL side by side, with the next migration id and "Append to the migrations file". | terminal: `cli.exe -diff -base … -target …` | Schema evolution without leaving the IDE. |
| 9 | **Issue → Test** | Paste SQL from a GitHub issue → it runs against every dialect → a ready `test/issue_NNN.sql` with its expected output, plus "Ask the agents to fix it". | CLI + files + agents | The bridge from a bug report to a failing test to a fix, in one flow. |
| 10 | **LSP Health** | Diagnostics of `sqlgg-lsp` across the `.sql` files, grouped by file, with jumps. | the project's own LSP | The project's own tooling, shown in the IDE. |

Each widget also has a **live tile face** for the Live tiles preset:
- Regression Board: "312 ✓ · 3 ✗";
- Dialect Matrix: "4 dialects · 2 gaps";
- Change Impact: "7 queries change";
- Query Catalog: "146 queries".

## How to ask for them in TeaIDE (⌘N, then type)

1. `widget: Query Lab — SQL on the left, cli.exe output on the right, with a choice of -gen (caml, cxx, java, xml) and -dialect (mysql, postgresql, sqlite, tidb): signature, parameters, row type; errors with the line number`
2. `widget: dialect matrix — every query in the project × mysql/postgresql/sqlite/tidb, ✓ or ✗ with the reason and a -no-check hint`
3. `widget: regression board — test/*.sql through cli.exe -gen xml against test/out/*.xml, passed/failed/new, a diff for the failures`
4. `widget: change impact — for the current diff, which queries change their generated code and how`
5. `widget: nullability — a query's result columns, nullable or NOT NULL and why, compared with main`
6. `widget: query catalog — every -- [sqlgg] name= and @name, parameters, category, jump to code`
7. `widget: schema — tables from CREATE TABLE, columns, keys, and which queries touch them`
8. `widget: migration studio — base and target schemas, -diff, up and down side by side, the next migration's id`
9. `widget: issue to test — paste SQL from an issue, run it on every dialect, a test/issue_NNN.sql skeleton`
10. `widget: LSP health — sqlgg-lsp diagnostics across .sql files`

## The demo script (about 6 minutes)

1. **Open sqlgg.** The trust prompt names what will run; choose Trust and run. The calm Agents canvas shows only the composer.
2. **"show Query Lab".** It appears at once and is summoned without the model. Type a query, switch to sqlite, see the error at its line, switch the language to C++.
3. **Issue → Test.** Paste a bug's SQL and get a failing test. Then "Ask the agents to fix it": one agent works in its own worktree, with a live line ("Reading src/sql.ml…").
4. **Review: ⌘2 Diff.** The generator change is shown with its evidence:
   - Change Impact: 7 queries change, and here is how;
   - Regression Board: all green;
   - Nullability Lens: one column became NOT NULL, and why.

   Choose Accept, then "Bring into ir2" with its preview.
5. **"make a release layout: regressions on the left, the dialect matrix on the right, migrations at the bottom".** A named layout appears in Layouts. Then "switch to Live tiles": the same widgets as tiles with live faces.
6. **Close.** Everything on screen is an Elm widget the person asked for in words. Every change the agents made went through review, with evidence, inside a budget, and is in the journal.

## Notes

- Widgets 1, 3, 6 and 7 need only the files and the already built CLI, so they work today with the widget maker and its typed answers, live trial and self-review.
- Widgets 2, 4, 5 and 8 run the CLI several times; they rely on the terminal integration's typed answers.
- 4 and 9 tie into the review queue and the agents.
- The Live tiles faces need each widget to declare its tile.
- sqlgg's own build needs its opam switch (D6). The demo uses the CLI binary already built in `_build`.
