// A check that already fails on this machine is no reason to undo an edit (replayed). The project's build needs a
// program this machine lacks: a comment edit whose build fails the same way without it is kept, one plain line says
// the build already fails here with its first error, and the work ends in Changed 1 file; an edit that breaks the
// build in a new way is still undone.
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-build-baseline-")));
const core = join(build, "core/bin/main.exe");
const env = {
  ...process.env,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 25000 });

const repo = join(scratch, "tables");
mkdirSync(join(repo, "lib"), { recursive: true });
const git = (...args) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8" });
git("init", "-b", "master");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
const plain = "let store : string list ref = ref []\n";
writeFileSync(join(repo, "dune-project"), "(lang dune 3.0)\n");
mkdirSync(join(repo, "proofs"));
writeFileSync(join(repo, "proofs/dune"), "(rule\n (target proof.txt)\n (action (with-stdout-to proof.txt (run teaide-missing-prover))))\n");
writeFileSync(join(repo, "lib/dune"), "(library\n (name tables))\n");
writeFileSync(join(repo, "lib/tables.ml"), plain);
writeFileSync(join(repo, ".gitignore"), "_build\n");
git("add", ".");
git("commit", "-m", "Fixture");
mkdirSync(join(repo, ".teaide"));

const request = "Comment the tables store";
const brief = "Add a comment above store in lib/tables.ml";
const commented = "(* Tables known so far, newest first. *)\n" + plain;
const broken = "let store : string list ref = ref [\n";
const program = (said, text) => [
  said, "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "",
  "type Err", "    = Io IoErr", "    | Check String", "", "",
  "main : Task Err String", "main =",
  `    write "lib/tables.ml" ${JSON.stringify(text)}`,
  '        |> andThen (\\_ -> shell "dune build 2>&1")',
  "        |> mapErr Io",
  '        |> andThen (\\built -> if built.code /= 0 then fail (Check built.out) else succeed "built")',
  "```",
];
const replay = join(repo, ".teaide", "replay.json");
writeFileSync(replay, JSON.stringify({
  goals: [{
    goal: request,
    planner: [
      { reply: ["Reading the store.", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task IoErr String", "main =", '    read "lib/tables.ml"', "```"] },
      { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Comment the store", brief }] }), "```"] },
    ],
    parts: [{
      part: brief,
      turns: [
        { reply: program("Changing the store, then building.", broken) },
        { reply: program("Adding the comment, then building.", commented) },
        { reply: ["The store has its comment; the build already fails here without it."] },
      ],
    }],
  }],
}));
writeFileSync(join(repo, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));

let browser;
try {
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.getByRole("button", { name: "New chat in tables", exact: true }).click();
  const message = page.locator("#ch-say");
  await message.fill(request);
  await message.press("Enter");
  const thread = page.locator(".ch-thread");
  const changed = thread.locator(".ch-changed");
  await changed.waitFor({ timeout: 90000 }).catch(async (error) => {
    throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await thread.innerText()).replace(/\s+/g, " "));
  });

  const filed = (text) => thread.locator("[data-filed]").filter({ hasText: text });
  assert.equal(await filed("No changes kept: the program failed, so its edits to lib/tables.ml were undone.").count(), 1);
  console.log("The edit that broke the build in a new way is undone, in one plain line.");
  await thread.getByText("The store has its comment; the build already fails here without it.", { exact: true }).waitFor({ timeout: 30000 });
  const kept = filed("dune build 2>&1 already fails on this machine without this edit: Error: Program teaide-missing-prover not found");
  assert.equal(await kept.count(), 1, (await thread.innerText()).replace(/\s+/g, " "));
  assert.ok(!/Conflict|nothing written/.test(await thread.innerText()));
  console.log("The comment whose build already failed is kept, and one plain line says the build already fails here.");

  assert.match(await changed.innerText(), /^Changed 1 file/);
  assert.equal(readFileSync(join(repo, "lib/tables.ml"), "utf8"), commented);
  console.log("The work ends with Changed 1 file, and the comment is in the clone.");
} finally {
  await browser?.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
