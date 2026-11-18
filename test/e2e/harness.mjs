import { spawn } from "node:child_process";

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
});

for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"]) process.once(signal, () => process.exit(130));
