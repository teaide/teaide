import { chromium, devices } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { createServer } from "node:http";
import { createECDH, createDecipheriv, createHmac, createPublicKey, createVerify, randomBytes } from "node:crypto";
import { mkdtempSync, mkdirSync, writeFileSync, copyFileSync, readFileSync, existsSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import * as chrome from "./chrome.mjs";

// TeaIDE from a phone, on the replay provider: the owner pairs a phone by a one-time code (QR modal), the phone gets a
// credential of its own (an HttpOnly cookie, never the launch token), starts a goal with @-context picked by touch,
// answers the agent's question, resolves the consent card, reads the change file by file as a unified diff, comments on
// a line, asks for changes and accepts the rework, asks a question in a thread, and hears a push notification: the
// core's message to a fake push service is decrypted here (RFC 8291) and delivered to the service worker over CDP.
// Revoking the phone on the computer cuts its socket. iPhone 15 and Pixel 8 descriptors on Chromium, touch, coarse
// pointer. After the goal ends, Start a goal starts a new goal and a follow-up goes only to the goal its composer shows
// (D63). Usage: node mobile.mjs [build] [shots-dir]; every screen is shot in g100 and g10.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
if (shots) mkdirSync(shots, { recursive: true });
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${!ok && detail ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-mobile-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
mkdirSync(join(project, "app/api/posts"), { recursive: true });
copyFileSync(join(root, "demo/projects/taxonomy/app/api/posts/route.ts"), join(project, "app/api/posts/route.ts"));
writeFileSync(join(project, ".gitignore"), "widgets/\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ budget: 400000, edits: "ask_before_changes" }));
const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const kinds = (kind) => events().filter((event) => event.kind === kind);

// A fake push service: it keeps every message the core posts, as a browser vendor's service would.
const posted = [];
const service = createServer((request, response) => {
  const chunks = [];
  request.on("data", (chunk) => chunks.push(chunk));
  request.on("end", () => {
    posted.push({ path: request.url, headers: request.headers, body: Buffer.concat(chunks) });
    response.writeHead(201).end();
  });
});
await new Promise((ready) => service.listen(0, "127.0.0.1", ready));
const pushOrigin = `http://127.0.0.1:${service.address().port}`;

// The phone's push keys, as its browser would make them; the test decrypts with them (RFC 8291).
const agent = createECDH("prime256v1");
agent.generateKeys();
const secret = randomBytes(16);
const b64url = (buffer) => Buffer.from(buffer).toString("base64url");
const decrypt = (body) => {
  const salt = body.subarray(0, 16);
  const idlen = body[20];
  const sender = body.subarray(21, 21 + idlen);
  const shared = agent.computeSecret(sender);
  const hmac = (key, data) => createHmac("sha256", key).update(data).digest();
  const keyInfo = Buffer.concat([Buffer.from("WebPush: info\0"), agent.getPublicKey(), sender]);
  const ikm = hmac(hmac(secret, shared), Buffer.concat([keyInfo, Buffer.from([1])]));
  const prk = hmac(salt, ikm);
  const cek = hmac(prk, Buffer.from("Content-Encoding: aes128gcm\0\x01")).subarray(0, 16);
  const nonce = hmac(prk, Buffer.from("Content-Encoding: nonce\0\x01")).subarray(0, 12);
  const sealed = body.subarray(21 + idlen);
  const decipher = createDecipheriv("aes-128-gcm", cek, nonce);
  decipher.setAuthTag(sealed.subarray(sealed.length - 16));
  const plain = Buffer.concat([decipher.update(sealed.subarray(0, sealed.length - 16)), decipher.final()]);
  return JSON.parse(plain.subarray(0, plain.lastIndexOf(2)).toString("utf8"));
};
const vapid = (header, audience) => {
  const parts = /^vapid t=([^,]+), k=(.+)$/.exec(header ?? "");
  if (!parts) return false;
  const [head, claims, signature] = parts[1].split(".");
  const point = Buffer.from(parts[2], "base64url");
  const key = createPublicKey({ key: { kty: "EC", crv: "P-256", x: b64url(point.subarray(1, 33)), y: b64url(point.subarray(33, 65)) }, format: "jwk" });
  const verified = createVerify("SHA256").update(`${head}.${claims}`).verify({ key, dsaEncoding: "ieee-p1363" }, Buffer.from(signature, "base64url"));
  return verified && JSON.parse(Buffer.from(claims, "base64url").toString()).aud === audience;
};

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy", TEAIDE_VAPID_STORE: "file", TEAIDE_PUSH_SERVICE: pushOrigin },
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const origin = new URL(url).origin;
const master = new URL(url).searchParams.get("token");
const browser = await chromium.launch({ channel: "chrome", headless: true });

const errors = [];
const desk = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
desk.on("pageerror", (e) => errors.push(`desk: ${e}`));
await desk.goto(chrome.address(url));
await chrome.drawn(desk);
console.log(`workspace: ${chrome.mode}`);
const phones = () => (chrome.packed ? chrome.command(desk, "Pair a phone or a tablet") : desk.click("#phones-action"));

const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve().then(probe).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 150));
  }
};

// The phone: an iPhone 15 on Chromium (Playwright's descriptor, at the 390×844 the work is measured on), with
// notifications granted and a push manager that answers with the test's keys and the fake service's endpoint.
const phoneContext = await browser.newContext({ ...devices["iPhone 15"], viewport: { width: 390, height: 844 } });
await phoneContext.grantPermissions(["notifications"], { origin });
await phoneContext.addInitScript(
  ({ endpoint, p256dh, auth }) => {
    if (!("PushManager" in window)) return;
    const made = {
      endpoint,
      expirationTime: null,
      options: {},
      toJSON: () => ({ endpoint, expirationTime: null, keys: { p256dh, auth } }),
      unsubscribe: async () => {
        sessionStorage.removeItem("teaide-test-subscribed");
        return true;
      },
    };
    PushManager.prototype.subscribe = async function () {
      sessionStorage.setItem("teaide-test-subscribed", "yes");
      return made;
    };
    PushManager.prototype.getSubscription = async function () {
      return sessionStorage.getItem("teaide-test-subscribed") === "yes" ? made : null;
    };
  },
  { endpoint: `${pushOrigin}/push/phone`, p256dh: b64url(agent.getPublicKey()), auth: b64url(secret) },
);
const phone = await phoneContext.newPage();
phone.on("pageerror", (e) => errors.push(`phone: ${e}`));
const screen = () => phone.evaluate(() => document.querySelector("#mobile-place")?.dataset.screen ?? "");
const frames = () => phone.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
const shot = async (name) => {
  if (!shots) return;
  await frames();
  for (const theme of ["g100", "g10"]) {
    await phone.evaluate((theme) => (document.documentElement.dataset.theme = theme), theme);
    await frames();
    await phone.screenshot({ path: join(shots, `${name}-${theme}.png`) });
  }
  await phone.evaluate(() => (document.documentElement.dataset.theme = "g100"));
};
const tap = async (selector) => {
  await phone.locator(selector).first().scrollIntoViewIfNeeded();
  await phone.locator(selector).first().tap();
};
const tapText = async (selector, text) => {
  const target = phone.locator(selector, { hasText: text }).first();
  await target.scrollIntoViewIfNeeded();
  await target.tap();
};
const noSideways = () => phone.evaluate(() => [document.scrollingElement, ...document.querySelectorAll(".place")].every((element) => element.scrollWidth <= element.clientWidth + 1));

// 1. Pairing.
await phone.goto(chrome.address(origin + "/"));
check("an unpaired phone sees the pairing form", !!(await until(() => phone.locator("#pairing").isVisible())));
await shot("pair-form");
await phones();
await desk.waitForSelector("#devices");
check("the computer's Phones and tablets modal lists no device yet", !!(await until(() => desk.evaluate(() => /No phone is paired/.test(document.querySelector("#devices")?.innerHTML ?? "")))));
await desk.locator("#devices cds-modal-footer-button", { hasText: "Pair a phone" }).click();
const code = await until(() => desk.evaluate(() => document.querySelector("#pairing-code")?.textContent.trim() || null));
const link = await desk.evaluate(() => document.querySelector("#pairing-link")?.textContent.trim() ?? "");
check("the computer shows a one-time code and its QR", /^[0-9A-Z]{4}-[0-9A-Z]{4}$/.test(code ?? "") && (await desk.evaluate(() => /^data:image\/svg\+xml;base64,/.test(document.querySelector(".pairing-qr")?.getAttribute("src") ?? ""))), code);
check("the pairing link carries the code in its fragment, never the launch token", link.startsWith(`${origin}/#pair=`) && !link.includes(master), link);
check("pairing on this computer's own address warns that only it can open the link", await desk.evaluate(() => /Only this computer/.test(document.querySelector("#devices")?.innerHTML ?? "")));
if (shots) await desk.screenshot({ path: join(shots, "desktop-pair-modal.png") });

await phone.locator("#pairing-code-input input").fill("ZZZZ-ZZZZ");
await tap("#pairing-submit");
check("a wrong code is refused with a typed reason", !!(await until(() => phone.evaluate(() => /not valid/.test(document.querySelector("#pairing-refusal")?.getAttribute("subtitle") ?? "")))));
await shot("pair-refused");
await phone.goto(chrome.address(link));
check("the QR link fills the code in", !!(await until(() => phone.evaluate((code) => document.querySelector("#pairing-code-input")?.value === code, code))));
check("the code leaves the address bar at once", !(await phone.evaluate(() => location.href.includes("pair="))));
await phone.locator("#pairing-name-input input").fill("Test iPhone");
await tap("#pairing-submit");
check("the paired phone opens on the inbox", !!(await until(async () => (await screen()) === "#/inbox")));
const cookies = await phoneContext.cookies(origin);
const credential = cookies.find((cookie) => cookie.name === "teaide_device");
check("the phone's credential is an HttpOnly, SameSite=Strict cookie", credential?.httpOnly === true && credential?.sameSite === "Strict", JSON.stringify(credential));
check("the credential is neither the launch token nor contains it", !!credential && credential.value !== master && !credential.value.includes(master));
check("no address the phone ever loaded carries a token", !(await phone.evaluate(() => location.href.includes("token="))));
check("the computer welcomes the paired phone", !!(await until(() => desk.evaluate(() => /Paired: Test iPhone/.test(document.querySelector("#devices")?.innerHTML ?? "")))));
check("the pairing is in the log without any secret", kinds("device.paired").length === 1 && !JSON.stringify(events()).includes(credential?.value ?? "-"));
const stored = readFileSync(join(project, ".teaide/devices.json"), "utf8");
check(".teaide/devices.json keeps a fingerprint, not the credential, readable by the owner only", !stored.includes(credential?.value ?? "-") && (statSync(join(project, ".teaide/devices.json")).mode & 0o777) === 0o600);
const reuse = await phone.evaluate(async (code) => {
  const answer = await fetch("/pair", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ code, name: "Again" }) });
  return { status: answer.status, body: await answer.json() };
}, code);
check("a code pairs one device only", reuse.status === 400 && reuse.body.problem?.tag === "pairing_code_used", JSON.stringify(reuse));
await desk.locator("#devices cds-modal-footer-button", { hasText: "Close" }).click();
await shot("inbox-empty");

// 2. Push: turn notifications on, and a test notification reaches the fake service, encrypted for this phone.
await tap("#mobile-nav-toggle, cds-header-menu-button");
await shot("nav");
await tapText("cds-side-nav-link", "This device");
check("the device page opens", !!(await until(async () => (await screen()) === "#/device")));
await shot("device");
await tap("#mobile-push-on");
check("turning notifications on subscribes this device in the core", !!(await until(() => kinds("push.subscribed").length === 1)));
check("the device page says notifications are on", !!(await until(() => phone.locator("#mobile-push-test").isVisible())));
await shot("device-push-on");
await tap("#mobile-push-test");
const tested = await until(() => posted.find((message) => message.path === "/push/phone"));
check("the test notification reaches the push service", !!tested);
check("it is encrypted with aes128gcm and signed with VAPID for that service", tested?.headers["content-encoding"] === "aes128gcm" && vapid(tested?.headers.authorization, pushOrigin) && Number(tested?.headers.ttl) > 0);
check("the phone decrypts it", decrypt(tested.body).body === "Notifications reach this device.");

// 3. A goal with context picked by touch.
await tap("#mobile-compose");
check("the composer opens", !!(await until(async () => (await screen()) === "#/new")));
await phone.locator('[data-name="mobile-draft"] textarea').fill("Fix the posts API crash after the Prisma migration");
await tap("#mobile-add-context");
check("the context picker opens", !!(await until(async () => (await screen()) === "#/new/context")));
await phone.locator("#mobile-context-search input").fill("route");
const found = await until(() => phone.evaluate(() => [...document.querySelectorAll("#mobile-context-results .mobile-row")].map((row) => row.dataset.key).find((key) => /route\.ts/.test(key)) ?? null));
check("the picker finds files by touch", !!found, String(found));
await shot("context-picker");
await tap(`#mobile-context-results .mobile-row[data-key="${found}"]`);
check("a tapped item is picked", !!(await until(() => phone.evaluate(() => /route\.ts/.test(document.querySelector("#mobile-picked")?.textContent ?? "")))));
await tap("#mobile-context-done");
check("the composer lists the picked context", !!(await until(() => phone.evaluate(() => [...document.querySelectorAll("#mobile-context .mobile-context-item")].some((item) => /route\.ts/.test(item.dataset.label ?? ""))))));
await shot("compose");
await tap("#mobile-submit");
check("starting the goal goes to Goals and agents", !!(await until(async () => (await screen()) === "#/goals")));
check("the goal carries the picked context", !!(await until(() => kinds("goal.contexted").some((event) => JSON.stringify(event.payload).includes("app/api/posts/route.ts")))));
check("the goal shows with its agents", !!(await until(() => phone.evaluate(() => document.querySelectorAll("#mobile-goals .mobile-agent").length >= 3), 30000)));
await shot("goals");

// 4. Push for the agent's question, delivered to the service worker.
const asked = await until(() => posted.map((message) => ({ message, payload: (() => { try { return decrypt(message.body); } catch { return null; } })() })).find(({ payload }) => payload?.target?.kind === "decision"), 30000);
check("an agent's question is pushed to the phone", !!asked, JSON.stringify(posted.map((message) => message.path)));
check("the push names the question and is urgent", /asks you/.test(asked?.payload.title ?? "") && asked?.message.headers.urgency === "high", JSON.stringify(asked?.payload));
const registration = await until(() => phone.evaluate(async () => ((await navigator.serviceWorker.getRegistration())?.active ? true : null)));
check("the paired phone runs the service worker", !!registration);
const cdp = await phoneContext.newCDPSession(phone);
const listed = new Promise((found) => cdp.on("ServiceWorker.workerRegistrationUpdated", (update) => update.registrations.length && found(update.registrations)));
await cdp.send("ServiceWorker.enable");
const registrations = await listed;
await cdp.send("ServiceWorker.deliverPushMessage", { origin, registrationId: registrations[0].registrationId, data: JSON.stringify(asked.payload) });
const shown = await until(() => phone.evaluate(async () => ((await (await navigator.serviceWorker.getRegistration()).getNotifications()).map((n) => n.title + " · " + n.body).join("\n") || null)));
check("the service worker shows the push as a notification", /An agent asks you/.test(shown ?? ""), String(shown));
check(
  "the goal's card shows its open question with the choices to answer it (D79)",
  !!(await until(() => phone.evaluate(() => [...document.querySelectorAll("#mobile-goals .mobile-goal-question .mobile-goal-choice")].some((choice) => /Yes, both routes/.test(choice.textContent))), 15000)),
);

// 5. The inbox: answer, allow, review.
await tap("#mobile-inbox");
check("the inbox lists what waits", !!(await until(() => phone.evaluate(() => document.querySelectorAll("#mobile-inbox-list .mobile-row").length >= 3), 30000)));
check("the inbox never scrolls sideways", await noSideways());
await shot("inbox");
const open = async (prefix) => {
  await tap(`#mobile-inbox-list .mobile-row[data-key^="${prefix}"]`);
  return until(async () => (await screen()).startsWith(`#/item/${prefix}`));
};
check("a question opens as a page of its own", !!(await open("decision:")));
await shot("question");
await tapText("#mobile-choices cds-button", "Yes, both routes");
check("answering returns to the inbox", !!(await until(async () => (await screen()) === "#/inbox")));
check("the answer reaches the agent", !!(await until(() => kinds("decision.answered").some((event) => event.payload.choice === "Yes, both routes"))));

check("a consent card opens", !!(await open("consent:")));
check("the consent card draws its arguments", !!(await until(() => phone.evaluate(() => /C01/.test(document.querySelector(".consent-arguments")?.innerText ?? "")))));
check("the consent card offers once, always and deny as touch buttons", await phone.evaluate(() => ["#mobile-allow", "#mobile-always", "#mobile-deny"].every((id) => document.querySelector(id)?.getBoundingClientRect().height >= 44)));
await shot("consent");
await tap("#mobile-allow");
check("allowing once answers the card", !!(await until(() => kinds("consent.answered").some((event) => (event.payload.grant?.tag ?? event.payload.grant) === "once"))));

check("the diff opens with its files", !!(await open("diff:")) && !!(await until(() => phone.locator("#mobile-files .mobile-row").first().isVisible())));
await shot("diff");
await tap("#mobile-files .mobile-row");
check("a file opens as a unified diff", !!(await until(() => phone.evaluate(() => document.querySelectorAll(".mobile-patch .w-patch-added").length > 0))));
check("the diff wraps its lines: the page does not scroll sideways", await noSideways());
check("the added line is there", await phone.evaluate(() => /posts_unavailable/.test(document.querySelector(".mobile-patch")?.innerText ?? "")));
await shot("change");
await tap("#mobile-open-file");
check("the whole file opens read-only in the portal", !!(await until(() => phone.evaluate(() => document.querySelector("#portal x-editor .cm-content")?.textContent.includes("posts_unavailable") === false && document.querySelector("#portal x-editor .cm-content")?.textContent.length > 0))));
await shot("file");
await phone.locator("#portal cds-modal-footer-button", { hasText: /^\s*Edit\s*$/ }).first().tap();
check("a simple edit mode sends edits for review by touch", !!(await until(() => phone.evaluate(() => [...document.querySelectorAll("#portal cds-modal-footer-button")].some((button) => button.textContent.trim() === "Send for review")))));
await shot("file-edit");
await phone.keyboard.press("Escape");
await until(() => phone.evaluate(() => !document.querySelector("#portal")));
await phone.locator(".mobile-patch .w-patch-added .w-patch-comment").first().tap();
check("tapping a line number opens a comment", !!(await until(() => phone.locator('[data-name="mobile-comment-text"]').isVisible())));
await phone.locator('[data-name="mobile-comment-text"] textarea').fill("Add a Retry-After header here");
await shot("comment");
await tap("#mobile-comment-save");
check("the comment shows under its line", !!(await until(() => phone.evaluate(() => /Retry-After header here/.test(document.querySelector(".mobile-patch")?.innerText ?? "")))));
await tapText("cds-button", "Back to the files");
check("the diff lists the comment", !!(await until(() => phone.evaluate(() => /Retry-After header here/.test(document.querySelector("#mobile-comments")?.innerText ?? "")))));
await shot("diff-commented");
await tap("#mobile-return");
const returned = await until(() => kinds("diff.returned")[0]);
check("asking for changes sends the comment with its line to the agent", /route\.ts:\d+: Add a Retry-After header here/.test(returned?.payload.note ?? ""), JSON.stringify(returned?.payload));
check("the reworked diff comes back", !!(await until(() => phone.evaluate(() => [...document.querySelectorAll("#mobile-inbox-list .mobile-row")].some((row) => /Retry-After/.test(row.innerText))), 30000)));
await open("diff:");
await tap("#mobile-accept");
check("accepting the rework merges it", !!(await until(() => kinds("diff.merged").length === 1, 30000)));

// 6. A thread: a question in Ask mode.
await tap("#mobile-compose");
await phone.locator('#mobile-mode cds-content-switcher-item[value="ask"]').tap();
await phone.locator('[data-name="mobile-draft"] textarea').fill("Why does GET /api/posts fail after the migration?");
await tap("#mobile-submit");
check("asking opens the thread with its answer", !!(await until(() => phone.evaluate(() => document.querySelectorAll("#ask .ask-sources cds-link").length > 0), 30000)));
await shot("thread");
await phone.keyboard.press("Escape");
await until(() => phone.evaluate(() => !document.querySelector("#ask")));
check("the thread is listed", !!(await until(() => phone.evaluate(() => document.querySelectorAll("#mobile-threads .mobile-row").length === 1))));
await shot("threads");

// 7. Notifications and widgets.
await tap("#mobile-alerts");
check("notifications list what happened", !!(await until(() => phone.evaluate(() => document.querySelectorAll("#mobile-notices .mobile-row").length > 0))));
await shot("notifications");
await tap("cds-header-menu-button");
await tapText("cds-side-nav-link", "Widgets");
check("the widgets page opens from the side nav", !!(await until(async () => (await screen()) === "#/widgets")));
await shot("widgets");
await tap("cds-header-menu-button");
await tapText("cds-side-nav-link", "Goals and agents");
check("the goal shows as done with its merge", !!(await until(() => phone.evaluate(() => /merged/.test(document.querySelector("#mobile-goals")?.innerText ?? "")), 30000)));
await shot("goals-done");

// 7b. D63: after a goal ended, Start a goal starts a new one; a follow-up is chosen and shown, and goes to that goal only.
const firstGoal = kinds("goal.created")[0]?.payload.goal;
const createdBefore = kinds("goal.created").length;
await tap("#mobile-compose");
await phone.locator('#mobile-mode cds-content-switcher-item[value="goal"]').tap();
check("D63: Start a goal opens the composer aimed at a new goal", !!(await until(async () => (await screen()) === "#/new")) && (await phone.evaluate(() => document.querySelector("#mobile-aim")?.getAttribute("value"))) === "");
await phone.locator('[data-name="mobile-draft"] textarea').fill("Add a /health route");
await tap("#mobile-submit");
check("D63: after the last goal ended, Start a goal journals a new goal, not a follow-up", !!(await until(() => kinds("goal.created").length === createdBefore + 1)) && kinds("goal.followed").length === 0, JSON.stringify(kinds("goal.followed").map((event) => event.payload)));
await until(async () => (await screen()) === "#/goals");
await tap(`#mobile-goals .mobile-goal[data-goal="${firstGoal}"] .mobile-follow`);
check("D63: Follow up on a goal opens the composer replying to it, and says so", !!(await until(async () => (await screen()) === `#/reply/${firstGoal}`)) && /Replying to “Fix the posts API crash/.test(await phone.evaluate(() => document.querySelector("#mobile-place")?.innerText ?? "")) && (await phone.evaluate(() => document.querySelector("#mobile-aim")?.getAttribute("value"))) === firstGoal);
await shot("compose-follow-up");
await phone.locator("#mobile-aim select").selectOption("");
check("D63: the person can change it back to a new goal from Sends to", !!(await until(async () => (await screen()) === "#/new")));
await phone.locator("#mobile-aim select").selectOption(firstGoal);
check("D63: and to the goal again", !!(await until(async () => (await screen()) === `#/reply/${firstGoal}`)));
await phone.locator('[data-name="mobile-draft"] textarea').fill("Also log the failure");
await tap("#mobile-submit");
const followedUp = await until(() => kinds("goal.followed")[0]);
check("D63: the follow-up goes to the goal it showed, and makes no new goal", followedUp?.payload.goal === firstGoal && kinds("goal.created").length === createdBefore + 1, JSON.stringify(followedUp?.payload));

// 8. Revocation cuts the phone off.
await phones();
await desk.waitForSelector("#devices .device-revoke");
await desk.locator("#devices .device-revoke").first().click();
check("revoking the phone is logged", !!(await until(() => kinds("device.revoked").length === 1)));
check("the revoked phone falls back to the pairing form with the reason", !!(await until(() => phone.evaluate(() => /revoked/.test(document.querySelector("#pairing-refusal")?.getAttribute("subtitle") ?? "")), 15000)));
check("the core drops the revoked phone's push subscription", !!(await until(() => kinds("push.unsubscribed").some((event) => (event.payload.ending?.tag ?? event.payload.ending) === "revoked"))));
const refused = await phone.evaluate(async () => (await fetch("/device")).status);
check("the revoked credential no longer opens anything", refused === 401);
await shot("revoked");

// 9. The Pixel 8 pairs too, by typing the code.
await desk.locator("#devices cds-modal-footer-button", { hasText: "Pair a phone" }).click();
const second = await until(() => desk.evaluate(() => document.querySelector("#pairing-code")?.textContent.trim() || null));
const pixel = await (await browser.newContext({ ...devices["Pixel 8"], viewport: { width: 360, height: 800 } })).newPage();
pixel.on("pageerror", (e) => errors.push(`pixel: ${e}`));
await pixel.goto(chrome.address(origin + "/"));
await pixel.locator("#pairing-code-input input").fill(second.replace("-", "").toLowerCase());
await pixel.locator("#pairing-submit").tap();
check("a typed code pairs a second device, case and dashes aside", !!(await until(() => pixel.evaluate(() => document.querySelector("#mobile-place")?.dataset.screen === "#/inbox"))));
check("the Pixel's inbox does not scroll sideways at 360 px", await pixel.evaluate(() => [document.scrollingElement, ...document.querySelectorAll(".place")].every((element) => element.scrollWidth <= element.clientWidth + 1)));
await pixel.setViewportSize({ width: 320, height: 640 });
await pixel.waitForTimeout(300);
check("nor at 320 px, the narrowest phone", await pixel.evaluate(() => [document.scrollingElement, ...document.querySelectorAll(".place")].every((element) => element.scrollWidth <= element.clientWidth + 1)));
await pixel.setViewportSize({ width: 360, height: 800 });
if (shots)
  for (const theme of ["g100", "g10"]) {
    await pixel.evaluate((theme) => (document.documentElement.dataset.theme = theme), theme);
    await pixel.screenshot({ path: join(shots, `pixel-inbox-${theme}.png`) });
  }
const tablet = await (await browser.newContext({ ...devices["iPad Mini"], viewport: { width: 768, height: 1024 } })).newPage();
tablet.on("pageerror", (e) => errors.push(`tablet: ${e}`));
await tablet.goto(chrome.address(origin + "/"));
await desk.locator("#devices cds-modal-footer-button", { hasText: "Pair another phone" }).click();
const third = await until(() => desk.evaluate(() => document.querySelector("#pairing-code")?.textContent.trim() || null));
await tablet.locator("#pairing-code-input input").fill(third);
await tablet.locator("#pairing-submit").tap();
check("a tablet pairs and gets the Mobile arrangement at 768 px", !!(await until(() => tablet.evaluate(() => document.querySelector("#mobile-place")?.dataset.screen === "#/inbox"))));
await tablet.evaluate(() => (location.hash = "#/goals"));
await until(() => tablet.evaluate(() => document.querySelectorAll("#mobile-goals .mobile-goal").length > 0));
check("the tablet does not scroll sideways", await tablet.evaluate(() => [document.scrollingElement, ...document.querySelectorAll(".place")].every((element) => element.scrollWidth <= element.clientWidth + 1)));
if (shots)
  for (const theme of ["g100", "g10"]) {
    await tablet.evaluate((theme) => (document.documentElement.dataset.theme = theme), theme);
    await tablet.screenshot({ path: join(shots, `tablet-goals-${theme}.png`) });
  }

check("no page errors", errors.length === 0, errors.slice(0, 4).join(" | "));
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} mobile checks passed`);
await browser.close();
service.close();
process.exit(failed.length === 0 ? 0 : 1);
