import { chromium } from "playwright-core";
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import { request } from "node:http";

const server = spawn(process.argv[2], [process.argv[3]], { stdio: ["ignore", "pipe", "inherit"] });
const url = await new Promise((r) => createInterface({ input: server.stdout }).once("line", r));
const { origin, port, searchParams } = new URL(url);
const token = searchParams.get("token");

const upgrade = (path, headers) =>
  new Promise((done) => {
    const req = request({ host: "127.0.0.1", port, path, headers: { Connection: "Upgrade", Upgrade: "websocket", "Sec-WebSocket-Version": "13", "Sec-WebSocket-Key": "dGhlIHNhbXBsZSBub25jZQ==", ...headers } });
    req.on("upgrade", (res, socket) => { socket.destroy(); done(res.statusCode); });
    req.on("response", (res) => { res.resume(); done(res.statusCode); });
    req.on("error", (e) => done(e.code));
    req.end();
  });

const security = {
  "no token → 403": (await upgrade("/ws", { Origin: origin })) === 403,
  "wrong token → 403": (await upgrade("/ws?token=" + "0".repeat(64), { Origin: origin })) === 403,
  "foreign Origin with right token → 403": (await upgrade("/ws?token=" + token, { Origin: "http://evil.example" })) === 403,
  "no Origin with right token → 403": (await upgrade("/ws?token=" + token, {})) === 403,
  "right Origin + token → 101": (await upgrade("/ws?token=" + token + "&since=3000", { Origin: origin })) === 101,
};
for (const [k, v] of Object.entries(security)) console.log(`${v ? "PASS" : "FAIL"}  ${k}`);

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
const read = () => page.evaluate(() => Object.fromEntries(["last", "received", "gaps", "repeats", "reconnects", "garbled"].map((k) => [k, Number(document.getElementById(k).textContent)])));
const started = Date.now();
await page.goto(url);
await page.waitForFunction(() => Number(document.getElementById("last").textContent) >= 400);
const beforeDrop = await read();
await page.evaluate(() => window.__ws.close());
await page.waitForFunction(() => Number(document.getElementById("last").textContent) >= 1000, null, { timeout: 30000 });
const paced = Date.now() - started;
await page.waitForFunction(() => Number(document.getElementById("last").textContent) >= 3000, null, { timeout: 30000 });
const final = await read();
console.log({ beforeDrop, final, "ms to seq 1000 (paced at 100/s)": paced, errors });
console.log(`${final.last === 3000 && final.received === 3000 && final.gaps === 0 && final.repeats === 0 && final.garbled === 0 ? "PASS" : "FAIL"}  3000 events, in order, none lost, none repeated, across one forced reconnect (log.since)`);
await browser.close();
server.kill();
