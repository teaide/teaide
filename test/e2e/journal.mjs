// D74 end to end, on a real core and the replay model: an agent's build writes an ignored binary (src/cli.exe) and
// changes a tracked binary and a source file. The staged diff holds the source as text, the tracked binary as a typed
// "binary, N bytes, digest" entry, and never the ignored file; every journal line is valid UTF-8. Then a journal line
// like run 2's seq 649 (megabytes of raw bytes) is put back in by hand: the core sets it aside at start, the shell
// connects and never shows "Core lost". D83: it says so in one quiet notice (no error toast) with an action to open
// the set-aside file, that fits the screen at 1440, 390 and 320 and passes the geometry probe; dismissed, it is
// journaled and not shown again.
// Usage: node journal.mjs [build dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { probe } from "./geometry-probe.mjs";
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

const project = mkdtempSync(join(tmpdir(), "teaide-journal-"));
git(project, "init", "-q", "-b", "main");
mkdirSync(join(project, "src"));
mkdirSync(join(project, "assets"));
writeFileSync(join(project, ".gitignore"), "*.exe\n");
writeFileSync(join(project, "src/test.ml"), "let run () = ()\n");
writeFileSync(join(project, "assets/logo.bin"), Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x00, 0xff]));
git(project, "add", "-A");
git(project, "commit", "-qm", "Start");

const program = (body, said) => ["```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", ...body, `        |> map (\\_ -> ${JSON.stringify(said)})`, "```"];
const build_ = "mkdir -p src && head -c 300000 /dev/urandom > src/cli.exe && printf 'PNG\\000\\377\\376' > assets/logo.bin && printf 'let test_option_list () = ()\\n' >> src/test.ml";
const goal = "Add a test for option_list";
const script = {
  goals: [
    {
      goal: "option_list",
      planner: [
        { reply: ["Reading the test file first.", "", ...program(['    read "src/test.ml"', '        |> mapErr (\\_ -> "no test file")'], "read")], input: 600, output: 50 },
        { reply: ["One test.", "", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Test option_list", brief: "Add test_option_list to src/test.ml and build" }] }), "```"], input: 700, output: 60 },
      ],
      parts: [
        {
          part: "src/test.ml",
          turns: [
            { reply: ["Adding the test and building.", "", ...program([`    shell ${JSON.stringify(build_)}`], "built")], input: 1200, output: 160 },
            { reply: ["src/test.ml has test_option_list."], input: 1400, output: 40 },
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
writeFileSync(join(project, ".teaide/turns.json"), JSON.stringify(script));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(project, ".teaide/turns.json") }));

const logFile = join(project, ".teaide/log/events.jsonl");
const raw = () => (existsSync(logFile) ? readFileSync(logFile) : Buffer.alloc(0));
const lines = () => raw().toString("utf8").split("\n").filter(Boolean);
const events = () => lines().map((line) => JSON.parse(line));
const utf8 = (bytes) => {
  try {
    new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    return true;
  } catch {
    return false;
  }
};
const until = async (probe, timeout = 60000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 200));
  }
};
const core = () => {
  const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"] });
  const exited = new Promise((done) => child.on("exit", done));
  const url = new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
  return { child, url, stop: () => (process.kill(-child.pid, "SIGTERM"), exited) };
};

const browser = await chromium.launch({ channel: "chrome", headless: true });
const opened = async (url, width = 1440) => {
  const page = await (await browser.newContext({ viewport: { width, height: 900 } })).newPage();
  await page.goto(classicIde(url));
  return page;
};
const settled = (page, fn, arg, timeout = 30000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);

const first = core();
const page = await opened(await first.url);
await settled(page, () => document.querySelector(".wb")?.dataset.layout !== undefined);
await page.locator('cds-header-nav-item[data-mode="Agents"]').click();
await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents");
await page.locator("#canvas .sp-field").click();
await page.keyboard.type(goal);
await page.keyboard.press("Enter");
const staged = await until(() => events().find((event) => event.kind === "diff.staged"), 120000);
const files = (staged?.payload.hunks ?? []).map((hunk) => hunk.file);
const unshown = staged?.payload.unshown ?? [];
check("the agent's diff holds the source change as text", files.includes("src/test.ml") && staged.payload.hunks.find((hunk) => hunk.file === "src/test.ml").after.includes("test_option_list"), JSON.stringify(files));
check("the ignored build output never enters the diff", !files.includes("src/cli.exe") && !unshown.some((file) => file.file === "src/cli.exe"), JSON.stringify({ files, unshown }));
check(
  "the tracked binary is a typed entry: binary, its size and digest, no bytes",
  unshown.length === 1 && unshown[0].file === "assets/logo.bin" && unshown[0].reason.tag === "binary" && unshown[0].after?.bytes === 6 && /^sha256:[0-9a-f]{64}$/.test(unshown[0].after?.digest ?? "") && !files.includes("assets/logo.bin"),
  JSON.stringify(unshown),
);
check("every journal line is valid UTF-8", lines().length > 0 && raw().toString("latin1").split("\n").every((line) => utf8(Buffer.from(line, "latin1"))));
await first.stop();
await page.context().close();

const kept = events();
const seq = kept.length + 1;
const giant = Buffer.concat([
  Buffer.from(`{"seq":${seq},"ts":1.0,"session":"s_x","kind":"diff.staged","payload":{"diff":"d${seq}","author":{"tag":"by_agent","agent":"a1"},"claim":"c","hunks":[{"file":"src/cli.exe","before":"","after":"`),
  Buffer.alloc(9 * 1024 * 1024, 0xcf),
  Buffer.from(`"}]}}\n`),
]);
appendFileSync(logFile, giant);
appendFileSync(logFile, JSON.stringify({ ...kept.at(-1), seq: seq + 1 }) + "\n");

const second = core();
const asideUrl = await second.url;
const notices = () =>
  [...document.querySelectorAll("#notices > *")].map((notice) => `${notice.localName}[${notice.getAttribute("kind")}] ${notice.querySelector("[slot=title]")?.textContent.trim()}: ${notice.getAttribute("subtitle")}`).join(" | ");
for (const width of [1440, 390, 320]) {
  const narrow = await opened(asideUrl, width);
  const shown = await settled(narrow, (seq) => document.querySelector("#notices [data-toast^=\"aside:\"]")?.getAttribute("data-toast") === `aside:${seq}`, seq, 60000);
  await new Promise((later) => setTimeout(later, 500));
  const box = await narrow.evaluate(() => {
    const notice = document.querySelector('#notices [data-toast^="aside:"]').getBoundingClientRect();
    return { left: notice.left, right: notice.right, inner: innerWidth, sideways: document.scrollingElement.scrollWidth > innerWidth };
  });
  check(`${width}: the set-aside notice shows`, shown, await narrow.evaluate(notices));
  check(`${width}: the notice fits the screen`, shown && box.left >= 0 && box.right <= box.inner && !box.sideways, JSON.stringify(box));
  const found = await narrow.evaluate(probe, { pane: '#notices [data-toast^="aside:"]', inset: 0, top: 0 });
  const all = ["words", "clipped", "sideways"].flatMap((kind) => found[kind].map((finding) => `${kind}: ${finding}`));
  check(`${width}: the notice passes the geometry probe`, found.panes > 0 && all.length === 0, all.slice(0, 4).join("; "));
  await narrow.context().close();
}
const again = await opened(asideUrl);
const notice = await settled(again, (seq) => document.querySelector("#notices [data-toast^=\"aside:\"]")?.getAttribute("data-toast") === `aside:${seq}`, seq, 60000);
const said = await again.evaluate(() => {
  const notice = document.querySelector('#notices [data-toast^="aside:"]');
  return { kind: notice?.getAttribute("kind"), title: notice?.querySelector("[slot=title]")?.textContent.trim(), subtitle: notice?.getAttribute("subtitle"), open: notice?.querySelector("cds-actionable-notification-button")?.textContent, errors: document.querySelectorAll('#notices [kind="error"]').length };
});
check("the shell says once, quietly, that a log line was set aside, with its seq", notice && said.kind === "info" && said.title === "A log line was set aside" && said.subtitle.startsWith(`Seq ${seq}, `) && said.errors === 0, await again.evaluate(notices));
check("the notice offers to open the set-aside file", said.open === "Open", JSON.stringify(said));
check("the shell loads the workspace", await settled(again, () => document.querySelector(".wb")?.dataset.layout !== undefined));
await new Promise((later) => setTimeout(later, 2000));
check("the connection stays up: no Core lost", !(await again.evaluate(() => document.body.innerText.includes("Core lost"))));
await again.locator('#notices [data-toast^="aside:"] button.cds--actionable-notification__close-button').click();
const acknowledged = await until(() => events().find((event) => event.kind === "arrangement.committed" && event.payload.changes.some((change) => change.host === "set-aside")), 10000);
check("dismissing the notice is journaled", !!acknowledged && acknowledged.payload.changes.some((change) => change.host === "set-aside" && change.item === String(seq)), JSON.stringify(acknowledged?.payload));
await again.reload();
await settled(again, () => document.querySelector(".wb")?.dataset.layout !== undefined);
await new Promise((later) => setTimeout(later, 3000));
check("after a reload the dismissed notice stays away", await again.evaluate(() => document.querySelector('#notices [data-toast^="aside:"]') === null), await again.evaluate(notices));
const aside = events()[seq - 1];
check("the bad line is journaled as log.set_aside at its seq", aside?.kind === "log.set_aside" && aside.payload.reason.tag === "too_large", JSON.stringify(aside));
check("its bytes are kept outside the journal", !!aside && existsSync(aside.payload.file) && readFileSync(aside.payload.file).length === giant.length - 1);
check("the line after it is kept, and the journal is all UTF-8 again", events()[seq]?.seq === seq + 1 && utf8(raw()));
await second.stop();
await browser.close();

const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
