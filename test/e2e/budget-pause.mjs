// Reaching the budget is a pause, never a failure. A model that reports its tokens (a local OpenAI-compatible fake)
// and a small budget: the work pauses with "Paused: used its budget of … Continue?" and a Continue button, nothing
// says failed, and Continue raises the budget and the work goes on to its answer.
// Usage: node budget-pause.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";
import { startOpenai } from "./fake-models.mjs";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const core = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-budget-pause-")));
const env = {
  ...process.env,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  OPENAI_API_KEY: "fake-key",
  NO_PROXY: "127.0.0.1,localhost",
  no_proxy: "127.0.0.1,localhost",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 25000 });
const events = (repo) => readFileSync(join(repo, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map((line) => JSON.parse(line));

const project = (name) => {
  const repo = join(scratch, name);
  mkdirSync(join(repo, "lib"), { recursive: true });
  const git = (...args) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8" });
  git("init", "-b", "master");
  git("config", "user.name", "Fixture");
  git("config", "user.email", "fixture@example.invalid");
  writeFileSync(join(repo, "dune-project"), "(lang dune 3.0)\n");
  writeFileSync(join(repo, "lib/dune"), "(library\n (name tables))\n");
  writeFileSync(join(repo, "lib/tables.ml"), "let store : string list ref = ref []\n");
  writeFileSync(join(repo, ".gitignore"), "_build\n");
  git("add", ".");
  git("commit", "-m", "Fixture");
  mkdirSync(join(repo, ".teaide"));
  return repo;
};

const opened = async (browser, repo, name, request) => {
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.getByRole("button", { name: `New chat in ${name}`, exact: true }).click();
  await page.locator("#ch-say").fill(request);
  await page.locator("#ch-say").press("Enter");
  return { page, thread: page.locator(".ch-thread") };
};
const shown = async (thread) => (await thread.innerText()).replace(/\s+/g, " ");

let browser;
let openai;
try {
  browser = await chromium.launch({ channel: "chrome", headless: true });

  {
    const repo = project("ledger");
    const request = "Check the ledger store comment";
    const answer = "The store's comment is fine; nothing to change.";
    const start = { elm: "Node.startWork { work = Just Node.New }", imports: ["Node"], mcp: ["node__start_work", { work: "new" }] };
    openai = await startOpenai({ asks: [{ words: request, calls: [start], say: "On it." }], plans: [{ words: request, turns: [{ say: ["```json", JSON.stringify({ target: "project", no_work: answer }), "```"].join("\n") }] }] });
    writeFileSync(join(repo, ".teaide", "model.json"), JSON.stringify({ provider: "openai", base_url: openai.url, model: "qwen3-coder" }));
    writeFileSync(join(repo, ".teaide", "agents.json"), JSON.stringify({ budget: Number(process.env.BUDGET ?? 15700) }));
    const { page, thread } = await opened(browser, repo, "ledger", request);
    const paused = thread.locator("[data-filed]").filter({ hasText: /^Paused: used its budget of 15,700 tokens\. Continue\?/ });
    await paused.waitFor({ timeout: 60000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await shown(thread)));
    });
    assert.ok(!/failed|Failed|Not answered/.test(await shown(thread)), await shown(thread));
    if (shots) await page.screenshot({ path: join(shots, "budget-paused-1440.png") });
    console.log("At the budget the work pauses with one plain line and Continue; nothing says failed.");
    await paused.getByRole("button", { name: "Continue" }).click();
    await thread.getByText(answer).first().waitFor({ timeout: 60000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await shown(thread)));
    });
    const raised = events(repo).filter((event) => event.kind === "goal.budget_raised");
    assert.equal(raised.length, 1, JSON.stringify(raised));
    assert.equal(await paused.count(), 0);
    assert.ok(!/failed|Failed/.test(await shown(thread)), await shown(thread));
    console.log("Continue raises the budget and the work goes on to its answer.");
    await page.close();
  }
} finally {
  await browser?.close();
  openai?.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
