// TeaIDE on a plain git repository with no widgets/ folder (an OCaml project like sqlgg: a small slice of its prelude,
// built by dune, on a branch named ir2) and on taxonomy, end to end on real cores and the replay model:
//   - Source control, Search, Problems and Terminals work from the pack alone, never from demo widgets;
//   - Diff has two sections, Waiting for your review and Your changes, and the Diff switch counts exactly what the
//     first one lists;
//   - the person's own edit is staged and unstaged by file and by hunk, discarded after a confirmation, and committed;
//     its diff talks to the language server like every review;
//   - an agent's change (replay) is accepted, merged into its goal's branch, then brought into ir2 after a preview;
//   - the agents' branches are labelled by their goal and grouped apart from the person's;
//   - every preset shows the same workspace switcher, and the key map scrolls, searches and closes on Esc.
// Geometry is measured with geometry-probe.mjs at 1440 × 900 and 2000 × 1090, and the Source control dock at 240, 320,
// 390 and 1440 px keeps each file on one line (D73).
// Usage: node plain-repo.mjs [build dir] [screenshots dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmdirSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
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
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

// A slice of sqlgg's lib/prelude.ml (the parts with no dependency), a module that uses it, and dune files
const prelude = [
  "exception At of ((int * int) * exn)",
  "let ($) f g = function x -> f (g x)",
  "",
  "external identity : 'a -> 'a = \"%identity\"",
  "",
  "let const c _ = c",
  "let flip f x y = f y x",
  "",
  "let tuck l x = l := x :: !l",
  "let option_list = function Some x -> [x] | None -> []",
  "",
  "module String_set = Set.Make (String)",
  "",
  "let unique_by ~key l =",
  "  let (_, kept) =",
  "    List.fold_left (fun ((seen, kept) as acc) x ->",
  "      let k = key x in",
  "      if String_set.mem k seen then acc else (String_set.add k seen, x :: kept))",
  "      (String_set.empty, []) l",
  "  in",
  "  List.rev kept",
  "",
  "let fail fmt = Printf.ksprintf failwith fmt",
  "let printfn fmt = Printf.ksprintf print_endline fmt",
  "let eprintfn fmt = Printf.ksprintf prerr_endline fmt",
  "",
].join("\n");
const names = ["let columns names = Prelude.unique_by ~key:Fun.id names", "", "let described names = String.concat \", \" (columns names)", ""].join("\n");

const plain = mkdtempSync(join(tmpdir(), "teaide-plain-repo-"));
git(plain, "init", "-q", "-b", "ir2");
mkdirSync(join(plain, "lib"));
writeFileSync(join(plain, "dune-project"), "(lang dune 3.0)\n");
writeFileSync(join(plain, "lib/dune"), "(library\n (name sqlgg))\n");
writeFileSync(join(plain, "lib/prelude.ml"), prelude);
writeFileSync(join(plain, "lib/names.ml"), names);
mkdirSync(join(plain, "src/some/deeper/folder"), { recursive: true });
writeFileSync(join(plain, "src/some/deeper/folder/a_rather_long_module_name_of_the_slice.ml"), "let answer = 42\n");
writeFileSync(join(plain, "README.md"), "# sqlgg slice\n\nA few modules of sqlgg for TeaIDE's plain-repository test.\n");
writeFileSync(join(plain, ".gitignore"), "_build/\n");
git(plain, "add", "-A");
git(plain, "commit", "-qm", "A slice of sqlgg");
git(plain, "branch", "main");
try {
  execFileSync("dune", ["build", "--root", plain], { cwd: plain, stdio: "ignore" });
} catch {}

// The recorded goal: one agent adds unique_names next to unique_by
const last = "let eprintfn fmt = Printf.ksprintf prerr_endline fmt";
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
const goal = "Give the prelude a helper for unique names";
const script = {
  goals: [
    {
      goal: "unique names",
      planner: [
        { reply: ["Reading the prelude first.", "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", '    read "lib/prelude.ml"', '        |> mapErr (\\_ -> "no prelude")', "```"], input: 700, output: 60 },
        { reply: ["One small helper in lib/prelude.ml.", "", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Unique names", brief: "Add unique_names to lib/prelude.ml, on top of unique_by" }] }), "```"], input: 900, output: 80 },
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
mkdirSync(join(plain, ".teaide"));
writeFileSync(join(plain, ".teaide/turns.json"), JSON.stringify(script));
writeFileSync(join(plain, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(plain, ".teaide/turns.json") }));
writeFileSync(join(plain, ".teaide/agents.json"), JSON.stringify({ edits: "ask_before_changes" }));

const core = (project, env = {}) =>
  start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
    stdio: ["ignore", "pipe", "inherit"],
    env: { ...process.env, ...env },
  });
const address = (child) => new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));

const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (url, { theme = "g100", width = 1440, height = 900, scale = 1 } = {}) => {
  const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: scale });
  const page = await context.newPage();
  page.on("pageerror", (error) => errors.push(String(error)));
  const target = new URL(url);
  target.searchParams.set("workspace", "classic-ide");
  target.searchParams.set("theme", theme);
  await page.goto(target.toString());
  return page;
};
const settled = (page, fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shot = async (page, name) => {
  if (!shots) return;
  await page.evaluate(() => document.getAnimations().forEach((animation) => animation.effect?.getComputedTiming().endTime !== Infinity && animation.finish()));
  await page.screenshot({ path: join(shots, `${name}.png`) });
};
const geometry = async (page, pane, label, top = 8) => {
  const found = await page.evaluate(probe, { pane, inset: 16, top });
  const faults = [...found.inset, ...found.edge, ...found.words, ...found.sideways];
  check(`${label}: text keeps its inset, a column shares one left edge, no word breaks (${found.texts} texts)`, found.panes > 0 && faults.length === 0, faults.slice(0, 4).join("; "));
};
const wordAt = (page, selector, word) =>
  page.evaluate(
    ({ selector, word }) => {
      for (const content of document.querySelectorAll(selector))
        for (const line of content.querySelectorAll(":scope > .cm-line")) {
          const index = line.textContent.indexOf(word);
          if (index < 0) continue;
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
    { selector, word },
  );
const badge = (page) => page.evaluate(() => Number(document.querySelector('[data-mode="Diff"]')?.dataset.count ?? "0"));
const listed = (page) => page.evaluate(() => document.querySelectorAll("#canvas .wb-awaiting .wb-awaiting-row").length);
const section = (page) => page.evaluate(() => document.querySelector("#canvas .wb-diffing")?.dataset.section ?? "");
const toDiff = async (page) => {
  await page.locator('cds-header-nav-item[data-mode="Diff"]').click();
  return settled(page, () => document.querySelector(".wb")?.dataset.layout === "Diff" && !!document.querySelector("#canvas .wb-diffing"));
};
const toSection = async (page, value) => {
  await page.locator(`#diff-section-${value}`).click();
  return settled(page, (value) => document.querySelector("#canvas .wb-diffing")?.dataset.section === value, value);
};
const measured = async (url, value, label) => {
  for (const [width, height] of [[1440, 900], [2000, 1090]]) {
    const sized = await opened(url, { width, height, scale: 2 });
    await settled(sized, () => document.querySelector(".wb")?.dataset.layout !== undefined, null, 60000);
    await toDiff(sized);
    await toSection(sized, value);
    await settled(sized, () => !!document.querySelector("#canvas .wb-review-file x-diff .cm-content"), null, 30000);
    await sized.waitForTimeout(300);
    await geometry(sized, "#canvas", `${label} at ${width} × ${height}`);
    const name = `${label.replace(/[^a-z]+/gi, "-").toLowerCase()}-${width}-g100`;
    await shot(sized, name);
    if (shots)
      for (const [part, selector] of [["head", "#canvas .wb-diffing-head"], ["list", "#canvas .wb-awaiting"], ["bar", "#canvas .wb-review-bar"], ["commit", "#canvas .wb-changes-commit"], ["file", "#canvas .wb-review-file-header"], ["hunks", "#canvas .wb-changes-hunks"]])
        if ((await sized.locator(selector).count()) > 0) await sized.locator(selector).first().screenshot({ path: join(shots, `${name}-crop-${part}@2x.png`) }).catch(() => null);
    await sized.context().close();
  }
};
const badgeMatches = async (page, label) => {
  const counted = await badge(page);
  const shown = await section(page);
  if (shown !== "review") await toSection(page, "review");
  const rows = await listed(page);
  check(`${label}: the Diff switch counts exactly what Waiting for your review lists (${counted})`, counted === rows, `badge ${counted}, listed ${rows}`);
  if (shown !== "review" && shown !== "") await toSection(page, shown);
};

// The plain repository
const child = core(plain);
const url = await address(child);
const page = await opened(url);
check("plain: a plain repository with no widgets/ opens on Agents", await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents", null, 120000));
check("plain: it has no widgets/ folder", !existsSync(join(plain, "widgets")));

// Diff before anything waits: two sections, both empty, no badge
check("plain: Diff opens with its two sections", await toDiff(page));
check("plain: Waiting for your review is the section shown, empty, and nothing is counted", (await section(page)) === "review" && (await badge(page)) === 0 && (await listed(page)) === 0 && (await settled(page, () => /Nothing to review yet/.test(document.querySelector("#canvas")?.innerText ?? ""))));
await toSection(page, "changes");
check("plain: Your changes says the working tree matches ir2", await settled(page, () => /No changes of yours/.test(document.querySelector("#canvas")?.innerText ?? "") && /matches ir2/.test(document.querySelector("#canvas")?.innerText ?? ""), null, 30000));
await shot(page, "plain-diff-clean-1440-g100");

// The person's own edits: two hunks in prelude.ml, a new file
const edited = prelude
  .replace("let const c _ = c", "let const c _ = c\nlet twice f x = f (f x)")
  .replace("let eprintfn fmt = Printf.ksprintf prerr_endline fmt", "let eprintfn fmt = Printf.ksprintf prerr_endline fmt\nlet columns_of names = unique_by ~key:String.lowercase_ascii names");
writeFileSync(join(plain, "lib/prelude.ml"), edited);
writeFileSync(join(plain, "NOTES.md"), "Scratch notes\n");
check(
  "plain: Your changes lists the edited file and the new one under Not staged, counted on its tab",
  await settled(
    page,
    () => {
      const files = [...document.querySelectorAll('#canvas .wb-changes .wb-review-file')].map((file) => file.dataset.file);
      return files.includes("lib/prelude.ml") && files.includes("NOTES.md") && document.querySelector('#canvas [data-count="changes"]')?.textContent === "2" && !!document.querySelector('#canvas .wb-review-group[data-group="Not staged"]');
    },
    null,
    30000,
  ),
  await page.evaluate(() => document.querySelector("#canvas")?.innerText.slice(0, 400)),
);
check("plain: the agents' worktrees and TeaIDE's own files never show among them", await page.evaluate(() => [...document.querySelectorAll("#canvas .wb-changes .wb-review-file")].every((file) => !file.dataset.file.startsWith(".teaide/"))));
check("plain: the edited file shows each of its two hunks with its own Stage and Discard", (await page.locator('#canvas .wb-review-file[data-file="lib/prelude.ml"] .wb-changes-hunk').count()) === 2);
let hovered = null;
for (let tries = 0; tries < 12 && !hovered; tries++) {
  const at = await wordAt(page, '#canvas .wb-review-file[data-file="lib/prelude.ml"] x-diff .cm-content', "unique_by");
  if (at === null) break;
  await page.mouse.move(at.x, at.y);
  hovered = await settled(page, () => [...document.querySelectorAll(".cm-tooltip-hover")].some((tip) => /key:/.test(tip.innerText)), null, 10000).then((ok) => (ok ? true : null));
  if (!hovered) await page.mouse.move(5, 300);
}
check("plain: Your changes is the same diff view: hovering unique_by shows its type from the language server", !!hovered, await page.evaluate(() => [...document.querySelectorAll(".cm-tooltip-hover")].map((tip) => tip.innerText).join(" | ")));
await page.mouse.move(5, 300);
await page.locator('#canvas .wb-changes [data-review="files"]').focus();
await page.keyboard.press("F7");
check("plain: F7 steps to the next change of Your changes", await settled(page, () => /Change 2 of/.test(document.querySelector('#canvas .wb-changes [data-review="position"]')?.textContent ?? "")), await page.evaluate(() => document.querySelector('#canvas .wb-changes [data-review="position"]')?.textContent));
await shot(page, "plain-your-changes-1440-g100");
await measured(url, "changes", "plain: Your changes");

// Staging one hunk puts the file under both headings; unstaging it takes it back
await page.locator('#canvas .wb-review-file[data-file="lib/prelude.ml"] .wb-changes-hunk').first().locator('[data-action="Stage this hunk"]').click();
check(
  "plain: staging one hunk puts lib/prelude.ml under Staged and under Not staged, and git has that hunk alone in the index",
  await settled(page, () => [...document.querySelectorAll('#canvas .wb-review-file[data-file="lib/prelude.ml"]')].length === 2, null, 30000) && git(plain, "diff", "--cached", "--numstat").startsWith("1\t0\tlib/prelude.ml"),
  git(plain, "diff", "--cached", "--numstat"),
);
await page.locator('#canvas .wb-review-group[data-group="Staged for the next commit"] ~ .wb-review-file[data-file="lib/prelude.ml"] [data-action="Unstage"]').first().click();
check("plain: unstaging it takes the file back to Not staged only", await settled(page, () => [...document.querySelectorAll('#canvas .wb-review-file[data-file="lib/prelude.ml"]')].length === 1 && !document.querySelector('#canvas .wb-review-group[data-group="Staged for the next commit"]'), null, 30000));

// Discard asks first, then puts the file in the trash
await page.locator('#canvas .wb-review-file[data-file="NOTES.md"] [data-action="Discard…"]').click();
check("plain: Discard asks first, naming the file", await settled(page, () => /Discard your changes to NOTES.md/.test(document.querySelector("#changes-discard")?.textContent ?? "")));
await shot(page, "plain-discard-confirm-1440-g100");
await page.locator("#changes-discard-confirm").click();
check("plain: after the yes NOTES.md is gone from the tree and the list, and a copy is in .teaide/trash", await settled(page, () => ![...document.querySelectorAll("#canvas .wb-review-file")].some((file) => file.dataset.file === "NOTES.md"), null, 30000) && !existsSync(join(plain, "NOTES.md")) && existsSync(join(plain, ".teaide/trash")));

// Stage the file and commit it with a message
await page.locator('#canvas .wb-review-file[data-file="lib/prelude.ml"] .wb-review-file-header [data-action="Stage"]').click();
await settled(page, () => !!document.querySelector('#canvas .wb-review-group[data-group="Staged for the next commit"]'), null, 30000);
await page.locator("#canvas .wb-changes-message").click();
await page.keyboard.type("Prelude: twice and columns_of");
await page.locator("#changes-commit-button").click();
check("plain: the commit is made on ir2 with the message, and Your changes is clean again", await settled(page, () => /Committed .* on ir2: Prelude: twice and columns_of/.test(document.querySelector("#canvas .wb-changes-said")?.textContent ?? "") || /No changes of yours/.test(document.querySelector("#canvas")?.innerText ?? ""), null, 30000) && git(plain, "log", "-1", "--format=%s") === "Prelude: twice and columns_of");
await badgeMatches(page, "plain, no agent change yet");

// An agent's change: badge, the list, Accept, then Bring into ir2 with a preview
await page.locator('cds-header-nav-item[data-mode="Agents"]').click();
await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents");
await page.locator("#canvas .sp-field").click();
await page.keyboard.type(goal);
await page.keyboard.press("Enter");
check("plain: the agent's change is counted on the Diff switch", await settled(page, () => Number(document.querySelector('[data-mode="Diff"]')?.dataset.count ?? "0") === 1, null, 120000));
await toDiff(page);
await toSection(page, "review");
await badgeMatches(page, "plain, one change staged");
check("plain: Waiting for your review shows the agent's change with Accept and Ask for changes", await settled(page, () => !!document.querySelector('#canvas x-review x-diff') && !!document.querySelector('#canvas [data-ruling^="Accept"]') && !!document.querySelector('#canvas [data-ruling="Ask for changes"]'), null, 30000));
await shot(page, "plain-waiting-change-1440-g100");
await measured(url, "review", "plain: Waiting for your review");
await page.locator('#canvas [data-ruling^="Accept"]').click();
check(
  "plain: once accepted and merged into the goal's branch, the goal waits to come into ir2, still counted once",
  await settled(page, () => !!document.querySelector('#canvas .wb-awaiting-row[data-waiting^="bring:teaide/"]') && Number(document.querySelector('[data-mode="Diff"]')?.dataset.count ?? "0") === 1, null, 60000),
  await page.evaluate(() => document.querySelector("#canvas")?.innerText.slice(0, 300)),
);
await badgeMatches(page, "plain, accepted work waiting to come in");
await page.locator('#canvas .wb-awaiting-row[data-waiting^="bring:teaide/"]').click();
check(
  "plain: the preview says where the agents wrote and what bringing it in merges, and draws lib/prelude.ml as a review",
  await settled(page, () => /worktrees of their own/.test(document.querySelector("#canvas [data-incoming-how]")?.textContent ?? "") && !!document.querySelector('#canvas .wb-review-file[data-file="lib/prelude.ml"] x-diff') && /Bring into ir2/.test(document.querySelector("#bring-in")?.textContent ?? "") && /Bring into ir2: Give the prelude/.test(document.querySelector('#canvas .wb-awaiting-row[aria-current="true"]')?.textContent ?? ""), null, 30000),
  await page.evaluate(() => document.querySelector("#canvas")?.innerText.slice(0, 400)),
);
await shot(page, "plain-bring-in-1440-g100");
await page.locator("#bring-in").click();
check("plain: Bring into ir2 merges the goal's branch into ir2; nothing waits any more", await settled(page, () => !document.querySelector('#canvas .wb-awaiting-row[data-waiting^="bring:"]') && !Number(document.querySelector('[data-mode="Diff"]')?.dataset.count ?? "0"), null, 60000) && readFileSync(join(plain, "lib/prelude.ml"), "utf8").includes("let unique_names names"));
check("plain: ir2's history has the merge", git(plain, "log", "--format=%s", "-5").includes("Merge branch 'teaide/"));
await badgeMatches(page, "plain, all brought in");

// The branches: the header's picker lists the person's branches, and the agents' apart, by their goal's words
const goalBranch = git(plain, "branch", "--list", "teaide/g*", "--format=%(refname:short)").split("\n").find((name) => /^teaide\/g\d+$/.test(name)) ?? "";
await page.locator('[data-menu="branch-menu"]').click();
const menu = await page.evaluate(() => [...document.querySelectorAll('[data-menu="branch-menu"] > *')].map((item) => (item.classList.contains("wb-menu-heading") ? `# ${item.textContent.trim()}` : item.textContent.trim())));
check("plain: the branch picker lists the person's branches, the current one marked", menu.includes("# Your branches") && menu.includes("ir2 · current") && menu.includes("main"), JSON.stringify(menu));
check("plain: the agents' branches stand apart, labelled by their goal, never by a raw teaide/g… id", menu.includes("# Agents' branches") && menu.includes(goal) && !menu.some((item) => item.startsWith("teaide/")), JSON.stringify(menu));
await shot(page, "plain-branch-picker-1440-g100");
await page.locator('[data-menu="branch-menu"] cds-header-menu-item', { hasText: "Show branches" }).click();
check(
  "plain: Branches says where agents write and lists the goal's branch and its agent's worktree",
  await settled(
    page,
    ({ goal, branch }) => {
      const text = document.querySelector('.wb-view[data-view="branches"]')?.innerText ?? "";
      return /Agents never write on ir2/.test(text) && text.includes(goal) && text.includes(`${branch} · accepted changes merge here`) && new RegExp(`writes in \\.teaide/worktrees/${branch.slice(7)}-a\\d+`).test(text);
    },
    { goal, branch: goalBranch },
    60000,
  ),
  await page.evaluate(() => document.querySelector('.wb-view[data-view="branches"]')?.innerText.slice(0, 600) ?? "no branches view"),
);
await shot(page, "plain-branches-1440-g100");

// Source control, Search, Problems and Terminals from the pack alone
const say = async (text) => {
  await page.locator('cds-header-nav-item[data-mode="Agents"]').click();
  await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents");
  const field = (await page.locator("#canvas .wb-composer-field").count()) > 0 ? "#canvas .wb-composer-field" : "#canvas .sp-field";
  await page.locator(field).click();
  await page.keyboard.type(text);
  await page.keyboard.press("Enter");
  if (await settled(page, () => !!document.querySelector("#offer-new"), null, 3000)) await page.locator("#offer-new").click();
};
const unhinted = (view) => page.evaluate((view) => !/demo\/widgets|does not have yet/.test(document.querySelector(`.wb-view[data-view="${view}"]`)?.innerText ?? ""), view);
await say("show source control");
const labels = await page.evaluate(() => [...document.querySelectorAll(".wb-composer-bar > cds-content-switcher > cds-content-switcher-item")].filter((item) => item.checkVisibility()).map((item) => { const label = item.shadowRoot?.querySelector(".cds--content-switcher__label") ?? item.shadowRoot?.querySelector("button"); return { text: item.textContent.trim(), docked: !!item.closest(".wb-view"), width: Math.round(item.getBoundingClientRect().width), cut: !label || label.scrollWidth > label.clientWidth + 1 }; }));
check("D42: the composer's Goal/Ask switch keeps its whole labels, measured in the DOM", labels.length >= 2 && labels.every((label) => !label.cut), JSON.stringify(labels));
check(
  "plain: “show source control” brings Source control from the pack, its branch and its staging, with no widgets/ folder",
  await settled(page, () => /ir2/.test(document.querySelector('.wb-view[data-view="scm"]')?.innerText ?? "") && !!document.querySelector('.wb-view[data-view="scm"] cds-button, .wb-view[data-view="scm"] cds-text-input, .wb-view[data-view="scm"] cds-textarea'), null, 60000) && (await unhinted("scm")),
  await page.evaluate(() => document.querySelector('.wb-view[data-view="scm"]')?.innerText.slice(0, 300) ?? "no scm view"),
);
await shot(page, "plain-source-control-1440-g100");
// D39: the dock lists files and opens their diff in the main area; an added file's diff is one column
writeFileSync(join(plain, "src/some/deeper/folder/a_rather_long_module_name_of_the_slice.ml"), "let answer = 43\n");
writeFileSync(join(plain, "NEW_DESCRIPTION.md"), Array.from({ length: 24 }, (_, at) => `Line ${at + 1} of a description nobody tracks yet.`).join("\n") + "\n");
writeFileSync(join(plain, "README.md"), "# sqlgg slice\n\nA few modules of sqlgg for TeaIDE's plain-repository test, changed by the person.\n");
const fitted = (page) => page.evaluate(() => { const shown = document.querySelector(`#code .code-editor[data-key="${CSS.escape(document.querySelector("#code-tabs")?.getAttribute("value") ?? "")}"]`); const bar = shown?.querySelector(".code-diff-layout"); const surface = shown?.querySelector("x-editor"); return { fit: bar?.dataset.fit, value: bar?.getAttribute("value"), disabled: !!bar?.querySelector('cds-content-switcher-item[value="split"][disabled]'), title: bar?.getAttribute("title") ?? "", width: Math.round(surface?.getBoundingClientRect().width ?? 0), merge: !!shown?.querySelector(".cm-mergeView") }; });
for (const [width, height] of [[1440, 900], [2000, 1090]]) {
  const sized = await opened(url, { width, height, scale: 2 });
  await settled(sized, () => !!document.querySelector("#rail cds-side-nav-link"), null, 60000);
  if (!(await sized.locator('.wb-view[data-view="scm"]:not([hidden])').count())) await sized.locator('#rail cds-side-nav-link[data-view="scm"]').click();
  const dock = '.wb-view[data-view="scm"]';
  await settled(sized, () => /NEW_DESCRIPTION\.md/.test(document.querySelector('.wb-view[data-view="scm"]')?.innerText ?? ""), null, 30000);
  await sized.locator(dock).getByText("NEW_DESCRIPTION.md", { exact: true }).first().click();
  check(
    `D39 at ${width} × ${height}: picking a file in the Source control dock opens its diff in the main area, in one column for an added file`,
    await settled(sized, () => document.querySelector("#code-tabs")?.getAttribute("value") === "index:NEW_DESCRIPTION.md" && !!document.querySelector("#code .cm-editor .cm-changedLine")?.checkVisibility() && !document.querySelector("#code .cm-mergeView"), null, 20000),
    await sized.evaluate(() => `${document.querySelector("#code-tabs")?.getAttribute("value")} merge:${!!document.querySelector("#code .cm-mergeView")}`),
  );
  const added = await fitted(sized);
  check(`item 3 at ${width} × ${height}: an added file's diff switch reads Inline, Side by side disabled with the reason`, added.fit === "one-sided" && added.value === "inline" && added.disabled && /only one side/.test(added.title), JSON.stringify(added));
  await sized.locator(dock).getByText("README.md", { exact: true }).first().click();
  check(`D41 at ${width} × ${height}: a changed file picked in Source control opens its diff`, await settled(sized, () => document.querySelector("#code-tabs")?.getAttribute("value") === "index:README.md" && !!document.querySelector('#code .code-editor[data-key="index:README.md"] .code-diff-layout'), null, 20000));
  await settled(sized, () => { const shown = document.querySelector('#code .code-editor[data-key="index:README.md"]'); return !!shown?.querySelector(".cm-mergeView") || shown?.querySelector(".code-diff-layout")?.dataset.fit === "narrow"; }, null, 10000);
  const modified = await fitted(sized);
  check(`item 3 at ${width} × ${height}: a modified file is side by side in a pane of 720 px or more, else inline saying why`, modified.width >= 720 ? modified.fit === "fits" && modified.value === "split" && modified.merge : modified.fit === "narrow" && modified.value === "inline" && !modified.merge && /narrower than 720/.test(modified.title), JSON.stringify(modified));
  await sized.evaluate(() => { const span = document.createElement("code"); span.className = "w-md-code"; span.id = "d41-span"; span.textContent = "README.md"; document.querySelector('.wb-view[data-view="scm"]').append(span); });
  await sized.locator("#d41-span").click();
  check(`D41 at ${width} × ${height}: a changed file picked as a code span in an agent's words opens its diff, not a plain editor`, await settled(sized, () => document.querySelector("#code-tabs")?.getAttribute("value") === "head:README.md" && !!document.querySelector('#code .code-editor[data-key="head:README.md"] .code-diff-layout'), null, 20000), await sized.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value")));
  await sized.evaluate(() => document.querySelector("#d41-span")?.remove());
  await sized.locator('#code .code-editor[data-key="head:README.md"] .code-diff-open').click();
  check(`D41 at ${width} × ${height}: Open file in the diff goes to the plain editor`, await settled(sized, () => document.querySelector("#code-tabs")?.getAttribute("value") === "README.md", null, 10000), await sized.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value")));
  if (width === 2000) {
    await sized.locator(dock).getByText("README.md", { exact: true }).first().click();
    await sized.setViewportSize({ width: 1200, height });
    check("item 3: a side-by-side diff in a pane narrowed under 720 px turns inline and says why", await settled(sized, () => { const shown = document.querySelector('#code .code-editor[data-key="index:README.md"]'); const bar = shown?.querySelector(".code-diff-layout"); return bar?.dataset.fit === "narrow" && bar.getAttribute("value") === "inline" && !shown.querySelector(".cm-mergeView"); }, null, 10000), JSON.stringify(await fitted(sized)));
    await sized.setViewportSize({ width, height });
  }
  check(`D39 at ${width} × ${height}: the dock holds no diff and no full-width button`, await sized.evaluate(() => { const view = document.querySelector('.wb-view[data-view="scm"]'); return !view.querySelector("x-diff, .cm-editor") && ![...view.querySelectorAll("cds-button")].some((button) => /Open changes/.test(button.textContent)); }));
  await geometry(sized, dock, `D39: the Source control dock at ${width} × ${height}`);
  await geometry(sized, "#code", `D39: the diff in the main area at ${width} × ${height}`);
  if (width === 1440) {
    const kept = await sized.evaluate(() => { const { width, maxWidth, minWidth } = document.querySelector('.wb-view[data-view="scm"]').style; return { width, maxWidth, minWidth }; });
    for (const docked of [240, 320, 390, 1440]) {
      await sized.evaluate((docked) => Object.assign(document.querySelector('.wb-view[data-view="scm"]').style, { width: `${docked}px`, maxWidth: "none", minWidth: "0" }), docked);
      await sized.waitForTimeout(150);
      const rows = await sized.evaluate(() => {
        const view = document.querySelector('.wb-view[data-view="scm"]');
        const edge = view.getBoundingClientRect().right;
        return [...view.querySelectorAll("cds-table cds-table-row")].filter((row) => row.checkVisibility()).map((row) => {
          const parts = [row.querySelector("cds-tag, .w-badge, cds-table-cell:first-child .cds--stack-horizontal > :first-child"), row.querySelector("cds-table-cell:first-child cds-link")].filter(Boolean).map((part) => part.getBoundingClientRect());
          const box = row.getBoundingClientRect();
          return { text: row.innerText.replace(/\s+/g, " ").slice(0, 60), oneLine: parts.length === 2 && parts.every((part) => part.top < box.bottom && part.bottom > box.top && Math.abs(part.top + part.height / 2 - (parts[0].top + parts[0].height / 2)) < 4), inside: box.right <= edge + 1 && parts.every((part) => part.right <= edge + 1), tall: box.height <= 40 };
        });
      });
      const broken = rows.filter((row) => !row.oneLine || !row.inside || !row.tall);
      check(`D73: in a ${docked} px Source control dock each file row is one line, badge and name side by side, inside the dock (${rows.length} rows)`, rows.length >= 3 && broken.length === 0, JSON.stringify(broken.slice(0, 3)));
      await geometry(sized, dock, `D73: the Source control dock ${docked} px wide`);
      if (shots) await sized.locator(dock).screenshot({ path: join(shots, `d73-source-control-${docked}@2x.png`) }).catch(() => null);
    }
    await sized.evaluate((style) => Object.assign(document.querySelector('.wb-view[data-view="scm"]').style, style), kept);
  }
  if (shots) {
    await sized.locator(dock).screenshot({ path: join(shots, `d39-source-control-${width}@2x.png`) }).catch(() => null);
    await sized.locator("#code .wb-editors").first().screenshot({ path: join(shots, `d39-added-file-diff-${width}@2x.png`) }).catch(() => null);
  }
  await sized.context().close();
}
await say("show branches");
check("plain: “show branches” brings Branches by its name", await settled(page, () => /Your branches/.test(document.querySelector('.wb-view[data-view="branches"]')?.innerText ?? "") && !!document.querySelector('.wb-view[data-view="branches"]')?.checkVisibility(), null, 30000));
await page.evaluate(() => document.activeElement?.blur());
await page.keyboard.press(`${mod}+Shift+f`);
check("plain: ⌘⇧F shows Search from the pack with its query focused", await settled(page, () => document.activeElement?.id === "find-in-files" || !!document.querySelector('.wb-view[data-view="search"] #find-in-files'), null, 60000));
await page.locator("#find-in-files input").fill("unique_by").catch(async () => {
  await page.locator("#find-in-files").click();
  await page.keyboard.type("unique_by", { delay: 60 });
});
await page.keyboard.press("Enter");
check("plain: Search finds unique_by in lib/prelude.ml and lib/names.ml, and only there", await settled(page, () => { const text = document.querySelector('.wb-view[data-view="search"]')?.innerText ?? ""; return /in 2 files/.test(text) && /lib\/prelude\.ml/.test(text) && /lib\/names\.ml/.test(text); }, null, 30000) && (await unhinted("search")), await page.evaluate(() => document.querySelector('.wb-view[data-view="search"]')?.innerText.slice(0, 300) ?? ""));
await shot(page, "plain-search-1440-g100");
await page.locator("#find-in-files input").fill("");
await page.evaluate(() => {
  window.searchSeen = [];
  const sample = () => {
    const field = document.querySelector("#find-in-files");
    window.searchSeen.push(field?.shadowRoot?.querySelector("input")?.value ?? field?.value ?? "");
    if (window.searchSeen.length < 400) requestAnimationFrame(sample);
  };
  requestAnimationFrame(sample);
});
const fast = "let columns_of twice";
await page.locator("#find-in-files input").pressSequentially(fast, { delay: 0 });
check(
  "Search: typed fast, the field keeps every keystroke while the core answers",
  await settled(page, (fast) => (document.querySelector("#find-in-files")?.shadowRoot?.querySelector("input")?.value ?? "") === fast, fast, 5000) &&
    (await page.waitForTimeout(1500).then(() => page.evaluate((fast) => document.querySelector("#find-in-files")?.shadowRoot?.querySelector("input")?.value === fast, fast))),
  await page.evaluate(() => document.querySelector("#find-in-files")?.shadowRoot?.querySelector("input")?.value),
);
const searched = await page.evaluate(() => window.searchSeen);
check(
  "Search: no frame shows the field with fewer letters than were typed before it, nor anything but what was typed",
  searched.every((value, at) => fast.startsWith(value) && (at === 0 || value.length >= searched[at - 1].length)),
  JSON.stringify([...new Set(searched)]),
);
await page.locator("#find-in-files input").fill("");
await page.locator("#find-in-files input").pressSequentially("String_set", { delay: 0 });
check(
  "Search: the core searches for the last text typed, not a stale one",
  await settled(page, () => { const marks = [...document.querySelectorAll('.wb-view[data-view="search"] .w-found')]; return marks.length > 0 && marks.every((mark) => mark.textContent.toLowerCase() === "string_set") && /lib\/prelude\.ml/.test(document.querySelector('.wb-view[data-view="search"]')?.innerText ?? ""); }, null, 30000),
  await page.evaluate(() => `${document.querySelector("#find-in-files")?.shadowRoot?.querySelector("input")?.value} | ${[...document.querySelectorAll('.wb-view[data-view="search"] .w-found')].map((mark) => mark.textContent).join(",")} | ${document.querySelector('.wb-view[data-view="search"]')?.innerText.slice(0, 400) ?? ""}`),
);
await page.evaluate(() => document.activeElement?.blur());
await page.keyboard.press(`${mod}+j`);
check("plain: the bottom panel holds Problems and Project problems", await settled(page, () => !!document.querySelector('.wb-pane[data-pane="bottom"] cds-tab[data-view="problems"]') && !!document.querySelector('.wb-pane[data-pane="bottom"] cds-tab[data-view="project-problems"]'), null, 15000));
await page.locator('.wb-pane[data-pane="bottom"] cds-tab[data-view="project-problems"]').click();
check("plain: Project problems comes from the pack and checks the sources", await settled(page, () => /Problems|problem|No problems|Checking/i.test(document.querySelector('.wb-view[data-view="project-problems"]')?.innerText ?? ""), null, 60000) && (await unhinted("project-problems")), await page.evaluate(() => document.querySelector('.wb-view[data-view="project-problems"]')?.innerText.slice(0, 200) ?? ""));
await page.locator('.wb-pane[data-pane="bottom"] cds-tab[data-view="terminal"]').click();
const terminalShown = await settled(page, () => !!document.querySelector('.wb-view[data-view="terminal"] .xterm-screen'), null, 30000);
await shot(page, "plain-bottom-1440-g100");
check("plain: the Terminal tab runs a shell", terminalShown, await page.evaluate(() => document.querySelector('.wb-pane[data-pane="bottom"]')?.innerHTML.slice(0, 400) ?? "no bottom pane"));
if ((await page.evaluate(() => document.querySelector(".wb")?.dataset.code)) === "shown") await page.locator('[data-summon="code"]').click();
await settled(page, () => document.querySelector(".wb")?.dataset.code === "hidden");
await page.locator('.wb-view[data-view="terminal"] .xterm-screen').first().click();
await page.waitForTimeout(300);
await page.keyboard.type("echo plain-repo-marker", { delay: 20 });
await page.keyboard.press("Enter");
check("plain: a command typed in it answers", await settled(page, () => [...document.querySelectorAll('.wb-view[data-view="terminal"] .xterm-rows > div')].some((row) => row.textContent.trim() === "plain-repo-marker"), null, 20000));
await shot(page, "plain-terminal-1440-g100");
await page.evaluate(() => document.activeElement?.blur());
await page.keyboard.press(`${mod}+j`);
await settled(page, () => document.querySelector(".wb")?.dataset.bottom === "hidden");

// D33: the same small workspace switcher in every preset; switching is the person's pick in it, and says the way back
const preset = (page) => page.evaluate(() => ({ name: document.querySelector("#presets")?.dataset.preset ?? "", place: document.querySelector("#presets")?.dataset.place ?? "", shown: !!document.querySelector("#presets")?.checkVisibility() }));
const pickPreset = async (page, name) => {
  await page.locator("#presets").click();
  await page.locator(`:is(#presets, #presets-panel) [data-preset-item="${name}"]`).click();
};
await page.locator('cds-header-nav-item[data-mode="Agents"]').click();
await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents");
let seen = await preset(page);
check("D33: Agents shows the workspace switcher beside TeaIDE's name, naming Agents", seen.shown && seen.name === "Agents" && seen.place === "header", JSON.stringify(seen));
check("D33: the Layouts menu holds layouts only, no workspace preset to land on by mistake", await page.evaluate(() => ![...document.querySelectorAll("#layout-menu cds-header-menu-item")].some((item) => /Workspace/.test(item.textContent))));
await page.locator('cds-header-nav-item[data-mode="Diff"]').click();
await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Diff");
seen = await preset(page);
check("D33: Diff shows the same switcher", seen.shown && seen.name === "Agents" && seen.place === "header", JSON.stringify(seen));
await pickPreset(page, "Classic IDE");
check("D33: picking Classic IDE goes to its Code layout, the switcher naming it", await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Code" && document.querySelector("#presets")?.dataset.preset === "Classic IDE", null, 30000), JSON.stringify(await preset(page)));
check("D33: the switch says itself and the way back", await settled(page, () => /TeaIDE is Classic IDE now; the switcher beside TeaIDE's name goes back to Agents/.test(document.body.innerText), null, 10000));
await shot(page, "plain-preset-classic-1440-g100");
await pickPreset(page, "Tiling WM");
check(
  "D33: Tiling WM shows the same switcher at the start of its status line",
  await settled(page, () => !!document.querySelector(".wb-tiles") && document.querySelector("#presets")?.dataset.preset === "Tiling WM" && document.querySelector("#presets")?.dataset.place === "status" && document.querySelector("#presets")?.checkVisibility(), null, 60000),
  JSON.stringify(await preset(page)),
);
await shot(page, "plain-preset-tiled-1440-g100");
await pickPreset(page, "Live tiles");
check(
  "D33: Live tiles shows the same switcher on its Start bar",
  await settled(page, () => !!document.querySelector(".st-startbar #presets") && document.querySelector("#presets")?.dataset.preset === "Live tiles" && document.querySelector("#presets")?.checkVisibility(), null, 60000),
  JSON.stringify(await preset(page)),
);
await shot(page, "plain-preset-tiles-1440-g100");
await pickPreset(page, "Agents");
check("D33: and back to Agents from Live tiles in one pick", await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents" && !!document.querySelector("#canvas") && document.querySelector("#presets")?.dataset.preset === "Agents", null, 60000), JSON.stringify(await preset(page)));

// D33: the key map scrolls, finds and closes on Esc
await page.setViewportSize({ width: 1440, height: 520 });
await page.evaluate(() => document.activeElement?.blur());
await page.keyboard.press(`${mod}+/`);
check("D33: ⌘/ opens the key map with its search focused", await settled(page, () => !!document.querySelector("#keymap") && document.activeElement?.closest?.("#keymap-search") !== null && !!document.querySelector("#keymap-search"), null, 10000));
const scrolled = await page.evaluate(() => {
  const sheet = document.querySelector("#keymap");
  const before = sheet.scrollTop;
  sheet.scrollTop = sheet.scrollHeight;
  return { tall: sheet.scrollHeight > sheet.clientHeight, moved: sheet.scrollTop > before, fits: sheet.getBoundingClientRect().bottom <= window.innerHeight };
});
check("D33: on a short window the key map stays in the window and scrolls", scrolled.tall && scrolled.moved && scrolled.fits, JSON.stringify(scrolled));
await page.keyboard.type("diff");
check(
  "D33: typing in its search keeps only the keys whose words match",
  await settled(page, () => {
    const rows = [...document.querySelectorAll("#keymap .wb-keymap-row")];
    return rows.length > 0 && rows.every((row) => /diff/i.test(`${row.closest("[data-keymap-group]")?.dataset.keymapGroup ?? ""} ${row.textContent}`));
  }, null, 5000),
  await page.evaluate(() => [...document.querySelectorAll("#keymap .wb-keymap-row")].map((row) => row.textContent).join(" | ")),
);
await shot(page, "plain-keymap-search-1440x520-g100");
await page.keyboard.press("Escape");
check("D33: Esc closes it, even from its search", await settled(page, () => !document.querySelector("#keymap"), null, 5000));
await page.setViewportSize({ width: 1440, height: 900 });

// D43: a failed agent says why in plain words with its next step, and a hand-off does not repeat a model-setup failure
await say("Rename unique_by to dedupe_by in lib/prelude.ml");
check(
  "D43: an agent the replay has no turn for says so in its row and its card, with Set up a model next and no hand-off",
  await settled(page, () => { const canvas = document.querySelector("#canvas"); const text = canvas?.innerText ?? ""; return /Failed: The replay has no turn for this request/.test(text) && /failed/.test(text) && [...canvas.querySelectorAll("cds-button, button")].some((button) => /Set up a model/.test(button.textContent)) && /A hand-off would fail the same way/.test(text) && ![...canvas.querySelectorAll(".wb-ruling")].some((button) => button.dataset.ruling === "Hand off" || /Hand off/.test(button.textContent)); }, null, 60000),
  await page.evaluate(() => document.querySelector("#canvas")?.innerText.slice(0, 900)),
);
child.kill("SIGTERM");

// Taxonomy (TypeScript): the person's edit in Your changes through typescript-language-server, Source control from the
// pack with no widgets/, and the badge against the list while the recorded goal stages its change
const source = join(root, "demo/projects/taxonomy");
if (existsSync(join(source, "package.json"))) {
  const modules = join(tmpdir(), "teaide-taxonomy-modules");
  if (!existsSync(join(modules, "node_modules/typescript/package.json"))) {
    mkdirSync(modules, { recursive: true });
    execFileSync("cp", [join(source, "package.json"), join(modules, "package.json")]);
    execFileSync("npm", ["install", "--no-audit", "--no-fund", "--ignore-scripts", "--legacy-peer-deps"], { cwd: modules, stdio: "ignore" });
  }
  const taxonomy = mkdtempSync(join(tmpdir(), "teaide-plain-taxonomy-"));
  rmdirSync(taxonomy);
  execFileSync("git", ["clone", "-q", source, taxonomy]);
  symlinkSync(join(modules, "node_modules"), join(taxonomy, "node_modules"));
  writeFileSync(join(taxonomy, ".git/info/exclude"), "node_modules\n", { flag: "a" });
  mkdirSync(join(taxonomy, ".teaide"));
  writeFileSync(join(taxonomy, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
  writeFileSync(join(taxonomy, ".teaide/agents.json"), JSON.stringify({ edits: "ask_before_changes" }));
  const tax = core(taxonomy, { TEAIDE_DEMO_WORLD: "taxonomy" });
  const taxUrl = await address(tax);
  const tpage = await opened(taxUrl);
  check("taxonomy: it opens on Agents with no widgets/ folder", (await settled(tpage, () => document.querySelector(".wb")?.dataset.layout === "Agents", null, 120000)) && !existsSync(join(taxonomy, "widgets")));
  await tpage.waitForTimeout(5000);
  check("D36: opening taxonomy, which is not an OCaml project, leaves no _build/ in it", !existsSync(join(taxonomy, "_build")), git(taxonomy, "status", "--porcelain"));
  mkdirSync(join(taxonomy, "packages/ui/_build/default"), { recursive: true });
  writeFileSync(join(taxonomy, "packages/ui/_build/default/built.js"), "export {}\n");
  const route = join(taxonomy, "app/api/posts/route.ts");
  writeFileSync(route, readFileSync(route, "utf8").replace("return new Response(JSON.stringify(posts))", "const listed = JSON.stringify(posts)\n    return new Response(listed)"));
  await toDiff(tpage);
  await toSection(tpage, "changes");
  const mine = () => tpage.evaluate(() => [...document.querySelectorAll("#canvas .wb-changes .wb-review-file")].map((file) => file.dataset.file));
  check("taxonomy: the person's edit is in Your changes", await settled(tpage, () => [...document.querySelectorAll("#canvas .wb-changes .wb-review-file")].some((file) => file.dataset.file === "app/api/posts/route.ts"), null, 60000), JSON.stringify(await mine()));
  check("D36: an untracked _build/ the .gitignore does not cover is not among them", (await mine()).every((path) => !path.includes("_build/")), JSON.stringify(await mine()));
  check(
    "D36: a quiet line says it is left out as build output",
    await settled(tpage, () => /packages\/ui\/_build\/ left out: build output/.test(document.querySelector("#canvas .wb-changes-left-out")?.textContent ?? ""), null, 10000),
    await tpage.evaluate(() => document.querySelector("#canvas .wb-changes")?.innerText.slice(0, 300) ?? ""),
  );
  let typed = null;
  for (let tries = 0; tries < 12 && !typed; tries++) {
    const at = await wordAt(tpage, '#canvas .wb-review-file[data-file="app/api/posts/route.ts"] x-diff .cm-content', "stringify");
    if (at === null) break;
    await tpage.mouse.move(at.x, at.y);
    typed = await settled(tpage, () => [...document.querySelectorAll(".cm-tooltip-hover")].some((tip) => /stringify\(/.test(tip.innerText)), null, 10000).then((ok) => (ok ? true : null));
    if (!typed) await tpage.mouse.move(5, 300);
  }
  check("taxonomy: hovering stringify in Your changes shows its type from the TypeScript server", !!typed);
  await shot(tpage, "taxonomy-your-changes-1440-g100");
  await tpage.locator('cds-header-nav-item[data-mode="Agents"]').click();
  await settled(tpage, () => document.querySelector(".wb")?.dataset.layout === "Agents");
  await tpage.locator("#canvas .sp-field").click();
  await tpage.keyboard.type("Fix the posts API crash after the Prisma migration");
  await tpage.keyboard.press("Enter");
  check("taxonomy: the recorded goal's change is counted on the Diff switch", await settled(tpage, () => Number(document.querySelector('[data-mode="Diff"]')?.dataset.count ?? "0") > 0, null, 180000));
  await toDiff(tpage);
  await toSection(tpage, "review");
  await badgeMatches(tpage, "taxonomy, the goal's change staged");
  await toSection(tpage, "changes");
  await settled(tpage, () => !!document.querySelector("#canvas .wb-changes .wb-review-file"), null, 30000);
  const listedThen = await mine();
  check("taxonomy: with the agents at work Your changes still holds the person's edit and nothing of their worktrees", listedThen.includes("app/api/posts/route.ts") && !listedThen.some((path) => path.startsWith(".teaide/")), JSON.stringify(listedThen));
  await tpage.locator('cds-header-nav-item[data-mode="Agents"]').click();
  await settled(tpage, () => document.querySelector(".wb")?.dataset.layout === "Agents");
  const field = (await tpage.locator("#canvas .wb-composer-field").count()) > 0 ? "#canvas .wb-composer-field" : "#canvas .sp-field";
  await tpage.locator(field).click();
  await tpage.keyboard.type("show source control");
  await tpage.keyboard.press("Enter");
  if (await settled(tpage, () => !!document.querySelector("#offer-new"), null, 3000)) await tpage.locator("#offer-new").click();
  check("taxonomy: Source control comes from the pack", await settled(tpage, () => /route\.ts/.test(document.querySelector('.wb-view[data-view="scm"]')?.innerText ?? ""), null, 60000), await tpage.evaluate(() => document.querySelector('.wb-view[data-view="scm"]')?.innerText.slice(0, 200) ?? "no scm view"));
  await shot(tpage, "taxonomy-source-control-1440-g100");
  tax.kill("SIGTERM");
} else check("taxonomy: demo/projects/taxonomy is checked out", false, "run git submodule update --init demo/projects/taxonomy");

check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
await browser.close();
const failed = results.filter((result) => !result.ok).length;
console.log(`\n${results.length - failed}/${results.length} plain-repo checks passed`);
process.exit(failed === 0 ? 0 : 1);
