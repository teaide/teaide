// Carbon's own token checker in the gate (docs/design/DESIGN.md §14): stylelint-plugin-carbon-tokens (MIT), its
// recommended preset, over the shell's stylesheets (shell/www/*.css), so spacing, colour, type and motion come only from
// Carbon's tokens. A ratchet like surfaces.mjs: carbon-tokens.baseline holds the finding count per rule and file, as
// <rule> <count> <file>, and the run fails when a count rises. `--lower` writes this run's counts (it refuses while one
// rose). Usage: node carbon-tokens.mjs [--lower]; CARBON_TOKENS_ALL=1 prints every finding.
import stylelint from "stylelint";
import { existsSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

process.env.IBM_TELEMETRY_DISABLED = "true";
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const baselineFile = join(here, "carbon-tokens.baseline");
// A sheet Law 0 admits as a closed set (`sheet <file>` in shell/law0/allowed, DESIGN.md §14) is not checked here either.
const admitted = readFileSync(join(root, "shell/law0/allowed"), "utf8")
  .split("\n")
  .map((line) => line.trim().split(/\s+/))
  .flatMap(([kind, file]) => (kind === "sheet" ? [file] : []));
const sheets = readdirSync(join(root, "shell/www"))
  .filter((name) => name.endsWith(".css") && name !== "kit.css" && !admitted.includes(name))
  .sort()
  .map((name) => join(root, "shell/www", name));
const { results } = await stylelint.lint({
  files: sheets,
  config: {
    plugins: ["stylelint-plugin-carbon-tokens"],
    extends: ["stylelint-plugin-carbon-tokens/recommended"],
    // the shell's sheets are plain CSS: Carbon's tokens come as its custom properties (var(--cds-spacing-05))
    rules: Object.fromEntries(["layout-use", "theme-use", "theme-layer-use", "type-use", "motion-duration-use", "motion-easing-use"].map((rule) => [`carbon/${rule}`, [true, { severity: "error", acceptCarbonCustomProp: true, ...(rule === "theme-use" ? { validateGradients: "recommended" } : {}) }]])),
  },
  configBasedir: here,
});

// A sheet that does not parse is skipped by every rule, so its findings would count as none.
const unread = results.flatMap((result) => result.warnings.filter((warning) => warning.rule === "CssSyntaxError").map((warning) => `${relative(root, result.source)}:${warning.line} ${warning.text}`));
for (const problem of unread) console.log(`FAIL  does not parse, so nothing in it is checked: ${problem}`);
const counts = new Map();
for (const result of results)
  for (const warning of result.warnings) {
    if (!warning.rule.startsWith("carbon/")) continue;
    const key = `${warning.rule} ${relative(root, result.source)}`;
    counts.set(key, (counts.get(key) ?? 0) + 1);
    if (process.env.CARBON_TOKENS_ALL === "1") console.log(`      ${relative(root, result.source)}:${warning.line} ${warning.text}`);
  }

const baseline = new Map(
  existsSync(baselineFile)
    ? readFileSync(baselineFile, "utf8")
        .split("\n")
        .filter((line) => line.trim() !== "" && !line.startsWith("#"))
        .map((line) => line.match(/^(\S+) (\d+) (.+)$/))
        .map(([, rule, count, file]) => [`${rule} ${file}`, Number(count)])
    : [],
);
const risen = [...counts].filter(([key, count]) => count > (baseline.get(key) ?? 0));
const fallen = [...baseline].filter(([key, count]) => (counts.get(key) ?? 0) < count);
for (const [key, count] of risen) console.log(`FAIL  ${key}: rose from ${baseline.get(key) ?? 0} to ${count}`);
const total = [...counts.values()].reduce((sum, count) => sum + count, 0);
const perRule = {};
for (const [key, count] of counts) perRule[key.split(" ")[0]] = (perRule[key.split(" ")[0]] ?? 0) + count;
console.log(`carbon tokens: ${total} findings (${Object.entries(perRule).map(([rule, count]) => `${rule} ${count}`).join(", ")})`);
if (process.argv.includes("--lower")) {
  if (risen.length && baseline.size) console.log(`carbon tokens: refusing to write a baseline that lets ${risen.length} count${risen.length === 1 ? "" : "s"} rise`);
  else {
    const lines = [...counts].filter(([, count]) => count > 0).map(([key, count]) => `${key.split(" ")[0]} ${count} ${key.split(" ").slice(1).join(" ")}`).sort();
    writeFileSync(baselineFile, `# Carbon's token checker's ratchet (test/e2e/carbon-tokens.mjs): findings per rule and stylesheet, as\n# <rule> <count> <file>. Every count may only fall. Lower it with \`node carbon-tokens.mjs --lower\`.\n${lines.join("\n")}\n`);
    console.log(`carbon tokens: wrote ${lines.length} counts to carbon-tokens.baseline`);
  }
} else if (fallen.length) console.log(`carbon tokens: ${fallen.length} count${fallen.length === 1 ? "" : "s"} fell below the baseline; lower it with \`node carbon-tokens.mjs --lower\``);
process.exit(unread.length > 0 || (risen.length > 0 && !(process.argv.includes("--lower") && baseline.size === 0)) ? 1 : 0);
