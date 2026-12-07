import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";
import { start, stop } from "./harness.mjs";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const project = mkdtempSync(join(tmpdir(), "teaide-model-settings-"));
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-b", "main");
writeFileSync(join(project, "README.md"), "# Model settings fixture\n");
git("add", "README.md");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-m", "Create fixture");
const question = "Where is the settings test?";
for (const profile of ["first", "second"]) {
  writeFileSync(join(project, profile + ".json"), JSON.stringify({
    questions: [{
      question,
      turns: [
        { reply: ["Reading the fixture.", "```elm", "module Main exposing (main)", "import Agent exposing (..)", 'main = read "README.md" |> mapErr (\\_ -> "missing file")', "```"],
          wait: profile === "first" ? 5 : 0 },
        { reply: "Reply from " + profile + " Replay." },
      ],
    }],
  }));
}
const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(build, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
});
const address = await new Promise((found, failed) => {
  child.once("exit", code => failed(new Error("TeaIDE exited with " + code)));
  createInterface({ input: child.stdout }).on("line", line => {
    if (line.startsWith("TeaIDE: ")) found(new URL(line.slice(8)));
  });
});
address.searchParams.set("workspace", "home");
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const view = async width => {
  const page = await browser.newPage({ viewport: { width, height: width === 390 ? 844 : 900 }, reducedMotion: "reduce" });
  page.on("pageerror", error => errors.push(error.message));
  await page.goto(address.href);
  return page;
};
const shoot = async (page, name) => {
  if (!shots) return;
  mkdirSync(shots, { recursive: true });
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: join(shots, name + ".png") });
};
const waitForValue = (page, selector, value) => page.waitForFunction(
  ({ selector, value }) => document.querySelector(selector)?.value === value,
  { selector, value },
);
const checkBlocker = page => page.evaluate(() => {
  const panel = document.querySelector(".ch-blocked");
  const field = [...document.querySelectorAll(".ch-say")].find(element => element.getBoundingClientRect().width);
  const chip = document.querySelector("#ms-chat");
  const rectangle = element => element.getBoundingClientRect();
  return [
    rectangle(panel).left === rectangle(field).left,
    rectangle(panel.querySelector(".ch-blocked-title")).left === rectangle(field).left + parseFloat(getComputedStyle(field).paddingLeft),
    rectangle(field).top - rectangle(panel).bottom,
    rectangle(chip).top - rectangle(field).bottom,
  ];
});
const saveReplay = async (page, script) => {
  await page.getByRole("radio", { name: /Replay/ }).check();
  await page.getByLabel("Replay file").fill(script);
  await page.getByRole("button", { name: "Save project default" }).click();
  await page.getByRole("dialog", { name: "Model", exact: true }).waitFor({ state: "hidden" });
};

try {
  const page = await view(1440);
  const homeDraft = page.locator("#hs-ask-top");
  await homeDraft.fill("Keep the Home draft.");
  await page.locator("#ms-home-top").click();
  await page.getByRole("heading", { name: "Model", exact: true }).waitFor();
  await page.getByRole("button", { name: "Cancel" }).click();
  assert.equal(await homeDraft.inputValue(), "Keep the Home draft.");

  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator("[data-chat-new]").click();
  const draft = page.locator("#ch-say");
  await draft.fill(question);
  await draft.press("Enter");
  await page.getByRole("alert", { name: "No model yet" }).waitFor();
  assert.deepEqual(await checkBlocker(page), [true, true, 12, 8]);
  await shoot(page, "blocked-1440");
  const unconfigured = await view(390);
  await unconfigured.locator('.hs-tray [data-dock="view:threads"]').click();
  await unconfigured.locator("[data-chat-new]").click();
  await unconfigured.locator("#ch-say-phone").fill(question);
  await unconfigured.locator("#ch-say-phone").press("Enter");
  await unconfigured.getByRole("alert", { name: "No model yet" }).waitFor();
  assert.deepEqual(await checkBlocker(unconfigured), [true, true, 12, 8]);
  await shoot(unconfigured, "blocked-390");
  await unconfigured.getByRole("button", { name: "Set up a model" }).click();
  await unconfigured.getByRole("heading", { name: "Model", exact: true }).waitFor();
  await shoot(unconfigured, "settings-390");
  await unconfigured.close();
  await page.getByRole("button", { name: "Set up a model" }).click();
  await page.getByRole("heading", { name: "Model", exact: true }).waitFor();
  await shoot(page, "settings-1440");
  await saveReplay(page, "first.json");
  await waitForValue(page, "#ch-say", question);
  await draft.press("Enter");
  await page.getByText("Reply from first Replay.", { exact: true }).first().waitFor();

  await draft.fill("Keep the first chat draft.");
  await page.locator("#ms-chat").click();
  const picker = page.getByRole("dialog", { name: "Model for this chat" });
  await picker.waitFor();
  await shoot(page, "picker-1440");
  await picker.getByRole("button", { name: "Replay Recorded replies", exact: true }).click();
  await page.getByText("This chat", { exact: true }).waitFor();
  await waitForValue(page, "#ch-say", "Keep the first chat draft.");
  await page.locator("#ms-chat").click();
  await picker.getByRole("button", { name: "Project model settings" }).click();
  await saveReplay(page, "second.json");

  await page.locator("[data-chat-new]").click();
  await draft.fill(question);
  await draft.press("Enter");
  await page.getByText("Reply from second Replay.", { exact: true }).first().waitFor();
  const chats = page.locator('.ch-row[data-chat^="thread:"]');
  assert.equal(await chats.count(), 2);
  await chats.last().click();
  await waitForValue(page, "#ch-say", "Keep the first chat draft.");
  await page.getByText("This chat", { exact: true }).waitFor();

  await draft.fill(question);
  await draft.press("Enter");
  await page.locator('.ch-row.ch-on[data-standing="◐ working"]').waitFor();
  await page.locator("#ms-chat").click();
  await picker.getByRole("button", { name: /Project default/ }).click();
  await page.locator("#ms-chat").getByText("Project default", { exact: true }).waitFor();
  await page.locator(".ch-thread").getByText("Reply from second Replay.", { exact: true }).waitFor();

  const phone = await view(390);
  await phone.locator("#ms-home-page").click();
  await phone.getByRole("heading", { name: "Model", exact: true }).waitFor();
  await phone.getByRole("button", { name: "Cancel" }).click();
  await phone.locator('.hs-tray [data-dock="view:threads"]').click();
  await phone.locator('.ch-row[data-chat^="thread:"]').first().click();
  await phone.locator("#ms-chat").click();
  await phone.getByRole("dialog", { name: "Model for this chat" }).waitFor();
  await shoot(phone, "picker-390");
  assert.equal(await phone.evaluate(() => document.documentElement.scrollWidth), 390);
  assert.deepEqual(errors, []);
  console.log("Project settings, chat model and draft isolation, and phone picker passed.");
} finally {
  await browser.close();
  stop(child);
}
