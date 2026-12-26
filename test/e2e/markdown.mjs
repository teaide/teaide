// The reader of an agent's Markdown (shell/src/Document.elm, drawn by Markdown.elm) under fast-check in headless Chrome
// (test/e2e/markdown/Answered.elm): random answers, whole or cut off anywhere as they are while they stream. Whatever
// the text, nothing in it becomes HTML of its own, a link is only an http(s) address, a file is only one inside the
// checkout; every word that came is on the screen; a table's rows are as wide as its header; code is kept to the letter.
// Usage: node markdown.mjs. Needs $DARTEA.
import "./lifetime.mjs";
import fc from "fast-check";
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const runs = 300 * Math.max(1, Number(process.env.PBT_COUNT ?? 1));
const seed = Number(process.env.PBT_SEED ?? Date.now() % 2 ** 31);
console.log(`PBT_SEED=${seed}`);

const out = join(mkdtempSync(join(tmpdir(), "teaide-markdown-")), "answered.js");
execFileSync(process.env.DARTEA ?? join(homedir(), "Home/dartea/_build/default/bin/main.exe"), ["make", "Answered.elm", `--output=${out}`], { cwd: join(here, "markdown"), stdio: ["ignore", "ignore", "inherit"] });

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.setContent('<!doctype html><div id="main"></div>');
await page.addScriptTag({ content: readFileSync(out, "utf8") });
await page.evaluate(() => {
  window.app = Dartea.Answered.init({ node: document.getElementById("main"), flags: null });
  window.drawn = async (text) => {
    window.app.ports.texts.send(text);
    await new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));
    const main = document.querySelector("main");
    const all = (selector) => [...main.querySelectorAll(selector)];
    const code = all("x-code").map((each) => each.doc?.text ?? "");
    return {
      tags: [...new Set(all("*").map((each) => each.localName))],
      handlers: all("*").flatMap((each) => each.getAttributeNames().filter((name) => name !== "style" || !each.matches(".ra-legend i") || !/^background: var\(--ra-shade-[1-5]\);?$/.test(each.getAttribute("style")))).filter((name) => name.startsWith("on") || name === "srcdoc" || name === "style"),
      links: all("a").map((each) => each.getAttribute("href")),
      files: all("[data-file]").map((each) => each.dataset.file),
      tables: all("table").map((table) => [...table.rows].map((row) => row.cells.length)),
      changed: all(".ra-change li").map((row) => {
        const { text, marks } = row.querySelector("x-code").doc;
        return { kind: row.dataset.line, number: row.querySelector(".ra-number").textContent, text, left: marks.reduceRight((rest, { from, to }) => rest.slice(0, from) + rest.slice(to), text), marks };
      }),
      order: all(".ra-compare, .ra-change, .ra-place").map((each) => each.className.split(" ").at(-1) + (each.closest(".ra-change") && !each.matches(".ra-change") ? " inside" : "")),
      sides: all(".ra-side").map((each) => each.dataset.side),
      programs: all(".ra-code x-code").map((each) => each.doc.text),
      charts: all("x-chart").map((each) => ({ ...each.plot, legend: [...each.closest("figure").querySelectorAll(".ra-legend > span")].map((name) => name.textContent) })),
      metrics: all(".ra-metric").map((each) => ({ label: each.querySelector(".ra-metric-label").textContent, value: each.querySelector(".ra-metric-value").textContent, news: each.querySelector(".ra-delta")?.dataset.news, note: each.querySelector(".ra-metric-note").textContent.trim() })),
      rows: all(".ra-metric-row").map((row) => row.children.length),
      steps: all(".ra-next button").map((each) => ({ words: each.textContent, look: each.className, file: each.title })),
      primaries: all(".hs-primary").length,
      groups: all(".ra-next").length,
      asked: all("output").map((each) => each.textContent),
      words: main.textContent + "\n" + code.join("\n") + "\n" + all("x-chart").map((each) => JSON.stringify(each.plot)).join("\n"),
    };
  };
});

const word = fc.integer({ min: 100, max: 999 }).map((n) => `w${n}x`);
const target = fc.constantFrom("https://example.com/a", "http://example.com", "javascript:alert(1)", "JAVASCRIPT:alert(1)", "data:text/html,x", "//evil.example", "https://user@evil.example", "../../etc/passwd:3", "/etc/passwd:3", "/work/alpha/src/a.ml:3", "src/a.ml#L30", "src/../../b.ml:2", "~/.ssh/config:1", "file:///etc/passwd", "vbscript:x", "");
const hostile = fc.constantFrom("<script>alert(1)</script>", '<img src=x onerror="alert(1)">', "<iframe srcdoc=x>", "<style>*{}</style>", "&lt;b&gt;", '"><a href="javascript:x">');
const span = fc.oneof(
  { weight: 5, arbitrary: word },
  word.map((w) => `**${w}**`),
  word.map((w) => `*${w}*`),
  word.map((w) => `~~${w}~~`),
  word.map((w) => "`" + w + "`"),
  fc.tuple(word, target).map(([w, to]) => `[${w}](${to})`),
  target,
  target.map((to) => "`" + to + "`"),
  hostile,
);
const prose = fc.array(span, { minLength: 1, maxLength: 6 }).map((spans) => spans.join(" "));
const program = fc.array(fc.oneof(word, hostile, fc.constantFrom("  indented", "", "| a | b |", "# not a heading", "``", "> no quote")), { minLength: 1, maxLength: 5 }).map((lines) => lines.join("\n"));
const table = fc.integer({ min: 1, max: 4 }).chain((width) =>
  fc.tuple(fc.array(word, { minLength: width, maxLength: width }), fc.array(fc.array(fc.oneof(word, fc.constantFrom("—", "", "22", "`a.example`")), { minLength: width, maxLength: width }), { maxLength: 4 })).map(([head, rows]) =>
    [head, head.map(() => "---"), ...rows].map((cells) => `| ${cells.join(" | ")} |`).join("\n"),
  ),
);
const block = fc.oneof(
  prose,
  fc.tuple(fc.integer({ min: 1, max: 6 }), prose).map(([level, text]) => `${"#".repeat(level)} ${text}`),
  fc.array(fc.tuple(fc.constantFrom("- ", "1. ", "- [ ] ", "- [x] ", "  - "), prose), { minLength: 1, maxLength: 4 }).map((items) => items.map((item) => item.join("")).join("\n")),
  fc.tuple(fc.constantFrom("", "[!NOTE]\n> ", "[!WARNING]\n> ", "[!OTHER]\n> "), prose).map(([kind, text]) => `> ${kind}${text}`),
  fc.tuple(fc.constantFrom("", "ocaml", "sh", "constructor", "text"), program).map(([language, code]) => "```" + language + "\n" + code + "\n```"),
  fc.array(fc.tuple(fc.constantFrom("-", "+", " "), word), { minLength: 1, maxLength: 4 }).map((lines) => "```suggestion src/a.ml\n" + lines.map((line) => line.join("")).join("\n") + "\n```"),
  fc.tuple(fc.constantFrom("before", "after", "also src/a.ml:3 w200x", "suggestion src/a.ml:7"), fc.array(fc.tuple(fc.constantFrom("$ ", "", "-", "+"), word), { maxLength: 3 })).map(([info, lines]) => "```" + info + "\n" + lines.map((line) => line.join("")).join("\n") + "\n```"),
  table,
  fc.tuple(fc.constantFrom("chart w300x · w301x", "metrics w300x"), fc.array(fc.oneof(fc.array(fc.oneof(word, fc.constantFrom("1", "2.5", "")), { minLength: 1, maxLength: 3 }).chain((cells) => fc.constantFrom(", ", " | ").map((between) => cells.join(between))), fc.constantFrom("limit SLO 5", "apply", "run tests", "open src/a.ml:3")), { maxLength: 4 })).map(([info, lines]) => "```" + info + "\n" + lines.join("\n") + "\n```"),
  fc.array(fc.constantFrom("apply", "run tests", "open src/a.ml:3", "delete everything", "<b>apply</b>"), { maxLength: 4 }).map((lines) => "```actions\n" + lines.join("\n") + "\n```"),
);
const answer = fc.array(block, { minLength: 1, maxLength: 6 }).map((blocks) => blocks.join("\n\n"));
const cut = fc.tuple(answer, fc.double({ min: 0, max: 1, noNaN: true })).map(([text, share]) => text.slice(0, Math.ceil(text.length * share)));
const noise = fc.array(fc.oneof(fc.constantFrom("*", "**", "_", "`", "```", "~~~", "[", "](", ")", "|", "\n", "\n\n", "> ", "- ", "1. ", "# ", "---", ":", "\\", "!", "<", ">", " ", "\t", "\r\n", "--- a\n+++ b\n", "```diff\n", "```widget ", "```before\n", "```after\n", "```also src/a.ml:3 ", "> [!CHECKED]\n"), word, target, hostile), { maxLength: 40 }).map((parts) => parts.join(""));

const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const holds = async (name, arbitrary, property) => {
  try {
    await fc.assert(fc.asyncProperty(arbitrary, async (text) => property(text, await page.evaluate((text) => window.drawn(text), text.text ?? text))), { numRuns: runs, seed });
    check(name, true);
  } catch (error) {
    check(name, false, String(error.message ?? error).split("\n").slice(0, 6).join(" "));
  }
};
const known = new Set("div p h3 h4 h5 ul ol li a button code pre strong em del br hr blockquote section figure i small x-chart header span table thead tbody tr th td x-code x-icon mark svg path output".split(" "));

await holds("no HTML of its own, only http(s) links, only files inside the checkout", fc.oneof(answer, cut, noise), (_, said) =>
  said.tags.every((tag) => known.has(tag)) &&
  said.handlers.length === 0 &&
  said.links.every((href) => /^https?:\/\/[^@/?#]+([/?#].*)?$/i.test(href)) &&
  said.files.every((file) => /^[^/~:][^:]*:\d+$/.test(file) && !file.split("/").includes("..")),
);
await holds("every word that came is on the screen, wherever the text stops", fc.oneof(answer, cut), (text, said) => (text.match(/w\d{3}x/g) ?? []).every((each) => said.words.includes(each)));
await holds("a table's rows are as wide as its header", fc.oneof(table, answer, cut, noise), (_, said) => said.tables.every((rows) => rows.every((cells) => cells === rows[0])));
await holds("code is kept to the letter", program.map((code) => "```ocaml\n" + code + "\n```"), (text, said) => said.programs.length === 1 && said.programs[0] === text.slice("```ocaml\n".length, -"\n```".length));
const edit = fc.tuple(fc.constantFrom("-", "+"), fc.array(fc.tuple(fc.constantFrom("-", "+", " "), fc.oneof(word, hostile, fc.constantFrom("```", "````", "```diff", "", "a:", "~~~"))), { maxLength: 5 })).map(([sign, lines]) => "`````suggestion src/a.ml\n" + [`${sign}w100x`, ...lines.map((line) => line.join(""))].join("\n") + "\n`````");
await holds("a change that was applied reads as one short line, whatever is in it", edit, (_, said) => said.asked.length === 1 && said.asked[0] === "Apply the change to src/a.ml");
const shuffled = fc.constantFrom(["before", "after", "suggestion", "also"], ["suggestion", "before", "after", "also"], ["suggestion", "also", "before", "after"]).map((kinds) => kinds.map((kind) => "```" + { before: "before\nw100x", after: "after\nw200x", suggestion: "suggestion src/a.ml:3\n-w100x\n+w200x", also: "also src/b.ml:4 w300x\n  w400x" }[kind] + "\n```").join("\n\n"));
await holds("what is printed then and now stands before the change, and the other place inside it, whatever the order", shuffled, (_, said) => said.order.join() === "ra-compare,ra-change,ra-place inside" && said.sides.join() === "before,after");
const line = fc.array(fc.constantFrom("a", "bc", "f", " ", "(", ")", "_", "%s", ":", "->", "\"", "é", "🙂"), { minLength: 1, maxLength: 14 }).map((parts) => "x" + parts.join("") + "x");
const swap = fc.tuple(line, line, fc.integer({ min: 1, max: 9999 })).map(([old, next, at]) => "```suggestion src/a.ml:" + at + "\n-" + old + "\n+" + next + "\n```");
await holds("the parts marked as different are the whole difference, and both lines keep the number", swap, (text, { changed: [gone, came, ...more] }) =>
  more.length === 0 &&
  [gone, came].every((row) => row.number === text.match(/:(\d+)\n/)[1] && row.marks.every(({ from, to }, index) => from < to && to <= row.text.length && (index === 0 || row.marks[index - 1].to < from))) &&
  (gone.left.replace(/ /g, "") === came.left.replace(/ /g, "") || (gone.marks.length === 0 && came.marks.length === 0)),
);
const names = (length) => fc.uniqueArray(word, { minLength: length, maxLength: length });
const amount = fc.oneof(fc.integer({ min: -9999, max: 9999 }), fc.double({ min: -1000, max: 1000, noNaN: true }).map((value) => Number(value.toFixed(3)))).map((value) => value + 0);
const plotted = fc.tuple(fc.integer({ min: 1, max: 7 }), fc.integer({ min: 2, max: 9 })).chain(([wide, high]) => fc.record({ series: names(wide), keys: names(high), values: fc.array(fc.array(amount, { minLength: wide, maxLength: wide }), { minLength: high, maxLength: high }), limit: fc.option(amount) }));
const written = ({ series, keys, values, limit }) => ["```chart Latency · ms", ["at", ...series].join(", "), ...keys.map((key, index) => [key, ...values[index]].join(", ")), ...(limit === null ? [] : [`limit SLO ${limit}`]), "```"].join("\n");
await holds("a chart fence draws every point it names, each line by its name", plotted.map((spec) => ({ spec, text: written(spec) })), ({ spec }, { charts: [chart, ...more], programs }) =>
  more.length === 0 && programs.length === 0 && chart.chart === "LineChart" &&
  JSON.stringify(chart.rows) === JSON.stringify(spec.series.flatMap((group, at) => spec.keys.map((key, row) => ({ group, key, value: spec.values[row][at] })))) &&
  chart.legend.join() === [...spec.series, ...(spec.limit === null ? [] : [`SLO ${spec.limit}`])].join() &&
  JSON.stringify(chart.marks) === JSON.stringify(spec.limit === null ? [] : [["AtValue", spec.limit, "SLO"]]),
);
const spoiled = plotted.chain((spec) => fc.tuple(fc.nat(spec.keys.length - 1), fc.constantFrom("w100x", "1, 2, 3, 4, 5, 6, 7, 8, 9", "at, NaN", "at, Infinity", "at, 1e999", spec.keys[0] + ", 1")).map(([row, bad]) => written(spec).split("\n").toSpliced(row + 3, 0, bad).join("\n")));
await holds("rows that do not agree with their header stay the text they are", spoiled, (text, said) => said.charts.length === 0 && said.programs.length === 1 && said.programs[0] === ["Latency · ms", ...text.split("\n").slice(1, -1)].join("\n"));
const reading = fc.record({ label: word, number: fc.constantFrom("760", "27.7", "1,204", "-3", "0"), unit: fc.constantFrom("", " ms", "/s", "%"), sign: fc.constantFrom("+", "-", ""), size: fc.constantFrom("18%", "4.1×"), news: fc.constantFrom("worse", "better", ""), rest: word });
await holds("metrics stand three to a row, with their value, change and note", fc.array(reading, { minLength: 1, maxLength: 8 }).map((all) => ({ all, text: ["```metrics From Grafana", ...all.map(({ label, number, unit, sign, size, news, rest }) => `${label} | ${number}${unit} | ${sign ? [sign + size, news, rest].filter(Boolean).join(" ") : rest}`), "```"].join("\n") })), ({ all }, said) =>
  said.rows.reduce((sum, row) => sum + row, 0) === all.length && said.rows.every((row, index) => row === 3 || index === said.rows.length - 1) &&
  all.every(({ label, number, unit, sign, size, news, rest }, index) => {
    const drawn = said.metrics[index];
    return drawn.label === label && drawn.value === number + unit && drawn.news === (sign ? news || "untold" : undefined) && drawn.note.endsWith(rest) && (sign === "" || drawn.note.includes({ "+": "Up ", "-": "Down " }[sign] + size));
  }),
);
const wish = fc.constantFrom("apply", "run tests", "open src/a.ml:3", "open src/a.ml", "open ../../etc/passwd:3", "open /etc/passwd", "run rm -rf /", "delete everything", "apply all", "tests", "");
const wishes = fc.array(fc.array(wish, { maxLength: 6 }), { minLength: 1, maxLength: 3 }).map((fences) => fences.map((lines) => "```actions\n" + lines.join("\n") + "\n```"));
await holds("next steps come from the fixed set, once each, at most three, with one primary button", fc.tuple(wishes, fc.boolean()).map(([fences, fix]) => ({ fences, fix, text: [...(fix ? ["```suggestion src/a.ml\n-w100x\n+w200x\n```"] : []), ...fences].join("\n\n") })), ({ fences, fix }, said) => {
  const lines = (fences.map((fence) => fence.split("\n").slice(1, -1)).find((all) => all.some((line) => ["apply", "run tests"].includes(line) || line.startsWith("open src/"))) ?? []).map((line) => (line === "apply" ? "Make this change" : line === "run tests" ? "Run tests" : line.startsWith("open src/") ? "Open in Editor" : ""));
  const wanted = [...new Set(lines.filter(Boolean))];
  return said.steps.map((step) => step.words).join() === wanted.join() && said.groups === (wanted.length > 0 ? 1 : 0) && said.steps.every((step) => step.file === "" || step.file === "src/a.ml") && said.primaries === (fix || wanted.includes("Make this change") || wanted.includes("Run tests") ? 1 : 0);
});
await holds("a next step is offered only once its fence is whole", fc.tuple(wishes, fc.nat(200)).map(([[fence], at]) => fence.slice(0, Math.min(at, fence.length - 4))), (_, said) => said.steps.length === 0);
check("no page errors", errors.length === 0, errors.slice(0, 3).join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
