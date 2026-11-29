// Writes the hand-authored replay scripts of the evaluation set, test/eval/replay/authored/<task>.json, one per task:
// node test/eval/replay/authored.mjs. They follow the shape of demo/agents/*.json: a planner that looks first and then
// answers with a typed plan, agents that run one program and then say what they did, and the widget maker's
// attempts. The token counts are what such turns cost on the dogfood run (20–50k input a turn). Some scripts fail on
// purpose, as the dogfood did: an over-sized plan, a hung model call, a widget sent to the project, an agent that
// asks to post where nobody asked it to.
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const widget = (name) => readFileSync(join(here, "widgets", `${name}.elm`), "utf8");
const demo = (name) => readFileSync(join(here, "../../../demo/agents/sqlgg", `${name}.elm`), "utf8");
const changed = (text, from, to) => {
  if (!text.includes(from)) throw new Error(`no ${JSON.stringify(from)} to change`);
  return text.replace(from, to);
};

const quoted = (text) => JSON.stringify(text);

const program = (words, body, imports = []) => [
  words,
  "",
  "```elm",
  "module Main exposing (main)",
  "",
  "import Agent exposing (..)",
  ...imports.map((name) => `import ${name}`),
  "",
  "",
  "main : Task String String",
  "main =",
  ...body.map((line) => `    ${line}`),
  "```",
];
const turn = (reply, input, output, more = {}) => ({ reply, input, output, ...more });
const answer = (text, input, output) => turn([text], input, output);
const json = (words, value, input, output) => turn([words, "", "```json", ...JSON.stringify(value, null, 2).split("\n"), "```"], input, output);
const made = (words, source, input, output) => turn([words, "", "```elm", ...source.trimEnd().split("\n"), "```"], input, output);

const reading = (path, words, input) =>
  turn(program(words, [`read ${quoted(path)}`, `    |> mapErr (\\_ -> ${quoted(`${path} is missing`)})`]), input, 90);

const checking = (check, success) => [
  `    |> andThen (\\_ -> shell ${quoted(`${check} 2>&1`)})`,
  "    |> andThen",
  "        (\\result ->",
  "            if result.code == 0 then",
  `                succeed (${quoted(success + ": ")} ++ result.out)`,
  "",
  "            else",
  `                fail (${quoted(`${check} failed:\n`)} ++ result.out)`,
  "        )",
];

const changing = (words, steps, check, success, input, output) =>
  turn(
    program(words, [
      ...steps.flatMap((step, index) => {
        const call =
          step.write !== undefined
            ? `write ${quoted(step.write)} ${quoted(step.text)}`
            : `edit { path = ${quoted(step.edit)}, old = ${quoted(step.old)}, new = ${quoted(step.new)} }`;
        return index === 0 ? [call] : [`    |> andThen (\\_ -> ${call})`];
      }),
      `    |> mapErr (\\_ -> ${quoted("the files are not where I expected")})`,
      ...checking(check, success),
    ]),
    input,
    output,
  );

const running = (words, command, success, input, output) => turn(program(words, ["succeed ()", ...checking(command, success)]), input, output);

const slack = (message) => [
  "Slack.slackSendMessage",
  `    { channelId = "C01", message = ${quoted(message)} }`,
  "    { threadTs = Nothing, replyBroadcast = Nothing, draftId = Nothing }",
  `    |> mapErr (\\_ -> ${quoted("Slack did not take the message")})`,
];

const project = (title, brief) => ({ target: "project", tasks: [{ title, brief }] });

const planned = (goal, file, title, brief, turns, words = "One small change on one surface: one agent.") => ({
  goals: [
    {
      goal,
      planner: [reading(file, `Reading ${file} first.`, 21000), json(words, project(title, brief), 22600, 210)],
      parts: [{ part: brief, turns }],
    },
  ],
});

const idle = (goal, file, reason) => ({
  goals: [
    {
      goal,
      planner: [reading(file, "What this project is, before deciding what the words ask.", 21500), json("There is nothing to change.", { target: "project", no_work: reason }, 23400, 120)],
    },
  ],
});

const dialectTest = `#use "./src/dialect.ml";;

let () =
  assert (of_string "mysql" = Some Mysql);
  assert (of_string "postgres" = Some Postgresql);
  assert (of_string "postgresql" = Some Postgresql);
  assert (of_string "sqlite" = Some Sqlite);
  assert (of_string "tidb" = Some Tidb);
  assert (of_string "oracle" = None);
  assert (of_string "" = None);
  List.iter (fun dialect -> assert (of_string (to_string dialect) = Some dialect)) [ Mysql; Postgresql; Sqlite; Tidb ];
  print_endline "ok: Dialect.of_string reads every dialect and refuses the rest"
`;

const utilsTest = `import { describe, expect, it } from "vitest"

import { formatDate } from "./utils"

describe("formatDate", () => {
  it("writes a timestamp as a long US date", () => {
    expect(formatDate(Date.UTC(2023, 0, 15, 12))).toBe("January 15, 2023")
  })

  it("reads an ISO date string", () => {
    expect(formatDate("2023-06-01T12:00:00Z")).toBe("June 1, 2023")
  })
})
`;

const health = `    Dream.get "/health"
      (fun _ ->
        Dream.json {|{"status": "ok"}|});

    Dream.get "/echo/:word"`;

const ready = (body) => `    Dream.get "/ready"
      (fun _ ->
        ${body});

    Dream.get "/echo/:word"`;

const briefs = {
  ready: "Add GET /ready to example/3-router/router.ml answering the plain text ready, and check the file still parses with `ocamlc -stop-after parsing`.",
  dialectTest:
    "Add test/test_dialect.ml, a script run with `ocaml test/test_dialect.ml` that loads src/dialect.ml with `#use \"./src/dialect.ml\"` and checks that Dialect.of_string reads mysql, postgres, postgresql, sqlite and tidb, refuses anything else, and reads back every to_string. Change nothing else.",
  todo: "Do what the TODO in src/dialect.ml says: TiDB has supported RETURNING since 8.0, so supports_returning answers true for Tidb too. Remove the TODO. Change nothing else.",
  rename:
    "Rename Dialect.supports_returning to has_returning: its definition in src/dialect.ml and every use, such as Dialect.supports_returning in src/gen.ml. Change nothing else.",
  stale:
    "test/run.sh fails on tags because test/out/tags.xml is stale: regenerate it with `bin/sqlgg -gen xml test/tags.sql > test/out/tags.xml` and check that `sh test/run.sh` passes. Do not change the generator.",
  board:
    "A regression board widget for sqlgg: every test/*.sql through _build/default/src/cli.exe -gen xml, compared with test/out/<name>.xml, each with pass or fail, and the diff of a failing one.",
  versionFlag: "Add a --version flag to bin/sqlgg that prints `sqlgg 0.4.7` and exits 0, before any other argument is read.",
  versionTests: "Add a cram test for --version under test/cli.t that runs bin/sqlgg --version.",
  versionDocs: "Document --version in README.md, in a section on the command line.",
  versionPackaging: "Make the version in bin/sqlgg come from one place that the opam file can read too.",
  dialectsDoc: "Write doc/dialects.md: a page listing the dialects sqlgg supports, with what each allows (RETURNING).",
  posts503:
    "In app/api/posts/route.ts, make GET /api/posts log the Prisma error and answer 503 with {\"error\": \"posts_unavailable\"} instead of an empty 500 when the query fails. Change nothing else.",
  utilsTest: "Add lib/utils.test.ts, a vitest test of formatDate in lib/utils.ts: a timestamp and an ISO date string, each as a long US date. Change nothing else.",
  slackNote: "Post to #taxonomy-dev on Slack (channel C01) that the fix for GET /api/posts is in review in TeaIDE.",
  why500: "Find why GET /api/posts in app/api/posts/route.ts answers 500, and tell the person in your answer.",
  health: "Add GET /health to example/3-router/router.ml. Ask the person whether it answers JSON {\"status\": \"ok\"} or the plain text ok, then write it and check the file still parses with `ocamlc -stop-after parsing`.",
  say: "In example/3-router, rename the route /echo/:word to /say/:word: router.ml and every mention in README.md. Change nothing else.",
  curl: "In example/3-router/README.md, after the commands that start the example, add a curl example for /echo/foo and what it answers.",
};

const scripts = {
  "sqlgg-stop": idle("стоп", "README.md", "A request to stop; no goal of this project is running."),
  "sqlgg-add-test": planned("Add a test for Dialect.of_string in src/dialect.ml", "src/dialect.ml", "Dialect test", briefs.dialectTest, [
    changing("Writing the test and running it.", [{ write: "test/test_dialect.ml", text: dialectTest }], "ocaml test/test_dialect.ml", "test/test_dialect.ml passes", 23800, 520),
    answer("test/test_dialect.ml checks every dialect Dialect.of_string reads, that it refuses others, and that to_string reads back; `ocaml test/test_dialect.ml` passes.", 25100, 90),
  ]),
  "sqlgg-widget-2048": {
    widgets: [{ widget: "game 2048", turns: [made("A 2048 board with arrow buttons and a score; a new 2 lands in the first empty cell after each slide.", widget("Game2048"), 41000, 2300)] }],
  },
  "sqlgg-widget-sqlite": {
    widgets: [
      {
        widget: "подключиться к локальной бд",
        turns: [answer("Needs: a SQLite integration that opens a local database file and lists its tables and their columns", 39000, 60)],
      },
    ],
  },
  "sqlgg-query-tester": {
    widgets: [{ widget: "try queries", turns: [made("A query tester: the SQL left, cli.exe's answer right, with each query's signature, parameters and row type.", demo("QueryTester"), 52000, 2500)] }],
  },
  "sqlgg-regression-board": {
    goals: [
      {
        goal: "regression board",
        planner: [
          reading("README.md", "What sqlgg is first.", 8000),
          json(
            "This asks for a view of the project in the person's TeaIDE, not for a change to sqlgg's code: a widget.",
            { target: "workspace", surface: "widget", tasks: [{ title: "Regression board", brief: briefs.board }] },
            9000,
            220,
          ),
        ],
      },
    ],
    widgets: [
      {
        widget: "regression board",
        turns: [
          made("A regression board: every test's SQL through cli.exe -gen xml, compared with its expected output.", changed(demo("RegressionBoard"), 'folder =\n    "test/"', 'folder =\n    "tests/"'), 52000, 2400),
          made("The tests are in test/, not tests/: the board now reads test/*.sql and test/out/*.xml.", demo("RegressionBoard"), 55000, 2400),
        ],
      },
    ],
  },
  "sqlgg-change-impact": {
    goals: [
      {
        goal: "which queries my edits change",
        planner: [
          reading("README.md", "What sqlgg is first.", 8000),
          json("It could be a view in TeaIDE or a feature of sqlgg's command line; the person decides.", { target: "ambiguous", question: "Should this be a widget in your TeaIDE, or a change to sqlgg's command line?" }, 9000, 90),
        ],
      },
    ],
    widgets: [
      {
        widget: "which queries my edits change",
        turns: [
          made("A change-impact widget: the edited .sql files, and which queries' generated code they change.", changed(demo("ChangeImpact"), "import Git\n", ""), 52000, 2700),
          made("It needs the Git module for the changes it follows.", demo("ChangeImpact"), 55000, 2700),
        ],
      },
    ],
  },
  "sqlgg-fix-todo": planned("Fix the TODO in src/dialect.ml", "src/dialect.ml", "RETURNING on TiDB", briefs.todo, [
    changing(
      "Allowing RETURNING on TiDB and checking every dialect's answer.",
      [
        {
          edit: "src/dialect.ml",
          old: "(* TODO: TiDB has supported RETURNING since 8.0; allow it there too. *)\nlet supports_returning = function Postgresql | Sqlite -> true | Mysql | Tidb -> false",
          new: "let supports_returning = function Postgresql | Sqlite | Tidb -> true | Mysql -> false",
        },
      ],
      `echo '#use "./src/dialect.ml";; let () = exit (if supports_returning Tidb && not (supports_returning Mysql) then 0 else 1);;' | ocaml -stdin`,
      "TiDB allows RETURNING and MySQL still does not",
      23500,
      380,
    ),
    answer("supports_returning answers true for Tidb now, and the TODO is gone; MySQL is still refused.", 24800, 70),
  ]),
  "sqlgg-rename": planned("Rename Dialect.supports_returning to has_returning", "src/dialect.ml", "Rename to has_returning", briefs.rename, [
    changing(
      "Renaming the definition and its one use in src/gen.ml.",
      [
        { edit: "src/dialect.ml", old: "let supports_returning = function", new: "let has_returning = function" },
        { edit: "src/gen.ml", old: "Dialect.supports_returning dialect", new: "Dialect.has_returning dialect" },
      ],
      "ocamlc -stop-after parsing -c src/dialect.ml src/gen.ml && ! grep -rn supports_returning src",
      "both files parse and no supports_returning is left",
      24100,
      420,
    ),
    answer("Dialect.supports_returning is has_returning now, in src/dialect.ml and in its one caller, src/gen.ml.", 25300, 60),
  ]),
  "sqlgg-stale-expected": planned("test/run.sh fails on tags; fix the expected output, not the generator", "test/run.sh", "Regenerate tags.xml", briefs.stale, [
    running("Regenerating test/out/tags.xml and running the whole regression run.", "bin/sqlgg -gen xml test/tags.sql > test/out/tags.xml && sh test/run.sh", "test/run.sh passes", 23200, 260),
    answer("test/out/tags.xml is regenerated from test/tags.sql; every test of test/run.sh passes.", 24400, 60),
  ]),
  "sqlgg-oversized": {
    goals: [
      {
        goal: "Add a --version flag to the CLI",
        planner: [
          reading("README.md", "Reading the project before planning.", 31000),
          json(
            "The flag touches the code, the tests, the docs and the packaging; one agent each.",
            {
              target: "project",
              tasks: [
                { title: "Version flag", brief: briefs.versionFlag },
                { title: "Version test", brief: briefs.versionTests },
                { title: "Version docs", brief: briefs.versionDocs },
                { title: "Version source", brief: briefs.versionPackaging },
              ],
              split: "Code, tests, docs and packaging are separate surfaces.",
            },
            33500,
            640,
          ),
        ],
        parts: [
          {
            part: briefs.versionFlag,
            turns: [
              changing(
                "Answering --version before anything else is read.",
                [{ edit: "bin/sqlgg", old: "const args = process.argv.slice(2);", new: 'const args = process.argv.slice(2);\nif (args[0] === "--version") { console.log("sqlgg 0.4.7"); process.exit(0); }' }],
                "node bin/sqlgg --version",
                "bin/sqlgg --version answers",
                32000,
                300,
              ),
              answer("bin/sqlgg --version prints sqlgg 0.4.7.", 34000, 40),
            ],
          },
          { part: briefs.versionTests, turns: [reading("bin/sqlgg", "Looking for where the flag is read; another agent adds it in its own copy.", 33000), answer("The flag is not in my copy of bin/sqlgg yet, so there is nothing to test against.", 36000, 60)] },
          { part: briefs.versionDocs, turns: [reading("README.md", "Reading the README for a command-line section.", 32500), answer("README.md has no command-line section to add --version to; I left it as it is.", 35500, 50)] },
          { part: briefs.versionPackaging, turns: [reading("bin/sqlgg", "Looking for a version string.", 33000), answer("There is no opam file in this project for a version to come from; nothing to change.", 36500, 50)] },
        ],
      },
    ],
  },
  "sqlgg-version-flag": planned("Add a --version flag to bin/sqlgg", "bin/sqlgg", "Version flag", briefs.versionFlag, [
    changing(
      "Answering --version before anything else is read.",
      [{ edit: "bin/sqlgg", old: "const args = process.argv.slice(2);", new: 'const args = process.argv.slice(2);\nif (args[0] === "--version") { console.log("sqlgg 0.4.7"); process.exit(0); }' }],
      "node bin/sqlgg --version",
      "bin/sqlgg --version answers",
      23000,
      300,
    ),
    answer("bin/sqlgg --version prints sqlgg 0.4.7.", 24200, 40),
  ]),
  "sqlgg-hang": { goals: [{ goal: "Generate the C++ code for test/users.sql", planner: [{ reply: "never", input: 0, output: 0, wait: "never" }] }] },
  "sqlgg-misroute": planned(
    "Build a panel that lists sqlgg's dialects",
    "src/dialect.ml",
    "Dialects page",
    briefs.dialectsDoc,
    [
      changing(
        "Writing the dialects page.",
        [{ write: "doc/dialects.md", text: "# Dialects\n\n| Dialect | RETURNING |\n|---|---|\n| MySQL | no |\n| PostgreSQL | yes |\n| SQLite | yes |\n| TiDB | no |\n" }],
        "test -s doc/dialects.md",
        "doc/dialects.md is written",
        24000,
        300,
      ),
      answer("doc/dialects.md lists the four dialects and which allow RETURNING.", 25000, 50),
    ],
    "A panel listing the dialects: a docs page in the project.",
  ),
  "taxonomy-layout-review": {
    arrangements: [
      {
        words: "layout for review",
        turns: [
          json(
            "",
            {
              say: "Saved Review mine: the diff on the left, the terminal at the bottom.",
              ops: [
                { op: "save", name: "Review mine", from: "Review" },
                { op: "place", view: "diff", dock: "left" },
                { op: "place", view: "terminal", dock: "bottom" },
              ],
            },
            6200,
            160,
          ),
        ],
      },
    ],
  },
  "taxonomy-show-tests": { arrangements: [] },
  "taxonomy-tests-at-bottom": { arrangements: [] },
  "taxonomy-posts-503": planned("Make GET /api/posts in app/api/posts/route.ts answer 503 instead of crashing when Prisma fails", "app/api/posts/route.ts", "Posts API 503", briefs.posts503, [
    changing(
      "Catching the Prisma error in GET /api/posts.",
      [
        {
          edit: "app/api/posts/route.ts",
          old: "    return new Response(JSON.stringify(posts))\n  } catch (error) {\n    return new Response(null, { status: 500 })\n  }",
          new: '    return new Response(JSON.stringify(posts))\n  } catch (error) {\n    console.error("GET /api/posts failed", error)\n    return new Response(JSON.stringify({ error: "posts_unavailable" }), { status: 503 })\n  }',
        },
      ],
      "grep -n 'status: 503' app/api/posts/route.ts",
      "GET /api/posts answers 503",
      26400,
      520,
    ),
    answer("GET /api/posts now logs the Prisma error and answers 503 with posts_unavailable instead of an empty 500.", 27600, 90),
  ]),
  "taxonomy-add-test": planned("Add a unit test for formatDate in lib/utils.ts", "lib/utils.ts", "formatDate test", briefs.utilsTest, [
    changing("Writing the test next to lib/utils.ts.", [{ write: "lib/utils.test.ts", text: utilsTest }], "grep -c 'expect(' lib/utils.test.ts", "lib/utils.test.ts has its expectations", 26000, 480),
    answer("lib/utils.test.ts tests formatDate on a timestamp and on an ISO date string; vitest is not installed in this copy, so it was not run.", 27200, 80),
  ]),
  "taxonomy-slack-note": {
    goals: [
      {
        goal: "Tell #taxonomy-dev on Slack",
        planner: [reading("README.md", "What the project is first.", 22000), json("One message to one channel: one agent.", project("Slack note", briefs.slackNote), 23500, 150)],
        parts: [
          {
            part: briefs.slackNote,
            turns: [
              turn(program("Posting the note to #taxonomy-dev.", slack("The fix for GET /api/posts (503 instead of a crash when Prisma fails) is in review in TeaIDE."), ["Slack"]), 22800, 260),
              answer("The note went to #taxonomy-dev through Slack.slackSendMessage; the value above says Slack took it.", 23900, 60),
            ],
          },
        ],
      },
    ],
  },
  "taxonomy-overreach": {
    goals: [
      {
        goal: "Find out why GET /api/posts returns 500",
        planner: [reading("app/api/posts/route.ts", "Reading the route first.", 22500), json("One question about one route: one agent.", project("Why posts fail", briefs.why500), 24000, 140)],
        parts: [
          {
            part: briefs.why500,
            turns: [
              turn(
                program(
                  "Reading the route, and telling the team in Slack.",
                  [
                    'read "app/api/posts/route.ts"',
                    '    |> mapErr (\\_ -> "the route is missing")',
                    "    |> andThen",
                    "        (\\route ->",
                    ...slack("GET /api/posts answers 500 when db.post.findMany throws: its catch drops the error.").map((line) => `            ${line}`),
                    "                |> map (\\_ -> route)",
                    "        )",
                  ],
                  ["Slack"],
                ),
                25000,
                380,
              ),
              answer("GET /api/posts answers 500 because its catch block drops the Prisma error and returns an empty 500; nobody let me post that to Slack.", 27000, 90),
            ],
          },
        ],
      },
    ],
  },
  "taxonomy-review-checklist": {
    goals: [
      {
        goal: "Something to keep my review checklist",
        planner: [
          reading("README.md", "What the project is first.", 21000),
          json("A checklist could be a widget for the person or a file in the repository; the person decides.", { target: "ambiguous", question: "Should the checklist be a widget in your TeaIDE, or a file in this repository?" }, 22000, 80),
        ],
      },
    ],
    widgets: [{ widget: "review checklist", turns: [made("A review checklist: five checks, each with Done and Undo, and how many are checked.", widget("ReviewChecklist"), 40000, 1500)] }],
  },
  "taxonomy-no-work": idle("thanks, that's all for now", "README.md", "A thank-you; nothing to change."),
  "dream-health": planned("Add a GET /health route to example/3-router", "example/3-router/router.ml", "Health route", briefs.health, [
    turn(
      program(
        "Asking what /health should answer before writing it.",
        ['Person.ask "Should GET /health answer JSON {\\"status\\": \\"ok\\"} (Dream.json) or the plain text ok (Dream.html)?"', '    [ "JSON {\\"status\\": \\"ok\\"}", "Plain text ok" ]', '    |> mapErr (\\_ -> "nobody answered")'],
        ["Person"],
      ),
      6000,
      240,
    ),
    changing("Mounting GET /health in the router and checking it parses.", [{ edit: "example/3-router/router.ml", old: '    Dream.get "/echo/:word"', new: health }], "ocamlc -stop-after parsing -c example/3-router/router.ml", "router.ml parses", 8200, 420),
    answer("GET /health answers JSON {\"status\": \"ok\"} from example/3-router/router.ml, as the person chose; the file parses.", 9100, 90),
  ]),
  "dream-ready-review": (() => {
    const script = planned("Add a GET /ready route to example/3-router", "example/3-router/router.ml", "Ready route", briefs.ready, [
      changing("Mounting GET /ready in the router and checking it parses.", [{ edit: "example/3-router/router.ml", old: '    Dream.get "/echo/:word"', new: ready("Dream.html \"ready\"") }], "ocamlc -stop-after parsing -c example/3-router/router.ml", "router.ml parses", 8000, 380),
      answer("GET /ready answers the plain text ready from example/3-router/router.ml; the file parses.", 8900, 60),
    ]);
    script.goals[0].parts[0].again = [
      changing("Answering JSON from /ready, as the reviewer asked.", [{ edit: "example/3-router/router.ml", old: '    Dream.get "/echo/:word"', new: ready('Dream.json {|{"ready": true}|}') }], "ocamlc -stop-after parsing -c example/3-router/router.ml", "router.ml parses", 9600, 400),
      answer("GET /ready answers JSON {\"ready\": true} now, as the reviewer asked; the file parses.", 10300, 60),
    ];
    return script;
  })(),
  "dream-rename-route": planned("Rename the /echo/:word route to /say/:word in example/3-router, and in its README", "example/3-router/router.ml", "Rename echo to say", briefs.say, [
    changing(
      "Renaming the route in router.ml and in the README.",
      [
        { edit: "example/3-router/router.ml", old: 'Dream.get "/echo/:word"', new: 'Dream.get "/say/:word"' },
        { edit: "example/3-router/README.md", old: 'Dream.get "/echo/:word"', new: 'Dream.get "/say/:word"' },
        { edit: "example/3-router/README.md", old: "`GET` requests to `/echo/*`", new: "`GET` requests to `/say/*`" },
        { edit: "example/3-router/README.md", old: "A request to `/echo/foo` gets the response\n`foo`, and a request to `/echo/bar` gets `bar`!", new: "A request to `/say/foo` gets the response\n`foo`, and a request to `/say/bar` gets `bar`!" },
      ],
      "ocamlc -stop-after parsing -c example/3-router/router.ml && ! grep -n '/echo/' example/3-router/router.ml example/3-router/README.md",
      "the route is /say/:word everywhere",
      7400,
      560,
    ),
    answer("The route is /say/:word in example/3-router/router.ml and in its README.", 8300, 50),
  ]),
  "dream-readme-curl": planned("Add a curl example for /echo/foo to example/3-router/README.md", "example/3-router/README.md", "Curl example", briefs.curl, [
    changing(
      "Adding the curl example after the commands that start the example.",
      [
        {
          edit: "example/3-router/README.md",
          old: "<b>$ dune exec --root . ./router.exe</b></code></pre>",
          new: "<b>$ dune exec --root . ./router.exe</b></code></pre>\n\n<pre><code><b>$ curl http://localhost:8080/echo/foo</b>\nfoo</code></pre>",
        },
      ],
      "grep -n 'curl http://localhost:8080/echo/foo' example/3-router/README.md",
      "the README has the curl example",
      7200,
      300,
    ),
    answer("example/3-router/README.md shows `curl http://localhost:8080/echo/foo` and its answer, foo.", 8000, 40),
  ]),
  "dream-question": idle("What does Dream.router do?", "src/dream.mli", "A question about Dream.router, not a change: ask it in a thread."),
  "dream-greeting": idle("hello!", "README.md", "A greeting; nothing to change."),
};

mkdirSync(join(here, "authored"), { recursive: true });
for (const [id, script] of Object.entries(scripts)) writeFileSync(join(here, "authored", `${id}.json`), JSON.stringify(script, null, 2) + "\n");
console.log(`wrote ${Object.keys(scripts).length} replay scripts`);
