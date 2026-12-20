# Observability

Every TeaIDE process records spans, logs and metrics. The cloud server, which has no project, records them only over OTLP ("Cloud server", below). The others always go to the project, under `.teaide/telemetry/`, where the `telemetry` integration reads them back for widgets. When `OTEL_EXPORTER_OTLP_ENDPOINT` is set, the same signals also go over OTLP/HTTP to Grafana, Honeycomb, Datadog or any OpenTelemetry Collector.

Everything is ready-made where possible:

| Piece | Library | Licence |
| --- | --- | --- |
| Instrumentation front end | `trace` 0.12 (c-cube) | MIT |
| Collector for `trace`, SDK, batching, W3C trace context, OTLP protobuf and JSON codecs | `opentelemetry`, `opentelemetry.trace`, `opentelemetry-client` 0.91.1 | MIT |
| OTLP/HTTP exporter | `opentelemetry-client-ocurl` 0.91.1 | MIT |
| Ambient span across Lwt binds | `ambient-context-lwt` 0.2 | MIT |
| GC metrics | OCaml 5 `runtime_events` when the process runs with it, `Gc.quick_stat` otherwise | LGPL-2.1 with the OCaml linking exception |
| Browser tracing | `@opentelemetry/api` 1.9.1, `core`, `resources`, `sdk-trace-base`, `sdk-trace-web` 2.8.0, `exporter-trace-otlp-http` 0.219.0 | Apache-2.0 |

All of them allow commercial closed-source use.

## Where the code is

- `core/telemetry/telemetry.ml(i)`: the `Telemetry` library.
- `integrations/traced.ml(i)`: the hook `Rpc.serve` calls in every `teaide-mcp` server (`Traced.start`, `Traced.call`).
- `integrations/telemetry_server.ml`: the `telemetry` MCP server. It is not `integrations/telemetry.ml`, because a `Telemetry` module in the `teaide-mcp` executable would hide the library of the same name.
- `elements/js/telemetry.js`: browser tracing.
- `demo/widgets/60-Traces.elm`, `61-Health.elm`: widgets on the `telemetry` integration.
- `docs/observability-wiring.patch`: the calls into the core, the server, the shell and `rpc.ml`.

## Pipeline

```
trace (Trace_core.with_span / enter_span / message / counter_int)
  └─ sampling collector (core/telemetry)          decides which root spans are recorded, aggregates counters
       └─ opentelemetry.trace collector            turns trace spans into OTEL spans, logs and metrics
            └─ OTEL SDK providers (batches of 200, flushed every second)
                 ├─ local sink   → .teaide/telemetry/{spans,logs,metrics}.jsonl     always
                 └─ ocurl OTLP   → $OTEL_EXPORTER_OTLP_ENDPOINT/v1/{traces,metrics,logs}   when the variable is set
```

The two destinations are two exporters behind one SDK, not two `trace` collectors. Two collectors would give every span two different ids, so a trace id seen in the IDE could not be looked up in Honeycomb. With one pipeline the ids are the same everywhere.

A ticker thread runs every 0.5 s: it reads the GC, flushes batches and exports metrics every 10 s. At exit the process flushes what is left (up to 2 s for the OTLP queue). A process killed with SIGKILL, or the core stopped with Ctrl-C, loses at most the last second of spans.

## Files

- `.teaide/telemetry/spans.jsonl`, `logs.jsonl`, `metrics.jsonl`: one OTLP export request per line (`{"resourceSpans": …}`, `{"resourceLogs": …}`, `{"resourceMetrics": …}`).
- The encoding is the protobuf JSON mapping with hex `traceId`/`spanId`/`parentSpanId`, which is what the OpenTelemetry Collector's `file` exporter writes and its `otlpjsonfile` receiver reads. Enums are written as names (`"STATUS_CODE_ERROR"`); spans from the browser use numbers. Readers accept both.
- When a file would pass 8 MB it is renamed to `<signal>.1.jsonl` (replacing the older one) and a new file starts. At most 48 MB stay on disk.
- The core and every `teaide-mcp` server append to the same files. Writes are serialised across processes with `lockf` on `.teaide/telemetry/.lock`, so lines never interleave.
- `.teaide/` is already ignored by git in TeaIDE projects.
- A write that fails (disk full, folder removed) drops that batch; telemetry never stops the IDE.

## Library: `core/telemetry` (`Telemetry`)

```ocaml
type attribute = string * [ `String of string | `Int of int | `Float of float ]
type service = Core | Mcp of string
type error = Started | Unwritable of { path : string; problem : Unix.error }

val start : project:string -> service:service -> (unit, [> `Telemetry of error ]) result
val stop : unit -> unit                    (* exports what is left, within 2 s; runs at exit by itself *)

module Server : sig                        (* a process with no project: OTLP only, off with no endpoint *)
  module Settings : sig
    type t
    type error = Unreadable of string | Not_a_setting of int
    val read : string -> (t, [> `Settings of error ]) result
  end
  type export = Otlp | Off
  type error = Recording
  val start : name:string -> ?settings:Settings.t -> unit -> (export, [> `Server of error ]) result
end

module Files : sig
  type signal = Spans | Logs | Metrics
  val of_project : project:string -> signal -> string list   (* rotated file first *)
end

module Context : sig                       (* W3C traceparent *)
  type t
  val of_traceparent : string -> t option  (* an unparsable header starts a new trace, as W3C says *)
  val traceparent : t -> string
  val current : unit -> t                  (* the active span, or a fresh unsampled context *)
  val recorded : unit -> t option          (* the active span, when this process records it *)
end

module Metric : sig
  type counter = Ws_frames | Ws_bytes | Widget_trees | Widget_patches | Cloud_relayed | Cloud_rate_limited | Cloud_sign_ins
  type histogram = Integration_call | Mcp_tool | Widget_update | Widget_view | Cloud_request | Cloud_store
  type gauge = Cloud_links | Cloud_streams
  val add : counter -> int -> attribute list -> unit
  val record : histogram -> float -> attribute list -> unit
  val set : gauge -> int -> attribute list -> unit
end

module Span : sig
  type t
  type origin = Entry | Nested | Remote of Context.t | Incoming of Context.t
  type measure = { histogram : Metric.histogram; attributes : attribute list }
  val run : ?measure:measure -> origin -> string -> attribute list -> (t -> 'a) -> 'a
  val lwt : ?measure:measure -> origin -> string -> attribute list -> (t -> 'a Lwt.t) -> 'a Lwt.t
  val set : t -> attribute list -> unit
  val event : t -> string -> attribute list -> unit
  val outcome : t -> ('e -> string) -> ('a, 'e) result -> ('a, 'e) result
end

module Log : sig
  type level = Debug | Info | Warning | Error
  val write : level -> string -> attribute list -> unit
end

module Browser : sig
  type error = Not_json | Not_traces | Not_recording
  val received : string -> (unit, [> `Browser of error ]) result
end
```

- `Span.run` and `Span.lwt` make the span the ambient one for the work, so nested `trace` spans (ours and teagent's) become its children, across Lwt binds and `Lwt.async`.
- `measure` sends the span's duration to a histogram with the given attributes plus `teaide.outcome` (`ok` or `error`). The histogram is recorded even when the span itself is not.
- `outcome` marks the span failed on `Error`, with the described error as the status message, and returns the result unchanged: `Lwt.map (Telemetry.Span.outcome span Fun.id) (Client.call …)`.
- An exception escaping the work is recorded on the span and re-raised.
- Attribute strings are clipped to 4 KB.

## What gets recorded

Recording every operation would drown the files: the hub polls every widget source every 3 s and the host redraws every widget every 0.7 s. The rule is:

- **`Entry` spans start traces.** They are the moments something happens: a command from the shell, a widget built, a person's event, new data reaching a widget, a model attempt.
- **`Nested` spans join a trace and are dropped on their own.** A poll of an integration or a redraw without a cause is not recorded as a span; its duration still goes to the histograms.
- **`Remote` spans continue another process's trace** and follow its sampling decision: an unsampled `traceparent` (flags `00`) records nothing.
- **`Incoming` spans are a server's requests.** They continue the caller's trace when the caller records it, and start a trace of their own otherwise, so a caller cannot switch a server's tracing off.
- Polls send an unsampled `traceparent`, so `teaide-mcp` records metrics only for them.
- The same rule applies to spans that libraries make with `trace`: a root span is kept only if it is an entry point. teagent's `live.view` from an idle redraw is dropped; under `widget.update` it is kept.
- **Telemetry does not observe itself.** A widget update fed by the `telemetry` integration is `Nested`, otherwise a traces widget would make a new trace every time it shows one.
- Metrics export only the series that changed since the last export, so idle `teaide-mcp` servers write nothing.

## Span taxonomy

| Span | Where | Origin | Attributes |
| --- | --- | --- | --- |
| `ws.command <kind>` | shell, `elements/js/telemetry.js` | root | `teaide.command`, `teaide.ws.bytes`, `teaide.ws.reply_bytes`; ends when the next frame arrives |
| `ui.render` | shell | child of `ws.command`, or a root when a frame took ≥ 50 ms to paint | from the frame's arrival to the next paint |
| `element.update` | shell | root, only when a setter took ≥ 8 ms | `teaide.element`, `teaide.property` (`x-*` elements) |
| `ui.longtask` | shell | root | `teaide.attribution` (PerformanceObserver `longtask`) |
| `command <kind>` | core, `Server` | `Remote` from the frame's `traceparent`, else `Entry` | `teaide.command` |
| `widget.build` | core, `Host.build` | `Entry` | `teaide.widget`; error status when the widget failed |
| `widget.update` | core, `Host.event` | `Entry` | `teaide.widget`, `teaide.cause = event`; measured in `teaide.widget.update.duration` |
| `widget.listen` | core, `Host.moved` | `Entry` (`Nested` for telemetry sources) | `teaide.widget`, `teaide.source`; measured with `teaide.cause = listen` |
| `widget.view` | core, `Host.redrawn` | `Nested` | `teaide.widget`; measured in `teaide.widget.view.duration` |
| `integration.call <integration>.<tool>` | core, `Hub` | `Nested` | `teaide.integration`, `teaide.tool`, `teaide.cause` (`call` or `feed`), outcome as status; measured in `teaide.integration.call.duration` |
| `mcp.server <tool>` | `teaide-mcp`, `Traced.call` | `Remote` from `params._meta.traceparent`, else `Entry` | `teaide.mcp.server`, `teaide.tool`, `mcp.method.name`; error status with the `Tool.failure` code and text |
| `lsp.request <method>` | `teaide-mcp lsp`, `Lsp_session.request` | `Nested` | `lsp.method`, `teaide.lsp.server` |
| `maker.attempt` | core, `Maker.ask` | `Entry` | `teaide.attempt`; a retry nests under the attempt it follows |
| `model.turn` | core, `Model.turn` (widgets and agents) | `Nested` | `teaide.model`, `teaide.turn`, `teaide.tokens.input`, `teaide.tokens.output`; error status with the model fault |
| `agents.goal` | core, `Agents.start` | `Entry` (under `command input.submit`) | `teaide.goal`; the root of a goal's trace |
| `agents.session` | core, `Agents` | `Nested` | `teaide.goal`, `teaide.agent`, `teaide.task`; one teagent session (the planner, a part, a rework) |
| `agents.step` | core, `Agents` | manual, under the session | `teaide.agent`, `teaide.step`; from one `step` the model names to the next |
| `agents.call` | core, `Agents` | `Nested` | `teaide.agent`, `teaide.call` (`read`, `edit`, `api.Slack.slackSendMessage`, …); teagent's `handler.call` nests under it |

Logs: `widget.failed` (error, with `teaide.widget` and `teaide.failure`), and every `trace` message from libraries.

Interpreter step counts are not counted by the host: teagent reports them on its own spans (below). This needs teagent 1fb8482 (R-T8); before the bump the widget spans simply have no teagent children.

### teagent spans (R-T8)

teagent instruments itself with `trace`, so the same collector records it. Its spans become children of the host span that is active (the ambient span travels through Lwt).

| teagent emits | Recorded as | Parent in TeaIDE |
| --- | --- | --- |
| span `interp.entry` {global, steps, budget, outcome} | span | `widget.view`, `widget.update`, `widget.listen`, `widget.build` |
| async span `handler.call <name>` {class, outcome} | span | the widget span whose task made the call; `integration.call` spans nest under it |
| spans `live.init`, `live.update`, `live.view`, `live.listen` {steps} | spans | the widget span |
| async span `model.request` {tokens_in, tokens_out, tokens_cached or error} | span | whichever entry span runs the session |
| messages `session.event` {agent, kind, step, tokens}, `handler.denied` {call, reason} | log records with these attributes, tied to the active span | — |
| counters `interp.steps`, `handler.calls.<class>`, `handler.denials` | gauges (the last value in each 10 s export) | — |

A teagent root span with no TeaIDE span around it is dropped by the sampling rule. Agent sessions, when the core starts running them, need an `Entry` span (for example `agent.session`) around `Session.solve`.

## Metrics

| Metric | Kind | Unit | Attributes |
| --- | --- | --- | --- |
| `teaide.integration.call.duration` | histogram | ms | `teaide.integration`, `teaide.tool`, `teaide.outcome` |
| `teaide.mcp.tool.duration` | histogram | ms | `teaide.mcp.server`, `teaide.tool`, `teaide.outcome` |
| `teaide.widget.update.duration` | histogram | ms | `teaide.widget`, `teaide.cause` (`event`, `listen`), `teaide.outcome` |
| `teaide.widget.view.duration` | histogram | ms | `teaide.widget`, `teaide.outcome` |
| `teaide.widget.trees` | counter | {tree} | `teaide.widget`: full trees sent |
| `teaide.widget.patches` | counter | {patch} | `teaide.widget`: patches sent |
| `teaide.ws.frames` | counter | {frame} | `teaide.direction` (`in`, `out`) |
| `teaide.ws.bytes` | counter | By | `teaide.direction` |
| `process.runtime.ocaml.gc.minor_collections` | counter | {collection} | `EV_MINOR`, or `Gc.quick_stat` |
| `process.runtime.ocaml.gc.major_collections` | counter | {collection} | `EV_MAJOR_GC_CYCLE_DOMAINS`, or `Gc.quick_stat` |
| `process.runtime.ocaml.gc.pause` | histogram | ms | `phase` (`minor`, `major_slice`); only with `runtime_events` |
| `process.runtime.ocaml.gc.major_heap` | gauge | By | `EV_C_MAJOR_HEAP_WORDS` (with `domain`), or `heap_words` |
| `process.runtime.ocaml.gc.minor_allocated` | counter | By | `EV_C_MINOR_ALLOCATED`, or `minor_words` |
| `process.runtime.ocaml.gc.minor_promoted` | counter | By | `EV_C_MINOR_PROMOTED`, or `promoted_words` |

### GC metrics and `runtime_events`

`Telemetry.start` does not call `Runtime_events.start`. In OCaml 5.4, once a process has runtime events on, every `Unix.fork` makes the child create its own ring file, `<child pid>.events` (about 68 MB, sparse), in the parent's current directory or in `OCAML_RUNTIME_EVENTS_DIR`, and nobody removes it after the child `exec`s. If the file cannot be created, the child dies with a fatal error before `exec`. The core and the `git`, `lsp` and `terminal` servers spawn processes all the time; a first version that started runtime events left 80 such files in the project root after two sandbox runs.

So each process reads the GC with `Gc.quick_stat` every tick, and switches to a `runtime_events` cursor (adding GC pause histograms) only when the process already runs with events on. To get pauses, start the core with

```
OCAML_RUNTIME_EVENTS_START=1 OCAML_RUNTIME_EVENTS_DIR=<project>/.teaide/telemetry/runtime teaide <project>
```

The `teaide-mcp` servers inherit both variables. Ring files that forked children leave in `.teaide/telemetry/runtime` are removed once a minute when their process is gone.

Histogram buckets: 1, 2, 5, 10, 25, 50, 100, 250, 500, 1000, 2500, 5000, 10000, 30000 ms (GC pauses from 0.01 ms). Counters and histograms are cumulative from process start. Every series also carries the resource: `service.name` (`teaide`, `teaide-mcp`, `teaide-shell`), `service.instance.id`, `process.pid`, and `teaide.mcp.server` for servers.

## Propagation

- **Core → MCP server.** `Client.call` puts `{"_meta": {"traceparent": …}}` in `tools/call` params, from `Telemetry.Context.current ()`. `Traced.call` in `teaide-mcp` reads it. Remote servers receive it too; MCP allows `_meta`.
- **Shell → core.** `telemetry.js` adds a top-level `"traceparent"` to every command frame (`{"kind", "payload", "traceparent"}`); `Protocol.command_of_json` ignores unknown top-level fields, and `Server` continues the trace from it. The protocol schema does not change.
- **Shell spans → core.** The browser exports OTLP/JSON to `POST /v1/traces?token=<session token>` on the core. The core checks the token (and `Origin` when sent), appends the body to `spans.jsonl` as it came, keeping `service.name = teaide-shell`, and relays the same body to `$OTEL_EXPORTER_OTLP_ENDPOINT/v1/traces` when it is set.

A trace from one shell command, as the `telemetry` integration returns it from a sandbox run (offset and duration in ms):

```
 0.0  11.7  teaide-shell  ws.command tool.call
 1.7   9.7  teaide        └ command tool.call
 1.8   9.5  teaide          └ integration.call git.git_status
 2.2   9.1  teaide-mcp        └ mcp.server git_status
11.5   0.5  teaide-shell  └ ui.render
```

## Export over OTLP

Set the standard variables before starting the core; the `teaide-mcp` servers inherit them:

| Backend | Settings |
| --- | --- |
| OpenTelemetry Collector, Grafana Alloy, Jaeger | `OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318` |
| Grafana Cloud | `OTEL_EXPORTER_OTLP_ENDPOINT=https://otlp-gateway-<zone>.grafana.net/otlp`, `OTEL_EXPORTER_OTLP_HEADERS=Authorization=Basic%20<base64 of instance:token>` |
| Honeycomb | `OTEL_EXPORTER_OTLP_ENDPOINT=https://api.honeycomb.io`, `OTEL_EXPORTER_OTLP_HEADERS=x-honeycomb-team=<key>` |
| Datadog | the Datadog Agent with OTLP ingest on: `OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318` |

`OTEL_EXPORTER_OTLP_HEADERS` is read as the spec says: comma-separated `key=value`, split at the first `=`, values percent-decoded (the client library's own parser rejects values with `=`, such as base64 padding, so the core parses it). Also honoured: `OTEL_EXPORTER_OTLP_{TRACES,METRICS,LOGS}_ENDPOINT`, `OTEL_EXPORTER_OTLP_TIMEOUT`, `OTEL_RESOURCE_ATTRIBUTES`, and `OTEL_EXPORTER_OTLP_PROTOCOL`; keep the default `http/protobuf`, because this SDK's `http/json` writes base64 ids where OTLP/JSON wants hex. The local files are written either way.

## Cloud server

`teaide-cloud` (`cloud/server`) records through the same library and pipeline, minus the files: it has no project, and its operator's backend is the only place its signals go. `Telemetry.Server.start ~name:"teaide-cloud"` in `cloud/server/main.ml` installs the OTLP exporter only when `OTEL_EXPORTER_OTLP_ENDPOINT` is set; otherwise nothing is recorded and the start line says `no telemetry`. The standard variables apply as for the core (`OTEL_EXPORTER_OTLP_HEADERS`, the per-signal endpoints, `OTEL_EXPORTER_OTLP_TIMEOUT`, `OTEL_RESOURCE_ATTRIBUTES`), and `OTEL_SERVICE_NAME` replaces the default `service.name`, `teaide-cloud`.

- **Settings file.** `teaide-cloud --telemetry FILE` (or `TEAIDE_CLOUD_TELEMETRY=FILE`) reads `OTEL_*` variables from a file of `NAME=value` lines (blank lines and `#` comments allowed, a value may be quoted), for the variables the environment leaves unset or empty. A line that is not one of those stops the server with its line number and never its text, since a value can be a key. The hosted machine passes `--telemetry /etc/teaide-cloud/telemetry.env` when its site is rendered with `--telemetry` (below).
- **Every series, every time.** A server exports every metric series every 10 s, not only those that moved (`Registry.Every`), so a backend never marks a quiet server's gauges stale.
- **Exporting never touches serving.** Signals go into a bounded queue that background threads send over libcurl; a slow or dead endpoint drops batches and retries in those threads, never in a request. SIGTERM and SIGINT call `Telemetry.stop`, which waits at most 2 s for the queue, then exit.

### Spans

| Span | Where | Origin | Attributes |
| --- | --- | --- | --- |
| `<METHOD> <route>`, e.g. `POST /sign-in/start`, `GET /sign-in/callback/:provider` | `Observe.route`, every route | `Incoming` from the request's `traceparent`, else `Entry` | `http.request.method` (`_OTHER` for unknown methods), `http.route` (the template, never the path), `http.response.status_code`; error status on 5xx |
| `sign_in.start`, `sign_in.continue`, `sign_in.callback`, `sign_in.poll` | `Service` | `Nested` | `teaide.cloud.provider` (`github`, `google`, `microsoft`, `apple`, `sso`); `teaide.cloud.device.kind` of the device the sign-in goes back to (`computer` for a core, `phone` for the phone app; not on `sign_in.poll`); `teaide.cloud.sign_in.polled` (`waiting`, `signed`); error status with the problem's code (`provider_off`, `sign_in_expired`…) or `sign_in_failed` |
| `sign_in.identify` | `Service`, around the trade at the provider's token endpoint | `Nested` | `teaide.cloud.provider`, `teaide.cloud.device.kind`; error status `unverified` |
| `device.enrol` | `Service` | `Nested` | `teaide.cloud.account`, `teaide.cloud.device`, `teaide.cloud.device.kind` (`phone`, `computer`; absent when an older client sent none); error status with the problem's code |
| `session.challenge`, `session.prove` | `Service` | `Nested` | `teaide.cloud.device`; error status with the problem's code |
| `store.<operation>` | `Store`, each SQLite operation (`open`, `sign_in`, `principal`, `enrol`, `devices`, `revoke`, `challenge`, `prove`) | `Nested` | `teaide.cloud.store.operation`; error status `store_unavailable` only when SQLite failed |
| `relay.open`, `relay.close`, `link.serve` | `Observe.heard`, on `/link` | `Entry` | `teaide.cloud.account`, `teaide.cloud.device`, `teaide.cloud.device.kind` (when recorded), `teaide.cloud.peer` (open); error status with the refusal's code (`peer_offline`, `stream_taken`, `rate_limited`…) |

Frames carry no span: their bytes and refusals are counted.

### Metrics

| Metric | Kind | Unit | Attributes |
| --- | --- | --- | --- |
| `teaide.cloud.request.duration` | histogram | ms | `http.request.method`, `http.route` (absent for a path no route took), `http.response.status_code` |
| `teaide.cloud.store.duration` | histogram | ms | `teaide.cloud.store.operation`, `teaide.outcome` |
| `teaide.cloud.sign_ins` | counter | {sign-in} | `teaide.cloud.provider`, `teaide.cloud.device.kind` (`computer`: back to a core; `phone`: back to the phone app), `teaide.cloud.sign_in.stage` (`started`, `signed`, `failed`) |
| `teaide.cloud.links` | gauge | {link} | open `/link` sockets |
| `teaide.cloud.relay.streams` | gauge | {stream} | open relayed streams |
| `teaide.cloud.relay.bytes` | counter | By | stream data the relay passed on |
| `teaide.cloud.relay.rate_limited` | counter | {message} | `teaide.cloud.message` (`frame`, `open`, `serve`, `close`) |
| `process.runtime.ocaml.gc.*` | as above | | the same GC metrics as every process |

### Logs

`sign_in.started`, `sign_in.signed` (with `teaide.cloud.account`), `sign_in.failed` (warning, with `teaide.cloud.sign_in.failure`: `crossed`, `provider_refused`, `no_code`, `way_off`, `provider_unreachable`, `unverified`, `store_failed`), each with `teaide.cloud.provider` and `teaide.cloud.device.kind`; `link.joined`, `link.parted` (with the device's `teaide.cloud.device.kind` when recorded) (with `teaide.cloud.link.parting`: `left`, `silent`, `send_failed`), `device.revoked`. Each carries the trace and span ids of the request it happened in. The server's own stderr lines (`Dream.log`) stay as they are and are not exported.

### Propagation

A core's requests to the cloud carry `traceparent` when the core records the span they are made under (`Cloud.Line.traceparent`, sent by `Cloud.Http.exchange` and by the `/link` upgrade in `Cloud.Socket.connect`): a sign-in or a Revoke started from the shell joins the core's `command <kind>` span, and the server's spans become its children in the same trace. Background calls (the link, the devices every 20 s) send none, and the server starts its own trace.

### Privacy

The server's telemetry names routes, outcomes, providers, a device's kind (`phone` or `computer`, `Cloud_wire.Kind`'s own words) and the opaque, random ids of accounts (`a_…`) and devices (`d_…`). It never records a session, a poll secret, a sign-in page's id, the code on the page, an OAuth code, state, nonce, PKCE challenge or verifier, a client secret or key, an access or ID token, an email address or domain, a provider's id for a person (GitHub's user id or login, `sub`, `tid`, `oid`), a person's or device's name, a device's keys, stream data, a client's address, a query string or a URL path. Failure reports from providers stay out too: a failed sign-in is counted by a fixed reason.

`test/pbt/cloud/pbt_cloud_telemetry.ml` checks this end to end. It runs the server's telemetry against its own OTLP receiver (settings from a file, as on the host), signs in with a generated person, client secret and names through every fake provider (`test/pbt/cloud/fake_idp.ml`, shared with `fake_providers.ml`), answers one sign-in at another provider's address (the two go back to a core and to the phone app, in a generated order), enrols two computers and a phone, takes device sessions and relays generated frames between them. Each case then looks for every secret value it used (in the forms they travel: sessions, poll secrets and keys as text and as octets) in every exported request body, protobuf as sent: traces, metrics and logs. After the last case it stops the exporter and checks every body against every case's secrets, and that the expected spans, metrics and logs went out at all: every signal to `/otlp/v1/…` under the file's `/otlp` endpoint, each request with the file's `Authorization: Basic …` header (written percent-encoded, with base64 padding), and `teaide.cloud.device.kind` as both `phone` and `computer` in traces, metrics and logs. It also sends a sampled `traceparent` and checks that the caller's trace id reaches a span.

### On the host

Render the site with `--telemetry` (`docs/dev.md`) and place `/etc/teaide-cloud/telemetry.env` by hand, like the sign-in config: never in the repository or in the rendered Puppet. The site makes it `teaide-cloud:teaide-cloud` 0600, stops `puppet apply` while it is missing, and restarts the unit when its mode changes; restart the unit by hand after editing it (`sudo systemctl restart teaide-cloud`). Without `--telemetry` the unit has no settings file and records nothing.

The deploy renders with `--telemetry` when the repository variable `CLOUD_TELEMETRY` is `otlp` (`docs/release.md`, "CI and releases"); a variable rather than an input, so the deploy after each release keeps it. `scripts/deploy-cloud.sh` looks for the file's path in the rendered site and, when it is there, stops before changing anything while the host lacks a non-empty `/etc/teaide-cloud/telemetry.env`, so a deploy never leaves a server pointed at a missing file. To turn it on:

```
scp telemetry.env HOST: && ssh HOST 'sudo install -m 0600 -o teaide-cloud -g teaide-cloud telemetry.env /etc/teaide-cloud/telemetry.env && rm telemetry.env'
gh variable set CLOUD_TELEMETRY --body otlp
gh workflow run cloud.yml
```

`gh variable delete CLOUD_TELEMETRY` and another deploy turn it off.

A free hosted backend that takes all three signals over OTLP/HTTP is Grafana Cloud's free tier (traces in Tempo, metrics in Mimir, logs in Loki). In its stack's *OpenTelemetry* (OTLP) connection page, make a token and copy the endpoint and the instance id:

```
# /etc/teaide-cloud/telemetry.env
OTEL_EXPORTER_OTLP_ENDPOINT=https://otlp-gateway-prod-<zone>.grafana.net/otlp
OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf
OTEL_EXPORTER_OTLP_HEADERS=Authorization=Basic%20<base64 of instance-id:token>
OTEL_RESOURCE_ATTRIBUTES=deployment.environment=production
```

One `NAME=value` per line, split at the first `=`; blank lines and `#` comments are skipped, and a value may be wrapped in `"…"` or `'…'` (the quotes are dropped, nothing inside is unescaped). The endpoint is the base: the exporter appends `/v1/traces`, `/v1/metrics` and `/v1/logs` (a trailing `/` is dropped first). `OTEL_EXPORTER_OTLP_HEADERS` splits at `,` and then at each pair's first `=`, so the base64's `=` padding stays, and `%20` becomes the space; `OTEL_EXPORTER_OTLP_HEADERS="Authorization=Basic <base64>"` reads the same. Make the base64 with `printf '%s' '<instance-id>:<token>' | base64` (no newline inside). `http/protobuf` is the default and the only protocol to use (above).

Honeycomb's free plan takes traces and logs the same way (`OTEL_EXPORTER_OTLP_ENDPOINT=https://api.honeycomb.io`, `OTEL_EXPORTER_OTLP_HEADERS=x-honeycomb-team=<ingest key>`); its metrics also need `OTEL_EXPORTER_OTLP_METRICS_HEADERS=x-honeycomb-team=<ingest key>,x-honeycomb-dataset=teaide-cloud-metrics`. Both are hosted services reached over OTLP; nothing of theirs is linked into the server. The server adds no library: it uses the core's (`trace`, `opentelemetry`, `opentelemetry-client`, `opentelemetry-client-ocurl`, `ambient-context-lwt`, all MIT, table above), and `mtime` (ISC), which the core already uses.

To see it locally, run an OpenTelemetry Collector (Apache-2.0) with the `debug` exporter and point the server at it:

```
docker run --rm -p 4318:4318 -v $PWD/collector.yaml:/etc/otelcol/config.yaml otel/opentelemetry-collector:latest
OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:4318 ./_build/default/cloud/server/main.exe --local-sign-in
```

with `collector.yaml` receiving `otlp` over `http` on `0.0.0.0:4318` and sending traces, metrics and logs to `debug` with `verbosity: detailed`.

## The `telemetry` integration

`teaide-mcp telemetry`, run in the project root, reads the files incrementally (by inode and offset, so rotation keeps what was read) and answers widgets through the common API. All tools only read.

| Tool | Arguments | Answer |
| --- | --- | --- |
| `traces_search` | `name?` (part of any span name), `minMs?`, `status?` (`ok`, `error`), `limit?` (20) | `{"traces": [{traceId, root, service, start, durationMs, spans, status}]}`, newest first |
| `trace_get` | `traceId` | `{"spans": [{spanId, parent, name, service, start, offsetMs, durationMs, status, message, attributes}]}` in start order; an unknown id fails with `unknown_trace` |
| `metrics_query` | `name`, `window?` (s, 3600), `by?` (attribute to group by), `where?` (`key=value`) | `{"name", "unit", "points": [{time, value, group}]}`: counters as the increase per export, histograms as the mean in ms, gauges as the value. `by` and `where` see resource attributes too |
| `logs_search` | `level?` (lowest: `debug`, `info`, `warning`, `error`), `text?`, `limit?` (50) | `{"logs": [{time, level, text, service, traceId, attributes}]}`, newest first |
| `slowest` | `limit?` (10) | `{"spans": [{traceId, spanId, name, service, start, durationMs, status}]}`, longest first |
| `errors` | `limit?` (20) | `{"errors": [{time, source, name, message, service, traceId}]}`: failed spans and error logs, newest first |

Times are ISO 8601 in UTC. In widgets the generated module is `Telemetry`: `Telemetry.tracesSearchFeed`, `Telemetry.traceGetFeed`, `Telemetry.metricsQueryFeed`, `Telemetry.logsSearchFeed`, `Telemetry.slowestFeed`, `Telemetry.errorsFeed`, and the matching one-shot calls.

Catalog entry for `integrations/catalog.json`:

```json
{
  "name": "telemetry",
  "title": "Telemetry",
  "category": "Monitoring",
  "use": "demo",
  "demo": { "command": "teaide-mcp", "args": ["telemetry"] },
  "live": { "transport": "stdio", "command": "teaide-mcp", "args": ["telemetry"], "env": {} },
  "needs": [],
  "docs": "docs/observability.md",
  "license": "built in",
  "verified": true,
  "notes": "Built in: traces, logs and metrics of this project's TeaIDE processes, from .teaide/telemetry."
}
```

Demo widgets: `demo/widgets/60-Traces.elm` (recent traces, a waterfall of the picked one, slowest spans, recent errors) and `61-Health.elm` (integration latency, widget update and view time, GC pauses and heap, patches against full trees, socket frames, recent errors). Both build and run against the real generated `Telemetry` module once the catalog has the entry.

## Browser: `elements/js/telemetry.js`

Imported first by `shell/kit/kit.js`, before the elements are defined. It sets up `WebTracerProvider` with a `BatchSpanProcessor` (2 s) and the OTLP/HTTP exporter pointed at `/v1/traces?token=…`, and the W3C propagator. It wraps `WebSocket.prototype.send` for command spans and `traceparent`, times the setters of `x-*` elements through a subclass (`define.js` makes its properties non-configurable), and observes long tasks. Any failure there leaves the shell running without telemetry.

## Wiring patch

`docs/observability-wiring.patch` applies with `git apply` to this branch (main as of cad399a plus this branch) and touches:

- `core/bin/main.ml`, `test/sandbox/sandbox.ml`: `Telemetry.start ~service:Core`.
- `core/listener/listener.ml`: POST bodies in `Request`, `POST /v1/traces`, `command <kind>` spans from the frame's `traceparent`, socket frame and byte counters.
- `core/widgets/host.ml`: `widget.build`, `widget.update`, `widget.listen`, `widget.view`, tree and patch counters, a `widget.failed` log.
- `core/integration/hub.ml`, `client.ml`: `integration.call` spans and latency, `_meta.traceparent`.
- `core/maker/maker.ml`, `model.ml`: `maker.attempt`, `model.answer` (now `core/model`, `model.turn`).
- `integrations/rpc.ml`: `Traced.start` and `Traced.call` around `tool.run`; `integrations/lsp_session.ml`: `lsp.request`.
- `dune` files of `bin`, `server`, `widgets`, `integration`, `maker`, `test/sandbox`: the `telemetry` library.
- `shell/package.json`, `shell/package-lock.json`: the six `@opentelemetry` packages; `shell/kit/kit.js`: the import. Run `npm install && npm run kit` after applying.

## Requests

- **Protocol:** expose `widget_failure_to_json` (or a code per case) from the generated `Protocol`; the patch carries its own `failure_code` in `host.ml` until then.
- **teagent:** bump the pin to 1fb8482 (R-T8) to get interpreter step counts and handler spans under the widget spans.
- **OCaml runtime:** a way to stop runtime events, or to keep forked children from inheriting them, would let every process record GC pauses by default.
