// D60 and D61 on replay, on a plain repository with no widgets/ folder and no model set up: "show integrations" and
// "покажи интеграции" open the Integrations surface from the start prompt, from a chat's composer and from the start
// screen with no project; every integration says where it stands (replay or live, running, restarting with why); a
// server that fails leaves the others' modules alone; a secret typed into the shell's own field goes to the Keychain
// (an in-process one here, TEAIDE_KEYCHAIN=memory) and starts that integration live, and no written log, journal,
// console line or frame the core sends holds it. Then the panel's geometry at dock widths 180, 240, 320 and 480 px:
// nothing overflows the panel, no two text boxes overlap, and no line breaks inside a word. A widget that reads the failing
// server says so on the phone's Widgets page at 390, 768 and 1440 px, in plain words and with what happens next (D72),
// checked with geometry-probe.mjs.
// Usage: node integrations-reach.mjs [build dir] [shots dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, readdirSync, statSync, existsSync, realpathSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { probe as geometryProbe } from "./geometry-probe.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
if (shots) mkdirSync(shots, { recursive: true });
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-integrations-reach-")));
const home = join(scratch, "home");
const project = join(scratch, "plain");
mkdirSync(home);
mkdirSync(project);
const secret = `reach-${process.pid}-${Date.now().toString(36)}-q7Zk`;
const env = { ...process.env, TEAIDE_KEYCHAIN: "memory", TEAIDE_HOME: home, GIT_CEILING_DIRECTORIES: scratch };
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8", env }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# A plain project\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
const mcp = join(build, "integrations/teaide_mcp.exe");
const stdio = (command, args) => ({ transport: "stdio", command, args });
writeFileSync(
  join(project, ".teaide/integrations.json"),
  JSON.stringify({
    integrations: [
      ...JSON.parse(execFileSync(mcp, ["catalog"], { encoding: "utf8" })).integrations.filter((entry) => ["workspace", "git"].includes(entry.name)),
      { name: "broken", title: "Broken", category: "Test", use: "demo", demo: stdio("/bin/sh", ["-c", "echo the token is missing >&2; exit 2"]), needs: [] },
      {
        name: "notes",
        title: "Notes",
        category: "Test",
        use: "demo",
        demo: stdio(mcp, ["workspace"]),
        live: stdio("/bin/sh", ["-c", `test -n "$NOTES_TOKEN" || { echo NOTES_TOKEN is empty >&2; exit 3; }; echo "started with $NOTES_TOKEN" >&2; exec ${mcp} workspace`]),
        needs: ["NOTES_TOKEN"],
      },
      { name: "slack", title: "Slack", category: "Chat", use: "demo", demo: stdio(mcp, ["slack"]), needs: ["SLACK_BOT_TOKEN"] },
    ],
  }),
);

mkdirSync(join(process.env.TEAIDE_CONFIG, "widgets"), { recursive: true });
writeFileSync(
  join(process.env.TEAIDE_CONFIG, "widgets/BrokenNews.elm"),
  [
    "module BrokenNews exposing (main)",
    "",
    "import Json.Decode",
    "import Live",
    "import Widget",
    "",
    "",
    "main : Live.Program String Json.Decode.Value (Widget.Widget Json.Decode.Value)",
    "main =",
    "    Live.program",
    '        { init = ( "Waiting for the news", Cmd.none )',
    '        , update = \\_ _ -> ( "The news came", Cmd.none )',
    "        , view = Widget.text",
    '        , subscriptions = \\_ -> Live.listen "mcp:broken/news" identity',
    "        }",
    "",
  ].join("\n"),
);

const events = (folder) =>
  existsSync(join(folder, ".teaide/log/events.jsonl"))
    ? readFileSync(join(folder, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const said = [];
const core = (args) => {
  const child = start(join(build, "core/bin/main.exe"), [...args, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { env, stdio: ["ignore", "pipe", "pipe"] });
  child.stderr.on("data", (chunk) => said.push(String(chunk)));
  return new Promise((found) =>
    createInterface({ input: child.stdout }).on("line", (line) => {
      said.push(line);
      if (line.startsWith("TeaIDE: ")) found(line.slice("TeaIDE: ".length));
    }),
  );
};
process.on("exit", () => {
  try {
    execFileSync(join(build, "core/bin/main.exe"), ["daemon", "stop"], { env, stdio: "ignore", timeout: 30000 });
  } catch {}
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const browser = await chromium.launch({ channel: "chrome", headless: true });
const consoled = [];
const received = [];
const opened = async (url, viewport = { width: 1440, height: 900 }) => {
  const context = await browser.newContext({ viewport });
  const page = await context.newPage();
  page.on("console", (message) => consoled.push(message.text()));
  page.on("pageerror", (error) => consoled.push(String(error)));
  page.on("websocket", (socket) => socket.on("framereceived", (frame) => received.push(String(frame.payload))));
  const target = new URL(url);
  target.searchParams.set("workspace", "classic-ide");
  target.searchParams.set("theme", "g100");
  await page.goto(target.toString());
  return page;
};
const settled = (page, fn, arg, timeout = 20000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shot = async (page, name) => shots && page.screenshot({ path: join(shots, `${name}.png`) });
const shown = () => {
  const view = document.querySelector('[data-view="integrations"]');
  return !!view && view.getBoundingClientRect().width > 100 && !!view.querySelector("cds-table");
};
// One category in the filter, then one integration picked by its row's radio: its detail draws beside the table
const pick = async (page, category, name) => {
  await page.evaluate((category) => {
    // What the picked integration's column shows, its components' shadow text (labels, notifications) included
    const said = (node) => [...node.childNodes, ...(node.shadowRoot?.childNodes ?? [])].map((child) => (child.nodeType === Node.TEXT_NODE ? child.textContent : child.nodeType === Node.ELEMENT_NODE ? said(child) : "")).join(" ");
    window.detailOf = (title) => {
      const column = [...document.querySelectorAll('[data-view="integrations"] h3')].find((heading) => heading.textContent.trim() === title)?.closest(".ui-grid")?.closest(".cds--css-grid-column");
      return column ? said(column).replace(/\s+/g, " ") : "";
    };
    window.integrationRow = (name) => [...document.querySelectorAll('[data-view="integrations"] cds-table[is-selectable] cds-table-row')].find((each) => each.dataset.key === name.toLowerCase());
    document.querySelector('[data-view="integrations"] cds-dropdown')?.dispatchEvent(new CustomEvent("cds-dropdown-selected", { bubbles: true, composed: true, detail: { item: { value: category } } }));
  }, category);
  await settled(page, (name) => !!window.integrationRow(name)?.shadowRoot?.querySelector("cds-radio-button"), name);
  await page.evaluate((name) => window.integrationRow(name)?.shadowRoot?.querySelector("cds-radio-button")?.shadowRoot?.querySelector("input")?.click(), name);
};

try {
  const url = await core([project]);
  const page = await opened(url);

  // D60: the start prompt, with no model set up
  await page.waitForSelector("#start-prompt", { timeout: 60000 }).catch(async (error) => {
    await page.screenshot({ path: join(shots ?? scratch, "no-start-prompt.png") });
    throw error;
  });
  check("no model is set up", !existsSync(join(project, ".teaide/model.json")));
  await page.locator("#start-prompt").fill("show integrations");
  await page.locator("#start-prompt").press("Enter");
  check("“show integrations” from the start prompt opens Integrations with no model set up", await settled(page, shown, null, 30000));
  const arranged = () => events(project).filter((event) => event.kind === "goal.arranged" && event.payload.ops.some((op) => op.view === "integrations"));
  check("it is journalled as an arrangement goal", arranged().length === 1 && events(project).some((event) => event.kind === "goal.routed" && event.payload.target.surface?.tag === "arrangement"), JSON.stringify(arranged()));
  await shot(page, "start-prompt");

  // D60: a chat's composer, in Russian
  const chat = page.locator('textarea[placeholder^="Reply"]').first();
  await chat.waitFor({ timeout: 20000 });
  await chat.fill("show explorer");
  await chat.press("Enter");
  check("“show explorer” from a chat's composer puts the Explorer in its place", await settled(page, () => !document.querySelector('[data-view="integrations"]')?.checkVisibility() && !!document.querySelector('[data-view="explorer"]')?.checkVisibility()));
  await chat.fill("покажи интеграции");
  await chat.press("Enter");
  check("“покажи интеграции” from a chat's composer opens it again", await settled(page, shown));
  check("each summon from a composer is journalled, none reaches a model", arranged().length === 2 && !existsSync(join(project, ".teaide/replay/received.jsonl")), String(arranged().length));

  // D61: where each integration stands, and a failing server leaves the others alone
  await pick(page, "Test", "Broken");
  check(
    "a server that exits says why and starts again",
    await settled(page, () => {
      const broken = window.detailOf("Broken");
      return /Restarting/.test(broken) && /exited with code 2: the token is missing/.test(broken) && /Replay/.test(broken);
    }),
  );
  await pick(page, "Test", "Notes");
  check(
    "the others run on replay",
    await settled(page, () => {
      const notes = window.detailOf("Notes");
      return /Connected/.test(notes) && /Replay/.test(notes) && /Go live: NOTES_TOKEN/.test(notes);
    }),
  );
  await shot(page, "test-tab");

  // D60 and D61: a secret through the shell's own field, never echoed, then live
  await page.getByRole("button", { name: "Go live: NOTES_TOKEN" }).click();
  const field = page.locator('[data-view="integrations"] cds-password-input[data-secret="NOTES_TOKEN"] input');
  check("the secret field never echoes", (await field.getAttribute("type")) === "password");
  await field.fill(secret);
  await field.press("Enter");
  check(
    "the secret starts Notes live",
    await settled(page, () => {
      const notes = window.detailOf("Notes");
      return /Connected/.test(notes) && /\bLive\b/.test(notes) && !/Go live/.test(notes);
    }, null, 30000),
  );
  check("the integrations file says live, and holds no secret", /"use": "live"/.test(readFileSync(join(project, ".teaide/integrations.json"), "utf8")));
  await pick(page, "Test", "Broken");
  const broken = await page.evaluate(() => window.detailOf("Broken"));
  check("the failing server is still restarting on its own", /Restarting/.test(broken), broken);

  // D61: Slack's typed answers reach its module
  await pick(page, "Chat", "Slack");
  check("Slack runs on replay with its tools", await settled(page, () => /slack_read_channel/.test(window.detailOf("Slack").replaceAll("\u200B", ""))));

  // D72: a widget whose integration fails says so in plain words, with what to do, at every width
  for (const [width, height] of [[390, 844], [768, 1024], [1440, 900]]) {
    const context = await browser.newContext({ viewport: { width, height }, isMobile: width < 1000, hasTouch: true });
    const phone = await context.newPage();
    phone.on("pageerror", (error) => consoled.push(String(error)));
    const target = new URL(url);
    target.searchParams.set("workspace", "classic-ide");
    target.searchParams.set("arrangement", "mobile");
    target.hash = "#/widgets";
    await phone.goto(target.toString());
    const told = await settled(
      phone,
      () => {
        const card = document.querySelector("#w-BrokenNews");
        card?.scrollIntoView();
        const said = (node) => [...node.childNodes, ...(node.shadowRoot?.childNodes ?? [])].map((child) => (child.nodeType === Node.TEXT_NODE ? child.textContent : child.nodeType === Node.ELEMENT_NODE ? said(child) : "")).join(" ");
        const text = card ? said(card).replace(/\s+/g, " ") : "";
        return /Broken failed; it tries again in \d+ s/.test(text) && /exited with code 2: the token is missing/.test(text) && /fills in once it answers/.test(text);
      },
      null,
      60000,
    );
    check(`D72 at ${width} × ${height}: the widget reading a failing integration says so in plain words, with what happens next`, told, await phone.evaluate(() => document.querySelector("#w-BrokenNews")?.innerText.slice(0, 300) ?? "no card"));
    check(`D72 at ${width} × ${height}: it is no grey skeleton`, await phone.evaluate(() => !document.querySelector("#w-BrokenNews .w-unseen, #w-BrokenNews .cds--skeleton__placeholder")));
    const found = await phone.evaluate(geometryProbe, { pane: "#w-BrokenNews", inset: 16, top: 8 });
    const faults = [...found.inset, ...found.edge, ...found.words, ...found.sideways];
    check(`D72 at ${width} × ${height}: the notice keeps its inset, one left edge, no word breaks (${found.texts} texts)`, found.panes > 0 && faults.length === 0, faults.slice(0, 4).join("; "));
    if (shots) await phone.locator("#w-BrokenNews").screenshot({ path: join(shots, `d72-broken-${width}.png`) }).catch(() => null);
    await context.close();
  }

  // Geometry at dock widths
  const probe = (width) => {
    const view = document.querySelector('[data-view="integrations"]');
    view.style.width = `${width}px`;
    return new Promise((done) =>
      requestAnimationFrame(() =>
        requestAnimationFrame(() => {
          const box = view.getBoundingClientRect();
          const problems = [];
          const clipping = (node) => {
            for (let at = node.parentElement; at && at !== view; at = at.parentElement) {
              const style = getComputedStyle(at);
              if (style.overflowX !== "visible") return at;
            }
            return view;
          };
          const seen = (element) => element.checkVisibility({ checkOpacity: false, checkVisibilityCSS: true });
          const named = (element) => `${element.tagName.toLowerCase()}.${[...element.classList].join(".")} “${(element.textContent ?? "").trim().slice(0, 30)}”`;
          for (const element of view.querySelectorAll("*")) {
            if (!seen(element)) continue;
            const rect = element.getBoundingClientRect();
            if (rect.width === 0 || rect.height === 0) continue;
            const clip = clipping(element);
            if (clip !== view) continue;
            if (rect.right > box.right + 1 || rect.left < box.left - 1) problems.push(`overflows: ${named(element)} ${Math.round(rect.left)}–${Math.round(rect.right)} in ${Math.round(box.left)}–${Math.round(box.right)}`);
          }
          const lines = [];
          const walker = document.createTreeWalker(view, NodeFilter.SHOW_TEXT);
          for (let node = walker.nextNode(); node; node = walker.nextNode()) {
            const text = node.textContent;
            if (!text.trim() || !node.parentElement || !seen(node.parentElement)) continue;
            const clipper = clipping(node);
            const clip = clipper.getBoundingClientRect();
            const ellipsis = getComputedStyle(clipper).textOverflow === "ellipsis" && !clipper.tagName.includes("-");
            const rows = [];
            for (let at = 0; at < text.length; at += 1) {
              const range = document.createRange();
              range.setStart(node, at);
              range.setEnd(node, at + 1);
              const rect = [...range.getClientRects()].find((one) => one.width > 0);
              if (rect && /\S/.test(text[at]) && !ellipsis && !node.parentElement.closest("cds-tabs") && (rect.right > clip.right + 1 || rect.left < clip.left - 1)) problems.push(`cut off without an ellipsis: “${text.trim().slice(0, 30)}”`);
              if (!rect || rect.right <= clip.left || rect.left >= clip.right) continue;
              const row = rows.find((each) => Math.abs(each.top - rect.top) < rect.height / 2);
              if (row) {
                row.end = at;
                row.left = Math.min(row.left, rect.left);
                row.right = Math.max(row.right, Math.min(rect.right, clip.right));
                row.bottom = Math.max(row.bottom, rect.bottom);
              } else rows.push({ top: rect.top, bottom: rect.bottom, left: Math.max(rect.left, clip.left), right: Math.min(rect.right, clip.right), start: at, end: at });
            }
            for (const [index, row] of rows.entries()) {
              const piece = text.slice(row.start, row.end + 1);
              const continues = index < rows.length - 1 && !/[\s\u200B]/.test(text[row.end]) && !/[\s\u200B]/.test(text[row.end + 1] ?? " ") && !/[-/]/.test(text[row.end]);
              if (continues) problems.push(`breaks inside a word: “${piece.trim().slice(-12)}|${text.slice(row.end + 1, row.end + 6)}” of “${text.trim().slice(0, 40)}”`);
              const space = (at) => at < 0 || at >= text.length || /[\s\u200B]/.test(text[at]);
              const begins = space(row.start - 1) || space(row.start);
              const ends = space(row.end + 1) || space(row.end) || /[-/]/.test(text[row.end]);
              if (piece.trim().length < 8 && !(begins && ends)) problems.push(`breaks inside a word: “${piece}” of “${text.trim().slice(0, 40)}”`);
              lines.push({ ...row, node, piece });
            }
          }
          for (let a = 0; a < lines.length; a += 1)
            for (let b = a + 1; b < lines.length; b += 1) {
              const one = lines[a];
              const other = lines[b];
              if (one.node === other.node) continue;
              const wide = Math.min(one.right, other.right) - Math.max(one.left, other.left);
              const tall = Math.min(one.bottom, other.bottom) - Math.max(one.top, other.top);
              if (wide > 1 && tall > 1) problems.push(`overlap: “${one.piece.trim().slice(0, 20)}” and “${other.piece.trim().slice(0, 20)}”`);
            }
          const beyond = [...view.querySelectorAll("*")].filter((element) => !element.closest("cds-tabs") && seen(element) && element.getBoundingClientRect().right > box.right + 1);
          if (beyond.length > 0) problems.push(`reaches past the panel: ${beyond.slice(-3).map(named).join(", ")}`);
          done({ problems: [...new Set(problems)].slice(0, 12), lines: lines.length });
        }),
      ),
    );
  };
  for (const [tabName, picked] of [["Chat", "Slack"], ["Test", "Notes"]]) {
    await pick(page, tabName, picked);
    await page.waitForTimeout(300);
    for (const width of [180, 240, 320, 480]) {
      const found = await page.evaluate(probe, width);
      check(`at ${width} px (${tabName}): nothing overflows, nothing overlaps, no word breaks (${found.lines} lines)`, found.problems.length === 0 && found.lines > 20, found.problems.join("; "));
      await shot(page, `width-${tabName.toLowerCase()}-${width}`);
    }
  }

  // D60: the start screen, with no project
  const launcher = await opened(await core([]));
  const field2 = launcher.getByRole("textbox", { name: /Open a project/ });
  await field2.waitFor({ timeout: 60000 });
  await field2.fill("~/no/such/folder");
  await field2.press("Enter");
  await launcher.waitForTimeout(1500);
  check("a path that names no project still opens nothing", /launcher=1/.test(launcher.url()) && !(await launcher.evaluate(shown)));
  await field2.fill("покажи интеграции");
  await field2.press("Enter");
  check("“покажи интеграции” on the start screen opens Integrations", await settled(launcher, shown, null, 30000));
  await shot(launcher, "launcher");

  // The secret went nowhere but the Keychain and the server
  const files = (folder) =>
    existsSync(folder)
      ? readdirSync(folder, { recursive: true })
          .map((name) => join(folder, name))
          .filter((path) => statSync(path).isFile() && statSync(path).size < 50_000_000)
      : [];
  const written = [...files(join(project, ".teaide")), ...files(home), ...files(process.env.TEAIDE_CONFIG)];
  const holding = written.filter((path) => readFileSync(path).includes(secret));
  check(`no written log, journal or file holds the secret (${written.length} files)`, holding.length === 0 && written.length > 10, holding.join(", "));
  check("the core printed nothing of it", !said.join("\n").includes(secret));
  check("no console line of the shell holds it", !consoled.join("\n").includes(secret));
  check(`no frame the core sent holds it (${received.length} frames)`, received.length > 50 && !received.some((frame) => frame.includes(secret)));
  check("the journal says nothing of keeping it", !events(project).some((event) => JSON.stringify(event).includes("NOTES_TOKEN") && /secret|keep/.test(event.kind)));
} finally {
  await browser.close();
}

const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
