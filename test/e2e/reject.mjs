// D88 end to end, on a real core and the replay model: an agent of a project goal changes two lines near the end of a
// 400-line file. The queue's diff opens folded to the changed lines, not at line 1. Reject, with no note, journals
// diff.rejected, stops the agent as the person's stop, removes its worktree, and the agent stages nothing again.
// Usage: node reject.mjs [build dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { classicIde } from "./chrome.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const identity = { GIT_AUTHOR_NAME: "Dev", GIT_AUTHOR_EMAIL: "dev@example.com", GIT_COMMITTER_NAME: "Dev", GIT_COMMITTER_EMAIL: "dev@example.com" };
const git = (cwd, ...args) => execFileSync("git", args, { cwd, env: { ...process.env, ...identity }, stdio: ["ignore", "pipe", "pipe"] }).toString().trim();
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const project = mkdtempSync(join(tmpdir(), "teaide-reject-"));
git(project, "init", "-q", "-b", "main");
mkdirSync(join(project, "src"));
writeFileSync(join(project, "src/test.ml"), Array.from({ length: 400 }, (_, at) => `let line_${at + 1} = ${at + 1}`).join("\n") + "\n");
git(project, "add", "-A");
git(project, "commit", "-qm", "Start");

const program = (body, said) => ["```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", ...body, `        |> map (\\_ -> ${JSON.stringify(said)})`, "```"];
const edit = "sed -i.bak 's/^let line_380 = 380$/let line_380 = 3800/; s/^let line_390 = 390$/let line_390 = 3900/' src/test.ml && rm src/test.ml.bak";
const script = {
  goals: [
    {
      goal: "line_380",
      planner: [
        { reply: ["Reading the file first.", "", ...program(['    read "src/test.ml"', '        |> mapErr (\\_ -> "no file")'], "read")], input: 600, output: 50 },
        { reply: ["One change.", "", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Change two lines", brief: "Change line_380 and line_390 in src/test.ml" }] }), "```"], input: 700, output: 60 },
      ],
      parts: [
        {
          part: "src/test.ml",
          turns: [
            { reply: ["Changing the two lines.", "", ...program([`    shell ${JSON.stringify(edit)}`], "changed")], input: 1200, output: 160 },
            { reply: ["src/test.ml has the two lines changed."], input: 1400, output: 40 },
            { reply: ["Changing them again.", "", ...program([`    shell ${JSON.stringify(edit)}`], "changed")], input: 1200, output: 160 },
            { reply: ["Changed again."], input: 1400, output: 40 },
          ],
        },
      ],
    },
  ],
  questions: [],
  threads: [],
  widgets: [],
};
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
writeFileSync(join(project, ".teaide/turns.json"), JSON.stringify(script));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(project, ".teaide/turns.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ edits: "ask_before_changes" }));

const logFile = join(project, ".teaide/log/events.jsonl");
const events = () => (existsSync(logFile) ? readFileSync(logFile, "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)) : []);
const logged = (kind) => events().filter((event) => event.kind === kind);
const until = async (probe, timeout = 60000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 200));
  }
};
const trees = () => git(project, "worktree", "list", "--porcelain").split("\n").filter((line) => line.startsWith("worktree ")).map((line) => line.slice("worktree ".length));

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"] });
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
const settled = (fn, arg, timeout = 30000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
await page.goto(classicIde(url));
await settled(() => document.querySelector(".wb")?.dataset.layout !== undefined, null, 120000);
await page.locator('cds-header-nav-item[data-mode="Agents"]').click();
await settled(() => document.querySelector(".wb")?.dataset.layout === "Agents");
await page.locator("#canvas .sp-field").click();
await page.keyboard.type("Change line_380 and line_390");
await page.keyboard.press("Enter");

const staged = await until(() => logged("diff.staged")[0], 120000);
check("the agent stages its change", !!staged && staged.payload.hunks.some((hunk) => hunk.file === "src/test.ml"), JSON.stringify(staged?.payload.hunks?.map((hunk) => hunk.file)));
const agentTrees = () => trees().filter((tree) => tree !== project && !tree.endsWith(project.split("/").at(-1)));
const before = agentTrees();
check("the agent works in a worktree of its own", before.length > 0, JSON.stringify(trees()));

await page.locator("#queue-action").click();
const folded = await until(async () => (await page.locator("#queue .cm-collapsedLines").count()) > 0, 20000);
check("the queue's diff opens folded to the changed lines", !!folded);
const first = await page.locator("#queue .cm-merge-b .cm-line").first().innerText().catch(() => "");
check("its first line shown is not the file's line 1", !/^let line_1 = 1$/.test(first.trim()), first);
check("the changed lines are on screen", !!(await until(async () => (await page.locator("#queue .cm-merge-b .cm-line", { hasText: "let line_380 = 3800" }).count()) > 0, 5000)));

await page.locator("#queue cds-modal-footer-button", { hasText: "Reject" }).click();
const rejected = await until(() => logged("diff.rejected")[0], 20000);
check("Reject journals diff.rejected, with no note", !!rejected && rejected.payload.diff === staged?.payload.diff, JSON.stringify(rejected));
const stopped = await until(() => logged("agent.stopped").find((event) => event.seq > (rejected?.seq ?? Infinity)), 20000);
check("the agent stops as the person's stop", stopped?.payload.cause?.tag === "person_stopped", JSON.stringify(stopped?.payload));
check("its worktree is removed", !!(await until(() => before.every((tree) => !trees().includes(tree) && !existsSync(tree)), 20000)), JSON.stringify(trees()));
await new Promise((later) => setTimeout(later, 3000));
check("the agent stages nothing again", logged("diff.staged").length === 1, String(logged("diff.staged").length));
check("the person's checkout is untouched", readFileSync(join(project, "src/test.ml"), "utf8").includes("let line_380 = 380\n"));
check("no page errors", errors.length === 0, errors.join(" | "));

await browser.close();
process.kill(-child.pid, "SIGTERM");
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
