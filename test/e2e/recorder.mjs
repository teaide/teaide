// A voice recorder the maker writes with the Audio module (board ConsentSheet, microphone), on the replay provider
// and Chrome's fake microphone: "widget: a voice recorder" lands VoiceRecorder; its Record button brings the system
// sheet naming the widget, with the Microphone choice and Deny or Allow once and no Always; on Allow once the system
// shows Recording, the input and Stop recording (a banner; the island on a phone); Stop recording saves the clip in
// the widget's own folder, where it is listed and plays, and only at the address the core signed; a second Record
// denied ends at Microphone access declined with nothing captured. At 1440 and at 390. Replay only, a scratch home.
// Usage: node recorder.mjs [build dir] [screenshots dir].
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync, readdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";
import { start } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
if (shots) mkdirSync(shots, { recursive: true });
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-recorder-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# A plain project\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
const recorder = `\`\`\`elm
module VoiceRecorder exposing (main)

import Audio
import Live
import Widget exposing (Widget)


type alias Model =
    { recorder : Audio.Recorder, clips : List Audio.Clip }


type Msg
    = GotRecorder Audio.Recorder
    | GotClips (List Audio.Clip)
    | Record
    | Stop
    | Done (Result Audio.Problem ())


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { recorder = Audio.Idle, clips = [] }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \\_ -> Sub.batch [ Audio.recorder GotRecorder, Audio.clips GotClips ]
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotRecorder recorder ->
            ( { model | recorder = recorder }, Cmd.none )

        GotClips clips ->
            ( { model | clips = clips }, Cmd.none )

        Record ->
            ( model, Live.attempt Done Audio.record )

        Stop ->
            ( model, Live.attempt Done Audio.stop )

        Done _ ->
            ( model, Cmd.none )


view : Model -> Widget Msg
view model =
    let
        status =
            case model.recorder of
                Audio.Idle ->
                    Widget.button "Record" Record

                Audio.Asking ->
                    Widget.text "Waiting for microphone access"

                Audio.Recording took ->
                    Widget.column [ Widget.tag Widget.Red ("Recording " ++ Audio.clock took), Widget.button "Stop" Stop ]

                Audio.Stopped _ ->
                    Widget.column [ Widget.text "Recording saved locally.", Widget.button "Record" Record ]

                Audio.Denied ->
                    Widget.column [ Widget.text "Microphone access declined.", Widget.button "Record" Record ]

                Audio.Unavailable report ->
                    Widget.column [ Widget.text report, Widget.button "Record" Record ]
    in
    Widget.screen "Voice recorder" (Widget.column (status :: List.map Audio.player model.clips))
\`\`\``.split("\n");
writeFileSync(join(project, ".teaide/replay.json"), JSON.stringify({ widgets: [{ widget: "recorder", turns: [{ reply: recorder }] }] }));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: ".teaide/replay.json" }));
const config = process.env.TEAIDE_CONFIG;
const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);
const changed = (change) => logged("clip.changed").filter((event) => [event.payload.change, event.payload.change?.[0]].includes(change));
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 200));
  }
};

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"] });
const url = new URL(await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length)))));
const socket = new WebSocket(`ws://${url.host}/ws?token=${url.searchParams.get("token")}`, { headers: { origin: url.origin } });
await new Promise((opened, refused) => ((socket.onopen = opened), (socket.onerror = refused)));
const send = (kind, payload) => socket.send(JSON.stringify({ kind, payload }));

let browser;
const errors = [];
try {
  send("input.submit", { text: "widget: a voice recorder" });
  const keep = await until(() => logged("decision.asked").find((event) => /Keep it\?/.test(event.payload.question)), 90000);
  check("the maker asks to keep the recorder", !!keep);
  send("decision.answer", { decision: keep.payload.decision, choice: "Keep" });
  check("VoiceRecorder lands in the person's own TeaIDE", !!(await until(() => existsSync(join(config, "widgets", "VoiceRecorder.elm")), 20000)));
  check("the recorder records with Audio, never Terminal", /import Audio/.test(readFileSync(join(config, "widgets", "VoiceRecorder.elm"), "utf8")) && !/Terminal/.test(readFileSync(join(config, "widgets", "VoiceRecorder.elm"), "utf8")));

  browser = await chromium.launch({ channel: "chrome", headless: true, args: ["--use-fake-ui-for-media-stream", "--use-fake-device-for-media-stream", "--autoplay-policy=no-user-gesture-required"] });
  const address = new URL(url.href);
  address.searchParams.set("workspace", "home");
  const run = async (width, height, phone) => {
    const tag = `${width}`;
    const context = await browser.newContext({ viewport: { width, height }, colorScheme: "dark", reducedMotion: "reduce", permissions: ["microphone"], ...(phone ? { isMobile: true, hasTouch: true, deviceScaleFactor: 2 } : {}) });
    const page = await context.newPage();
    page.on("pageerror", (error) => errors.push(String(error)));
    page.on("console", (message) => message.type() === "error" && !/Failed to load resource/.test(message.text()) && errors.push("console: " + message.text()));
    await page.goto(address.href);
    const surface = page.locator('[data-surface="tab:doc:widget:VoiceRecorder"]');
    const press = (label) => surface.locator("cds-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
    const record = press("Record");
    await page.locator(`${phone ? ".hs-tray" : ".hs-dock"} [data-dock="view:threads"]`).click();
    const made = page.locator('.ch-made[data-made="VoiceRecorder"]');
    if (!(await made.first().isVisible({ timeout: 3000 }).catch(() => false))) await page.locator(".ch-row[data-chat]").first().click();
    await made.first().getByRole("button", { name: "Open", exact: true }).click({ timeout: 20000 });
    await record.click({ timeout: 20000 });
    const sheet = page.locator(".hs-sheet");
    await sheet.waitFor({ timeout: 15000 });
    const heading = (await sheet.locator(".hs-sheet-heading").innerText()).trim();
    check(`${tag}: the sheet names the widget`, heading === "Allow Voice recorder to use your microphone?", heading);
    check(`${tag}: it says what Allow once does`, /Start one recording on this device\. Stop recording to save it locally\./.test(await sheet.innerText()));
    check(`${tag}: it offers the Microphone choice, System default first`, (await sheet.getByText("Microphone", { exact: true }).count()) === 1 && /System default/.test(await sheet.innerText()));
    const presses = await sheet.locator(".hs-sheet-actions button").allInnerTexts();
    check(`${tag}: Deny and Allow once, and no Always`, presses.map((text) => text.trim()).sort().join("|") === "Allow once|Deny", JSON.stringify(presses));
    await page.evaluate(() => Promise.all(document.getAnimations().map((animation) => animation.finished.catch(() => {}))));
    const placed = await sheet.evaluate((node) => { const box = node.getBoundingClientRect(); return box.top >= 0 && box.bottom <= innerHeight + 1 && box.left >= 0 && box.right <= innerWidth + 1; });
    check(`${tag}: the whole sheet is on the screen`, placed);
    if (shots) await page.screenshot({ path: join(shots, `recorder-sheet-${tag}.png`) });
    const savedBefore = changed("saved").length;
    await sheet.locator('[data-press="Allow once"]').click();
    const band = page.locator(phone ? ".hs-island" : '.hs-extra-banner[data-extra-banner="microphone"]');
    await band.getByText("● Recording", { exact: true }).first().waitFor({ timeout: 15000 });
    check(`${tag}: the system shows Recording with the input and Stop recording`, /System default/.test(await band.innerText()) && (await band.getByRole("button", { name: "Stop recording" }).first().isVisible()), await band.innerText());
    const inView = await band.evaluate((node) => { const box = node.getBoundingClientRect(); return box.left >= 0 && box.right <= innerWidth && box.top >= 0 && box.bottom <= innerHeight; });
    check(`${tag}: Recording sits inside the screen`, inView);
    await surface.getByText(/Recording \d+:\d\d/).first().waitFor({ timeout: 15000 });
    check(`${tag}: the widget reads Recording with the time from Audio.recorder`, true);
    await page.waitForTimeout(1600);
    await page.evaluate(() => Promise.all(document.getAnimations().map((animation) => animation.finished.catch(() => {}))));
    if (shots) await page.screenshot({ path: join(shots, `recorder-recording-${tag}.png`) });
    await band.getByRole("button", { name: "Stop recording" }).first().click();
    const saved = await until(() => changed("saved")[savedBefore], 20000);
    check(`${tag}: Stop recording saves the clip`, !!saved && saved.payload.widget === "VoiceRecorder" && saved.payload.change[1].milliseconds >= 500, JSON.stringify(saved));
    const kept = existsSync(join(config, "apps/voice-recorder/data/recordings")) ? readdirSync(join(config, "apps/voice-recorder/data/recordings")) : [];
    check(`${tag}: the WAV is in the widget's own folder`, kept.includes(`${saved?.payload.clip}.wav`), JSON.stringify(kept));
    await page.getByRole("button", { name: "Stop recording" }).first().waitFor({ state: "detached", timeout: 10000 }).catch(() => {});
    check(`${tag}: Recording goes once it is saved`, (await page.getByRole("button", { name: "Stop recording" }).count()) === 0);
    const audio = surface.locator("audio[controls]").first();
    await audio.waitFor({ timeout: 15000 });
    await surface.getByText("Recording saved locally.").waitFor({ timeout: 10000 });
    const played = await audio.evaluate(async (node) => {
      await new Promise((done) => (node.readyState >= 1 ? done() : node.addEventListener("loadedmetadata", done, { once: true })));
      await node.play();
      await new Promise((done) => setTimeout(done, 300));
      return { duration: node.duration, time: node.currentTime, paused: node.paused, src: node.getAttribute("src") };
    });
    check(`${tag}: the clip is listed and plays`, played.duration > 0.4 && played.time > 0 && !played.paused && played.src.includes(saved?.payload.clip ?? "?"), JSON.stringify(played));
    const forged = await page.evaluate(async (src) => (await fetch(src.replace(/key=[0-9a-f]+/, "key=" + "0".repeat(64)))).status, played.src);
    check(`${tag}: the clip does not play at an address the core did not sign`, forged === 403, String(forged));
    if (shots) await page.screenshot({ path: join(shots, `recorder-saved-${tag}.png`) });
    const startedBefore = changed("started").length;
    await record.click();
    await sheet.waitFor({ timeout: 15000 });
    await sheet.locator('[data-press="Deny"]').click();
    await surface.getByText("Microphone access declined.").waitFor({ timeout: 10000 });
    check(`${tag}: Deny ends it at Microphone access declined, nothing captured`, changed("started").length === startedBefore && (await page.getByRole("button", { name: "Stop recording" }).count()) === 0);
    await context.close();
  };
  await run(1440, 900, false);
  await run(390, 844, true);
  check("no consent for the microphone was remembered", !logged("consent.answered").some((event) => event.payload.grant === "always"));
} catch (error) {
  failed += 1;
  console.log("FAIL  script error — " + (error?.stack ?? error));
} finally {
  await browser?.close();
  socket.close();
}
console.log(errors.length ? "page errors:\n" + errors.join("\n") : "no page errors");
check("no page errors", errors.length === 0);
process.exit(failed ? 1 : 0);
