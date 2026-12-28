// Two projects whose cores give a question the same number: the one answered in the first leaves the second's open.
// Usage: node same-numbers.mjs [build dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const core = join(resolve(process.argv[2] ?? "../../_build/default"), "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-numbers-")));
const bin = join(scratch, "bin"), go = join(scratch, "go"), heard = join(scratch, "heard");
for (const folder of [bin, go]) mkdirSync(folder);
for (const name of ["claude", "codex"])
  writeFileSync(join(bin, name), `#!/bin/sh\nFAKE_AS=${name} exec '${process.execPath}' '${resolve("fake-helpers.mjs")}' "$@"\n`, { mode: 0o755 });
const env = { ...process.env, FAKE_HEARD: heard, FAKE_GO: go, HOME: scratch, PATH: bin + ":" + process.env.PATH, TEAIDE_HOME: join(scratch, "state"), TEAIDE_CONFIG: join(scratch, "config"), XDG_CONFIG_HOME: join(scratch, "xdg"), TEAIDE_TRUST: "yes", TEAIDE_KEYCHAIN: "off" };
const teaide = (...args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 60000 });
const projects = ["left", "right"].map((name) => join(scratch, name));
for (const project of projects) {
  mkdirSync(join(project, ".teaide"), { recursive: true });
  writeFileSync(join(project, "README.md"), "fixture\n");
  writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "claude", model: "claude-fable-5-2", profiles: [["claude_model", { model: "claude-fable-5-2" }]] }));
  const git = (...args) => execFileSync("git", ["-C", project, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", ...args], { stdio: "ignore" });
  git("init", "-b", "main");
  git("add", "README.md");
  git("commit", "-m", "Fixture");
}
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok   " : "FAIL "} ${name}${ok ? "" : ` — ${detail}`}`);
};

let browser;
try {
  teaide("open", projects[1], "--json");
  const opened = JSON.parse(teaide("open", projects[0], "--json")).project;
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  const card = page.locator(".ch-decision").filter({ hasText: "outside the project's sandbox" });
  const numbers = (project) => [...new Set([...readFileSync(join(project, ".teaide", "log", "events.jsonl"), "utf8").matchAll(/"ask":\s*"([^"]+)"/g)].map(([, number]) => number))];
  await page.goto(opened.url);
  await page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 30000 });
  for (const name of ["left", "right"]) {
    const made = join(scratch, `${name}.txt`);
    await page.getByRole("button", { name: `New chat in ${name}`, exact: true }).click({ timeout: 20000 });
    await page.locator("#ch-say").fill(`free: echo hi > ${made}\nsay: ${name} is done.`);
    await page.locator("#ch-say").press("Enter");
    check(`${name}: its question can be answered`, await card.filter({ hasText: `${name}.txt` }).waitFor({ timeout: 30000 }).then(() => true, () => false), await page.locator(".ch-main").innerText());
    await card.getByRole("button", { name: "Run it" }).click({ timeout: 5000 });
    check(`${name}: the answer reaches it`, (await page.locator(".ch-thread").getByText(`${name} is done.`, { exact: true }).waitFor({ timeout: 20000 }).then(() => true, () => false)) && existsSync(made), await page.locator(".ch-main").innerText());
  }
  const [left, right] = projects.map(numbers);
  check("both projects gave their question the same number, so this suite looks at what it is for", left.length === 1 && left.join() === right.join(), JSON.stringify([left, right]));
} catch (problem) {
  check("the suite runs to its end", false, problem.stack);
} finally {
  await browser?.close();
  try { teaide("daemon", "stop"); } catch {}
}
process.exit(failed === 0 ? 0 : 1);
