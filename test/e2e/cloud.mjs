import { spawn, spawnSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { request } from "node:http";
import { createServer as tlsServer } from "node:tls";
import { connect as tcp } from "node:net";
import { randomBytes } from "node:crypto";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";

// Cloud end to end: a local cloud server started with --local-sign-in (sign-in by name, for testing; sign-in.mjs signs
// in with a provider), one person with two devices and another person with an account of her own. The Mac runs a core and keeps a link open;
// the iPhone (a second core home on this machine) opens the Mac's core with `teaide cloud connect`, over the relay and
// then direct, and gets a working /ws with the Mac core's own token. The cores reach the server only through a TLS front
// (as Caddy on the hosted machine), with a throwaway CA made for this run as the only root (TEAIDE_CLOUD_CA); a
// certificate for another host and one from another CA are refused.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const teaide = join(build, "core/bin/main.exe");
const server = join(build, "cloud/server/main.exe");
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (probe, timeout = 30000, every = 200) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await sleep(every);
  }
};

setTimeout(() => {
  console.log("FAIL  the run took more than four minutes");
  process.exit(1);
}, 240000).unref();

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-cloud-")));
const port = 20000 + Math.floor(Math.random() * 20000);
const plain = `http://127.0.0.1:${port}`;

const pki = join(scratch, "pki");
mkdirSync(pki);
const openssl = (args) => {
  const ran = spawnSync("openssl", args, { cwd: pki, encoding: "utf8" });
  if (ran.status !== 0) throw new Error(`openssl ${args.join(" ")}: ${ran.stderr}`);
};
writeFileSync(
  join(pki, "x509.cnf"),
  [
    "[req]",
    "distinguished_name = dn",
    "prompt = no",
    "[dn]",
    "CN = TeaIDE throwaway",
    "[ca]",
    "basicConstraints = critical, CA:TRUE",
    "keyUsage = critical, keyCertSign, cRLSign",
    "subjectKeyIdentifier = hash",
    "[loopback]",
    "basicConstraints = CA:FALSE",
    "keyUsage = critical, digitalSignature",
    "extendedKeyUsage = serverAuth",
    "subjectAltName = IP:127.0.0.1",
    "[elsewhere]",
    "basicConstraints = CA:FALSE",
    "keyUsage = critical, digitalSignature",
    "extendedKeyUsage = serverAuth",
    "subjectAltName = DNS:elsewhere.test",
    "",
  ].join("\n"),
);
const authority = (name) => openssl(["req", "-x509", "-config", "x509.cnf", "-subj", `/CN=TeaIDE throwaway ${name}`, "-extensions", "ca", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes", "-days", "2", "-keyout", `${name}.key`, "-out", `${name}.pem`]);
const leaf = (name, ca, extensions) => {
  openssl(["req", "-new", "-config", "x509.cnf", "-subj", `/CN=TeaIDE throwaway ${name}`, "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes", "-keyout", `${name}.key`, "-out", `${name}.csr`]);
  openssl(["x509", "-req", "-in", `${name}.csr`, "-CA", `${ca}.pem`, "-CAkey", `${ca}.key`, "-set_serial", String(Date.now()), "-days", "2", "-extfile", "x509.cnf", "-extensions", extensions, "-out", `${name}.pem`]);
  return { key: readFileSync(join(pki, `${name}.key`)), cert: readFileSync(join(pki, `${name}.pem`)) };
};
authority("ca");
authority("stranger-ca");
let carried = 0;
const broke = [];
const front = (identity) =>
  new Promise((done) => {
    const server = tlsServer(identity, (client) => {
      carried += 1;
      const upstream = tcp(port, "127.0.0.1");
      client.pipe(upstream);
      upstream.pipe(client);
      client.on("error", () => upstream.destroy());
      upstream.on("error", (error) => (broke.push(`the front could not reach the server: ${error.message}`), client.destroy()));
    });
    server.on("tlsClientError", () => {});
    server.listen(0, "127.0.0.1", () => done(`https://127.0.0.1:${server.address().port}`));
  });
const cloud = await front(leaf("loopback", "ca", "loopback"));
const wrongHost = await front(leaf("elsewhere", "ca", "elsewhere"));
const wrongRoot = await front(leaf("stranger", "stranger-ca", "loopback"));

const device = (name) => {
  const home = join(scratch, name);
  mkdirSync(join(home, "config"), { recursive: true });
  mkdirSync(join(home, "home"), { recursive: true });
  return { ...process.env, TEAIDE_CONFIG: join(home, "config"), TEAIDE_HOME: join(home, "home"), TEAIDE_CLOUD_CA: join(pki, "ca.pem") };
};
const mac = device("mac");
const iphone = device("iphone");
const laptop = device("laptop");
const run = (env, args) =>
  new Promise((done) => {
    const child = spawn(teaide, args, { env });
    const said = { stdout: "", stderr: "" };
    child.stdout.on("data", (chunk) => (said.stdout += chunk));
    child.stderr.on("data", (chunk) => (said.stderr += chunk));
    const limit = setTimeout(() => child.kill("SIGKILL"), 30000);
    child.on("close", (status) => (clearTimeout(limit), done({ ...said, status })));
  });
const output = (child) => {
  const said = { out: "", err: "" };
  child.stdout.on("data", (chunk) => (said.out += chunk));
  child.stderr.on("data", (chunk) => (said.err += chunk));
  return said;
};

const serverLog = output(start(server, ["--port", String(port), "--db", join(scratch, "cloud.sqlite"), "--local-sign-in"], { stdio: ["ignore", "pipe", "pipe"] }));
check("the cloud server starts", Boolean(await until(() => serverLog.out.includes(plain) || serverLog.err.includes(plain), 15000)), serverLog.out + serverLog.err);

const misnamed = await run(device("misnamed"), ["cloud", "login", "--name", "Gleb", "--server", wrongHost, "--device", "Mac"]);
check("a certificate for another host is refused", misnamed.status !== 0 && /certificate is not trusted/.test(misnamed.stderr + misnamed.stdout), misnamed.stderr + misnamed.stdout);
const foreign = await run(device("foreign"), ["cloud", "login", "--name", "Gleb", "--server", wrongRoot, "--device", "Mac"]);
check("a certificate from a CA the core does not trust is refused", foreign.status !== 0 && /certificate is not trusted/.test(foreign.stderr + foreign.stdout), foreign.stderr + foreign.stdout);
const { TEAIDE_CLOUD_CA: _root, ...rootlessEnv } = device("rootless");
const rootless = await run(rootlessEnv, ["cloud", "login", "--name", "Gleb", "--server", cloud, "--device", "Mac"]);
check("without the test root the system's roots refuse the throwaway CA", rootless.status !== 0 && /certificate is not trusted/.test(rootless.stderr + rootless.stdout), rootless.stderr + rootless.stdout);

const first = await run(mac, ["cloud", "login", "--name", "Gleb", "--server", cloud, "--device", "Mac"]);
const why = (said) => [said.stderr + said.stdout, ...broke.splice(0), "the server said: " + (serverLog.out + serverLog.err).slice(-800)].join("\n");
check("the first sign-in creates Gleb's account and enrols the Mac", first.status === 0, why(first));
const second = await run(iphone, ["cloud", "login", "--name", "Gleb", "--server", cloud, "--device", "iPhone"]);
check("signing in again as the same person enrols the iPhone", second.status === 0, second.stderr + second.stdout);
const stranger = await run(laptop, ["cloud", "login", "--name", "Mallory", "--server", cloud, "--device", "Laptop"]);
check("another name signs in to an account of its own", stranger.status === 0 && /as Mallory with a local sign-in/.test(stranger.stdout), stranger.stderr + stranger.stdout);
const listed = await run(iphone, ["cloud", "devices", "--json"]);
const names = (() => {
  try {
    return JSON.parse(listed.stdout).devices.map((d) => d.name).sort();
  } catch {
    return [];
  }
})();
check("cloud devices lists the Mac and the iPhone", JSON.stringify(names) === JSON.stringify(["Mac", "iPhone"]), listed.stdout + listed.stderr);

const project = join(scratch, "project");
mkdirSync(project);
const core = output(start(teaide, ["core", project], { env: { ...mac, TEAIDE_TRUST: "yes" }, stdio: ["ignore", "pipe", "pipe"] }));
const token = await until(() => core.out.match(/token=([0-9a-f]+)/)?.[1], 60000);
check("the Mac's core starts", Boolean(token), core.out + core.err);
check("the Mac's core links to the cloud", Boolean(await until(() => /cloud: linked/.test(core.err), 30000)), core.err);

const get = (base, path) =>
  new Promise((done) => {
    const asked = request(`${base}${path}`, { timeout: 8000 }, (response) => {
      let body = "";
      response.on("data", (chunk) => (body += chunk));
      response.on("end", () => done({ status: response.statusCode, body }));
    });
    asked.on("timeout", () => asked.destroy());
    asked.on("error", () => done({ status: 0, body: "" }));
    asked.end();
  });

const socket = (base) =>
  new Promise((done) => {
    const asked = request(`${base}/ws?token=${token}`, {
      timeout: 10000,
      headers: { Connection: "Upgrade", Upgrade: "websocket", "Sec-WebSocket-Version": "13", "Sec-WebSocket-Key": randomBytes(16).toString("base64"), Origin: base },
    });
    asked.on("upgrade", (_response, stream, head) => {
      let heard = Buffer.alloc(0);
      stream.setTimeout(10000, () => (stream.destroy(), done("no frame")));
      const hear = (chunk) => {
        heard = Buffer.concat([heard, chunk]);
        const length = heard.length < 2 ? 0 : heard[1] & 0x7f;
        if (heard.length < 2 || (length === 126 && heard.length < 4) || (length === 127 && heard.length < 10)) return;
        const [start, size] = length === 126 ? [4, heard.readUInt16BE(2)] : length === 127 ? [10, Number(heard.readBigUInt64BE(2))] : [2, length];
        if (heard.length >= start + size) {
          stream.destroy();
          done(heard.subarray(start, start + size).toString("utf8"));
        }
      };
      stream.on("data", hear);
      hear(head);
    });
    asked.on("response", (response) => done(`refused ${response.statusCode}`));
    asked.on("timeout", () => asked.destroy());
    asked.on("error", (error) => done(`error ${error.message}`));
    asked.end();
  });

const connect = async (route, label) => {
  const child = start(teaide, ["cloud", "connect", "Mac", ...route], { env: iphone, stdio: ["ignore", "pipe", "pipe"] });
  const said = output(child);
  const base = await until(() => said.out.match(/(http:\/\/127\.0\.0\.1:\d+)/)?.[1], 30000);
  check(`${label}: cloud connect prints a local address for the Mac's core`, Boolean(base), said.out + said.err);
  if (!base) return { child, said };
  const pages = [];
  for (let i = 0; i < 6; i++) pages.push(await get(base, "/device"));
  check(`${label}: six requests in a row all get the Mac core's own answer`, pages.every((page) => page.status === 401 && /device_unpaired/.test(page.body)), JSON.stringify(pages));
  const first = await socket(base);
  check(`${label}: /ws with the Mac core's token is admitted`, /member\.admitted/.test(first), first.slice(0, 200));
  const refused = await new Promise((done) => {
    const asked = request(`${base}/ws?token=wrong`, { timeout: 10000, headers: { Connection: "Upgrade", Upgrade: "websocket", "Sec-WebSocket-Version": "13", "Sec-WebSocket-Key": randomBytes(16).toString("base64"), Origin: base } });
    asked.on("upgrade", (_r, stream) => (stream.destroy(), done("upgraded")));
    asked.on("timeout", () => asked.destroy());
    asked.on("response", (response) => done(String(response.statusCode)));
    asked.on("error", (error) => done(`error ${error.message}`));
    asked.end();
  });
  check(`${label}: the Mac core still demands its own token`, refused !== "upgraded", refused);
  return { child, said };
};

const relayed = await connect(["--relay"], "relay");
check("relay: the iPhone says the connection goes through the relay", /through the relay/.test(relayed.said.err), relayed.said.err);
check("relay: the server relayed the stream", /relay: iPhone opens/.test(serverLog.out + serverLog.err), "");
relayed.child.kill("SIGTERM");

const direct = await connect([], "direct");
check("direct: the iPhone reaches the Mac's core directly", /goes direct to/.test(direct.said.err), direct.said.err);
direct.child.kill("SIGTERM");
check("every request, the link and the relayed stream went through the TLS front", carried >= 8 && /cloud: linked to https:\/\/127\.0\.0\.1:/.test(core.err), `carried ${carried}`);

const sqlite = readFileSync(join(scratch, "cloud.sqlite")).toString("latin1");
check("the server's database holds no session or challenge secret in the clear", !/acct\.|dev\./.test(sqlite), "");

const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
