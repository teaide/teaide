import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, readdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const build = resolve(process.argv[2] ?? "../../_build/default");
const www = join(build, "shell/www");
const project = mkdtempSync(join(tmpdir(), "teaide-collab-"));
const original = "let greet name =\n  \"hello \" ^ name\n";
mkdirSync(join(project, "src"));
writeFileSync(join(project, "src/greet.ml"), original);
mkdirSync(join(project, ".teaide/log"), { recursive: true });
const seeded = [
  ["goal.created", { goal: "g1", text: "Greet people" }],
  ["agent.spawned", { agent: "a1", goal: "g1", parent: null, task: "Write greet" }],
  ["decision.asked", { decision: "d1", agent: "a1", question: "Greet in English?", options: ["Yes", "No"] }],
];
writeFileSync(
  join(project, ".teaide/log/events.jsonl"),
  seeded.map(([kind, payload], at) => JSON.stringify({ seq: at + 1, ts: 1.5, session: "s_seed", kind, payload })).join("\n") + "\n",
);

const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${ok || !detail ? "" : " — " + detail}`);
};
const attempt = (name, promise, detail = async () => "") =>
  promise.then(
    () => check(name, true),
    async (error) => check(name, false, `${String(error).split("\n")[0]} ${await detail()}`),
  );

const launch = () => {
  const child = start(join(build, "core/bin/main.exe"), [project, "--shell", www], {
    stdio: ["ignore", "pipe", "inherit"],
    env: { ...process.env, TEAIDE_NAME: "Owen" },
  });
  const url = new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
  return { child, url };
};

process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async () => {
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  const page = await context.newPage();
  page.on("pageerror", (e) => errors.push(String(e)));
  return page;
};

const people = (page) => page.evaluate(() => [...(document.querySelector("#people")?.shadowRoot?.querySelectorAll(".person") ?? [])].map((tag) => tag.getAttribute("title")));
const editor = "#code .code-editor:not([hidden])";
const board = async (page) => {
  await chrome.drawn(page);
  await chrome.go(page, "Agents");
  await page.waitForSelector(".node.goal", { timeout: 10000 });
};
const onBoard = (page) =>
  page.waitForFunction((packed) => (packed ? !!document.querySelector(".wb-board x-canvas#canvas") && !document.querySelector(".wb-board").closest("[hidden]") : document.querySelector("#code").hidden), chrome.packed, { timeout: 3000 });
console.log(`workspace: ${chrome.mode}`);
const editorText = (page) => page.evaluate((editor) => document.querySelector(`${editor} .cm-content`)?.innerText ?? null, editor);
const openFile = async (page, query) => {
  await page.evaluate(() => document.activeElement?.blur());
  await page.keyboard.press(" ");
  await page.waitForSelector("#finder", { timeout: 3000 });
  await page.locator("#file-search input").fill(query);
  await page.waitForFunction((query) => (document.querySelector("#finder")?.innerText ?? "").includes(query), query, { timeout: 3000 });
  await page.locator("#file-search input").press("Enter");
  await page.waitForFunction((editor) => document.querySelector(`${editor} .cm-content`)?.innerText.includes("greet"), editor, { timeout: 5000 });
};

let core = launch();
const ownerUrl = await core.url;
const origin = new URL(ownerUrl).origin;
const a = await opened();
const foreign = [];
const origins = new Set([origin]);
a.on("request", (r) => !origins.has(new URL(r.url()).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await a.goto(chrome.address(ownerUrl));
await board(a);
await attempt("the owner shows up in presence", a.waitForFunction(() => document.querySelector("#people")?.shadowRoot?.querySelectorAll(".person").length === 1, null, { timeout: 5000 }));

await a.locator("#invite-action").click();
await a.mouse.move(400, 400);
await a.locator("#people .invite").click();
await a.locator(".invite-name input").fill("Ada");
await a.locator(".invite-create").click();
const link = await a
  .waitForFunction(() => document.querySelector(".invite-link")?.textContent.trim(), null, { timeout: 5000 })
  .then((handle) => handle.jsonValue());
check("the owner mints an invite link for a guest", link.startsWith(`${origin}/?token=`), link);
await a.locator(".invite-modal cds-modal-close-button").click();
await a.waitForSelector(".invite-modal", { state: "detached", timeout: 3000 });

const b = await opened();
await b.goto(chrome.address(link));
await board(b);
await attempt(
  "both people appear in presence, for both of them",
  Promise.all([a, b].map((page) => page.waitForFunction(() => document.querySelector("#people")?.shadowRoot?.querySelectorAll(".person").length === 2, null, { timeout: 5000 }))),
  async () => JSON.stringify([await people(a), await people(b)]),
);
const titles = await people(b);
check("presence carries names: B is Ada, A is Owen", titles.some((t) => t.startsWith("Ada (you)")) && titles.some((t) => t.startsWith("Owen")), JSON.stringify(titles));

await openFile(a, "greet");
await b.locator("#invite-action").click();
await b.mouse.move(400, 400);
await b.locator("#people .person:not([title*='(you)'])").click();
await attempt(
  "follow mode: B follows A into the same file",
  b.waitForFunction((editor) => !document.querySelector("#code").hidden && document.querySelector(`${editor} .cm-content`)?.innerText.includes("greet"), editor, { timeout: 5000 }),
);
await attempt("B's presence shows where A is", b.waitForFunction(() => [...document.querySelector("#people").shadowRoot.querySelectorAll(".person")].some((t) => t.getAttribute("title").includes("src/greet.ml")), null, { timeout: 3000 }));

await a.waitForFunction((editor) => document.querySelector(`${editor} .cm-content`)?.getAttribute("contenteditable") === "true", editor, { timeout: 3000 });
await a.waitForTimeout(300);
await a.locator(`${editor} .cm-content`).click();
await a.keyboard.press("Meta+ArrowUp");
await a.keyboard.type("(* from A *)\n");
const typedAt = Date.now();
const seenIn = await b
  .waitForFunction((editor) => document.querySelector(`${editor} .cm-content`)?.innerText.includes("(* from A *)"), editor, { timeout: 5000, polling: 10 })
  .then(() => Date.now() - typedAt, () => null);
check(`typing in A's editor shows up in B's within 500 ms (${seenIn} ms)`, seenIn !== null && seenIn < 500, `${seenIn}`);
await attempt(
  "A's cursor renders in B's editor with A's name",
  b.waitForFunction((editor) => [...document.querySelectorAll(`${editor} .cm-ySelectionCaret`)].some((caret) => caret.textContent.includes("Owen")), editor, { timeout: 3000 }),
);
check("the file on disk is untouched until saved", readFileSync(join(project, "src/greet.ml"), "utf8") === original);

await a.keyboard.press("Meta+z");
await a.waitForTimeout(200);
await b.locator(`${editor} .cm-content`).click();
check("undo is per person: A's undo removes only A's typing", !(await editorText(a)).includes("(* from A *)"), await editorText(a));
await a.keyboard.type("(* from A *)\n");
await b.waitForFunction((editor) => document.querySelector(`${editor} .cm-content`)?.innerText.includes("(* from A *)"), editor, { timeout: 3000 });

await a.locator(`${editor} .cm-line`, { hasText: "let greet name" }).dblclick({ position: { x: 40, y: 5 } });
await attempt("selecting text offers a Comment button", a.waitForSelector(`${editor} .collab-ask`, { timeout: 3000 }));
await a.locator(`${editor} .collab-ask`).click();
await a.locator(`${editor} .collab-compose textarea`).fill("Should this take a title?");
await a.locator(`${editor} .collab-send`).click();
await attempt(
  "a file comment by A is anchored in B's editor",
  b.waitForSelector(`${editor} .cm-teaide-comment`, { timeout: 3000 }),
);
await b.locator(`${editor} .cm-teaide-comment`).first().click();
await attempt(
  "B opens the anchored thread and reads A's comment",
  b.waitForFunction((editor) => document.querySelector(`${editor} .collab-thread`)?.innerText.includes("Should this take a title?"), editor, { timeout: 3000 }),
);

await b.locator("#invite-action").click();
await b.mouse.move(400, 400);
await b.locator("#people .unfollow").click();
await chrome.go(b, "Agents");
await chrome.go(a, "Agents");
await onBoard(a);

const box = await a.locator("x-canvas#canvas").boundingBox();
for (let step = 0; step < 6; step += 1) await a.mouse.move(box.x + 200 + step * 20, box.y + 300 + step * 10);
await attempt(
  "A's pointer renders on B's canvas",
  b.waitForFunction(() => document.querySelector("x-canvas#canvas")?.shadowRoot?.querySelector(".collab-pointer cds-tag")?.textContent.includes("Owen"), null, { timeout: 3000 }),
);

const goal = await a.locator(".node.goal").boundingBox();
await a.mouse.move(goal.x + goal.width / 2, goal.y + goal.height / 2);
await a.mouse.move(goal.x + goal.width / 2 + 5, goal.y + goal.height / 2);
const note = a.locator("x-canvas#canvas .collab-note");
await note.first().waitFor({ timeout: 3000 });
await note.first().click();
await a.locator(".collab-modal .collab-compose textarea").fill("Who owns this goal?");
await a.locator(".collab-modal .collab-send").click();
await attempt(
  "the comment shows in A's thread",
  a.waitForFunction(() => document.querySelector(".collab-modal .collab-thread")?.innerText.includes("Who owns this goal?"), null, { timeout: 3000 }),
);
await a.locator(".collab-modal cds-modal-close-button").click();
await attempt(
  "a comment added by A appears for B on the same canvas node",
  b.waitForFunction(() => [...(document.querySelector("x-canvas#canvas")?.shadowRoot?.querySelectorAll(".collab-note") ?? [])].some((n) => n.textContent.includes("Comments · 1")), null, { timeout: 3000 }),
);
await b.locator("x-canvas#canvas .collab-note").first().click();
await attempt(
  "B reads A's comment in the thread and can reply",
  b.waitForFunction(() => document.querySelector(".collab-modal .collab-thread")?.innerText.includes("Who owns this goal?"), null, { timeout: 3000 }),
);
await b.locator(".collab-modal .collab-reply input").fill("I do.");
await b.locator(".collab-modal .collab-reply input").press("Enter");
await b.locator(".collab-modal .collab-resolve").click();
await attempt(
  "B's reply and resolve are logged events that A sees",
  a.waitForFunction(() => document.querySelector("x-canvas#canvas")?.shadowRoot?.querySelectorAll(".collab-note").length === 0, null, { timeout: 3000 }),
);
await b.locator(".collab-modal cds-modal-close-button").click();

await a.click("#queue-action");
await b.click("#queue-action");
await attempt(
  "the decision queue shows who else is looking at the item",
  a.waitForFunction(() => document.querySelector("#queue x-watchers")?.shadowRoot?.querySelector(".watcher")?.textContent.includes("Ada · looking"), null, { timeout: 3000 }),
);
await a.locator("#queue cds-button", { hasText: "Yes" }).click();
await attempt(
  "the first answer wins and B sees the item settled",
  b.waitForFunction(() => !(document.querySelector("#queue")?.innerText ?? "").includes("Greet in English?"), null, { timeout: 3000 }),
);
await b.locator("#queue cds-button", { hasText: "No" }).count().then((count) => check("B has no answer left to give", count === 0));
await a.keyboard.press("Escape");
await b.keyboard.press("Escape");

await b.reload();
await board(b);
await openFile(b, "greet");
await attempt(
  "a reconnect replays the doc: B reloads and sees A's unsaved edit",
  b.waitForFunction((editor) => document.querySelector(`${editor} .cm-content`)?.innerText.includes("(* from A *)"), editor, { timeout: 5000 }),
);
await b.keyboard.press("Escape");

stop(core.child);
await a.waitForSelector('#connection[aria-label="нет связи с ядром"], #connection[aria-label*="lost" i]', { timeout: 5000 }).catch(() => {});
core = launch();
const restarted = await core.url;
origins.add(new URL(restarted).origin);
await a.goto(chrome.address(restarted));
await board(a);
await openFile(a, "greet");
await attempt(
  "after a core restart the doc replays from .teaide/collab",
  a.waitForFunction((editor) => document.querySelector(`${editor} .cm-content`)?.innerText.includes("(* from A *)"), editor, { timeout: 5000 }),
);
check("the update log lives under .teaide/collab", readdirSync(join(project, ".teaide/collab")).some((name) => name.endsWith(".ylog")));
const logged = readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line).kind);
check("people and comments are events in the project log", ["person.invited", "comment.added", "thread.resolved"].every((kind) => logged.includes(kind)), JSON.stringify(logged));

const refused = await a.evaluate(async (port) => {
  const socket = new WebSocket(`ws://127.0.0.1:${port}/collab/session?token=wrong`);
  return await new Promise((r) => {
    socket.onopen = () => r("open");
    socket.onerror = () => r("refused");
  });
}, new URL(restarted).port);
check("a collab socket with a wrong token is refused", refused === "refused", refused);
check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors));

stop(core.child);
await browser.close();
const failed = results.filter((r) => !r.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
