// The Linux release in fresh OrbStack machines (Ubuntu 24.04, one per processor), from dist/ as `make linux` leaves it:
// scripts/install.sh installs the .deb as root and the tarball as a person, both from file://dist with their checksums;
// the programs link nothing but glibc; a bare `teaide` with no desktop session says so and still
// serves the start screen, which headless Chrome on this Mac draws (Home and its dock) with no page errors; `teaide open`
// starts the daemon and a project core whose page draws too; ending `teaide` and the daemon leaves no TeaIDE process.
// Every run is on a scratch HOME and TEAIDE_HOME inside the machine; screenshots go to dist/linux-smoke-<arch>-*.png.
// Usage: node test/e2e/linux.mjs [MACHINE:ARCH ...]   (teaide-test-arm64:arm64 teaide-test-amd64:amd64 by default;
// a missing machine is created)
import { chromium } from "playwright-core";
import { execFileSync, spawn, spawnSync } from "node:child_process";
import { createInterface } from "node:readline";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const version = readFileSync(join(root, "VERSION"), "utf8").trim();
const dist = join(root, "dist");
const given = process.argv.slice(2).filter((argument) => /^[\w.-]+:(arm64|amd64)$/.test(argument));
const machines = (given.length ? given : ["teaide-test-arm64:arm64", "teaide-test-amd64:amd64"]).map((spec) => {
  const [name, arch] = spec.split(":");
  return { name, arch };
});
for (const { arch } of machines) {
  for (const file of [`teaide_${version}_${arch}.deb`, `teaide-${version}-linux-${arch}.tar.gz`, "SHA256SUMS"]) {
    if (!existsSync(join(dist, file))) {
      console.error(`dist/${file} is missing: run make linux`);
      process.exit(2);
    }
  }
}

const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
const inside = (machine, script, options = {}) =>
  spawnSync("orb", ["-m", machine, "sh", "-c", script, "sh", root, version], { encoding: "utf8", timeout: 600000, ...options });

for (const { name: machine, arch } of machines) {
  console.log(`\n${machine} (${arch})`);
  const listed = execFileSync("orb", ["list", "-q"], { encoding: "utf8" }).split("\n");
  if (!listed.includes(machine)) execFileSync("orb", ["create", "--arch", arch, "ubuntu:noble", machine], { stdio: "inherit" });

  const deb = inside(
    machine,
    `set -e
     sudo dpkg --purge teaide >/dev/null 2>&1 || true
     sudo env TEAIDE_DOWNLOAD_BASE="file://$1/dist" sh "$1/_build/default/scripts/install.sh"
     echo "version: $(teaide version)"
     echo "which: $(readlink -f "$(command -v teaide)")"
     echo "depends: $(dpkg-query -W -f '\${Depends}' teaide)"
     echo "desktop: $(test -f /usr/share/applications/teaide.desktop && echo yes)"
     echo "missing: $(ldd /opt/teaide/bin/teaide /opt/teaide/bin/teaide-mcp 2>&1 | grep -c 'not found\\|No such file' || true)"
     ldd /opt/teaide/bin/teaide | awk '{print "lib: " $1}'`,
  );
  const said = (key) => (deb.stdout.match(new RegExp(`^${key}: (.*)$`, "m")) ?? [])[1] ?? "";
  check("install.sh as root installs the .deb through apt, checksum verified", deb.status === 0 && said("which") === "/opt/teaide/bin/teaide", (deb.stderr || "").trim().split("\n").slice(-2).join(" | "));
  check(`teaide says version ${version}`, said("version").startsWith(`teaide ${version}`), said("version"));
  check("every library it links is installed", said("missing") === "0", deb.stdout.match(/^lib: .*$/gm)?.map((line) => line.slice(5)).join(" "));
  check("the .deb asks only for glibc and has a menu entry", /^libc6 \(>= 2\.\d+\)$/.test(said("depends")) && said("desktop") === "yes", said("depends"));

  const tarball = inside(
    machine,
    `set -e
     export HOME=$(mktemp -d /tmp/teaide-person.XXXXXX)
     TEAIDE_DOWNLOAD_BASE="file://$1/dist" sh "$1/_build/default/scripts/install.sh"
     echo "version: $("$HOME/.local/bin/teaide" version)"
     echo "desktop: $(grep '^Exec=' "$HOME/.local/share/applications/teaide.desktop")"
     echo "links: $(ldd "$HOME/.local/share/teaide/bin/teaide" "$HOME/.local/share/teaide/bin/teaide-mcp" | awk '$2 == "=>" {print $1}' | sort -u | tr '\n' ' ')"
     echo "home: $HOME"`,
  );
  const told = (key) => (tarball.stdout.match(new RegExp(`^${key}: (.*)$`, "m")) ?? [])[1] ?? "";
  check("install.sh as a person installs the tarball into ~/.local", tarball.status === 0 && told("version").startsWith(`teaide ${version}`), told("version") || tarball.stderr.trim());
  check("its menu entry starts the installed program", told("desktop") === `Exec=${told("home")}/.local/share/teaide/bin/teaide`, told("desktop"));
  check("its programs link nothing but glibc", told("links").trim().split(" ").every((library) => /^lib[cm]\.so\.6$/.test(library)), told("links"));
  const tampered = inside(
    machine,
    `set -e
     copy=$(mktemp -d /tmp/teaide-tampered.XXXXXX)
     cp "$1/dist/SHA256SUMS" "$1/dist/teaide-$2-linux-${arch}.tar.gz" "$copy/"
     printf x >> "$copy/teaide-$2-linux-${arch}.tar.gz"
     HOME=$(mktemp -d /tmp/teaide-person.XXXXXX) TEAIDE_DOWNLOAD_BASE="file://$copy" sh "$1/_build/default/scripts/install.sh"`,
  );
  check("a download that does not match SHA256SUMS installs nothing", tampered.status !== 0 && /does not match its checksum/.test(tampered.stderr), tampered.stderr.trim());

  const running = spawn(
    "orb",
    [
      "-m",
      machine,
      "sh",
      "-c",
      `scratch=$(mktemp -d /tmp/teaide-smoke.XXXXXX)
       mkdir -p "$scratch/home" "$scratch/work/smokeproject"
       git -C "$scratch/work/smokeproject" init -q && printf 'hello\\n' > "$scratch/work/smokeproject/README.md"
       echo "work: $scratch/work"
       cd "$scratch"
       env -u DISPLAY -u WAYLAND_DISPLAY HOME="$scratch/home" TEAIDE_HOME="$scratch/home/.teaide" GIT_CEILING_DIRECTORIES="$scratch" teaide &
       core=$!
       read -r _
       kill "$core"; wait "$core" 2>/dev/null
       HOME="$scratch/home" TEAIDE_HOME="$scratch/home/.teaide" teaide daemon stop >/dev/null 2>&1
       for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do pgrep -x teaide >/dev/null || break; sleep 0.5; done
       echo "ended: $(pgrep -x teaide | wc -l)"`,
    ],
    { stdio: ["pipe", "pipe", "pipe"] },
  );
  const lines = [];
  const stderr = [];
  createInterface({ input: running.stderr }).on("line", (line) => stderr.push(line));
  const printed = await new Promise((found) => {
    const seen = {};
    createInterface({ input: running.stdout }).on("line", (line) => {
      lines.push(line);
      if (line.startsWith("work: ")) seen.work = line.slice("work: ".length);
      if (line.startsWith("TeaIDE: ")) found({ ...seen, url: line.slice("TeaIDE: ".length) });
    });
    setTimeout(() => found(seen), 60000);
  });
  check("a bare teaide serves the start screen", /^http:\/\/127\.0\.0\.1:\d+\/\?token=[0-9a-f]+&launcher=1$/.test(printed.url ?? ""), (printed.url ?? "").replace(/token=[^&]+/, "token=…"));
  await new Promise((done) => setTimeout(done, 500));
  check("and says there is no desktop session to open it in", stderr.some((line) => /no desktop session/.test(line)), stderr.slice(-1)[0] ?? "");
  const page_ = inside(machine, `curl -fsS "${printed.url}" | grep -c 'main.js'`);
  check("its page answers inside the machine", page_.status === 0 && Number(page_.stdout.trim()) > 0);

  const browser = await chromium.launch({ channel: "chrome", headless: true });
  const errors = [];
  const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
  page.on("pageerror", (error) => errors.push(String(error)));
  const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  const reach = async (address) => {
    for (let tries = 0; tries < 20; tries++) {
      if (await page.goto(address, { timeout: 15000 }).then(() => true, () => false)) return true;
      await new Promise((done) => setTimeout(done, 500));
    }
    return false;
  };
  const reached = await reach(printed.url);
  check("this Mac reaches it through OrbStack's forwarded loopback", reached);
  const dock = () => [...document.querySelectorAll(".hs-dock [data-dock]")].filter((icon) => icon.checkVisibility()).map((icon) => icon.getAttribute("aria-label")).join();
  check("the start screen draws Home and its dock", reached && (await settled((expected) => [...document.querySelectorAll(".hs-dock [data-dock]")].filter((icon) => icon.checkVisibility()).map((icon) => icon.getAttribute("aria-label")).join() === expected, "Chats,Editor,Terminal,Store", 60000)), await page.evaluate(dock).catch(() => ""));
  await page.screenshot({ path: join(dist, `linux-smoke-${arch}-start.png`) });
  const opened = inside(
    machine,
    `scratch=$(dirname "${printed.work}")
     HOME="$scratch/home" TEAIDE_HOME="$scratch/home/.teaide" TEAIDE_TRUST=yes GIT_CEILING_DIRECTORIES="$scratch" teaide open "${printed.work}/smokeproject"`,
  );
  const project = (opened.stdout.match(/http:\/\/127\.0\.0\.1:\d+\/\?token=[0-9a-f]+/) ?? [])[0] ?? "";
  check("teaide open starts the daemon and a project core on Linux", opened.status === 0 && project !== "", (opened.stderr || opened.stdout).trim().split("\n").slice(-1)[0].replace(/token=[^&\s]+/, "token=…"));
  const shown = project !== "" && (await reach(project));
  check("the project's page draws Home and its dock", shown && (await settled(() => [...document.querySelectorAll(".hs-dock [data-dock]")].some((icon) => icon.checkVisibility()), null, 60000)), await page.evaluate(dock).catch(() => ""));
  await page.screenshot({ path: join(dist, `linux-smoke-${arch}-project.png`) });
  check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
  await browser.close();

  running.stdin.end();
  const ended = await new Promise((done) => {
    running.on("exit", () => done((lines.find((line) => line.startsWith("ended: ")) ?? "").slice("ended: ".length).trim()));
    setTimeout(() => done("timeout"), 30000);
  });
  check("ending teaide and the daemon leaves no TeaIDE process", ended === "0", `teaide processes left: ${ended}`);
}

const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
