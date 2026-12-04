// `teaide new app` end to end (docs/apps.md step 1): a canvas app made in the person's widgets folder loads live in the
// built-in screens, its canvas draws coloured pixels, and its rights come to the person as one consent card that lists
// them. Usage: node new-app.mjs [build dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const scratch = mkdtempSync(join(tmpdir(), "teaide-new-app-"));
const project = join(scratch, "project");
const config = join(scratch, "config");
mkdirSync(project);
mkdirSync(config);
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
git("config", "user.name", "Tester");
git("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# Notes\n");
git("add", "-A");
git("commit", "-qm", "Start");
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
const env = { ...process.env, TEAIDE_CONFIG: config, TEAIDE_NAME: "Tester" };
const teaide = join(build, "core/bin/main.exe");

const said = execFileSync(teaide, ["new", "app", "spark-field", "--kind", "canvas"], { encoding: "utf8", env });
const folder = join(config, "widgets", "spark-field");
const manifest = JSON.parse(readFileSync(join(folder, "app.json"), "utf8"));
check("teaide new app writes app.json in the person's widgets folder, by the person", manifest.name === "spark-field" && manifest.kinds[0] === "canvas" && manifest.author === "tester" && manifest.entries[0] === "SparkField", JSON.stringify(manifest));
check("with its entry module and its replay test", readFileSync(join(folder, "SparkField.elm"), "utf8").startsWith("module SparkField exposing") && JSON.parse(readFileSync(join(folder, "tests/replay.json"), "utf8")).entry === "SparkField");
check("and says where it is and what rights it asks", said.includes(folder) && /Network: none/.test(said), said);

const child = start(teaide, [project, "--shell", join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"], env });
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
const settled = (fn, arg, timeout = 20000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
await page.goto(builtinOnly(url));
await page.locator("cds-side-nav-link", { hasText: "Widgets" }).click();

const drawn = await settled(() => {
  const canvas = document.querySelector("#w-SparkField x-drawing")?.shadowRoot?.querySelector("canvas");
  const gl = canvas?.getContext("webgl");
  if (!gl || canvas.width === 0) return false;
  const bytes = new Uint8Array(canvas.width * canvas.height * 4);
  gl.readPixels(0, 0, canvas.width, canvas.height, gl.RGBA, gl.UNSIGNED_BYTE, bytes);
  let coloured = 0;
  for (let at = 0; at < bytes.length; at += 4) if (bytes[at + 3] > 200 && Math.max(bytes[at], bytes[at + 1], bytes[at + 2]) > 40) coloured++;
  return coloured > (canvas.width * canvas.height) / 4;
});
check("the app loads live and its canvas draws", drawn, await page.evaluate(() => document.querySelector("#w-SparkField")?.innerText.slice(0, 200) ?? "no card"));

const log = join(project, ".teaide/log/events.jsonl");
const asked = () => readFileSync(log, "utf8").split("\n").filter((line) => line.includes('"app_rights"')).map((line) => JSON.parse(line));
check("its rights are asked once", asked().length === 1 && asked()[0].payload.call.app === "spark-field", JSON.stringify(asked()).slice(0, 300));
await page.locator("#queue-action").click();
await page.waitForSelector("#queue", { timeout: 10000 });
const card = await page.evaluate(() => ({
  heading: document.querySelector("#queue cds-modal-heading")?.innerText ?? "",
  rights: [...document.querySelectorAll("#queue .consent-rights li")].map((item) => item.innerText.trim()),
  buttons: [...document.querySelectorAll("#queue cds-modal-footer-button")].map((button) => button.innerText.trim()),
}));
check(
  "one consent card lists its rights",
  /Spark field/.test(card.heading) && ["Project files: none", "Commands: none", "Network: none"].every((line) => card.rights.includes(line)) && !card.buttons.includes("Always"),
  JSON.stringify(card),
);
check("no page errors", errors.length === 0, errors.join("; "));

await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
