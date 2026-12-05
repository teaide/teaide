import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { startIdp } from "./fixtures/idp.mjs";
import { probe } from "./geometry-probe.mjs";
import { mkdtempSync, mkdirSync, writeFileSync, existsSync, readFileSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

// The shared review queue for a team: three people in three browser contexts on one core. Ravi Patel owns the core
// (the launch token, an approver); Maya Chen signs in through the organization's identity provider (the local
// fixture, never a real one), whose groups make her an approver; Sam Okafor comes in by an invite link as a builder.
// An agent's diff asked by Sam touches paths CODEOWNERS gives to @dream/web, so the policy wants two approvals and
// does not count Sam: Ravi's approval leaves it waiting, Maya's carries it out. Maya rules on an external pull request
// from her own session, under her own GitHub identity once she connects it. Builders start goals but cannot rule; a
// guest reads; each person's own layers reach only their own desktop; a revoked invite and a deprovisioned person
// lose their sockets and never come back in. Every ruling is in the journal with who gave it. Roles come from the
// roster alone, so Sam reads "builder" wherever people show. Sam hands the wheel to Mira Sato, invited as a builder and
// not here yet, and it waits in her name until she arrives. Mira opens NOTES.md by words: only her shell opens it,
// until she says "покажи всем" and everyone's does.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${ok || !detail ? "" : " — " + detail}`);
};
const until = async (condition, timeout = 15000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await condition().catch(() => null);
    if (value) return value;
    if (Date.now() > deadline) return null;
    await new Promise((r) => setTimeout(r, 150));
  }
};
console.log(`workspace: ${chrome.mode}`);

const scratch = mkdtempSync(join(tmpdir(), "teaide-team-"));
const project = join(scratch, "dream-web");
mkdirSync(join(project, "src/http"), { recursive: true });
mkdirSync(join(project, ".github"));
const router = "let routes = [ Dream.get \"/\" index ]\n";
writeFileSync(join(project, "src/http/router.ml"), router);
writeFileSync(join(project, "README.md"), "# dream-web\n");
writeFileSync(join(project, ".github/CODEOWNERS"), "* @dream/platform\n/src/http/ @dream/web\n");
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-q", "-b", "main");
git("-c", "user.name=Ravi Patel", "-c", "user.email=ravi@dream.dev", "add", ".");
git("-c", "user.name=Ravi Patel", "-c", "user.email=ravi@dream.dev", "commit", "-q", "-m", "Start");
writeFileSync(join(project, "NOTES.md"), "# Notes\n");
git("remote", "add", "github", "https://github.com/taxonomy-team/taxonomy.git");
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n");
mkdirSync(join(project, ".teaide/log"), { recursive: true });
const catalog = JSON.parse(execFileSync(join(build, "integrations/teaide_mcp.exe"), ["catalog"], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }));
catalog.integrations = catalog.integrations
  .filter((entry) => ["workspace", "git", "github"].includes(entry.name))
  .map((entry) => (entry.name === "github" ? { ...entry, use: "live", needs: [], live: { transport: "stdio", command: "teaide-mcp", args: ["github"], env: {} } } : entry));
writeFileSync(join(project, ".teaide/integrations.json"), JSON.stringify(catalog));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
const seeded = [
  ["goal.created", { goal: "g90", text: "Add a /health route" }],
  ["goal.asked", { goal: "g90", by: "sam-okafor", name: "Sam Okafor" }],
  ["agent.spawned", { agent: "a90", goal: "g90", parent: null, task: "Route /health in the router" }],
  ["diff.staged", { diff: "d90", author: { tag: "agent", value: "a90" }, claim: "Add the /health route", hunks: [{ file: "src/http/router.ml", before: router, after: router.replace("index ]", "index; Dream.get \"/health\" health ]") + "(* /health answers 200 with the build's commit and uptime, so the load balancer can tell a fresh deploy from a stuck one and drain it *)\n" }] }],
  ["person.invited", { person: "p_mira", name: "Mira Sato", colour: "", role: { tag: "guest" } }],
  ["comment.added", { comment: "c90", thread: null, target: { tag: "file", path: "src/http/router.ml", room: "", anchor: "", head: "", quote: "Dream.get \"/health\" health" }, author: "p_mira", text: "Answer 503 while the database is down, not 200." }],
];
const seededAt = Date.now() / 1000 - 31 * 60;
writeFileSync(join(project, ".teaide/log/events.jsonl"), seeded.map(([kind, payload], at) => JSON.stringify({ seq: at + 1, ts: seededAt + at, session: "s_seed", kind, payload })).join("\n") + "\n");

const secret = "fixture-client-secret-" + Math.random().toString(16).slice(2);
const scim = "fixture-scim-" + Math.random().toString(16).slice(2);
const idp = await startIdp({
  secret,
  people: [
    { email: "maya@dream.dev", name: "Maya Chen", groups: ["dream-approvers", "dream-staff"] },
    { email: "visitor@elsewhere.dev", name: "A Visitor", groups: ["partners"] },
  ],
});
const config = join(scratch, "ravi");
mkdirSync(join(config, "org"), { recursive: true });
writeFileSync(join(config, "profile.json"), JSON.stringify({ person: "ravi-patel", role: "Backend", team: "web" }));
writeFileSync(
  join(config, "org/people.json"),
  JSON.stringify({
    members: [
      { handle: "ravi-patel", name: "Ravi Patel", email: "ravi@dream.dev", team: "web", title: "Owns the core", seat: "full", role: "approver", github: "ravi-patel" },
      { handle: "maya-chen", name: "Maya Chen", email: "maya@dream.dev", team: "web", title: "Team lead", seat: "full", role: "approver" },
    ],
  }),
);
writeFileSync(join(config, "org/policy.json"), JSON.stringify({ locks: {}, access: {}, grants: [], review: [{ approvals: 1 }, { owned_by: "@dream/web", approvals: 2 }, { independent: true }] }));
writeFileSync(join(config, "org/sso.json"), JSON.stringify({ issuer: idp.issuer, client_id: "teaide", groups_claim: "groups", roles: { "dream-approvers": "approver", "dream-builders": "builder", "dream-staff": "member" } }));
const layer = (text) => `
module Personal exposing (layer)

import Desktop exposing (Side(..), StatusShows(..))
import Layer


layer : Layer.Layer msg
layer =
    Layer.make "mine"
        (\\_ desktop ->
            Layer.addStatus { id = "mine", side = Leading, rank = 9, shows = Fact { icon = Nothing, text = "${text}", tip = "mine", run = Nothing } } desktop
        )
`;
mkdirSync(join(config, "workspace"), { recursive: true });
writeFileSync(join(config, "workspace/Personal.elm"), layer("Ravi's layer"));
mkdirSync(join(config, "people/maya-chen/workspace"), { recursive: true });
writeFileSync(join(config, "people/maya-chen/workspace/Personal.elm"), layer("Maya's layer"));
const secrets = join(project, ".teaide/team/secrets");
mkdirSync(secrets, { recursive: true, mode: 0o700 });
writeFileSync(join(secrets, "sso-client"), secret, { mode: 0o600 });
writeFileSync(join(secrets, "scim"), scim, { mode: 0o600 });

const log = join(project, ".teaide/log/events.jsonl");
const events = () => (existsSync(log) ? readFileSync(log, "utf8").split("\n").filter((line) => line.trim() !== "").map((line) => JSON.parse(line)) : []);
const kinds = (kind) => events().filter((event) => event.kind === kind).map((event) => event.payload);
const env = { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy", TEAIDE_CONFIG: config, TEAIDE_NAME: "Ravi Patel", TEAIDE_QUEUE_EVERY: "3", TEAIDE_TEAM_STORE: "file" };
const core = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"], env });
const ownerUrl = await new Promise((r) => createInterface({ input: core.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const origin = new URL(ownerUrl).origin;
process.on("uncaughtException", (error) => {
  console.error(error);
  stop(core);
  idp.close();
  process.exit(1);
});

const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const context = async (name) => {
  const opened = await browser.newContext({ viewport: { width: 1600, height: 1000 } });
  const page = await opened.newPage();
  page.on("pageerror", (e) => errors.push(`${name}: ${e}`));
  return page;
};
const shot = async (page, name) => shots && (await page.screenshot({ path: join(shots, `team-${name}.png`) }).catch(() => null));
const ravi = await context("ravi");
const maya = await context("maya");
const sam = await context("sam");
const queueText = (page) => page.evaluate(() => document.querySelector("#queue cds-modal-body")?.innerText ?? "");
const heading = (page) => page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "");
const footer = (page, text) => page.locator("#queue cds-modal-footer-button", { hasText: new RegExp(`^\\s*${text}\\s*$`) }).first();
const openQueue = async (page) => {
  if (!(await page.locator("#queue").count())) await page.locator(chrome.queue).click();
  await page.waitForSelector("#queue", { timeout: 10000 });
};
const closeQueue = async (page) => {
  await page.keyboard.press("Escape");
  await page.waitForSelector("#queue", { state: "detached", timeout: 5000 }).catch(() => null);
};
// The queue's filter strip shows only once the queue holds a GitHub item, and the external pull requests land on their
// own time (up to a minute after the start), so this waits for the switcher item itself, reopening the queue if it closed.
const filterTo = async (page, key) => {
  const item = page.locator(`#queue cds-content-switcher-item[data-filter="${key}"]`);
  await until(async () => {
    await openQueue(page);
    return (await item.count()) > 0;
  }, 60000);
  await item.click({ timeout: 10000 });
};
const status = (page) => page.evaluate(() => document.querySelector(".wb-status, .st-startbar")?.innerText ?? "");
const said = (page) => chrome.said(page);
const socket = (page, token, commands) =>
  page.evaluate(
    async ({ token, commands }) => {
      const ws = new WebSocket(`${location.origin.replace("http", "ws")}/ws?token=${token}`);
      const frames = [];
      const opened = await new Promise((resolve) => {
        ws.onopen = () => resolve(true);
        ws.onerror = () => resolve(false);
        ws.onclose = () => resolve(false);
      });
      if (!opened) return { opened: false, frames };
      ws.onmessage = (message) => frames.push(JSON.parse(message.data));
      await new Promise((r) => setTimeout(r, 300));
      for (const command of commands) ws.send(JSON.stringify(command));
      await new Promise((r) => setTimeout(r, 1200));
      ws.close();
      return { opened: true, frames: frames.filter((frame) => frame.reply).map((frame) => frame.reply) };
    },
    { token, commands },
  );
const problems = (answer) => answer.frames.filter((reply) => reply.kind === "problem").map((reply) => reply.payload.problem);

// The owner comes in with the launch token
await ravi.goto(chrome.address(ownerUrl));
await chrome.drawn(ravi);
check("the owner's invite button shows, since an approver invites", !!(await until(() => ravi.evaluate(() => document.querySelector("#people")?.shadowRoot?.querySelector(".invite:not([hidden])") !== null), 15000)));

// The owner invites Sam as a builder, with an expiry
const invite = async (name, role) => {
  await ravi.evaluate(() => document.querySelector("#people").shadowRoot.querySelector(".invite").click());
  await ravi.waitForSelector(".invite-modal", { timeout: 5000 });
  await ravi.locator(".invite-name input").fill(name);
  await ravi.evaluate((role) => (document.querySelector(".invite-role").value = role), role);
  await ravi.evaluate(() => (document.querySelector(".invite-hours").value = "24"));
  await ravi.locator(".invite-create").click();
  const link = await until(() => ravi.evaluate((name) => (document.querySelector(".invite-result")?.innerText.includes(name) ? document.querySelector(".invite-link")?.textContent.trim() : null), name), 8000);
  return link;
};
const samLink = await invite("Sam Okafor", "builder");
check("the owner mints Sam's link with a role", !!samLink && samLink.startsWith(`${origin}/?token=`), samLink ?? "");
check(
  "the invite is journaled with its person, role and expiry, never its secret",
  kinds("invite.issued").some((i) => i.person === "sam-okafor" && i.role.tag === "builder" && i.expires > Date.now() / 1000 + 20 * 3600 && i.expires < Date.now() / 1000 + 25 * 3600) &&
    !readFileSync(log, "utf8").includes(new URL(samLink ?? origin).searchParams.get("token") ?? "none"),
  JSON.stringify(kinds("invite.issued")),
);
check("the modal lists the live link with Revoke", !!(await until(() => ravi.evaluate(() => [...document.querySelectorAll(".invite-row")].some((row) => row.dataset.person === "sam-okafor" && row.innerText.includes("builder"))), 5000)));
const book = join(project, ".teaide/team/invites.json");
check("the invite book is 0600 and holds only the secret's digest", existsSync(book) && (statSync(book).mode & 0o777) === 0o600 && !readFileSync(book, "utf8").includes(new URL(samLink ?? origin).searchParams.get("token")?.split(".")[1] ?? "none"));
await ravi.locator(".invite-modal cds-modal-close-button").click();
await ravi.waitForSelector(".invite-modal", { state: "detached", timeout: 5000 }).catch(() => null);

// Maya signs in through the organization's identity provider
await maya.goto(`${origin}/sso/start`);
await maya.waitForSelector('.idp-person[data-email="maya@dream.dev"]', { timeout: 10000 });
check("SSO sends Maya to the provider with PKCE, state and nonce", /code_challenge=.*code_challenge_method=S256/.test(maya.url()) && /state=/.test(maya.url()) && /nonce=/.test(maya.url()), maya.url());
await maya.locator('.idp-person[data-email="maya@dream.dev"]').click();
await maya.waitForURL(/\/\?token=s[0-9a-f]+/, { timeout: 10000 });
await maya.goto(chrome.address(maya.url()));
await chrome.drawn(maya);
check(
  "Maya comes in as an approver from her groups, journaled as signed in through SSO",
  kinds("member.signed_in").some((m) => m.person === "maya-chen" && m.role.tag === "approver" && m.entry.tag === "sso" && m.entry.issuer === idp.issuer),
  JSON.stringify(kinds("member.signed_in")),
);
const visitor = await context("visitor");
await visitor.goto(`${origin}/sso/start`);
await visitor.locator('.idp-person[data-email="visitor@elsewhere.dev"]').click();
check("a person whose groups map to no role is refused at sign-in", !!(await until(() => visitor.evaluate(() => /Sign-in refused/.test(document.body.innerText) && /groups/.test(document.body.innerText)), 8000)));
await visitor.context().close();

// Sam opens his link
await sam.goto(chrome.address(samLink));
await chrome.drawn(sam);
check("Sam comes in by his link as a builder", kinds("member.signed_in").some((m) => m.person === "sam-okafor" && m.role.tag === "builder" && m.entry.tag === "invite"));
check("Sam is enrolled in the roster in a Full seat as a builder", JSON.parse(readFileSync(join(config, "org/people.json"), "utf8")).members.some((m) => m.handle === "sam-okafor" && m.role === "builder" && m.seat === "full"));

// Presence stays shared
const present = (page) => page.evaluate(() => document.querySelector("#people")?.shadowRoot?.querySelectorAll(".person").length ?? 0);
check("presence is shared: each of the three sees three people", !!(await until(async () => (await present(ravi)) === 3 && (await present(maya)) === 3 && (await present(sam)) === 3, 15000)), `${await present(ravi)} ${await present(maya)} ${await present(sam)}`);

// Each person's own desktop
if (chrome.packed) {
  check("Ravi's desktop applies his own layer", !!(await until(async () => (await status(ravi)).includes("Ravi's layer"), 60000)), await status(ravi));
  check("Maya's desktop applies her own layer and not Ravi's", !!(await until(async () => (await status(maya)).includes("Maya's layer") && !(await status(maya)).includes("Ravi's layer"), 90000)), await status(maya));
  check("Sam's desktop has neither person's layer", !!(await until(async () => (await status(sam)).length > 0, 20000)) && !(await status(sam)).includes("Ravi's layer") && !(await status(sam)).includes("Maya's layer"), await status(sam));
  check("Ravi's desktop never shows Maya's layer", !(await status(ravi)).includes("Maya's layer"));
  await shot(maya, "maya-desktop");
}

// A builder starts a goal; the journal says who asked
const composer = await chrome.composer(sam);
await composer.fill("Add a readiness probe");
await composer.press("Enter");
check("Sam, a builder, starts a goal and the journal names him as its asker", !!(await until(async () => kinds("goal.asked").some((g) => g.by === "sam-okafor" && g.goal !== "g90"), 15000)), JSON.stringify(kinds("goal.asked")));

// Sam reads the queue but cannot rule
await filterTo(sam, "teaide");
check(
  "Sam's queue shows the agent's diff without Accept, saying his role reads the queue",
  !!(await until(async () => /Add the \/health route/.test(await heading(sam)) && /reads the queue/.test(await queueText(sam)) && (await footer(sam, "Accept").count()) === 0, 15000)),
  await queueText(sam),
);
await closeQueue(sam);
const samToken = new URL(samLink).searchParams.get("token");
const samRules = await socket(sam, samToken, [
  { kind: "diff.accept", payload: { diff: "d90" } },
  { kind: "consent.answer", payload: { consent: "c1", grant: "once" } },
]);
check(
  "Sam's own socket gets typed refusals on Accept and on a consent card",
  problems(samRules).filter((p) => p.tag === "not_permitted" && p.role.tag === "builder").map((p) => p.right).join() === "rule,answer_consent",
  JSON.stringify(samRules.frames.map((f) => f.kind)),
);

// Two approvals for paths owned by @dream/web; the asker does not count
await filterTo(ravi, "teaide");
await until(async () => /Add the \/health route/.test(await heading(ravi)), 15000);
await footer(ravi, "Accept").click();
check(
  "Ravi's approval leaves the diff waiting: one of the two approvals the owned path needs",
  !!(await until(async () => /Approvals 1 of 2/.test(await queueText(ravi)) && /Ravi Patel \(approver, you\) approved/.test(await queueText(ravi)), 10000)) && kinds("diff.accepted").length === 0,
  await queueText(ravi),
);
await shot(ravi, "one-of-two");
await closeQueue(ravi);
await filterTo(maya, "teaide");
check("Maya's queue shows Ravi's ruling on the diff", !!(await until(async () => /Ravi Patel \(approver\) approved/.test(await queueText(maya)), 10000)), await queueText(maya));
await footer(maya, "Accept").click();
check("Maya's approval carries the diff out", !!(await until(async () => kinds("diff.accepted").some((d) => d.diff === "d90"), 10000)));
const ruled = kinds("review.ruled").filter((r) => r.item.tag === "diff" && r.item.diff === "d90");
const stood = kinds("review.stood").filter((r) => r.item.tag === "diff" && r.item.diff === "d90");
check(
  "the journal is the audit: who asked (Sam), which agent wrote it, who approved (Ravi then Maya, each an approver)",
  kinds("goal.asked").some((g) => g.goal === "g90" && g.by === "sam-okafor") &&
    events().some((e) => e.kind === "diff.staged" && e.payload.diff === "d90" && e.payload.author.value === "a90") &&
    ruled.map((r) => `${r.by}:${r.role.tag}:${r.verdict.tag}`).join() === "ravi-patel:approver:approve,maya-chen:approver:approve" &&
    stood.at(-1)?.standing.tag === "approved" && stood.at(-1)?.standing.by.join() === "maya-chen,ravi-patel" && stood[0]?.standing.tag === "waiting" && stood[0]?.standing.owners.join() === "",
  JSON.stringify({ ruled, stood }),
);
await closeQueue(maya);

// The review room (docs/design/DESIGN.md §13, The session): with three people present the Agents canvas is the Room.
// Its evidence card names the asker and calls each approver "not the author" only because the journal says Sam asked;
// it holds from a phone's width (the workbench arrangement, as a narrow pane gets it) to a desktop's, nothing runs off
// sideways, and the geometry probe finds no text cut or broken. Mira, who only commented on a line, is in the face row,
// each person in a warm colour of their own; the long line of the diff wraps; and her comment becomes an instruction to
// the agent in one click, first in the wheel's queue for Sam, who asked and holds the wheel. Asking for the room or the
// Stage by name places it. It holds at every width the session screens are drawn for, 320 px to 1440.
for (const [width, height] of [[320, 640], [390, 844], [768, 1024], [1024, 768], [1440, 900]]) {
  const seat = await browser.newContext({ viewport: { width, height } });
  const page = await seat.newPage();
  page.on("pageerror", (e) => errors.push(`room ${width}: ${e}`));
  const target = new URL(chrome.address(ownerUrl, { layout: "" }));
  if (width < 672) target.searchParams.set("arrangement", "workbench");
  await page.goto(target.toString());
  const card = '#canvas[data-view="room"] .w-evidence';
  const drew = !!(await until(() => page.evaluate((card) => /Sam Okafor/.test(document.querySelector(card)?.innerText ?? ""), card), 60000));
  check(`the Room at ${width}: three people present turn the Agents canvas into the review room, its card asked by Sam`, drew, await page.evaluate(() => document.querySelector("#canvas")?.dataset.view ?? "no canvas"));
  const told = await page.evaluate((card) => document.querySelector(card)?.innerText ?? "", card);
  check(
    `the Room at ${width}: Ravi and Maya are each "not the author", Sam never is, and the agent that wrote it is named`,
    /Ravi Patel, not the author/.test(told) && /Maya Chen, not the author/.test(told) && !/Sam Okafor, not the author/.test(told) && /Route \/health in the router/.test(told),
    told,
  );
  await page.evaluate(() => document.querySelectorAll("cds-actionable-notification, cds-toast-notification").forEach((toast) => (toast.style.display = "none")));
  const sideways = await page.evaluate(() => {
    const canvas = document.querySelector("#canvas");
    const past = [...canvas.querySelectorAll("*")].filter((node) => {
      const box = node.getBoundingClientRect();
      return box.width > 0 && node.checkVisibility() && !node.closest(".w-patch") && (box.right > innerWidth + 0.5 || box.left < -0.5);
    });
    return { page: document.documentElement.scrollWidth - document.documentElement.clientWidth, canvas: canvas.scrollWidth - canvas.clientWidth, past: past.slice(0, 3).map((node) => node.className || node.tagName) };
  });
  const faces = await page.evaluate(() => [...document.querySelectorAll("#canvas .w-faces .w-face")].map((face) => face.getAttribute("aria-label")).join(" / "));
  check(`the Room at ${width}: Mira, who only commented, is in the face row with what she did`, /Mira Sato · (commented|waiting to steer)$/m.test(faces.replaceAll(" / ", "\n")), faces);
  check(`the Room at ${width}: Sam's role reads "builder", as the roster has it`, /^Sam Okafor · builder\b/m.test(faces.replaceAll(" / ", "\n")), faces);
  const hues = await page.evaluate(() => [...document.querySelectorAll('#canvas .w-faces .w-face-mark[data-being="person"]')].map((mark) => mark.dataset.hue));
  check(`the Room at ${width}: every person in the face row has a warm colour of their own`, hues.length >= 3 && new Set(hues).size === hues.length, JSON.stringify(hues));
  check(`the Room at ${width}: the card says when it was asked as time ago`, /Asked\s+3\d min ago/.test(told), told);
  const clipped = await page.evaluate(() =>
    [...document.querySelectorAll("#canvas .w-patch-code")]
      .filter((code) => code.scrollWidth > code.clientWidth + 1 || code.getBoundingClientRect().right > code.closest(".w-patch").getBoundingClientRect().right + 0.5)
      .map((code) => code.innerText.slice(0, 40)),
  );
  check(`the Room at ${width}: no line of code is cut, the long one wraps inside its box`, clipped.length === 0, JSON.stringify(clipped));
  if (width < 600) await page.locator("#canvas cds-button, #canvas button").filter({ hasText: "Make it an instruction" }).first().click().catch(() => null);
  const instructed = await until(async () => kinds("wheel.interjected").find((said) => said.goal === "g90" && said.source.tag === "comment" && said.source.comment === "c90"), 15000);
  const queued = await until(() => page.evaluate(() => /Became an instruction to Route \/health in the router · 1st in the queue/.test(document.querySelector("#canvas")?.innerText ?? "") && /Answer 503/.test(document.querySelector("#canvas .w-wheel-queue")?.innerText ?? "")), 15000);
  check(
    `the Room at ${width}: Mira's comment becomes an instruction in one click, 1st in the wheel's queue for Sam to let in, journaled as Ravi's, who clicked, from her comment`,
    !!instructed && instructed.by.name === "Ravi Patel" && !!queued && kinds("wheel.let_in").length === 0 && /Ravi Patel · from Mira Sato's line comment/.test(await page.evaluate(() => document.querySelector("#canvas .w-wheel-queue")?.innerText ?? "")),
    JSON.stringify({ instructed, wheel: await page.evaluate(() => document.querySelector("#canvas .w-wheel")?.innerText ?? "no wheel") }),
  );
  check(`the Room at ${width}: nothing runs off sideways`, sideways.page <= 0 && sideways.canvas <= 0 && sideways.past.length === 0, JSON.stringify(sideways));
  const found = await page.evaluate(probe, { pane: "#canvas", inset: 16, top: 8 });
  const faults = [...found.words, ...found.clipped, ...found.sideways];
  check(`the Room at ${width}: no word breaks, nothing cut, no pane scrolled sideways (${found.texts} texts)`, found.panes > 0 && faults.length === 0, faults.slice(0, 4).join("; "));
  await shot(page, `room-${width}`);
  if (width === 1440)
    for (const [words, view, title] of [["open the review room", "room", "Review room"], ["покажи сцену", "agent", "Agents"]]) {
      await page.locator("#canvas .wb-composer-field").fill(words);
      await page.locator("#canvas .wb-composer-field").press("Enter");
      const placed = await until(async () => kinds("goal.arranged").some((arranged) => arranged.ops.some((op) => op.tag === "place" && op.view === view && op.dock.tag === "right")), 20000);
      const shown = await until(() => page.evaluate((title) => [...document.querySelectorAll('[data-region="right"] [data-view-drag]')].map((bar) => bar.getAttribute("label") ?? bar.textContent).join(" ").startsWith(title), title), 20000);
      check(`"${words}" summons the ${view === "room" ? "review room" : "Stage"} by name, with no model, into the right dock`, !!placed && !!shown, await page.evaluate(() => [...document.querySelectorAll('[data-region="right"] [data-view-drag]')].map((bar) => bar.getAttribute("label") ?? bar.textContent).join(" ").slice(0, 120) ?? "no right dock"));
    }
  await seat.close();
}

// The wheel goes to any member with the steer right, here or not: Sam, at the wheel, hands it to Mira, invited as a
// builder and not here yet; it waits in her name and says so until she arrives.
const miraLink = await invite("Mira Sato", "builder");
await ravi.locator(".invite-modal cds-modal-close-button").click();
await ravi.waitForSelector(".invite-modal", { state: "detached", timeout: 5000 }).catch(() => null);
const samRoom = await sam.context().newPage();
samRoom.on("pageerror", (e) => errors.push(`sam room: ${e}`));
await samRoom.setViewportSize({ width: 1440, height: 900 });
await samRoom.goto(chrome.address(samLink, { layout: "" }));
const handOver = samRoom.locator("#canvas cds-button, #canvas button").filter({ hasText: "Hand over to Mira Sato" }).first();
check("Sam, at the wheel, is offered to hand it to Mira, who is not here", !!(await until(() => handOver.isVisible(), 60000)), await samRoom.evaluate(() => document.querySelector("#canvas .w-wheel")?.innerText ?? "no wheel"));
await handOver.click().catch(() => null);
const wheelText = () => samRoom.evaluate(() => document.querySelector("#canvas .w-wheel")?.innerText ?? "");
check(
  "the wheel is handed to Mira while she is away, journaled, and waits in her name",
  !!(await until(async () => kinds("wheel.handed").some((handed) => handed.goal === "g90" && handed.holder.person === "mira-sato" && handed.by.person === "sam-okafor") && /The wheel waits for Mira Sato, who is not here yet/.test(await wheelText()), 15000)),
  await wheelText(),
);
const mira = await context("mira");
await mira.goto(chrome.address(miraLink));
await chrome.drawn(mira);
check("once Mira arrives the wheel is hers, here", !!(await until(async () => /Mira Sato has the wheel/.test(await wheelText()), 20000)), await wheelText());
await samRoom.close();

// Opening by words: what Mira opens by words opens only in her own shells, until she shares it.
const hasNotes = (page) =>
  page.evaluate(() => !!document.querySelector('#code .code-editor[data-path="NOTES.md"], #code-tabs cds-tab[value="NOTES.md"]') || /NOTES\.md$/.test(document.querySelector("#code-tabs")?.getAttribute("value") ?? ""));
const miraComposer = await chrome.composer(mira);
await miraComposer.fill("open NOTES.md");
await miraComposer.press("Enter");
const opened = await until(async () => kinds("goal.arranged").find((arranged) => arranged.audience?.tag === "speaker" && arranged.audience.by.person === "mira-sato" && arranged.ops.some((op) => op.tag === "open" && op.ref === "teaide:file/NOTES.md")), 20000);
check("“open NOTES.md” is journaled as Mira's words, for her shells", !!opened, JSON.stringify(kinds("goal.arranged").map((arranged) => arranged.audience)));
check("Mira's shell opens NOTES.md", !!(await until(() => hasNotes(mira), 15000)));
await new Promise((r) => setTimeout(r, 2000));
check("Ravi's and Sam's shells do not", !(await hasNotes(ravi)) && !(await hasNotes(sam)));
await mira.locator(chrome.composerSelector).fill("покажи всем");
await mira.locator(chrome.composerSelector).press("Enter");
const shared = await until(async () => kinds("goal.arranged").find((arranged) => arranged.audience?.tag === "everyone" && arranged.audience.by.person === "mira-sato" && arranged.ops.some((op) => op.tag === "open" && op.ref === "teaide:file/NOTES.md")), 20000);
check("“покажи всем” shares it: journaled as Mira's, for everyone", !!shared, JSON.stringify(kinds("goal.arranged").map((arranged) => arranged.audience)));
check("now Ravi's and Sam's shells open NOTES.md too", !!(await until(async () => (await hasNotes(ravi)) && (await hasNotes(sam)), 15000)));
await shot(mira, "mira-opened");

// An external pull request, ruled by Maya from her own session under her own GitHub identity
check("the external pull requests land in the shared queue", !!(await until(async () => kinds("pull.landed").some((p) => p.snapshot.number === 103), 60000)));
await filterTo(maya, "codex");
await until(async () => /^#103 /.test(await heading(maya)), 10000);
await footer(maya, "Approve").click();
check("Approve without her own GitHub is refused with a clear reason, and nothing is written", !!(await until(async () => /Connect your own GitHub first/.test(await said(maya)), 10000)) && kinds("pull.ruled").length === 0, await said(maya));
await openQueue(maya);
await maya.locator("#queue .queue-github input").first().fill("demo_maya-chen");
await maya.locator("#queue .queue-github input").first().press("Enter");
check("Maya connects her own GitHub", !!(await until(async () => /connected as maya-chen/.test(await said(maya)) && kinds("github.connected").some((g) => g.person === "maya-chen" && g.login === "maya-chen"), 15000)), await said(maya));
const tokenFile = join(secrets, "github-maya-chen");
check("her token is kept in a 0600 file of the vault, never in the journal", existsSync(tokenFile) && (statSync(tokenFile).mode & 0o777) === 0o600 && !readFileSync(log, "utf8").includes("demo_maya-chen"));
await filterTo(maya, "codex");
await until(async () => /^#103 /.test(await heading(maya)), 10000);
await footer(maya, "Approve").click();
const asked = await until(async () => /^Allow github\.pull_request_review_write\?/.test(await heading(maya)), 30000);
check("Maya's ruling asks the consent card in her own session", !!asked, await heading(maya));
if (asked) await footer(maya, "Allow once").click();
const written = await until(async () => kinds("pull.ruled").find((p) => p.by === "maya-chen"), 30000);
check("GitHub took the review from Maya's own identity, not the owner's", !!written && written.review === "APPROVED by maya-chen", JSON.stringify(written));
check(
  "the journal says Maya ruled the pull request, as an approver",
  kinds("pull.ruled").some((p) => p.by === "maya-chen" && p.ruling.tag === "approve") && kinds("review.ruled").some((r) => r.item.tag === "pull" && r.by === "maya-chen" && r.role.tag === "approver"),
);
await shot(maya, "pull-ruled");
await closeQueue(maya);

// A guest reads: typed refusals on Accept and on starting a goal
const guestLink = await invite("Lena Fischer", "guest");
await ravi.locator(".invite-modal cds-modal-close-button").click();
const guest = await socket(ravi, new URL(guestLink).searchParams.get("token"), [
  { kind: "input.submit", payload: { text: "Delete everything" } },
  { kind: "diff.accept", payload: { diff: "d90" } },
  { kind: "file.list", payload: { query: "router" } },
]);
check(
  "a guest is admitted as a guest, may read, and gets typed refusals on starting a goal and on Accept",
  guest.frames.some((f) => f.kind === "member.admitted" && f.payload.role.tag === "guest" && f.payload.seat.tag === "guest") &&
    problems(guest).map((p) => `${p.tag}:${p.right}`).join() === "not_permitted:start_goal,not_permitted:rule" &&
    guest.frames.some((f) => f.kind === "file.listed"),
  JSON.stringify(guest.frames.map((f) => f.kind)),
);

// Revoking Sam's link ends his session, and the link never admits again
await ravi.evaluate(() => document.querySelector("#people").shadowRoot.querySelector(".invite").click());
await ravi.waitForSelector('.invite-row[data-person="sam-okafor"] .invite-revoke', { timeout: 5000 });
await ravi.locator('.invite-row[data-person="sam-okafor"] .invite-revoke').click();
check("the revocation is journaled with who revoked", !!(await until(async () => kinds("invite.revoked").some((r) => r.by === "ravi-patel"), 8000)));
await ravi.locator(".invite-modal cds-modal-close-button").click();
const lostWords = /lost|нет связи|not connected|offline|reconnect/i;
check("Sam's open session loses the core", !!(await until(async () => lostWords.test(await chrome.connectionSays(sam).catch(() => "")), 15000)), await chrome.connectionSays(sam).catch(() => ""));
check("Sam's revoked link opens no socket", !(await socket(ravi, samToken, [])).opened);

// SCIM deprovisions Maya: her sockets close, her session and SSO never admit her again
const mayaToken = new URL(maya.url()).searchParams.get("token");
const gone = await idp.deprovision({ core: origin, token: scim, email: "maya@dream.dev" });
check("the provider deprovisions Maya over SCIM", gone.found && gone.status === 200 && gone.user.active === false, JSON.stringify(gone));
check("the roster marks her departed and the journal says by SCIM", JSON.parse(readFileSync(join(config, "org/people.json"), "utf8")).members.some((m) => m.handle === "maya-chen" && m.active === false) && kinds("member.departed").some((m) => m.person === "maya-chen" && m.by === "scim"));
check("Maya's open session loses the core", !!(await until(async () => lostWords.test(await chrome.connectionSays(maya).catch(() => "")), 15000)));
check("her session token opens no socket", !(await socket(ravi, mayaToken, [])).opened);
const again = await context("maya-again");
await again.goto(`${origin}/sso/start`);
await again.locator('.idp-person[data-email="maya@dream.dev"]').click();
check("signing in again is refused: deprovisioned", !!(await until(() => again.evaluate(() => /deprovisioned/.test(document.body.innerText)), 8000)));
const wrongScim = await fetch(`${origin}/scim/v2/Users`, { headers: { Authorization: "Bearer wrong" } });
check("SCIM without the bearer token is refused", wrongScim.status === 401);

check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
await browser.close();
stop(core);
idp.close();
const failed = results.filter((r) => !r.ok).length;
console.log(`${results.length - failed}/${results.length} passed`);
process.exit(failed === 0 ? 0 : 1);
