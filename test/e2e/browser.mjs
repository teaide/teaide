// The shared browser and point and explain (boards I and I phone). A chat asks to check the dev server's admin: the
// agent asks for the browser ("Allow for this goal"), opens a tiny local page and the chat shows the live panel. The
// person opens the browser, turns Point on, picks Publish, writes a note and sends it: the chat shows the pin's card
// with its crop and selector, the agent's recorded prompt carries the selector, the HTML, the styles and the crop as an
// image part, and the pin stays on the page and in the Pins list until it is resolved. Asya, invited to the chat,
// points at the page and her pointer shows on Gleb's page in her colour. Then the chat becomes a room with Codex (the fake
// Codex app server, a native runtime whose process lives across turns) in Gleb's lane: on its second turn it asks for the
// browser and opens a local docs page after Gleb allows it on the card; its lane.run of curl against a local "registry"
// is blocked by the sandbox, raises the network card, and after Allow once reaches it; it starts a dev server that keeps
// running after the call, opens the URL the server printed, and Stop in the chat ends it. Replay and fakes only, a
// scratch home, a scratch clone, and every server on this machine.
// Usage: node browser.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { createServer } from "node:http";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";
import { writeCodex } from "./fake-models.mjs";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-browser-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const fakes = join(scratch, "bin");
mkdirSync(fakes);
const tailnet = "https://teaide-e2e.invalid";
const env = {
  ...process.env,
  TEAIDE_ORIGIN: tailnet,
  PATH: fakes + ":" + process.env.PATH,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  TEAIDE_TEAM_STORE: "file",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
setTimeout(() => {
  console.log("FAIL  the run took more than five minutes");
  process.exit(1);
}, 300000).unref();

const fixture = `<!doctype html><html><head><title>New post</title><style>
body{margin:0;font:16px "IBM Plex Sans",system-ui,sans-serif;color:#161616;background:#f4f4f4}
form{position:absolute;left:56px;top:40px;width:848px;height:376px}
::placeholder{color:#6f6f6f}
header{position:absolute;left:0;top:0;width:848px;height:44px}
h1{position:absolute;left:0;top:0;margin:0;font-size:28px;line-height:44px;font-weight:600}
button{position:absolute;top:0;height:44px;font:inherit;border:0}
.save-draft{left:616px;width:120px;border:1px solid #8d8d8d;background:none}
.publish{left:752px;width:96px;background:#0f62fe;color:#fff}
label{position:absolute;left:0;font-size:12px;line-height:16px;color:#525252}
#title{position:absolute;left:0;top:92px;width:848px;height:40px;box-sizing:border-box;border:0;border-bottom:1px solid #8d8d8d;padding:0 12px;font:inherit}
#body{position:absolute;left:0;top:176px;width:848px;height:200px;box-sizing:border-box;border:0;border-bottom:1px solid #8d8d8d;padding:12px;font:inherit}
</style></head><body><form class="post-editor" aria-label="New post"><header class="editor-bar"><h1>New post</h1>
<button type="button" class="save-draft">Save draft</button><button type="button" class="publish">Publish</button></header>
<label style="top:72px" for="title">Title</label><input id="title" placeholder="Untitled" maxlength="120">
<label style="top:156px" for="body">Body</label><textarea id="body" placeholder="Write the post…"></textarea>
<p style="position:absolute;left:0;top:396px;margin:0;font-size:14px;line-height:20px;color:#525252">Publish makes the post public at /blog.</p></form>
<p style="position:absolute;left:56px;top:1800px;margin:0">The end.</p>
<script>document.getElementById("title").addEventListener("input", (event) => fetch("/typed?" + encodeURIComponent(event.target.value)));console.warn('Each child in a list should have a unique "key" prop. (PostList)')</script></body></html>`;
let typed = "";
const server = createServer((request, response) => {
  if (request.url.startsWith("/typed?")) typed = decodeURIComponent(request.url.slice(7));
  response.writeHead(200, { "content-type": "text/html; charset=utf-8" });
  response.end(fixture);
});
await new Promise((done) => server.listen(0, "127.0.0.1", done));
const origin = `127.0.0.1:${server.address().port}`;
const admin = `http://${origin}/admin/posts/new`;
const listening = async (handler) => {
  const made = createServer(handler);
  await new Promise((done) => made.listen(0, done));
  return made;
};
const docs = await listening((request, response) => {
  response.writeHead(200, { "content-type": "text/html; charset=utf-8" });
  response.end("<!doctype html><title>sqlgg docs</title><h1>sqlgg</h1><p>SQL query parser and binding generator.</p>");
});
const docsUrl = `http://localhost:${docs.address().port}/docs/`;
let fetched = 0;
const registry = await listening((request, response) => {
  fetched += 1;
  response.writeHead(200, { "content-type": "application/json" });
  response.end(JSON.stringify({ name: "fixture-pkg", version: "1.0.0", from: request.url }));
});
const registryUrl = `http://localhost:${registry.address().port}/fixture-pkg`;
const spare = await listening(() => {});
const servePort = spare.address().port;
await new Promise((done) => spare.close(done));
const serveUrl = `http://localhost:${servePort}/`;
const serveScript = join(scratch, "serve.cjs");
writeFileSync(serveScript, `require("node:http").createServer((q, r) => r.end("<!doctype html><title>Dev docs</title><h1>Dev docs</h1>")).listen(${servePort}, () => console.log("  Local:   http://localhost:${servePort}/"));\n`);
const codexScenario = join(scratch, "codex.json");
const codexWords = { joined: "Here, in Gleb’s lane.", docs: "The docs are open in the shared browser.", fetched: "Fetched the fixture package.", served: "The dev server runs; its page is open." };
writeFileSync(codexScenario, JSON.stringify({
  asks: [
    { words: "start the dev docs", calls: [{ mcp: ["terminal__start_process", { name: "dev docs", command: `node ${serveScript}` }] }, { mcp: ["capabilities__request", { capability: "browser", why: `localhost:${servePort}` }] }, { mcp: ["browsertools__open", { url: serveUrl }] }], say: codexWords.served },
    { words: "fetch the fixture package", calls: [{ mcp: ["lane__run", { command: `curl -sSi ${registryUrl}` }] }], say: codexWords.fetched },
    { words: "open the docs", calls: [{ mcp: ["capabilities__request", { capability: "browser", why: `localhost:${docs.address().port}` }] }, { mcp: ["browsertools__open", { url: docsUrl }] }], say: codexWords.docs },
    { words: "join us here", calls: [], say: codexWords.joined },
  ],
  plans: [],
}));
writeCodex(fakes, codexScenario);

const program = (said, lines, imports) => [
  said, "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", ...imports.map((name) => "import " + name), "", "",
  "main : Task String String", "main =", ...lines, "```",
].join("\n");
const goal = "Check that I can publish a post from the admin on the dev server.";
const opened = "The admin's New post page is open. Point at anything on it and tell me what should change.";
const note = "This shouldn't be clickable while the title is empty.";
const answer = "Pin 1 is button.publish. It has no disabled attribute, so an empty title still posts.";
const generalAsk = "Show me the docs from here.";
const replay = join(scratch, "replay.json");
const turns = (...replies) => replies.map((reply) => ({ reply }));
writeFileSync(replay, JSON.stringify({
  filings: [goal, note].map((words) => ({ words, turns: turns(["```json", JSON.stringify({ chat: "new" }), "```"].join("\n")) })),
  questions: [
    { question: goal, turns: turns(program("I'll ask for the browser.", [`    Capabilities.request { capability = Capabilities.Browser, why = "${origin}" }`, '        |> mapErr (\\_ -> "not allowed")'], ["Capabilities"]), program("I'll open the admin in the browser.", [`    BrowserTools.open { url = "${admin}" }`, '        |> mapErr (\\_ -> "the page did not open")'], ["BrowserTools"]), opened) },
    { question: generalAsk, turns: turns(program("I'll ask for the browser.", [`    Capabilities.request { capability = Capabilities.Browser, why = "localhost:${docs.address().port}" }`, '        |> mapErr (\\_ -> "not allowed")'], ["Capabilities"]), program("I'll open the docs.", [`    BrowserTools.open { url = "${docsUrl}" }`, '        |> mapErr (\\_ -> "the page did not open")'], ["BrowserTools"]), codexWords.docs) },
    { question: "clickable while the title is empty", turns: turns(answer, answer, answer, answer) },
  ],
}));
const repo = join(scratch, "blog");
mkdirSync(join(repo, ".teaide"), { recursive: true, mode: 0o700 });
const git = (...args) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8" });
git("init", "-q", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(repo, "README.md"), "blog\n");
git("add", "README.md");
git("commit", "-q", "-m", "Fixture");
writeFileSync(join(repo, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay, profiles: [["replay_model", { script: replay }], ["codex_model", { model: "gpt-6-luna", effort: "medium" }]] }));
mkdirSync(join(home, "launcher", ".teaide"), { recursive: true, mode: 0o700 });
writeFileSync(join(home, "launcher", ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));

let browser;
let watched;
let failed = 0;
const errors = [];
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${ok || !detail ? "" : " — " + String(detail).slice(0, 600)}`);
};
const shoot = async (page, name) => {
  if (!shots) return;
  mkdirSync(shots, { recursive: true });
  await page.waitForTimeout(300);
  await page.screenshot({ path: join(shots, `${name}.png`) });
};
try {
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const open = async (who, size) => {
    const context = await browser.newContext({ viewport: size ?? { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce", ...(size ? { isMobile: true, hasTouch: true } : {}) });
    const page = await context.newPage();
    page.on("pageerror", (error) => errors.push(`${who}: ${error}`));
    return page;
  };
  const settled = (on, fn, arg, timeout = 30000) => on.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  const inThread = (on, words, timeout = 30000) => settled(on, (words) => (document.querySelector(".ch-thread")?.textContent ?? "").includes(words), words, timeout);
  const gleb = await open("gleb");
  watched = gleb;
  await gleb.goto(url.href);
  await gleb.locator('.hs-dock [data-dock="view:threads"]').click();
  await gleb.waitForTimeout(2500);
  check("no Chrome starts for a window where nobody opened a page", !existsSync(join(scratch, "config", "projects")) || !readdirSync(join(scratch, "config", "projects")).some((project) => existsSync(join(scratch, "config", "projects", project, "browser", "profile"))));
  await gleb.getByRole("button", { name: "New chat in blog", exact: true }).click();
  await gleb.locator("#ch-say").fill(goal);
  await gleb.locator("#ch-say").press("Enter");

  const consent = gleb.locator('.ch-decision[data-capability="browser"]');
  await consent.waitFor({ timeout: 60000 });
  const asked = await consent.innerText();
  check("the agent asks for the browser for this goal, naming the dev server", asked.includes(`wants the browser for this goal, signed in as you on ${origin}`), asked);
  check("the card offers Allow for this goal and Deny", (await consent.getByRole("button").allInnerTexts()).join("|") === "Allow for this goal|Deny", (await consent.getByRole("button").allInnerTexts()).join("|"));
  await shoot(gleb, "consent-1440");
  await consent.getByRole("button", { name: "Allow for this goal" }).click();
  check("the agent opens the page and answers", await inThread(gleb, opened, 60000), await gleb.locator(".ch-thread").innerText().catch(() => ""));
  const live = gleb.locator(".br-live");
  check("the chat shows the browser live with the page's address", await settled(gleb, (origin) => (document.querySelector(".br-live .br-live-url")?.textContent ?? "").includes(origin), origin), await live.innerText().catch(() => ""));
  check("the live panel shows a frame of the page", await settled(gleb, () => !!document.querySelector('.br-live img.br-shot[src^="data:image/"]')));
  await shoot(gleb, "live-1440");

  await live.getByRole("button", { name: "Open", exact: true }).click();
  const app = gleb.locator(".br-app");
  await app.waitFor({ timeout: 20000 });
  check("the browser app draws the page", await settled(gleb, () => !!document.querySelector('.br-app .br-page img.br-shot[src^="data:image/"]')));
  const laid = (page) =>
    page.evaluate(() => {
      const shown = document.querySelector(".br-app .br-page");
      const stage = document.querySelector("#br-stage");
      const [width, height] = shown.style.aspectRatio.split("/").map(Number);
      return { width, height, drawn: [shown.clientWidth, shown.clientHeight], free: stage ? [stage.clientWidth - 32, stage.clientHeight - 48] : null };
    });
  const fits = (page) =>
    settled(page, () => {
      const shown = document.querySelector(".br-app .br-page");
      const stage = document.querySelector("#br-stage");
      const [width, height] = shown.style.aspectRatio.split("/").map(Number);
      const free = [stage.clientWidth - 32, stage.clientHeight - 48];
      const shot = shown.querySelector("img.br-shot");
      return Math.abs(width - free[0]) <= 1 && Math.abs(height - free[1]) <= 1 && Math.abs(shown.clientWidth - free[0]) <= 1 && shot?.naturalWidth === width && shot?.naturalHeight === height;
    }, undefined, 15000);
  check("the page is laid out for Gleb's window and fills it at 1:1", await fits(gleb), JSON.stringify(await laid(gleb)));
  await shoot(gleb, "fit-1440");
  await gleb.setViewportSize({ width: 1180, height: 760 });
  check("a smaller window lays it out again", await fits(gleb), JSON.stringify(await laid(gleb)));
  await shoot(gleb, "fit-1180");
  await gleb.setViewportSize({ width: 1440, height: 900 });
  check("and back", await fits(gleb), JSON.stringify(await laid(gleb)));
  const size = await laid(gleb);
  await gleb.keyboard.press("Meta+Shift+C");
  check("⌘⇧C turns Point on with its hint", await settled(gleb, () => document.querySelector(".br-point")?.getAttribute("aria-pressed") === "true" && !!document.querySelector(".br-hint")));
  const glass = gleb.locator(".br-glass");
  const box = await glass.boundingBox();
  const at = (x, y) => ({ x: box.x + (x / size.width) * box.width, y: box.y + (y / size.height) * box.height });
  const publish = at(56 + 752 + 48, 40 + 22);
  await gleb.mouse.move(publish.x - 20, publish.y);
  await gleb.mouse.move(publish.x, publish.y, { steps: 4 });
  check("hovering Publish outlines it with its role and size", await settled(gleb, () => /button "Publish" · 96 × 44/.test(document.querySelector('.br-tag[data-ov="tag"]')?.textContent ?? "")), await gleb.locator(".br-tag").allInnerTexts().catch(() => []));
  await shoot(gleb, "pick-1440");
  await gleb.mouse.down();
  await gleb.mouse.up();
  const composer = gleb.locator('.br-composer[role="dialog"]');
  await composer.waitFor({ timeout: 20000 });
  check("the composer asks what should change, with the pin's number", (await composer.getAttribute("aria-label")) === "Pin 1: what should change here?");
  const chips = await composer.locator(".br-chip-label").allInnerTexts();
  check("its chips are the selector, HTML, styles and crop", chips[0] === "button.publish" && chips.includes("HTML") && chips.includes("Styles") && chips.includes("Crop"), chips.join("|"));
  await composer.locator("textarea").fill(note);
  await shoot(gleb, "picked-1440");
  await composer.locator("textarea").press("Enter");

  check("Send goes to the chat, where the pin's card shows", await settled(gleb, () => !!document.querySelector('.ch-thread .br-said[data-pin="1"]'), undefined, 30000));
  const card = gleb.locator('.ch-thread .br-said[data-pin="1"]');
  check("the card carries the selector and the words", /button\.publish/.test(await card.innerText()) && (await card.innerText()).includes(note), await card.innerText().catch(() => ""));
  check("the card shows the crop", await settled(gleb, () => !!document.querySelector('.br-said[data-pin="1"] .br-crop x-chat-image img')));
  check("the agent answers the pin", await inThread(gleb, answer, 60000));
  check("the pin stays: the line under the answer offers Show it and Resolve", await settled(gleb, () => /Pin 1 stays on the page until it’s resolved\./.test(document.querySelector('.br-pinline[data-pin-line="1"]')?.textContent ?? "")));
  await shoot(gleb, "sent-1440");

  const received = readFileSync(join(repo, ".teaide", "replay", "received.jsonl"), "utf8").trim().split("\n").map((line) => JSON.parse(line));
  const pinned = received.find((turn) => JSON.stringify(turn).includes(note));
  const prompt = JSON.stringify(pinned ?? {});
  check("the agent's prompt carries the selector", prompt.includes("button.publish"), prompt.slice(0, 400));
  check("and the element's HTML", /<button[^>]*publish/.test(prompt) || prompt.includes("\\u003cbutton"), prompt.slice(0, 400));
  check("and its styles", /background-color/.test(prompt), prompt.slice(0, 400));
  check("and the crop as an image part", (pinned?.images ?? []).some((image) => String(image.media).startsWith("image/")), JSON.stringify(pinned?.images ?? []).slice(0, 200));

  await gleb.locator(`.br-pinline[data-pin-line="1"] .br-link`, { hasText: "Show it" }).click();
  await app.waitFor({ timeout: 20000 });
  check("the pin's mark stays on the page", await settled(gleb, () => document.querySelector('.br-page [data-ov="mark"]')?.textContent === "1"));
  check("and in the Pins list", /Pins · 1 open/.test(await gleb.locator(".br-pins").innerText().catch(() => "")));
  await shoot(gleb, "sent-app-1440");
  const markTop = () => gleb.evaluate(() => document.querySelector('.br-page [data-ov="mark"]')?.getBoundingClientRect().top ?? null);
  await fits(gleb);
  const before = await markTop();
  await gleb.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await gleb.mouse.wheel(0, 30);
  check("the mark moves with its element when the page scrolls", await settled(gleb, (before) => Math.abs((document.querySelector('.br-page [data-ov="mark"]')?.getBoundingClientRect().top ?? before) - (before - 30)) <= 2, before), `${before} → ${await markTop()}`);
  await gleb.mouse.wheel(0, -30);
  await settled(gleb, (before) => Math.abs((document.querySelector('.br-page [data-ov="mark"]')?.getBoundingClientRect().top ?? 0) - before) <= 2, before);
  const burst = gleb.evaluate(() => new Promise((done) => {
    const seen = new Set();
    const ends = performance.now() + 1500;
    const look = () => {
      seen.add(document.querySelector(".br-shot")?.src.length);
      if (performance.now() < ends) requestAnimationFrame(look);
      else done({ frames: seen.size, top: document.querySelector('.br-page [data-ov="mark"]')?.getBoundingClientRect().top ?? null });
    };
    look();
  }));
  const rolledOut = gleb.evaluate(() => new Promise((done) => {
    let left = 600;
    const roll = (event) => {
      left -= event.deltaY;
      if (left > 0) return;
      document.removeEventListener("wheel", roll, true);
      done();
    };
    document.addEventListener("wheel", roll, { capture: true, passive: true });
  }));
  const hand = Promise.all(Array.from({ length: 150 }, () => gleb.mouse.wheel(0, 4)));
  const rolled = await burst;
  check("a trackpad's 150 scrolls draw as they go", rolled.frames >= 5, JSON.stringify(rolled));
  await hand;
  await rolledOut;
  check("and end exactly where the hand left them, at once", await settled(gleb, (before) => Math.abs((document.querySelector('.br-page [data-ov="mark"]')?.getBoundingClientRect().top ?? 0) - (before - 600)) <= 1, before, 1000), `${before} → ${await markTop()}`);
  await gleb.mouse.wheel(0, -600);
  await settled(gleb, (before) => Math.abs((document.querySelector('.br-page [data-ov="mark"]')?.getBoundingClientRect().top ?? 0) - before) <= 2, before);
  const title = at(56 + 200, 40 + 112);
  const reads = async (words) => {
    for (let tries = 0; tries < 50 && typed !== words; tries++) await gleb.waitForTimeout(100);
    return typed === words;
  };
  await gleb.mouse.click(title.x, title.y);
  await gleb.keyboard.type("hello ", { delay: 30 });
  await gleb.keyboard.press("Shift+W");
  await gleb.keyboard.type("orldd", { delay: 30 });
  await gleb.keyboard.press("Backspace");
  check("a click on the page's field takes the keyboard, and Shift types no word of its own", await reads("hello World"), typed);
  await gleb.evaluate((words) => {
    for (const key of words) document.activeElement.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }));
  }, " Žluťoučký Привет");
  check("letters of any layout reach it, in order", await reads("hello World Žluťoučký Привет"), typed);
  await shoot(gleb, "typed-1440");
  await gleb.evaluate(() => {
    window.clips = [];
    Object.defineProperty(navigator, "clipboard", { configurable: true, value: { write: async ([item]) => window.clips.push(await (await item.getType("text/plain")).text()) } });
  });
  const clipped = (words) => settled(gleb, (words) => window.clips.at(-1) === words, words, 5000);
  const clips = () => gleb.evaluate(() => JSON.stringify(window.clips));
  const paste = (words) => gleb.evaluate((words) => {
    const clipboardData = new DataTransfer();
    clipboardData.setData("text/plain", words);
    document.body.dispatchEvent(new ClipboardEvent("paste", { clipboardData, bubbles: true, cancelable: true }));
  }, words);
  await gleb.keyboard.press("ControlOrMeta+a");
  await gleb.keyboard.press("ControlOrMeta+c");
  check("select all and copy put the field's words on this computer's clipboard", await clipped("hello World Žluťoučký Привет"), await clips());
  await gleb.keyboard.press("ControlOrMeta+x");
  check("cut empties the field", await reads(""), typed);
  await paste("Вставка: pasted");
  check("paste types this computer's clipboard into the field", await reads("Вставка: pasted"), typed);
  await gleb.keyboard.press("ControlOrMeta+z");
  check("undo takes back the last run of edits, the cut and the paste", await reads("hello World Žluťoučký Привет"), typed);
  await gleb.keyboard.press("ControlOrMeta+Shift+z");
  check("redo does them again", await reads("Вставка: pasted"), typed);
  await gleb.locator(".br-hand").click();
  check("Hand back gives the page to the agent", await settled(gleb, () => !document.querySelector(".br-hand")));

  const invited = await (async () => {
    await gleb.locator(".br-pins .br-link", { hasText: "Open the chat" }).click();
    await gleb.locator(".hs-appbar [data-share]").click();
    await gleb.locator(".hs-sheet-blocks .hs-entry-input").fill("Asya");
    await gleb.locator('.hs-sheet-blocks [data-press="Create link"]').click();
    const consentSheet = gleb.locator(".hs-sheet[role=dialog]:not(.hs-sheet-blocks)");
    for (let tries = 0; tries < 100; tries++) {
      if (await gleb.locator(".hs-link-text").count()) return (await gleb.locator(".hs-link-text").inputValue()).replace(tailnet, url.origin);
      if (await consentSheet.count()) await consentSheet.locator(".hs-sheet-actions button").last().click();
      await gleb.waitForTimeout(200);
    }
    return "";
  })();
  check("Gleb invites Asya to the chat", invited !== "");
  await gleb.locator(".hs-sheet-blocks .hs-sheet-close").first().click().catch(() => gleb.keyboard.press("Escape"));
  const asya = await open("asya");
  await asya.goto(`${invited}&workspace=home`);
  await asya.locator("#guest-join").click({ timeout: 60000 });
  await asya.locator('.br-said[data-pin="1"]').waitFor({ timeout: 30000 });
  await asya.locator('.br-said[data-pin="1"] .br-card').click();
  await asya.locator(".br-app .br-glass").waitFor({ timeout: 20000 });
  check("Asya sees the same page scaled into her window", await asya.evaluate(() => document.querySelector(".br-app .br-page").style.aspectRatio) === `${size.width} / ${size.height}`, JSON.stringify(await laid(asya)));
  const theirs = await asya.locator(".br-glass").boundingBox();
  await asya.mouse.move(theirs.x + theirs.width * 0.7, theirs.y + theirs.height * 0.1, { steps: 4 });
  await asya.mouse.move(theirs.x + theirs.width * 0.72, theirs.y + theirs.height * 0.11, { steps: 2 });
  await gleb.locator(".br-pinline .br-link", { hasText: "Show it" }).first().click().catch(() => {});
  check(
    "Asya's pointer shows on Gleb's page in her colour, with her name",
    await settled(gleb, () => {
      const name = document.querySelector('.br-pointer-name[data-ov="name"]');
      return !!name && name.textContent === "Asya" && getComputedStyle(name).backgroundColor !== getComputedStyle(document.querySelector(".br-mark")).backgroundColor;
    }, undefined, 20000),
    await gleb.locator(".br-page").innerHTML().catch(() => "").then((html) => html.slice(0, 400)),
  );
  await shoot(gleb, "two-1440");

  await gleb.locator('.br-pin[data-pin="1"] .br-resolve').click();
  check("Resolve takes the pin off the page and out of the list", await settled(gleb, () => !document.querySelector('.br-page [data-ov="mark"]') && !document.querySelector(".br-pins")));

  const heard = () => {
    try {
      return readFileSync(codexScenario + ".heard.jsonl", "utf8").trim().split("\n").map((line) => JSON.parse(line)).filter((entry) => entry.ask);
    } catch {
      return [];
    }
  };
  const turn = (words) => heard().find((entry) => entry.ask === words);
  const say = async (words) => {
    await gleb.locator("#ch-say").fill(words);
    await gleb.locator("#ch-say").press("Enter");
  };
  const answerSheet = async (wanted, button) => {
    for (let tries = 0; tries < 300; tries++) {
      const said = await gleb.evaluate(({ wanted, button }) => {
        const asks = [...document.querySelectorAll(".hs-held-text, .hs-sheet[role=dialog]:not(.hs-sheet-blocks)")].filter((shown) => shown.textContent.includes(wanted));
        for (const ask of asks) {
          const holder = ask.matches(".hs-sheet") ? ask : ask.parentElement;
          const press = [...holder.querySelectorAll("button")].find((pressed) => pressed.textContent.trim() === button);
          if (press) {
            const text = holder.innerText;
            press.click();
            return text;
          }
        }
        return null;
      }, { wanted, button });
      if (said !== null) return said;
      await gleb.waitForTimeout(200);
    }
    return "";
  };
  const allowBrowser = async () => {
    const card = gleb.locator('.ch-decision[data-capability="browser"]');
    await card.waitFor({ timeout: 60000 });
    const asked = await card.innerText();
    await card.getByRole("button", { name: "Allow for this goal" }).click();
    return asked;
  };
  await gleb.getByRole("button", { name: "Back to chat" }).first().click();
  await say("@Codex join us here");
  check("calling Codex makes the chat a room with Codex in Gleb's lane", await inThread(gleb, codexWords.joined, 60000), await gleb.locator(".ch-thread").innerText().catch(() => ""));
  check("a lane agent's MCP lists the browser and capabilities tools", ["browsertools__open", "capabilities__request", "terminal__start_process"].every((name) => (turn("join us here")?.names ?? []).includes(name)), JSON.stringify(turn("join us here")?.names ?? []));

  await say("@Codex open the docs");
  const docsCard = await allowBrowser();
  check("on its second turn the lane agent's browser request raises the card in the room", docsCard.includes(`Codex wants the browser for this goal, signed in as you on localhost:${docs.address().port}`), docsCard);
  check("after Allow the lane agent opens the page and answers", await inThread(gleb, codexWords.docs, 60000), JSON.stringify(turn("open the docs")?.results ?? []).slice(0, 600));
  const docsResults = turn("open the docs")?.results ?? [];
  check("no call was refused as 'no turn of this lane is running'", docsResults.length === 2 && !JSON.stringify(docsResults).includes("no turn of this lane") && docsResults.every((result) => result.isError === false), JSON.stringify(docsResults).slice(0, 600));
  check("the shared browser shows the docs page", await settled(gleb, (url) => [...document.querySelectorAll(".br-live .br-live-url")].some((shown) => shown.textContent.includes(url.replace("http://", "").replace(/\/$/, ""))), docsUrl), await gleb.locator(".br-live").innerText().catch(() => ""));
  await shoot(gleb, "room-docs-1440");

  await say("@Codex fetch the fixture package");
  check("the lane run's consent card comes first", (await answerSheet("curl", "Allow once")) !== "");
  const network = await answerSheet("wants to reach", "Allow once");
  check("the blocked run raises the network card naming the host and the command", network.includes("Codex wants to reach localhost to run curl -sS"), network);
  check("its card offers Always for this host here", network.includes("Always for this host here"), network);
  check("after Allow the run reaches the fixture registry", await inThread(gleb, codexWords.fetched, 60000) && JSON.stringify(turn("fetch the fixture package")?.results ?? []).includes("fixture-pkg"), `the registry was asked ${fetched} times; ` + JSON.stringify(turn("fetch the fixture package")?.results ?? []).slice(0, 800));

  await say("@Codex start the dev docs");
  await settled(gleb, () => [...document.querySelectorAll(".hs-held-text")].some((shown) => shown.textContent.includes("wants to start")), undefined, 60000);
  await shoot(gleb, "room-start-1440");
  const startCard = await answerSheet("wants to start", "Allow once");
  check("starting a dev server asks on a card first, naming the agent, the network and that it goes on running", startCard.includes("Codex wants to start a program that can reach the network and keeps running until someone stops it"), startCard);
  const serveCard = await allowBrowser();
  check("then the browser card names the server's own origin", serveCard.includes(`localhost:${servePort}`), serveCard);
  check("the agent answers once the server's page is open", await inThread(gleb, codexWords.served, 60000), JSON.stringify(turn("start the dev docs")?.results ?? []).slice(0, 800));
  const started = turn("start the dev docs")?.results?.[0]?.structuredContent ?? {};
  check("start_process answers the URL the server printed", started.url === serveUrl && started.state === "running", JSON.stringify(started));
  check("the server keeps running after the call returned", await fetch(serveUrl).then((answer) => answer.ok, () => false));
  check("the shared browser shows the dev server's page", await settled(gleb, (port) => [...document.querySelectorAll(".br-live .br-live-url")].some((shown) => shown.textContent.includes(`localhost:${port}`)), servePort), await gleb.locator(".br-live").innerText().catch(() => ""));
  const running = gleb.locator(".ch-thread [data-filed]", { hasText: "keeps running in this lane" });
  check("the chat shows the process with Stop", await running.count().then((count) => count > 0) && (await running.last().innerText()).includes(serveUrl), await gleb.locator(".ch-thread").innerText().catch(() => ""));
  await shoot(gleb, "room-serving-1440");
  await running.last().getByRole("button", { name: "Stop" }).click();
  check("Stop in the chat ends it", await (async () => {
    for (let tries = 0; tries < 50; tries++) {
      if (!(await fetch(serveUrl).then(() => true, () => false))) return true;
      await gleb.waitForTimeout(200);
    }
    return false;
  })());
  check("and the line says it stopped", await inThread(gleb, `node ${serveScript} stopped.`));

  if (shots) {
    const phone = await open("phone", { width: 390, height: 844 });
    await phone.goto(url.href);
    await phone.locator('.hs-tray [data-dock="view:threads"]').click();
    await phone.locator(".ch-row[data-chat]").first().click();
    await phone.locator(".br-live").waitFor({ timeout: 20000 });
    await shoot(phone, "live-390");
    await phone.locator(".br-live").getByRole("button", { name: "Open", exact: true }).click();
    await phone.locator(".br-app").waitFor({ timeout: 20000 });
    await shoot(phone, "app-390");
    await phone.locator(".br-touch").click();
    await shoot(phone, "pick-390");
    const page = await phone.locator(".br-glass").boundingBox();
    await phone.touchscreen.tap(page.x + page.width * (856 / size.width), page.y + page.height * (62 / size.height));
    await phone.locator('.br-composer[data-sheet="1"]').waitFor({ timeout: 20000 }).catch(() => {});
    await shoot(phone, "picked-390");
  }
  const shows = (where, address) => settled(gleb, ({ where, address }) => (document.querySelector(where)?.textContent ?? document.querySelector(where)?.value ?? "").includes(address), { where, address });
  const docsHost = `localhost:${docs.address().port}`;
  await gleb.getByRole("button", { name: "New chat in General", exact: true }).click();
  await say(generalAsk);
  await allowBrowser();
  check("an agent in a General chat opens a page", await inThread(gleb, codexWords.docs, 60000));
  check("that chat's live panel shows General's browser, not this window's project's", await shows(".br-live .br-live-url", docsHost), await gleb.locator(".br-live").innerText().catch(() => ""));
  await gleb.locator(".br-live").getByRole("button", { name: "Open", exact: true }).click();
  check("the browser app draws General's page, fitted to the window", await settled(gleb, (address) => {
    const shown = document.querySelector(".br-app .br-page");
    const shot = shown?.querySelector("img.br-shot");
    return !!shot && shot.naturalWidth === shown.clientWidth && document.querySelector(".hs-appbar")?.textContent.includes(address);
  }, docsHost), await gleb.locator(".hs-appbar").innerText().catch(() => ""));
  await shoot(gleb, "general-1440");
  await gleb.getByRole("button", { name: "Back to chat" }).first().click();
  await gleb.locator(".ch-row[data-chat]", { hasText: goal.slice(0, 20) }).first().click();
  check("back in the project's chat the panel shows the project's browser again", await settled(gleb, (address) => [...document.querySelectorAll(".br-live .br-live-url")].some((shown) => shown.textContent !== "" && !shown.textContent.includes(address)), docsHost), await gleb.locator(".br-live").innerText().catch(() => ""));
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
  if (watched) console.log("screen: " + (await watched.locator("body").innerText().catch(() => "")).slice(0, 2500));
  console.log("errors: " + errors.join(" | "));
} finally {
  if (browser) await browser.close();
  server.close();
  docs.close();
  registry.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "browser: all passed" : `browser: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
