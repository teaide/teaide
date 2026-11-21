#!/usr/bin/env node
// A stand-in for ssh when no sshd can run: TEAIDE_SSH points the daemon at this file, which takes the same arguments.
// The "remote" is this machine. A master (-M -N -S socket) is a process that keeps a pid file at the control path;
// -O check/exit/forward speak to it; a command runs through sh -c and dies with its master, as a multiplexed ssh
// session does; a forward (-L socket:host:port) is a detached process that relays a Unix socket to the TCP port and
// ends when the master ends.
import { spawn } from "node:child_process";
import { existsSync, readFileSync, writeFileSync, rmSync } from "node:fs";
import { createServer, connect } from "node:net";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2);
const alive = (pid) => {
  if (!(pid > 0)) return false;
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
};

if (args[0] === "--forwarder") {
  const [, local, port, master] = args;
  rmSync(local, { force: true });
  const server = createServer((client) => {
    const upstream = connect(Number(port), "127.0.0.1");
    client.pipe(upstream).pipe(client);
    client.on("error", () => upstream.destroy());
    upstream.on("error", () => client.destroy());
  });
  server.listen(local);
  setInterval(() => {
    if (!alive(Number(master))) {
      server.close();
      rmSync(local, { force: true });
      process.exit(0);
    }
  }, 200);
} else {
  const valued = new Set(["-o", "-F", "-J", "-p", "-l", "-S", "-O", "-L"]);
  const options = {};
  let at = 0;
  const flags = new Set();
  while (at < args.length && args[at] !== "--") {
    if (valued.has(args[at])) {
      options[args[at]] = args[at + 1];
      at += 2;
    } else {
      flags.add(args[at]);
      at += 1;
    }
  }
  const [, , ...command] = args.slice(at);
  const control = options["-S"];
  const master = () => (control && existsSync(control) ? Number(readFileSync(control, "utf8")) : 0);
  if (flags.has("-M")) {
    writeFileSync(control, String(process.pid));
    const end = () => {
      rmSync(control, { force: true });
      process.exit(0);
    };
    process.on("SIGTERM", end);
    process.on("SIGINT", end);
    setInterval(() => {}, 1 << 30);
  } else if (options["-O"] === "check") process.exit(alive(master()) ? 0 : 255);
  else if (options["-O"] === "exit") {
    if (alive(master())) process.kill(master(), "SIGTERM");
    process.exit(0);
  } else if (options["-O"] === "forward") {
    if (!alive(master())) process.exit(255);
    const [local, , port] = options["-L"].split(":");
    spawn(process.execPath, [fileURLToPath(import.meta.url), "--forwarder", local, port, String(master())], { detached: true, stdio: "ignore" }).unref();
    setTimeout(() => process.exit(0), 300);
  } else {
    const owner = master();
    if (!alive(owner)) {
      process.stderr.write("ssh: connect to host fixture port 22: Connection refused\n");
      process.exit(255);
    }
    const child = spawn("/bin/sh", ["-c", command.join(" ")], { stdio: "inherit", cwd: process.env.HOME });
    child.on("exit", (code) => process.exit(code ?? 255));
    setInterval(() => {
      if (!alive(owner)) {
        child.kill("SIGTERM");
        process.exit(255);
      }
    }, 200);
  }
}
