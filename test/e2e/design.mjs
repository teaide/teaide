import { chromium } from "playwright-core";
import { spawn, execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import * as chrome from "./chrome.mjs";
import "./harness.mjs";

// Skills and the design workflow, on the replay provider (no tokens): the skills an agent can read and a project's
// skill hiding a built-in one; a file request that tries to leave its skill; design.search over the shipped data;
// screenshots of a widget at two viewports served only with the session's token; then a goal whose agent states the
// product, proposes directions, writes DESIGN.md, critiques its first cut, fixes it and critiques again, and the
// review's evidence shows the before and after shots with their findings.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok });
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-design-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# taxonomy\n");
writeFileSync(join(project, ".gitignore"), "widgets/\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, "widgets"));
writeFileSync(
  join(project, "widgets/Deploys.elm"),
  `module Deploys exposing (main)

import Bus exposing (Agent)
import Widget exposing (Widget)


main =
    Widget.live Bus.agents view


view : List Agent -> Widget msg
view agents =
    Widget.screen "Deploys"
        (Widget.panel "Deploys"
            [ Widget.text "Production is healthy."
            , Widget.table [ "Task", "State" ] (List.map (\\a -> [ Widget.text a.task, Widget.status a.state a.doing ]) agents)
            ]
        )
`,
);
mkdirSync(join(project, ".teaide/skills/impeccable"), { recursive: true });
writeFileSync(join(project, ".teaide/skills/impeccable/SKILL.md"), "---\nname: impeccable\ndescription: The team's own craft rules, which replace the shipped ones.\n---\nOur rules.\n");
mkdirSync(join(project, ".teaide/skills/Broken"), { recursive: true });
writeFileSync(join(project, ".teaide/skills/Broken/SKILL.md"), "no front matter\n");
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/design.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ budget: 400000 }));

const child = spawn(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("exit", () => child.kill());
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const origin = new URL(url).origin;
console.log(`project: ${project}`);
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1600, height: 1000 } });
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
await page.goto(chrome.address(url));
await chrome.drawn(page);
console.log(`workspace: ${chrome.mode}`);

const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve().then(probe).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(250);
  }
};
const tool = (integration, name, args) =>
  page.evaluate(
    async ({ integration, name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `design-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call) answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration, tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer;
    },
    { integration, name, args },
  );
const answered = (reply) => (reply.kind === "tool.answered" ? reply.payload.result : null);
const refusal = (reply) => (reply.kind === "tool.refused" ? JSON.stringify(reply.payload.problem) : "");
const events = () =>
  readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8")
    .split("\n")
    .filter((line) => line.trim() !== "")
    .map((line) => JSON.parse(line));

// Skills
const listed = await until(async () => answered(await tool("agents", "skills", {})), 30000);
const named = (name) => (listed?.skills ?? []).find((skill) => skill.name === name);
check("the built-in design skills are listed", ["carbon-design", "design-workflow", "ui-ux-pro-max"].every((name) => named(name)?.source === "built-in"), JSON.stringify(listed).slice(0, 300));
check("a project skill hides the built-in one of the same name", named("impeccable")?.source === "project" && (listed?.hidden ?? []).some((skill) => skill.name === "impeccable" && skill.source === "built-in"), JSON.stringify(named("impeccable")));
check("a folder that is not a skill is listed as rejected", (listed?.rejected ?? []).some((rejected) => rejected.folder === "Broken" && /---/.test(rejected.error)), JSON.stringify(listed?.rejected));
const carbon = answered(await tool("agents", "skill", { name: "carbon-design" }));
check("a skill reads as its SKILL.md text with its files", /Carbon in TeaIDE/.test(carbon?.text ?? "") && (carbon?.files ?? []).includes("reference/tokens.md"), JSON.stringify(carbon).slice(0, 200));
const tokens = answered(await tool("agents", "skill_file", { name: "carbon-design", path: "reference/tokens.md" }));
check("a skill's reference file reads by its path", /\$layer-01/.test(tokens?.text ?? ""));
const escaped = await tool("agents", "skill_file", { name: "carbon-design", path: "../impeccable/SKILL.md" });
check("a file request outside its skill is refused", /outside_skill/.test(refusal(escaped)), JSON.stringify(escaped));
const licence = answered(await tool("agents", "skill_file", { name: "ui-ux-pro-max", path: "LICENSE" }));
check("the vendored skill ships its licence", /MIT License/.test(licence?.text ?? ""));

// design.search
const styles = answered(await tool("design", "search", { domain: "style", query: "minimal dark dense", limit: 3 }));
check("design.search ranks styles, best first", (styles?.results ?? []).length === 3 && styles.results[0].score >= styles.results[2].score && !!styles.results[0].fields["Style Category"], JSON.stringify(styles).slice(0, 300));
const stack = answered(await tool("design", "search", { domain: "stack", stack: "react", query: "memo rerender" }));
check("design.search reads a stack's guidelines", (stack?.results ?? []).length > 0 && stack.domain === "stack react", JSON.stringify(stack).slice(0, 200));
const row = answered(await tool("design", "search", { domain: "chart", row: 1 }));
check("design.search answers one row by its number", (row?.results ?? []).length === 1 && row.results[0].row === 1);
check("an unknown domain is refused with the domains there are", /unknown_domain/.test(refusal(await tool("design", "search", { domain: "fonts", query: "serif" }))));
check("a page that is not on this machine is refused", /not_loopback/.test(refusal(await tool("design", "screenshot", { url: "https://example.com/" }))));

// design.screenshot of a widget
const widgetReply = await tool("design", "screenshot", { widget: "Deploys", viewports: "1280x800,400x800", label: "person" });
const widgetShots = answered(widgetReply);
check("a widget is shot at two viewports", (widgetShots?.shots ?? []).length === 2 && /<teaide-shot id="sh\d+-1280x800"\/>/.test(widgetShots.see), JSON.stringify(widgetShots ?? widgetReply).slice(0, 300));
const first = widgetShots?.shots?.[0]?.shot ?? "none";
const token = new URL(url).searchParams.get("token");
const withToken = await fetch(`${origin}/shots/${first}.png?token=${token}`);
const bytes = new Uint8Array(await withToken.arrayBuffer());
check("the shot is served as a PNG to the session", withToken.status === 200 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47, String(withToken.status));
check("a shot is not served without the token", (await fetch(`${origin}/shots/${first}.png`)).status === 403);
check("a shot id that is not one is not served", (await fetch(`${origin}/shots/..%2Fevents.png?token=${token}`)).status === 404);

// The design workflow through a goal
const line = await chrome.composer(page);
await line.fill("Design a deploy status page for taxonomy");
await line.press("Enter");
const send = (kind, payload) =>
  page.evaluate(
    async ({ kind, payload }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      socket.send(JSON.stringify({ kind, payload }));
      await new Promise((later) => setTimeout(later, 300));
      socket.close();
    },
    { kind, payload },
  );
const staged = (count) => until(() => {
  const diffs = events().filter((event) => event.kind === "diff.staged");
  return diffs.length >= count ? diffs[count - 1].payload.diff : null;
}, 120000);
const firstDiff = await staged(1);
check("the first cut waits for the person as a diff, with its critique taken", !!firstDiff && events().filter((event) => event.kind === "design.critiqued").length >= 2, String(firstDiff));
await send("diff.accept", { diff: firstDiff });
const secondDiff = await staged(2);
const designed = await until(() => {
  const all = events();
  const shot = all.filter((event) => event.kind === "design.shot" && event.payload.agent);
  const critiqued = all.filter((event) => event.kind === "design.critiqued");
  return shot.length >= 4 && critiqued.length >= 4 ? { shot, critiqued } : null;
}, 60000);
check("the agent critiques before and after, at two viewports each, attributed to it", !!designed && ["before", "after"].every((label) => designed.shot.filter((event) => event.payload.label === label).length === 2), JSON.stringify(designed?.shot?.map((event) => event.payload)));
const findingsOf = (label, width) => {
  const shot = designed?.shot.find((event) => event.payload.label === label && event.payload.width === width);
  return designed?.critiqued.find((event) => event.payload.shot === shot?.payload.shot)?.payload ?? { findings: [] };
};
const severe = (critique) => critique.findings.filter((finding) => finding.severity.tag === "must_fix" || finding.severity.tag === "should_fix");
const narrowBefore = findingsOf("before", 400);
check(
  "the first cut's critique finds the sideways scroll, contrast, spacing, type, clipping, the empty list and small targets",
  ["overflow", "contrast", "spacing", "type_scale", "states", "density"].every((check) => severe(narrowBefore).some((finding) => finding.check.tag === check)) && narrowBefore.scale === "DESIGN.md",
  JSON.stringify(narrowBefore).slice(0, 600),
);
check("the fixed page has no must-fix or should-fix findings at either width", !!designed && severe(findingsOf("after", 1280)).length === 0 && severe(findingsOf("after", 400)).length === 0, JSON.stringify([findingsOf("after", 1280), findingsOf("after", 400)]).slice(0, 600));
const received = existsSync(join(project, ".teaide/replay/received.jsonl")) ? readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8") : "";
const partPrompt = received.split("\n").filter((line) => line.includes('"part: ')).map((line) => JSON.parse(line).system)[0] ?? "";
check("the agent's prompt lists the skills and carries the design workflow", /<skills>/.test(partPrompt) && /name="carbon-design"/.test(partPrompt) && /<skill name="design-workflow"/.test(partPrompt) && /Propose two or three visual directions/.test(partPrompt), partPrompt.slice(0, 300));
check("the agent wrote DESIGN.md with a tokens block in its diff", events().some((event) => event.kind === "diff.staged" && event.payload.hunks.some((hunk) => hunk.file === "DESIGN.md" && /```tokens/.test(hunk.after))));

// The evidence beside the review shows the shots and the critique
if (chrome.packed) {
  await page.locator("#layout-menu").click();
  await page.locator('cds-header-menu-item[data-layout="Review"]').click();
  const shown = await until(
    () =>
      page.evaluate(() => {
        const figures = [...document.querySelectorAll('.wb-view[data-view="evidence"] .wb-shot')];
        const loaded = figures.filter((figure) => (figure.querySelector("img")?.naturalWidth ?? 0) > 0);
        return loaded.length >= 4 ? figures.map((figure) => figure.innerText) : null;
      }),
    30000,
  );
  check(
    "the evidence shows the before and after shots with their findings",
    !!shown && shown.some((text) => /before/.test(text) && /must fix/.test(text)) && shown.some((text) => /after/.test(text) && /0 must fix, 0 should fix/.test(text)),
    JSON.stringify(shown ?? (await page.evaluate(() => ({ layout: document.querySelector(".wb")?.dataset.layout, evidence: document.querySelector('.wb-view[data-view="evidence"]')?.innerText.slice(0, 300), images: [...document.querySelectorAll(".wb-shot img")].map((image) => `${image.src} ${image.naturalWidth}`), sections: [...document.querySelectorAll(".wb-evidence-section h3")].map((h) => h.innerText), shots: document.querySelectorAll("x-shot").length })))).slice(0, 600),
  );
  if (shots) await page.screenshot({ path: join(shots, "design-evidence.png") });
}

await send("diff.accept", { diff: secondDiff });
check(
  "accepting the fixed page ends the goal with both diffs merged",
  !!(await until(() => events().some((event) => event.kind === "goal.ended" && event.payload.ending.tag === "completed" && event.payload.ending.merged === 2), 60000)),
  JSON.stringify(events().filter((event) => event.kind === "goal.ended")),
);

check("no page errors", errors.length === 0, errors.join("; "));
await browser.close();
child.kill();
const failed = results.filter((r) => !r.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
