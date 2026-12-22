// Your devices (board L, People.dc.html) on the Home workspace, against a local cloud server with a fake GitHub
// (fake-providers.mjs; sign-in.mjs covers the sign-in sheet itself): Home's top line says Sign in; Continue with GitHub
// signs in once the person has in the (pretend) browser, and the core links to the cloud at once, without a restart;
// the name opens Your devices with this computer and the iPhone signed in with GitHub before; a phone enrolled with kind
// phone (as the PWA will) leads its row with the mobile icon, this computer with the computer icon, and on macOS the
// account row says "Signed in with GitHub · this Mac". The core starts with the Wi-Fi switch off (TEAIDE_LAN only pins its address): the sheet says the
// phone can't reach this computer, its LAN address refuses, and a signed-in invite is the app's link (never one at 127.0.0.1); once the Wi-Fi is allowed, a guest invited as a builder (Asya)
// opens her link at the LAN address and, once she presses Join, gets no account button, no sheet and no frame of it; Allow phones on this Wi-Fi asks in a system sheet in the
// board's words, Allow opens the address live and makes a one-time code with its countdown; a phone opens the code's
// link on the LAN address, names itself on Name it and lands on Home with the notifications card; another phone
// without a code sees Not paired; revoking the phone shows it This phone was disconnected; Change lists the ways and
// Turn off closes the address again. While the cloud accepts and never answers (its process stopped), revoking the
// Pixel says Revoking… and ends after 10 s with "The TeaIDE cloud isn’t answering". Revoke asks in the row and the
// iPhone leaves the list; Sign out unlinks, after which an invite with no address makes no link (invite_unreachable), and
// brings Sign in back. Then a second core opens a project whose packs/home/devices differs from the shipped copy, so the
// widget is not Shipped and its calls ask on cards: Continue with GitHub pressed three times asks on one card and says it
// waits for the answer, one Allow once signs in with exactly one device for the core and leaves no card, and revoking the iPad
// asks on its card and its row goes. Screenshots at 1440 and 390 when a folder is given. No page errors.
// Usage: node devices.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFile, execFileSync, spawnSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { fakeProviders } from "./fake-providers.mjs";
import { appendFileSync, cpSync, mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { hostname, networkInterfaces, tmpdir } from "node:os";
import { randomBytes } from "node:crypto";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const teaide = join(build, "core/bin/main.exe");
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
setTimeout(() => {
  console.log("FAIL  the run took more than four minutes");
  process.exit(1);
}, 240000).unref();

const scratch = mkdtempSync(join(tmpdir(), "teaide-devices-"));
const fakes = await fakeProviders(scratch);
writeFileSync(fakes.go, "");
const browsing = { TEAIDE_BROWSER: fakes.browser, TEAIDE_FAKE_BROWSER_LOG: fakes.log };
const login = (device, folder) =>
  new Promise((resolve) =>
    execFile(teaide, ["cloud", "login", "--with", "github", "--server", cloud, "--device", device], { env: { ...process.env, ...browsing, TEAIDE_CONFIG: folder }, encoding: "utf8", timeout: 30000 }, (error, stdout, stderr) =>
      resolve({ status: error ? (error.code ?? 1) : 0, stdout, stderr }),
    ),
  );
const port = 20000 + Math.floor(Math.random() * 20000);
const cloud = `http://127.0.0.1:${port}`;
const serverOut = { text: "" };
const server = start(join(build, "cloud/server/main.exe"), ["--port", String(port), "--db", join(scratch, "cloud.sqlite"), "--config", fakes.config], { stdio: ["ignore", "pipe", "pipe"] });
server.stdout.on("data", (chunk) => (serverOut.text += chunk));
for (let tries = 0; tries < 75 && !serverOut.text.includes(cloud); tries++) await sleep(200);
check("the cloud server starts", serverOut.text.includes(cloud), serverOut.text);

const phone = join(scratch, "iphone");
mkdirSync(phone);
const enrolled = await login("iPhone", phone);
check("an iPhone signs in first with GitHub from the command line, finishing in the browser", enrolled.status === 0 && /Signed in to .* as Gleb with GitHub/.test(enrolled.stdout), enrolled.stderr + enrolled.stdout);
const keyed = () => randomBytes(32).toString("base64url");
const signedIn = JSON.parse(readFileSync(join(phone, "cloud.json"), "utf8"));
const pixel = await fetch(`${cloud}/devices`, {
  method: "POST",
  headers: { "content-type": "application/json", authorization: `Bearer ${signedIn.session}` },
  body: JSON.stringify({ name: "Pixel", sign: keyed(), box: keyed(), kind: "phone" }),
}).then((answer) => answer.json());
check("a phone enrols with its kind, as the PWA will", pixel.kind === "phone", JSON.stringify(pixel));

const project = join(scratch, "project");
mkdirSync(project);
execFileSync("git", ["init", "-q", project]);
writeFileSync(join(project, "README.md"), "# devices\n");
const config = join(scratch, "config");
mkdirSync(config);
const lanAddress = Object.values(networkInterfaces())
  .flat()
  .find((face) => face && face.family === "IPv4" && !face.internal && /^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)/.test(face.address))?.address;
check("this machine has a private IPv4 address for the Wi-Fi checks", lanAddress !== undefined);
let lanPort = 30000 + Math.floor(Math.random() * 20000);
if (lanPort === 7781) lanPort += 1;
const lan = `http://${lanAddress}:${lanPort}`;
const home = join(scratch, "home");
mkdirSync(home);
const coreErr = { text: "" };
const child = start(teaide, [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "pipe"],
  env: { ...process.env, ...browsing, TEAIDE_CONFIG: config, TEAIDE_HOME: home, TEAIDE_CLOUD: cloud, TEAIDE_LAN: `${lanAddress}:${lanPort}` },
});
child.stderr.on("data", (chunk) => {
  coreErr.text += chunk;
  process.stderr.write(chunk);
});
process.on("exit", () => child.kill());
const answers = (address) =>
  fetch(`${address}/device`, { signal: AbortSignal.timeout(3000) }).then(
    (answer) => answer.status,
    () => 0,
  );
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(`${e}`));
const settled = (fn, arg, timeout = 20000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shoot = async (name) => {
  if (shots) {
    mkdirSync(shots, { recursive: true });
    await page.screenshot({ path: join(shots, `${name}.png`) });
  }
};
const narrow = async (name) => {
  if (shots) {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.waitForTimeout(400);
    await shoot(`${name}-390`);
    await page.setViewportSize({ width: 1440, height: 900 });
    await page.waitForTimeout(400);
  }
};
const account = () => page.locator("[data-account]");
const sheet = () => page.locator(".hs-sheet-blocks[role=dialog]");
const press = (label) => sheet().locator(`[data-press="${label}"]`).first().click();
const computer = hostname().split(".")[0];

await page.goto(`${url}&workspace=home`);
check("Home's top line says Sign in", await settled(() => document.querySelector("[data-account]")?.textContent.trim() === "Sign in", null, 60000));
await account().click();
check("Sign in opens the sheet Sign in to TeaIDE with Continue with GitHub", await settled(() => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Sign in to TeaIDE" && !!document.querySelector('.hs-sheet-blocks [data-press="Continue with GitHub"]')));
await page.waitForTimeout(400);
await shoot("signin-1440");
await narrow("signin");
check("before signing in the core holds no cloud link", !/cloud: linked to/.test(coreErr.text), coreErr.text);
await press("Continue with GitHub");
check("signed in, the top line shows the face and the name", await settled(() => document.querySelector("[data-account]")?.textContent.trim() === "GGleb" && !!document.querySelector("[data-account] .hs-face")));
check("the sheet becomes Your devices", await settled(() => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Your devices"));
check(
  "the sheet lists this computer as This device, and the iPhone",
  await settled(
    (name) => {
      const rows = [...document.querySelectorAll(".hs-sheet-blocks .hs-row")].map((row) => row.textContent);
      return rows.some((row) => row.startsWith(name) && row.includes("This device")) && rows.some((row) => row.startsWith("iPhone"));
    },
    computer,
  ),
);
const leads = (name) => page.evaluate((row) => document.querySelector(`.hs-sheet-blocks .hs-row[data-row="${row}"] x-icon`)?.glyph, name);
check("the phone enrolled as a phone leads with the mobile icon", await settled(() => document.querySelector('.hs-sheet-blocks .hs-row[data-row="Pixel"] x-icon')?.glyph === "mobile"), await leads("Pixel"));
check("this computer leads with the computer icon", (await leads(computer)) === "code", await leads(computer));
if (process.platform === "darwin")
  check("on macOS the account row says Signed in with GitHub · this Mac", await settled(() => /Signed in with GitHub · this Mac/.test(document.querySelector(".hs-sheet-blocks")?.textContent ?? "")));
check("with a phone listed the lede says Your phone acts for you", await settled(() => /Your phone acts for you/.test(document.querySelector(".hs-sheet-blocks")?.textContent ?? "")));
await shoot("devices-kinds-1440");
await narrow("devices-kinds");
for (let tries = 0; tries < 50 && !/cloud: linked to/.test(coreErr.text); tries++) await sleep(200);
check("signing in in the sheet links the core to the cloud at once, without a restart", /cloud: linked to/.test(coreErr.text), coreErr.text.slice(-400));
check(
  "with the Wi-Fi switch off the sheet says the phone can't reach this computer, and offers to allow it",
  await settled(() => /Your phone can’t reach this computer yet/.test(document.querySelector(".hs-sheet-blocks .hs-obstacle")?.textContent ?? "") && !!document.querySelector('.hs-sheet-blocks [data-press="Allow phones on this Wi-Fi…"]')),
);
check("no Add a device while nothing reaches this computer", (await page.locator('[data-press="Add another device"], [data-press="Add a device"]').count()) === 0);
check("the LAN address refuses while the switch is off", (await answers(lan)) === 0);
await shoot("devices-none-1440");
const mint = () =>
  page.evaluate(async (token) => {
    const ws = new WebSocket(`${location.origin.replace("http", "ws")}/collab/feed?token=${token}`);
    const minted = new Promise((resolve) => {
      ws.onmessage = (message) => {
        const reply = JSON.parse(message.data).reply;
        if (reply?.kind === "invite.minted") resolve(reply.payload.link);
        if (reply?.kind === "problem") resolve(reply.payload.problem);
      };
      setTimeout(() => resolve(null), 10000);
    });
    await new Promise((resolve) => (ws.onopen = resolve));
    ws.send(JSON.stringify({ kind: "person.invite", payload: { name: "Asya", role: "builder", hours: 1 } }));
    const found = await minted;
    ws.close();
    return found;
  }, new URL(url).searchParams.get("token"));
const anywhere = await mint();
check("signed in, with no address another computer reaches, the invite is the app's link that opens anywhere, never one at 127.0.0.1", typeof anywhere === "string" && anywhere.startsWith("https://app.teaide.dev/#invite=") && !anywhere.includes("127.0.0.1"), JSON.stringify(anywhere));
await press("Allow phones on this Wi-Fi…");
const consent = () => page.locator(".hs-sheet[role=dialog]:not(.hs-sheet-blocks)");
check(
  "Allow asks first in a system sheet, in the board's words",
  await settled(
    (origin) => {
      const asked = document.querySelector(".hs-sheet[role=dialog]:not(.hs-sheet-blocks)");
      const text = asked?.textContent ?? "";
      return (
        asked?.querySelector(".hs-sheet-label")?.textContent === "▲ Needs you · system" &&
        asked.querySelector(".hs-sheet-heading")?.textContent === "Let phones on this Wi-Fi reach TeaIDE?" &&
        text.includes(`Phones on this Wi-Fi will open TeaIDE at ${origin} over plain HTTP. Anyone on this network can read that traffic, pairing codes, phones’ sign-ins and invite links included.`) &&
        text.includes("Only phones you pair and people you invite get in. This computer’s own link never works this way. It stays on until you turn it off. Tailscale is the encrypted way.") &&
        [...asked.querySelectorAll(".hs-sheet-actions button")].map((button) => button.textContent).join("|") === "Not now|Allow on this Wi-Fi"
      );
    },
    lan.replace("http://", ""),
  ),
);
await sleep(800);
await shoot("wifi-consent-1440");
check("asking opens nothing yet", (await answers(lan)) === 0);
await consent().locator('[data-press="Allow on this Wi-Fi"]').click();
check("allowed, the sheet says On this Wi-Fi only at the LAN address", await settled((origin) => (document.querySelector(".hs-sheet-blocks .hs-fact")?.textContent ?? "").includes(`On this Wi-Fi only${origin} · not encrypted`), lan.replace("http://", "")));
check("the LAN address answers at once", (await answers(lan)) === 401);
const minted = await mint();
const invited = typeof minted === "string" ? new URLSearchParams(new URL(minted).hash.slice(1)).get("invite") : null;
const link = `${lan}/?token=${invited}`;
check("signed in, the owner's invite for Asya, a builder, is still the app's link, and its code also opens at the LAN address", typeof invited === "string" && /^[0-9a-f]{16}\.[0-9a-f]{64}$/.test(invited), String(minted));
const guest = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
const heard = [];
guest.on("websocket", (socket) => socket.on("framereceived", (frame) => heard.push(String(frame.payload))));
await guest.goto(`${link}&workspace=home`);
await guest.locator("#guest-join").click({ timeout: 60000 });
await guest.waitForSelector(".wb-home", { timeout: 60000 });
await sleep(3000);
check("Asya joins through the LAN address, and her Home shows no account button and no Your devices", (await guest.locator("[data-account]").count()) === 0 && !(await guest.evaluate(() => /Your devices/.test(document.body.textContent))));
if (shots) await guest.screenshot({ path: join(shots, "guest-home-1440.png") });
check(
  "Add a device shows a one-time code with its countdown",
  await settled(() => /^[0-9A-Z]{4}-[0-9A-Z]{4}$/.test(document.querySelector(".hs-scan-code")?.textContent ?? "") && /Works once, for [0-9]:[0-9]{2}\./.test(document.querySelector(".hs-scan .hs-helper")?.textContent ?? "")),
);
const before = await page.locator(".hs-scan .hs-helper").textContent();
await sleep(2500);
check("the countdown runs", (await page.locator(".hs-scan .hs-helper").textContent()) !== before, before);
await shoot("wifi-code-1440");
const code = await page.locator(".hs-scan-code").textContent();
const measured = await page.evaluate(() => {
  const sheet = document.querySelector(".hs-sheet-blocks[role=dialog]");
  const size = (node) => {
    const box = node.getBoundingClientRect();
    return [Math.round(box.width), Math.round(box.height)];
  };
  return {
    sheet: size(sheet)[0],
    gap: getComputedStyle(sheet).rowGap,
    heading: ((style) => `${style.fontSize} / ${style.lineHeight}`)(getComputedStyle(sheet.querySelector(".hs-sheet-heading"))),
    rows: [...sheet.querySelectorAll(".hs-row")].map((row) => size(row)[1]),
    qr: size(sheet.querySelector(".hs-scan-image")),
    code: getComputedStyle(sheet.querySelector(".hs-scan-code")).font,
    account: size(document.querySelector("[data-account]"))[1],
    face: getComputedStyle(document.querySelector("[data-account] .hs-face")).backgroundColor,
  };
});
check(
  "the sheet measures as board L: 560 wide, blocks 20 apart, rows of 56, a 168 QR, the code in Plex Mono 600 24/32, a 32 px account button",
  measured.sheet === 560 && measured.gap === "20px" && /20px \/ 28px/.test(measured.heading) && measured.rows.every((height) => height >= 55 && height <= 57) && measured.qr.join() === "168,168" && /600 24px \/ 32px "IBM Plex Mono"/.test(measured.code) && measured.account === 32 && measured.face === "rgb(190, 149, 255)",
  JSON.stringify(measured),
);
check("no event went astray", !(await page.evaluate(() => /did not take the event/.test(document.body.textContent))));
await page.setViewportSize({ width: 390, height: 844 });
await sleep(400);
await shoot("code-390");
const fits = await page.evaluate(() => {
  const box = document.querySelector(".hs-sheet-blocks").getBoundingClientRect();
  return box.left >= 0 && box.right <= window.innerWidth + 0.5 && [...document.querySelectorAll(".hs-sheet-blocks *")].every((node) => node.getBoundingClientRect().right <= window.innerWidth + 0.5);
});
check("at 390 the sheet is a bottom sheet inside the window", fits);
await page.setViewportSize({ width: 1440, height: 900 });

const phoneShot = async (target, name) => {
  if (shots) await target.screenshot({ path: join(shots, `${name}.png`) });
};
const handset = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true, userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1" });
const mobile = await handset.newPage();
mobile.on("pageerror", (e) => errors.push(`phone: ${e}`));
const onPhone = (fn, arg, timeout = 20000) => mobile.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
await mobile.goto(`${lan}/#pair=${code}`);
check(
  "the code's link opens Name it on the LAN address, the code filled in",
  await onPhone(
    (code) => document.querySelector(".hs-phone-card h2")?.textContent === "Pair this phone with TeaIDE" && document.querySelector("#pairing-code-input")?.value === code && /over this Wi-Fi/.test(document.querySelector(".hs-phone-label")?.textContent ?? ""),
    code,
  ),
);
await phoneShot(mobile, "phone-name-390");
await mobile.locator("#pairing-name-input").fill("Test iPhone");
await mobile.locator("#pairing-submit").tap();
check("paired, the phone lands on Home with the notifications card", await onPhone(() => !!document.querySelector(".wb-home") && /Tell you when an agent needs you\?/.test(document.querySelector('[data-nudge="Notifications"]')?.textContent ?? "")));
await mobile.waitForTimeout(800);
await phoneShot(mobile, "phone-home-390");
const stranger = await (await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true })).newPage();
await stranger.goto(`${lan}/`);
check("a phone with no code sees Not paired", await stranger.waitForFunction(() => document.querySelector(".hs-phone-screen h2")?.textContent === "This phone isn’t paired with TeaIDE", null, { timeout: 20000 }).then(() => true, () => false));
await phoneShot(stranger, "phone-unpaired-390");
check("the paired phone shows in Your devices", await settled(() => !!document.querySelector('.hs-row[data-row="Test iPhone"]')));
await page.locator('.hs-row[data-row="Test iPhone"] [data-press="Revoke"]').click();
await page.locator('.hs-row-confirm [data-press="Revoke"]').click();
check(
  "revoked, the phone says it was disconnected, by its name",
  await onPhone(() => document.querySelector(".hs-phone-screen h2")?.textContent === "This phone was disconnected" && /revoked “Test iPhone”/.test(document.querySelector(".hs-phone-screen")?.textContent ?? ""), null, 30000),
);
await phoneShot(mobile, "phone-revoked-390");
await mobile.locator("#pairing-retype").tap();
check("Type a code goes to Not paired", await onPhone(() => document.querySelector(".hs-phone-screen h2")?.textContent === "This phone isn’t paired with TeaIDE"));

await press("Change");
check(
  "Change lists the ways: Tailscale not set up, Same Wi-Fi on with Turn off",
  await settled(() => {
    const rows = [...document.querySelectorAll(".hs-sheet-blocks .hs-row")].map((row) => row.textContent);
    return rows.includes("TailscaleNot set up · start TeaIDE with TEAIDE_ORIGIN") && rows.includes("Same Wi-FiOn · not encryptedTurn off");
  }),
);
await shoot("wifi-ways-1440");
await press("Turn off");
check("Turn off says the phone can't reach this computer again", await settled(() => /Your phone can’t reach this computer yet/.test(document.querySelector(".hs-sheet-blocks .hs-obstacle")?.textContent ?? "")));
check("and the LAN address refuses again", (await answers(lan)) === 0);
process.kill(server.pid, "SIGSTOP");
await page.locator('.hs-row[data-row="Pixel"] [data-press="Revoke"]').click();
await page.locator('.hs-row-confirm [data-press="Revoke"]').click();
const silentSince = Date.now();
check("while the cloud accepts and never answers, the Pixel's row says Revoking…", await settled(() => /Revoking…/.test(document.querySelector('.hs-row[data-row="Pixel"]')?.textContent ?? ""), null, 5000));
const unanswered = await settled(
  () => (document.querySelector(".hs-sheet-blocks")?.textContent ?? "").includes("The TeaIDE cloud isn’t answering. Try again in a moment.") && !/Revoking…/.test(document.querySelector('.hs-row[data-row="Pixel"]')?.textContent ?? ""),
  null,
  16000,
);
const silentFor = (Date.now() - silentSince) / 1000;
check("after 10 s the revoke ends: the sheet says the cloud isn't answering and the row leaves Revoking…", unanswered && silentFor >= 8 && silentFor < 15, `${silentFor.toFixed(1)} s`);
await shoot("revoke-unanswered-1440");
process.kill(server.pid, "SIGCONT");
await page.locator('.hs-row[data-row="iPhone"] [data-press="Revoke"]').click();
check("Revoke asks in the row first", await settled(() => !!document.querySelector('.hs-row-confirm[data-row="Revoke iPhone?"]')));
await shoot("revoke-1440");
await page.locator('.hs-row-confirm [data-press="Revoke"]').click();
check("the revoked iPhone leaves the list", await settled(() => ![...document.querySelectorAll(".hs-sheet-blocks .hs-row")].some((row) => row.textContent.startsWith("iPhone"))));
check(
  "a guest's socket never received the account, its devices, a pairing or the Wi-Fi switch, all along",
  heard.length > 0 && !heard.some((text) => /Your devices|Signed in on|Signed in as|local sign-in|"surface":"Devices"|"kind":"(device|wifi|cloud)\./.test(text)),
  heard.find((text) => /Your devices|Signed in on|Signed in as|local sign-in|"surface":"Devices"|"kind":"(device|wifi|cloud)\./.test(text))?.slice(0, 300) ?? "",
);
await guest.context().close();
await press("Sign out");
check("Sign out brings Sign in back", await settled(() => document.querySelector("[data-account]")?.textContent.trim() === "Sign in"));
for (let tries = 0; tries < 25 && !/cloud: unlinked/.test(coreErr.text); tries++) await sleep(200);
check("signing out unlinks the core from the cloud", /cloud: unlinked/.test(coreErr.text) && !/reconnecting/.test(coreErr.text.split("cloud: unlinked").pop()));
const refused = await mint();
check("signed out, with no address another computer reaches, no invite link is made, never one at 127.0.0.1", JSON.stringify(refused ?? null).includes("invite_unreachable"), JSON.stringify(refused));

// A project whose packs/home/devices differs from the shipped copy by a byte: that widget is not Shipped, so its calls ask on cards.
const foreignProject = join(scratch, "foreign");
mkdirSync(join(foreignProject, "packs", "home"), { recursive: true });
execFileSync("git", ["init", "-q", foreignProject]);
cpSync(join(root, "packs", "home", "devices"), join(foreignProject, "packs", "home", "devices"), { recursive: true });
appendFileSync(join(foreignProject, "packs", "home", "devices", "Devices.elm"), "\n-- a project's own copy\n");
const ipad = join(scratch, "ipad");
mkdirSync(ipad);
const enrolledIpad = await login("iPad", ipad);
check("an iPad signs in from the command line", enrolledIpad.status === 0, enrolledIpad.stderr + enrolledIpad.stdout);
const accountDevices = () => JSON.parse(spawnSync(teaide, ["cloud", "devices", "--json"], { env: { ...process.env, TEAIDE_CONFIG: ipad }, encoding: "utf8", timeout: 30000 }).stdout).devices;
const foreignConfig = join(scratch, "foreign-config");
const foreignHome = join(scratch, "foreign-home");
mkdirSync(foreignConfig);
mkdirSync(foreignHome);
const foreignCore = start(teaide, [foreignProject, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "pipe"],
  env: { ...process.env, ...browsing, TEAIDE_CONFIG: foreignConfig, TEAIDE_HOME: foreignHome, TEAIDE_CLOUD: cloud },
});
foreignCore.stderr.on("data", (chunk) => process.stderr.write(chunk));
process.on("exit", () => foreignCore.kill());
const foreignUrl = await new Promise((r) => createInterface({ input: foreignCore.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
await page.goto(`${foreignUrl}&workspace=home`);
const cards = () => page.evaluate(() => [...document.querySelectorAll('[data-held^="consent:"]')].map((card) => card.innerText.replace(/\s+/g, " ")));
check("a project's own copy of Your devices loads: Home's top line says Sign in", await settled(() => document.querySelector("[data-account]")?.textContent.trim() === "Sign in", null, 60000));
const rightsCard = page.locator('[data-held^="consent:"]').filter({ hasText: "Allow Your devices to use these permissions?" });
check("the copy's rights ask first, with the permissions folded under Details", await settled(() => [...document.querySelectorAll('[data-held^="consent:"]')].some((card) => {
  const details = card.querySelector("details");
  return card.textContent.includes("Allow Your devices to use these permissions?") && details && !details.open && !card.innerText.includes("Project files:");
})));
await shoot("foreign-rights-1440");
await rightsCard.locator("summary").click();
const rights = await rightsCard.locator("details p").allTextContents();
check("Details lists each permission it asks for on its own line, and none it leaves out", !rights.some((line) => line.endsWith(": none")) && rights.some((line) => line.startsWith("Pair a phone or tablet")) && rights.some((line) => line.startsWith("Sign this computer in")), JSON.stringify(rights));
await rightsCard.locator("summary").click();
await rightsCard.locator('[data-answer="Allow"]').click();
await settled(() => document.querySelectorAll('[data-held^="consent:"]').length === 0);
await account().click();
for (let presses = 0; presses < 3; presses++) await sheet().locator('[data-press="Continue with GitHub"]').first().click({ noWaitAfter: true });
check(
  "pressed three times, Continue with GitHub says it waits for your answer",
  await settled(() => (document.querySelector(".hs-sheet-blocks")?.textContent ?? "").includes("Waiting for your answer…")),
);
await sleep(1500);
const asked = await cards();
check("three presses ask on one card, with nothing more behind it", asked.length === 1 && /Your devices asks: sign this computer in to your TeaIDE account/.test(asked[0]) && !/\+\d+ more/.test(asked[0]), JSON.stringify(asked));
await shoot("foreign-signin-waiting-1440");
await page.locator('[data-held^="consent:"] [data-answer="Allow once"]').first().click();
check("answered once, the sheet becomes Your devices", await settled(() => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Your devices"));
await sleep(2000);
check("no card remains", (await cards()).length === 0, JSON.stringify(await cards()));
const named = accountDevices().map((device) => device.name);
check("the account has exactly one device for this core, under its own name", named.filter((name) => name.startsWith(computer)).length === 1 && named.includes(computer), JSON.stringify(named));
check(
  "the sheet lists this computer once, as This device, and the iPad",
  await settled(
    (name) => {
      const rows = [...document.querySelectorAll(".hs-sheet-blocks .hs-row")].map((row) => row.textContent);
      return rows.filter((row) => row.startsWith(name)).length === 1 && rows.some((row) => row.startsWith(name) && row.includes("This device")) && rows.some((row) => row.startsWith("iPad"));
    },
    computer,
  ),
);
await page.locator('.hs-row[data-row="iPad"] [data-press="Revoke"]').click();
await page.locator('.hs-row-confirm [data-press="Revoke"]').click();
check(
  "Revoke asks on a card, and the iPad's row says it waits for your answer",
  await settled(() => [...document.querySelectorAll('[data-held^="consent:"]')].some((card) => /Your devices asks: remove the device “iPad”/.test(card.textContent)) && /Waiting for your answer…/.test(document.querySelector('.hs-row[data-row="iPad"]')?.textContent ?? "")),
);
await shoot("foreign-revoke-waiting-1440");
await page.locator('[data-held^="consent:"] [data-answer="Allow once"]').first().click();
check("allowed, the iPad's row goes", await settled(() => !document.querySelector('.hs-row[data-row="iPad"]')));
check("and the account no longer has the iPad", !accountDevices().some((device) => device.name === "iPad"));
await sleep(1000);
check("no card remains after the revoke", (await cards()).length === 0, JSON.stringify(await cards()));
check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
