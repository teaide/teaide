// Writes demo/agents/design.json, the replay script of the design workflow demo, from the page's two versions and
// DESIGN.md beside this file: node demo/agents/design/script.mjs. The agent states the product and context, proposes
// three directions and picks one, reads the design skills and data, writes DESIGN.md before code, critiques its first
// cut at a laptop and a narrow width, fixes what the critique and its eye found, and critiques again.
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const read = (name) => readFileSync(join(here, name), "utf8");
const literal = (text) => JSON.stringify(text).replaceAll("`", "\\u{0060}");
const program = (body) => ["```elm", "module Main exposing (main)", "", "import Agent exposing (..)", ...body, "```"];

const reading = program([
  "import Agents",
  "import Design",
  "",
  "",
  "main : Task String String",
  "main =",
  "    let",
  "        options =",
  "            Design.searchOptions",
  "",
  "        skill name =",
  '            Agents.skill { name = name } |> mapErr (\\_ -> "the skill " ++ name ++ " did not answer")',
  "",
  "        search domain query =",
  '            Design.search { domain = domain } { options | query = Just query, limit = Just 2 } |> mapErr (\\_ -> "the design data did not answer")',
  "    in",
  '    skill "design-workflow"',
  '        |> andThen (\\_ -> skill "carbon-design")',
  '        |> andThen (\\_ -> search Design.Product "developer tool deploy status")',
  '        |> andThen (\\products -> search Design.Ux "status color alone icon" |> map (\\ux -> products ++ "\\n\\n" ++ ux))',
]);

const critiqued = (label, files) =>
  program([
    "import Design",
    "",
    "",
    "main : Task String String",
    "main =",
    "    let",
    "        checks =",
    "            Design.critiqueOptions",
    "",
    "        look viewport =",
    `            Design.critique { checks | file = Just "status/index.html", viewport = Just viewport, label = Just "${label}" }`,
    '                |> mapErr (\\_ -> "the critique did not run")',
    "    in",
    ...files.flatMap(([path, name], at) => [
      at === 0 ? `    write ${literal(path)} ${name}` : `        |> andThen (\\_ -> write ${literal(path)} ${name})`,
    ]),
    '        |> mapErr (\\_ -> "the files could not be written")',
    '        |> andThen (\\_ -> look "1280x800")',
    '        |> andThen (\\wide -> look "400x800" |> map (\\narrow -> wide ++ "\\n\\n" ++ narrow))',
    "",
    "",
    ...files.flatMap(([, name, text]) => [`${name} : String`, `${name} =`, `    ${literal(text)}`, "", ""]),
  ]);

const script = {
  goals: [
    {
      goal: "deploy status page",
      planner: [
        {
          reply: [
            "Looking at the project first.",
            "",
            ...program(["", "", "main : Task String String", "main =", '    read "README.md"', '        |> mapErr (\\_ -> "the project has no README")']),
          ],
          input: 4800,
          output: 90,
        },
        {
          reply: [
            "One agent can do this alone: it is one page with its design record.",
            "",
            "```json",
            ...JSON.stringify(
              {
                target: "project",
                tasks: [
                  {
                    title: "Deploy status page",
                    brief: "Design and build the deploy status page in status/index.html with its DESIGN.md, following the design workflow",
                  },
                ],
              },
              null,
              2,
            ).split("\n"),
            "```",
          ],
          input: 5200,
          output: 120,
        },
      ],
      parts: [
        {
          part: "deploy status page",
          turns: [
            {
              reply: [
                "Product and context: taxonomy's deploy status page, for its developers checking mid-task whether a branch reached staging or why production changed, often at half a laptop's width. Mode: operate; success is knowing in two seconds what is live where, what runs and what failed.",
                "",
                "Directions:",
                "1. A dashboard of KPI cards (Vercel's overview, admin templates): a big number per environment, the deploys below. Gives up density; the list falls below the fold.",
                "2. A quiet tool page in Carbon g100 (Vercel's deployments list, VS Code's Problems panel, Carbon's data table at sm): one line of facts per environment, a dense table, then rollbacks. Gives up drama.",
                "3. A timeline (GitHub's deployments log): deploys in time order. Gives up the state per environment.",
                "",
                "I pick 2: the people here operate, and a line of facts over a table answers \"what is live where\" faster than cards or a timeline. Reading the workflow and Carbon skills and the design data first.",
                "",
                ...reading,
              ],
              input: 9400,
              output: 610,
            },
            {
              reply: [
                "The data agrees: a developer tool reads as a data-dense dashboard, and status must not rest on colour alone. DESIGN.md first, then a first cut of the page, critiqued at a laptop width and a narrow one.",
                "",
                ...critiqued("before", [
                  ["DESIGN.md", "design", read("DESIGN.md")],
                  ["status/index.html", "page", read("before.html")],
                ]),
              ],
              input: 12800,
              output: 2300,
            },
            {
              reply: [
                "The critique and the shots agree: helper text at 3.0:1, sizes and spacing off the scale (11, 13 and 26 px; 9, 11, 14 and 22 px gaps), almost everything bold, the branch cut off without a tooltip, 16 px buttons, rollbacks an empty list that says nothing, and at 400 px the 900 px table makes the page scroll sideways. Fixing all of it against DESIGN.md: the scale's sizes and gaps, helper text at #a8a8a8, regular weight with semibold only for section titles, an ellipsis with the full branch in a tooltip, 32 px buttons with words, an empty state for rollbacks, a fluid table that drops author, commit, environment and duration under 600 px, and status as icon plus word.",
                "",
                ...critiqued("after", [["status/index.html", "page", read("after.html")]]),
              ],
              input: 16900,
              output: 2900,
            },
          ],
          again: [],
        },
      ],
    },
  ],
  questions: [],
};

const final = {
  reply: [
    "The deploy status page is in status/index.html, designed in DESIGN.md (direction: a quiet tool page in Carbon g100). The second critique has no must-fix or should-fix findings at 1280 and 400 px; what it cannot see from one capture, long text in other cells and the page while a deploy fails mid-way, I checked in the markup: the branch truncates with a tooltip and a failed row says Failed with its icon. The before and after shots are attached for review.",
  ],
  input: 18200,
  output: 160,
};
script.goals[0].parts[0].turns.push(final);

// A critic apart from the author, asked through design.review of the first cut at 1280 px: it calls the bold text and
// the inset intended, sees a heading that breaks a word (no measurement names it, so it stays to verify), repeats the
// measured contrast and points at nothing; then it prefers the fixed page in both orders.
const answered = (json) => ({ reply: ["```json", ...JSON.stringify(json, null, 2).split("\n"), "```"], input: 6400, output: 220 });
script.critiques = [
  { subject: "the first cut (A, B)", turns: [answered({ better: "second", why: "The fixed page reads in one pass: one heading level, statuses with icons." })] },
  { subject: "the first cut (B, A)", turns: [answered({ better: "first", why: "The fixed page, shown first here, reads in one pass." })] },
  {
    subject: "the first cut",
    turns: [
      answered({
        items: Array.from({ length: 14 }, (_, at) => ({
          id: at + 1,
          verdict: at + 1 === 2 || at + 1 === 9 ? "no_defect" : "defect",
          why: at + 1 === 2 ? "Bold status words are the point of this page." : at + 1 === 9 ? "The table runs to the pane's edges on purpose." : "It hurts reading.",
        })),
        claims: [
          { summary: "The page title breaks across two lines at narrow widths", x: 60, y: 35, check: "word_breaks" },
          { summary: "The subtitle is too dim", x: 60, y: 61, check: "contrast" },
          { summary: "Something is off far below", x: 5000, y: 5000, check: "gaps" },
        ],
      }),
    ],
  },
];

writeFileSync(join(here, "..", "design.json"), JSON.stringify(script, null, 2) + "\n");
