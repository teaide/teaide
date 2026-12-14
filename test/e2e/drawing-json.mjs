// The shell's Drawing (shell/src/Drawing.elm) under fast-check (test/e2e/drawing/Drawn.elm): any canvas in the form
// the display channel carries it (teagent's Canvas.to_json: WebGL shaders, meshes and uniforms of every kind, or
// Canvas 2D paths, text and images, with or without a pointer handler) decodes in the shell and re-encodes equal, so
// x-drawing gets exactly what the host checked.
// Usage: node drawing-json.mjs. Needs $DARTEA.
import "./lifetime.mjs";
import fc from "fast-check";
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { isDeepStrictEqual } from "node:util";

const here = dirname(fileURLToPath(import.meta.url));
const runs = 300 * Math.max(1, Number(process.env.PBT_COUNT ?? 1));
const seed = Number(process.env.PBT_SEED ?? Date.now() % 2 ** 31);
console.log(`PBT_SEED=${seed}`);

const out = join(mkdtempSync(join(tmpdir(), "teaide-drawing-")), "drawn.js");
execFileSync(process.env.DARTEA ?? join(homedir(), "Home/dartea/_build/default/bin/main.exe"), ["make", "Drawn.elm", `--output=${out}`], { cwd: join(here, "drawing"), stdio: ["ignore", "ignore", "inherit"] });
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.setContent('<!doctype html><div id="main"></div>');
await page.addScriptTag({ content: readFileSync(out, "utf8") });
await page.evaluate(() => {
  const app = Dartea.Drawn.init({ node: document.getElementById("main"), flags: null });
  window.decoded = (canvases) => {
    const said = [];
    const heard = (each) => said.push(each);
    app.ports.told.subscribe(heard);
    for (const canvas of canvases) app.ports.canvases.send(canvas);
    app.ports.told.unsubscribe(heard);
    return said;
  };
});

const number = fc.double({ noNaN: true, noDefaultInfinity: true });
const numbers = (count) => fc.array(number, { minLength: count, maxLength: count });
const color = numbers(4);
const name = fc.stringMatching(/^[A-Za-z_][A-Za-z0-9_]{0,7}$/);
const attribute = fc.record({ name, size: fc.integer({ min: 1, max: 4 }), data: fc.array(number, { maxLength: 24 }) });
const mesh = fc.record({
  mode: fc.constantFrom("triangles", "triangleStrip", "triangleFan", "lines", "lineStrip", "points"),
  vertices: fc.nat({ max: 64 }),
  attributes: fc.array(attribute, { minLength: 1, maxLength: 3 }),
});
const uniform = fc.oneof(
  ...[
    ["float", 1],
    ["vec2", 2],
    ["vec3", 3],
    ["vec4", 4],
    ["mat4", 16],
    ["time", 0],
  ].map(([kind, count]) => fc.record({ name, kind: fc.constant(kind), values: numbers(count) })),
);
const segment = fc.oneof(
  ...[
    ["move", 2],
    ["line", 2],
    ["quad", 4],
    ["cubic", 6],
    ["arc", 5],
    ["close", 0],
  ].map(([tag, count]) => numbers(count).map((values) => [tag, ...values])),
);
const shape = fc.oneof(
  fc.record({
    path: fc.array(segment, { maxLength: 8 }),
    fill: fc.option(color, { nil: null }),
    stroke: fc.option(fc.record({ color, width: number }), { nil: null }),
  }),
  fc.record({ text: fc.record({ x: number, y: number, text: fc.string({ unit: "grapheme", maxLength: 12 }), size: number, color }) }),
  fc.record({ image: fc.record({ x: number, y: number, width: number, height: number, source: fc.string({ maxLength: 24 }) }) }),
);
const canvas = fc.record({
  width: fc.integer({ min: 1, max: 16384 }),
  height: fc.integer({ min: 1, max: 16384 }),
  pointer: fc.option(fc.array(fc.oneof(fc.nat({ max: 9 }), fc.constantFrom("pointer", "body", "panes")), { minLength: 1, maxLength: 6 }), { nil: null }),
  picture: fc.oneof(
    fc.record({ vertex: fc.string({ maxLength: 40 }), fragment: fc.string({ maxLength: 40 }), meshes: fc.array(mesh, { maxLength: 3 }), uniforms: fc.array(uniform, { maxLength: 6 }) }),
    fc.record({ shapes: fc.array(shape, { maxLength: 8 }) }),
  ),
});

const wires = fc.sample(canvas, { numRuns: runs, seed }).map((generated) => JSON.parse(JSON.stringify(generated)));
const said = await page.evaluate((canvases) => window.decoded(canvases), wires);
const wrong = wires.map((wire, at) => ({ wire, said: said[at] })).filter(({ wire, said }) => said === undefined || said.error !== undefined || !isDeepStrictEqual(said.drawing, wire));
const ok = wrong.length === 0 && said.length === wires.length && errors.length === 0;
console.log(ok ? `ok    a Drawing decodes in the shell and re-encodes equal (${wires.length} canvases)` : `FAIL  a Drawing decodes in the shell and re-encodes equal — ${wrong.length} of ${wires.length} differ; first: ${JSON.stringify(wrong[0]).slice(0, 800)} ${errors.join(" ")}`);
await browser.close();
process.exit(ok ? 0 : 1);
