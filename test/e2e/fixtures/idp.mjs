// A local OpenID Connect provider for tests and demos, never a real one: discovery, an authorization page that lists
// its people (click one to sign in), the token endpoint with PKCE (S256) checked and an ID token signed with HS256 by
// the client secret, and SCIM deprovisioning toward a core (`deprovision(email)`: find the user by userName, then
// PATCH active=false with the core's SCIM bearer token).
//
//   node test/e2e/fixtures/idp.mjs <port> <client-secret> <people.json>   serves until killed (demo/run.sh --step 4)
import { createServer } from "node:http";
import { createHash, createHmac, randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";

const encode = (buffer) => Buffer.from(buffer).toString("base64url");

export const startIdp = ({ port = 0, clientId = "teaide", secret, people }) =>
  new Promise((resolve) => {
    const codes = new Map();
    let issuer = "";
    const server = createServer((request, response) => {
      const url = new URL(request.url, issuer);
      const send = (status, type, body, headers = {}) => {
        response.writeHead(status, { "Content-Type": type, "Cache-Control": "no-store", ...headers });
        response.end(body);
      };
      if (url.pathname === "/.well-known/openid-configuration")
        return send(200, "application/json", JSON.stringify({ issuer, authorization_endpoint: `${issuer}/authorize`, token_endpoint: `${issuer}/token`, response_types_supported: ["code"], id_token_signing_alg_values_supported: ["HS256"], code_challenge_methods_supported: ["S256"] }));
      if (url.pathname === "/authorize") {
        const asked = Object.fromEntries(url.searchParams);
        if (asked.client_id !== clientId || asked.response_type !== "code" || asked.code_challenge_method !== "S256" || !asked.code_challenge)
          return send(400, "text/plain", "bad authorization request");
        const chosen = url.searchParams.get("as");
        const person = people.find((p) => p.email === chosen);
        if (person) {
          const code = randomBytes(16).toString("hex");
          codes.set(code, { person, nonce: asked.nonce, challenge: asked.code_challenge, redirect: asked.redirect_uri });
          const back = new URL(asked.redirect_uri);
          back.searchParams.set("code", code);
          back.searchParams.set("state", asked.state);
          return send(302, "text/plain", "", { Location: back.toString() });
        }
        const choices = people
          .map((p) => {
            const next = new URL(url);
            next.searchParams.set("as", p.email);
            return `<li><a class="idp-person" data-email="${p.email}" href="${next.pathname}${next.search}">Sign in as ${p.name}</a></li>`;
          })
          .join("");
        return send(200, "text/html; charset=utf-8", `<!doctype html><meta charset=utf-8><title>Fixture identity provider</title><h1>Fixture identity provider</h1><ul>${choices}</ul>`);
      }
      if (url.pathname === "/token" && request.method === "POST") {
        let body = "";
        request.on("data", (chunk) => (body += chunk));
        request.on("end", () => {
          const form = Object.fromEntries(new URLSearchParams(body));
          const found = codes.get(form.code);
          codes.delete(form.code);
          const verified = found && encode(createHash("sha256").update(form.code_verifier ?? "").digest()) === found.challenge;
          if (form.client_id !== clientId || form.client_secret !== secret || !found || form.redirect_uri !== found.redirect || !verified)
            return send(400, "application/json", JSON.stringify({ error: "invalid_grant" }));
          const now = Math.floor(Date.now() / 1000);
          const header = encode(JSON.stringify({ alg: "HS256", typ: "JWT" }));
          const claims = encode(JSON.stringify({ iss: issuer, aud: clientId, sub: found.person.email, email: found.person.email, name: found.person.name, groups: found.person.groups, nonce: found.nonce, iat: now, exp: now + 300 }));
          const signature = encode(createHmac("sha256", secret).update(`${header}.${claims}`).digest());
          send(200, "application/json", JSON.stringify({ access_token: randomBytes(16).toString("hex"), token_type: "Bearer", id_token: `${header}.${claims}.${signature}` }));
        });
        return;
      }
      send(404, "text/plain", "not found");
    });
    server.listen(port, "127.0.0.1", () => {
      issuer = `http://127.0.0.1:${server.address().port}`;
      resolve({
        issuer,
        close: () => server.close(),
        deprovision: async ({ core, token, email }) => {
          const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/scim+json" };
          const listed = await (await fetch(`${core}/scim/v2/Users?filter=${encodeURIComponent(`userName eq "${email}"`)}`, { headers })).json();
          const id = listed.Resources?.[0]?.id;
          if (!id) return { found: false };
          const patched = await fetch(`${core}/scim/v2/Users/${id}`, {
            method: "PATCH",
            headers,
            body: JSON.stringify({ schemas: ["urn:ietf:params:scim:api:messages:2.0:PatchOp"], Operations: [{ op: "replace", path: "active", value: false }] }),
          });
          return { found: true, status: patched.status, user: await patched.json() };
        },
      });
    });
  });

if (import.meta.url === `file://${process.argv[1]}`) {
  const [port, secret, file] = process.argv.slice(2);
  const idp = await startIdp({ port: Number(port), secret, people: JSON.parse(readFileSync(file, "utf8")) });
  console.log(`Identity provider (fixture): ${idp.issuer}`);
}
