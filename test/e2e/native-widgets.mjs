import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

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
const cases = [
  {
    provider: "claude",
    name: "RuntimeCounter",
    words: "Build a click counter for the runtime fixture",
    steps: [
      { uri: "teaide://widgets/llms.txt", expect: ["## The modules an app imports"] },
      { uri: "teaide://widgets/lib/Widget.elm", expect: ["module Widget exposing"] },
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
    name: "StillCounter",
    words: "Build a counter for the rejected widget fixture",
    steps: [
      built("StillCounter", fixture("StillCounter").replace("count + 1", "count")),
      press("StillCounter", ['"unchanged"', "count: 0"]),
    ],
    done: "The click counter is ready.",
    rejected: "TeaIDE rolled back StillCounter because the widget checks did not pass.",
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
const scenario = JSON.stringify(cases).replaceAll("'", "'\\''");
for (const provider of ["claude", "codex"]) {
  writeFileSync(join(bin, provider),
    "#!/bin/sh\nFAKE_NATIVE_WIDGETS='" + scenario + "' FAKE_CODE_MODE=1 FAKE_CALLS=" + JSON.stringify(env.FAKE_CALLS) +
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

let browser;
try {
  browser = await chromium.launch({ channel: "chrome", headless: true });
  for (const test of cases) {
    const project = join(scratch, test.name);
    mkdirSync(join(project, ".teaide"), { recursive: true });
    const command = { provider: "command", command: join(bin, "claude") };
    writeFileSync(join(project, ".teaide/model.json"), JSON.stringify(test.provider === "claude" ? command : { provider: "codex", model: "gpt-fake" }));
    writeFileSync(join(project, ".gitignore"), ".teaide/\n");
    writeFileSync(join(project, "project-report"), "#!/bin/sh\nIFS= read -r query || test -n \"$query\"\nprintf 'result-from-project: %s\\n' \"$query\"\n", { mode: 0o755 });
    const git = (...args) => execFileSync("git", ["-C", project, ...args], { env, stdio: "ignore" });
    git("init", "-q", "-b", "main");
    git("add", ".");
    git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "Fixture");
    const log = join(project, ".teaide/log/events.jsonl");
    const events = () => existsSync(log) ? readFileSync(log, "utf8").trim().split("\n").filter(Boolean).map(JSON.parse) : [];
    const url = new URL(JSON.parse(invoke(["open", project, "--json"])).project.url);
    const ws = new WebSocket("ws://" + url.host + "/ws?token=" + url.searchParams.get("token"), { headers: { origin: url.origin } });
    await new Promise((opened, rejected) => { ws.onopen = opened; ws.onerror = rejected; });
    const send = (kind, payload) => ws.send(JSON.stringify({ kind, payload }));
    const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    const errors = [];
    page.on("pageerror", (error) => errors.push(error.message));
    try {
      await page.goto(url.href);
      await page.locator('.hs-dock [data-dock="view:threads"]').click();
      await page.getByRole("button", { name: "New chat in " + test.name, exact: true }).click();
      const say = page.locator("#ch-say");
      await say.fill(test.words);
      await say.press("Enter");
      if (test.consent) {
        const declaration = await until(() => events().find((event) => event.kind === "consent.asked" &&
          event.payload.call[0] === "command_proposal"), "The declaration did not open the command proposal.");
        const proposal = declaration.payload.call[1];
        assert.equal(proposal.command, "project.report");
        assert.equal(proposal.program, "./project-report");
        const manifest = join(project, ".teaide", "commands.json");
        await page.getByText("Waiting for you to review the project command", { exact: false }).first().waitFor();
        const card = page.locator('.hs-banner[data-held="consent:' + declaration.payload.consent + '"]');
        await card.locator('[data-answer="Review"]').click();
        const sheet = page.locator(".hs-sheet");
        assert.equal(await sheet.locator(".hs-sheet-heading").innerText(), "Add Project report to this project's commands?");
        assert.equal(existsSync(manifest), false);
        await sheet.locator('[data-press="Add command"]').click();
        const call = await until(() => events().find((event) => event.kind === "consent.asked" &&
          event.payload.call[0] === "command_call"), "The widget's project command did not ask for permission.");
        assert.equal(call.payload.call[1].command, "project.report");
        assert.equal(JSON.parse(readFileSync(manifest, "utf8")).commands["project.report"].program, "./project-report");
        send("consent.answer", { consent: call.payload.consent, grant: "once" });
      }
      const outcome = await until(() => events().find((event) => event.kind === "question.answered" || event.kind === "question.failed"),
        "The native widget turn did not finish.");
      assert.equal(outcome.payload.answer, test.rejected ?? test.done, JSON.stringify(outcome));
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
      if (test.consent) assert.equal(events().filter((event) => event.kind === "consent.asked" && event.payload.call[0] === "command_call").length, 1);
      const widget = page.locator("[data-native-widget=" + test.name + "]");
      const undo = widget.getByRole("button", { name: "Undo", exact: true });
      await undo.waitFor({ timeout: 30000 });
      if (test.visual) {
        assert.equal(events().filter((event) => event.kind === "design.shot" && event.payload.width === 390).length, 3);
        await page.screenshot({ path: join(shots, "native-widget-1440.png") });
        await page.setViewportSize({ width: 390, height: 844 });
        await undo.waitFor({ timeout: 30000 });
        await page.screenshot({ path: join(shots, "native-widget-390.png") });
        await undo.press("Enter");
        await page.getByText(test.name + " removed.", { exact: true }).waitFor({ timeout: 30000 });
        assert.equal(existsSync(join(config, "widgets", test.name + ".elm")), false);
        assert.equal(events().filter((event) => event.kind === "question.widget_undone").length, 1);
      }
      assert.deepEqual(errors, []);
      console.log(test.provider + ": " + test.done);
    } finally {
      ws.close();
      await page.close();
    }
  }
  assert.doesNotMatch(readFileSync(env.FAKE_CALLS, "utf8"), /node__start_work/);
  console.log("Screenshots: " + shots);
} finally {
  await browser?.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
