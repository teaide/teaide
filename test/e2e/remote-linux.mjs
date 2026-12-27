// `teaide remote` from this Mac to a Linux host of another platform: an Ubuntu 22.04 container (OrbStack or Docker) with
// sshd and a person who is not root. The release's tarball and SHA256SUMS are served from a local HTTP server
// ($TEAIDE_DOWNLOAD_BASE), never from the internet. With no release for the version, the connect fails with exit 12 and
// names the bundle route. With no curl or wget on the host, this machine downloads the tarball and copies it over ssh;
// once the host has curl, it downloads the tarball itself; each time the build lands in <remote home>/versions/<build>,
// the remote daemon starts and a project opens, and its page answers through the loopback port; its terminal asks before
// anything runs from the project and opens once allowed. A second connect finds
// the version there and installs nothing; a download that breaks goes on from where it broke, over ssh when its line is gone; another version there with no release to replace it is refused by name; a tarball that does not match SHA256SUMS is refused.
// Every ssh file is a scratch one (--ssh-config, its own key and known_hosts); the container is removed at the end.
// Usage: node remote-linux.mjs [build dir] [tarball]   (dist/teaide-<VERSION>-linux-arm64.tar.gz by default: `make linux`)
import "./lifetime.mjs";
import { execFileSync, spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { networkInterfaces, tmpdir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const version = readFileSync(join(root, "VERSION"), "utf8").trim();
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const tarball = resolve(process.argv[3] ?? join(root, "dist", `teaide-${version}-linux-arm64.tar.gz`));
const arch = basename(tarball).includes("-amd64.") ? "amd64" : "arm64";
const core = join(build, "core/bin/main.exe");
for (const file of [core, tarball]) {
  if (!existsSync(file)) {
    console.error(`${file} is missing (the tarball: make linux, for version ${version})`);
    process.exit(2);
  }
}

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-rl-")));
const container = `teaide-remote-e2e-${process.pid}`;
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const served = join(scratch, "served");
const listing = (folder, digest) => {
  mkdirSync(join(served, folder), { recursive: true });
  copyFileSync(tarball, join(served, folder, basename(tarball)));
  writeFileSync(join(served, folder, "SHA256SUMS"), `${"0".repeat(64)}  install.sh\n${digest}  ${basename(tarball)}\n`);
};
listing("good", createHash("sha256").update(readFileSync(tarball)).digest("hex"));
listing("bad", "1".repeat(64));
const log = join(scratch, "served.log");
writeFileSync(log, "");
// The server runs in a process of its own: this one blocks in spawnSync while teaide downloads from it.
const serving = spawn(
  process.execPath,
  [
    "-e",
    `const { createServer } = require("node:http");
     const { appendFileSync, existsSync, readFileSync } = require("node:fs");
     const { join } = require("node:path");
     const [served, log] = process.argv.slice(1);
     const server = createServer((request, response) => {
       const path = join(served, decodeURIComponent(new URL(request.url, "http://x").pathname));
       appendFileSync(log, JSON.stringify({ method: request.method, path: request.url, from: request.socket.remoteAddress.replace(/^::ffff:/, "") }) + "\\n");
       const line = /^\\/(broken|gone)\\/(.*)$/.exec(new URL(request.url, "http://x").pathname);
       if (line) {
         const whole = readFileSync(join(served, "good", line[2]));
         const host = /^curl\\//.test(request.headers["user-agent"] ?? "");
         if (!line[2].endsWith(".tar.gz") || request.method === "HEAD" || !host) return response.writeHead(200, { "content-length": whole.length }).end(request.method === "HEAD" ? undefined : whole);
         const from = Number(/bytes=(\\d+)-/.exec(request.headers.range ?? "")?.[1] ?? 0);
         const given = line[1] === "gone" && from > 0 ? 0 : Math.min(whole.length - from, Math.ceil(whole.length / 3));
         appendFileSync(log, JSON.stringify({ line: line[1], from, given }) + "\\n");
         response.writeHead(from > 0 ? 206 : 200, { "content-length": whole.length - from, ...(from > 0 ? { "content-range": \`bytes \${from}-\${whole.length - 1}/\${whole.length}\` } : {}) });
         return response.write(whole.subarray(from, from + given), () => setTimeout(() => (from + given === whole.length ? response.end() : request.socket.destroy()), 300));
       }
       if (!path.startsWith(served + "/") || !existsSync(path)) return response.writeHead(404).end("not found");
       response.writeHead(200, { "content-type": "application/octet-stream" }).end(readFileSync(path));
     });
     server.listen(0, "0.0.0.0", () => console.log(server.address().port));`,
    served,
    log,
  ],
  { stdio: ["ignore", "pipe", "inherit"] },
);
const port = await new Promise((ready) => serving.stdout.once("data", (data) => ready(Number(String(data).trim()))));
const fetched = () => readFileSync(log, "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line));

const run = (program, args, options = {}) => spawnSync(program, args, { encoding: "utf8", timeout: 600000, ...options });
const docker = (...args) => run("docker", args);
const inside = (script) => docker("exec", container, "sh", "-c", script);

let ok = false;
const homes = [];
try {
  const key = join(scratch, "key");
  execFileSync("ssh-keygen", ["-q", "-t", "ed25519", "-N", "", "-f", key]);
  const started = docker(
    "run", "-d", "--platform", `linux/${arch}`, "--name", container, "-p", "127.0.0.1::22", "ubuntu:22.04", "sh", "-c",
    `set -e
     export DEBIAN_FRONTEND=noninteractive
     apt-get update -q >/dev/null && apt-get install -y -q --no-install-recommends openssh-server git ca-certificates >/dev/null
     useradd -m -s /bin/bash person
     mkdir -p /home/person/.ssh /home/person/project /run/sshd
     echo "${readFileSync(key + ".pub", "utf8").trim()}" > /home/person/.ssh/authorized_keys
     echo "a project on the host" > /home/person/project/README.md
     chown -R person:person /home/person && chmod 700 /home/person/.ssh
     exec /usr/sbin/sshd -D -e`,
  );
  if (started.status !== 0) throw new Error("docker run: " + started.stderr);
  const sshPort = docker("port", container, "22").stdout.trim().split(":").pop();
  const config = join(scratch, "ssh_config");
  writeFileSync(
    config,
    `Host linux-e2e\n  HostName 127.0.0.1\n  Port ${sshPort}\n  User person\n  IdentityFile ${key}\n  IdentitiesOnly yes\n  UserKnownHostsFile ${join(scratch, "known_hosts")}\n`,
  );
  const ready = Date.now() + 300000;
  while (run("ssh", ["-F", config, "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new", "linux-e2e", "true"]).status !== 0) {
    if (Date.now() > ready) throw new Error("sshd did not come up: " + docker("logs", container).stderr.slice(-2000));
    await new Promise((wake) => setTimeout(wake, 2000));
  }
  check("the container runs sshd for a person who is not root", inside("id -u person").stdout.trim() !== "0");

  const connect = (name, base, remoteHome) => {
    const home = join(scratch, name);
    homes.push(home);
    const env = {
      ...process.env,
      TEAIDE_HOME: home,
      TEAIDE_CONFIG: join(scratch, name + "-config"),
      XDG_CONFIG_HOME: join(scratch, name + "-xdg"),
      TEAIDE_KEYCHAIN: "off",
      TEAIDE_DOWNLOAD_BASE: base,
    };
    const started = Date.now();
    const said = run(core, ["remote", "person@linux-e2e:/home/person/project", "--ssh-config", config, "--remote-home", remoteHome], { env });
    for (const line of said.stderr.split("\n").filter(Boolean)) console.log(`      ${name}: ${line.slice(0, 300)}`);
    return { ...said, env, seconds: Math.round((Date.now() - started) / 1000) };
  };
  const answers = (url) => run("curl", ["-s", "-o", "/dev/null", "-w", "%{http_code}", url]).stdout === "200";
  const opened = (said) => (said.stdout.match(/^(http:\/\/127\.0\.0\.1:\d+\S*)$/m) ?? [])[1];
  const installing = (said) => said.stderr.split("\n").filter((line) => line.includes("Installing TeaIDE"));
  const tarballs = (from) => fetched().filter((entry) => entry.method === "GET" && entry.path.endsWith(".tar.gz") && from(entry.from)).length;
  const local = (address) => address === "127.0.0.1";
  const platform = arch === "amd64" ? "Linux x86_64" : "Linux aarch64";

  const none = connect("none", `http://127.0.0.1:${port}/missing`, ".teaide-none");
  check(
    "with no release of this version, the connect fails with exit 12 and names the bundle route",
    none.status === 12 && /teaide bundle/.test(none.stdout + none.stderr),
    `exit ${none.status}: ${(none.stdout + none.stderr).trim().slice(-400)}`,
  );

  const before = tarballs(local);
  const copied = connect("copied", `http://127.0.0.1:${port}/good`, ".teaide-copied");
  check("without curl or wget there, it connects and opens the project", copied.status === 0 && opened(copied), `exit ${copied.status}: ${copied.stderr.trim().slice(-600)}`);
  check(
    `the progress says it installs TeaIDE ${version} for ${platform}, downloaded here`,
    installing(copied).some((line) => line.includes(`TeaIDE ${version} for ${platform} on linux-e2e`) && line.includes("downloaded here")),
    installing(copied).join(" | ") || copied.stderr.trim().slice(-300),
  );
  check("this machine downloaded the tarball once", tarballs(local) - before === 1, `${tarballs(local) - before}`);
  const tree = inside(`cd /home/person/.teaide-copied && readlink current && cat current/VERSION && ls current/bin && test -s current/MANIFEST && echo manifest && sha256sum current/MANIFEST`).stdout;
  const build = (tree.match(/^versions\/([0-9a-f]{64})$/m) ?? [])[1];
  check(
    "it is unpacked to <remote home>/versions/<build>, its manifest's digest, owned by the person",
    build && tree.includes(version) && tree.includes("teaide-mcp") && tree.includes("manifest") && tree.includes(`${build}  current/MANIFEST`) &&
      inside(`stat -c %U /home/person/.teaide-copied/versions/${build}`).stdout.trim() === "person",
    tree,
  );
  check("the remote daemon runs from it as the person", /person .*\.teaide-copied\/current\/bin\/teaide daemon/.test(inside("ps -eo user,args").stdout));
  check("the project's page answers through the loopback port", opened(copied) && answers(opened(copied)), opened(copied));

  const browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto(opened(copied));
  await page.locator('[data-dock="view:terminal"]:visible').first().click();
  const asks = page.getByRole("dialog", { name: "Let TeaIDE run code from project?" });
  check("the terminal of a project nothing has run from asks first", await asks.waitFor({ timeout: 20000 }).then(() => true, () => false));
  await asks.getByRole("button", { name: /^Allow running code in / }).click({ timeout: 5000 });
  const prompt = page.locator(".xterm-rows", { hasText: /person@.*project/ }).first();
  check("once allowed, the same terminal opens on the host", await prompt.waitFor({ timeout: 30000 }).then(() => true, () => false), await page.locator(".xterm-rows").first().innerText());
  await browser.close();

  run(core, ["disconnect", "linux-e2e"], { env: copied.env });
  const again = connect("copied", `http://127.0.0.1:${port}/good`, ".teaide-copied");
  check(
    "a second connect finds the version there and installs nothing",
    again.status === 0 && installing(again).length === 0 && inside("ls /home/person/.teaide-copied/versions | wc -l").stdout.trim() === "1",
    `exit ${again.status} ${installing(again).join(" | ")} ${again.stderr.trim().slice(-300)}`,
  );

  run(core, ["disconnect", "linux-e2e"], { env: copied.env });
  inside("cd /home/person/.teaide-copied/current && echo 0.0.1 > VERSION");
  const stale = connect("stale", `http://127.0.0.1:${port}/missing`, ".teaide-copied");
  check(
    "another version there that cannot be brought up to date is not used: the connect fails and names it",
    stale.status === 12 && /it holds TeaIDE 0\.0\.1/.test(stale.stdout + stale.stderr),
    `exit ${stale.status}: ${(stale.stdout + stale.stderr).trim().slice(-400)}`,
  );

  const curl = inside("DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends curl >/dev/null && echo yes");
  const addresses = Object.values(networkInterfaces()).flat().filter((entry) => entry.family === "IPv4" && !entry.internal).map((entry) => entry.address);
  const reachable = addresses.find((address) => inside(`curl -fsS -m 5 -o /dev/null http://${address}:${port}/good/SHA256SUMS && echo yes`).stdout.includes("yes"));
  check("the container gets curl and reaches this machine's server", curl.stdout.includes("yes") && reachable, addresses.join(" "));
  const fetchedBefore = tarballs(() => true);
  const there = connect("there", `http://${reachable}:${port}/good`, ".teaide-there");
  check("with curl there, it connects and opens the project", there.status === 0 && opened(there) && answers(opened(there)), `exit ${there.status}: ${there.stderr.trim().slice(-600)}`);
  check(
    "the progress says the host downloads it",
    installing(there).some((line) => line.includes(`TeaIDE ${version} for ${platform}`) && line.includes("the host downloads it")) &&
      !installing(there).some((line) => line.includes("downloaded here")),
    installing(there).join(" | "),
  );
  check("the tarball was downloaded once more, by the host alone", tarballs(() => true) - fetchedBefore === 1, `${tarballs(() => true) - fetchedBefore}`);

  const size = readFileSync(tarball).length;
  const sent = (line) => fetched().filter((entry) => entry.line === line && entry.given > 0);
  const broken = connect("broken", `http://${reachable}:${port}/broken`, ".teaide-broken");
  check("a line that breaks twice on the way: it connects and opens the project", broken.status === 0 && opened(broken) && answers(opened(broken)), `exit ${broken.status}: ${broken.stderr.trim().slice(-600)}`);
  check("and no byte the host has is sent again", sent("broken").length === 3 && sent("broken").reduce((sum, each) => sum + each.given, 0) === size, JSON.stringify(sent("broken")));
  const gone = connect("gone", `http://${reachable}:${port}/gone`, ".teaide-gone");
  check("a line that breaks for good: the rest comes from this machine and the project opens", gone.status === 0 && opened(gone) && answers(opened(gone)), `exit ${gone.status}: ${gone.stderr.trim().slice(-600)}`);
  check("the host kept the third it had", sent("gone").length === 1 && installing(gone).some((line) => line.includes("downloaded here")), JSON.stringify([sent("gone"), installing(gone)]));

  const bad = connect("bad", `http://${reachable}:${port}/bad`, ".teaide-bad");
  check(
    "a tarball that does not match SHA256SUMS is refused and nothing is installed",
    bad.status === 12 && /checksum_mismatch/.test(bad.stdout + bad.stderr) && inside("ls /home/person/.teaide-bad/versions 2>/dev/null | wc -l").stdout.trim() === "0",
    `exit ${bad.status}: ${(bad.stdout + bad.stderr).trim().slice(-300)}`,
  );
  ok = results.every((result) => result.ok);
} catch (error) {
  console.error(error);
} finally {
  for (const home of homes) run(core, ["daemon", "stop"], { env: { ...process.env, TEAIDE_HOME: home }, timeout: 30000 });
  docker("rm", "-f", container);
  serving.kill();
  rmSync(scratch, { recursive: true, force: true, maxRetries: 20, retryDelay: 250 });
}
console.log(`\n${results.filter((result) => result.ok).length}/${results.length} passed`);
process.exit(ok ? 0 : 1);
