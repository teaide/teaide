// Composer dictation, in its order: with nothing on the machine the browser recogniser hears, and without one the
// microphone says why; a stub whisper.cpp on the machine wins over the browser and gets the take streamed in chunks;
// a cloud endpoint set in the config wins over both. The composer says Listening only once the microphone has opened,
// and what was said right before the stop is kept.
// Replay only, a scratch home, no model. Usage: node dictation.mjs [build dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const root = process.env.TEAIDE_E2E_SCRATCH ?? tmpdir();
mkdirSync(root, { recursive: true });
const scratch = realpathSync(mkdtempSync(join(root, "dictation-")));
const core = join(build, "core/bin/main.exe");
const config = join(scratch, "config");
mkdirSync(config, { recursive: true });
const whisper = join(scratch, "whisper-stub.sh");
const model = join(scratch, "ggml-dummy.bin");
writeFileSync(model, "dummy");
const env = {
  ...process.env,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: config,
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: join(scratch, "Work"),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  GROQ_API_KEY: "",
  OPENAI_API_KEY: "",
  TEAIDE_WHISPER: whisper,
  TEAIDE_WHISPER_MODEL: model,
  TEAIDE_SHERPA: join(scratch, "no-sherpa"),
  TEAIDE_PARAKEET: "",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
const project = join(scratch, "alpha");
mkdirSync(project, { recursive: true });
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(project, "README.md"), "alpha\n");
git("add", "README.md");
git("commit", "-m", "Fixture");

let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
const errors = [];
const requests = [];
const server = createServer((request, response) => {
  const chunks = [];
  request.on("data", (chunk) => chunks.push(chunk));
  request.on("end", () => {
    const body = Buffer.concat(chunks).toString("latin1");
    requests.push({ method: request.method, path: request.url, model: body.includes('name="model"') && body.includes("whisper-large-v3-turbo"), riff: body.includes("RIFF") });
    response.writeHead(200, { "content-type": "application/json" });
    response.end(JSON.stringify({ text: "Run the tests in sqlgg" }));
  });
});
await new Promise((done) => server.listen(0, "127.0.0.1", done));
const port = server.address().port;

const fakeRecogniser = () => {
  class Fake extends EventTarget {
    start() {
      setTimeout(() => {
        const interim = new Event("result");
        interim.results = [Object.assign([{ transcript: "open the" }], { isFinal: false })];
        this.dispatchEvent(interim);
      }, 150);
      setTimeout(() => {
        const final = new Event("result");
        final.results = [Object.assign([{ transcript: "open the parser test" }], { isFinal: true })];
        this.dispatchEvent(final);
      }, 400);
    }
    stop() { setTimeout(() => this.dispatchEvent(new Event("end")), 20); }
    abort() { this.stop(); }
  }
  window.SpeechRecognition = Fake;
  window.webkitSpeechRecognition = Fake;
};
const noRecogniser = () => {
  delete window.SpeechRecognition;
  delete window.webkitSpeechRecognition;
};

const slowMicrophone = () => {
  const open = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
  navigator.mediaDevices.getUserMedia = (wanted) => new Promise((settle) => { window.opening = () => settle(open(wanted)); });
};

let browser;
let address;
const stage = async (init) => {
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce", permissions: ["microphone"] });
  const page = await context.newPage();
  page.on("pageerror", (error) => errors.push(String(error)));
  page.on("console", (message) => { if (message.type() === "error") errors.push("console: " + message.text()); });
  await page.addInitScript(init);
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator("[data-chat-new]").click();
  await page.locator("#ch-say").waitFor();
  return { context, page, say: page.locator("#ch-say"), mic: page.locator("[data-dictate]"), status: page.locator('p.ch-runs[role="status"]') };
};
const listening = (status) => status.getByText(/Listening/).waitFor({ timeout: 20000 }).then(() => true, () => false);
const quiet = async (page) => (await page.locator("audio").count()) === 0;
const draftHas = (say, words, ms) => say.evaluate((node, [wanted, limit]) => new Promise((done) => { const t = Date.now(); const poll = () => node.value.includes(wanted) || Date.now() - t > limit ? done(node.value) : setTimeout(poll, 50); poll(); }), [words, ms]);

try {
  address = new URL(JSON.parse(invoke(["open", project, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true, args: ["--use-fake-ui-for-media-stream", "--use-fake-device-for-media-stream"] });

  {
    const { context, page, say, mic, status } = await stage(fakeRecogniser);
    await say.click();
    await say.pressSequentially("Please ");
    await mic.click();
    await status.waitFor({ timeout: 10000 });
    await status.getByText(/Listening/).waitFor({ timeout: 10000 }).catch(() => {});
    check("browser: the status line says Listening", /Listening/.test(await status.innerText()), JSON.stringify(await status.innerText()));
    check("browser: the button is recording with aria-label Stop dictation", (await mic.getAttribute("data-recording")) !== null && (await mic.getAttribute("aria-label")) === "Stop dictation");
    const landed = await draftHas(say, "parser test", 5000);
    check("browser: words land at the caret with one space", landed === "Please open the parser test", JSON.stringify(landed));
    await mic.click();
    await status.waitFor({ state: "detached", timeout: 10000 }).catch(() => {});
    check("browser: pressing again removes the status line", (await status.count()) === 0);
    check("browser: data-recording is gone", (await mic.getAttribute("data-recording")) === null);
    check("browser: the draft stays", (await say.inputValue()) === "Please open the parser test", JSON.stringify(await say.inputValue()));
    check("browser: there is no audio element", await quiet(page));
    await context.close();
  }

  {
    const { context, page, mic } = await stage(noRecogniser);
    await mic.click();
    const alert = page.locator('p.ch-runs[role="alert"]');
    await alert.waitFor({ timeout: 10000 }).catch(() => {});
    check("nothing: the microphone says why in one line", /Dictation needs Parakeet/.test(await alert.innerText().catch(() => "")), JSON.stringify(await alert.innerText().catch(() => "")));
    check("nothing: it is not recording", (await mic.getAttribute("data-recording")) === null);
    await context.close();
  }

  writeFileSync(whisper, "#!/bin/sh\nprintf 'Открой проект sqlgg\\n'\n");
  chmodSync(whisper, 0o755);

  {
    const { context, page, say, mic, status } = await stage(fakeRecogniser);
    await mic.click();
    await listening(status);
    await page.waitForTimeout(2000);
    await mic.click();
    const heard = await draftHas(say, "Открой проект sqlgg", 20000);
    check("whisper stub: the draft gets the recognised words", heard.includes("Открой проект sqlgg"), JSON.stringify(heard));
    await status.waitFor({ state: "detached", timeout: 20000 }).catch(() => {});
    check("whisper stub: there is no audio element", await quiet(page));
    check("whisper stub: data-recording is gone once it finishes", (await mic.getAttribute("data-recording")) === null);
    check("whisper stub: the status line is gone", (await status.count()) === 0);
    await say.fill("");
    await mic.click();
    await listening(status);
    await page.waitForTimeout(300);
    await mic.click();
    const short = await draftHas(say, "Открой проект sqlgg", 20000);
    check("whisper stub: words said right before the stop are kept", short.includes("Открой проект sqlgg"), JSON.stringify(short));
    await context.close();
  }

  {
    const { context, page, mic, status } = await stage(slowMicrophone);
    await mic.click();
    await status.waitFor({ timeout: 10000 });
    await page.waitForFunction(() => window.opening !== undefined, null, { timeout: 10000 });
    check("a microphone still opening is starting, not listening", /Starting dictation/.test(await status.innerText()), JSON.stringify(await status.innerText()));
    await page.evaluate(() => window.opening());
    check("and it listens once it has opened", await listening(status));
    await context.close();
  }

  {
    writeFileSync(join(config, "dictation.json"), JSON.stringify({ provider: "cloud", base_url: `http://127.0.0.1:${port}/v1`, model: "whisper-large-v3-turbo" }));
    try {
      const { context, page, say, mic, status } = await stage(fakeRecogniser);
      await say.fill("");
      await mic.click();
      await listening(status);
      await page.waitForTimeout(1500);
      await mic.click();
      const heard = await draftHas(say, "Run the tests in sqlgg", 20000);
      check("cloud: the draft gets the endpoint's text", heard === "Run the tests in sqlgg", JSON.stringify(heard));
      const hit = requests.filter((r) => r.method === "POST" && r.path === "/v1/audio/transcriptions");
      check("cloud: the server got a POST with the model and a RIFF file", hit.some((r) => r.model && r.riff), JSON.stringify(requests));
      check("cloud: there is no audio element", await quiet(page));
      await context.close();
    } finally {
      rmSync(join(config, "dictation.json"), { force: true });
    }
  }
} catch (error) {
  failed += 1;
  console.log("FAIL  script error — " + (error?.stack ?? error));
} finally {
  await browser?.close();
  server.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(errors.length ? "page errors:\n" + errors.join("\n") : "no page errors");
process.exit(failed ? 1 : 0);
