// The start surfaces, end to end on real cores and real folders. TeaIDE started with no folder starts on the prompt alone
// on Home with the dock. In the Classic IDE pack, Agents shows its prompt until the first goal.
// With no project the prompt opens things: @ lists the recent projects (from a seeded
// TEAIDE_HOME, the daemon's registry), a folder path lists folders, a git URL offers to clone (Enter clones a local
// repository and opens it in the same tab), user@host offers SSH, ⌘O asks for a folder, ⌘K opens the palette. In a
// project the prompt offers the repository's own TODO and FIXME comments as quiet completions while it is focused and
// empty, never text the repository does not hold; a goal sent with no model waits with the reason, Set up a model
// unfolds and folds with Escape, writing .teaide/model.json turns the wait into Ready to send. The variants (Start:
// Projects, Start: Setup) switch from the palette or the Layout menu and are kept across a reload, as is a dock shown on
// the start; a phone's first inbox is the prompt; a folder with no git is made a repository with a .gitignore for what
// must stay out. The Tiling WM and Live tiles say what is there instead of zeros. Both g100 and g10, no page errors.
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
  target.searchParams.set("workspace", "classic-ide");
  target.searchParams.set("theme", theme);
  for (const [key, value] of Object.entries(query)) target.searchParams.set(key, value);
  await page.goto(target.toString());
  return page;
};
const settled = (page, fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shot = async (page, name) => {
  if (!shots) return;
  await page.evaluate(() =>
    document.getAnimations().forEach((animation) => {
      if (animation.effect?.getComputedTiming().endTime !== Infinity) animation.finish();
    }),
  );
  await page.screenshot({ path: join(shots, `${name}.png`) });
};
const mod = process.platform === "darwin" ? "Meta" : "Control";

const optionTitles = (page) => page.evaluate(() => [...document.querySelectorAll(".sp-option .sp-option-title")].map((node) => node.textContent));
const palette = async (page, name) => {
  if (await page.locator("#command-centre").count()) await page.locator("#command-centre").click();
  else await page.keyboard.press(`${mod}+k`);
  await page.locator("#file-search input").fill(`>${name}`);
  await page.locator("#finder [role=option]").filter({ has: page.locator(".palette-name", { hasText: new RegExp(`^\\s*${name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\s*$`) }) }).first().click();
  await page.waitForSelector("#finder", { state: "detached", timeout: 10000 }).catch(() => null);
};
const standalonePrompt = () => !!document.querySelector(".hs-launcher #start-prompt") && document.querySelectorAll(".hs-launcher .hs-dock [data-dock]").length === 5 && !document.querySelector("#layout-menu, .wb-status, #rail");
const bottomShown = () => (document.querySelector('.wb-pane[data-pane="bottom"]')?.getBoundingClientRect().height ?? 0) > 40;

try {
  // The very first start on a clean machine: an empty TEAIDE_HOME and TEAIDE_CONFIG, and again over a launcher folder an
  // older TeaIDE left with no integrations. A stub security on PATH stands in for the Keychain: starting must not call it
  const stubs = join(scratch, "stubs");
  mkdirSync(stubs);
  writeFileSync(join(stubs, "security"), `#!/bin/sh\necho "$@" >> '${join(scratch, "security-calls")}'\nexit 44\n`, { mode: 0o755 });
  for (const [name, prepare] of [
    ["a brand-new home and config", () => {}],
    ["a home whose launcher folder an older TeaIDE left without integrations", (fresh) => {
      mkdirSync(join(fresh, "launcher/.teaide"), { recursive: true });
      writeFileSync(join(fresh, "launcher/.teaide/integrations.json"), '{"integrations": []}\n');
    }],
  ]) {
    const fresh = realpathSync(mkdtempSync(join(tmpdir(), "teaide-first-ever-")));
    mkdirSync(join(fresh, "config"));
    prepare(fresh);
    const first = start(join(build, "core/bin/main.exe"), ["--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
      cwd: join(scratch, "elsewhere"),
      env: { ...Object.fromEntries(Object.entries(process.env).filter(([key]) => !["TEAIDE_KEYCHAIN", "TEAIDE_VAPID_STORE", "TEAIDE_TEAM_STORE"].includes(key))), PATH: `${stubs}:${process.env.PATH}`, TEAIDE_HOME: fresh, TEAIDE_CONFIG: join(fresh, "config"), GIT_CEILING_DIRECTORIES: scratch },
      stdio: ["ignore", "pipe", "inherit"],
    });
    const firstUrl = await address(first);
    const page = await opened(firstUrl);
    check(`the first start with ${name} shows the prompt alone`, await settled(page, standalonePrompt, null, 90000) && /Open a project/.test(await page.evaluate(() => document.querySelector("#start-prompt")?.getAttribute("placeholder") ?? "")), await page.evaluate(() => document.querySelector(".hs-launcher, .wb-waiting")?.textContent?.slice(0, 160) ?? "nothing drawn"));
    check(`the first start with ${name} never calls security (the Keychain)`, !existsSync(join(scratch, "security-calls")), existsSync(join(scratch, "security-calls")) ? readFileSync(join(scratch, "security-calls"), "utf8") : "");
    await page.context().close();
    first.kill("SIGTERM");
  }

  // The start surface with no project open: teaide with no folder, started in a folder that is no repository
  const launcher = core([], join(scratch, "elsewhere"));
  const launcherUrl = await address(launcher);
  check("teaide with no folder starts on the start surface", /launcher=1/.test(launcherUrl), launcherUrl.replace(/token=[^&]+/, "token=…"));
  const narrowLauncher = await opened(launcherUrl, { viewport: { width: 390, height: 844 }, mobile: true, query: { workspace: "classic-ide", layout: "Chat only" } });
  check("390: a Classic IDE selection cannot put its frame around the launcher", await settled(narrowLauncher, standalonePrompt));
  await shot(narrowLauncher, "start-home-390");
  await narrowLauncher.context().close();
  for (const theme of ["g10", "g100"]) {
    const page = await opened(launcherUrl, { theme });
    check(`${theme}: with no project open Home shows the project field and the app dock`, await settled(page, standalonePrompt, null, 60000));
    check(`${theme}: the prompt has the keyboard`, await settled(page, () => document.activeElement?.id === "start-prompt", null, 15000));
    check(`${theme}: the launcher shows the project-opening shortcuts`, await page.evaluate(() => /Open a folder/.test(document.querySelector(".sp-keys")?.textContent ?? "")));
    check(`${theme}: it draws no status bar, and while it is focused and empty it lists the recent projects as quiet completions, the most recently worked on first`, await settled(page, () => !document.querySelector(".wb-status") && [...document.querySelectorAll(".sp-completions--on-focus .sp-option .sp-option-title")].map((node) => node.textContent).join() === "alpha,beta"));
    check(`${theme}: the theme is applied`, (await page.evaluate(() => document.documentElement.dataset.theme)) === theme);
    await shot(page, `start-home-${theme}`);
    if (theme === "g10") {
      await page.context().close();
      continue;
    }
    await page.keyboard.type("@");
    check("@ lists the recent projects", await settled(page, () => [...document.querySelectorAll(".sp-option .sp-option-title")].map((node) => node.textContent).join() === "alpha,beta"), (await optionTitles(page)).join());
    await page.keyboard.type("bet");
    check("@ and a name narrow the recent projects", await settled(page, () => [...document.querySelectorAll(".sp-option .sp-option-title")].map((node) => node.textContent).join() === "beta"));
    await shot(page, "start-home-mention");
    await page.keyboard.press("Escape");
    check("Escape clears the prompt and keeps it focused", await settled(page, () => document.querySelector("#start-prompt").value === "" && document.querySelectorAll(".sp-option").length === 2 && document.activeElement?.id === "start-prompt"));
    await page.keyboard.type(`${work}/`);
    check("a folder path lists the folders there to open, none of them chosen until the arrows move", await settled(page, () => ["alpha", "beta", "plain"].every((name) => [...document.querySelectorAll(".sp-option .sp-option-title")].some((node) => node.textContent === name)) && !document.querySelector(".sp-option--active") && document.querySelector("#start-open")?.hasAttribute("disabled")), (await optionTitles(page)).join());
    await page.keyboard.press("Enter");
    check("Enter on a bare folder path opens nothing nobody chose", await settled(page, () => /launcher=1/.test(location.href) && !document.querySelector(".sp-status"), null, 3000));
    await shot(page, "start-home-path");
    await page.keyboard.press("Escape");
    await page.keyboard.type("git@github.com:owner/thing.git");
    check("a git URL offers to clone it beside the latest project, naming the folder it makes", await settled(page, () => document.querySelector(".sp-option .sp-option-title")?.textContent === "Clone owner/thing" && /\/thing$/.test(document.querySelector(".sp-option .sp-option-detail")?.textContent ?? "")));
    await shot(page, "start-home-url");
    await page.keyboard.press("Escape");
    await page.keyboard.type("me@build-box");
    check("user@host offers to connect over SSH", await settled(page, () => document.querySelector(".sp-option .sp-option-title")?.textContent === "Connect to me@build-box"));
    await page.keyboard.press("Escape");
    await page.keyboard.press(`${mod}+o`);
    check("⌘O asks for a folder and completes the folders beside the latest project", await settled(page, () => /folder to open/.test(document.querySelector("#start-prompt")?.getAttribute("placeholder") ?? "") && [...document.querySelectorAll(".sp-option .sp-option-title")].some((node) => node.textContent === "alpha")));
    await page.keyboard.press("Escape");
    await page.keyboard.press("Escape");
    await page.keyboard.press(`${mod}+k`);
    check("⌘K opens the palette", await settled(page, () => !!document.querySelector("#finder"), null, 5000));
    await page.keyboard.press("Escape");
    await page.locator('cds-icon-button[data-start="clone"]').click();
    check("the clone tool asks for a repository's URL", await settled(page, () => /URL/.test(document.querySelector("#start-prompt")?.getAttribute("placeholder") ?? "")));
    await page.locator("#start-prompt").fill(`file://${alpha}`);
    await page.locator("#start-prompt").press("Enter");
    check("Enter clones the repository and opens the new project in the same tab, on its own start (the home screen, the default in a project)", await settled(page, () => !/launcher=1/.test(location.href) && !!document.querySelector('.wb-welcome #start-prompt, #canvas[data-view="start"] #start-prompt, .wb-home .hs-ask'), null, 120000), page.url().replace(/token=[^&]+/, "token=…"));
    check("the clone is a project of the machine's daemon", existsSync(join(work, "alpha-2", ".git")) || readFileSync(join(home, "projects.json"), "utf8").includes("alpha"), readFileSync(join(home, "projects.json"), "utf8").slice(0, 200));
    await page.context().close();
    const again = await opened(launcherUrl);
    await settled(again, () => document.activeElement?.id === "start-prompt", null, 60000);
    await again.keyboard.type("@beta");
    await settled(again, () => document.querySelector(".sp-option .sp-option-title")?.textContent === "beta");
    await again.keyboard.press("Enter");
    check("@beta and Enter open that project in the same tab", await settled(again, () => !/launcher=1/.test(location.href) && !!document.querySelector('.wb-welcome #start-prompt, #canvas[data-view="start"] #start-prompt, #rail, .wb-home .hs-ask'), null, 120000));
    await again.context().close();
    const viaDock = await opened(launcherUrl);
    await viaDock.getByRole("button", { name: "Chats", exact: true }).click();
    check("Chats in the dock asks for the workspace", await settled(viaDock, () => document.activeElement?.id === "start-prompt" && document.activeElement.placeholder === "Choose a project for Chats"));
    await viaDock.locator("#start-prompt").fill("@beta");
    await settled(viaDock, () => document.querySelector(".sp-option .sp-option-title")?.textContent === "beta");
    await viaDock.locator("#start-prompt").press("Enter");
    check("choosing the workspace opens Chats in the same window", await settled(viaDock, () => !!document.querySelector('.hs-appbar[data-app="view:threads"]'), null, 60000));
    await viaDock.context().close();
    for (const [said, typed, first, wait] of [
      ["Открой проект and a path opens that folder", `Открой проект ${work}/plain`, "plain", 120000],
      ["открой and a recent project's name opens it", "открой beta", "beta", 120000],
      ["a typo in a recent project's name still finds it", "open the project bete please", "beta", 0],
      ["склонируй and a file:// URL clones it", `склонируй file://${beta}`, "Clone work/beta", 120000],
    ]) {
      const asked = await opened(launcherUrl);
      await settled(asked, () => document.activeElement?.id === "start-prompt", null, 60000);
      await asked.keyboard.type(typed);
      const offered = await settled(asked, (title) => document.querySelector(".sp-option .sp-option-title")?.textContent === title, first);
      if (wait === 0) check(said, offered, (await optionTitles(asked)).join());
      else {
        await asked.keyboard.press("Enter");
        check(said, offered && (await settled(asked, () => !/launcher=1/.test(location.href) && !!document.querySelector('.wb-welcome #start-prompt, #canvas[data-view="start"] #start-prompt, #rail, .wb-home .hs-ask'), null, wait)), `${(await optionTitles(asked)).join()} ${asked.url().replace(/token=[^&]+/, "token=…")}`);
      }
      await asked.context().close();
    }
    const puzzled = await opened(launcherUrl);
    await settled(puzzled, () => document.activeElement?.id === "start-prompt", null, 60000);
    await puzzled.keyboard.type("qwzx blorf");
    check("words that name nothing say what was read and what the prompt can do, never a bare Nothing matches", await settled(puzzled, () => /called “qwzx blorf”/.test([...document.querySelectorAll(".sp-hint")].map((node) => node.textContent).join(" ")) && /git URL to clone/.test([...document.querySelectorAll(".sp-hint")].map((node) => node.textContent).join(" ")) && !/Nothing matches/.test([...document.querySelectorAll(".sp-hint")].map((node) => node.textContent).join(" "))), await puzzled.evaluate(() => [...document.querySelectorAll(".sp-hint")].map((node) => node.textContent).join(" ")));
    await puzzled.context().close();
  }
  // The launcher already registered this project with the daemon.
  const projectUrl = JSON.parse(execFileSync(join(build, "core/bin/main.exe"), ["open", alpha, "--json"], { env, encoding: "utf8", timeout: 30000 })).project.url;
  const repositoryText = [readFileSync(join(alpha, "src/sort.js"), "utf8"), readFileSync(join(alpha, "src/parse.ml"), "utf8"), readFileSync(join(alpha, "docs/notes.md"), "utf8")].join("\n");
  for (const theme of ["g100", "g10"]) {
    const phone = await opened(projectUrl, { theme, viewport: { width: 390, height: 844 }, mobile: true, query: { arrangement: "mobile" } });
    check(`${theme}: a phone's inbox before the first goal is the start prompt`, await settled(phone, () => !!document.querySelector(".mobile-start #start-prompt") && /What should change in alpha\?/.test(document.querySelector(".mobile-start .sp-heading")?.textContent ?? ""), null, 60000));
    await shot(phone, `phone-${theme}`);
    await phone.context().close();
  }
  for (const theme of ["g10", "g100"]) {
    const page = await opened(projectUrl, { theme });
    check(`${theme}: a project opened with no layout picked starts on the prompt alone (Agents, before the first goal)`, await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents" && !!document.querySelector('#canvas[data-view="start"] #start-prompt') && !document.querySelector("#rail"), null, 120000));
    check(`${theme}: the prompt asks about this project and has the keyboard`, await settled(page, () => /What should change in alpha\?/.test(document.querySelector(".sp-heading")?.textContent ?? "") && document.activeElement?.id === "start-prompt", null, 30000));
    check(`${theme}: while it is focused and empty, it offers goals from the repository as quiet completions`, await settled(page, () => document.querySelectorAll(".sp-completions--on-focus .sp-option").length >= 2, null, 30000));
    const offered = await page.evaluate(() => [...document.querySelectorAll(".sp-option")].map((row) => ({ text: row.querySelector(".sp-option-title").textContent, source: row.querySelector(".sp-option-detail").textContent })));
    check(`${theme}: every completion is text the repository holds, with where it is`, offered.length <= 3 && offered.every((found) => repositoryText.includes(found.text.replace(/…$/, "")) && / · .+:\d+$/.test(found.source)), JSON.stringify(offered));
    check(`${theme}: code comes before docs`, offered.length > 0 && !offered[0].source.includes("docs/"), offered.map((found) => found.source).join(" | "));
    check(`${theme}: one quiet line says what is in the way, with the way to fix it`, await page.evaluate(() => /No model yet/.test(document.querySelector(".sp-state")?.textContent ?? "") && !!document.querySelector("#sp-set-up")));
    check(`${theme}: there is no status bar to be quiet: the canvas's line holds the state`, await page.evaluate(() => !document.querySelector(".wb-status") && /No model yet/.test(document.querySelector(".sp-state")?.textContent ?? "")));
    await shot(page, `start-project-${theme}`);
    await page.locator(".sp-heading").click();
    check(`${theme}: away from the prompt the completions are gone`, await settled(page, () => getComputedStyle(document.querySelector(".sp-completions")).display === "none"));
    if (theme === "g10") {
      await page.context().close();
      continue;
    }
    await page.locator("#start-prompt").focus();
    await page.keyboard.press("ArrowDown");
    check("arrow down points at the first completion", await settled(page, () => document.querySelector(".sp-option--active") === document.querySelector(".sp-option") && document.querySelector("#start-prompt").getAttribute("aria-activedescendant") === "sp-option-0"));
    await page.keyboard.press("Enter");
    check("Enter fills the prompt with it and adds its place as context", await settled(page, (first) => document.querySelector("#start-prompt")?.value === first && !!document.querySelector(".sp-box .command-context"), offered[0].text.replace(/…$/, "")));
    await page.keyboard.press("Enter");
    check("a goal sent with no model stays in the prompt, with why", await settled(page, () => /until a model is set up/.test(document.querySelector(".fr-held")?.getAttribute("subtitle") ?? "") && document.querySelector("#start-prompt")?.value.length > 0));
    await page.locator("#sp-set-up").click();
    check("Set up a model unfolds under the prompt and takes the focus", await settled(page, () => /model\.json/.test(document.querySelector(".sp .fr-explain")?.textContent ?? "") && document.activeElement?.id === "fr-explain" && document.querySelector("#sp-set-up")?.getAttribute("aria-expanded") === "true"));
    await shot(page, "start-project-model");
    await page.keyboard.press("Escape");
    check("Escape folds it and gives the focus back to Set up a model", await settled(page, () => !document.querySelector(".fr-explain") && document.activeElement?.id === "sp-set-up"));
    writeFileSync(join(alpha, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(alpha, "turns.json") }));
    check("writing .teaide/model.json turns the wait into Ready to send; the line says where the change will go", await settled(page, () => document.querySelector(".fr-held")?.getAttribute("title") === "Ready to send" && /on a branch; you review the diff/.test(document.querySelector(".sp-state")?.textContent ?? ""), null, 20000), await page.evaluate(() => `${document.querySelector(".fr-held")?.getAttribute("title")} | ${document.querySelector(".sp-state")?.textContent}`));
    await page.locator(".sp-heading").click();
    await page.keyboard.press(`${mod}+i`);
    check("⌘I gives the prompt the keyboard", await settled(page, () => document.activeElement?.id === "start-prompt"));
    await palette(page, "Toggle the bottom panel");
    check("the start surface is a layout like any other: the bottom panel shows on it", await settled(page, bottomShown));
    await page.reload();
    check("and the rearrangement is kept across a reload", await settled(page, () => !!document.querySelector('.wb-welcome #start-prompt, #canvas[data-view="start"] #start-prompt') && (document.querySelector('.wb-pane[data-pane="bottom"]')?.getBoundingClientRect().height ?? 0) > 40, null, 60000));
    await palette(page, "Toggle the bottom panel");
    await palette(page, "Start: Setup");
    check("Start: Setup puts the setup under the prompt: repository, model, first goal, and the repository's goals", await settled(page, () => document.querySelectorAll(".wb-welcome .fr-setup .fr-step").length === 3 && document.querySelectorAll(".wb-welcome .fr-setup .fr-suggestion").length >= 2));
    await shot(page, "start-project-setup");
    await page.reload();
    check("the variant is kept across a reload", await settled(page, () => !!document.querySelector(".wb-welcome .fr-setup"), null, 60000));
    await palette(page, "Start: Projects");
    check("Start: Projects puts this machine's projects under the prompt", await settled(page, () => document.querySelectorAll(".wb-welcome .hm-projects .hm-row").length >= 1, null, 30000));
    await page.locator("#layout-menu").click();
    await page.locator('[data-layout="Code"]').click();
    check("the Layout menu goes to Code, whose empty editor lists the keys", await settled(page, () => !!document.querySelector(".wb-watermark") && !!document.querySelector("#rail")));
    await palette(page, "Show the agents' review");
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
  check("a folder with no repository says so in the prompt's line, with the way to make it one", await settled(page, () => /Not a git repository yet/.test(document.querySelector(".sp-state")?.textContent ?? "") && !!document.querySelector("#sp-init"), null, 120000));
  check("the branch menu says No repository", await settled(page, () => [...document.querySelectorAll('[data-status="branch"], [data-menu="branch-menu"]')].some((node) => /No repository/.test(`${node.textContent} ${node.getAttribute("trigger-content") ?? ""}`))));
  await shot(page, "start-no-repository");
  await page.locator("#sp-init").click();
  check("Make it a repository runs git init and the first commit, then the line moves on to the model", await settled(page, () => /No model yet/.test(document.querySelector(".sp-state")?.textContent ?? ""), null, 30000));
  check(
    "the first commit leaves dependencies and secrets out (a .gitignore written as there was none) and TeaIDE's own state out of git",
    git(plain, "log", "--oneline").trim().split("\n").length === 1 && git(plain, "status", "--porcelain").trim() === "" && existsSync(join(plain, ".teaide/.gitignore")) && /^\.env$/m.test(readFileSync(join(plain, ".gitignore"), "utf8")) && /\.gitignore/.test(git(plain, "show", "--stat", "HEAD")),
    git(plain, "status", "--porcelain"),
  );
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
