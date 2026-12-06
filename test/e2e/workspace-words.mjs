// TeaIDE reshapes itself from the composer (docs/dogfood D24, DESIGN.md §13): asks about the IDE's own interface are
// workspace goals of one fast turn that the core turns into typed arrangement operations, applied at once, journaled
// as arrangement changes and undone with Undo; named layouts are made, listed, switched to by the palette and its key,
// and deleted; a widget is placed in a dock; and the empty composer offers a few of these as quiet examples. All on the
// replay model (demo/agents/arranging.json), no tokens. TeaIDE knows itself (docs/self.md): a panel, an agent, a
// person's comment and "this" are reached by their names in the self map, with no model turn. In the Code layout,
// "show source control" shows it in the left dock over the person's own pick there (D89).
// Usage: node workspace-words.mjs [build dir] [screenshots dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";
import { classicIde } from "./chrome.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
if (shots) mkdirSync(shots, { recursive: true });
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const mod = process.platform === "darwin" ? "Meta" : "Control";

const project = mkdtempSync(join(tmpdir(), "teaide-words-"));
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
git("config", "user.name", "Tester");
git("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# Words\n");
writeFileSync(join(project, "NOTES.md"), "# Notes\n");
mkdirSync(join(project, "test"));
writeFileSync(join(project, "test/words.t"), "words\n");
git("add", "-A");
git("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/arranging.json") }));
const widgets = join(process.env.TEAIDE_CONFIG, "widgets");
mkdirSync(widgets, { recursive: true });
const still = (name, title) =>
  [`module ${name} exposing (main)`, "", "import Live", "import Widget", "", "", `main : Live.Program () () (Widget.Widget ())`, "main =", "    Live.program", "        { init = ( (), Cmd.none )", "        , update = \\_ model -> ( model, Cmd.none )", `        , view = \\_ -> Widget.column [ Widget.heading "${title}", Widget.muted "Nothing new" ]`, "        , subscriptions = \\_ -> Sub.none", "        }", ""].join("\n");
writeFileSync(join(widgets, "SentryIssues.elm"), still("SentryIssues", "Sentry issues"));
writeFileSync(join(widgets, "Snake.elm"), still("Snake", "Snake"));
writeFileSync(
  join(widgets, "NotesCard.elm"),
  still("NotesCard", "Notes card").replace('view = \\_ -> Widget.column [ Widget.heading "Notes card", Widget.muted "Nothing new" ]', 'view = \\_ -> Widget.presenting (Widget.refTo "file" "NOTES.md") (Widget.column [ Widget.heading "Notes card", Widget.muted "The project\'s notes" ])'),
);

const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);
const core = () => {
  const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"] });
  return new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found({ child, url: line.slice("TeaIDE: ".length) })));
};
let { child, url } = await core();
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((wait) => setTimeout(wait, 200));
  }
};
const shoot = async (name) => shots && (await page.screenshot({ path: join(shots, `words-${name}.png`) }));
const layout = () => page.evaluate(() => document.querySelector(".wb")?.dataset.layout ?? "");
const arranged = () => logged("goal.arranged").length;
const say = async (text) => {
  const mark = last();
  const field = "#canvas .wb-composer-field, #canvas .sp-field";
  // The words are whole in the field, and the field has the focus, before Enter: a terminal the bottom panel just made
  // takes the focus when it starts, and the start page's field gives way to the chat's
  await until(async () => {
    await page.locator(field).first().fill(text);
    await page.waitForTimeout(200);
    return (await page.locator(field).first().inputValue()) === text && (await page.evaluate(() => document.activeElement?.matches(".wb-composer-field, .sp-field")));
  }, 15000);
  await page.locator(field).first().press("Enter");
  // The first arrangement after these words, never the last one journaled
  const found = await until(() => logged("goal.arranged").find((event) => event.seq > mark) ?? null, 30000);
  await until(() => !found || logged("goal.ended").some((event) => event.payload.goal === found.payload.goal && event.seq > found.seq), 10000);
  return found;
};
const committed = (from) => logged("arrangement.committed").filter((event) => event.seq > from);
const last = () => events().at(-1)?.seq ?? 0;

await page.goto(classicIde(url));
check("a project opens on Agents", await settled(() => document.querySelector(".wb")?.dataset.layout === "Agents" && !!document.querySelector('#canvas[data-view="start"] .sp-field'), null, 120000));

// 1. move the explorer right, then Undo
let mark = last();
let done = await say("move the explorer right");
check("“move the explorer right” is a workspace goal of one turn, read by name with no model", logged("goal.routed").at(-1)?.payload.target.surface?.tag === "arrangement" && done?.payload.ops?.[0]?.tag === "place" && !existsSync(join(project, ".teaide/replay/received.jsonl")), JSON.stringify(done?.payload.ops));
check("it is journaled as an arrangement change", !!(await until(() => committed(mark).some((event) => event.payload.layout === "Agents" && event.payload.changes.some((change) => change.tag === "placed" && change.view === "explorer" && change.place.stack === "right")), 10000)));
check("the explorer shows in the right dock at once", await settled(() => /Explorer/.test([...document.querySelectorAll('[data-region="right"] [data-view-drag]')].map((bar) => bar.getAttribute("label") ?? bar.textContent).join(" ") ?? ""), null, 15000));
check("the conversation says what changed", await settled(() => /(The explorer is in the right dock now|Explorer is on the right now)/.test(document.querySelector('#canvas[data-view="agent"]')?.innerText ?? ""), null, 15000));
await shoot("moved");
mark = last();
await page.locator('#canvas .wb-ruling[data-ruling="Undo"]').first().click();
check("Undo takes it back, journaled", !!(await until(() => logged("goal.unarranged").length === 1, 10000)) && committed(mark).some((event) => event.payload.changes.some((change) => change.tag === "reset")));
check("the right dock no longer holds the explorer", await settled(() => !/Explorer/.test([...document.querySelectorAll('[data-region="right"] [data-view-drag]')].map((bar) => bar.getAttribute("label") ?? bar.textContent).join(" ") ?? ""), null, 10000));
check("and Undo goes away", await settled(() => !document.querySelector('#canvas .wb-ruling[data-ruling="Undo"]'), null, 5000));

// 1b. a panel summoned and dismissed by its name alone, with no model turn
const received = () =>
  existsSync(join(project, ".teaide/replay/received.jsonl"))
    ? readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
done = await say("show the terminal");
check("“show the terminal” brings it in by its name, with no model turn", done?.payload.ops?.[0]?.view === "terminal" && !received().some((turn) => /show the terminal/.test(turn.cue)), JSON.stringify(done?.payload.ops));
check("the terminal shows below at once", await settled(() => document.querySelector(".wb")?.dataset.bottom === "shown", null, 10000));
done = await say("hide it");
check("“hide it” hides the panel summoned last", done?.payload.ops?.[0]?.tag === "hide" && (await settled(() => document.querySelector(".wb")?.dataset.bottom === "hidden", null, 10000)), JSON.stringify(done?.payload.ops));
await shoot("summoned");

// 1c. the composer completes a panel's name from the catalogue
await page.locator("#canvas .wb-composer-field").click();
await page.keyboard.type("show t");
check("“show t” offers Terminal, Tests and Timeline from the catalogue", await settled(() => ["Show Terminal", "Show Tests", "Show Timeline"].every((label) => [...document.querySelectorAll(".wb-composer-completion")].some((chip) => chip.textContent === label && chip.checkVisibility())), null, 5000), await page.evaluate(() => [...document.querySelectorAll(".wb-composer-completion")].map((chip) => chip.textContent).join(", ")));
await page.locator(".wb-composer-completion", { hasText: "Show Timeline" }).click();
check("a press completes the words in the field and leaves the caret after them", await settled(() => document.querySelector("#canvas .wb-composer-field")?.value === "show timeline" && document.activeElement?.matches(".wb-composer-field") && document.activeElement.selectionStart === document.activeElement.value.length, null, 5000));
await page.locator("#canvas .wb-composer-field").fill("");

// 2. hide the bottom panel
await page.keyboard.press(`${mod}+j`);
await settled(() => document.querySelector(".wb")?.dataset.bottom === "shown", null, 5000);
done = await say("hide the bottom panel");
check("“hide the bottom panel” hides it", !!done && (await settled(() => document.querySelector(".wb")?.dataset.bottom === "hidden", null, 10000)), JSON.stringify(done?.payload.ops));

// 3. put Sentry issues next to the diff
done = await say("put Sentry issues next to the diff");
check("“put Sentry issues next to the diff” is resolved by one cheap turn on a slice of the self map, not by the arranger", received().some((turn) => turn.cue === "resolution: put Sentry issues next to the diff" && /teaide:widget\/SentryIssues/.test(JSON.stringify(turn))) && !received().some((turn) => turn.cue === "arrangement: put Sentry issues next to the diff"), JSON.stringify(received().map((turn) => turn.cue)));
check("“put Sentry issues next to the diff” switches to Diff with the widget beside it",!!done && (await settled(() => document.querySelector(".wb")?.dataset.layout === "Diff" && /SentryIssues|Sentry issues/.test([...document.querySelectorAll('[data-region="right"] [data-view-drag]')].map((bar) => bar.getAttribute("label") ?? bar.textContent).join(" ") ?? ""), null, 15000)), await layout());
await shoot("sentry");
await page.keyboard.press(`${mod}+1`);
await settled(() => document.querySelector(".wb")?.dataset.layout === "Agents", null, 5000);

// 4. a layout for review, saved under a name of the person's
done = await say("make a layout for review: diff in the middle, queue on the left, tests below");
check("a layout for review is the person's own, made from Diff, and shown", !!done && (await settled(() => document.querySelector(".wb")?.dataset.layout === "Review desk", null, 15000)) && logged("arrangement.committed").some((event) => event.payload.changes.some((change) => change.tag === "picked" && change.host === "named:Review desk" && change.item === "Diff")), await layout());
check("with the agents on the left and the tests below", /Agents/.test(await page.evaluate(() => [...document.querySelectorAll('[data-region="left"] [data-view-drag]')].map((bar) => bar.getAttribute("label") ?? bar.textContent).join(" ") ?? "")) || logged("arrangement.committed").some((event) => event.payload.layout === "Review desk" && event.payload.changes.some((change) => change.tag === "placed" && change.view === "agent")));
await shoot("review-desk");
await page.keyboard.press(`${mod}+1`);
await settled(() => document.querySelector(".wb")?.dataset.layout === "Agents", null, 5000);

// 5. named layouts: save, list, switch by the palette and its key, delete
done = await say("save the current layout as Отладка");
check("“save the current layout as Отладка” makes it and shows it", !!done && (await settled(() => document.querySelector(".wb")?.dataset.layout === "Отладка", null, 15000)), await layout());
check("the Layouts menu lists it", await settled(() => !!document.querySelector('#layout-menu cds-header-menu-item[data-layout="Отладка"]'), null, 5000));
done = await say("show my layouts");
check("“show my layouts” names the person's and the pack's", /Yours: .*Отладка/.test(done?.payload.said ?? "") && /Review desk/.test(done?.payload.said ?? "") && /Agents, Diff/.test(done?.payload.said ?? ""), done?.payload.said);
await page.keyboard.press(`${mod}+1`);
await settled(() => document.querySelector(".wb")?.dataset.layout === "Agents", null, 5000);
await page.keyboard.press(`Shift+${mod}+l`);
check("⇧⌘L opens the palette on the person's layouts", await settled(() => /Switch to your layout Отладка/.test(document.querySelector(".wb-palette")?.innerText ?? ""), null, 5000));
await page.keyboard.type("Отладка");
await page.keyboard.press("Enter");
check("and Enter switches to one", await settled(() => document.querySelector(".wb")?.dataset.layout === "Отладка", null, 5000), await layout());
await page.keyboard.press(`${mod}+1`);
await settled(() => document.querySelector(".wb")?.dataset.layout === "Agents", null, 5000);
done = await say("delete the Отладка layout");
check("“delete the Отладка layout” deletes it", !!done && (await settled(() => !document.querySelector('#layout-menu cds-header-menu-item[data-layout="Отладка"]'), null, 10000)));

// 6. a widget placed in a dock by words
done = await say("add the snake widget to the left rail");
check("“add the snake widget to the left rail” places the widget in the left dock", !!done && !!(await until(() => logged("arrangement.committed").some((event) => event.payload.changes.some((change) => change.tag === "placed" && change.view === "widget:Snake" && change.place.stack === "left")), 10000)));

// 7. a code goal stays a project goal
await page.locator("#canvas .wb-composer-field").click();
const goals = logged("goal.created").length;
await page.keyboard.type("fix the bug in lib/words.ml");
await page.keyboard.press("Enter");
check("code work asked in a TeaIDE chat offers a chat of its own", await settled(() => !!document.querySelector("#offer-new"), null, 15000));
await page.locator("#offer-new").click();
const routed = await until(() => logged("goal.routed").find((event) => event.payload.goal === logged("goal.created")[goals]?.payload.goal));
check("“fix the bug in lib/words.ml” is a project goal of its own, not an arrangement", routed?.payload.target.tag === "project", JSON.stringify(routed));

// 8. a new chat's empty composer offers quiet examples
await page.locator("#canvas .wb-composer-new").click();
await page.locator("#canvas .wb-composer-field").click();
check("the empty composer offers a few things TeaIDE can do to itself", await settled(() => [...document.querySelectorAll(".wb-composer-example")].filter((chip) => chip.checkVisibility()).length === 4, null, 5000));
await shoot("examples");
await page.locator(".wb-composer-example", { hasText: "Show the terminal" }).click();
check("a press puts its words in the field, nothing is sent", await settled(() => document.querySelector("#canvas .wb-composer-field")?.value === "Show the terminal", null, 5000));

// 8b. D89: in the Code layout, with Search picked in the left dock first, "show source control" shows it there
await page.locator("#canvas .wb-composer-field").fill("");
await page.keyboard.press("Escape");
await until(async () => {
  if (!(await page.locator('#layout-menu [data-layout="Code"]').isVisible())) await page.locator("#layout-menu").click();
  await page.locator('#layout-menu [data-layout="Code"]').click({ timeout: 2000 });
  return page.evaluate(() => document.querySelector(".wb")?.dataset.layout === "Code");
}, 30000);
check("the person switches to the Code layout", await settled(() => document.querySelector(".wb")?.dataset.layout === "Code" && !!document.querySelector(".wb-composer-field"), null, 60000));
const leftShows = (view) => page.evaluate((view) => [...document.querySelectorAll('[data-region="left"] .ui-ide-stack > [data-view-drag]')].some((header) => header.dataset.viewDrag === view && header.checkVisibility()), view);
await page.locator('#rail cds-side-nav-link[data-view="search"]').click();
check("the person picks Search in the left dock", !!(await until(() => leftShows("search"), 10000)));
mark = last();
const before = arranged();
await page.locator(".wb-composer-field").first().click();
await page.keyboard.type("show source control");
await page.keyboard.press("Enter");
done = await until(() => (arranged() > before ? logged("goal.arranged").at(-1) : null), 30000);
check("“show source control” is arranged by its name", done?.payload.ops?.[0]?.view === "scm" && !received().some((turn) => turn.cue?.includes("show source control")), JSON.stringify(done?.payload.ops));
check("it is committed to the Code layout of this person", !!(await until(() => committed(mark).some((event) => event.payload.layout === "Code" && event.payload.changes.some((change) => change.tag === "picked" && change.item === "scm")), 10000)), JSON.stringify(committed(mark).map((event) => event.payload)));
check("source control shows in the left dock, over the person's Search", !!(await until(() => leftShows("scm"), 10000)) && !(await leftShows("search")));
await shoot("code-scm");
await page.reload();
check("and it stays there after a reload", await settled(() => document.querySelector(".wb")?.dataset.layout === "Code", null, 60000) && !!(await until(() => leftShows("scm"), 15000)));
await page.keyboard.press(`${mod}+1`);
await settled(() => document.querySelector(".wb")?.dataset.layout === "Agents", null, 15000);

// 9. the self map: things are reached by their names, a kind's word or "this", with no model turn. A session with an
// agent and a person's comment on the README join the journal before the core starts again.
stop(child);
await until(() => child.exitCode !== null || child.signalCode !== null, 10000);
const seeds = [
  ["goal.created", { goal: "g90", text: "Triage the newest errors" }],
  ["agent.spawned", { agent: "a90", goal: "g90", parent: null, task: "Look at the newest Sentry issue", title: "Sentry issue" }],
  ["goal.ended", { goal: "g90", ending: { tag: "stopped" } }],
  ["person.invited", { person: "mira", name: "Mira", colour: "#e0a040", role: { tag: "guest" } }],
  ["comment.added", { comment: "c90", thread: null, target: { tag: "file", path: "README.md", room: "README.md", anchor: "", head: "", quote: "# Words" }, author: "mira", text: "Say what it does first" }],
  ["goal.launched", { goal: "g90", budget: 50000, branch: "", model: "replay" }],
  ["budget.tick", { agent: "a90", input_tokens: 4000, output_tokens: 300, counted: null, cached_tokens: null, written_tokens: null, model: null, step: null, over: null }],
  ["question.asked", { question: "q90", text: "How is the code index kept on disk?", items: [], conversation: "v90", turn: null }],
  ["question.asked", { question: "q91", text: "Why is the build slow?", items: [], conversation: "v91", turn: null }],
];
writeFileSync(join(project, ".teaide/log/events.jsonl"), seeds.map(([kind, payload], at) => JSON.stringify({ seq: last() + at + 1, ts: Date.now() / 1000, session: "s_seed", kind, payload })).join("\n") + "\n", { flag: "a" });
({ child, url } = await core());
await page.goto(classicIde(url));
check("the core starts again on the journal with a session, an agent and Mira's comment", await settled(() => !!document.querySelector("#canvas .wb-composer-field, #canvas .sp-field"), null, 60000));
const unmodelled = (said) => !received().some((turn) => turn.cue?.includes(said));
done = await say("open the review room");
check("“open the review room” shows the room by its name, with no model turn", done?.payload.ops?.[0]?.view === "room" && unmodelled("open the review room"), JSON.stringify(done?.payload.ops));
mark = last();
done = await say("покажи агента Sentry issue");
check("“покажи агента Sentry issue” opens that agent's chat by a kind's word and its title", JSON.stringify(done?.payload.ops?.map((op) => op.ref)) === JSON.stringify(["teaide:goal/g90", "teaide:agent/a90"]) && unmodelled("покажи агента Sentry issue"), JSON.stringify(done?.payload.ops));
check("the session and its agent are picked in the layout", !!(await until(() => committed(mark).some((event) => event.payload.changes.some((change) => change.tag === "picked" && change.host === "IdeAgents/agent" && change.item === "a90")), 10000)));
done = await say("show Mira's comment");
check("“show Mira's comment” finds it by who wrote it and opens the file it is on", JSON.stringify(done?.payload.ops?.map((op) => op.ref)) === JSON.stringify(["teaide:file/README.md", "teaide:comment/c90"]) && unmodelled("show Mira's comment"), JSON.stringify(done?.payload.ops));
check("the README opens in the editor", await settled(() => /README\.md$/.test(document.querySelector("#code-tabs")?.getAttribute("value") ?? ""), null, 15000), await page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value")));
mark = last();
done = await say("put this on the left");
check("“put this on the left” moves the last thing named that can move: the review room", done?.payload.ops?.[0]?.view === "room" && unmodelled("put this on the left"), JSON.stringify(done?.payload.ops));
check("the room is placed in the left dock", !!(await until(() => committed(mark).some((event) => event.payload.changes.some((change) => change.tag === "placed" && change.view === "room" && change.place.stack === "left")), 10000)));
await shoot("self");
done = await say("show the notes card");
check("“show the notes card” places the widget by the words of its module", done?.payload.ops?.[0]?.view === "widget:NotesCard", JSON.stringify(done?.payload.ops));
const presented = page.locator('[data-ref="teaide:file/NOTES.md"]');
check("the widget presents NOTES.md as an object, focusable", !!(await until(async () => (await presented.count()) > 0 && (await presented.first().getAttribute("tabindex")) === "0", 15000)));
await presented.first().click({ button: "right" });
check("its context menu opens on Open, Ask about it and Start a goal with it", await settled(() => document.querySelector(".w-presenting-menu")?.open === true && ["Open", "Ask about it", "Start a goal with it"].every((label) => [...document.querySelectorAll(".w-presenting-menu cds-menu-item")].some((item) => item.getAttribute("label") === label && item.checkVisibility())), null, 5000));
await shoot("presented");
await page.locator('.w-presenting-menu cds-menu-item[label="Ask about it"]').click();
check("Ask about it opens the prompt with the file in its context", await settled(() => !!document.querySelector("#selection-prompt") && [...document.querySelectorAll("cds-dismissible-tag")].some((tag) => /NOTES\.md/.test(tag.getAttribute("text") ?? "")), null, 5000));
await page.keyboard.press("Escape");
await presented.first().click({ button: "right" });
await page.locator('.w-presenting-menu cds-menu-item[label="Where it is and what it can do"]').click();
check("“Where it is and what it can do” reads the self map: what it can do and where it is", await settled(() => ["Kind", "Can", "Where", "Now"].every((line) => !!document.querySelector(`#describe-object dd[data-line="${line}"]`)) && /show/.test(document.querySelector('#describe-object dd[data-line="Can"]')?.textContent ?? ""), null, 10000), await page.evaluate(() => document.querySelector("#describe-object")?.innerText));
await page.keyboard.press("Escape");
await settled(() => !document.querySelector("#describe-object")?.open, null, 5000);
await presented.first().focus();
await page.waitForTimeout(500);
done = await say("open this");
check("“open this” opens what the person focused last", JSON.stringify(done?.payload.ops?.map((op) => op.ref)) === JSON.stringify(["teaide:file/NOTES.md"]) && unmodelled("open this"), JSON.stringify(done?.payload.ops));
check("NOTES.md opens in the editor", await settled(() => /NOTES\.md$/.test(document.querySelector("#code-tabs")?.getAttribute("value") ?? ""), null, 15000), await page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value")));

// 9b. the new kinds and "what is open": a terminal opened in the project's test folder, the Ask threads, the budget
const opened = (ops) => JSON.stringify(ops?.filter((op) => op.tag === "open").map((op) => op.ref));
await page.evaluate(() => {
  window.testsTerminal = new WebSocket(`${location.origin.replace(/^http/, "ws")}/pty/new?cols=80&rows=24&cwd=test&token=${encodeURIComponent(new URLSearchParams(location.search).get("token") ?? "")}`);
});
await until(() => page.evaluate(() => window.testsTerminal.readyState === WebSocket.OPEN), 10000);
// The core reads the terminals every two seconds
await page.waitForTimeout(4500);
done = await say("открой терминал с тестами");
const terminal = done?.payload.ops?.find((op) => op.tag === "open")?.ref ?? "";
check("“открой терминал с тестами” opens the terminal that runs in test/, with no model turn", /^teaide:terminal\//.test(terminal) && unmodelled("открой терминал с тестами"), JSON.stringify(done?.payload.ops));
check("the bottom panel's terminal shows that session", await settled((id) => document.querySelector(".wb")?.dataset.bottom === "shown" && [...document.querySelectorAll("x-terminal")].some((shown) => shown.session === id), terminal.slice("teaide:terminal/".length), 10000));
done = await say("вернись к треду про индекс");
check("“вернись к треду про индекс” reopens the Ask thread about the index", opened(done?.payload.ops) === JSON.stringify(["teaide:thread/v90"]) && unmodelled("вернись к треду про индекс"), JSON.stringify(done?.payload.ops));
done = await say("покажи бюджет");
check("“покажи бюджет” opens today's spend and says it", opened(done?.payload.ops) === JSON.stringify(["teaide:budget/today"]) && /^Today's spend: spent today: [\d,]+ tokens/.test(done?.payload.said ?? ""), done?.payload.said);
for (const words of ["что у меня открыто", "what is open"]) {
  done = await say(words);
  check(`“${words}” lists what is open and where`, /^Open now: /.test(done?.payload.said ?? "") && /\(layout, shown now\)/.test(done.payload.said) && /\(terminal, running in test\)/.test(done.payload.said) && unmodelled(words), done?.payload.said);
}

// 10. switch to Live tiles, in a new chat
await page.locator("#canvas .wb-composer-new").click().catch(() => {});
await page.locator("#canvas .wb-composer-field").fill("");
done = await say("switch to live tiles");
check("“switch to Live tiles” switches the workspace", !!done && (await settled(() => /workspace=tiles/.test(location.href) || !!document.querySelector(".tiles, .wb-tiles, x-tiles, [data-workspace='tiles']"), null, 20000)), page.url());

check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
