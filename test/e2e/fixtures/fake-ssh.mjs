#!/usr/bin/env node
// A stand-in for ssh when no sshd can run: TEAIDE_SSH points the daemon at this file, which takes the same arguments.
// The "remote" is this machine. A master (-M -N -S socket) listens on the control socket as ssh's does; -O check,
// exit and forward speak to it; a command runs through sh -c and ends when the master ends, as a multiplexed ssh
// session does; a forward (-L socket:host:port) is a detached process that relays a Unix socket to the TCP port and
// ends with the master. While the file TEAIDE_FAKE_SSH_DOWN names exists, every call fails as an unreachable host.
import { spawn } from "node:child_process";
import { existsSync, rmSync } from "node:fs";
import { createServer, connect } from "node:net";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2);
const attached = (control) =>
  new Promise((resolve) => {
    const link = connect(control);
    link.once("connect", () => resolve(link));
    link.once("error", () => resolve(null));
  });
const whileUp = (link, end) => {
  link.on("close", end);
  link.on("error", end);
};

const down = process.env.TEAIDE_FAKE_SSH_DOWN;
if (down && existsSync(down) && args[0] !== "--forwarder") {
  process.stderr.write("ssh: connect to host fixture port 22: Connection refused\n");
  process.exit(255);
} else if (args[0] === "--forwarder") {
  const [, local, port, control] = args;
  const link = await attached(control);
  if (link === null) process.exit(255);
  rmSync(local, { force: true });
  const server = createServer((client) => {
    const upstream = connect(Number(port), "127.0.0.1");
    client.pipe(upstream).pipe(client);
    client.on("error", () => upstream.destroy());
    upstream.on("error", () => client.destroy());
  });
  server.listen(local);
  whileUp(link, () => {
    server.close();
    rmSync(local, { force: true });
    process.exit(0);
  });
} else {
  const valued = new Set(["-o", "-F", "-J", "-p", "-l", "-S", "-O", "-L"]);
  const options = {};
  const flags = new Set();
  let at = 0;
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
  if (flags.has("-M")) {
    rmSync(control, { force: true });
    const server = createServer((peer) => {
      peer.on("error", () => {});
      peer.on("data", (data) => {
        if (String(data).includes("exit")) {
          server.close();
          rmSync(control, { force: true });
          process.exit(0);
        }
      });
    });
    server.listen(control);
  } else if (options["-O"] === "check") {
    const link = await attached(control);
    process.exit(link === null ? 255 : 0);
  } else if (options["-O"] === "exit") {
    const link = await attached(control);
    if (link !== null) link.end("exit\n");
    setTimeout(() => process.exit(0), 100);
  } else if (options["-O"] === "forward") {
    const link = await attached(control);
    if (link === null) process.exit(255);
    link.destroy();
    const [local, , port] = options["-L"].split(":");
    spawn(process.execPath, [fileURLToPath(import.meta.url), "--forwarder", local, port, control], { detached: true, stdio: "ignore" }).unref();
    setTimeout(() => process.exit(0), 300);
  } else {
    const link = await attached(control);
    if (link === null) {
      process.stderr.write("ssh: connect to host fixture port 22: Connection refused\n");
      process.exit(255);
    }
    const child = spawn("/bin/sh", ["-c", command.join(" ")], { stdio: ["pipe", "pipe", "inherit"], cwd: process.env.HOME, detached: true });
    process.stdin.pipe(child.stdin);
    child.stdout.pipe(process.stdout);
    child.stdin.on("error", () => {});
    child.on("exit", (code) => process.exit(code ?? 255));
    whileUp(link, () => {
      try {
        process.kill(-child.pid, "SIGTERM");
      } catch {}
      process.exit(255);
    });
  }
}
