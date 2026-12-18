// The shell's Typing (shell/src/Typing.elm) under fast-check in headless Chrome (test/e2e/typing/Typed.elm): random
// runs of keystrokes into a few fields, interleaved with ticks of its clock. Whatever the order, a field always draws
// the text typed into it last, never an older one; the first change after a quiet tick goes to the core at once; at
// most one text per field goes out between two ticks; what goes out is always a text that was typed, in the order it
// was typed; a press in a field's widget finds the core with the field's last text; and once the clock ticks twice
// with no keystroke, the core has every field's last text.
// Usage: node typing.mjs. Needs $DARTEA.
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

const out = join(mkdtempSync(join(tmpdir(), "teaide-typing-")), "typed.js");
execFileSync(process.env.DARTEA ?? join(homedir(), "Home/dartea/_build/default/bin/main.exe"), ["make", "Typed.elm", `--output=${out}`], { cwd: join(here, "typing"), stdio: ["ignore", "ignore", "inherit"] });

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.setContent('<!doctype html><div id="main"></div>');
await page.addScriptTag({ content: readFileSync(out, "utf8") });
await page.evaluate(() => {
  window.app = Dartea.Typed.init({ node: document.getElementById("main"), flags: null });
  window.app.ports.told.subscribe((said) => (window.said = said));
  window.played = (steps) =>
    new Promise((done) => {
      window.said = null;
      window.app.ports.runs.send(steps);
      const wait = () => (window.said === null ? requestAnimationFrame(wait) : done(window.said));
      wait();
    });
});

const fields = ["find", "replace", "include"];
const step = fc.oneof(
  { weight: 5, arbitrary: fc.record({ tick: fc.constant(false), field: fc.constantFrom(...fields), text: fc.string({ maxLength: 6 }) }) },
  { weight: 2, arbitrary: fc.record({ tick: fc.constant(true) }) },
  { weight: 1, arbitrary: fc.record({ press: fc.constantFrom(...fields) }) },
);
const keyed = (each) => !each.tick && each.press === undefined;
const run = fc.array(step, { maxLength: 40 }).map((steps) => [...steps, { tick: true }, { tick: true }]);
const field = (key) => key.replace(/ \[\]$/, "");

const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const holds = async (name, property) => {
  try {
    await fc.assert(fc.asyncProperty(run, async (steps) => property(steps, await page.evaluate((steps) => window.played(steps), steps))), { numRuns: runs, seed });
    check(name, true);
  } catch (error) {
    check(name, false, String(error.message ?? error).split("\n").slice(0, 6).join(" "));
  }
};

await holds("a field always draws the text typed into it last, never an older one", (steps, said) => {
  const last = {};
  return steps.every((each, at) => {
    if (keyed(each)) last[each.field] = each.text;
    const drawn = Object.fromEntries(said[at].texts.map(([key, text]) => [field(key), text]));
    return Object.keys(last).every((name) => drawn[name] === last[name]) && Object.keys(drawn).every((name) => name in last);
  });
});
await holds("a keystroke into a field quiet since a tick goes out at once, later ones on the next tick or at a press in its widget: as a plain model says", (steps, said) => {
  const standing = {};
  const text = {};
  return steps.every((each, at) => {
    const expected = [];
    if (each.tick)
      for (const name of fields) {
        if (standing[name] === "owed") {
          standing[name] = "holding";
          expected.push([name, text[name]]);
        } else if (standing[name] === "holding") standing[name] = "told";
      }
    else if (each.press !== undefined) {
      if (standing[each.press] === "owed") {
        standing[each.press] = "holding";
        expected.push([each.press, text[each.press]]);
      }
    } else {
      text[each.field] = each.text;
      if (standing[each.field] === "holding" || standing[each.field] === "owed") standing[each.field] = "owed";
      else {
        standing[each.field] = "holding";
        expected.push([each.field, each.text]);
      }
    }
    const got = said[at].sent.map(([name, sent]) => `${name}=${sent}`).sort();
    return JSON.stringify(got) === JSON.stringify(expected.map(([name, sent]) => `${name}=${sent}`).sort());
  });
});
await holds("at most one text per field goes out between two ticks, or two presses in its widget", (steps, said) => {
  let window = {};
  return steps.every((each, at) => {
    if (each.tick) window = {};
    if (each.press !== undefined) window[each.press] = 0;
    for (const [name] of said[at].sent) {
      window[name] = (window[name] ?? 0) + 1;
      if (window[name] > 1) return false;
    }
    return true;
  });
});
await holds("what goes out is a text that was typed, in the order it was typed", (steps, said) => {
  const typed = Object.fromEntries(fields.map((name) => [name, []]));
  const at = Object.fromEntries(fields.map((name) => [name, -1]));
  return steps.every((each, index) => {
    if (keyed(each)) typed[each.field].push(each.text);
    return said[index].sent.every(([name, text]) => {
      const found = typed[name].lastIndexOf(text);
      if (found < 0 || found < at[name]) return false;
      at[name] = typed[name].length - 1;
      return text === typed[name][typed[name].length - 1];
    });
  });
});
await holds("a press in a field's widget finds the core with the field's last text", (steps, said) => {
  const last = {};
  const core = {};
  return steps.every((each, at) => {
    if (keyed(each)) last[each.field] = each.text;
    for (const [name, text] of said[at].sent) core[name] = text;
    return each.press === undefined || core[each.press] === last[each.press];
  });
});
await holds("after two quiet ticks the core has every field's last text: no keystroke is lost", (steps, said) => {
  const last = {};
  const core = {};
  steps.forEach((each, at) => {
    if (keyed(each)) last[each.field] = each.text;
    for (const [name, text] of said[at].sent) core[name] = text;
  });
  return Object.keys(last).every((name) => core[name] === last[name]);
});
check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
