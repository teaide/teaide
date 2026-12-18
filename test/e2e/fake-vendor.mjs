// A vendor's hosted MCP server, faked on 127.0.0.1 for the Store's connect tests: each `/<server>/mcp` speaks
// Streamable HTTP and hands its JSON-RPC to TeaIDE's demo server of that name (integrations/teaide_mcp.exe <server>,
// over stdio, with the taxonomy demo world). A token server takes only `Bearer <token>`; an OAuth server answers 401
// until a sign-in at this origin (register, authorize with PKCE, token) gave its access token. Nothing leaves the machine.
import { spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { createServer } from "node:http";
import { createInterface } from "node:readline";

export const fakeVendor = async ({ demo, token = "good-token", authorizeDelay = 0 }) => {
  const servers = new Map();
  const served = (name) => {
    if (servers.has(name)) return servers.get(name);
    const child = spawn(demo, [name], { stdio: ["pipe", "pipe", "ignore"], env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" } });
    const waiting = new Map();
    createInterface({ input: child.stdout }).on("line", (line) => {
      try {
        const message = JSON.parse(line);
        const done = waiting.get(String(message.id));
        if (done) {
          waiting.delete(String(message.id));
          done(line);
        }
      } catch {}
    });
    const server = { child, ask: (message) => new Promise((done) => (waiting.set(String(message.id), done), child.stdin.write(JSON.stringify(message) + "\n"))), tell: (message) => child.stdin.write(JSON.stringify(message) + "\n") };
    servers.set(name, server);
    return server;
  };
  const codes = new Map();
  const granted = new Set();
  const signIns = [];
  const read = (request) => new Promise((done) => {
    let body = "";
    request.on("data", (chunk) => (body += chunk));
    request.on("end", () => done(body));
  });
  const site = createServer(async (request, response) => {
    const url = new URL(request.url, "http://127.0.0.1");
    const json = (status, value, headers = {}) => {
      response.writeHead(status, { "content-type": "application/json", ...headers });
      response.end(JSON.stringify(value));
    };
    if (request.method === "POST" && url.pathname === "/register") {
      const asked = JSON.parse((await read(request)) || "{}");
      return json(201, { client_id: "teaide-test-client", redirect_uris: asked.redirect_uris ?? [] });
    }
    if (request.method === "GET" && url.pathname === "/authorize") {
      const code = "code-" + Math.random().toString(36).slice(2);
      codes.set(code, url.searchParams.get("code_challenge"));
      signIns.push(Object.fromEntries(url.searchParams));
      await new Promise((done) => setTimeout(done, authorizeDelay));
      const back = new URL(url.searchParams.get("redirect_uri"));
      back.searchParams.set("code", code);
      back.searchParams.set("state", url.searchParams.get("state"));
      response.writeHead(302, { location: back.toString() });
      return response.end();
    }
    if (request.method === "POST" && url.pathname === "/token") {
      const form = new URLSearchParams(await read(request));
      const challenge = codes.get(form.get("code"));
      const verified = challenge && createHash("sha256").update(form.get("code_verifier") ?? "").digest("base64url") === challenge;
      if (!verified) return json(400, { error: "invalid_grant" });
      codes.delete(form.get("code"));
      const access = "access-" + Math.random().toString(36).slice(2);
      granted.add(access);
      return json(200, { access_token: access, token_type: "Bearer", expires_in: 3600 });
    }
    const mcp = url.pathname.match(/^\/(oauth|token)\/([a-z]+)\/mcp$/);
    if (!mcp) return json(404, { error: "not_found" });
    const [, kind, name] = mcp;
    if (request.method !== "POST") {
      response.writeHead(405);
      return response.end();
    }
    const bearer = (request.headers.authorization ?? "").replace(/^Bearer /, "");
    const allowed = kind === "token" ? bearer === token : granted.has(bearer);
    if (!allowed)
      return json(401, { error: "unauthorized" }, kind === "oauth" ? { "www-authenticate": 'Bearer error="invalid_token"' } : {});
    const message = JSON.parse(await read(request));
    if (message.id === undefined) {
      served(name).tell(message);
      response.writeHead(202);
      return response.end();
    }
    const answer = await served(name).ask(message);
    response.writeHead(200, { "content-type": "application/json", "mcp-session-id": `fake-${name}` });
    response.end(answer);
  });
  await new Promise((ready) => site.listen(0, "127.0.0.1", ready));
  const origin = `http://127.0.0.1:${site.address().port}`;
  return {
    token: (name) => `${origin}/token/${name}/mcp`,
    oauth: (name) => `${origin}/oauth/${name}/mcp`,
    signIns,
    close: () => {
      for (const server of servers.values()) server.child.kill();
      site.close();
    },
  };
};
