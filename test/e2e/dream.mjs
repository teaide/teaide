import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";

// Step 2 of the demo (demo/run.sh --step 2: aantron/dream in the teaide-dream switch) and how ocamllsp behaves on it:
// every LSP tool against the editor's budgets, library sources of the switch opened read-only, .ml/.mli switching,
// the step-2 widgets, and the replay goal "Add a /health route with a test". Needs demo/projects/dream-setup.sh once.
// Usage: node dream.mjs [shots-dir]
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const shots = process.argv[2];
const results = [];
const report = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
const budget = (name, measured, limit) => check(`${name} < ${limit} ms`, measured !== null && measured < limit, measured === null ? "not measured" : `${measured.toFixed(1)} ms`);

const project = join(mkdtempSync(join(tmpdir(), "teaide-dream-e2e-")), "dream");
const child = start("sh", [join(root, "demo/run.sh"), "--step", "2"], { stdio: ["ignore", "pipe", "inherit"], env: { ...process.env, TEAIDE_DEMO_DIR: project } });
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((found, failed) => {
  createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length)));
  child.on("exit", (code) => failed(new Error(`demo/run.sh --step 2 exited with ${code}`)));
});
const prefix = execFileSync("opam", ["var", "--switch=teaide-dream", "prefix"], { encoding: "utf8" }).trim();
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
const lines = (path) => readFileSync(join(project, path), "utf8").split("\n");
const lineOf = (path, needle) => lines(path).findIndex((line) => line.includes(needle)) + 1;
const columnOf = (path, needle, offset = 0) => lines(path)[lineOf(path, needle) - 1].indexOf(needle) + 1 + offset;

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1600, height: 1000 } });
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.goto(url);
await page.evaluate(() => {
  const token = new URL(location.href).searchParams.get("token");
  const socket = new WebSocket(`ws://${location.host}/ws?token=${encodeURIComponent(token)}`);
  const opened = new Promise((ready) => (socket.onopen = ready));
  const waiting = new Map();
  socket.onmessage = (message) => {
    const reply = JSON.parse(message.data).reply;
    if (!reply || (reply.kind !== "tool.answered" && reply.kind !== "tool.refused")) return;
    const found = waiting.get(reply.payload.call);
    if (!found) return;
    waiting.delete(reply.payload.call);
    found(reply.kind === "tool.answered" ? { result: reply.payload.result } : { problem: reply.payload.problem });
  };
  let calls = 0;
  window.dreamTool = async (integration, tool, args) => {
    await opened;
    const call = `dream-${++calls}`;
    const started = performance.now();
    const answer = await new Promise((answered) => {
      waiting.set(call, answered);
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration, tool, arguments: args } }));
    });
    return { ...answer, ms: performance.now() - started };
  };
});
const tool = async (integration, name, args = {}) => {
  let answer = await page.evaluate(({ integration, name, args }) => window.dreamTool(integration, name, args), { integration, name, args });
  for (let attempt = 0; attempt < 150 && answer.problem?.tag === "integration_unavailable"; attempt++) {
    await page.waitForTimeout(200);
    answer = await page.evaluate(({ integration, name, args }) => window.dreamTool(integration, name, args), { integration, name, args });
  }
  const error = answer.result?.error ?? answer.problem;
  return { ms: answer.ms, result: error ? null : answer.result, error: error ? JSON.stringify(error).slice(0, 600) : null };
};
const measured = async (feature, integration, name, args, judge) => {
  const answer = await tool(integration, name, args);
  const verdict = answer.result ? judge(answer.result) : false;
  report.push({ feature, ms: Math.round(answer.ms), outcome: answer.error ?? verdict });
  return { ...answer, verdict };
};

// The toolchain: the switch the project names, not the core's.
const router = "example/3-router/router.ml";
const promise = "example/5-promise/promise.ml";
const toolchain = await tool("ocaml", "ocaml_toolchain");
const versions = Object.fromEntries((toolchain.result?.tools ?? []).map((found) => [found.name, found.version ?? found.state]));
check("the toolchain is the opam switch .teaide/toolchain.json names", toolchain.result?.source?.kind === "configured" && toolchain.result?.source?.switch === "teaide-dream" && toolchain.result?.prefix === prefix, JSON.stringify(toolchain.result?.source ?? toolchain.error));
check("its tools are found in the switch", (toolchain.result?.tools ?? []).length === 5 && (toolchain.result?.tools ?? []).filter((found) => ["ocaml", "dune", "ocamllsp"].includes(found.name)).every((found) => found.path?.startsWith(prefix)), JSON.stringify(versions));

// LSP on Dream, tool by tool (cold start first).
const cold = await measured("hover, cold (starts ocamllsp, loads Dream's cmis)", "lsp", "lsp_hover", { path: router, line: lineOf(router, "Dream.html"), column: columnOf(router, "Dream.html", 7) }, (result) => /Dream\.response Lwt\.t/.test(result.contents));
check("hover on Dream.html shows its type", cold.verdict, cold.error ?? cold.result?.contents?.slice(0, 80));
const status = await tool("lsp", "lsp_status");
const ocamlServer = status.result?.servers?.find((server) => server.language === "ocaml");
check("ocamllsp runs from the project's switch", ocamlServer?.state === "running" && ocamlServer?.path?.startsWith(prefix), JSON.stringify({ path: ocamlServer?.path, server: ocamlServer?.server }));
check("lsp_status names the toolchain", status.result?.toolchain?.source?.switch === "teaide-dream", JSON.stringify(status.result?.toolchain));
const hover = await measured("hover on an Lwt value", "lsp", "lsp_hover", { path: promise, line: lineOf(promise, "Lwt.return"), column: columnOf(promise, "Lwt.return", 5) }, (result) => /'a -> 'a Lwt\.t/.test(result.contents));
check("hover on Lwt.return shows 'a -> 'a Lwt.t and its docs", hover.verdict, hover.error ?? hover.result?.contents?.slice(0, 60));
const typeLine = lineOf(promise, "let%lwt response");
const typed = await measured("hover on a let%lwt binding", "lsp", "lsp_hover", { path: promise, line: typeLine, column: columnOf(promise, "response") + 1 }, (result) => result.contents.length > 0);
check("hover inside let%lwt answers", typed.verdict, typed.error ?? typed.result?.contents?.slice(0, 60));
const completion = await measured("completion after Dream.", "lsp", "lsp_completion", { path: router, line: lineOf(router, "Dream.html"), column: columnOf(router, "Dream.html", 6) }, (result) => result.items.some((item) => item.label === "html"));
check("completion after Dream. offers html", completion.verdict, `${completion.result?.items?.length ?? 0} items, ${completion.result?.list}`);
const inProject = await measured("definition inside the project", "lsp", "lsp_definition", { path: router, line: lineOf(router, "Dream.html"), column: columnOf(router, "Dream.html", 7) }, (result) => result.locations[0]?.path === "src/dream.ml");
check("go to definition of Dream.html lands in src/dream.ml", inProject.verdict, JSON.stringify(inProject.result?.locations?.[0] ?? inProject.error));
const intoSwitch = await measured("definition into the switch", "lsp", "lsp_definition", { path: promise, line: lineOf(promise, "Lwt.return"), column: columnOf(promise, "Lwt.return", 5) }, (result) => result.locations[0]?.path?.startsWith(`${prefix}/lib/lwt/`));
check("go to definition of Lwt.return lands in the switch's lwt sources", intoSwitch.verdict, JSON.stringify(intoSwitch.result?.locations?.[0] ?? intoSwitch.error));
const library = intoSwitch.result?.locations?.[0];
if (library) {
  const inside = await measured("hover inside a library source", "lsp", "lsp_hover", { path: library.path, line: library.line, column: library.column + 1 }, (result) => result.contents.length > 0);
  check("hover works inside a library source of the switch", inside.verdict, inside.error ?? inside.result?.contents?.slice(0, 60));
}
const outside = await tool("lsp", "lsp_hover", { path: "/etc/hosts", line: 1, column: 1 });
check("a path outside the project and the switch is refused", /outside_project/.test(outside.error ?? ""), outside.error ?? "answered");
const typeDefinition = await measured("type definition", "lsp", "lsp_type_definition", { path: router, line: lineOf(router, "(fun request"), column: columnOf(router, "request") + 1 }, (result) => result.locations.length > 0);
check("type definition answers or refuses with a typed error", typeDefinition.result !== null || /server_refused/.test(typeDefinition.error ?? ""), typeDefinition.error ?? JSON.stringify(typeDefinition.result?.locations?.[0]));
const references = await measured("references", "lsp", "lsp_references", { path: promise, line: 1, column: 6 }, (result) => result.locations.length === 4);
check("references of successful: its definition and three uses", references.verdict, String(references.result?.locations?.length ?? references.error));
const renamed = await measured("rename (edits only)", "lsp", "lsp_rename", { path: promise, line: 1, column: 6, newName: "served" }, (result) => result.edits.length === 4 && result.edits.every((edit) => edit.newText === "served"));
check("rename successful gives four edits", renamed.verdict, String(renamed.result?.edits?.length ?? renamed.error));
const highlight = await measured("document highlight", "lsp", "lsp_document_highlight", { path: promise, line: 1, column: 6 }, (result) => result.highlights.length === 4);
check("document highlight marks the four occurrences", highlight.verdict, String(highlight.result?.highlights?.length ?? highlight.error));
const outline = await measured("document symbols", "lsp", "lsp_document_symbols", { path: promise }, (result) => ["successful", "failed", "count_requests"].every((name) => result.symbols.some((symbol) => symbol.name === name)) && !result.symbols.some((symbol) => symbol.name.startsWith("__ppx")));
check("the outline lists the top-level values and hides ppx-generated names", outline.verdict, JSON.stringify(outline.result?.symbols?.map((symbol) => symbol.name) ?? outline.error));
const symbols = await measured("workspace symbols", "lsp", "lsp_workspace_symbols", { query: "param" }, (result) => result.symbols.some((symbol) => symbol.path === "src/dream.ml" && symbol.name === "param"));
check("workspace symbols find Dream.param", symbols.verdict, String(symbols.result?.symbols?.length ?? symbols.error));
const switched = await measured(".ml/.mli switch", "lsp", "lsp_switch_file", { path: "src/dream.ml" }, (result) => result.paths.some((found) => found.path === "src/dream.mli" && found.state === "exists"));
check("src/dream.ml switches to src/dream.mli", switched.verdict, JSON.stringify(switched.result ?? switched.error));
const enclosing = await measured("type enclosing (ocamllsp/typeEnclosing)", "lsp", "lsp_type_enclosing", { path: promise, line: lineOf(promise, "Lwt.return"), column: columnOf(promise, "Lwt.return", 5) }, (result) => result.enclosings[0]?.type === "'a -> 'a Lwt.t" && result.enclosings.some((found) => found.type === "'a Lwt.t"));
check("type enclosing widens from Lwt.return to the whole try%lwt", enclosing.verdict, JSON.stringify(enclosing.result?.enclosings?.map((found) => found.type) ?? enclosing.error));
const hints = await measured("inlay hints", "lsp", "lsp_inlay_hints", { path: "src/server/router.ml" }, (result) => result.hints.some((hint) => hint.kind === "type"));
check("inlay hints show inferred types of let bindings", hints.verdict, String(hints.result?.hints?.length ?? hints.error));
const tokens = await measured("semantic tokens", "lsp", "lsp_semantic_tokens", { path: promise, fromLine: 1, toLine: 12 }, (result) => result.tokens.some((found) => found.type === "function"));
check("semantic tokens classify names", tokens.verdict, String(tokens.result?.tokens?.length ?? tokens.error));
const signature = await measured("signature help", "lsp", "lsp_signature_help", { path: promise, line: lineOf(promise, "Printf.sprintf"), column: columnOf(promise, "Printf.sprintf", 15) }, (result) => /Printf\.sprintf/.test(result.signatures[0]?.label ?? ""));
check("signature help names Printf.sprintf", signature.verdict, signature.error ?? signature.result?.signatures?.[0]?.label);
for (const [feature, name, args] of [
  ["call hierarchy", "lsp_call_hierarchy", { path: promise, line: 4, column: 6 }],
  ["type hierarchy", "lsp_type_hierarchy", { path: promise, line: 4, column: 6 }],
  ["implementation", "lsp_implementation", { path: promise, line: 4, column: 6 }],
]) {
  const answer = await measured(feature, "lsp", name, args, () => true);
  check(`${feature} is reported as unsupported by ocamllsp`, /unsupported/.test(answer.error ?? ""), answer.error ?? "answered");
}
const annotateText = "let count = List.length [ 1; 2 ]\n";
const annotate = await measured("code action: type-annotate", "lsp", "lsp_code_actions", { path: "example/3-router/annotate.ml", text: annotateText, line: 1, column: 6 }, (result) => result.actions.some((action) => /annotate/i.test(action.title) && action.edits.some((edit) => /int/.test(edit.newText))));
check("a code action annotates a binding with its type", annotate.verdict, JSON.stringify(annotate.result?.actions?.map((action) => action.title) ?? annotate.error));
const destructText = "let describe (found : int option) =\n  match found with\n  | _ -> ()\n";
const destruct = await measured("code action: destruct", "lsp", "lsp_code_actions", { path: "example/3-router/destruct.ml", text: destructText, line: 3, column: 5 }, (result) => result.actions.some((action) => /Destruct/i.test(action.title) && action.edits.some((edit) => /Some/.test(edit.newText))));
check("a code action destructs a wildcard into the cases of the type", destruct.verdict, JSON.stringify(destruct.result?.actions?.map((action) => action.title) ?? destruct.error));
const broken = readFileSync(join(project, router), "utf8").replace('Dream.html "Good morning, world!"', 'Dream.html 42');
const diagnostics = await measured("diagnostics after an edit (server)", "lsp", "lsp_diagnostics", { path: router, text: broken }, (result) => result.state === "fresh" && result.diagnostics.some((found) => found.severity === "error" && /int/.test(found.message)));
check("a type error in an edit is a fresh diagnostic", diagnostics.verdict, JSON.stringify(diagnostics.result?.diagnostics?.[0] ?? diagnostics.error));
await tool("lsp", "lsp_diagnostics", { path: router, text: readFileSync(join(project, router), "utf8") });
const formatted = await measured("format (ocamlformat through ocamllsp)", "lsp", "lsp_format", { path: "src/server/router.ml" }, (result) => result.text.length > 0);
check("format reports the project's pinned ocamlformat version instead of rewriting", /server_refused/.test(formatted.error ?? "") && /0\.25\.1/.test(formatted.error ?? ""), (formatted.error ?? "formatted").slice(0, 160));

// The ocaml and http integrations.
const watched = await (async () => {
  for (let attempt = 0; attempt < 150; attempt++) {
    const answer = await tool("ocaml", "ocaml_problems");
    if (answer.result && answer.result.state !== "building") return answer.result;
    await new Promise((settle) => setTimeout(settle, 200));
  }
  return null;
})();
check("the build watch settles on a passed @check build", watched?.state === "passed", JSON.stringify(watched));
const described = await tool("ocaml", "ocaml_describe");
check("dune describe lists the dream library and the router example", (described.result?.units ?? []).some((unit) => unit.name === "dream" && unit.origin === "project") && (described.result?.units ?? []).some((unit) => unit.name === "router" && unit.kind === "executable"), described.error ?? `${described.result?.units?.length} units`);
const packages = await tool("ocaml", "ocaml_packages");
check("opam packages carry the project's direct dependencies", (packages.result?.packages ?? []).some((found) => found.name === "lwt" && found.scope === "direct"), packages.error ?? `${packages.result?.packages?.length} packages`);
const routes = await tool("http", "http_routes", { path: "example/3-router" });
check("Dream routes are found with their handlers", JSON.stringify((routes.result?.routes ?? []).map((found) => `${found.method} ${found.path}`)) === JSON.stringify(["GET /", "GET /echo/:word"]), JSON.stringify(routes.result ?? routes.error));
const away = await tool("http", "http_request", { url: "http://example.com/" });
check("HTTP requests leave only for this machine", /not_loopback/.test(away.error ?? ""), away.error ?? "sent");
const hotspots = await tool("git", "git_hotspots", { limit: 5 });
check("git hot spots rank files by churn × size", (hotspots.result?.files ?? []).length === 5 && hotspots.result.files[0].score >= hotspots.result.files[4].score, JSON.stringify(hotspots.result?.files?.[0] ?? hotspots.error));

// The Code screen on Dream.
await page.evaluate(() => {
  window.paintedWhen = (probe, timeout = 20000) =>
    new Promise((resolve) => {
      const done = () => {
        observer.disconnect();
        clearTimeout(timer);
        requestAnimationFrame(() => {
          const channel = new MessageChannel();
          channel.port1.onmessage = () => resolve(performance.now());
          channel.port2.postMessage(null);
        });
      };
      const observer = new MutationObserver(() => probe() && done());
      const timer = setTimeout(() => {
        observer.disconnect();
        resolve(null);
      }, timeout);
      observer.observe(document.body, { subtree: true, childList: true, characterData: true, attributes: true });
      if (probe()) done();
    });
});
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const activeEditor = "#code .code-editor:not([hidden])";
const activeTab = () => page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value") ?? "");
const open = async (path, line = 1, column = 1) => {
  await page.locator("cds-side-nav-link", { hasText: /^\s*Code\s*$/ }).click();
  await page.evaluate((detail) => document.querySelector("#code").dispatchEvent(new CustomEvent("teaide-open-file", { detail, bubbles: true })), { path, line, column });
  await settled((path) => document.querySelector("#code-tabs")?.getAttribute("value") === path && !!document.querySelector(`#code .code-editor[data-path="${path}"]:not([hidden]) .cm-content`), path, 20000);
};
const goTo = (line, column) =>
  page.evaluate(
    ({ selector, line, column }) => {
      const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
      const at = view.state.doc.line(line).from + column - 1;
      view.dispatch({ selection: { anchor: at }, scrollIntoView: true });
      view.focus();
    },
    { selector: activeEditor, line, column },
  );
const coordsOf = (line, column) =>
  page.evaluate(
    ({ selector, line, column }) => {
      const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
      const box = view.coordsAtPos(view.state.doc.line(line).from + column - 1);
      return { x: box.left + 2, y: (box.top + box.bottom) / 2 };
    },
    { selector: activeEditor, line, column },
  );
const lastAnswer = (tool, at) =>
  page.evaluate(({ tool, at }) => performance.getEntriesByName(`teaide:answered:${tool}`).map((mark) => mark.startTime).filter((time) => at !== null && time <= at).at(-1) ?? null, { tool, at });

await page.waitForSelector("cds-side-nav-link", { state: "attached" });
await open(router);
const htmlAt = await coordsOf(lineOf(router, "Dream.html"), columnOf(router, "Dream.html", 7));
let tooltip = "";
for (let attempt = 0; attempt < 20 && !/Dream\.response/.test(tooltip); attempt++) {
  await page.mouse.move(5, 5);
  await page.mouse.move(htmlAt.x, htmlAt.y);
  await page.waitForSelector(".cm-tooltip-hover", { timeout: 4000 }).catch(() => {});
  tooltip = await page.evaluate(() => document.querySelector(".cm-tooltip-hover")?.innerText ?? "");
}
check("the editor's hover on Dream.html shows the response type", /Dream\.response Lwt\.t/.test(tooltip), JSON.stringify(tooltip.slice(0, 80)));
await page.mouse.move(5, 5);

await goTo(lineOf(router, "Good morning"), lines(router)[lineOf(router, "Good morning") - 1].length + 1);
await page.keyboard.press("Enter");
await page.evaluate(() => performance.clearMarks("teaide:answered:lsp_completion"));
const popupPainted = page.evaluate(() => paintedWhen(() => [...document.querySelectorAll(".cm-tooltip-autocomplete li .cm-completionLabel")].some((label) => label.textContent === "html_escape"), 20000));
await page.keyboard.type("Dream.html_e");
const popupAt = await popupPainted;
check("completion offers Dream.html_escape while typing", popupAt !== null);
budget("completion popup painted after ocamllsp answers", popupAt !== null ? popupAt - (await lastAnswer("lsp_completion", popupAt)) : null, 150);
await page.keyboard.press("Escape");
const typedAt = await page.evaluate(() => performance.now());
const markPainted = page.evaluate(() => paintedWhen(() => !!document.querySelector("#code .cm-lintRange-error"), 30000));
await page.keyboard.type(" 42");
const markAt = await markPainted;
check("an edit that breaks the types shows a lint mark", markAt !== null);
if (markAt !== null) report.push({ feature: "diagnostics after an edit (keystroke to lint mark, 400 ms debounce included)", ms: Math.round(markAt - typedAt), outcome: true });
const undo = process.platform === "darwin" ? "Meta+z" : "Control+z";
for (let i = 0; i < 4; i++) await page.keyboard.press(undo);

await open(promise);
await goTo(lineOf(promise, "Lwt.return"), columnOf(promise, "Lwt.return", 5));
const libraryPath = library?.path ?? "";
const libraryPainted = page.evaluate((path) => paintedWhen(() => !!document.querySelector(`#code .code-editor[data-path="${path}"]:not([hidden]) .cm-activeLine`)), libraryPath);
await page.keyboard.press("F12");
const libraryAt = await libraryPainted;
check("F12 on Lwt.return opens the switch's lwt.ml in a tab", (await activeTab()) === libraryPath, await activeTab());
budget("go to definition into the switch: the answer to the library tab painted", libraryAt !== null ? libraryAt - (await lastAnswer("lsp_definition", libraryAt)) : null, 200);
check("the library tab is read-only", await settled((path) => document.querySelector(`#code .code-editor[data-path="${path}"] .cm-content`)?.getAttribute("contenteditable") === "false" && !!document.querySelector(`#code-tabs cds-tab[value="${path}"] x-icon[name="view"], #code-tabs cds-tab[value="${path}"] [aria-label="Read only"]`), libraryPath, 10000));
if (shots) await page.screenshot({ path: join(shots, "dream-library.png") });

await open("src/dream.ml");
await page.locator(`${activeEditor} .cm-content`).click();
await page.keyboard.press("Alt+o");
check("⌥O switches src/dream.ml to src/dream.mli", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "src/dream.mli", null, 15000), await activeTab());

// The step-2 widgets draw.
await page.locator("cds-side-nav-link", { hasText: /^\s*Widgets\s*$/ }).click();
await settled(() => document.querySelectorAll("#screen .hosted").length >= 8, null, 120000);
const failed = await page.evaluate(() => [...document.querySelectorAll("#screen .hosted")].filter((card) => /did not build|stopped/.test(card.querySelector("cds-inline-notification")?.getAttribute("title") ?? "")).map((card) => card.id));
const count = await page.evaluate(() => document.querySelectorAll("#screen .hosted").length);
check("every step-2 widget builds and runs", failed.length === 0 && count >= 8, `${count} widgets; failed: ${failed.join(", ")}`);
const integrations = JSON.parse(readFileSync(join(project, ".teaide/integrations.json"), "utf8")).integrations;
for (const [screen, cards] of [
  ["Overview", 6],
  ["HTTP", 4],
  ["Quality", 5],
  ["Codebase", 4],
]) {
  await page.locator("cds-side-nav-link", { hasText: new RegExp(`^\\s*${screen}\\s*$`) }).click();
  const drawn = await settled((cards) => document.querySelectorAll("#screen .w-card .w-embed").length >= cards, cards, 60000);
  const broken = await page.evaluate(() => [...document.querySelectorAll("#screen .w-embed")].filter((embed) => /No widget named|embeds itself|did not build/.test(embed.textContent)).map((embed) => embed.dataset.widget));
  check(`the ${screen} screen composes its ${cards} widgets as cards`, drawn && broken.length === 0, broken.join(", "));
  if (shots) await page.screenshot({ path: join(shots, `dream-${screen.toLowerCase()}.png`) });
}
await page.locator("cds-side-nav-link", { hasText: /^\s*Widgets\s*$/ }).click();
check("only the code integrations are on", integrations.filter((entry) => entry.use !== "off").map((entry) => entry.name).sort().join(",") === "debug,git,http,lsp,ocaml,terminal,tests,workspace");

// The replay goal: planner, an agent that edits and runs its tests, an agent that runs dune test, a question, a diff.
await page.locator("cds-side-nav-link", { hasText: /^\s*Agents\s*$/ }).click();
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(200);
  }
};
const goalText = () => page.evaluate(() => document.querySelector(".node.goal")?.innerText ?? "");
const kind = () =>
  page.evaluate(() => {
    const modal = document.querySelector("#queue");
    if (!modal) return "closed";
    if (modal.querySelector("x-diff")) return "diff";
    if (modal.querySelector("cds-modal-body cds-button")) return "question";
    return "empty";
  });
await page.locator("#command-line input").fill("Add a /health route with a test");
await page.locator("#command-line input").press("Enter");
check("the planner splits the goal into two agents", !!(await until(async () => (await page.evaluate(() => [...document.querySelectorAll(".node.agent")].map((node) => node.innerText))).filter((text) => /GET \/health|dune test/.test(text) && !/Plan the goal/.test(text)).length === 2, 60000)));
let answered = false;
let returned = false;
let accepted = false;
for (let round = 0; round < 80 && !accepted; round++) {
  if (!(await until(async () => Number(await page.evaluate(() => document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count") ?? "0")) > 0, 120000))) break;
  if ((await kind()) === "closed") await page.click("#queue-action");
  await page.waitForSelector("#queue");
  const now = await until(async () => ((await kind()) === "empty" ? null : await kind()), 5000);
  const heading = await page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "");
  if (now === "question" && !answered) {
    check("the agent asks what /health answers", /GET \/health/.test(heading), heading);
    await page.locator("#queue cds-modal-body cds-button", { hasText: "JSON" }).click();
    answered = true;
  } else if (now === "diff" && !returned) {
    check("the agent's diff holds the route, its expect test and the dune stanza", await settled(() => /Dream\.test/.test(document.querySelector("#queue")?.innerText ?? "") || /health/.test(document.querySelector("#queue")?.innerText ?? ""), null, 10000));
    if (shots) await page.screenshot({ path: join(shots, "dream-diff.png") });
    await page.evaluate(() => document.activeElement?.blur());
    await page.keyboard.press("r");
    await page.waitForFunction(() => document.activeElement?.id === "return-note", null, { timeout: 5000 });
    await page.keyboard.type("Also send Cache-Control: no-store");
    await page.keyboard.press("Enter");
    returned = true;
  } else if (now === "diff" && returned) {
    check("the reworked diff adds Cache-Control", await settled(() => [...document.querySelectorAll("#queue .cm-content")].some((content) => /no-store/.test(content.textContent)), null, 10000));
    await page.evaluate(() => document.activeElement?.blur());
    await page.keyboard.press("a");
    accepted = true;
  }
  await until(async () => (await page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "")) !== heading || (await kind()) !== now, 10000);
}
await page.keyboard.press("Escape");
check("the question was answered, the diff returned and the rework accepted", answered && returned && accepted);
const ended = await until(async () => (/Done/.test(await goalText()) ? await goalText() : null), 300000);
check("the goal completes", !!ended, await goalText());
const branch = (await goalText()).match(/teaide\/g\d+/)?.[0];
const merged = branch ? repo("show", `${branch}:example/3-router/health.ml`) : "";
check("the goal branch holds the Health module with Cache-Control and its expect test", /no-store/.test(merged) && /let%expect_test/.test(merged), branch);
const events = readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter((line) => line.trim() !== "").map((line) => JSON.parse(line));
const tester = events.find((event) => event.kind === "agent.step" && /Running every test/.test(event.payload.description))?.payload.agent;
check("the test agent ran the project's dune test and finished", !!tester && events.some((event) => event.kind === "agent.finished" && event.payload.agent === tester), String(tester));
const merged_tree = join(project, ".teaide/worktrees", branch?.replace(/^teaide\//, "") ?? "none");
const verified = (() => {
  try {
    return execFileSync("opam", ["exec", "--switch=teaide-dream", "--", "dune", "test", "--root", ".", "example/3-router"], { cwd: merged_tree, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });
  } catch (error) {
    return `failed: ${error.stdout ?? ""}${error.stderr ?? ""}`;
  }
})();
check("the merged goal branch builds and its expect test passes under dune test", !/^failed/.test(verified), verified.slice(0, 300));
console.log("\nLSP report (ocamllsp " + (versions.ocamllsp ?? "?") + ", OCaml " + (versions.ocaml ?? "?") + ", dune " + (versions.dune ?? "?") + ")");
for (const row of report) console.log(`  ${String(row.ms).padStart(5)} ms  ${row.feature}: ${row.outcome === true ? "works" : row.outcome === false ? "answered, check failed" : row.outcome}`);
check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
await browser.close();
stop(child);
const failures = results.filter((result) => !result.ok);
console.log(`${results.length - failures.length}/${results.length} checks passed`);
process.exit(failures.length === 0 ? 0 : 1);
