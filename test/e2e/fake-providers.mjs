// Fake sign-in providers for the e2e suites, on loopback: GitHub (OAuth, then /user), Google, Microsoft and Apple
// configured, and a company's SSO for acme.test. Only GitHub answers its whole flow: its authorize page sends the browser
// straight back with a code, as GitHub does once a person has allowed TeaIDE. fakeProviders writes the cloud server's
// config file and starts the fake; the core opens sign-in pages with fake-browser.mjs (TEAIDE_BROWSER), which logs each
// page and follows it once its log's ".go" file exists, as a person who signs in there.
import { createServer } from "node:http";
import { generateKeyPairSync, createHash, randomBytes } from "node:crypto";
import { writeFileSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));

export const fakeProviders = async (scratch, { name = "Gleb", login = "gleb", user = 4242 } = {}) => {
  const grants = new Map();
  const server = createServer(async (request, response) => {
    const url = new URL(request.url, "http://127.0.0.1");
    const answer = (status, body, headers = {}) => {
      response.writeHead(status, { "content-type": "application/json", ...headers });
      response.end(JSON.stringify(body));
    };
    if (url.pathname === "/github/authorize") {
      const code = randomBytes(16).toString("hex");
      grants.set(code, { challenge: url.searchParams.get("code_challenge"), redirect: url.searchParams.get("redirect_uri") });
      const back = new URL(url.searchParams.get("redirect_uri"));
      back.searchParams.set("code", code);
      back.searchParams.set("state", url.searchParams.get("state"));
      response.writeHead(302, { location: back.toString() });
      return response.end();
    }
    if (url.pathname === "/github/token" && request.method === "POST") {
      let body = "";
      for await (const chunk of request) body += chunk;
      const form = new URLSearchParams(body);
      const grant = grants.get(form.get("code"));
      grants.delete(form.get("code"));
      const verified = grant && createHash("sha256").update(form.get("code_verifier") ?? "").digest("base64url") === grant.challenge && form.get("redirect_uri") === grant.redirect;
      return verified && form.get("client_secret") === "github-secret" ? answer(200, { access_token: "fake-github-token", token_type: "bearer" }) : answer(400, { error: "invalid_grant" });
    }
    if (url.pathname === "/github/user")
      return request.headers.authorization === "Bearer fake-github-token" ? answer(200, { id: user, login, name }) : answer(401, { message: "Bad credentials" });
    answer(404, { error: "not_found" });
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const fake = `http://127.0.0.1:${server.address().port}`;
  const client = (provider) => ({ client_id: `${provider}-id`, client_secret: `${provider}-secret`, authorize_url: `${fake}/${provider}/authorize`, token_url: `${fake}/${provider}/token` });
  const key = join(scratch, "AuthKey_FAKE.p8");
  writeFileSync(key, generateKeyPairSync("ec", { namedCurve: "prime256v1" }).privateKey.export({ type: "pkcs8", format: "pem" }));
  const config = join(scratch, "cloud-config.json");
  writeFileSync(
    config,
    JSON.stringify({
      github: { ...client("github"), api_url: `${fake}/github` },
      google: { ...client("google"), issuer: `${fake}/google` },
      microsoft: { ...client("microsoft"), issuer: `${fake}/{tenantid}/v2.0` },
      apple: { client_id: "apple-id", team_id: "TEAM", key_id: "FAKE", private_key_file: key, authorize_url: `${fake}/apple/authorize`, token_url: `${fake}/apple/token`, issuer: `${fake}/apple` },
      sso: [{ domain: "acme.test", issuer: `${fake}/acme`, client_id: "acme-id", client_secret: "acme-secret" }],
    }),
  );
  const log = join(scratch, "browser.log");
  return { config, browser: join(here, "fake-browser.mjs"), log, go: `${log}.go`, close: () => server.close() };
};
