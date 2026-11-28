// Writes demo/agents/sqlgg.json, the replay script of the widget maker on a sqlgg-like project, from the widgets
// beside this file: node demo/agents/sqlgg/script.mjs. The query tester's first cut fails the self-review and its
// fix passes; the regression board's first cut reads tests/ instead of test/, so its trial on live data shows its
// empty state and goes back to the model; the change-impact widget's first cut does not build.
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const read = (name) => readFileSync(join(here, name), "utf8");
const changed = (text, from, to) => {
  if (!text.includes(from)) throw new Error(`no ${JSON.stringify(from)} to change`);
  return text.replace(from, to);
};
const turn = (words, source, input, output) => ({ reply: [words, "```elm", ...source.trimEnd().split("\n"), "```"], input, output });

const tester = read("QueryTester.elm");
const board = read("RegressionBoard.elm");
const impact = read("ChangeImpact.elm");

const testerFirst = changed(
  tester,
  '        , Widget.line [ Widget.button "Run cli.exe" Pressed, Widget.muted "or ⌘S in the editor" ]',
  '        , Widget.line [ Widget.button "Run cli.exe" Pressed, Widget.muted "or ⌘S in the editor" ]\n        , Widget.table [ "Generator", "Dialect", "Parameters", "Row type", "Cardinality", "Signature" ] [ [ Widget.text model.gen, Widget.text model.dialect, Widget.text "from the XML", Widget.text "from the XML", Widget.text "n", Widget.code "_build/default/src/cli.exe -gen caml -dialect mysql -" ] ]',
);
const boardFirst = changed(board, 'folder =\n    "test/"', 'folder =\n    "tests/"');
const impactFirst = changed(impact, "import Git\n", "");

const asks = [
  {
    goal: "query tester",
    title: "Query tester",
    brief:
      "A query tester widget for sqlgg: an editor with SQL on the left; on the right, the output of _build/default/src/cli.exe with -gen caml|cxx|java|xml and -dialect mysql|postgresql|sqlite|tidb: each query's signature, parameters, row type, and errors with their line numbers.",
  },
  {
    goal: "regression board",
    title: "Regression board",
    brief:
      "A regression board widget for sqlgg: every test/*.sql through _build/default/src/cli.exe -gen xml, compared with test/out/<name>.xml, each with pass or fail, and the diff of a failing one.",
  },
  {
    goal: "change-impact",
    title: "Change impact",
    brief:
      "A change-impact widget for sqlgg: the .sql files the current edits change, and which queries' generated code (cli.exe -gen caml) changes between HEAD and the working tree.",
  },
];
const looking = {
  reply: [
    "What sqlgg is first.",
    "",
    "```elm",
    "module Main exposing (main)",
    "",
    "import Agent exposing (..)",
    "",
    "",
    "main : Task String String",
    "main =",
    '    read "README.md"',
    '        |> mapErr (\\_ -> "the project has no README")',
    "```",
  ],
  input: 8000,
  output: 80,
};
const planner = ({ title, brief }) => ({
  reply: [
    "This asks for a view of the project in the person's TeaIDE, not for a change to sqlgg's code: a widget.",
    "",
    "```json",
    ...JSON.stringify({ target: "workspace", surface: "widget", tasks: [{ title, brief }] }, null, 2).split("\n"),
    "```",
  ],
  input: 9000,
  output: 220,
});

writeFileSync(
  join(here, "..", "sqlgg.json"),
  JSON.stringify(
    {
      goals: asks.map((ask) => ({ goal: ask.goal, planner: [looking, planner(ask)], parts: [] })),
      critiques: [
        {
          subject: "the widget QueryTester, round 0",
          turns: [
            {
              reply: [
                "```json",
                ...JSON.stringify(
                  {
                    items: [1, 2, 3].map((id) => ({
                      id,
                      verdict: id === 3 ? "no_defect" : "defect",
                      why: id === 3 ? "At a tab's width the room under the editor is the result's, not a hole." : "It shows in the dock.",
                    })),
                    claims: [{ summary: "The summary table's headers break inside their words in the dock", x: 60, y: 300, check: "word_breaks" }],
                  },
                  null,
                  2,
                ).split("\n"),
                "```",
              ],
              input: 7200,
              output: 260,
            },
          ],
        },
      ],
      widgets: [
        {
          widget: "query tester",
          turns: [
            turn("A query tester: the SQL left, cli.exe's answer right, with each query's signature, parameters and row type.", testerFirst, 52000, 2600),
            turn("The summary table goes: the panels already say each query's signature, parameters and row type, and the table ran past a dock.", tester, 56000, 2500),
          ],
        },
        {
          widget: "regression board",
          turns: [
            turn("A regression board: every test's SQL through cli.exe -gen xml, compared with its expected output.", boardFirst, 52000, 2400),
            turn("The tests are in test/, not tests/: the board now reads test/*.sql and test/out/*.xml.", board, 55000, 2400),
          ],
        },
        {
          widget: "change-impact widget",
          turns: [
            turn("A change-impact widget: the edited .sql files, and which queries' generated code they change.", impactFirst, 52000, 2700),
            turn("It needs the Git module for the changes it follows.", impact, 55000, 2700),
          ],
        },
      ],
    },
    null,
    2,
  ) + "\n",
);
