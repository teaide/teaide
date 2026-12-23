import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { createServer } from "node:http";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";
import { start, stop } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const build = resolve(process.argv[2] ?? "../../_build/default");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-native-widget-")));
const shots = resolve(process.argv[3] ?? join(scratch, "screens"));
const bin = join(scratch, "bin");
const core = join(build, "core/bin/main.exe");
const config = join(scratch, "config");
const env = {
  ...process.env,
  PATH: bin + ":" + process.env.PATH,
  TEAIDE_LOGIN_PATH: bin + ":" + process.env.PATH,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: config,
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "memory",
  TEAIDE_ORIGIN: "https://teaide-e2e.invalid",
  FAKE_CODE_MODE: "1",
  FAKE_CALLS: join(scratch, "calls"),
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
const counter = readFileSync(join(here, "widgets/Counter.elm"), "utf8");
const fixture = (name) => counter.replace("module Counter ", "module " + name + " ");
const built = (name, source, expect = ['"running"'], frame = true) =>
  ({ tool: "widget__build", args: { name, source }, expect, frame });
const press = (name, expect) => ({ tool: "widget__act", args: { name }, expect, press: true, frame: true });
const look = (name, width) => ({ tool: "widget__look", args: { name, width }, expect: ['"findings"'], image: true });
const commandWidget = [
  "module ProjectReport exposing (main)",
  "import Commands",
  "import Feed exposing (Feed)",
  "import Json.Encode as Encode",
  "import Live",
  "import Widget",
  "",
  "type Msg = Run | Report (Feed Commands.ProjectReport)",
  "",
  "main =",
  "    Live.program",
  '        { init = ( "Waiting", Cmd.none )',
  "        , update = \\message model ->",
  "            case message of",
  "                Run ->",
  '                    ( model, Commands.projectReportOnce (Encode.object [ ( "query", Encode.string "violet" ) ]) Report )',
  "                Report (Feed.Ready report) ->",
  "                    ( report.stdout, Cmd.none )",
  "                Report _ ->",
  "                    ( model, Cmd.none )",
  '        , view = \\model -> Widget.panel "Report" [ Widget.button "Run report" Run, Widget.text model ]',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
].join("\n");
const deviceWidget = [
  "module ProbeRecorder exposing (main)",
  "import Audio",
  "import Live",
  "import Widget",
  "type Msg = Record | Done (Result Audio.Problem ())",
  "main =",
  "    Live.program",
  "        { init = ( (), Cmd.none )",
  "        , update = \\msg model -> case msg of",
  "              Record -> ( model, Live.attempt Done Audio.record )",
  "              Done _ -> ( model, Cmd.none )",
  '        , view = \\_ -> Widget.button "Record" Record',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
].join("\n");
const fileWidget = [
  "module FilePreview exposing (main)",
  "import Json.Decode as Decode",
  "import Json.Encode as Encode",
  "import Live",
  "import Widget",
  "import Workspace",
  "type Msg = Read | Got (Result String Decode.Value)",
  "main =",
  "    Live.program",
  '        { init = ( "No file read yet", Cmd.none )',
  "        , update = \\msg model -> case msg of",
  '              Read -> ( model, Live.attempt Got (Workspace.readFile (Encode.object [ ( "path", Encode.string "sample.txt" ) ])) )',
  '              Got (Ok value) -> ( Result.withDefault "Could not read the file" (Decode.decodeValue (Decode.field "text" Decode.string) value), Cmd.none )',
  "              Got (Err why) -> ( why, Cmd.none )",
  '        , view = \\model -> Widget.column [ Widget.button "Read file" Read, Widget.text model ]',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
].join("\n");
const requested = [];
const api = createServer((request, response) => {
  requested.push(request.url);
  if (request.url === "/MediaAllowed") {
    response.setHeader("Content-Type", "image/svg+xml");
    response.end('<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><rect width="40" height="20" fill="teal"/></svg>');
  } else response.end("words-from-the-api");
});
await new Promise((ready, failed) => {
  api.once("error", failed);
  api.listen(0, "127.0.0.1", ready);
});
const networkWidget = (name) => [
  "module " + name + " exposing (main)",
  "import Fetch",
  "import Live",
  "import Widget",
  "type Msg = Load | Tried | Got (Result Fetch.FetchErr Fetch.Response)",
  "main =",
  '    Live.program { init = ( "No request yet", Cmd.none )',
  "        , update = \\msg model -> case msg of",
  '              Load -> ( model, Live.attempt Got (Fetch.get "http://127.0.0.1:' + api.address().port + '/' + name + '") )',
  '              Tried -> ( "Tried by hand", Cmd.none )',
  "              Got (Ok response) -> ( response.body, Cmd.none )",
  '              Got (Err _) -> ( "Request refused", Cmd.none )',
  '        , view = \\model -> Widget.column [ Widget.button "Load data" Load, Widget.button "Try it" Tried, Widget.text model ]',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
].join("\n");
const mediaWidget = (name) => [
  "module " + name + " exposing (main)",
  "import Live",
  "import Media",
  "import Widget",
  "type Msg = Load | Got (Result Media.Problem Media.Media)",
  "main =",
  "    Live.program { init = ( Err Media.Declined, Cmd.none )",
  "        , update = \\msg model -> case msg of",
  '              Load -> ( model, Live.attempt Got (Media.load "http://127.0.0.1:' + api.address().port + '/' + name + '") )',
  "              Got answer -> ( answer, Cmd.none )",
  '        , view = \\model -> Widget.column [ Widget.button "Show it" Load, Result.withDefault (Widget.text "Nothing loaded") (Result.map (Media.image "A teal box") model) ]',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
].join("\n");
const cases = [
  {
    provider: "claude",
    name: "RuntimeCounter",
    words: "Build a click counter for the runtime fixture",
    steps: [
      { tool: "widget__library", args: {}, expect: ['"pages"', "Guide", "Widget", "Media"] },
      { tool: "widget__library", args: { page: "guide" }, expect: ["## The rules"] },
      { tool: "widget__library", args: { page: "Widget" }, expect: ["module Widget exposing"] },
      { tool: "widget__library", args: { page: "Canvas" }, expect: ["module Canvas exposing"] },
      { tool: "widget__library", args: { page: "Audio" }, expect: ["module Audio exposing"] },
      { tool: "widget__library", args: { page: "Fetch" }, expect: ["module Fetch exposing"] },
      {
        ...built("PackagedCounter", fixture("PackagedCounter"), ["An app already provides this widget"], false),
        refused: true,
      },
      built("RuntimeCounter", fixture("RuntimeCounter").replace("import Live", "import Debug\nimport Live"), ['"compile_failed"', "DEBUG"], false),
      built("RuntimeCounter", fixture("RuntimeCounter").replace("String.fromInt count", "String.fromInt (modBy 0 count)"), ['"stopped"'], false),
      built("RuntimeCounter", fixture("RuntimeCounter")),
      press("RuntimeCounter", ['"changed"', "count: 1"]),
      look("RuntimeCounter", 390),
      look("RuntimeCounter", 390),
      look("RuntimeCounter", 390),
      {
        tool: "widget__look",
        args: { name: "RuntimeCounter", width: 390 },
        refused: true,
        expect: ["The visual review at this width is complete"],
      },
      look("RuntimeCounter", 1440),
    ],
    done: "The click counter runs and I checked its button.",
    visual: true,
  },
  {
    provider: "codex",
    name: "ProbeCounter",
    words: "Build a click counter for the behavior fixture",
    steps: [
      built("ProbeCounter", fixture("ProbeCounter").replace("count + 1", "count")),
      press("ProbeCounter", ['"unchanged"', "count: 0"]),
      built("ProbeCounter", fixture("ProbeCounter")),
      press("ProbeCounter", ['"changed"', "count: 1"]),
    ],
    done: "The counter advances when pressed.",
  },
  {
    provider: "codex",
    name: "ProbeRecorder",
    words: "Build a widget that needs my device",
    steps: [
      built("ProbeRecorder", deviceWidget),
      press("ProbeRecorder", ['"needs_person"']),
    ],
    done: "Press Record in the widget to test it with your microphone.",
  },
  {
    provider: "codex",
    name: "FilePreview",
    words: "Build a widget that reads a project file",
    steps: [
      built("FilePreview", fileWidget),
      press("FilePreview", ['"changed"', "words-from-the-project-file"]),
    ],
    done: "The widget reads the project file.",
    file: "words-from-the-project-file",
  },
  {
    provider: "codex",
    name: "StillCounter",
    words: "Build a counter for the rejected widget fixture",
    steps: [
      built("StillCounter", fixture("StillCounter").replace("count + 1", "count")),
      press("StillCounter", ['"unchanged"', "count: 0"]),
    ],
    done: "The click counter is ready.",
    rejected: "TeaIDE rolled back StillCounter because the widget checks did not pass.",
  },
  ...[
    ["NetworkDenied", "Deny", "Request refused"],
    ["NetworkAllowed", "Allow once", "words-from-the-api"],
    ["NetworkStopped", "Stop", "Request refused"],
    ["NetworkKept", "Keep", "Request refused"],
  ]
    .map(([name, network, words]) => ({
      provider: "codex",
      name,
      words: "Build the network widget " + name,
      steps: [built(name, networkWidget(name)), press(name, ['"changed"', words])],
      done: network === "Keep" ? "Kept the current preview. Any remaining checks still need to be run." : words,
      network,
      phone: network === "Allow once",
    })),
  {
    provider: "codex",
    name: "MediaAllowed",
    words: "Build a widget that shows a picture from the network",
    steps: [
      built("MediaAllowed", mediaWidget("MediaAllowed")),
      { tool: "widget__act", args: { name: "MediaAllowed", event: { path: [9, "onPress"] } }, expect: ["No control is at this path"] },
      press("MediaAllowed", ['"changed"', '"Photo"']),
    ],
    done: "The widget shows the picture.",
    network: "Allow once",
    picture: "A teal box",
  },
  {
    provider: "codex",
    name: "ProjectReport",
    words: "Build a widget that runs the project's report",
    steps: [
      { tool: "session__read", args: { path: "project-report" }, expect: ["result-from-project"] },
      {
        tool: "integration__declare",
        args: {
          name: "project.report",
          entry: {
            title: "Project report", about: "Reports the query it reads on stdin.",
            program: "./project-report", arguments: [], parameters: { query: ["input", "query"] },
            reach: "reads", seconds: 10,
          },
        },
        expect: ["Commands.projectReportOnce"],
      },
      built("ProjectReport", commandWidget),
      press("ProjectReport", ['"changed"', "result-from-project: violet"]),
    ],
    done: "I checked that the widget shows the report from the project tool.",
    consent: true,
  },
];
mkdirSync(bin, { recursive: true });
mkdirSync(shots, { recursive: true });
const packaged = join(config, "widgets", "packaged-counter");
mkdirSync(packaged, { recursive: true });
writeFileSync(join(packaged, "app.json"), JSON.stringify({
  name: "packaged-counter",
  title: "Packaged counter",
  version: "0.1.0",
  author: "teaide",
  kinds: ["view"],
  rights: { modules: {}, calls: [], files: "none", commands: "none", network: "none" },
  entries: ["PackagedCounter"],
}));
writeFileSync(join(packaged, "PackagedCounter.elm"), fixture("PackagedCounter"));
const interim = "The first version comes next.";
const scenario = JSON.stringify(cases).replaceAll("'", "'\\''");
for (const provider of ["claude", "codex"]) {
  writeFileSync(join(bin, provider),
    "#!/bin/sh\nFAKE_NATIVE_WIDGETS='" + scenario + "' FAKE_INTERIM='" + interim + "' FAKE_CODE_MODE=1 FAKE_CALLS=" + JSON.stringify(env.FAKE_CALLS) +
    " exec " + JSON.stringify(process.execPath) + " " + JSON.stringify(join(here, "fake-" + provider + "-work.mjs")) + ' "$@"\n',
    { mode: 0o755 });
}

const until = async (find, description) => {
  for (let attempt = 0; attempt < 800; attempt++) {
    const value = find();
    if (value) return value;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  throw new Error(description);
};

const insets = (card) => card.evaluate((live) => {
  const edge = live.getBoundingClientRect().left + live.clientLeft;
  const root = live.querySelector(":scope > x-surface > *");
  const column = root.matches(".cds--stack-vertical");
  const shown = [...root.children].filter((block) => block.getBoundingClientRect().width > 0);
  const lefts = (column ? shown : shown.slice(0, 1)).filter((block) => !block.matches("cds-accordion, cds-table")).map((block) => Math.round(block.getBoundingClientRect().left - edge));
  return {
    header: Math.round(live.querySelector(":scope > .ch-widget-header > span").getBoundingClientRect().left - edge),
    blocks: [...new Set(lefts)],
    stretched: shown.filter((block) => block.matches("cds-button") && block.getBoundingClientRect().width >= root.clientWidth - 33).length,
    foot: Math.round(live.getBoundingClientRect().bottom - live.clientTop - Math.max(...shown.map((block) => block.getBoundingClientRect().bottom))),
  };
});
const inset = { header: 16, blocks: [16], stretched: 0, foot: 16 };

let browser;
let launcher;
let launcherAddress;
try {
  browser = await chromium.launch({ channel: "chrome", headless: true });
  for (const test of cases) {
    const project = join(scratch, test.name);
    mkdirSync(join(project, ".teaide"), { recursive: true });
    const command = { provider: "command", command: join(bin, "claude") };
    writeFileSync(join(project, ".teaide/model.json"), JSON.stringify(test.provider === "claude" ? command : { provider: "codex", model: "gpt-fake" }));
    writeFileSync(join(project, ".gitignore"), ".teaide/\n");
    writeFileSync(join(project, "project-report"), "#!/bin/sh\nIFS= read -r query || test -n \"$query\"\nprintf 'result-from-project: %s\\n' \"$query\"\n", { mode: 0o755 });
    if (test.file) writeFileSync(join(project, "sample.txt"), test.file + "\n");
    const git = (...args) => execFileSync("git", ["-C", project, ...args], { env, stdio: "ignore" });
    git("init", "-q", "-b", "main");
    git("add", ".");
    git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "Fixture");
    const log = join(project, ".teaide/log/events.jsonl");
    const events = () => existsSync(log) ? readFileSync(log, "utf8").trim().split("\n").filter(Boolean).map(JSON.parse) : [];
    const url = new URL(JSON.parse(invoke(["open", project, "--json"])).project.url);
    if ((test.consent || test.phone) && !launcherAddress) {
      launcherAddress = await new Promise((ready, failed) => {
          launcher = start(core, ["core"], { env, cwd: scratch });
          const lines = createInterface({ input: launcher.stdout });
          const timeout = setTimeout(() => failed(new Error("Launcher did not announce its address.")), 30000);
          lines.on("line", (line) => {
            if (!line.startsWith("TeaIDE: ")) return;
            clearTimeout(timeout);
            ready(line.slice("TeaIDE: ".length));
          });
          launcher.on("error", (error) => { clearTimeout(timeout); failed(error); });
          launcher.on("exit", (code) => { clearTimeout(timeout); failed(new Error("Launcher exited with " + code)); });
      });
    }
    const address = test.consent || test.phone ? launcherAddress : url.href;
    const viewport = test.phone ? { width: 390, height: 844 } : { width: 1440, height: 900 };
    const page = await browser.newPage({ viewport, reducedMotion: "reduce", isMobile: test.phone, hasTouch: test.phone });
    const errors = [];
    page.on("pageerror", (error) => errors.push(error.message));
    try {
      await page.goto(address);
      await page.locator((test.phone ? ".hs-tray" : ".hs-dock") + ' [data-dock="view:threads"]').click();
      await page.getByRole("button", { name: "New chat in " + test.name, exact: true }).click();
      const say = page.locator(test.phone ? "#ch-say-phone" : "#ch-say");
      await say.fill(test.words);
      await say.press("Enter");
      if (test.consent) {
        const declaration = await until(() => events().find((event) => event.kind === "consent.asked" &&
          event.payload.call[0] === "command_proposal"), "The declaration did not open the command proposal.");
        const proposal = declaration.payload.call[1];
        assert.equal(proposal.command, "project.report");
        assert.equal(proposal.program, "./project-report");
        const manifest = join(project, ".teaide", "commands.json");
        const review = page.locator(".ch-thread").getByRole("button", { name: "Review", exact: true });
        await review.click();
        const sheet = page.locator(".hs-sheet");
        assert.equal(await sheet.locator(".hs-sheet-heading").innerText(), "Add Project report to this project's commands?");
        assert.equal(existsSync(manifest), false);
        await sheet.locator('[data-press="Add command"]').click();
        const call = await until(() => events().find((event) => event.kind === "consent.asked" &&
          event.payload.call[0] === "command_call"), "The widget's project command did not ask for permission.");
        assert.equal(call.payload.call[1].command, "project.report");
        assert.equal(JSON.parse(readFileSync(manifest, "utf8")).commands["project.report"].program, "./project-report");
        await review.click();
        await sheet.locator('[data-press="Allow once"]').click();
      }
      if (test.network) {
        const consent = await until(() => events().find((event) =>
          event.kind === "consent.asked" && event.payload.said?.includes("fetch data from 127.0.0.1")), "Fetch did not ask for the host.");
        const card = page.locator('.hs-banner[data-held="consent:' + consent.payload.consent + '"]');
        assert.equal(requested.includes("/" + test.name), false);
        const thread = page.locator(".ch-thread");
        await thread.getByText(consent.payload.said, { exact: true }).waitFor();
        const preview = thread.getByRole("region", { name: / preview$/ });
        await preview.getByText(test.picture ? "Nothing loaded" : "No request yet", { exact: true }).waitFor();
        assert.equal(await preview.locator("[inert]").count(), 0, "A person tries the preview while the agent still works.");
        if (!test.picture) {
          await preview.locator("cds-button", { hasText: "Try it" }).click();
          await preview.getByText("Tried by hand", { exact: true }).waitFor();
        }
        assert.deepEqual(await insets(preview), inset);
        assert.equal(await preview.getByText(consent.payload.said, { exact: true }).count(), 0);
        assert.equal(await thread.locator(".ch-spin").count(), 0);
        if (test.network === "Keep" || test.phone) {
          await thread.getByRole("button", { name: "Request changes", exact: true }).click();
          await say.and(page.locator(":focus")).waitFor();
          await page.screenshot({ path: join(shots, "working-preview-" + viewport.width + ".png") });
        }
        if (test.network === "Keep") {
          await thread.getByRole("button", { name: "Keep this version", exact: true }).click();
          await preview.waitFor({ state: "hidden" });
          await card.waitFor({ state: "hidden" });
        } else if (test.network === "Stop") {
          await page.getByRole("button", { name: "Stop", exact: true }).click();
          const stopped = await until(() => events().find((event) => event.kind === "question.failed"), "Stop did not end the turn waiting for consent.");
          assert.equal(stopped.payload.fault[0], "stopped");
          assert.equal(requested.includes("/" + test.name), false);
          await card.waitFor({ state: "hidden", timeout: 10000 });
          const answer = events().find((event) => event.kind === "consent.answered" && event.payload.consent === consent.payload.consent);
          assert.equal(answer?.payload.grant, "revoked");
          assert.equal(answer.payload.by ?? null, null);
          assert.equal(events().filter((event) => event.kind === "question.widget").length, 0);
          console.log("Stopping a turn clears the permission without reaching the host.");
          continue;
        } else {
          await thread.getByRole("button", { name: "Review", exact: true }).click();
          const sheet = page.locator(".hs-sheet");
          assert.match(await sheet.innerText(), /127\.0\.0\.1/);
          await sheet.locator('[data-press="' + test.network + '"]').click();
        }
      }
      const outcome = await until(() => events().find((event) => event.kind === "question.answered" || event.kind === "question.failed"),
        "The native widget turn did not finish.");
      assert.equal(outcome.payload.answer, test.rejected ?? test.done, JSON.stringify(outcome));
      if (test.picture) {
        await until(() => requested.includes("/" + test.name), "The picture was not asked for.");
        const picture = page.locator(".ch-thread").getByRole("img", { name: test.picture, exact: true }).first();
        await picture.waitFor();
        assert.match(await picture.getAttribute("src"), new RegExp("^media/" + test.name + "/"));
        assert.equal(await picture.evaluate((image) => image.decode().then(() => image.naturalWidth)), 40);
      }
      if (test.network) assert.equal(requested.includes("/" + test.name), test.network === "Allow once");
      const statuses = events()
        .filter((event) => event.kind === "question.step" && event.payload.question === outcome.payload.question)
        .map((event) => event.payload.description);
      const building = statuses.indexOf("Building the widget");
      assert.ok(building >= 0, statuses.join("\n"));
      assert.ok(statuses.indexOf("Widget preview is running · Waiting for the model") > building, statuses.join("\n"));
      if (test.steps.some((step) => step.tool === "widget__library"))
        assert.ok(statuses.indexOf("Reading the widget guide") >= 0, statuses.join("\n"));
      if (test.provider === "claude")
        assert.equal(await page.locator(".ch-thread").getByText(interim).count(), 1);
      if (test.provider === "codex")
        assert.ok(statuses.indexOf("Codex is calling widget__build") >= 0, statuses.join("\n"));
      const ready = events().filter((event) => event.kind === "question.widget");
      if (test.rejected) {
        assert.equal(ready.length, 0);
        assert.equal(existsSync(join(config, "widgets", test.name + ".elm")), false);
        await page.getByText(test.rejected, { exact: true }).waitFor();
        continue;
      }
      assert.equal(ready.length, 1, JSON.stringify(events().slice(-10)));
      assert.equal(ready[0].payload.widget, test.name);
      assert.equal(events().filter((event) => event.kind === "goal.created").length, 0);
      assert.equal(events().filter((event) => event.kind === "consent.asked" && event.payload.call[0] === "microphone_call").length, 0);
      if (test.consent) assert.equal(events().filter((event) => event.kind === "consent.asked" && event.payload.call[0] === "command_call").length, 1);
      const widget = page.locator("[data-native-widget=" + test.name + "]");
      const undo = widget.getByRole("button", { name: "Undo", exact: true });
      await undo.waitFor({ timeout: 30000 });
      if (test === cases[0]) {
        await page.waitForFunction((name) => (document.querySelector("[data-native-widget=" + name + "] .ch-widget-live x-surface")?.innerText ?? "").trim().length > 0, test.name, { timeout: 30000 });
        assert.deepEqual(await insets(widget.locator(".ch-widget-live")), inset);
        await widget.locator("x-surface cds-button").first().click();
        await widget.getByText("count: 2", { exact: true }).waitFor();
        assert.equal(await widget.locator(".ch-widget-header").getByRole("button", { name: "Add to Home", exact: true }).count(), 1);
        assert.equal(await widget.locator(".ch-widget-header strong").innerText(), "Runtime counter", "The chat calls the widget by its title, in words, as Home does.");
        await page.locator(".hs-appbar [data-share]").click();
        await page.locator(".hs-sheet-blocks .hs-entry-input").fill("Asya");
        await page.locator('.hs-sheet-blocks [data-press="Create link"]').click();
        const consentSheet = page.locator(".hs-sheet[role=dialog]:not(.hs-sheet-blocks)");
        const invited = await (async () => {
          for (let tries = 0; tries < 100; tries++) {
            if (await page.locator(".hs-link-text").count()) return new URL(await page.locator(".hs-link-text").inputValue());
            if (await consentSheet.count()) await consentSheet.locator(".hs-sheet-actions button").last().click();
            await page.waitForTimeout(200);
          }
          throw new Error("No invite link for the chat.");
        })();
        await page.locator(".hs-sheet-blocks .hs-sheet-close").first().click().catch(() => page.keyboard.press("Escape"));
        const guest = await browser.newPage({ viewport });
        try {
          await guest.goto(new URL(invited.pathname + invited.search, address).href + "&workspace=home");
          await guest.locator("#guest-join").click({ timeout: 60000 });
          const theirs = guest.locator("[data-native-widget=" + test.name + "] .ch-widget-live x-surface");
          await theirs.waitFor({ timeout: 30000 });
          await guest.waitForFunction((name) => (document.querySelector("[data-native-widget=" + name + "] .ch-widget-live x-surface")?.innerText ?? "").trim().length > 0, test.name, { timeout: 30000 });
          await guest.screenshot({ path: join(shots, "guest-widget-1440.png") });
          assert.equal(await guest.locator("[data-native-widget=" + test.name + "] .ch-widget-header button").count(), 0, "A guest has no Home to add the widget to.");
          assert.equal(events().filter((event) => event.kind === "arrangement.committed" && JSON.stringify(event.payload).includes("tab:doc:widget:" + test.name)).length, 0);
          console.log("A guest invited to the chat sees the widget made in it, live.");
        } finally {
          await guest.close();
        }
      }
      if (test.visual) {
        const buildFailure = events().find((event) =>
          event.kind === "question.acted" && event.payload.action[1]?.call === "widget.build" &&
          event.payload.action[1]?.outcome === "failed" && /DEBUG/.test(event.payload.action[1]?.output));
        assert.ok(buildFailure, "A compiler diagnostic appears as a failed build in chat.");
        assert.equal(events().filter((event) => event.kind === "design.shot" && event.payload.width === 390).length, 3);
        await page.screenshot({ path: join(shots, "native-widget-1440.png") });
        await page.setViewportSize({ width: 390, height: 844 });
        await undo.waitFor({ timeout: 30000 });
        await page.screenshot({ path: join(shots, "native-widget-390.png") });
        await undo.press("Enter");
        await page.getByText("Runtime counter removed.", { exact: true }).waitFor({ timeout: 30000 });
        assert.equal(existsSync(join(config, "widgets", test.name + ".elm")), false);
        assert.equal(events().filter((event) => event.kind === "question.widget_undone").length, 1);
      }
      assert.deepEqual(errors, []);
      console.log(test.provider + ": " + test.done);
    } finally {
      await page.close();
    }
  }
  assert.doesNotMatch(readFileSync(env.FAKE_CALLS, "utf8"), /node__start_work/);
  assert.equal(existsSync(join(config, "widgets", "PackagedCounter.elm")), false);
  assert.equal(readFileSync(join(packaged, "PackagedCounter.elm"), "utf8"), fixture("PackagedCounter"));
  console.log("Screenshots: " + shots);
} finally {
  await browser?.close();
  api.close();
  if (launcher) stop(launcher);
  try { invoke(["daemon", "stop"]); } catch {}
}
