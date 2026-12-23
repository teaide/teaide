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
      handlers: all("*").flatMap((each) => each.getAttributeNames()).filter((name) => name.startsWith("on") || name === "srcdoc" || name === "style"),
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
      asked: all("output").map((each) => each.textContent),
      words: main.textContent + "\n" + code.join("\n"),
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
    await fc.assert(fc.asyncProperty(arbitrary, async (text) => property(text, await page.evaluate((text) => window.drawn(text), text))), { numRuns: runs, seed });
    check(name, true);
  } catch (error) {
    check(name, false, String(error.message ?? error).split("\n").slice(0, 6).join(" "));
  }
};
const known = new Set("div p h3 h4 h5 ul ol li a button code pre strong em del br hr blockquote section header span table thead tbody tr th td x-code x-icon mark svg path output".split(" "));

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
check("no page errors", errors.length === 0, errors.slice(0, 3).join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
