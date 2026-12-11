import { spawn } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const isolated = process.env.TEAIDE_CONFIG === undefined ? mkdtempSync(join(tmpdir(), "teaide-e2e-config-")) : undefined;
if (isolated !== undefined) process.env.TEAIDE_CONFIG = isolated;
// Secrets a test core makes stay in its own files, never in the person's Keychain
for (const name of ["TEAIDE_HOME", "TEAIDE_PROJECTS", "TEAIDE_PROJECT_SEARCH_ROOTS"]) if (process.env[name] === undefined) process.env[name] = mkdtempSync(join(tmpdir(), "teaide-e2e-" + name.toLowerCase().replaceAll("_", "-") + "-"));
for (const [name, value] of [["TEAIDE_VAPID_STORE", "file"], ["TEAIDE_TEAM_STORE", "file"], ["TEAIDE_KEYCHAIN", "off"]]) if (process.env[name] === undefined) process.env[name] = value;
// The fixture folders are the tests' own: a test core trusts its folder at start (trust.mjs unsets this to test the prompt)
if (process.env.TEAIDE_TRUST === undefined && isolated !== undefined) process.env.TEAIDE_TRUST = "yes";

const shipped = { "23-Timeline.elm": "IdeTimeline", "24-Search.elm": "IdeSearch", "25-Integrations.elm": "IdeIntegrations", "26-SourceControl.elm": "IdeSourceControl", "29-Debugger.elm": "IdeDebugger", "29-Problems.elm": "IdeProblems", "72-Terminals.elm": "IdeTerminals" };

export const widgetSource = (root, file) => {
  const own = shipped[file];
  const name = file.replace(/^\d+-/, "").replace(/\.elm$/, "");
  return own === undefined
    ? readFileSync(join(root, "demo/widgets", file), "utf8")
    : readFileSync(join(root, "packs/classic-ide", `${own}.elm`), "utf8").replace(`module ${own} exposing`, `module ${name} exposing`);
};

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
