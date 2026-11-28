import { spawn } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const isolated = process.env.TEAIDE_CONFIG === undefined ? mkdtempSync(join(tmpdir(), "teaide-e2e-config-")) : undefined;
if (isolated !== undefined) process.env.TEAIDE_CONFIG = isolated;
// Secrets a test core makes stay in its own files, never in the person's Keychain
for (const [name, value] of [["TEAIDE_VAPID_STORE", "file"], ["TEAIDE_TEAM_STORE", "file"], ["TEAIDE_KEYCHAIN", "off"]]) if (process.env[name] === undefined) process.env[name] = value;

const started = new Set();

export const start = (program, args, options) => {
  const child = spawn(program, args, { ...options, detached: true });
  started.add(child);
  return child;
};

export const stop = (child) => child.kill("SIGTERM");

process.on("exit", () => {
  for (const child of started)
    try {
      process.kill(-child.pid, "SIGTERM");
    } catch {}
  if (isolated !== undefined) rmSync(isolated, { recursive: true, force: true });
});

for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"]) process.once(signal, () => process.exit(130));
