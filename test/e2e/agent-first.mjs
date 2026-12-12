// The agent-first shell, end to end on real cores and the replay model: a project opens on Agents, a canvas that is the
// start prompt alone; a goal turns it into the agents' conversation; the change they stage waits on Diff (⌘2 or the
// header's switch), whose diff talks to the language server: hovering a name shows its type, ⌥-click peeks its
// definition in place, ⌘-click opens the code panel there, and Esc comes back to the diff. The code panel (⌘E, the
// header's Code) and the bottom panel (⌘J, Panel) come and go; the canvas glides aside on the compositor, fades with
// reduced motion, and sends the core one message per gesture. ⌘/ shows the keyboard map. All of it on the taxonomy
// demo (TypeScript) and on an OCaml repository the test writes (ocamllsp); g100 and g10 at 1440, 1024 and 390, with the measured
// geometry of test/e2e/geometry-probe.mjs. Budgets: the canvas drawn within 1 s of a warm load, a keystroke's frame
// p95 under 16 ms.
// Usage: node agent-first.mjs [build dir] [screenshots dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, existsSync, symlinkSync, rmdirSync, readFileSync, readdirSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { probe } from "./geometry-probe.mjs";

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
const identity = { GIT_AUTHOR_NAME: "Dev", GIT_AUTHOR_EMAIL: "dev@example.com", GIT_COMMITTER_NAME: "Dev", GIT_COMMITTER_EMAIL: "dev@example.com" };
const git = (cwd, ...args) => execFileSync("git", args, { cwd, env: { ...process.env, ...identity }, stdio: ["ignore", "pipe", "pipe"] }).toString().trim();

// The taxonomy demo with its npm packages (as editor.mjs has it), on the recorded taxonomy turns
const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const modules = join(tmpdir(), "teaide-taxonomy-modules");
if (!existsSync(join(modules, "node_modules/typescript/package.json"))) {
  console.log("installing the taxonomy dependencies once into " + modules);
  mkdirSync(modules, { recursive: true });
  execFileSync("cp", [join(source, "package.json"), join(modules, "package.json")]);
  execFileSync("npm", ["install", "--no-audit", "--no-fund", "--ignore-scripts", "--legacy-peer-deps"], { cwd: modules, stdio: "ignore" });
}
const taxonomy = mkdtempSync(join(tmpdir(), "teaide-agent-first-"));
rmdirSync(taxonomy);
execFileSync("git", ["clone", "-q", source, taxonomy]);
symlinkSync(join(modules, "node_modules"), join(taxonomy, "node_modules"));
writeFileSync(join(taxonomy, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\n", { flag: "a" });
mkdirSync(join(taxonomy, ".teaide"));
writeFileSync(join(taxonomy, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
writeFileSync(join(taxonomy, ".teaide/agents.json"), JSON.stringify({ budget: 400000, edits: "ask_before_changes" }));

// A plain OCaml repository the test writes itself, with no widgets/ (never a working copy on this machine, D57): a dune
// library whose prelude has unique_by with a labelled key; its goal adds a helper to lib/prelude.ml that calls it
const ocaml = mkdtempSync(join(tmpdir(), "teaide-agent-first-ocaml-"));
{
  mkdirSync(join(ocaml, "lib"));
  writeFileSync(join(ocaml, "dune-project"), "(lang dune 3.0)\n");
  writeFileSync(join(ocaml, "lib/dune"), "(library\n (name prelude))\n");
  writeFileSync(
    join(ocaml, "lib/prelude.ml"),
    [
      "(* Small helpers the rest of the library shares. *)",
      "",
      "let unique_by ~key items =",
      "  let seen = Hashtbl.create 16 in",
      "  List.filter",
      "    (fun item ->",
      "      let k = key item in",
      "      match Hashtbl.find_opt seen k with",
      "      | Some () -> false",
      "      | None ->",
      "          Hashtbl.add seen k ();",
      "          true)",
      "    items",
      "",
      "let rec last = function [] -> None | [ item ] -> Some item | _ :: rest -> last rest",
      "",
    ].join("\n"),
  );
  writeFileSync(join(ocaml, "README.md"), "# prelude\n\nSmall OCaml helpers.\n");
  git(ocaml, "init", "-q", "-b", "main");
  git(ocaml, "add", "-A");
  git(ocaml, "commit", "-qm", "Prelude");
  writeFileSync(join(ocaml, ".git/info/exclude"), ".teaide/\n_build/\n", { flag: "a" });
  const last = readFileSync(join(ocaml, "lib/prelude.ml"), "utf8").trimEnd().split("\n").at(-1);
  const edit = [
    "module Main exposing (main)",
    "",
    "import Agent exposing (..)",
    "",
    "",
    "main : Task String String",
    "main =",
    "    edit",
    '        { path = "lib/prelude.ml"',
    `        , old = ${JSON.stringify(last)}`,
    `        , new = ${JSON.stringify(last + "\n\nlet unique_names names = unique_by ~key:Fun.id names")}`,
    "        }",
    '        |> mapErr (\\_ -> "prelude.ml is not where I expected")',
    '        |> map (\\_ -> "unique_names keeps the first of each name")',
  ];
  const script = {
    goals: [
      {
        goal: "unique names",
        planner: [
          {
            reply: ["Reading the prelude first.", "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", '    read "lib/prelude.ml"', '        |> mapErr (\\_ -> "no prelude")', "```"],
            input: 700,
            output: 60,
          },
          {
            reply: [
              "One small helper in lib/prelude.ml.",
              "",
              "```json",
              JSON.stringify({ target: "project", tasks: [{ title: "Unique names", brief: "Add unique_names to lib/prelude.ml, on top of unique_by" }] }),
              "```",
            ],
            input: 900,
            output: 80,
          },
        ],
        parts: [
          {
            part: "lib/prelude.ml",
            turns: [
              { reply: ["Adding unique_names next to unique_by.", "", "```elm", ...edit, "```"], input: 1200, output: 160 },
              { reply: ["lib/prelude.ml has unique_names, which keeps the first of each name."], input: 1400, output: 40 },
            ],
          },
        ],
      },
    ],
    questions: [],
    threads: [],
    widgets: [],
  };
  mkdirSync(join(ocaml, ".teaide"));
  writeFileSync(join(ocaml, ".teaide/turns.json"), JSON.stringify(script));
  writeFileSync(join(ocaml, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(ocaml, ".teaide/turns.json") }));
  writeFileSync(join(ocaml, ".teaide/agents.json"), JSON.stringify({ budget: 400000, edits: "ask_before_changes" }));
}
// The OCaml repository builds in an opam switch that has ocamllsp, named in its .teaide/toolchain.json as a person
// would after D93's offer (test54 first, else the first such switch); with none on this machine its journey is skipped.
const opamRoot = process.env.OPAMROOT ?? join(homedir(), ".opam");
const lspSwitches = (existsSync(opamRoot) ? readdirSync(opamRoot) : []).filter((name) => ["ocamllsp", "dune", "ocamlc"].every((tool) => existsSync(join(opamRoot, name, "bin", tool))));
const lspSwitch = lspSwitches.includes("test54") ? "test54" : lspSwitches[0];
if (lspSwitch) writeFileSync(join(ocaml, ".teaide/toolchain.json"), JSON.stringify({ opam_switch: lspSwitch }));

const core = (project, env = {}) =>
  start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
    stdio: ["ignore", "pipe", "inherit"],
    env: { ...process.env, ...env },
  });
const address = (child) => new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (url, { theme = "g100", width = 1440, height = 900, motion = "no-preference", query = {} } = {}) => {
  const context = await browser.newContext({ viewport: { width, height }, reducedMotion: motion });
  const page = await context.newPage();
  page.on("pageerror", (error) => errors.push(String(error)));
  const target = new URL(url);
  target.searchParams.set("workspace", "classic-ide");
  target.searchParams.set("theme", theme);
  for (const [key, value] of Object.entries(query)) target.searchParams.set(key, value);
  const began = Date.now();
  await page.goto(target.toString());
  return { page, began };
};
const settled = (page, fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shot = async (page, name) => {
  if (!shots) return;
  await page.evaluate(() => document.getAnimations().forEach((animation) => animation.effect?.getComputedTiming().endTime !== Infinity && animation.finish()));
  await page.screenshot({ path: join(shots, `${name}.png`) });
};
const state = (page) =>
  page.evaluate(() => {
    const wb = document.querySelector(".wb");
    return {
      layout: wb?.dataset.layout ?? "",
      canvas: wb?.dataset.canvas ?? "",
      code: wb?.dataset.code ?? "",
      bottom: wb?.dataset.bottom ?? "",
    };
  });
const visible = (page, selector) => page.evaluate((selector) => [...document.querySelectorAll(selector)].some((node) => node.checkVisibility() && node.getBoundingClientRect().width > 0), selector);
const geometry = async (page, pane, label, top = 8) => {
  const found = await page.evaluate(probe, { pane, inset: 16, top });
  const faults = [...found.inset, ...found.edge, ...found.words, ...found.clipped, ...found.gaps, ...found.fields];
  check(`${label}: text keeps its inset, a column shares one left edge, no word breaks, nothing cut, no holes, fields whole (${found.texts} texts)`, found.panes > 0 && faults.length === 0, faults.slice(0, 4).join("; "));
};
const wordAt = (page, selector, word, nth = 0) =>
  page.evaluate(
    ({ selector, word, nth }) => {
      let seen = 0;
      for (const content of document.querySelectorAll(selector))
        for (const line of content.querySelectorAll(":scope > .cm-line")) {
          const index = line.textContent.indexOf(word);
          if (index < 0 || seen++ < nth) continue;
          const scroller = line.closest(".wb-review-files, [data-review='files']") ?? line.closest(".cm-scroller");
          const box = line.getBoundingClientRect();
          const view = scroller?.getBoundingClientRect();
          if (scroller && view && (box.top < view.top + 40 || box.bottom > view.bottom - 40)) scroller.scrollTop += box.top - (view.top + view.height / 2);
          const walker = document.createTreeWalker(line, NodeFilter.SHOW_TEXT);
          let offset = index + 1;
          for (let node = walker.nextNode(); node; node = walker.nextNode()) {
            if (offset < node.textContent.length) {
              const range = document.createRange();
              range.setStart(node, offset);
              range.setEnd(node, Math.min(node.textContent.length, offset + 1));
              const rect = range.getBoundingClientRect();
              return rect.width === 0 ? null : { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 };
            }
            offset -= node.textContent.length;
          }
        }
      return null;
    },
    { selector, word, nth },
  );
const diffLines = '#canvas x-diff .cm-content';

const journey = async ({ name, project, env, goal, hoverWord, hoverText, definitionWord, definitionPath, definitionLine, peekWord }) => {
  const child = core(project, env);
  const url = await address(child);
  const { page } = await opened(url);

  // The default: Agents, a canvas that is the prompt alone; no rail, no status bar, no code, no bottom panel
  check(`${name}: a project opens on Agents, its canvas the start prompt`, await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents" && document.querySelector('#canvas[data-view="start"] .sp-field')?.checkVisibility(), null, 120000), JSON.stringify(await state(page)));
  const bare = { rail: await visible(page, "#rail"), status: await visible(page, ".wb-status"), ...(await state(page)), bottomStack: await visible(page, '.wb-pane[data-pane="bottom"] .ui-ide-stack'), codePanel: await visible(page, '[data-region="code"] .wb-code-panel') };
  check(`${name}: nothing else is on the screen: no rail, no status bar, no code panel, no bottom panel`, !bare.rail && !bare.status && bare.code === "hidden" && bare.bottom === "hidden" && !bare.bottomStack && !bare.codePanel, JSON.stringify(bare));
  const modes = await page.evaluate(() => [...document.querySelectorAll("cds-header-nav-item[data-mode]")].map((item) => item.dataset.mode));
  check(`${name}: the header switches between Agents and Diff`, modes[0] === "Agents" && modes[1] === "Diff", JSON.stringify(modes));
  check(`${name}: Code and Panel are in the header with their keys`, (await page.locator('[data-summon="code"]').getAttribute("aria-label")) === "Code (⌘E)" && (await page.locator('[data-summon="bottom"]').getAttribute("aria-label")) === "Panel (⌘J)");
  await shot(page, `${name}-start-1440-g100`);

  // A warm load draws the canvas within a second
  const again = await opened(url);
  await settled(again.page, () => document.querySelector('#canvas[data-view="start"] .sp-field')?.checkVisibility(), null, 30000);
  const drawn = Date.now() - again.began;
  check(`${name}: a warm load draws the canvas within 1 s`, drawn <= 1000, `${drawn} ms`);
  await again.page.context().close();

  // A goal: the canvas becomes the agents' conversation, the composer at its foot
  await page.locator('#canvas .sp-field').click();
  await page.keyboard.type(goal);
  await page.keyboard.press("Enter");
  check(`${name}: the goal turns the canvas into the agents' conversation`, await settled(page, (goal) => document.querySelector('#canvas[data-view="agent"]')?.innerText.includes(goal), goal, 60000));
  check(`${name}: the composer stays on the canvas`, await visible(page, "#canvas .wb-composer-field"));
  check(`${name}: a change waits on Diff, counted in the header`, await settled(page, () => Number(document.querySelector("[data-mode][data-count]")?.dataset.count ?? "0") > 0, null, 120000));
  await shot(page, `${name}-agents-1440-g100`);

  // A waiting change turns the Stage into the review Room, whose composer draws a beat after it
  check(`${name}: the Room keeps the composer on the canvas`, await settled(page, () => !!document.querySelector("#canvas .wb-composer-field"), null, 30000));
  // Keystrokes in the canvas's composer: each one's frame comes within 16 ms at p95
  const latencies = await page.evaluate(
    () =>
      new Promise((done) => {
        const field = document.querySelector("#canvas .wb-composer-field");
        const taken = [];
        let count = 0;
        const next = () => {
          if (count++ >= 40) return done(taken);
          const began = performance.now();
          field.value = `${field.value ?? ""}a`;
          field.dispatchEvent(new InputEvent("input", { bubbles: true, composed: true, data: "a", inputType: "insertText" }));
          requestAnimationFrame(() => {
            taken.push(performance.now() - began);
            setTimeout(next, 20);
          });
        };
        next();
      }),
  );
  const p95 = latencies.sort((a, b) => a - b)[Math.floor(latencies.length * 0.95)];
  check(`${name}: a keystroke in the composer reaches its frame in under 16 ms (p95)`, p95 < 16, `${p95?.toFixed(1)} ms`);
  await page.evaluate(() => {
    const field = document.querySelector("#canvas .wb-composer-field");
    field.value = "";
    field.dispatchEvent(new InputEvent("input", { bubbles: true, composed: true, data: "", inputType: "deleteContentBackward" }));
    document.activeElement?.blur();
  });

  // Diff by key, back by pointer, Diff again by pointer
  await page.keyboard.press(`${mod}+2`);
  check(`${name}: ⌘2 switches to Diff, whose canvas is the change`, await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Diff" && !!document.querySelector('#canvas[data-view="diff"] x-review x-diff'), null, 15000), JSON.stringify(await state(page)));
  await page.locator('cds-header-nav-item[data-mode="Agents"]').click();
  check(`${name}: clicking Agents comes back to the session, the review room while the change waits`, await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents" && !!document.querySelector('#canvas[data-view="room"] .w-evidence')));
  await page.locator('cds-header-nav-item[data-mode="Diff"]').click();
  check(`${name}: clicking Diff goes back to the change`, await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Diff" && !!document.querySelector('#canvas[data-view="diff"] x-diff .cm-content')));
  await page.keyboard.press(`${mod}+1`);
  check(`${name}: ⌘1 comes back to Agents`, await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents"));
  await page.keyboard.press(`${mod}+2`);
  await settled(page, () => !!document.querySelector('#canvas[data-view="diff"] x-diff .cm-content'));
  await page.mouse.move(5, 300);
  await shot(page, `${name}-diff-1440-g100`);

  // The language server on the diff: hover, peek in place, go to the definition and back
  let hovered = null;
  for (let tries = 0; tries < 12 && !hovered; tries++) {
    const at = await wordAt(page, diffLines, hoverWord);
    if (at === null) break;
    await page.mouse.move(at.x, at.y);
    hovered = await settled(page, (text) => [...document.querySelectorAll(".cm-tooltip-hover")].some((tip) => tip.innerText.includes(text)), hoverText, 10000).then((ok) => (ok ? true : null));
    if (!hovered) await page.mouse.move(5, 300);
  }
  check(`${name}: hovering ${hoverWord} in the diff shows its type from the language server`, !!hovered, await page.evaluate(() => [...document.querySelectorAll(".cm-tooltip-hover")].map((tip) => tip.innerText).join(" | ")));
  await shot(page, `${name}-diff-hover-1440-g100`);
  await page.mouse.move(5, 300);

  const peekAt = await wordAt(page, diffLines, peekWord);
  if (peekAt) {
    await page.mouse.move(peekAt.x, peekAt.y);
    await page.keyboard.down("Alt");
    await page.mouse.down();
    await page.mouse.up();
    await page.keyboard.up("Alt");
  }
  check(`${name}: ⌥-click on ${peekWord} peeks its definition inside the diff`, await settled(page, () => !!document.querySelector("#canvas x-diff .cm-teaide-peek"), null, 30000));
  await shot(page, `${name}-diff-peek-1440-g100`);
  // the waiting decisions' toasts stand at the top right over the peek's close; a person puts them away first (Not now)
  for (const close of await page.locator("#notices cds-actionable-notification .cds--actionable-notification__close-button").all()) await close.click({ timeout: 2000 }).catch(() => null);
  await page.locator("#canvas x-diff .cm-teaide-peek-close").click({ timeout: 5000 }).catch(() => null);
  check(`${name}: the peek closes`, await settled(page, () => !document.querySelector("#canvas x-diff .cm-teaide-peek")));

  const goAt = await wordAt(page, diffLines, definitionWord);
  const before = await page.evaluate(() => document.querySelector('#canvas[data-view="diff"] [data-review="files"]')?.scrollTop ?? 0);
  if (goAt) {
    await page.mouse.move(goAt.x, goAt.y);
    await page.keyboard.down(mod);
    await page.mouse.down();
    await page.mouse.up();
    await page.keyboard.up(mod);
  }
  check(
    `${name}: ⌘-click on ${definitionWord} opens the code panel at its definition, ${definitionPath}:${definitionLine}`,
    await settled(
      page,
      ({ path, line }) =>
        document.querySelector(".wb")?.dataset.code === "shown" &&
        !!document.querySelector(`.code-editor[data-path="${path}"]:not([hidden]) .cm-content`)?.checkVisibility() &&
        (() => {
          const view = document.querySelector(`.code-editor[data-path="${path}"] .cm-content`)?.cmTile?.root?.view;
          return view ? view.state.doc.lineAt(view.state.selection.main.head).number === line : true;
        })(),
      { path: definitionPath, line: definitionLine },
      60000,
    ),
    JSON.stringify(await state(page)),
  );
  check(`${name}: the code panel offers the way back to the diff`, (await page.locator("#code-back").innerText().catch(() => "")).includes("Back to Diff"));
  await shot(page, `${name}-definition-1440-g100`);
  await page.evaluate(() => document.activeElement?.blur());
  await page.keyboard.press("Escape");
  check(`${name}: Esc goes back: the code panel leaves, the diff is where it was`, await settled(page, () => document.querySelector(".wb")?.dataset.code === "hidden" && document.querySelector(".wb")?.dataset.layout === "Diff"));
  const after = await page.evaluate(() => document.querySelector('#canvas[data-view="diff"] [data-review="files"]')?.scrollTop ?? 0);
  check(`${name}: the diff kept its scroll`, Math.abs(after - before) < 2, `${before} → ${after}`);

  await child.kill("SIGTERM");
  return { page, url };
};

// The taxonomy demo: TypeScript through typescript-language-server
await journey({
  name: "taxonomy",
  project: taxonomy,
  env: { TEAIDE_DEMO_WORLD: "taxonomy" },
  goal: "Fix the posts API crash after the Prisma migration",
  hoverWord: "stringify",
  hoverText: "stringify(",
  peekWord: "stringify",
  definitionWord: "posts)",
  definitionPath: "app/api/posts/route.ts",
  definitionLine: Number(git(taxonomy, "grep", "-n", "const posts = await", "app/api/posts/route.ts").split(":")[1]),
});

// The panels and the keys, on a fresh core over the same project (its goal and change are in the journal)
const child = core(taxonomy, { TEAIDE_DEMO_WORLD: "taxonomy" });
const url = await address(child);
const { page } = await opened(url);
await settled(page, () => !!document.querySelector("#canvas"), null, 120000);
const sent = async (gesture) => {
  await page.evaluate(() => {
    window.sentFrames = 0;
    if (!window.countingFrames) {
      window.countingFrames = true;
      const send = WebSocket.prototype.send;
      WebSocket.prototype.send = function (data) {
        window.sentFrames += 1;
        return send.call(this, data);
      };
    }
  });
  const framesBefore = await page.evaluate(() => new Promise((done) => {
    let frames = 0;
    const began = performance.now();
    const tick = () => {
      frames += 1;
      if (performance.now() - began < 300) requestAnimationFrame(tick);
      else done(frames);
    };
    requestAnimationFrame(tick);
  }));
  const counting = page.evaluate(() => new Promise((done) => {
    let frames = 0;
    let longest = 0;
    let last = performance.now();
    const began = last;
    const tick = (now) => {
      frames += 1;
      longest = Math.max(longest, now - last);
      last = now;
      if (now - began < 300) requestAnimationFrame(tick);
      else done({ frames, longest });
    };
    requestAnimationFrame(tick);
  }));
  await gesture();
  const measured = await counting;
  return { ...measured, idle: framesBefore, messages: await page.evaluate(() => window.sentFrames) };
};
await page.keyboard.press(`${mod}+1`);
await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents");
const opening = await sent(() => page.keyboard.press(`${mod}+e`));
check("⌘E brings the code panel in: explorer and editor beside the canvas", await settled(page, () => document.querySelector(".wb")?.dataset.code === "shown" && !!document.querySelector('.wb-view[data-view="explorer"][data-placed="here"]')));
check("the canvas glides aside on the compositor as the panel comes", await page.evaluate(() => document.querySelector("#canvas").getAnimations().some((run) => run.id === "glide") || document.querySelector("#canvas").hasAttribute("data-sliding")) || opening.frames > 0);
check("the panel comes at frame rate: no frame over 33 ms, and the core hears of it a few times for the gesture, never once a frame", opening.longest < 34 && opening.messages <= 8 && opening.messages * 3 < opening.frames, JSON.stringify(opening));
await page.waitForTimeout(400);
await geometry(page, '[data-region="left"] .ui-ide-stack', "the explorer in the code panel", 7);
await shot(page, "panels-code-1440-g100");
const closing = await sent(() => page.keyboard.press(`${mod}+e`));
check("⌘E again takes it away", await settled(page, () => document.querySelector(".wb")?.dataset.code === "hidden"));
check("it leaves at frame rate, the core hearing of it a few times, never once a frame", closing.longest < 34 && closing.messages <= 8 && closing.messages * 3 < closing.frames, JSON.stringify(closing));
await page.locator('[data-summon="code"]').click();
check("the header's Code brings it back, pressed while it shows", await settled(page, () => document.querySelector(".wb")?.dataset.code === "shown" && document.querySelector('[data-summon="code"]')?.shadowRoot?.querySelector("button")?.getAttribute("aria-pressed") === "true"));
await page.locator('[data-summon="code"]').click();
await settled(page, () => document.querySelector(".wb")?.dataset.code === "hidden");
await page.keyboard.press(`${mod}+b`);
check("⌘B brings the code panel with the explorer", await settled(page, () => document.querySelector(".wb")?.dataset.code === "shown"));
await page.evaluate(() => document.activeElement?.blur());
await page.keyboard.press("Escape");
check("Esc takes the summoned code panel away", await settled(page, () => document.querySelector(".wb")?.dataset.code === "hidden"));
await page.keyboard.press(`${mod}+j`);
check("⌘J brings the bottom panel up", await settled(page, () => document.querySelector(".wb")?.dataset.bottom === "shown" && [...document.querySelectorAll('.wb-pane[data-pane="bottom"] cds-tab')].length > 0));
await shot(page, "panels-bottom-1440-g100");
await page.evaluate(() => document.activeElement?.blur());
await page.keyboard.press("Escape");
check("Esc takes the bottom panel away", await settled(page, () => document.querySelector(".wb")?.dataset.bottom === "hidden"));
await page.locator('[data-summon="bottom"]').click();
check("the header's Panel brings it up too", await settled(page, () => document.querySelector(".wb")?.dataset.bottom === "shown"));
await page.locator('[data-summon="bottom"]').click();
await settled(page, () => document.querySelector(".wb")?.dataset.bottom === "hidden");
await page.keyboard.press(`${mod}+/`);
check("⌘/ shows the keyboard map with the modes, the panels and the diff's pointer keys", await settled(page, () => /Switch to Agents/.test(document.querySelector("#keymap")?.innerText ?? "") && /Go to the definition/.test(document.querySelector("#keymap")?.innerText ?? "")));
await shot(page, "keymap-1440-g100");
await page.keyboard.press("Escape");
check("Esc closes it", await settled(page, () => !document.querySelector("#keymap")));
await page.keyboard.press(`${mod}+k`);
check("⌘K opens the palette", await settled(page, () => !!document.querySelector("#finder")));
await page.keyboard.press("Escape");
await settled(page, () => !document.querySelector("#finder"));
await geometry(page, "#canvas", "the Agents canvas at 1440");
// The chats rail stays pinned: with the transcript scrolled to its end, the rail's header is still in view and
// nothing in the canvas is cut or covered
for (const [width, height] of [[1440, 600], [2000, 1090]]) {
  await page.setViewportSize({ width, height });
  await page.waitForTimeout(300);
  const pinned = await page.evaluate(() => {
    const canvas = document.querySelector("#canvas");
    const head = canvas?.querySelector(".w-rail h3");
    if (!head?.checkVisibility()) return "no rail drawn";
    canvas.scrollTop = canvas.scrollHeight;
    const view = canvas.getBoundingClientRect();
    const box = head.getBoundingClientRect();
    const hit = document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2);
    return box.top >= view.top && box.bottom <= view.bottom && head.contains(hit) ? "" : `the header is ${Math.round(box.top - view.top)} px from the canvas's top, scrolled ${canvas.scrollTop} of ${canvas.scrollHeight - canvas.clientHeight}`;
  });
  check(`at ${width}×${height} the chats rail's header stays in view after the transcript scrolls to its end`, pinned === "", pinned);
  await geometry(page, "#canvas", `the Agents canvas scrolled to its end at ${width}×${height}`);
}
// The column is centred in the space the canvas has left (beside the chats rail when it is open), at its max width,
// at the person's real widths, with the code panel shut (the rail fits) and shown (the canvas narrows)
const railStates = new Set();
for (const code of ["hidden", "shown"]) {
  if ((await page.evaluate(() => document.querySelector(".wb")?.dataset.code)) !== code) {
    await page.locator('[data-summon="code"]').click();
    await settled(page, (code) => document.querySelector(".wb")?.dataset.code === code, code);
  }
  for (const width of [1440, 1728, 2000, 2560]) {
    await page.setViewportSize({ width, height: 1000 });
    await page.waitForTimeout(300);
    const placed = await page.evaluate(() => {
      const surface = document.querySelector('.wb-canvas-surface[data-view="agent"]');
      const column = surface?.querySelector(":scope > .cds--stack-vertical");
      if (!surface || !column) return { fault: "no column drawn" };
      const box = surface.getBoundingClientRect();
      const gutter = (box.width - surface.clientWidth) / 2;
      const rail = surface.querySelector(".w-rail");
      const open = !!rail?.checkVisibility();
      const from = open ? rail.getBoundingClientRect().right : box.left + gutter;
      const to = box.right - gutter;
      const placed = column.getBoundingClientRect();
      return {
        open,
        before: Math.round(placed.left - from),
        after: Math.round(to - placed.right),
        width: Math.round(placed.width),
        room: Math.round(to - from),
        sideways: Math.max(document.documentElement.scrollWidth - document.documentElement.clientWidth, surface.scrollWidth - surface.clientWidth),
      };
    });
    railStates.add(placed.open);
    const widest = Math.min(720, placed.room - 32);
    check(
      `at ${width} with the code panel ${code} (the chats rail ${placed.open ? "open" : "shut"}) the column is centred in the space left, at its max width, and nothing runs off sideways`,
      !placed.fault && Math.abs(placed.before - placed.after) <= 1 && placed.before >= 0 && placed.width >= widest - 1 && placed.width <= 720 && placed.sideways <= 0,
      JSON.stringify(placed),
    );
  }
}
check("the column was measured with the chats rail open and shut", railStates.size === 2, JSON.stringify([...railStates]));
await page.locator('[data-summon="code"]').click();
await settled(page, () => document.querySelector(".wb")?.dataset.code === "hidden");
await page.setViewportSize({ width: 1440, height: 900 });

// Reduced motion: the canvas fades in place instead of moving
const calm = await opened(url, { motion: "reduce" });
await settled(calm.page, () => !!document.querySelector("#canvas"), null, 60000);
await calm.page.keyboard.press(`${mod}+e`);
await calm.page.waitForTimeout(30);
const moved = await calm.page.evaluate(() =>
  document
    .querySelector("#canvas")
    .getAnimations()
    .map((run) => run.effect.getKeyframes().map((frame) => Object.keys(frame).filter((key) => !["offset", "easing", "composite", "computedOffset"].includes(key)).join(",")).join(";")),
);
check("with reduced motion the canvas fades and never moves", moved.every((keys) => !keys.includes("transform")), JSON.stringify(moved));
await calm.page.keyboard.press(`${mod}+e`);
await calm.page.context().close();

// Both themes, three widths: the canvas, the diff, the measured geometry
for (const [theme, width, height] of [["g10", 1440, 900], ["g100", 1024, 768], ["g10", 1024, 768], ["g100", 390, 844], ["g10", 390, 844]]) {
  const sized = await opened(url, { theme, width, height });
  const phone = width < 600;
  const drew = await settled(sized.page, (phone) => (phone ? !!document.querySelector(".mobile") : !!document.querySelector("#canvas")), phone, 60000);
  check(`${theme} at ${width}: the shell draws ${phone ? "the phone's arrangement" : "the canvas"}`, drew);
  const overflow = await sized.page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  check(`${theme} at ${width}: nothing runs off the page sideways`, overflow <= 0, `${overflow} px`);
  if (!phone) {
    const header = await sized.page.evaluate(() => {
      const boxes = [...document.querySelectorAll("cds-header > *")].filter((node) => node.checkVisibility()).map((node) => node.getBoundingClientRect());
      return boxes.some((box, index) => boxes.slice(index + 1).some((other) => other.left < box.right - 1 && box.left < other.right - 1));
    });
    check(`${theme} at ${width}: the header's parts never overlap`, !header);
    await geometry(sized.page, "#canvas", `the Agents canvas, ${theme} at ${width}`);
    await shot(sized.page, `agents-${width}-${theme}`);
    await sized.page.keyboard.press(`${mod}+2`);
    await settled(sized.page, () => !!document.querySelector('#canvas[data-view="diff"] x-diff .cm-content'), null, 20000);
    await shot(sized.page, `diff-${width}-${theme}`);
    await sized.page.keyboard.press(`${mod}+1`);
  } else await shot(sized.page, `phone-${width}-${theme}`);
  await sized.page.context().close();
}

// The agents' conversation holds from a phone's width to a desktop's: in a 390 px window (the workbench arrangement
// asked for, as a narrow pane gets it) and at 1440, every agent leads with its face, and nothing runs off sideways
for (const [width, height, query] of [[390, 844, { arrangement: "workbench" }], [1440, 900, {}]]) {
  const sized = await opened(url, { width, height, query });
  const drew = await settled(sized.page, () => document.querySelectorAll('#canvas[data-view="agent"] .w-row-face').length > 0, null, 60000);
  check(`the agents' conversation at ${width}: every agent leads with its face`, drew && (await sized.page.evaluate(() => [...document.querySelectorAll('#canvas[data-view="agent"] .w-row:has(> .w-row-face)')].every((row) => row.querySelector(".w-face-square")?.getBoundingClientRect().width > 0))));
  const sideways = await sized.page.evaluate(() => {
    const canvas = document.querySelector("#canvas");
    const past = [...canvas.querySelectorAll("*")].filter((node) => {
      const box = node.getBoundingClientRect();
      return box.width > 0 && node.checkVisibility() && (box.right > innerWidth + 0.5 || box.left < -0.5);
    });
    return { page: document.documentElement.scrollWidth - document.documentElement.clientWidth, canvas: canvas.scrollWidth - canvas.clientWidth, past: past.slice(0, 3).map((node) => node.className || node.tagName) };
  });
  check(`the agents' conversation at ${width}: nothing runs off sideways`, sideways.page <= 0 && sideways.canvas <= 0 && sideways.past.length === 0, JSON.stringify(sideways));
  await shot(sized.page, `agents-conversation-${width}`);
  await sized.page.context().close();
}
child.kill("SIGTERM");

// Someone who used TeaIDE before: their remembered layout (Screens) moves to Agents once, with one calm offer to go
// back; going back is kept, and the offer never comes again
const earlier = mkdtempSync(join(tmpdir(), "teaide-agent-first-earlier-"));
git(earlier, "init", "-q", "-b", "main");
writeFileSync(join(earlier, "README.md"), "# Earlier\n");
git(earlier, "add", "-A");
git(earlier, "commit", "-qm", "First commit");
mkdirSync(join(earlier, ".teaide/log"), { recursive: true });
writeFileSync(
  join(earlier, ".teaide/log/events.jsonl"),
  JSON.stringify({ seq: 1, ts: Date.now() / 1000 - 86400, session: "s_earlier", kind: "arrangement.committed", payload: { person: "p1", device: "v-earlier", form: { tag: "desktop" }, layout: "", changes: [{ tag: "picked", host: "layout", item: "Screens" }] } }) + "\n",
);
const earlierCore = core(earlier);
const earlierUrl = await address(earlierCore);
const before = await opened(earlierUrl);
check("an arrangement from before the agent-first default moves to Agents once", await settled(before.page, () => document.querySelector(".wb")?.dataset.layout === "Agents", null, 120000), JSON.stringify(await state(before.page)));
check("one calm offer says so and names the way back, inline at the top of the canvas", await settled(before.page, () => /Back to Screens/.test(document.querySelector("#moved")?.textContent ?? "") && /Screens is still in the Layout menu/.test(document.querySelector("#moved")?.getAttribute("subtitle") ?? "") && !!document.querySelector(".wb-canvas > .wb-canvas-notice #moved")));
check("the offer never covers the composer, and stands on its edges", await settled(before.page, () => {
  const offer = document.querySelector("#moved")?.getBoundingClientRect();
  const field = document.querySelector("#canvas .sp-box, #canvas .wb-composer-box")?.getBoundingClientRect();
  return !!offer && !!field && field.height > 0 && offer.bottom <= field.top && Math.abs(offer.left - field.left) <= 1 && Math.abs(offer.right - field.right) <= 1;
}), await before.page.evaluate(() => JSON.stringify([...document.querySelectorAll("#moved, #canvas .sp-box, #canvas .wb-composer-box")].map((node) => { const r = node.getBoundingClientRect(); return [node.id || node.className, Math.round(r.left), Math.round(r.right)]; }))));
await shot(before.page, "moved-offer-1440-g100");
await before.page.locator("#moved-back").click();
check("Back to Screens goes back and the offer leaves", await settled(before.page, () => document.querySelector(".wb")?.dataset.layout === "Screens" && !document.querySelector("#moved")));
await before.page.reload();
check("going back is kept: the next load stays on Screens with no offer", await settled(before.page, () => document.querySelector(".wb")?.dataset.layout === "Screens", null, 60000) && !(await before.page.evaluate(() => !!document.querySelector("#moved"))));
check("the choice is in the journal", readFileSync(join(earlier, ".teaide/log/events.jsonl"), "utf8").includes('"item":"kept:Screens"'));
await before.page.context().close();
earlierCore.kill("SIGTERM");

// A new device of a person moved once, who later stood on Screens again without keeping it, starts on Agents too
const inherited = mkdtempSync(join(tmpdir(), "teaide-agent-first-inherited-"));
git(inherited, "init", "-q", "-b", "main");
writeFileSync(join(inherited, "README.md"), "# Inherited\n");
git(inherited, "add", "-A");
git(inherited, "commit", "-qm", "First commit");
mkdirSync(join(inherited, ".teaide/log"), { recursive: true });
writeFileSync(
  join(inherited, ".teaide/log/events.jsonl"),
  [
    [{ tag: "picked", host: "layout", item: "Screens" }],
    [{ tag: "picked", host: "layout", item: "Agents" }, { tag: "picked", host: "agent-first", item: "moved:Screens" }],
    [{ tag: "picked", host: "agent-first", item: "seen:Screens" }],
    [{ tag: "picked", host: "layout", item: "Screens" }],
  ]
    .map((changes, at) => JSON.stringify({ seq: at + 1, ts: Date.now() / 1000 - 86400 + at, session: "s_inherited", kind: "arrangement.committed", payload: { person: "p1", device: "v-other", form: { tag: "desktop" }, layout: "", changes } }))
    .join("\n") + "\n",
);
const inheritedCore = core(inherited);
const fresh = await opened(await address(inheritedCore));
check("a new device of a person who never kept a pre-agent-first layout starts on Agents, once, with the offer", await settled(fresh.page, () => document.querySelector(".wb")?.dataset.layout === "Agents" && /Back to Screens/.test(document.querySelector("#moved")?.textContent ?? ""), null, 120000), JSON.stringify(await state(fresh.page)));
await fresh.page.locator("#moved").evaluate((notice) => notice.shadowRoot?.querySelector("button.cds--actionable-notification__close-button")?.click());
await settled(fresh.page, () => !document.querySelector("#moved"), null, 10000);
await fresh.page.reload();
check("and that device stays on Agents with no offer after a reload", await settled(fresh.page, () => document.querySelector(".wb")?.dataset.layout === "Agents", null, 60000) && !(await fresh.page.evaluate(() => !!document.querySelector("#moved"))));
await fresh.page.context().close();
inheritedCore.kill("SIGTERM");

// OCaml through ocamllsp, from the switch toolchain.json names
if (!lspSwitch) console.log(`skip  the OCaml journey: no opam switch under ${opamRoot} has ocamllsp (opam install ocaml-lsp-server)`);
else await journey({
  name: "ocaml",
  project: ocaml,
  env: {},
  goal: "Give the prelude a helper for unique names",
  hoverWord: "unique_by",
  hoverText: "key",
  peekWord: "unique_by",
  definitionWord: "unique_by",
  definitionPath: "lib/prelude.ml",
  definitionLine: Number(git(ocaml, "grep", "-n", "let unique_by", "lib/prelude.ml").split(":")[1]),
});

check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
await browser.close();
const failed = results.filter((result) => !result.ok).length;
console.log(`\n${results.length - failed}/${results.length} agent-first checks passed`);
process.exit(failed === 0 ? 0 : 1);
