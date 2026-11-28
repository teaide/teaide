// Property tests of design.diff's pixel comparison (core/design/pixelmatch.js, the port of pixelmatch that runs in the
// page): an image against itself changes nothing, the count does not depend on the order, and isolated pixels
// changed on a plain background are counted exactly and drawn red. Usage: node pixels.mjs (PBT_COUNT, PBT_SEED).
import fc from "fast-check";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const runs = 200 * Math.max(1, Number(process.env.PBT_COUNT ?? 1));
const seed = Number(process.env.PBT_SEED ?? Date.now() % 2 ** 31);
console.log(`PBT_SEED=${seed}`);
const { pixelmatch } = runInNewContext(`${readFileSync(join(root, "core/design/pixelmatch.js"), "utf8")}\n({ pixelmatch })`, { Uint32Array, Math, Error });

const results = [];
const property = (name, arbitrary, predicate) => {
  const outcome = fc.check(fc.property(arbitrary, predicate), { numRuns: runs, seed });
  results.push(!outcome.failed);
  console.log(`${outcome.failed ? "FAIL" : "ok  "}  ${name}${outcome.failed ? " — " + fc.defaultReportMessage(outcome) : ""}`);
};

const size = fc.record({ width: fc.integer({ min: 1, max: 24 }), height: fc.integer({ min: 1, max: 24 }) });
const image = ({ width, height }) => fc.uint8Array({ minLength: width * height * 4, maxLength: width * height * 4 });
const pair = size.chain((dimensions) => fc.tuple(fc.constant(dimensions), image(dimensions), image(dimensions)));
const copy = (bytes) => new Uint8Array(bytes);

property("an image against itself changes nothing", pair, ([{ width, height }, a]) => {
  const output = new Uint8Array(a.length);
  return pixelmatch(copy(a), copy(a), output, width, height) === 0 && pixelmatch(copy(a), copy(a), null, width, height, { threshold: 0 }) === 0;
});

property("the count does not depend on which image comes first, and never exceeds the pixels", pair, ([{ width, height }, a, b]) => {
  const forth = pixelmatch(copy(a), copy(b), null, width, height);
  const back = pixelmatch(copy(b), copy(a), null, width, height);
  return forth === back && forth >= 0 && forth <= width * height;
});

const plain = fc
  .record({
    width: fc.integer({ min: 1, max: 30 }),
    height: fc.integer({ min: 1, max: 30 }),
    background: fc.tuple(fc.integer({ min: 0, max: 255 }), fc.integer({ min: 0, max: 255 }), fc.integer({ min: 0, max: 255 })),
  })
  .chain((picture) => {
    const spots = [];
    for (let y = 0; y < picture.height; y += 3) for (let x = 0; x < picture.width; x += 3) spots.push([x, y]);
    return fc.tuple(fc.constant(picture), fc.subarray(spots));
  });

property("isolated pixels changed on a plain background are counted exactly, and drawn red", plain, ([{ width, height, background }, spots]) => {
  const a = new Uint8Array(width * height * 4);
  for (let at = 0; at < width * height; at++) a.set([...background, 255], at * 4);
  const b = copy(a);
  const light = background[0] * 0.299 + background[1] * 0.587 + background[2] * 0.114 > 127;
  for (const [x, y] of spots) b.set(light ? [0, 0, 0, 255] : [255, 255, 255, 255], (y * width + x) * 4);
  const output = new Uint8Array(a.length);
  const changed = pixelmatch(a, b, output, width, height);
  let red = 0;
  for (let at = 0; at < width * height; at++) if (output[at * 4] === 255 && output[at * 4 + 1] === 0 && output[at * 4 + 2] === 0) red++;
  return changed === spots.length && red === spots.length;
});

property("a pixel changed below the threshold is not counted", plain, ([{ width, height, background }, spots]) => {
  const a = new Uint8Array(width * height * 4);
  for (let at = 0; at < width * height; at++) a.set([...background, 255], at * 4);
  const b = copy(a);
  for (const [x, y] of spots) b.set([Math.min(255, background[0] + 1), background[1], background[2], 255], (y * width + x) * 4);
  return pixelmatch(a, b, null, width, height) === 0;
});

const failed = results.filter((ok) => !ok).length;
console.log(`${results.length - failed}/${results.length} properties hold`);
process.exit(failed === 0 ? 0 : 1);
