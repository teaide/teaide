// A chat moved by its own first message keeps that message in its place. New chat at the top says "Open the sqlgg
// project": General's turn calls move_chat, the chat moves into sqlgg and sqlgg's core answers the same words, as an
// answer to the message already in the thread, not as a new copy below. Then, in the same chat, an edit ask starts one
// job in sqlgg. The thread reads: the first words, the move, their answer, the edit ask, its answer; every message has
// exactly one answer, none says "Not answered", and the edit runs as one goal in one core. Replay only, a scratch home.
// Usage: node chat-move-order.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { existsSync, mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";
import { program } from "./fake-models.mjs";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-move-order-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const work = join(scratch, "Work");
const env = {
  ...process.env,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: work,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
const repository = (path) => {
  mkdirSync(path, { recursive: true });
  const git = (...args) => execFileSync("git", ["-C", path, ...args], { stdio: "ignore" });
  git("init", "-b", "main");
  git("config", "user.name", "Fixture");
  git("config", "user.email", "fixture@example.invalid");
  writeFileSync(join(path, "README.md"), "sqlgg: a SQL code generator\n");
  git("add", "README.md");
  git("commit", "-m", "Fixture");
  mkdirSync(join(path, ".teaide"), { recursive: true });
  return path;
};

const alpha = repository(join(scratch, "alpha"));
const sqlgg = repository(join(work, "sqlgg"));
const open = "Open the sqlgg project";
const opened = "The chat is in sqlgg now.";
const edit = "Add a couple of comments to 4-5 files";
const started = "I started the work on the comments in this chat.";
const planned = "Added a couple of comments to five files.";
const script = join(scratch, "replay.json");
writeFileSync(script, JSON.stringify({
  questions: [
    { question: open, turns: [{ reply: program({ elm: 'Node.moveChat { project = "sqlgg" }', imports: ["Node"] }) }, { reply: opened }, { reply: opened }] },
    { question: edit, turns: [{ reply: program({ elm: "Node.startWork { work = Just Node.New }", imports: ["Node"] }) }, { reply: started }, { reply: started }] },
  ],
  goals: [{ goal: edit, planner: [1, 2, 3].map(() => ({ reply: ["```json", JSON.stringify({ target: "project", no_work: planned }), "```"].join("\n") })) }],
}));
writeFileSync(join(alpha, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script }));

let browser;
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
const lines = (path) => (existsSync(path) ? readFileSync(path, "utf8").trim().split("\n").filter(Boolean).map((line) => JSON.parse(line)) : []);
const goals = (folder, text) => lines(join(folder, ".teaide/log/events.jsonl")).filter((event) => event.kind === "goal.created" && event.payload.text === text);
try {
  invoke(["open", sqlgg, "--json"]);
  const address = new URL(JSON.parse(invoke(["open", alpha, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  const say = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  const header = page.locator(".ch-title .ch-workspace");

  await page.locator("[data-chat-new]").click();
  await say.fill(open);
  await say.press("Enter");
  await thread.locator(".ch-act").filter({ hasText: /^Moved to sqlgg/ }).first().waitFor({ state: "attached", timeout: 30000 });
  await header.filter({ hasText: /^sqlgg/ }).waitFor({ timeout: 30000 });
  await thread.getByText(opened, { exact: true }).first().waitFor({ timeout: 30000 });
  if (screenshots) await page.screenshot({ path: join(screenshots, "move-order-opened-1440.png") });

  await say.fill(edit);
  await say.press("Enter");
  await thread.getByText(planned).first().waitFor({ timeout: 60000 });
  await page.waitForTimeout(3000);
  const shown = await thread.innerText();
  const at = (words) => shown.indexOf(words);
  check("the first words stay first, above the move", at(open) >= 0 && at(open) < at("Moved to sqlgg"), shown);
  check("their answer comes after the move and before the edit ask", at("Moved to sqlgg") < at(opened) && at(opened) < at(edit), shown);
  check("the edit ask is answered below it", at(edit) < at(planned), shown);
  check("the first words are shown once", shown.split(open).length === 2, shown);
  check("nothing says Not answered", !/Not answered|did not start this message/.test(shown), shown);

  const journal = lines(join(sqlgg, ".teaide/chat/journal.jsonl"));
  const turn = (event) => (Array.isArray(event.change) ? event.change : [null, {}]);
  const kind = (event) => turn(event)[0];
  const saids = journal.filter((event) => kind(event) === "said");
  const replies = journal.filter((event) => kind(event) === "answered" || kind(event) === "unanswered");
  const moved = journal.find((event) => kind(event) === "moved");
  const first = saids.find((event) => turn(event)[1].text === open);
  check("sqlgg's thread holds each message once", saids.length === 2 && saids.filter((event) => turn(event)[1].text === open).length === 1, JSON.stringify(saids.map((event) => turn(event)[1].text)));
  check("the first message keeps the turn it was said as, from before the move", Boolean(first && moved && first.id < moved.id));
  check("every message has exactly one answer, and none is a failure",
    saids.every((said) => replies.filter((reply) => turn(reply)[1].reply_to === said.id).length === 1) && !replies.some((reply) => kind(reply) === "unanswered"),
    JSON.stringify(replies.map((reply) => turn(reply))));
  check("the edit ask runs as one job, in sqlgg", goals(sqlgg, edit).length === 1 && goals(join(home, "launcher"), edit).length === 0 && goals(alpha, edit).length === 0);
  const places = lines(join(home, "chats/places.jsonl")).filter((entry) => entry[0] === "released" && entry[1].chat.project.startsWith(sqlgg));
  check("sqlgg's core took the held words once", places.length === 1, JSON.stringify(places));
  if (screenshots) await page.screenshot({ path: join(screenshots, "move-order-1440.png") });
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "chat-move-order: all passed" : `chat-move-order: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
