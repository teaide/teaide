// The Show HN ask, end to end, on the replay provider and a fake Grafana, at 1440: a scratch project and config with a
// copy of the example store; `uvx` on PATH is a fake that checks it was asked for mcp-grafana 2.7.0, with its usage
// statistics off and both values, and runs TeaIDE's demo Grafana server (integrations/teaide_mcp.exe grafana, the taxonomy world), whose answers have
// mcp-grafana's shapes. Grafana installs from the Store with one card, its Connect page takes the address and the
// token, and it opens connected on its firing alerts. Then "Make a widget with my service's error rate and p95 latency
// from Grafana", typed on Home: the hints route it to the maker, whose brief shows Grafana's Prometheus tools and no
// demo double; the replayed widget (the pattern "A figure from an untyped answer") lists the Prometheus datasources and
// queries both through Grafana; Keep lands it in the person's own TeaIDE with no other card; its chat's Pin to home puts
// it on Home, where its tile draws the error rate and the p95 its queries answered. No model, no Grafana, no internet.
// Usage: node grafana-widget.mjs [build dir] [shots dir].
import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { chmodSync, cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3] ? resolve(process.argv[3]) : null;
if (shots) mkdirSync(shots, { recursive: true });
const teaide = join(build, "core/bin/main.exe");
const demo = join(build, "integrations/teaide_mcp.exe");
const publicKey = "ed25519:JyZrqD5aPk5J3uDj_6msy-yIv0B-XYOGtxCD0PL8794";
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const until = async (probeOnce, timeout = 30000, every = 250) => {
  const end = Date.now() + timeout;
  while (Date.now() < end) {
    const value = await Promise.resolve(probeOnce()).catch(() => null);
    if (value) return value;
    await new Promise((done) => setTimeout(done, every));
  }
  return null;
};

const scratch = mkdtempSync(join(tmpdir(), "teaide-grafana-widget-"));
const project = join(scratch, "shop");
const config = join(scratch, "config");
const store = join(scratch, "store");
const bin = join(scratch, "bin");
const asked = join(scratch, "uvx-asked.json");
mkdirSync(project);
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# A shop\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
mkdirSync(join(config, "workspace"), { recursive: true });
cpSync(join(root, "examples/store"), store, { recursive: true });
writeFileSync(join(config, "workspace/settings.json"), JSON.stringify({ "store.sources": [{ name: "examples", at: store, key: publicKey }] }));
mkdirSync(bin);
writeFileSync(
  join(bin, "uvx"),
  `#!/bin/sh
printf '{"args":"%s","url":"%s","token":"%s"}\\n' "$*" "$GRAFANA_URL" "$GRAFANA_SERVICE_ACCOUNT_TOKEN" >> '${asked}'
[ "$*" = "mcp-grafana==2.7.0 --usage-stats=disabled" ] && [ -n "$GRAFANA_URL" ] && [ -n "$GRAFANA_SERVICE_ACCOUNT_TOKEN" ] || exit 64
TEAIDE_DEMO_WORLD=taxonomy exec '${demo}' grafana
`,
);
chmodSync(join(bin, "uvx"), 0o755);

const errorRate = 'sum(rate(http_requests_total{service="api",code=~"5.."}[5m]))';
const p95 = 'histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{service="api"}[5m])))';
// The widget as the maker is shown to write it ("A figure from an untyped answer", skills/project-widgets).
const widget = `\`\`\`elm
module ServiceHealth exposing (main)

{-| Display title: Service health -}

import Feed exposing (Feed)
import Grafana
import Json.Decode as Decode
import Json.Encode as Encode
import Live
import Widget exposing (Widget)


type alias Model =
    { sources : Feed (List String), errors : Feed (List Float), latency : Feed (List Float) }


type Msg
    = GotSources Decode.Value
    | GotErrors Decode.Value
    | GotLatency Decode.Value


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { sources = Feed.Waiting, errors = Feed.Waiting, latency = Feed.Waiting }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


errorRate : String
errorRate =
    ${JSON.stringify(errorRate)}


p95 : String
p95 =
    ${JSON.stringify(p95)}


instant : String -> String -> Encode.Value
instant uid expr =
    Encode.object [ ( "datasourceUid", Encode.string uid ), ( "expr", Encode.string expr ), ( "queryType", Encode.string "instant" ), ( "endTime", Encode.string "now" ) ]


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        (Grafana.listDatasourcesFeed (Encode.object [ ( "type", Encode.string "prometheus" ) ]) GotSources
            :: (case model.sources of
                    Feed.Ready (uid :: _) ->
                        [ Grafana.queryPrometheusFeed (instant uid errorRate) GotErrors
                        , Grafana.queryPrometheusFeed (instant uid p95) GotLatency
                        ]

                    _ ->
                        []
               )
        )


latest : Decode.Decoder (List Float)
latest =
    Decode.field "data"
        (Decode.list
            (Decode.field "value" (Decode.index 1 Decode.string)
                |> Decode.andThen (\\text -> String.toFloat text |> Maybe.map Decode.succeed |> Maybe.withDefault (Decode.fail ("not a number: " ++ text)))
            )
        )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotSources value ->
            ( { model | sources = Feed.decode (Decode.field "datasources" (Decode.list (Decode.field "uid" Decode.string))) value }, Cmd.none )

        GotErrors value ->
            ( { model | errors = Feed.decode latest value }, Cmd.none )

        GotLatency value ->
            ( { model | latency = Feed.decode latest value }, Cmd.none )


fed : String -> Feed a -> (a -> Widget Msg) -> Widget Msg
fed what feed ready =
    case feed of
        Feed.Waiting ->
            Widget.skeleton 2

        Feed.Refused error ->
            Widget.callout Widget.Error ("Could not read " ++ what) [ Widget.text "Check that Grafana is connected, then refresh.", Widget.details "Details" (Widget.code (Feed.reason error)) ]

        Feed.Garbled report ->
            Widget.callout Widget.Error ("The answer for " ++ what ++ " did not fit") [ Widget.details "Details" (Widget.code report) ]

        Feed.Ready answer ->
            ready answer


figure : String -> String -> (Float -> String) -> (Float -> Widget.Tone) -> List Float -> Widget Msg
figure label query shown tone series =
    case series of
        [] ->
            Widget.emptyState Widget.NoData ("No series for " ++ label) "The query matched no series in this datasource." []

        value :: _ ->
            Widget.column [ Widget.tonedStat (tone value) label (shown value), Widget.muted query ]


view : Model -> Widget Msg
view model =
    case model.sources of
        Feed.Ready [] ->
            Widget.emptyState Widget.NoData "No Prometheus datasource" "This Grafana has no Prometheus datasource to query." []

        _ ->
            Widget.liveTile { badge = Nothing, faces = faces model }
                (Widget.column
                    [ fed "the error rate" model.errors (figure "5xx per second" errorRate String.fromFloat errorTone)
                    , fed "the p95 latency" model.latency (figure "p95 latency" p95 milliseconds latencyTone)
                    ]
                )


milliseconds : Float -> String
milliseconds seconds =
    String.fromInt (round (seconds * 1000)) ++ " ms"


errorTone : Float -> Widget.Tone
errorTone rate =
    if rate > 1 then
        Widget.Danger

    else
        Widget.Good


latencyTone : Float -> Widget.Tone
latencyTone seconds =
    if seconds > 0.5 then
        Widget.Danger

    else
        Widget.Good


faces : Model -> List ( Widget.TileSize, List (Widget Msg) )
faces model =
    case ( model.errors, model.latency ) of
        ( Feed.Ready (rate :: _), Feed.Ready (seconds :: _) ) ->
            [ ( Widget.Small, [ Widget.tonedStat (latencyTone seconds) "p95" (milliseconds seconds) ] )
            , ( Widget.Medium, [ Widget.column [ Widget.tonedStat (errorTone rate) "5xx/s" (String.fromFloat rate), Widget.tonedStat (latencyTone seconds) "p95" (milliseconds seconds) ] ] )
            ]

        _ ->
            [ ( Widget.Small, [ Widget.muted "Service health" ] ) ]
\`\`\``.split("\n");
writeFileSync(join(project, ".teaide/replay.json"), JSON.stringify({ widgets: [{ widget: "grafana", turns: [{ reply: widget }] }] }));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: ".teaide/replay.json" }));

const env = { ...process.env, TEAIDE_CONFIG: config, TEAIDE_NAME: "Dev", TEAIDE_KEY_STORE: "file", PATH: `${bin}:${process.env.PATH}`, GRAFANA_URL: "", GRAFANA_SERVICE_ACCOUNT_TOKEN: "" };
delete env.TEAIDE_DEMO_WORLD;
const child = start(teaide, [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"], env });
const url = new URL(await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length)))));
const events = () => {
  const log = join(project, ".teaide/log/events.jsonl");
  return existsSync(log) ? readFileSync(log, "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)) : [];
};
const logged = (kind) => events().filter((event) => event.kind === kind);
const received = () => {
  const file = join(project, ".teaide/replay/received.jsonl");
  return existsSync(file) ? readFileSync(file, "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)) : [];
};

const browser = await chromium.launch({ channel: "chrome", headless: true });
const context = await browser.newContext({ viewport: { width: 1440, height: 900 } });
const page = await context.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
const settled = (fn, arg, timeout = 30000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shoot = async (name) => shots && (await page.screenshot({ path: join(shots, `grafana-${name}.png`) }));
await page.goto(`${url}&workspace=home`, { timeout: 120000 });
check("the home screen draws", await page.locator('.wb-home [data-dock][aria-label^="Store"]:visible').first().waitFor({ timeout: 90000 }).then(() => true, () => false));

await page.locator('[data-dock][aria-label^="Store"]:visible').first().click();
await settled(() => !!document.querySelector('#store .store-row[data-app="grafana"]'));
await page.locator('#store .store-row[data-app="grafana"] .store-row-main').click();
check("Grafana's Store page opens", await settled(() => /Dashboards, alerts and queries from your own Grafana/.test(document.querySelector("#store-page")?.innerText ?? "")));
await page.locator('#store-page [data-store="install"]').click();
const card = await until(() => logged("consent.asked").find((event) => event.payload.call[0] === "app_install" && event.payload.call[1].app === "grafana"));
const lines = JSON.stringify(card?.payload.call[1] ?? {});
check(
  "Install raises one card: mcp-grafana 2.7.0 from PyPI on this machine, any site, both values asked once",
  /mcp-grafana/.test(lines) && /2\.7\.0/.test(lines) && /GRAFANA_URL/.test(lines) && /GRAFANA_SERVICE_ACCOUNT_TOKEN/.test(lines),
  lines.slice(0, 900),
);
const review = page.locator(`.hs-banner[data-held="consent:${card?.payload.consent}"] [data-answer="Review"]`);
await review.click();
await page.locator('.hs-sheet [data-press="Install"]').click();
check("Allow installs Grafana", !!(await until(() => logged("app.installed").find((event) => event.payload.app === "grafana"))));
const fields = await settled(() => /Connect Grafana/.test(document.querySelector("#ap-connect-page")?.innerText ?? "") && !!document.querySelector("#ap-field-1") && !!document.querySelector("#ap-field-2"), null, 30000);
const connectText = await page.evaluate(() => document.querySelector("#ap-connect-page")?.innerText.replace(/\s+/g, " ") ?? "");
check("Install opens Grafana on Connect with its two fields, the address and a service account token, and no variable names", fields && /Your Grafana’s address/.test(connectText) && /service account token/.test(connectText) && !/GRAFANA_/.test(connectText), connectText.slice(0, 600));
await shoot("connect");
await page.locator("#ap-field-1").fill("https://grafana.example.test");
await page.locator("#ap-field-2").fill("glsa_test_token");
await page.locator("#ap-connect").click();
const connected = await settled(() => /Grafana is connected\./.test(document.querySelector("#ap-connected")?.innerText ?? ""), null, 60000);
const uvx = existsSync(asked) ? readFileSync(asked, "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)) : [];
check(
  "Connect starts mcp-grafana==2.7.0 through uvx, its usage statistics off, with the address and the token it was given",
  connected && uvx.some((run) => run.args === "mcp-grafana==2.7.0 --usage-stats=disabled" && run.url === "https://grafana.example.test" && run.token === "glsa_test_token"),
  JSON.stringify({ connected, uvx }),
);
const alerts = await settled(() => document.querySelectorAll("#ap-first .ap-row").length > 0, null, 60000);
check("Grafana opens connected on its firing alerts, read through its server", alerts, (await page.evaluate(() => document.querySelector("#ap-connected")?.innerText ?? "")).slice(0, 400));
await shoot("connected");

const words = "Make a widget with my service's error rate and p95 latency from Grafana";
await page.locator(".hs-appbar [data-start-home]").click().catch(() => {});
const ask = page.locator("#hs-ask-top");
await ask.waitFor({ timeout: 30000 });
await ask.click();
await ask.fill(words);
await ask.press("Enter");
const goal = await until(() => logged("goal.created").find((event) => /error rate and p95 latency from Grafana/.test(JSON.stringify(event.payload)))?.payload.goal, 30000);
const routed = logged("goal.routed").find((event) => event.payload.goal === goal)?.payload;
check("the words on Home are routed by the hints to the widget maker, for the person's own TeaIDE", routed?.target?.[0] === "workspace" && routed.target[1].surface === "widget" && routed.target[1].place === "personal" && routed.by === "hints", JSON.stringify(routed));
const prompt = await until(() => received().find((turn) => /^widget: /.test(turn.cue)), 60000);
const system = prompt?.system ?? "";
const needs = system.slice(system.indexOf("## What this ask needs"));
const shownModules = [...needs.matchAll(/^module (\w+)/gm)].map((found) => found[1]);
check(
  "the maker's brief shows Grafana's Prometheus tools whole, with their arguments, and no other module",
  shownModules.length > 0 && shownModules.every((name) => name === "Grafana") && /queryPrometheusFeed/.test(needs) && /listDatasourcesFeed/.test(needs) && /datasourceUid/.test(needs),
  JSON.stringify(shownModules) + " " + needs.slice(0, 600),
);
const index = system.slice(system.indexOf("## Every other module"), system.indexOf("## What this ask needs"));
check("no demo double reaches the maker: Sentry, Datadog and PagerDuty answer made-up data until connected", /^- Grafana \(/m.test(index) && !/^- (Sentry|Datadog|Pagerduty) \(/m.test(index), index.slice(0, 600));
check("the maker is shown how to read an untyped answer, with mcp-grafana's own shapes", /A figure from an untyped answer/.test(system) && /"value": \[ 1766217600, "0\.012" \]/.test(system));
const agents = () => logged("agent.spawned").filter((event) => event.payload.goal === goal).map((event) => event.payload.agent);
const keep = await until(() => logged("decision.asked").find((event) => agents().includes(event.payload.agent)), 120000);
check("the maker builds it, runs it against Grafana and asks to keep it", /Keep it\?/.test(keep?.payload.question ?? ""), JSON.stringify({ keep, steps: logged("agent.step").filter((event) => agents().includes(event.payload.agent)).map((event) => event.payload.description) }));
check("Home shows the maker's question with Keep", await page.getByRole("button", { name: "Keep", exact: true }).first().waitFor({ timeout: 30000 }).then(() => true, () => false));
await shoot("made");
await page.getByRole("button", { name: "Keep", exact: true }).first().click();
const made = await until(() => logged("widget.made").find((event) => event.payload.goal === goal)?.payload, 30000);
check("Keep lands Service health in the person's own TeaIDE, not in the repository", !!made && existsSync(join(config, "widgets", "ServiceHealth.elm")) && !existsSync(join(project, "widgets")) && repo("status", "--porcelain") === "", JSON.stringify(made));
check("the only consent card was Grafana's install: reading through it needs no other", logged("consent.asked").length === 1, JSON.stringify(logged("consent.asked").map((event) => event.payload.said)));
await page.locator('[data-dock][aria-label^="Chats"]:visible').first().click();
await page.locator(".ch-row[data-chat]", { hasText: "error rate and p95" }).first().click().catch(() => {});
const madeCard = '.ch-thread .ch-made[data-made="ServiceHealth"]';
check("its chat shows the widget's card, Service health, with Pin to home", await settled((at) => /Service health/.test(document.querySelector(at)?.innerText ?? "") && /Pin to home/.test(document.querySelector(at + " .ch-pin")?.textContent ?? ""), madeCard, 30000), await page.evaluate(() => document.querySelector(".ch-thread")?.innerText.slice(-400) ?? "no thread"));
await page.locator(madeCard + " .ch-pin").dispatchEvent("click");
check("Pin to home puts it on Home", await settled((at) => /On home/.test(document.querySelector(at + " .ch-pin")?.textContent ?? ""), madeCard, 15000));
await page.locator("[data-start-home]:visible").first().click().catch(() => {});
const cell = '.hs-cell [data-widget$="ServiceHealth"]';
let faced = "";
const drawn = await until(async () => {
  faced += " | " + (await page.evaluate((at) => document.querySelector(at)?.innerText.replace(/\s+/g, " ") ?? "", cell));
  return /27\.7/.test(faced) && /760 ms/.test(faced) && (await page.evaluate((at) => [...document.querySelectorAll(at + " *")].every((node) => node.children.length > 0 || node.scrollWidth <= node.clientWidth + 1), cell));
}, 60000, 500);
check("on Home its live tile draws the 5xx rate and the p95 its queries answered through Grafana, neither cut", !!drawn, faced.slice(0, 200) + " … " + faced.slice(-300) || (await page.evaluate(() => [...document.querySelectorAll("[data-widget]")].map((tile) => tile.dataset.widget).join(", "))));
await shoot("home");

check("no page errors", errors.length === 0, errors.join("; "));
await context.close();
await browser.close();
stop(child);
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
