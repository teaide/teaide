// A sound a press loads plays for the one who pressed, in their own browser. The owner's chat makes Preview player
// (fake Codex, no live model): a Play button that loads a WAV from a local fixture with Media.load, at a host its
// manifest does not name. Asya joins the chat as a guest and presses Play: the ask for the host is the owner's, never
// hers, and his card says Asya pressed it; the owner allows it once, and her audio plays (not paused, its time past 0) while the owner's copy of the
// player stays paused. In a browser that lets a page play sound only inside a press, Asya's next Play (same link), allowed by the
// owner again after the five seconds a press lasts, is held: her player says "Press play to hear it.", and her own press on the player plays it.
// Replay only, scratch home. Usage: node widget-sound.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { createServer } from "node:http";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const here = dirname(fileURLToPath(import.meta.url));
const build = resolve(process.argv[2] ?? join(here, "../../_build/default"));
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-widget-sound-")));
const bin = join(scratch, "bin");
const core = join(build, "core/bin/main.exe");
const env = {
  ...process.env,
  PATH: bin + ":" + process.env.PATH,
  TEAIDE_LOGIN_PATH: bin + ":" + process.env.PATH,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "memory",
  TEAIDE_TEAM_STORE: "file",
  TEAIDE_ORIGIN: "https://teaide-e2e.invalid",
  FAKE_CODE_MODE: "1",
  FAKE_CALLS: join(scratch, "calls"),
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
setTimeout(() => {
  console.log("FAIL  the run took more than five minutes");
  process.exit(1);
}, 300000).unref();

let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const shoot = async (page, name) => shots && page.screenshot({ path: join(shots, `${name}.png`) });

const wav = (() => {
  const rate = 8000;
  const samples = rate * 3;
  const bytes = Buffer.alloc(44 + samples * 2);
  bytes.write("RIFF", 0);
  bytes.writeUInt32LE(36 + samples * 2, 4);
  bytes.write("WAVEfmt ", 8);
  bytes.writeUInt32LE(16, 16);
  bytes.writeUInt16LE(1, 20);
  bytes.writeUInt16LE(1, 22);
  bytes.writeUInt32LE(rate, 24);
  bytes.writeUInt32LE(rate * 2, 28);
  bytes.writeUInt16LE(2, 32);
  bytes.writeUInt16LE(16, 34);
  bytes.write("data", 36);
  bytes.writeUInt32LE(samples * 2, 40);
  for (let at = 0; at < samples; at++) bytes.writeInt16LE(Math.round(8000 * Math.sin((2 * Math.PI * 440 * at) / rate)), 44 + at * 2);
  return bytes;
})();
const fixture = createServer((request, response) => {
  const range = /^bytes=(\d+)-(\d*)$/.exec(request.headers.range ?? "");
  response.setHeader("Content-Type", "audio/wav");
  response.setHeader("Accept-Ranges", "bytes");
  if (!range) return response.end(wav);
  const first = Number(range[1]);
  const last = range[2] ? Math.min(Number(range[2]), wav.length - 1) : wav.length - 1;
  response.writeHead(206, { "Content-Range": `bytes ${first}-${last}/${wav.length}` });
  response.end(wav.subarray(first, last + 1));
});
await new Promise((ready) => fixture.listen(0, "127.0.0.1", ready));
const preview = `http://127.0.0.1:${fixture.address().port}/preview.wav`;

const name = "PreviewPlayer";
const source = [
  `module ${name} exposing (main)`,
  "import Live",
  "import Media",
  "import Widget",
  "type Msg = Play | Got (Result Media.Problem Media.Media)",
  "main =",
  "    Live.program",
  "        { init = ( Err Media.Declined, Cmd.none )",
  "        , update = \\msg model -> case msg of",
  `              Play -> ( model, Live.attempt Got (Media.load ${JSON.stringify(preview)}) )`,
  "              Got answer -> ( answer, Cmd.none )",
  '        , view = \\model -> Widget.column [ Widget.button "Play" Play, Result.withDefault (Widget.text "Nothing playing") (Result.map (Media.sound "Preview") model) ]',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
].join("\n");
const words = "Build a player for the preview fixture";
const done = "Preview player is ready.";
const scenario = JSON.stringify([{ words, steps: [{ tool: "widget__build", args: { name, source }, expect: ['"running"'], frame: true }], done }]).replaceAll("'", "'\\''");
mkdirSync(bin, { recursive: true });
writeFileSync(
  join(bin, "codex"),
  "#!/bin/sh\nFAKE_NATIVE_WIDGETS='" + scenario + "' FAKE_CODE_MODE=1 FAKE_CALLS=" + JSON.stringify(env.FAKE_CALLS) + " exec " + JSON.stringify(process.execPath) + " " + JSON.stringify(join(here, "fake-codex-work.mjs")) + ' "$@"\n',
  { mode: 0o755 },
);

const project = join(scratch, "radio");
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "codex", model: "gpt-fake" }));
writeFileSync(join(project, ".gitignore"), ".teaide/\n");
const git = (...args) => execFileSync("git", ["-C", project, ...args], { env, stdio: "ignore" });
git("init", "-q", "-b", "main");
git("add", ".");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "Fixture");
const log = join(project, ".teaide/log/events.jsonl");
const events = () => (existsSync(log) ? readFileSync(log, "utf8").trim().split("\n").filter(Boolean).map((line) => JSON.parse(line)) : []);
const until = async (find, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = find();
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 100));
  }
};
const sounding = (page, timeout = 15000) =>
  page
    .waitForFunction(
      (name) => {
        const audio = document.querySelector(`[data-native-widget=${name}] .ch-widget-live audio`);
        return audio !== null && !audio.paused && audio.currentTime > 0;
      },
      name,
      { timeout },
    )
    .then(() => true, () => false);
const state = (page) =>
  page.evaluate((name) => {
    const audio = document.querySelector(`[data-native-widget=${name}] .ch-widget-live audio`);
    return audio && { paused: audio.paused, time: audio.currentTime, src: audio.getAttribute("src"), error: audio.error?.code ?? null, wrapper: audio.parentElement.localName, turn: audio.parentElement.turn ?? null, defined: customElements.get("x-media") !== undefined };
  }, name);

const browsers = [];
const errors = [];
try {
  const url = new URL(JSON.parse(invoke(["open", project, "--json"])).project.url);
  const browser = await chromium.launch({ channel: "chrome", headless: true });
  browsers.push(browser);
  const strict = await chromium.launch({ channel: "chrome", headless: true, args: ["--autoplay-policy=user-gesture-required"] });
  browsers.push(strict);
  const owner = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
  owner.on("pageerror", (error) => errors.push("owner: " + error.message));
  await owner.goto(url.href);
  await owner.locator('.hs-dock [data-dock="view:threads"]').click();
  await owner.getByRole("button", { name: "New chat in radio", exact: true }).click();
  await owner.locator("#ch-say").fill(words);
  await owner.locator("#ch-say").press("Enter");
  const made = await until(() => events().find((event) => event.kind === "question.widget"), 90000);
  check("the chat makes Preview player", made?.payload.widget === name, JSON.stringify(events().slice(-5)));
  const ownersPlayer = owner.locator(`[data-native-widget=${name}] .ch-widget-live x-surface`);
  await ownersPlayer.getByText("Nothing playing", { exact: true }).waitFor({ timeout: 30000 });

  await owner.locator(".hs-appbar [data-share]").click();
  await owner.locator(".hs-sheet-blocks .hs-entry-input").fill("Asya");
  await owner.locator('.hs-sheet-blocks [data-press="Create link"]').click();
  const sheet = owner.locator(".hs-sheet[role=dialog]:not(.hs-sheet-blocks)");
  let invited;
  for (let tries = 0; tries < 100 && !invited; tries++) {
    if (await owner.locator(".hs-link-text").count()) invited = new URL(await owner.locator(".hs-link-text").inputValue());
    else if (await sheet.count()) await sheet.locator(".hs-sheet-actions button").last().click();
    await owner.waitForTimeout(200);
  }
  check("the owner makes a link to the chat", invited !== undefined);
  await owner.locator(".hs-sheet-blocks .hs-sheet-close").first().click().catch(() => owner.keyboard.press("Escape"));

  const joining = async (launched, who) => {
    const page = await launched.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    page.on("pageerror", (error) => errors.push(who + ": " + error.message));
    await page.goto(new URL(invited.pathname + invited.search, url).href + "&workspace=home");
    await page.locator("#guest-join").click({ timeout: 60000 });
    await page.locator(`[data-native-widget=${name}] .ch-widget-live x-surface`).getByText("Play", { exact: true }).waitFor({ timeout: 30000 });
    return page;
  };
  const allowed = async (page, who, pause = 0) => {
    const before = events().filter((event) => event.kind === "consent.asked").length;
    await page.locator(`[data-native-widget=${name}] .ch-widget-live x-surface`).locator("cds-button", { hasText: "Play" }).click();
    const asked = await until(() => events().filter((event) => event.kind === "consent.asked")[before]);
    const said = "Asya pressed Preview player: allow it to fetch data from 127.0.0.1?";
    check(`${who}'s Play asks for the fixture's host, naming Asya as the one who pressed`, asked?.payload.said === said, JSON.stringify(asked?.payload));
    const card = owner.locator(`[data-held="consent:${asked?.payload.consent}"]`);
    await card.waitFor({ timeout: 15000 });
    check(`the owner's card says Asya pressed it (${who})`, (await card.innerText()).includes(said), await card.innerText());
    check(`the ask is the owner's: ${who} has no card for it`, (await page.locator(`[data-held="consent:${asked?.payload.consent}"]`).count()) === 0);
    await shoot(owner, `widget-sound-owner-asked-${who}`);
    await owner.waitForTimeout(pause);
    await card.getByRole("button", { name: "Review", exact: true }).click().catch(() => {});
    await owner.locator('.hs-sheet [data-press="Allow once"]').click({ timeout: 15000 });
    const answered = await until(() => events().find((event) => event.kind === "consent.answered" && event.payload.consent === asked?.payload.consent));
    check(`the owner allows it once for ${who}`, answered?.payload.grant === "once", JSON.stringify(answered?.payload));
  };

  const asya = await joining(browser, "Asya");
  await allowed(asya, "Asya");
  check("Asya's press plays the sound in her own browser", await sounding(asya), JSON.stringify(await state(asya)));
  const owners = await state(owner);
  check("the owner sees the player, paused: the press was not his", owners !== null && owners.paused && owners.time === 0, JSON.stringify(owners));
  await shoot(asya, "widget-sound-guest-playing");

  const vera = await joining(strict, "Asya in a strict browser");
  await allowed(vera, "Asya in a strict browser", 6000);
  const hint = vera.locator(`[data-native-widget=${name}] .ch-widget-live x-surface`).getByText("Press play to hear it.", { exact: true });
  check("in a browser that plays sound only inside a press, her player asks her to press play", await hint.waitFor({ timeout: 15000 }).then(() => true, () => false), JSON.stringify(await state(vera)));
  check("and nothing plays before she presses it", (await state(vera))?.paused === true, JSON.stringify(await state(vera)));
  await shoot(vera, "widget-sound-guest-held");
  const audio = vera.locator(`[data-native-widget=${name}] .ch-widget-live audio`);
  const box = await audio.boundingBox();
  await vera.mouse.click(box.x + 20, box.y + box.height / 2);
  check("her own press on the player plays it", await sounding(vera), JSON.stringify(await state(vera)));
  check("and the line asking for it goes", await hint.waitFor({ state: "detached", timeout: 10000 }).then(() => true, () => false));
  check("no page errors", errors.length === 0, errors.join("\n"));
} catch (error) {
  failed += 1;
  console.log(`FAIL  ${error.stack ?? error}`);
} finally {
  for (const launched of browsers) await launched.close().catch(() => {});
  fixture.close();
  try {
    invoke(["daemon", "stop"]);
  } catch {}
}
console.log(failed === 0 ? "widget-sound: all passed" : `widget-sound: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
