// The widget maker on a sqlgg-like project, on the replay provider (demo/agents/sqlgg.json, no tokens): it makes a
// query tester and a regression board from the person's words over typed integration answers, runs each once against
// the live integrations (the board's first cut shows its empty state on first data and goes back to the model),
// shoots each at a dock's and a tab's size, critiques the shots, fixes what the critique found (the query tester's
// first cut) and keeps the best version, and says "Checked: no must-fix findings". Then the person runs both widgets:
// the query tester answers cli.exe's signature, parameters, row type and errors with line numbers (another command
// asks its own card, and the board is made while that card waits: a waiting card holds no widget back); the board compares
// test/*.sql through cli.exe -gen xml with test/out/*.xml and shows a diff. The change-impact widget is made last.
// Usage: node maker.mjs [build dir] [gallery dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { probe } from "./geometry-probe.mjs";
import { makeSqlgg } from "./fixtures/sqlgg.mjs";
import { classicIde } from "./chrome.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const gallery = process.argv[3];
if (gallery) mkdirSync(gallery, { recursive: true });
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const mod = process.platform === "darwin" ? "Meta" : "Control";

const project = mkdtempSync(join(tmpdir(), "teaide-maker-"));
makeSqlgg(project);
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/sqlgg.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ budget: 2000000 }));
const catalog = JSON.parse(execFileSync(join(build, "integrations/teaide_mcp.exe"), ["catalog"], { encoding: "utf8" }));
for (const entry of catalog.integrations) entry.use = entry.name === "terminal" ? "live" : ["workspace", "git"].includes(entry.name) ? entry.use : "off";
writeFileSync(join(project, ".teaide/integrations.json"), JSON.stringify(catalog, null, 2));
const config = process.env.TEAIDE_CONFIG;
const widgetFile = (name) => join(config, `widgets/${name}.elm`);

const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);
const received = () =>
  existsSync(join(project, ".teaide/replay/received.jsonl"))
    ? readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: process.env,
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
page.on("pageerror", (error) => errors.push(String(error)));
await page.goto(classicIde(url));
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((wait) => setTimeout(wait, 250));
  }
};
const conversation = () => page.evaluate(() => document.querySelector('#canvas[data-view="agent"]')?.innerText ?? "");
const send = (kind, payload) =>
  page.evaluate(
    async ({ kind, payload }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      socket.send(JSON.stringify({ kind, payload }));
      await new Promise((later) => setTimeout(later, 300));
      socket.close();
    },
    { kind, payload },
  );
const stepsOf = (agent) => logged("agent.step").filter((event) => event.payload.agent === agent).map((event) => event.payload.description);
const agentOf = (goal) => logged("agent.spawned").filter((event) => event.payload.goal === goal).at(-1)?.payload.agent;

// Makes one widget from the person's words in a new chat and keeps it; answers what the maker did.
const made = async (words, name, first) => {
  if (first) {
    check("a project opens on the start prompt", await settled(() => !!document.querySelector('#canvas[data-view="start"] .sp-field'), null, 120000));
    await page.locator("#canvas .sp-field").click();
  } else {
    await page.locator("#canvas .wb-composer-field").click();
    await page.keyboard.press(`${mod}+n`);
  }
  const before = logged("goal.created").length;
  await page.keyboard.type(words);
  await page.keyboard.press("Enter");
  const goal = await until(() => logged("goal.created")[before]?.payload.goal, 30000);
  const asked = await until(() => logged("decision.asked").find((event) => logged("agent.spawned").some((spawned) => spawned.payload.goal === goal && spawned.payload.agent === event.payload.agent)), 240000);
  check(`the maker asks to keep ${name}`, !!asked, JSON.stringify(stepsOf(agentOf(goal))));
  const shown = await settled(() => !!document.querySelector('#canvas .wb-ruling[data-ruling="Keep"]'), null, 20000);
  if (gallery) await page.screenshot({ path: join(gallery, `maker-${name}-asked.png`) });
  if (shown) await page.locator('#canvas .wb-ruling[data-ruling="Keep"]').click();
  else if (asked) await send("decision.answer", { decision: asked.payload.decision, choice: "Keep" });
  check(`${name} is kept in the person's own TeaIDE`, !!(await until(() => logged("goal.ended").some((event) => event.payload.goal === goal), 30000)) && existsSync(widgetFile(name)));
  return { goal, agent: agentOf(goal), question: asked?.payload.question ?? "", steps: stepsOf(agentOf(goal)) };
};

// Opens a widget on its own page, as the self-review shot it.
const opened = async (name, width, height) => {
  const shown = await browser.newPage({ viewport: { width, height } });
  shown.on("pageerror", (error) => errors.push(String(error)));
  await shown.goto(`${classicIde(url)}&arrangement=mobile#/screen/${name}`);
  await shown.waitForTimeout(1500);
  return shown;
};
const consented = async (count) => {
  const asked = await until(() => logged("consent.asked")[count - 1], 30000);
  if (asked) await send("consent.answer", { consent: asked.payload.consent, grant: "always" });
  return asked;
};

// 1. The query tester
const tester = await made(
  "Make a query tester: SQL on the left; on the right, _build/default/src/cli.exe output with -gen caml|cxx|java|xml and -dialect mysql|postgresql|sqlite|tidb, showing signature, params, row type, and errors with line numbers",
  "QueryTester",
  true,
);
check("the query tester is tried with live data", tester.steps.some((step) => /^Tried QueryTester with live data/.test(step)), JSON.stringify(tester.steps));
check(
  "its first cut fails the self-review at a dock's and a tab's size and goes back to the model",
  tester.steps.some((step) => /^Checked QueryTester at a dock's and a tab's size: \d+ must fix, \d+ should fix$/.test(step) && !/: 0 must fix, 0 should fix/.test(step)) &&
    tester.steps.some((step) => /^Fixing what the check found in QueryTester/.test(step)),
  JSON.stringify(tester.steps),
);
check(
  "a critic apart from the maker dismisses one measured finding and sees one more, kept to verify",
  tester.steps.includes("A critic apart from the maker looked at QueryTester: 1 measured finding is no defect, 1 more seen, to verify"),
  JSON.stringify(tester.steps),
);
check("the critic's own prompt is a fresh checklist with the shots", /^1\. \[/m.test(received().find((turn) => turn.cue === "critic: the widget QueryTester, round 0")?.prompt ?? "") && !/You write widgets/.test(received().find((turn) => turn.cue === "critic: the widget QueryTester, round 0")?.system ?? "You write widgets"));
check("its fix passes the check again", tester.steps.some((step) => /^Checked QueryTester at a dock's and a tab's size again \(round 1\): no must-fix findings$/.test(step)), JSON.stringify(tester.steps));
check("the maker says it checked it before it is kept", /Checked: no must-fix findings/.test(tester.question), tester.question);
const testerShots = logged("design.shot").filter((event) => event.payload.agent === tester.agent);
check(
  "the self-review shots are the agent's, at 288 and 960 px, two rounds",
  ["self-review 0", "self-review 1"].every((label) => [288, 960].every((width) => testerShots.some((event) => event.payload.label === label && event.payload.width === width))),
  JSON.stringify(testerShots.map((event) => event.payload)),
);
const shotStyles = testerShots.map((event) => join(project, ".teaide/design/shots", `${event.payload.shot}.styles.json`)).filter((file) => existsSync(file));
check(
  "the self-review shoots the widget alone, with no shell header around it",
  shotStyles.length > 0 && shotStyles.every((file) => !/cds-header|#mobile/.test(readFileSync(file, "utf8"))),
  `${shotStyles.length} styles files`,
);
const fixPrompt = received().filter((turn) => turn.cue.startsWith("widget: A query tester"))[1]?.last ?? "";
check("the fix round gets the findings that stand, what the critic saw, and the shots", /a critic apart from you kept them/.test(fixPrompt) && /\[verify\] word_breaks: Seen, not measured/.test(fixPrompt) && /<teaide-shot id="sh\d+-288x720"\/>/.test(fixPrompt) && /<teaide-shot id="sh\d+-960x720"\/>/.test(fixPrompt), fixPrompt.slice(0, 600));
const testerPrompt = received().find((turn) => turn.cue.startsWith("widget: A query tester"))?.system ?? "";
check("the maker's prompt carries the typed Terminal answers and the project-widgets skill", /runCommandOnce : Encode.Value -> \(Feed RunCommand -> msg\) -> Cmd msg/.test(testerPrompt) && /type alias RunCommand =/.test(testerPrompt) && /<skill name="project-widgets"/.test(testerPrompt) && !/decodeRunCommand/.test(testerPrompt), testerPrompt.slice(0, 200));
check("the kept query tester is the fixed one", !readFileSync(widgetFile("QueryTester"), "utf8").includes('"Cardinality"'));

const testerPage = await opened("QueryTester", 1280, 800);
await testerPage.getByText("Run cli.exe", { exact: true }).click();
const waiting = await until(() => testerPage.evaluate(() => !!document.querySelector('.wb-waiting-for-you cds-inline-notification[title="Waiting for your yes"]') || null), 30000);
check("while its call waits for consent the widget says it waits for the person, with the way to the card", !!waiting && (await testerPage.locator(".wb-waiting-for-you .wb-waiting-open").count()) === 1);
check("running cli.exe is a call that changes something on its card", logged("consent.asked")[0]?.payload.reach?.tag === "changes", JSON.stringify(logged("consent.asked")[0]?.payload ?? null).slice(0, 300));
check("running cli.exe asks the person once", !!(await consented(1)));
check("once answered the widget no longer says it waits", !!(await until(() => testerPage.evaluate(() => !document.querySelector(".wb-waiting-for-you") || null), 15000)));
const answered = await until(() => testerPage.evaluate(() => document.body.innerText).then((text) => (/user_by_email/.test(text) && /exit 0/.test(text) ? text : null)), 30000);
check("the query tester shows the query's signature, parameters and row type", !!answered && /email : Text/.test(answered) && /id : Int, name : Text/.test(answered) && /user_by_email : T\.t -> email:string/.test(answered), (answered ?? (await testerPage.evaluate(() => document.body.innerText))).slice(0, 800));
await testerPage.getByText("mysql", { exact: true }).first().click().catch(() => {});
await testerPage.locator(".cm-content").first().click();
await testerPage.keyboard.press(`${mod}+a`);
await testerPage.keyboard.type("-- @add_user\nINSERT INTO users (name) VALUES (@name) RETURNING id;\n-- @broken\nSELECT name users;");
await testerPage.keyboard.press(`${mod}+s`);
const rerun = await until(() => logged("consent.asked")[1], 30000);
check("another command asks again: Always frees only the command the card showed", !!rerun && rerun.payload.asker.value === "QueryTester" && /RETURNING id/.test(rerun.payload.call.arguments.command), JSON.stringify(rerun?.payload ?? null).slice(0, 300));

// D85: the call's command wraps inside its card at every width: the queue's dialog at 1440, the phone's page at 390 and 320
for (const width of [1440, 390, 320]) {
  const shown = await browser.newPage({ viewport: { width, height: 900 } });
  shown.on("pageerror", (error) => errors.push(String(error)));
  if (width === 1440) {
    await shown.goto(classicIde(url));
    await shown.locator("#queue-action").click({ timeout: 60000 });
  } else await shown.goto(`${classicIde(url)}&arrangement=mobile#/item/consent:${rerun?.payload.consent}`);
  const drawn = await shown.waitForFunction(() => /RETURNING id/.test(document.querySelector(".consent-command")?.innerText ?? ""), null, { timeout: 30000 }).then(() => true, () => false);
  const box = await shown.evaluate(() => {
    const command = document.querySelector(".consent-command");
    const card = command?.closest(".consent-arguments");
    if (!command || !card) return null;
    const inner = command.getBoundingClientRect();
    const outer = card.getBoundingClientRect();
    return { command: [Math.round(inner.left), Math.round(inner.right)], card: [Math.round(outer.left), Math.round(outer.right)], window: innerWidth, sideways: command.scrollWidth > command.clientWidth + 1 || document.scrollingElement.scrollWidth > innerWidth };
  });
  check(`D85 at ${width}: the command shows whole on its card`, drawn, await shown.evaluate(() => document.querySelector(".consent-arguments")?.innerText.slice(0, 200) ?? "no card"));
  check(
    `D85 at ${width}: the command wraps inside the card and the card inside the screen`,
    !!box && box.command[0] >= box.card[0] && box.command[1] <= box.card[1] && box.card[0] >= 0 && box.card[1] <= box.window && !box.sideways,
    JSON.stringify(box),
  );
  const found = await shown.evaluate(probe, { pane: ".consent-arguments", inset: 0, top: 0 });
  const faults = ["clipped", "sideways"].flatMap((kind) => found[kind].map((finding) => `${kind}: ${finding}`));
  check(`D85 at ${width}: the card passes the geometry probe`, found.panes > 0 && faults.length === 0, faults.slice(0, 4).join("; "));
  await shown.close();
}

// 2. The regression board, made while the query tester's card still waits: a waiting card holds no other widget back
const board = await made("Make a regression board: test/*.sql run through cli.exe -gen xml, compared with test/out/*.xml, with pass/fail and a diff", "RegressionBoard", false);
check("the card still waited while the board was made", !logged("consent.answered").some((event) => event.payload.consent === rerun?.payload.consent));
await consented(2);
const failing = await until(() => testerPage.evaluate(() => document.body.innerText).then((text) => (/2 errors/.test(text) ? text : null)), 30000);
check("and cli.exe's errors with their line numbers", !!failing && /Line 2/.test(failing) && /RETURNING is not supported in mysql/.test(failing) && /Line 4/.test(failing) && /SELECT needs FROM/.test(failing), (failing ?? (await testerPage.evaluate(() => document.body.innerText))).slice(0, 800));
if (gallery) await testerPage.screenshot({ path: join(gallery, "maker-query-tester.png") });
await testerPage.close();
check(
  "the board's first cut shows its empty state on live data and goes back to the model",
  board.steps.some((step) => /^Tried RegressionBoard with live data: on live data, it shows its empty state: No tests/.test(step)) &&
    board.steps.some((step) => /^Writing it again, attempt 2$/.test(step)) &&
    board.steps.some((step) => step === "Tried RegressionBoard with live data: it drew their data"),
  JSON.stringify(board.steps),
);
const retryPrompt = received().filter((turn) => turn.cue.startsWith("widget: A regression board"))[1]?.last ?? "";
check("the retry tells the model what the trial saw", /shows its empty state although data came: No tests: Nothing matches tests\/\*\.sql/.test(retryPrompt), retryPrompt.slice(0, 400));
check("the board is checked with no must-fix findings", /Checked: no must-fix findings/.test(board.question), board.question);

const boardPage = await opened("RegressionBoard", 1280, 800);
check("the board lists test/*.sql before it runs", !!(await until(() => boardPage.evaluate(() => document.body.innerText).then((text) => /3 tests in test\//.test(text) && /users/.test(text) && /posts/.test(text) && /tags/.test(text)), 15000)));
await boardPage.getByText("Run all", { exact: true }).click();
check("running the board asks the person once", !!(await consented(3)));
const compared = await until(() => boardPage.evaluate(() => document.body.innerText).then((text) => (/1 passed · 2 failed/.test(text) ? text : null)), 40000);
check("the board compares each test with its expected XML", !!compared, (await boardPage.evaluate(() => document.body.innerText)).slice(0, 800));
await boardPage.getByText("posts", { exact: true }).first().click();
check("a failed test shows its diff", await boardPage.waitForFunction(() => /Diff of posts\.xml/.test(document.body.innerText) && !!document.querySelector(".cm-mergeView, .cm-merge-a, .wb-diff, .cm-editor"), null, { timeout: 15000 }).then(() => true, () => false));
if (gallery) await boardPage.screenshot({ path: join(gallery, "maker-regression-board.png") });
await boardPage.close();

// 3. The change-impact widget
const impact = await made("Make a change-impact widget: which queries' generated code changes for the current edits", "ChangeImpact", false);
check("a first cut that does not build goes back to the model", impact.steps.some((step) => /ChangeImpact did not build; the model fixes it/.test(step)) && impact.steps.some((step) => /^Tried ChangeImpact with live data: it drew their data$/.test(step)), JSON.stringify(impact.steps));
const impactPage = await opened("ChangeImpact", 1280, 800);
check("it lists the edited .sql files from git", !!(await until(() => impactPage.evaluate(() => document.body.innerText).then((text) => /test\/posts\.sql/.test(text) && /1 edited \.sql files/.test(text)), 20000)));
await impactPage.getByText("Compute impact", { exact: true }).click();
await consented(4);
check("and which queries' generated code the edits change", !!(await until(() => impactPage.evaluate(() => document.body.innerText).then((text) => /1 queries change/.test(text) && /posts_of/.test(text)), 40000)), (await impactPage.evaluate(() => document.body.innerText)).slice(0, 600));
if (gallery) await impactPage.screenshot({ path: join(gallery, "maker-change-impact.png") });
await impactPage.close();

if (gallery)
  for (const event of logged("design.shot").filter((event) => /^self-review/.test(event.payload.label))) {
    const png = join(project, ".teaide/design/shots", `${event.payload.shot}.png`);
    if (existsSync(png)) writeFileSync(join(gallery, `review-${event.payload.target.widget ?? "widget"}-${event.payload.label.replace(/ /g, "")}-${event.payload.width}.png`), readFileSync(png));
  }
check("no page errors", errors.length === 0, errors.join("; "));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
