// The browser's sealed channel (elements/phone_seal.ml) against the vectors the OCaml seal writes
// (test/pbt/cloud/phone_vectors.ml): the same frames byte for byte, and fast-check properties beside them.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import fc from 'fast-check';

const root = resolve(import.meta.dirname, '../..');
const out = join(mkdtempSync(join(tmpdir(), 'phone-seal-')), 'phone_seal.mjs');
execFileSync(join(root, 'shell/node_modules/.bin/esbuild'),
  [join(root, '_build/default/elements/out/elements/phone_seal.mjs'), '--bundle', '--format=esm', `--outfile=${out}`],
  { env: { ...process.env, NODE_PATH: join(root, 'shell/node_modules') }, stdio: 'inherit' });
const seal = await import(out);
const vectors = JSON.parse(readFileSync(join(root, '_build/default/test/pbt/cloud/phone_vectors.json'), 'utf8'));
const octets = (text) => seal.decoded(text);
const same = (left, right, what) => {
  if (seal.encoded(left) !== seal.encoded(right)) throw new Error(`${what}: ${seal.encoded(left)} is not ${seal.encoded(right)}`);
};

const keys = await seal.given(vectors.phone_sign_secret, vectors.phone_sign, vectors.phone_box_secret, vectors.phone_box);
const hello = await seal.hello_given(vectors.phone_hello_secret, vectors.phone_hello);
same(await seal.raw(keys.box.publicKey), octets(vectors.phone_box), 'the box key');
same(await seal.raw(hello.publicKey), octets(vectors.phone_hello), 'the hello');
same(await seal.sign(keys, octets(vectors.challenge)), octets(vectors.signature), 'the challenge signature');
if (seal.canonical(vectors.typed_code) !== vectors.code) throw new Error(`the typed code reads as ${seal.canonical(vectors.typed_code)}`);

same(await seal.key(vectors.credential), octets(vectors.paired_key), 'the paired key');
same(await seal.door(vectors.invite_secret), octets(vectors.door_key), 'the door key');
const proofs = { asking: () => seal.asking(), pairing: () => seal.pairing(vectors.code), paired: () => seal.paired(vectors.credential), invited: () => seal.invited(vectors.invite_secret) };
for (const { claim, up, down } of vectors.cases) {
  let channel = await seal.vouched(keys, hello, octets(vectors.mac_box), octets(vectors.mac_hello), await proofs[claim]());
  for (const frame of up) {
    const sealed = seal.seal(channel, octets(frame.plain));
    if (sealed.TAG !== 0) throw new Error(`${claim}: sealing failed`);
    [channel] = [sealed._0[0]];
    same(sealed._0[1], octets(frame.sealed), `${claim} up`);
  }
  for (const frame of down) {
    const opened = seal.unseal(channel, octets(frame.sealed));
    if (opened.TAG !== 0) throw new Error(`${claim}: a frame from the Mac did not open`);
    channel = opened._0[0];
    same(opened._0[1], octets(frame.plain), `${claim} down`);
  }
}

const pairing = await seal.vouched(keys, hello, octets(vectors.mac_box), octets(vectors.mac_hello), await seal.paired(vectors.credential));
await fc.assert(fc.property(fc.uint8Array({ maxLength: 300 }), (bytes) => seal.encoded(seal.decoded(seal.encoded(bytes))) === seal.encoded(bytes)));
await fc.assert(fc.property(fc.uint8Array({ maxLength: 300 }), fc.nat(), (plain, flip) => {
  const sealed = seal.seal(pairing, plain)._0[1];
  const mirrored = { outgoing: pairing.incoming, incoming: pairing.outgoing };
  const opened = seal.unseal(mirrored, sealed);
  if (opened.TAG !== 0 || seal.encoded(opened._0[1]) !== seal.encoded(plain)) return false;
  const tampered = sealed.slice();
  tampered[flip % tampered.length] ^= 1;
  return seal.unseal(mirrored, tampered).TAG === 1 && seal.unseal(mirrored, sealed.slice(0, sealed.length - 1)).TAG === 1;
}));
await fc.assert(fc.property(fc.string({ maxLength: 12 }), (typed) => {
  const code = seal.canonical(typed);
  return code === undefined || (code.length === 8 && seal.canonical(code) === code);
}));
await fc.assert(fc.asyncProperty(fc.uint8Array({ maxLength: 300 }), async (message) => {
  const held = await seal.held();
  const kept = await seal.holding(structuredClone(held));
  const again = await seal.holding(structuredClone(held));
  const sign = await seal.raw(kept.sign.publicKey);
  same(await seal.raw(again.sign.publicKey), sign, 'the sign key held twice');
  same(await seal.raw(again.box.publicKey), await seal.raw(kept.box.publicKey), 'the box key held twice');
  const verifier = await crypto.subtle.importKey('raw', sign, { name: 'Ed25519' }, false, ['verify']);
  return crypto.subtle.verify({ name: 'Ed25519' }, verifier, await seal.sign(again, message), message);
}), { numRuns: 40 });
console.log('phone seal: the vectors match and the properties hold');
