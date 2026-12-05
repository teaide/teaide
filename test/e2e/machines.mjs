// A machine over ssh as part of the OS (docs/collaboration.md, "Machines"): words with no model ask which machine,
// proposing the aliases of the person's ssh config and "another…"; on a phone at 390 and 320 the person picks
// "another…" by touch and by keyboard and gets the connect form with the host field to type in; at 1440 they pick
// "work" on the question card and allow it; its folder is mounted as /<alias>; an agent's grep reaches it as one
// Search; the link is cut; the card and the agent's step line say offline; the link comes back, and a commit to the
// machine's folder sent while the link is cut at a random moment lands whole or not at all (R-T180).
// The transport is fixtures/fake-ssh.mjs and HOME is a scratch folder with its own ~/.ssh: the person's real ssh is
// never read. The model is a recorded script. Usage: node machines.mjs [build dir].
import { chromium } from "playwright-core";
import { execFileSync, spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { connect } from "node:net";
import fc from "fast-check";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { address, builtinOnly } from "./chrome.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const teaide = join(build, "core/bin/main.exe");
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (probe, timeout = 30000, every = 300) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await sleep(every);
  }
};

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-machines-")));
const home = join(scratch, "home");
mkdirSync(join(home, ".ssh"), { recursive: true });
writeFileSync(
  join(home, ".ssh/config"),
  [
    "IdentityFile ~/.ssh/id_everywhere",
    "Host work",
    "  HostName 10.9.8.7",
    "  User dev",
    "  IdentityFile ~/.ssh/id_work",
    "Host build-box",
    "  HostName build.lan",
    "  ProxyJump work",
    "  CertificateFile ~/.ssh/build-cert.pub",
    "Host *.corp",
    "  User nobody",
    "",
  ].join("\n"),
);
writeFileSync(join(home, ".ssh/known_hosts"), ["10.9.8.7 ssh-ed25519 AAAAC3NzaFixture", "|1|aGFzaGVk|c2VjcmV0 ssh-ed25519 AAAAC3NzaHashed", ""].join("\n"));
mkdirSync(join(home, "notes"));
writeFileSync(join(home, "notes/needle.txt"), "the needle is here\n");
const down = join(scratch, "ssh-down");
const fakeSsh = join(here, "fixtures/fake-ssh.mjs");
chmodSync(fakeSsh, 0o755);
const env = { ...process.env, HOME: home, TEAIDE_HOME: join(scratch, "local"), TEAIDE_SSH: fakeSsh, TEAIDE_FAKE_SSH_DOWN: down, TEAIDE_NAME: "Dev", TEAIDE_TRUST: "yes" };

const project = join(scratch, "project");
mkdirSync(project);
const identity = { GIT_AUTHOR_NAME: "Dev", GIT_AUTHOR_EMAIL: "dev@example.com", GIT_COMMITTER_NAME: "Dev", GIT_COMMITTER_EMAIL: "dev@example.com" };
const git = (...args) => execFileSync("git", ["-C", project, ...args], { env: { ...process.env, ...identity }, encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
writeFileSync(join(project, "README.md"), "# Local\n");
git("add", "-A");
git("commit", "-qm", "Start");
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
const program = (body) => ["```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", ...body, "```"];
const grep = ["    grepIn work { pattern = \"needle\", glob = \"**\" }", "        |> map (\\found -> String.join \",\" (List.map .path found))", '        |> onError (\\_ -> succeed "work offline")'];
const goal = (key, said) => ({
  goal: key,
  planner: [
    { reply: ["Looking on the work machine.", "", ...program(grep)], input: 600, output: 50 },
    { reply: ["One report.", "", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Report", brief: `Say ${said}` }] }), "```"], input: 700, output: 40 },
  ],
  parts: [{ part: said, turns: [{ reply: [`${said}.`], input: 800, output: 20 }] }],
});
mkdirSync(join(project, ".teaide"));
writeFileSync(
  join(project, ".teaide/turns.json"),
  JSON.stringify({ goals: [goal("Find the needle", "where the needle is"), goal("Look for the haystack", "that work is offline")], questions: [], threads: [], widgets: [] }),
);
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(project, ".teaide/turns.json") }));

const cli = (args) => {
  const ran = spawnSync(teaide, args, { env, encoding: "utf8", timeout: 180000 });
  let json = null;
  try {
    json = JSON.parse(ran.stdout);
  } catch {}
  return { status: ran.status, out: ran.stdout, err: ran.stderr, json };
};
process.on("exit", () => {
  spawnSync(teaide, ["daemon", "stop"], { env, timeout: 10000 });
  spawnSync(teaide, ["daemon", "stop"], { env: { ...env, TEAIDE_HOME: join(home, ".teaide") }, timeout: 10000 });
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const opened = cli(["open", project, "--json"]);
const url = opened.json?.project?.url ?? "";
check("the project opens through the daemon", /^http:\/\/127\.0\.0\.1:\d+\/\?token=/.test(url), `${opened.status} ${opened.out} ${opened.err}`);
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
await page.goto(builtinOnly(url), { timeout: 120000 });
await until(() => page.evaluate(() => document.querySelectorAll("cds-side-nav-link").length >= 3), 60000);
const wire = (frame) =>
  page.evaluate(async (frame) => {
    const token = new URL(location.href).searchParams.get("token");
    const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
    await new Promise((opened, failed) => ((socket.onopen = opened), (socket.onerror = failed)));
    if (frame.kind !== "tool.call") {
      socket.send(JSON.stringify(frame));
      await new Promise((r) => setTimeout(r, 300));
      socket.close();
      return null;
    }
    const reply = new Promise((answered) => {
      socket.onmessage = (message) => {
        const got = JSON.parse(message.data);
        if (got.reply && (got.reply.kind === "tool.answered" || got.reply.kind === "tool.refused") && got.reply.payload.call === frame.payload.call) answered(got.reply);
      };
    });
    socket.send(JSON.stringify(frame));
    const answer = await reply;
    socket.close();
    return answer.kind === "tool.answered" ? answer.payload.result : { refused: answer.payload.problem };
  }, frame);
const tool = (integration, name, args = {}) => wire({ kind: "tool.call", payload: { call: `m-${Math.random().toString(16).slice(2)}`, integration, tool: name, arguments: args } });
const events = () => readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line));
const machine = async () => ((await tool("machines", "list"))?.machines ?? []).find((m) => m.alias === "work");

// 1. Words, with no model: which machine? The person's ssh aliases are the options; "work" is picked and allowed.
const known = (await tool("machines", "known"))?.known ?? [];
const proposed = JSON.stringify(known);
check("machines.known proposes the ssh config's aliases with their hosts, never a pattern", known.some((p) => p.alias === "work") && known.some((p) => p.alias === "build-box" && p.jump === "work") && !/corp/.test(proposed), proposed);
check("and never a key path, a certificate or a hashed host", !/id_|cert|\.ssh|aGFzaGVk|AAAA/.test(proposed), proposed);
const said = "подключи меня по ssh";
const asking = async (start) => {
  const before = events().filter((e) => e.kind === "decision.asked").length;
  await start();
  return until(async () => events().filter((e) => e.kind === "decision.asked")[before], 60000, 500);
};
const answered = (asked) => until(async () => events().find((e) => e.kind === "decision.answered" && e.payload.decision === asked?.payload?.decision)?.payload?.choice, 15000);
const focusedId = (person) => person.evaluate(() => document.activeElement?.id ?? "");
for (const [width, by] of [
  [390, "touch"],
  [320, "keyboard"],
]) {
  const phone = await (await browser.newContext({ viewport: { width, height: 760 }, hasTouch: true, isMobile: true })).newPage();
  phone.on("pageerror", (e) => errors.push(`${width}: ${e}`));
  await phone.goto(address(url, { layout: "" }), { timeout: 120000 });
  await phone.locator("#mobile-compose").first().waitFor({ timeout: 60000 });
  const asked = await asking(async () => {
    await phone.locator("#mobile-compose").first().tap();
    await phone.locator('[data-name="mobile-draft"] textarea').fill(said);
    await phone.locator("#mobile-submit").tap();
  });
  await phone.locator("#mobile-inbox").first().tap();
  await phone.locator(`#mobile-inbox-list .mobile-row[data-key="decision:${asked?.payload?.decision}"]`).tap();
  const choices = phone.locator("#mobile-choices cds-button");
  await choices.first().waitFor({ timeout: 15000 });
  const drawn = await choices.evaluateAll((buttons) => buttons.map((button) => ({ text: button.textContent.trim(), box: button.getBoundingClientRect().toJSON() })));
  check(
    `at ${width} the question card lists work, build-box and another…, each whole on screen and at least 44 px tall`,
    ["work", "build-box", "another…"].every((name) => drawn.some((choice) => choice.text.startsWith(name))) && drawn.every(({ box }) => box.left >= 0 && box.right <= width && box.height >= 44),
    JSON.stringify(drawn),
  );
  if (by === "touch") await choices.filter({ hasText: "another…" }).tap();
  else {
    await choices.first().focus();
    await phone.keyboard.press("Tab");
    await phone.keyboard.press("Tab");
    const reached = await phone.evaluate(() => document.activeElement?.textContent?.trim() ?? "");
    check(`at ${width} Tab moves through the choices to another…`, reached === "another…", reached);
    await phone.keyboard.press("Enter");
  }
  check(`at ${width} picking another… by ${by} answers the question with it`, (await answered(asked)) === "another…");
  check(
    `at ${width} another… opens the connect form with its host field focused`,
    !!(await until(async () => (await phone.evaluate(() => document.querySelector("#mobile-place")?.dataset.screen ?? "")) === "#/machines" && (await focusedId(phone)) === "hosts-target", 15000)),
    `${await phone.evaluate(() => document.querySelector("#mobile-place")?.dataset.screen ?? "")} focus ${await focusedId(phone)}`,
  );
  await phone.keyboard.type("dev@10.9.8.7");
  check(`at ${width} the form takes the typed host`, (await phone.evaluate(() => document.querySelector("#hosts-target")?.value ?? "")) === "dev@10.9.8.7");
  check(`at ${width} the form never scrolls sideways`, await phone.evaluate(() => [document.scrollingElement, ...document.querySelectorAll(".place")].every((element) => element.scrollWidth <= element.clientWidth + 1)));
  await phone.close();
}
const desk = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
desk.on("pageerror", (e) => errors.push(`1440: ${e}`));
await desk.goto(address(url, { layout: "" }), { timeout: 120000 });
await desk.locator("#start-prompt, #pack-composer").first().waitFor({ timeout: 60000 });
const asked = await asking(async () => {
  const box = desk.locator("#start-prompt, #pack-composer").first();
  await box.fill(said);
  await box.press("Enter");
});
const options = asked?.payload?.options ?? [];
check("the question card proposes the fixture's aliases and another…", options.some((o) => /^work\b/.test(o)) && options.some((o) => /^build-box\b/.test(o)) && options.includes("another…"), JSON.stringify(asked));
const rulings = desk.locator(".wb-ruling[data-ruling]");
await desk.locator('.wb-ruling[data-ruling="another…"]').waitFor({ timeout: 15000 });
await rulings.filter({ hasText: /^work\b/ }).focus();
await desk.keyboard.press("Tab");
check("at 1440 Tab moves from work to build-box on the card", /^build-box/.test(await desk.evaluate(() => document.activeElement?.textContent?.trim() ?? "")));
await rulings.filter({ hasText: /^work\b/ }).click();
check("at 1440 clicking work answers the question with it", /^work\b/.test((await answered(asked)) ?? ""));
const consent = await until(async () => events().find((e) => e.kind === "consent.asked"), 30000);
check("connecting waits for the person's consent, naming the host, the folder and what agents may do", /work/.test(JSON.stringify(consent)) && /read/.test(JSON.stringify(consent)), JSON.stringify(consent).slice(0, 400));
await desk.locator('.wb-ruling[data-ruling="Allow once"]').first().click({ timeout: 15000 });
check("allowing once on the card answers the consent", !!(await until(async () => events().find((e) => e.kind === "consent.answered" && e.payload.consent === consent?.payload?.consent), 15000)));
const connected = await until(async () => {
  const found = await machine();
  return found?.state === "connected" ? found : null;
}, 180000, 1000);
check("work is connected and its home folder mounted as /work", connected?.mount === "/work", JSON.stringify(await machine()));
const finished = await until(async () => events().find((e) => e.kind === "agent.finished" && /Connected to work/.test(e.payload.summary)), 30000);
check("the agent's reply says what is mounted and that keys stay with ssh", /mounted as \/work/.test(finished?.payload?.summary ?? "") && /keys/.test(finished?.payload?.summary ?? ""), JSON.stringify(finished));
check("the journal says the machine connected", events().some((e) => e.kind === "machine.connected" && e.payload.mount === "/work"));

// 2. An agent's grep goes through the mount as one Search on the remote daemon.
await tool("agents", "start_goal", { text: "Find the needle on work" });
const journal = () =>
  readdirSync(join(project, ".teaide/log/agents"))
    .map((file) => readFileSync(join(project, ".teaide/log/agents", file), "utf8"))
    .join("\n");
const searched = await until(async () => (/notes\/needle\.txt/.test(journal()) ? journal() : null), 120000, 1000);
check("an agent's grep of /work found notes/needle.txt on the machine", !!searched, journal().slice(-800));
check("the grep reached the remote daemon as exactly one Search", (await machine())?.asked?.search === 1, JSON.stringify(await machine()));

// 3. The link is cut: the card says offline, and so does the next agent's step line.
const cut = () => {
  writeFileSync(down, "");
  return spawnSync("pgrep", ["-f", "--", "-M -N -S"], { encoding: "utf8" })
    .stdout.trim()
    .split("\n")
    .filter((pid) => pid && spawnSync("ps", ["-ww", "-o", "command=", "-p", pid], { encoding: "utf8" }).stdout.trim().endsWith("-- work"))
    .map((pid) => (process.kill(Number(pid), "SIGKILL"), pid));
};
const killed = cut();
check("the ssh link to work was cut", killed.length > 0, "no ssh master found");
const offline = await until(async () => {
  const found = await machine();
  return found?.state === "offline" ? found : null;
}, 60000, 1000);
check("machines.list says work is offline, in plain words", !!offline && /down|reconnect|refused|reach/i.test(offline.why ?? ""), JSON.stringify(await machine()));
await page.evaluate(() => [...document.querySelectorAll("cds-side-nav-link")].find((link) => /Projects/.test(link.textContent))?.click());
await until(() => page.evaluate(() => [...document.querySelectorAll('#hosts-tree cds-tree-node[data-kind="host"]')].some((n) => /^work/.test(n.getAttribute("label") ?? ""))), 15000);
await page.evaluate(() => [...document.querySelectorAll('#hosts-tree cds-tree-node[data-kind="host"]')].find((n) => /^work/.test(n.getAttribute("label") ?? ""))?.click());
check(
  "the machine's card shows it offline, with why",
  !!(await until(() => page.evaluate(() => document.querySelector("#machine-card")?.getAttribute("data-state") === "offline" && /offline: /.test(document.querySelector("#machine-state")?.innerText ?? "")), 15000)),
  await page.evaluate(() => document.querySelector("#hosts-detail, #machine-card")?.innerText ?? document.body.innerText.slice(0, 400)),
);
await tool("agents", "start_goal", { text: "Look for the haystack on work" });
const stepped = await until(async () => events().find((e) => e.kind === "agent.step" && /^offline: \/work: /.test(e.payload.description)), 60000);
check("the next agent's step line says /work is offline", !!stepped, JSON.stringify(events().filter((e) => e.kind === "agent.step").map((e) => e.payload.description)));
check("no page errors", errors.length === 0, errors.join("; "));

// 4. The link comes back. A commit to work's folder, with the link cut at a random moment while it travels, lands whole
// or not at all: it is one request the remote daemon applies by renaming temporary files, never file by file.
rmSync(down, { force: true });
const back = await until(async () => {
  const found = await machine();
  return found?.state === "connected" ? found : null;
}, 60000, 500);
check("work is connected again once the link comes back", !!back, JSON.stringify(await machine()));
const localHome = join(scratch, "local");
const near = join(localHome, "run");
const socket = join(near.length <= 70 ? near : `/tmp/teaide-${process.getuid()}-${createHash("sha256").update(localHome).digest("hex").slice(0, 12)}`, "daemon.sock");
const daemon = (envelope) =>
  new Promise((answered, failed) => {
    const link = connect(socket);
    let buffer = "";
    link.on("connect", () => link.write(JSON.stringify(envelope) + "\n"));
    link.on("data", (data) => {
      buffer += data;
      const line = buffer.split("\n").find((l) => l.trim() && JSON.parse(l).id === envelope.id);
      if (line) {
        link.end();
        answered(JSON.parse(line));
      }
    });
    link.on("error", failed);
  });
let round = 0;
let broken = "";
await fc
  .assert(
    fc.asyncProperty(
      fc.uniqueArray(fc.constantFrom("a.txt", "lib/b.ml", "lib/deep/c.ml", "d.txt"), { minLength: 2, maxLength: 4 }),
      fc.integer({ min: 0, max: 40 }),
      async (files, delay) => {
        round += 1;
        const folder = `landed/${round}`;
        for (const file of files) {
          mkdirSync(dirname(join(home, folder, file)), { recursive: true });
          writeFileSync(join(home, folder, file), `old ${file}`);
        }
        const asked = daemon({
          id: "1",
          host: back?.host ?? "work",
          op: "files",
          folder: "~",
          asked: { op: "commit", written: files.map((file) => ({ path: `${folder}/${file}`, text: `new ${file} ${round}` })) },
        });
        await sleep(delay);
        cut();
        await sleep(300);
        rmSync(down, { force: true });
        const answer = await Promise.race([asked, sleep(60000).then(() => ({ timeout: true }))]);
        await until(async () => (await machine())?.state === "connected", 60000, 500);
        const now = files.map((file) => readFileSync(join(home, folder, file), "utf8"));
        const whole = now.every((text, at) => text === `new ${files[at]} ${round}`);
        const none = now.every((text, at) => text === `old ${files[at]}`);
        const stray = readdirSync(join(home, folder), { recursive: true }).filter((name) => /\.teaide-(commit|was)$/.test(String(name)));
        const ok = (whole || none) && (!(answer.ok && "done" in answer.ok) || whole) && stray.length === 0;
        if (!ok) broken = JSON.stringify({ files, delay, answer, now, stray });
        return ok;
      },
    ),
    { numRuns: 4 },
  )
  .catch(() => {});
check("a commit cut midway by a dropped link left work's files all new or all old, never half", broken === "", broken);

await browser.close();
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
