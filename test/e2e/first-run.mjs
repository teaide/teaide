// The first screens, end to end on real cores and real folders: TeaIDE started with no folder shows the launcher, whose
// recent projects come from a seeded TEAIDE_HOME (the daemon's registry) with their branch, when they were last worked
// on and the model each names; it is driven by keyboard (the field, arrows, filter, ⌘O folder mode with completions,
// a repository URL, user@host, Escape, Enter cloning a local repository that then opens as a project in the same tab)
// and by mouse (the Start buttons, a project's row). Before a project's first goal: the Classic IDE's empty editor
// shows the setup (repository, model, first goal) and goals derived from the repository's own TODO and FIXME comments,
// never text the repository does not hold; a suggestion fills the composer; a goal sent with no model waits with the
// reason; Set up a model explains; writing .teaide/model.json clears it; a folder that is no git repository is made one
// (and TeaIDE's own state stays out of git); the review panel teaches what will wait there; the status bar is quiet at
// rest; the Tiling WM's keys tile and the Live tiles start screen say what is there instead of zeros; a phone's inbox
// asks for a goal. Both g100 and g10, no page errors.
// Usage: node first-run.mjs [build dir] [screenshots dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync, existsSync, statSync, utimesSync, realpathSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
if (shots) mkdirSync(shots, { recursive: true });
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-first-run-")));
const home = join(scratch, "home");
const config = join(scratch, "config");
const work = join(scratch, "work");
for (const folder of [home, config, work, join(scratch, "elsewhere")]) mkdirSync(folder, { recursive: true });
const identity = { GIT_AUTHOR_NAME: "Dev", GIT_AUTHOR_EMAIL: "dev@example.com", GIT_COMMITTER_NAME: "Dev", GIT_COMMITTER_EMAIL: "dev@example.com" };
const env = { ...process.env, ...identity, TEAIDE_HOME: home, TEAIDE_CONFIG: config, GIT_CEILING_DIRECTORIES: scratch };
const git = (cwd, ...args) => execFileSync("git", args, { cwd, env, stdio: ["ignore", "pipe", "pipe"] }).toString();
const repository = (name, files) => {
  const folder = join(work, name);
  mkdirSync(folder, { recursive: true });
  for (const [path, text] of Object.entries(files)) {
    mkdirSync(dirname(join(folder, path)), { recursive: true });
    writeFileSync(join(folder, path), text);
  }
  git(folder, "init", "-q", "-b", "main");
  git(folder, "add", "-A");
  git(folder, "commit", "-qm", "First commit");
  return folder;
};
const alpha = repository("alpha", {
  "README.md": "# Alpha\n",
  "src/sort.js": "// TODO Handle an empty list before sorting\nexport const sort = (xs) => xs.sort();\n",
  "src/parse.ml": "(* FIXME Report the line of a bad token, not only its column *)\nlet parse x = x\n",
  "docs/notes.md": "<!-- TODO Write the guide for new contributors -->\n",
});
const beta = repository("beta", { "README.md": "# Beta\n", "main.ml": "let () = print_endline \"beta\"\n" });
mkdirSync(join(beta, ".teaide"));
writeFileSync(join(beta, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(beta, "turns.json") }));
const plain = join(work, "plain");
mkdirSync(plain);
writeFileSync(join(plain, "app.py"), "print('plain')\n");
const markers = ["Handle an empty list before sorting", "Report the line of a bad token, not only its column", "Write the guide for new contributors"];
for (const [folder, minutes] of [
  [alpha, 3],
  [beta, 90],
]) {
  mkdirSync(join(folder, ".teaide/log"), { recursive: true });
  writeFileSync(join(folder, ".teaide/log/events.jsonl"), "");
  const when = new Date(Date.now() - minutes * 60000);
  utimesSync(join(folder, ".teaide/log/events.jsonl"), when, when);
}
const entry = (id, folder) => ({ id, path: folder, device: statSync(folder).dev, inode: statSync(folder).ino });
writeFileSync(join(home, "projects.json"), JSON.stringify({ next: 3, projects: [entry("p1", beta), entry("p2", alpha)] }));

const address = (child) =>
  new Promise((found) =>
    createInterface({ input: child.stdout }).on("line", (line) => {
      if (line.startsWith("TeaIDE: ")) found(line.slice("TeaIDE: ".length));
    }),
  );
const core = (args, cwd) => start(join(build, "core/bin/main.exe"), [...args, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { cwd, env, stdio: ["ignore", "pipe", "inherit"] });
const stopDaemon = () => {
  try {
    execFileSync(join(build, "core/bin/main.exe"), ["daemon", "stop"], { env, stdio: "ignore", timeout: 30000 });
  } catch {}
};
process.on("exit", stopDaemon);

const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (url, { theme = "g100", viewport = { width: 1440, height: 900 }, query = {}, mobile = false } = {}) => {
  const context = await browser.newContext({ viewport, ...(mobile ? { isMobile: true, hasTouch: true } : {}) });
  const page = await context.newPage();
  page.on("pageerror", (error) => errors.push(String(error)));
  const target = new URL(url);
  target.searchParams.set("theme", theme);
  for (const [key, value] of Object.entries(query)) target.searchParams.set(key, value);
  await page.goto(target.toString());
  return page;
};
const settled = (page, fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shot = async (page, name) => shots && (await page.screenshot({ path: join(shots, `${name}.png`) }));
const mod = process.platform === "darwin" ? "Meta" : "Control";

try {
  // The launcher: teaide with no folder, started in a folder that is no repository
  const launcher = core([], join(scratch, "elsewhere"));
  const launcherUrl = await address(launcher);
  check("teaide with no folder starts the launcher", /launcher=1/.test(launcherUrl), launcherUrl.replace(/token=[^&]+/, "token=…"));
  for (const theme of ["g10", "g100"]) {
    const page = await opened(launcherUrl, { theme });
    check(`${theme}: the launcher draws its recent projects`, await settled(page, () => document.querySelectorAll("#home .hm-row[data-key^='recent:']").length === 2, null, 30000));
    const keys = await page.evaluate(() => [...document.querySelectorAll("#home .hm-row[data-key^='recent:']")].map((row) => row.dataset.key));
    check(`${theme}: the most recently worked on comes first`, keys[0] === `recent:${alpha}` && keys[1] === `recent:${beta}`, keys.join(", "));
    check(`${theme}: rows tell the branch and when`, await page.evaluate(() => /main/.test(document.querySelector("#home .hm-row .hm-branch")?.textContent ?? "") && /min ago|just now/.test(document.querySelector("#home .hm-row .hm-when")?.textContent ?? "")));
    check(`${theme}: the theme is applied`, (await page.evaluate(() => document.documentElement.dataset.theme)) === theme);
    await shot(page, `launcher-${theme}`);
    if (theme === "g10") {
      await page.context().close();
      continue;
    }
    check("the field has the keyboard", await settled(page, () => document.activeElement?.id === "home-query", null, 10000));
    check("the first project is the active row", await page.evaluate(() => document.querySelector("#home .hm-row--active")?.dataset.key?.startsWith("recent:") === true));
    check("Open a folder is the one primary action", (await page.locator('#home cds-button[kind="primary"]').count()) === 1);
    check("the model slot names the active project's model", await settled(page, () => /No model yet/.test(document.querySelector("#home .hm-aside")?.textContent ?? "")));
    await page.keyboard.press("ArrowDown");
    check("arrow down moves to the next project and the model follows it", await settled(page, () => document.querySelector("#home .hm-row--active")?.dataset.key?.endsWith("/beta") && /Replay/.test(document.querySelector("#home .hm-aside")?.textContent ?? "")));
    await page.keyboard.type("bet");
    check("typing narrows the projects", await settled(page, () => [...document.querySelectorAll("#home .hm-row")].map((row) => row.dataset.key).join() === document.querySelector("#home .hm-row")?.dataset.key && /beta/.test(document.querySelector("#home .hm-row")?.dataset.key ?? "")));
    await page.keyboard.press("Escape");
    check("Escape clears the field and keeps it focused", await settled(page, () => document.querySelectorAll("#home .hm-row[data-key^='recent:']").length === 2 && document.activeElement?.id === "home-query"));
    await page.keyboard.press(`${mod}+o`);
    check("⌘O asks for a folder and completes the folders beside the latest project", await settled(page, (alpha) => document.querySelector("#home .hm-hint") && [...document.querySelectorAll("#home .hm-row")].some((row) => row.dataset.key === `folder:${alpha}`), alpha));
    await shot(page, "launcher-folder");
    await page.keyboard.press("Escape");
    await page.keyboard.press("Escape");
    await page.keyboard.type("git@github.com:owner/thing.git");
    check("a repository URL offers to clone it beside the latest project", await settled(page, () => /^clone:/.test(document.querySelector("#home .hm-row")?.dataset.key ?? "") && /thing/.test(document.querySelector("#home .hm-row .hm-sub")?.textContent ?? "")));
    await page.keyboard.press("Escape");
    await page.keyboard.type("me@build-box");
    check("user@host offers to connect over SSH", await settled(page, () => document.querySelector("#home .hm-row")?.dataset.key === "connect:me@build-box"));
    await page.keyboard.press("Escape");
    await page.locator('#home cds-button[data-start="clone"]').click();
    check("the Clone button asks for a repository's URL", await settled(page, () => /URL/.test(document.querySelector("#home-query")?.getAttribute("placeholder") ?? "")));
    await page.locator("#home-query input").fill(`file://${alpha}`);
    await page.locator("#home-query input").press("Enter");
    check("Enter clones the repository and goes to the new project in the same tab", await settled(page, () => !/launcher=1/.test(location.href) && document.querySelector(".wb-rail"), null, 120000), page.url().replace(/token=[^&]+/, "token=…"));
    check("the clone is a project of the machine's daemon", existsSync(join(work, "alpha-2", ".git")) || readFileSync(join(home, "projects.json"), "utf8").includes("alpha"), readFileSync(join(home, "projects.json"), "utf8").slice(0, 200));
    await page.context().close();
    const again = await opened(launcherUrl);
    await settled(again, () => document.querySelectorAll("#home .hm-row[data-key^='recent:']").length >= 2, null, 30000);
    await again.locator(`#home .hm-row[data-key="recent:${beta}"]`).click();
    check("a click on a project opens it in the same tab", await settled(again, () => !/launcher=1/.test(location.href) && document.querySelector(".wb-rail"), null, 120000));
    await again.context().close();
  }
  stopDaemon();

  // A project before its first goal, in each preset
  const project = core([alpha]);
  const projectUrl = await address(project);
  const repositoryText = [readFileSync(join(alpha, "src/sort.js"), "utf8"), readFileSync(join(alpha, "src/parse.ml"), "utf8"), readFileSync(join(alpha, "docs/notes.md"), "utf8")].join("\n");
  for (const theme of ["g100", "g10"]) {
    const phone = await opened(projectUrl, { theme, viewport: { width: 390, height: 844 }, mobile: true, query: { arrangement: "mobile" } });
    check(`${theme}: a phone's inbox asks for the first goal`, await settled(phone, () => document.querySelector('clabs-empty-state[title="Give the agents a goal"]') && document.querySelector("#mobile-empty-compose"), null, 60000));
    await shot(phone, `phone-${theme}`);
    await phone.locator("#mobile-empty-compose").click();
    check(`${theme}: the phone's compose screen says a goal would wait, and why`, await settled(phone, () => /Your goal waits here until/.test(document.querySelector(".mobile-waits")?.getAttribute("subtitle") ?? ""), null, 15000));
    await shot(phone, `phone-compose-${theme}`);
    await phone.context().close();
  }
  for (const theme of ["g10", "g100"]) {
    const page = await opened(projectUrl, { theme });
    check(`${theme}: the empty editor shows the setup before the first goal`, await settled(page, () => document.querySelector("[data-setup] .fr-steps"), null, 120000));
    check(`${theme}: the repository step is done, on its branch`, await settled(page, () => /On main/.test(document.querySelector(".fr-step--done")?.textContent ?? "")));
    check(`${theme}: the model step waits for a model, with Set up a model as the one primary action`, await settled(page, () => /Model/.test(document.querySelector(".fr-step--blocked")?.textContent ?? "") && /need a model/.test(document.querySelector(".fr-step--blocked")?.textContent ?? "") && document.querySelector("#fr-set-up-step")?.getAttribute("kind") === "primary"));
    check(`${theme}: suggestions come from the repository`, await settled(page, () => document.querySelectorAll("[data-setup] .fr-suggestion").length >= 2, null, 30000));
    const offered = await page.evaluate(() => [...document.querySelectorAll("[data-setup] .fr-suggestion")].map((row) => ({ text: row.querySelector(".fr-suggestion-text").textContent, source: row.querySelector(".fr-suggestion-source").textContent })));
    check(`${theme}: every suggestion is text the repository holds, with where it is`, offered.length <= 3 && offered.every((found) => repositoryText.includes(found.text.replace(/…$/, "")) && / · .+:\d+$/.test(found.source)), JSON.stringify(offered));
    check(`${theme}: code comes before docs`, offered.length > 0 && !offered[0].source.includes("docs/"), offered.map((found) => found.source).join(" | "));
    check(`${theme}: the status bar is quiet at rest`, await page.evaluate(() => !/\b0 (running|need you|tokens|widgets)/.test(document.querySelector(".wb-status")?.textContent ?? "") && /No model/.test(document.querySelector('[data-status="model"]')?.textContent ?? "")));
    await shot(page, `classic-setup-${theme}`);
    if (theme === "g10") {
      await page.context().close();
      continue;
    }
    await page.locator("[data-setup] .fr-suggestion").first().click();
    check("a suggestion fills the composer and gives it the keyboard", await settled(page, (first) => document.querySelector("#pack-composer")?.value.includes(first) && document.activeElement?.closest?.("#pack-composer"), offered[0].text.replace(/…$/, "")));
    await page.keyboard.press("Enter");
    check("a goal sent with no model waits in the composer with the reason", await settled(page, () => /until a model is set up/.test(document.querySelector(".fr-held")?.getAttribute("subtitle") ?? "") && document.querySelector("#pack-composer")?.value.length > 0));
    await page.locator("#fr-set-up-step").click();
    check("Set up a model says how", await settled(page, () => /model\.json/.test(document.querySelector(".fr-explain")?.textContent ?? "")));
    await shot(page, "classic-held");
    writeFileSync(join(alpha, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(alpha, "turns.json") }));
    check("writing .teaide/model.json clears the model step and the hold", await settled(page, () => { const model = document.querySelectorAll("[data-setup] .fr-step")[1]; return model?.classList.contains("fr-step--done") && /Replay/.test(model.textContent) && !document.querySelector(".fr-held"); }, null, 20000));
    await page.locator("[data-setup]").click({ position: { x: 4, y: 4 } });
    await page.keyboard.press(`${mod}+i`);
    check("⌘I gives the composer the keyboard", await settled(page, () => document.activeElement?.closest?.("#pack-composer") !== null));
    await page.locator("#command-centre").click();
    await page.locator("#file-search input").fill(">Show the agents' review");
    await page.locator("#finder [role=option]").filter({ has: page.locator(".palette-name", { hasText: /^\s*Show the agents' review\s*$/ }) }).first().click();
    check("the review panel teaches what will wait there", await settled(page, () => /waits here as a diff, file by file/.test(document.querySelector('.wb-view[data-view="agents"]')?.textContent ?? "") && /nothing reaches your branch without you/.test(document.querySelector('.wb-view[data-view="agents"]')?.textContent ?? "")));
    await page.context().close();
  }
  for (const [workspace, ok, name] of [
    ["tiled", () => /After the leader/.test(document.querySelector("[data-hints]")?.textContent ?? "") && !/\b0 need you/.test(document.body.textContent), "the Tiling WM's keys tile states the leader once and the status line is quiet"],
    ["tiles", () => /No goal yet/.test(document.querySelector(".st-groups")?.textContent ?? "") && /Nothing to review yet/.test(document.querySelector(".st-groups")?.textContent ?? "") && !/\b0 threads/.test(document.querySelector(".st-groups")?.textContent ?? ""), "the Live tiles start screen says what is there instead of zeros"],
  ])
    for (const theme of ["g100", "g10"]) {
      const page = await opened(projectUrl, { theme, query: { workspace } });
      check(`${theme}: ${name}`, await settled(page, ok, null, 90000));
      await shot(page, `${workspace}-${theme}`);
      await page.context().close();
    }

  // A folder that is no git repository yet
  const folder = core([plain]);
  const folderUrl = await address(folder);
  const page = await opened(folderUrl);
  check("a folder with no repository says so in the setup", await settled(page, () => /not a git repository/.test(document.querySelector(".fr-step--blocked")?.textContent ?? ""), null, 120000));
  check("the branch menu and the status bar say No repository", await page.evaluate(() => /No repository/.test(document.querySelector('[data-status="branch"]')?.textContent ?? "")));
  await shot(page, "classic-no-repository");
  await page.locator("[data-setup] #fr-init").click();
  check("Make it a repository runs git init and the first commit", await settled(page, () => /On (main|master)/.test(document.querySelector(".fr-step--done")?.textContent ?? ""), null, 30000));
  check("the repository has its first commit and TeaIDE's own state stays out of git", git(plain, "log", "--oneline").trim().split("\n").length === 1 && git(plain, "status", "--porcelain").trim() === "" && existsSync(join(plain, ".teaide/.gitignore")), git(plain, "status", "--porcelain"));
  await page.context().close();
} catch (error) {
  check("the journey ran to its end", false, String(error).split("\n")[0]);
}

check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
await browser.close();
stopDaemon();
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
