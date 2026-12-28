// A chat put on another model by asking its agent, there and back: the same request goes on by itself on the model
// asked for, in the same session, the model button follows, and a name that fits several is asked about.
// Usage: node chat-model.mjs [build dir] [folder for screenshots].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const core = join(resolve(process.argv[2] ?? "../../_build/default"), "core/bin/main.exe");
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-model-")));
const bin = join(scratch, "bin"), project = join(scratch, "shop");
mkdirSync(bin);
writeFileSync(join(bin, "claude"), `#!/bin/sh\n[ "$1" = auth ] && exec echo '{"loggedIn":true,"email":"rest@example.invalid"}'\nexec '${process.execPath}' '${resolve("fake-claude-model.mjs")}' "$@"\n`, { mode: 0o755 });
const heard = join(scratch, "heard");
const env = { ...process.env, FAKE_HEARD: heard, PATH: bin + ":" + process.env.PATH, TEAIDE_HOME: join(scratch, "state"), TEAIDE_CONFIG: join(scratch, "config"), XDG_CONFIG_HOME: join(scratch, "xdg"), TEAIDE_TRUST: "yes", TEAIDE_KEYCHAIN: "off" };
const teaide = (...args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 60000 });
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(project, "README.md"), "shop\n");
writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "claude", model: "claude-fable-5-2" }));
const git = (...args) => execFileSync("git", ["-C", project, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", ...args], { stdio: "ignore" });
git("init", "-b", "main");
git("add", "README.md");
git("commit", "-m", "Fixture");
const pause = (ms) => new Promise((done) => setTimeout(done, ms));
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok   " : "FAIL "} ${name}${ok ? "" : ` — ${detail}`}`);
};

let browser;
try {
  const opened = JSON.parse(teaide("open", project, "--json")).project;
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  const shot = async (name) => {
    if (!shots) return;
    for (const [width, height] of [[1440, 900], [390, 844]]) { await page.setViewportSize({ width, height }); await pause(400); await page.screenshot({ path: join(shots, `model-${name}-${width}.png`) }); }
    await page.setViewportSize({ width: 1440, height: 900 });
  };
  const ask = async (words) => { await page.locator("#ch-say").fill(words); await page.locator("#ch-say").press("Enter"); };
  await page.goto(opened.url);
  await page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 30000 });
  await page.getByRole("button", { name: "New chat in shop", exact: true }).click({ timeout: 20000 });

  const thread = page.locator(".ch-thread"), chip = page.locator(".ch-composer");
  const switched = (name) => thread.getByText(`Switched to ${name}`);
  const turns = () => readFileSync(heard, "utf8").trim().split("\n").map((line) => JSON.parse(line));

  await ask("Rebase the branch\nby: Opus 5.6");
  await thread.getByText("Done by claude-opus-5-6.").waitFor({ timeout: 40000 });
  check("the same request goes on by itself on the model asked for", turns().map((turn) => turn.model).join(" ") === "claude-fable-5-2 claude-opus-5-6" && turns()[1].words.includes("Rebase the branch"), JSON.stringify(turns()));
  check("in the same session, with all said so far", new Set(turns().map((turn) => turn.session_id)).size === 1, JSON.stringify(turns()));
  check("the person's words stand once", (await thread.locator(".ch-you").count()) === 1, await thread.innerText());
  await chip.getByText("Opus 5.6").waitFor({ timeout: 5000 }).catch(() => undefined);
  check("the model button follows", /Opus 5\.6/.test(await chip.innerText()), await chip.innerText());
  for (const fold of await thread.locator("details.ch-steps:not([open]) > summary").all()) await fold.click();
  check("one row tells it", (await switched("Opus 5.6").count()) === 1, await thread.innerText());
  await shot("there");

  await ask("And now the notes\nby: Fable 5.2");
  await thread.getByText("Done by claude-fable-5-2.").waitFor({ timeout: 40000 });
  await chip.getByText("Fable 5.2").waitFor({ timeout: 5000 }).catch(() => undefined);
  check("and back as easily", /Fable 5\.2/.test(await chip.innerText()) && turns().length === 4, await chip.innerText());

  await ask("Now the tests\nby: claude");
  await thread.getByText(/claude fits several models: .*claude-opus-5-5.*claude-opus-5-6/).waitFor({ timeout: 20000 });
  check("a name that fits several is asked about, and nothing changes", /Fable 5\.2/.test(await chip.innerText()) && turns().length === 5, await chip.innerText());

  await ask("Now the docs\nby: Fable 5.2");
  await thread.getByText(/This chat is on Fable 5\.2 already/).waitFor({ timeout: 20000 });
  check("asked for the model it is on, it goes on in the same turn", turns().length === 6, String(turns().length));

  await ask("Now the rest\nby: Gemini 9");
  await thread.getByText(/No model called Gemini 9 is set up here/).waitFor({ timeout: 20000 });
  check("a model nobody set up is said to be missing", turns().length === 7, String(turns().length));
  await shot("back");
} catch (problem) {
  check("the suite runs to its end", false, problem.stack);
} finally {
  await browser?.close();
  try { teaide("daemon", "stop"); } catch {}
}
process.exit(failed === 0 ? 0 : 1);
