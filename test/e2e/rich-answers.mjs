// Rich answers (board G, docs/design/mockups/Chats.dc.html?answers=…): replayed answers in one project's
// chats, at 1440 and at 390. A table scrolls sideways inside its own frame with its numbers at the right; code has its
// language, Copy and the editor's colours; headings, lists and tasks; callouts and a quote; a `path:line` opens the
// Editor at that line, a web link opens outside, and nothing else in an agent's words is a link or HTML; a `widget`
// fence runs that widget, with Add to Home; a `suggestion` fence is a change whose Apply starts an agent in the chat's
// checkout; `chart`, `metrics` and `actions` fences are a line chart, a strip of numbers and next steps;
// the plan an agent shows with Node.plan is one list that goes on as its steps do. Replay only, scratch home. Usage: node rich-answers.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { cpSync, mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-rich-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const config = join(scratch, "config");
const env = {
  ...process.env,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: config,
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });

const before = "let query ~from ~until =\n  let resolution = Some (Time.minutes 1) in\n  fetch ~from ~until ~resolution\n";
const after = before.replace("(Time.minutes 1)", "resolution");
const retry = [
  "(* Doubles the wait after each failure *)",
  "let rec retry ~attempts ~delay fetch =",
  "  let* result = fetch () in",
  "  match result with",
  "  | Ok _ -> Lwt.return result",
  "  | Error _ when attempts > 1 ->",
  "      let* () = Lwt_unix.sleep delay in",
  "      retry ~attempts:(attempts - 1) ~delay:(delay *. 2.) fetch",
  "  | Error _ -> Lwt.return result",
].join("\n");
const states = {
  table: {
    asked: "Which hosts are in my SSH config?",
    answer: `Five hosts in \`~/.ssh/config\`. \`db-primary\` is reached through \`bastion\`.

| Host | Address | User | Port | Key |
| --- | --- | --- | --- | --- |
| \`bastion\` | bastion.example.com | ops | 22 | ~/.ssh/id_ed25519 |
| \`build-01\` | 198.51.100.24 | deploy | 22 | ~/.ssh/id_ed25519 |
| \`staging\` | staging.eu.example.net | deploy | 2222 | ~/.ssh/staging_key |
| \`db-primary\` | 203.0.113.10 | admin | 22 | via \`bastion\` |
| \`pi-kitchen\` | 192.0.2.41 | pi | 22 | — |

\`staging\` listens on 2222. \`ssh staging\` picks that up from the config, but \`rsync\` to the bare address needs \`-e 'ssh -p 2222'\`.`,
  },
  code: {
    asked: "How do I retry the fetch with backoff?",
    answer: `Wrap the call in a small recursive helper that doubles the wait after each failure:

\`\`\`ocaml
${retry}
\`\`\`

Call it as \`retry ~attempts:4 ~delay:0.5 fetch_buckets\`: four tries, waiting 0.5, 1 and 2 s between them. Then run the tests:

\`\`\`sh
dune build @runtest --force
\`\`\``,
  },
  headings: {
    asked: "What is left before the 0.2 release?",
    answer: `Three things block 0.2. The rest can follow in 0.2.1.

## Release 0.2

The build is green on main; these are what the release checklist still flags.

### Blocking

1. **Sign the macOS build.** Notarisation still fails on the CI runner.
2. **Migrate old chats** to the new ledger in \`core/chat/migration.ml\`.
3. **Keep the phone composer above the keyboard** on iOS Safari.

### Can wait

- [x] Release notes draft
- [x] Screenshots at 1440 and 390
- [ ] Store listing copy
- [ ] A changelog link in the app's About sheet`,
  },
  callout: {
    asked: "Can I push to main right now?",
    answer: `Not yet: main has been failing since 14:05.

> [!WARNING]
> \`test/e2e/home.mjs\` fails at 390 px since \`a3f9e21\`. A push now lands on a red build and blocks everyone's merges.

The rule you set for this project:

> Merge to main only after the gates pass.

> [!NOTE]
> The failing test is about the composer's height. I can look into it in a new chat.`,
  },
  inline: {
    asked: "Where is the bucket interval set?",
    answer: `In \`query\`, at src/telemetry.ml:2. It was fixed to ~~one minute~~ \`Time.minutes 1\`; now the caller passes \`~resolution\`, which comes from **Telemetry resolution** in the project settings.

The setting is read once per request in \`src/settings.ml:112\`, so a change applies from the next refresh. *Buckets finer than 10 s are merged* on the server; the reasons are in the [telemetry service docs](https://example.com/docs/telemetry/resolution).`,
  },
  hostile: {
    asked: "What does the hostile page say?",
    answer: `<img src=x onerror="window.owned=1"><script>window.owned=1</script> and [run me](javascript:window.owned=1), [data](data:text/html,x), [secrets](../../etc/passwd:3), \`/etc/ssh/keys:1\` and ../../etc/passwd:3.

\`\`\`suggestion ../outside.ml
let owned = 1
\`\`\``,
  },
  widget: {
    asked: "Can you show the break timer in this chat?",
    answer: "Here's Eye Break, running:\n\n```widget EyeBreak\n```\n\nIt keeps running while this chat is open. Add it to Home to keep it after you close the chat.",
  },
  suggestion: {
    asked: "Can the query use the configured resolution?",
    answer: `Yes. One line in \`src/telemetry.ml\` still fixes it to a minute:

\`\`\`suggestion src/telemetry.ml
-  let resolution = Some (Time.minutes 1) in
+  let resolution = Some resolution in
\`\`\`

Apply starts an agent that makes the change on this chat's branch and shows it under **Changes** to accept.`,
  },
};
states.fix = {
  asked: "Is there an unclear error message in src/cli.ml?",
  answer: `Yes. When a file will not open, the message has a stray space and hides **why**.

\`\`\`before
$ sqlgg schema.sql
cannot open file : schema.sql
\`\`\`
\`\`\`after
$ sqlgg schema.sql
cannot open file schema.sql: No such file or directory
\`\`\`

\`\`\`suggestion src/cli.ml:416
-    | f -> (try Unix.realpath f with Unix.Unix_error _ -> fatal "cannot open file : %s" f)
+    | f -> (try Unix.realpath f with Unix.Unix_error (error, _, _) -> fatal "cannot open file %s: %s" f (Unix.error_message error))
\`\`\`
\`\`\`also src/main.ml:217 Same stray space
| None -> Error.log "cannot open file : %s" filename; f None
\`\`\`

> [!CHECKED]
> No test expects the old text. Not built yet.`,
};
states.chart = {
  asked: "Show me checkout latency for the last hour",
  answer: `p95 crossed the 500 ms SLO at 14:10 and has stayed above it; p50 rose with it, so every order got slower, not a few.

\`\`\`chart Checkout latency · ms, last hour
time, p95, p50
13:25, 300, 120
13:35, 295, 118
13:45, 305, 122
13:55, 315, 124
14:05, 320, 125
14:10, 760, 310
14:15, 740, 290
14:25, 690, 270
limit SLO 500
\`\`\`

Before 14:10 both lines were flat, so this is a step, not traffic: requests per second did not change.`,
};
states.metrics = {
  asked: "How is checkout doing right now?",
  answer: `Slower than usual and failing more since 14:10. The database has room, so it is not load.

\`\`\`metrics From Grafana · Prometheus, last 5 min
p95 latency | 760 ms | +18% worse vs last hour
Errors | 27.7/s | +4.1× worse vs last hour
DB saturation | 61% | of capacity
\`\`\``,
};
states.actions = {
  asked: "Is the fix ready?",
  answer: `Yes. The configured resolution is in \`src/telemetry.ml\`. Your call:

\`\`\`actions
apply
run tests
open src/telemetry.ml:2
rm -rf /
\`\`\``,
};
const planning = {
  asked: "Fix the N+1 in OrderSummary",
  steps: ["Read `src/telemetry.ml` and its tests", "Batch the price lookups", "Run the tests"],
  answer: "Done. One query for a whole order now.",
};
const showing = (...states) => ["", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "import Node", "", "", "main : Task String String", "main =", `    Node.plan { steps = [ ${states.map((state, at) => `Node.${state} ${JSON.stringify(planning.steps[at])}`).join(", ")} ] }`, '        |> mapErr (\\_ -> "no plan")', '        |> map (\\_ -> "shown")', "```"].join("\n");
const tested = { asked: "Run the tests.", answer: "All 12 pass." };
const request = "Apply this suggested change to src/telemetry.ml:\n\n```diff\n-  let resolution = Some (Time.minutes 1) in\n+  let resolution = Some resolution in\n```";
const brief = "Use the configured resolution";
const done = "The query uses the configured resolution now.";
const elm = (said, lines) => [said, "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", ...lines, "```"];
const replay = join(scratch, "replay.json");
writeFileSync(
  replay,
  JSON.stringify({
    questions: [...Object.values(states), tested].map(({ asked, answer }) => ({ question: asked, turns: [{ reply: answer }, { reply: answer }, { reply: answer }] })).concat({
      question: planning.asked,
      turns: [
        { reply: showing("Doing", "Todo", "Todo") },
        { reply: showing("Done", "Doing", "Todo") },
        { reply: showing("Done", "Done", "Doing"), wait: 8 },
        { reply: showing("Done", "Done", "Done") },
        { reply: planning.answer },
      ],
    }),
    goals: [
      {
        goal: request,
        planner: [
          { reply: elm("Reading the query.", ['    read "src/telemetry.ml"', '        |> mapErr (\\_ -> "unreadable")']) },
          { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Configured resolution", brief }] }), "```"] },
        ],
        parts: [
          {
            part: brief,
            turns: [
              { reply: elm("Writing the line.", [`    write "src/telemetry.ml" ${JSON.stringify(after)}`, '        |> mapErr (\\_ -> "not written")', '        |> map (\\_ -> "written")']) },
              { reply: [done] },
            ],
          },
        ],
      },
    ],
  }),
);

const project = join(scratch, "alpha");
mkdirSync(join(project, "src"), { recursive: true });
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(project, "src/telemetry.ml"), before);
writeFileSync(join(project, "src/settings.ml"), Array.from({ length: 140 }, (_, at) => `let setting_${at + 1} = ${at + 1}`).join("\n") + "\n");
git("add", ".");
git("commit", "-m", "Fixture");
for (const folder of [project, join(home, "launcher")]) {
  mkdirSync(join(folder, ".teaide"), { recursive: true, mode: 0o700 });
  writeFileSync(join(folder, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
}
mkdirSync(join(config, "widgets"), { recursive: true });
cpSync(join(root, "examples/apps/eye-break"), join(config, "widgets/eye-break"), { recursive: true });

let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail !== "" && !ok ? " — " + detail : ""}`);
};
let browser;
let page;
try {
  const address = new URL(JSON.parse(invoke(["open", project, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce", permissions: ["clipboard-read", "clipboard-write"] });
  page = await context.newPage();
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator(".hs-dock").waitFor({ state: "detached", timeout: 5000 }).catch(() => {});

  const answered = (where) => where.locator(".ch-thread .ch-agent .w-markdown").first();
  const styled = (locator, ...names) => locator.evaluate((element, names) => names.map((name) => getComputedStyle(element)[name]), names);
  const shoot = async (where, name) => {
    if (!screenshots) return;
    mkdirSync(screenshots, { recursive: true });
    await where.screenshot({ path: join(screenshots, name + ".png"), animations: "disabled" });
  };
  const ask = async (name) => {
    await page.getByRole("button", { name: "New chat in alpha", exact: true }).click();
    await page.locator("#ch-say").fill(states[name].asked);
    await page.locator("#ch-say").press("Enter");
    await answered(page).waitFor({ timeout: 60000 });
    await page.locator(".ch-you").filter({ hasText: states[name].asked }).first().waitFor({ timeout: 10000 });
    await page.mouse.move(700, 100);
  };

  await ask("table");
  check("prose is 15/24", (await styled(answered(page).locator("p").first(), "fontSize", "lineHeight")).join() === "15px,24px");
  await page.getByRole("button", { name: "Not now", exact: true }).click();
  const table = answered(page).locator(".ra-table");
  check("a table is a region with its own frame", (await styled(table, "borderTopLeftRadius", "borderTopWidth", "overflowX")).join() === "8px,1px,auto");
  check(
    "its rows are 40 px, its header a band in 600 weight, and its cells do not wrap",
    (await table.locator("tr").evaluateAll((rows) => rows.every((row) => Math.abs(row.getBoundingClientRect().height - 40) <= 1))) && (await styled(table.locator("th").first(), "fontWeight", "whiteSpace")).join() === "600,nowrap",
    JSON.stringify(await table.locator("tr").evaluateAll((rows) => rows.map((row) => row.getBoundingClientRect().height))),
  );
  check(
    "ports stand at the right in Plex Mono, users in Plex Sans",
    (await styled(table.locator("tbody tr").first().locator("td").nth(3), "textAlign", "fontFamily")).join().match(/^end,.*Mono/) !== null && !(await styled(table.locator("tbody tr").first().locator("td").nth(2), "fontFamily"))[0].includes("Mono"),
  );
  await shoot(page, "table-1440");

  await ask("code");
  const code = answered(page).locator(".ra-code");
  await code.nth(1).waitFor({ timeout: 20000 });
  check("code names its language", (await code.locator(".ra-label").allInnerTexts()).join() === "OCaml,Shell", (await code.locator(".ra-label").allInnerTexts()).join());
  check("the code is whole", (await code.first().locator("pre").innerText()).trim() === retry);
  const colours = await code.first().locator("x-code span").evaluateAll((spans) => new Set(spans.map((span) => getComputedStyle(span).color)).size);
  check("and coloured by the editor's tokens", colours >= 4, String(colours));
  await shoot(page, "code-1440");
  await code.first().getByRole("button", { name: "Copy the code" }).click();
  check("Copy puts the code on the clipboard and says so", (await page.evaluate(() => navigator.clipboard.readText())) === retry && (await code.first().locator(".hs-copied-word").isVisible()));

  await ask("headings");
  const body = answered(page);
  check("## is 20/28 and ### is 16/24 in 600", (await styled(body.locator("h3"), "fontSize", "lineHeight")).join() === "20px,28px" && (await styled(body.locator("h4").first(), "fontSize", "lineHeight", "fontWeight")).join() === "16px,24px,600");
  const gaps = await body.evaluate((element) => {
    const box = (each) => each.getBoundingClientRect();
    const title = element.querySelector("h3");
    return [box(title).top - box(title.previousElementSibling).bottom, box(title.nextElementSibling).top - box(title).bottom].map(Math.round).join();
  });
  check("24 px above a section and 8 px under its heading", gaps === "24,8", gaps);
  check("done tasks say so", (await body.locator('[data-task="done"]').count()) === 2 && (await body.locator('[data-task="done"]').first().innerText()).includes("Done:"));
  await shoot(page, "headings-1440");

  await ask("callout");
  const callouts = answered(page).locator(".ra-callout");
  check("the alerts are callouts and the quote stays a quote", (await callouts.locator(".ra-callout-label").allInnerTexts()).join() === "Warning,Note" && (await answered(page).locator("blockquote").innerText()) === "Merge to main only after the gates pass.");
  check("a callout is 14/20", (await styled(callouts.first().locator("p"), "fontSize", "lineHeight")).join() === "14px,20px");
  const apart = await answered(page).evaluate((element) => [...element.children].slice(1).map((each) => Math.round(each.getBoundingClientRect().top - each.previousElementSibling.getBoundingClientRect().bottom)));
  check("its blocks stand 16 px apart", apart.every((gap) => gap === 16), apart.join());
  await shoot(page, "callout-1440");

  await ask("hostile");
  const hostile = answered(page);
  check(
    "raw HTML stays text, and only http links and places in the project are links",
    (await hostile.locator("img, script, a, .ra-link").count()) === 0 && (await page.evaluate(() => window.owned)) === undefined && (await hostile.innerText()).includes("<script>window.owned=1</script>"),
    await hostile.innerHTML(),
  );
  check("a change outside the project has no Apply", (await hostile.locator(".ra-change").count()) === 1 && (await hostile.getByRole("button", { name: "Apply" }).count()) === 0);

  await ask("widget");
  const live = answered(page).getByRole("region", { name: "Eye Break, a live widget" });
  await live.waitFor({ timeout: 20000 });
  check("a widget fence runs the widget in its frame", (await live.locator("x-surface").innerText()).trim() !== "" && (await live.locator(".ch-widget-header").innerText()).includes("Eye Break · live widget"));
  await shoot(page, "widget-1440");
  await live.getByRole("button", { name: "Add to Home" }).click();
  await live.getByRole("button", { name: "On Home" }).waitFor({ timeout: 10000 });
  check("Add to Home puts it there", true);
  await live.getByRole("button", { name: "On Home" }).click();
  await live.getByRole("button", { name: "Add to Home" }).waitFor({ timeout: 10000 });

  await ask("inline");
  const links = answered(page);
  const web = links.locator("a");
  check("a web link opens outside, underlined, with the launch icon", (await web.getAttribute("rel")) === "noopener noreferrer" && (await web.getAttribute("href")) === "https://example.com/docs/telemetry/resolution" && (await web.locator("x-icon svg").count()) === 1);
  await shoot(page, "inline-1440");
  await links.getByRole("button", { name: "src/settings.ml:112" }).click();
  await page.locator(".cm-line", { hasText: /^let setting_112 = 112$/ }).waitFor({ timeout: 20000 });
  check("a path:line opens the Editor at that line", await page.locator(".cm-line", { hasText: /^let setting_112 = 112$/ }).isVisible());
  await shoot(page, "inline-opened-1440");
  await page.getByRole("button", { name: "Back to chat" }).click();

  await ask("fix");
  const fix = answered(page);
  await fix.locator(".ra-side").nth(1).waitFor({ timeout: 20000 });
  const sides = await fix.locator(".ra-side").evaluateAll((all) => all.map((side) => ({ left: side.getBoundingClientRect().left, marks: [...side.querySelectorAll("mark")].map((mark) => mark.textContent).join("") })));
  check("before and after stand side by side, with what differs marked", sides.length === 2 && sides[0].left < sides[1].left && sides[0].marks === ":" && sides[1].marks === ": No such file or directory", JSON.stringify(sides));
  const lines = fix.locator(".ra-lines");
  check(
    "a long line wraps inside the change, with its number and only the words that differ marked",
    (await lines.evaluate((element) => element.scrollWidth <= element.clientWidth)) && (await fix.locator(".ra-number").allInnerTexts()).join() === "416,416" && (await fix.locator('[data-line="added"] mark').allInnerTexts()).join("") === "(error, _, _)%s(Unix.error_message error)",
    JSON.stringify(await fix.locator("[data-line] mark").allInnerTexts()),
  );
  const tints = await fix.locator('[data-line="removed"] x-code span').evaluateAll((all) => Object.fromEntries(all.map((each) => [each.textContent, getComputedStyle(each).color])));
  check("OCaml's modules, calls, control words and strings have their own colours", new Set([tints.Unix, tints.realpath, tints.try, tints.f]).size === 4 && tints.Unix === tints.Unix_error, JSON.stringify(tints));
  check("the answer's first Apply is its one primary button", (await fix.locator(".hs-primary").allInnerTexts()).join() === "Apply" && (await fix.getByRole("button", { name: "Fix this too" }).count()) === 1);
  await shoot(page, "fix-1440");

  await ask("suggestion");
  const change = answered(page).locator(".ra-change");
  check(
    "a suggestion is a change with its counts and the words that differ",
    (await change.locator(".ra-counts").innerText()).replace(/\s+/g, " ") === "+1 −1" && (await change.locator("li").first().locator("mark").allInnerTexts()).join("") === "(Time.minutes 1)" && (await change.locator("li").nth(1).locator("mark").allInnerTexts()).join("") === "resolution",
    JSON.stringify(await change.locator("mark").allInnerTexts()),
  );
  check("an answer with an Apply has no Do it beside it", (await page.locator(".ch-main").getByRole("button", { name: "Do it", exact: true }).count()) === 0);
  await shoot(page, "suggestion-1440");

  await ask("chart");
  const chart = answered(page).locator(".ra-chart");
  await chart.locator("svg path.line").nth(1).waitFor({ timeout: 20000 });
  const drawn = await chart.evaluate((figure) => ({
    legend: [...figure.querySelectorAll(".ra-legend > span")].map((each) => each.textContent).join(),
    swatches: [...figure.querySelectorAll(".ra-legend i:not([data-dash])")].map((each) => getComputedStyle(each).backgroundColor),
    tools: figure.querySelectorAll(".cds--cc--toolbar button, .cds--cc--toolbar .toolbar-control").length,
    lines: [...figure.querySelectorAll("svg path.line")].map((each) => getComputedStyle(each).stroke),
    limits: figure.querySelectorAll("svg line.threshold-line").length,
    own: [...figure.querySelectorAll(".cds--cc--legend")].filter((each) => each.getBoundingClientRect().height > 0).length,
  }));
  check("a chart draws its lines in the legend's colours, with its limit", drawn.legend === "p95,p50,SLO 500" && drawn.swatches.length === 2 && new Set(drawn.swatches).size === 2 && drawn.swatches.join() === drawn.lines.join() && drawn.limits === 1 && drawn.own === 0 && drawn.tools === 0, JSON.stringify(drawn));
  await shoot(page, "chart-1440");

  await ask("metrics");
  const metrics = answered(page).locator(".ra-metric");
  check("metrics are a strip of three, the number at 28/36 light", (await metrics.count()) === 3 && (await styled(metrics.first().locator(".ra-metric-value"), "fontSize", "lineHeight", "fontWeight")).join() === "28px,36px,300" && new Set(await metrics.evaluateAll((all) => all.map((each) => each.getBoundingClientRect().top))).size === 1);
  check("a change says its way and its news, and where the numbers are from", (await answered(page).locator('[data-news="worse"]').count()) === 2 && (await answered(page).locator(".ra-source").innerText()) === "From Grafana · Prometheus, last 5 min");
  await shoot(page, "metrics-1440");

  await ask("actions");
  const steps = answered(page).getByRole("group", { name: "Next steps" });
  await steps.locator("button").nth(2).waitFor().catch(() => {});
  check("next steps are three buttons from the fixed set, one primary", (await steps.locator("button").allInnerTexts()).map((words) => words.trim()).join() === "Make this change,Run tests,Open in Editor" && (await steps.locator(".hs-primary").allInnerTexts()).join() === "Make this change");
  check("an answer with its own Apply has no Do it beside it", (await page.locator(".ch-main").getByRole("button", { name: "Do it", exact: true }).count()) === 0);
  await shoot(page, "actions-1440");
  await steps.getByRole("button", { name: "Open in Editor" }).click();
  await page.locator(".cm-line", { hasText: "Time.minutes 1" }).waitFor({ timeout: 20000 });
  check("Open in Editor opens the file", true);
  await page.getByRole("button", { name: "Back to chat" }).click();
  await steps.getByRole("button", { name: "Run tests" }).click();
  await page.locator(".ch-thread").getByText(tested.answer).waitFor({ timeout: 60000 });
  check("Run tests asks the chat's agent, in the person's name", (await page.locator(".ch-you").last().innerText()).includes(tested.asked));

  await page.getByRole("button", { name: "New chat in alpha", exact: true }).click();
  await page.locator("#ch-say").fill(planning.asked);
  await page.locator("#ch-say").press("Enter");
  const plan = page.locator(".ch-thread").getByRole("list", { name: "Plan" });
  const stages = () => plan.locator("li").evaluateAll((all) => all.map((each) => each.dataset.stage).join());
  await plan.locator('li:nth-child(2)[data-stage="running"]').waitFor({ timeout: 60000 });
  check("a plan shows what is done, what runs and what is left", (await stages()) === "finished,running,waiting" && (await plan.count()) === 1, await stages());
  check("its steps start at the frame's own edge", await plan.evaluate((list) => list.querySelector("li").getBoundingClientRect().left - list.getBoundingClientRect().left <= 1 && list.querySelector(".hs-glyph").getBoundingClientRect().left - list.getBoundingClientRect().left <= 18));
  const times = await plan.locator(".ra-step-time").allInnerTexts();
  check("with the time each step took or takes", /^\d+:\d\d$/.test(times[0]) && /^\d+:\d\d$/.test(times[1]) && times[2] === "", times.join());
  await page.waitForTimeout(1600);
  check("and the running one counts on", (await plan.locator(".ra-step-time").nth(1).innerText()) !== times[1]);
  await shoot(page, "steps-1440");
  await page.locator(".ch-thread").getByText(planning.answer).waitFor({ timeout: 60000 });
  check("at the end every step is done, in the same list", (await stages()) === "finished,finished,finished" && (await plan.count()) === 1, await stages());

  const phone = await context.newPage();
  phone.on("pageerror", (error) => errors.push(String(error)));
  await phone.setViewportSize({ width: 390, height: 844 });
  await phone.goto(address.href);
  await phone.locator('[data-dock="view:threads"]:visible').first().click();
  for (const name of ["table", "code", "headings", "callout", "inline", "widget", "suggestion", "fix", "chart", "metrics", "actions"]) {
    const back = phone.locator(".ch-list-back:visible, .ch-back:visible").first();
    if (await back.count()) await back.click();
    await phone.locator(".ch-row[data-chat]").filter({ hasText: states[name].asked }).first().click();
    await phone.locator(".ch-you").filter({ hasText: states[name].asked }).first().waitFor({ timeout: 20000 });
    await answered(phone).waitFor({ timeout: 20000 });
    await phone.waitForTimeout(400);
    const wide = await phone.evaluate(() => {
      const column = document.querySelector(".ch-agent .w-markdown").getBoundingClientRect();
      const frames = [...document.querySelectorAll(".ch-agent .w-markdown > *")].filter((each) => each.getBoundingClientRect().right > column.right + 1);
      return { page: document.documentElement.scrollWidth, column: Math.round(column.right), frames: frames.length };
    });
    check(`${name} fits a 390 px screen`, wide.page <= 390 && wide.column <= 390 && wide.frames === 0, JSON.stringify(wide));
    if (name === "table") check("the wide table scrolls inside its frame", await phone.locator(".ra-table").evaluate((element) => element.scrollWidth > element.clientWidth));
    if (name === "code") check("Copy is 44 px on a phone", (await phone.locator(".ra-copy").first().boundingBox()).height >= 44);
    if (name === "metrics") check("metrics stand under each other on a phone", new Set(await phone.locator(".ra-metric").evaluateAll((all) => all.map((each) => each.getBoundingClientRect().left))).size === 1);
    if (name === "actions") check("next steps are 44 px on a phone", (await phone.locator(".ra-next button").evaluateAll((all) => all.every((each) => each.getBoundingClientRect().height >= 44))));
    if (name === "chart") await phone.locator(".ra-chart svg path.line").nth(1).waitFor({ timeout: 20000 });
    await shoot(phone, name + "-390");
  }
  await phone.locator(".ch-list-back:visible, .ch-back:visible").first().click();
  await phone.locator(".ch-row[data-chat]").filter({ hasText: planning.asked }).first().click();
  await phone.locator(".ra-plan li").nth(2).waitFor({ timeout: 20000 });
  check("a plan fits a 390 px screen", await phone.evaluate(() => document.documentElement.scrollWidth <= 390 && document.querySelector(".ra-plan").getBoundingClientRect().right <= 390));
  await shoot(phone, "steps-390");
  await phone.close();

  await page.locator(".ch-row[data-chat]").filter({ hasText: states.suggestion.asked }).first().click();
  await change.getByRole("button", { name: "Apply" }).click();
  await page.locator(".ch-thread").getByText(done).waitFor({ timeout: 60000 });
  check("Apply starts an agent that makes the change in the chat's checkout", readFileSync(join(project, "src/telemetry.ml"), "utf8") === after);
  check("the person's bubble says what was applied, not the diff", (await page.locator(".ch-you").last().innerText()).includes("Apply the change to src/telemetry.ml") && !(await page.locator(".ch-main").innerText()).includes("```"));
  await shoot(page, "applied-1440");
  await page.locator(".ch-row[data-chat]").filter({ hasText: states.fix.asked }).first().click();
  await page.getByRole("button", { name: "Fix this too" }).click();
  await page.locator(".ch-you").filter({ hasText: "Fix the same in src/main.ml:217" }).waitFor({ timeout: 20000 });
  check("Fix this too asks for that place, in one short line", !(await page.locator(".ch-you").last().innerText()).includes("filename"));
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
  if (page) console.log("thread: " + (await page.locator(".ch-main").innerText().catch(() => "")).slice(0, 1500));
  if (page && screenshots) await page.screenshot({ path: join(screenshots, "failed.png") }).catch(() => {});
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "rich-answers: all passed" : `rich-answers: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
