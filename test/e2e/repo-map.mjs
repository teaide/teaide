// Q4b on the replay provider and a small OCaml repository: the planner's brief opens with the repository map (its
// files and their definitions, the file the goal names first), the planner runs on the cheaper planning model, its
// program's Code.search call answers with typed hits (the definition first, nothing from an ignored file), and the goal
// journals what it took (goal.measured), which the agent pane shows as one quiet line. No tokens are spent.
// Usage: node repo-map.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const goal = "Say where src/parser.ml defines parse_select and who calls it";
const project = mkdtempSync(join(tmpdir(), "teaide-repo-map-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
const files = {
  "src/parser.mli": "(** The parser. *)\n\nval parse_select : string list -> string\nval parse_insert : string list -> string\n",
  "src/parser.ml": "let parse_select tokens = String.concat \" \" tokens\nlet parse_insert tokens = String.concat \",\" tokens\n",
  "src/lexer.ml": "let tokens text = String.split_on_char ' ' text\nlet run text = Parser.parse_select (tokens text)\n",
  "test/test_parser.ml": "let () = assert (Parser.parse_select [ \"a\" ] = \"a\")\n",
  "README.md": "# sqlgg-like\n",
  ".gitignore": "_build/\n",
  "_build/default/src/parser.ml": "let parse_select tokens = tokens\n",
};
for (const [path, text] of Object.entries(files)) {
  mkdirSync(dirname(join(project, path)), { recursive: true });
  writeFileSync(join(project, path), text);
}
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
const program = [
  "Searching for the name first.",
  "",
  "```elm",
  "module Main exposing (main)",
  "",
  "import Agent exposing (..)",
  "import Code",
  "",
  "",
  "main : Task String String",
  "main =",
  '    Code.search { query = "parse_select" } Code.searchOptions',
  '        |> mapErr (\\_ -> "the search failed")',
  "```",
];
const answer = ["parse_select is defined in src/parser.ml and called from src/lexer.ml and the tests.", "", "```json", '{"target": "project", "no_work": "a question about the code, answered"}', "```"];
writeFileSync(
  join(project, ".teaide/replay.json"),
  JSON.stringify({ goals: [{ goal, planner: [{ reply: program, input: 900, cached: 4000, output: 60 }, { reply: answer, input: 300, cached: 4200, output: 40 }] }] }),
);
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: ".teaide/replay.json" }));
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
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(150);
  }
};

await page.goto(`${url}&workspace=classic-ide&layout=Code`);
check("the pack draws the workbench", await settled(() => document.querySelector(".wb-rail") && document.querySelector(".wb-composer-field"), null, 120000));
await page.locator(".wb-composer-field").click();
await page.keyboard.type(goal);
await page.keyboard.press("Enter");

const ended = await until(() => logged("goal.ended")[0], 60000);
check("the goal ends with no work", ended?.payload.ending?.tag === "no_work", JSON.stringify(ended?.payload));
const [first, second] = received();
const system = first?.system ?? "";
check(
  "the planner's brief opens with the repository map: the named file first, with its interface's definitions",
  /^Repository map \((lexical|symbols from [^)]*)\): /.test(system) &&
    /\nsrc\/parser\.ml \(\+ \.mli\)\n  val parse_select : string list -> string\n/.test(system) &&
    system.indexOf("src/parser.ml") < system.indexOf("src/lexer.ml") &&
    system.includes("Code.search"),
  system.slice(0, 600),
);
check("the map never shows an ignored file", !system.includes("_build/"), system.slice(0, 600));
check("the planner runs on the cheaper planning model", first?.model === "claude-sonnet-5-5", JSON.stringify(first?.model));
// the program's result, a String, comes back to the model as an Elm string literal on its own line
const hits = (() => {
  const line = (second?.last ?? "").split("\n").find((text) => text.startsWith('"{\\"hits\\"'));
  try {
    return JSON.parse(JSON.parse(line));
  } catch {
    return null;
  }
})();
check(
  "the program's Code.search answers typed hits, the definitions first",
  hits?.hits?.[0]?.kind === "definition" &&
    hits.hits.some((hit) => hit.file === "src/parser.ml" && hit.line === 1 && hit.kind === "definition") &&
    hits.hits.some((hit) => hit.file === "src/parser.mli" && hit.line === 3 && hit.kind === "definition") &&
    hits.hits.some((hit) => hit.file === "src/lexer.ml" && hit.line === 2 && hit.kind === "use") &&
    hits.hits.some((hit) => hit.file === "test/test_parser.ml" && hit.kind === "use"),
  (second?.last ?? "").slice(0, 600),
);
check("and nothing from an ignored file", hits !== null && !hits.hits.some((hit) => hit.file.startsWith("_build/")), JSON.stringify(hits));
const measured = logged("goal.measured")[0];
check(
  "the goal journals its turns, fresh, cached and output tokens and seconds",
  measured?.payload.turns === 2 &&
    measured.payload.input_tokens === 1200 &&
    measured.payload.cached_tokens === 8200 &&
    measured.payload.output_tokens === 100 &&
    measured.payload.seconds > 0,
  JSON.stringify(measured?.payload),
);
const line = await until(
  () => page.evaluate(() => [...document.querySelectorAll('.wb-view[data-view="agent"] *')].map((node) => node.textContent).find((text) => /^2 turns · 1\.2k in · 8\.2k cached, a tenth of it charged · 100 out · \d+ s$/.test(text.trim()))),
  15000,
);
check("the agent pane shows what the goal took as one quiet line", !!line, String(line));
if (shots) await page.screenshot({ path: join(shots, "repo-map-measured.png") });
check("no page errors", errors.length === 0, errors.join("\n"));

await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
