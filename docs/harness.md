# The harness: runtimes used natively, TeaIDE around them

Decision, 2026-12-13. The maintainer: "Take what is ready, build what is not; TeaIDE provides code organisation and the rest as the harness."

The explainer is [`docs/design/harness.html`](design/harness.html): the two machines, the boxes, one tool call drawn end to end, and where a fork happens.

## 0. In one page

- **Runtimes are used natively.** Claude Code, Codex and any agent that speaks the Agent Client Protocol (ACP) run their own loop. That loop covers sessions, resume, fork, compaction, subagents and steering. TeaIDE stops re-sending a transcript every turn and stops throwing the session away after it.
- **TeaIDE, with teagent as its kernel, is the harness around each runtime.** The harness covers:
  - the tools;
  - code organisation: lanes as git worktrees, checkpoints, merges, a plan with leases;
  - rooms: people, roles, one-chat scope, the queue with authors;
  - head on one machine, hands on another;
  - consent and the journal;
  - spend per person.
- **One rule for hands.** A runtime's own file and shell tools are off. TeaIDE's MCP server is its only way to touch a project. Each call reaches the project owner's teagent handler, on the owner's machine. Consent, the journal, the lane, one-chat scope and the budget therefore apply once, in one place, to every model. When the runtime runs on another person's machine, the MCP stream is relayed over the room's encrypted channel. Remote hands are local hands with a longer wire.
- **Models with no runtime keep teagent's loop.** These are the Anthropic API, an OpenAI-compatible endpoint (Qwen) and replay. teagent is their runtime: programs, `Session.solve`/`within`, fork (R-T13) and resume (R-T14). They get the same tools and the same harness (`docs/decisions.md`, 2026-12-11, every model first-class).

## 1. How TeaIDE drives agents today

| What | Today | Where |
| --- | --- | --- |
| Which runtimes | `claude -p` as a bare model, Codex's app server for chats, `codex exec --json` for other Codex turns. Also the Anthropic API, OpenAI-compatible endpoints, any command, and replay | `core/model/model.ml:32-53` (providers), `:86-97` (setup) |
| Claude: how a turn starts | One `claude -p` process per turn, with `--safe-mode --setting-sources "" --strict-mcp-config --disable-slash-commands --tools "" --no-session-persistence`, a system prompt file and `stream-json` out. Claude gets **no tools** and keeps **no session** | `core/claude/claude.ml:47-63`, `core/streaming/claude_code.ml:1`, `core/model/model.ml:789-814` |
| Claude: history | `Claude.transcript` flattens the whole conversation into one prompt every turn ("## The harness" / "## You") | `core/claude/claude.ml:36-45` |
| Claude: tools | Through teagent. The model writes Elm programs, and `Session.within job world` runs them under a job (`Hosted` transport). The text of `invoke` blocks is cut out of the reply | `core/agents/agents.ml:3673-3684`, `core/model/model.ml:800-812` |
| Codex: how a turn starts | One `codex app-server` process per turn (stdio JSON-RPC): `initialize`, then `thread/start` with `approvalPolicy: "never"`, `sandbox: "read-only"`, `ephemeral: true`, web search off, then `turn/start` or `review/start`. The process is killed when the turn ends | `core/model/codex_server.ml:11`, `:126-165`, `:184-196` |
| Codex: history | The same flattened transcript, sent as the first `turn/start` text of a fresh ephemeral thread | `core/model/model.ml:776` |
| Codex: tools | MCP. `Integration.Mcp_host` opens a server on a 0600 socket for the turn. Codex starts `teaide-mcp chat <socket>` from `mcp_servers.teaide`. Each `tools/call` is read by `Surface.called` and performed by the turn's own teagent handler, so the gates apply as for a program | `core/model/codex_server.ml:141-155`, `core/agents/agents.ml:3725-3749`, `core/integration/mcp_host.mli:1-3`, `core/integration/surface.mli:26` |
| Codex: steering | `turn/steer` with `expectedTurnId`, exposed as the chat's control | `core/model/codex_server.ml:171-181`, `core/agents/agents.ml:3416-3440` |
| Where history lives | TeaIDE's chat journal: `.teaide/chat/journal.jsonl`, plus `.teaide/threads/<chat>.jsonl` for shared chats, which git carries. A goal's agents keep teagent journals in `.teaide/log/goals/<goal>.jsonl`. Neither runtime keeps anything: Claude runs with `--no-session-persistence`, Codex with `ephemeral` | `core/chat/store.mli:1-4`, `core/servers/servers.mli:8-16` |
| Fork of a chat | `Chat.Fork.events` copies every turn up to the chosen one into a new conversation with a `Forked` event. The model only sees the copy as a transcript on its next turn | `core/chat/fork.mli:1-10` |
| Attempts and resume of agents | A goal's agent resumes by replaying its teagent journal (`world.recorded`, R-T14). `Session.forked` (R-T13) exists in teagent but nothing in TeaIDE calls it yet, so two attempts side by side are not built | `core/agents/agents.ml:1592-1631`, `:2041-2043`, `vendor/teagent/lib/session/session.mli:29-47`, `docs/collaboration.md:52` |
| Subagents | Only in teagent programs (`spawn`, `Session.agent = Spawned`). A goal's planner splits work into parts, one agent and worktree each | `vendor/teagent/lib/session/session.mli:1-4`, `core/plan/plan.mli:20-26` |
| Metering | `Servers.Meter` holds each turn against the job's token quota and charges what it used. For Codex, `thread/tokenUsage/updated` feeds it | `core/servers/servers.mli:57-88`, `core/model/codex_server.ml:71-75`, `core/agents/agents.ml:3443-3450` |
| teagent as an MCP server | `teagent --mcp` serves `bash, read, write, edit, grep, run, fill, search, save` over stdio. Consent goes as MCP `elicitation/create` to the client, programs run unmetered, and changes are applied to disk directly | `vendor/teagent/bin/teagent.ml:76-78`, `vendor/teagent/lib/mcp/mcp.ml:29-57`, `:343-346` |
| Replay | `Model.Replay` answers turns from a script. `TEAIDE_REPLAY_GOALS` answers from goal journals. A fake Codex app server in `test/e2e/fake-models.mjs` calls TeaIDE's MCP server | `core/model/model.ml:40-52`, `docs/kernel.md` §7 K2 |

In short: Codex is half native (its loop and tools, but a fresh thread every turn). Claude is not native at all: TeaIDE uses it as a text model and drives its own loop with teagent.

## 2. What is ready, from the primary docs

Read on 2026-12-13.

**Claude Code and the Claude Agent SDK**
- Sources: [sessions](https://code.claude.com/docs/en/agent-sdk/sessions), [hooks](https://code.claude.com/docs/en/agent-sdk/hooks), [MCP](https://code.claude.com/docs/en/agent-sdk/mcp), [permissions](https://code.claude.com/docs/en/agent-sdk/permissions), [subagents](https://code.claude.com/docs/en/agent-sdk/subagents), [cost](https://code.claude.com/docs/en/agent-sdk/cost-tracking), [CLI](https://code.claude.com/docs/en/cli-reference), [commands](https://code.claude.com/docs/en/commands).
- **Sessions.**
  - Each session is a JSONL file under `~/.claude/projects/<cwd with non-alphanumerics as ->/`. `CLAUDE_CONFIG_DIR` moves the base.
  - CLI flags: `--session-id <uuid>`, `--resume <id | name | path.jsonl>`, `--continue`, and `--fork-session`, which gives a new id with the copied history. The SDK's equivalents are `resume` and `forkSession` / `fork_session`.
  - `session_id` is on the init `system` message and on the result.
  - Resuming at a given message is not on the sessions page. The TS SDK's type definitions carry `resumeSessionAt`, which is to be probed before we rely on it.
  - Interactive only: `/branch` branches and switches, and `/fork` copies into a background session.
- **Streaming input.** `--input-format stream-json` takes user messages on stdin while a session runs. The SDK has `interrupt()`.
- **MCP.**
  - Servers come from `--mcp-config`, or from `mcpServers` in the SDK. Transports are stdio, `http` and `sse`.
  - Tools are named `mcp__<server>__<tool>`.
  - `--strict-mcp-config` drops the person's own servers.
  - `--allowedTools mcp__teaide__*` auto-approves our tools.
- **Hooks.**
  - Events: `PreToolUse`, `PostToolUse`, `UserPromptSubmit`, `Stop`, `SubagentStart`, `SubagentStop`, `PreCompact`, `PostCompact`, `SessionStart`, `SessionEnd`, `PermissionRequest` and more.
  - A `PreToolUse` hook may answer `permissionDecision: allow | deny | ask | defer` and may give an `updatedInput`.
  - Claude Code also has `--permission-prompt-tool mcp__<server>__<tool>`, so permission prompts can go to an MCP tool.
- **Subagents.** Defined in `agents` (`AgentDefinition`: `prompt`, `tools`, `mcpServers`, `model`, …) and called as the `Agent` tool (older: `Task`). Their messages carry `parent_tool_use_id`.
- **Cost.**
  - Per message: `usage` (input, output, cache creation, cache read).
  - The result carries `total_cost_usd`, which counts subagents, and `modelUsage`. Both are the client's estimate, not billing.
- **Licences.**
  - Claude Code is under Anthropic's Commercial or Consumer Terms. We do not ship it; the person installs it and signs in themselves.
  - The Python SDK is MIT.
  - The TypeScript SDK's licence reads "All rights reserved, Commercial Terms". We do not need it, because we drive the CLI that the SDKs drive.

**Codex app server**
- Sources: [app server](https://developers.openai.com/codex/app-server), [config](https://developers.openai.com/codex/config-reference), [non-interactive](https://developers.openai.com/codex/noninteractive).
- **Transport.**
  - JSON-RPC as JSONL over stdio is the default.
  - `--listen ws://IP:PORT` exists but is marked "experimental and unsupported". `unix://` also exists.
  - The handshake is `initialize`, then `initialized`.
- **Threads.**
  - `thread/start`, `thread/resume {threadId}`, `thread/fork {threadId, lastTurnId, ephemeral}`. This forks at a turn natively.
  - Also `thread/list`, `thread/read`, `thread/archive`, `thread/revert {beforeTurnId}`.
  - Threads are stored as JSONL rollouts on disk.
- **Turns.** `turn/start`, `turn/steer {expectedTurnId}`, `turn/interrupt`.
- **Notifications.** `item/*`, `turn/plan/updated`, `turn/diff/updated`, `thread/tokenUsage/updated`, `account/rateLimits/updated`.
- **Approvals.**
  - Server requests: `item/commandExecution/requestApproval` and `item/fileChange/requestApproval`.
  - Answers: `accept | acceptForSession | decline | cancel`.
  - Policy: `approvalPolicy` (`on-request | never | granular`). Sandbox: `read-only | workspace-write | danger-full-access`.
- **Tools.**
  - MCP servers come from `mcp_servers.<name>` (`command`, `args`, `tool_timeout_sec`, `enabled_tools`, …).
  - Experimental: `dynamicTools` with `item/tool/call`, and `thread/environment/attach`, which attaches an executor so commands run elsewhere.
  - Shell and file edits otherwise run on the app server's own machine.
- **Subagents and review.** `collabToolCall` items, thread sources `subAgent*`, and `review/start`.
- **Licence and use.** Codex is Apache-2.0. The page says app-server authentication "has never been permitted for commercial or hosted services". A person's Codex therefore runs on that person's own device and login, never on a TeaIDE server.

**Agent Client Protocol**
- Sources: [spec](https://agentclientprotocol.com), [session setup](https://agentclientprotocol.com/protocol/v1/session-setup.md), [tool calls](https://agentclientprotocol.com/protocol/v1/tool-calls.md), [file system](https://agentclientprotocol.com/protocol/v1/file-system.md), [terminals](https://agentclientprotocol.com/protocol/v1/terminals.md), [fork RFD](https://agentclientprotocol.com/rfds/session-fork.md), [usage](https://agentclientprotocol.com/rfds/session-usage.md).
- **Sessions.**
  - `initialize` carries capabilities.
  - `session/new {cwd, mcpServers}` and `session/load` (with `loadSession`; it replays the history as `session/update`).
  - `session/resume` (with `sessionCapabilities.resume`; it does not replay), `session/list`, `session/close`.
  - `session/fork {sessionId, cursorId?}` is an RFD, behind `unstable_session_fork` and `unstable_session_cursors`.
- **Turns.** `session/prompt`, `session/cancel`, `session/update` (`tool_call`, `tool_call_update`, plan, `usage_update {used, size, cost}`, stable since 2026-06).
- **Permissions.** `session/request_permission` with `allow_once | allow_always | reject_once | reject_always`. "Agents own remembered decisions."
- **Client-side hands.**
  - `fs/read_text_file`, `fs/write_text_file`, and `terminal/create | output | wait_for_exit | kill | release`.
  - The *agent* asks the *client* to read, write and run.
  - MCP servers the client passes in `session/new` (stdio or `http`).
- **Licence.** Apache-2.0.
- **Adapters.**
  - [`claude-agent-acp`](https://github.com/agentclientprotocol/claude-agent-acp), Apache-2.0: load, resume, list, close, fork, terminals, permissions. It declares `fs/*` client calls; whether it routes Claude's own Read and Edit through them is to be probed.
  - [`codex-acp`](https://github.com/agentclientprotocol/codex-acp), Apache-2.0, moved from zed-industries and archived there on 2026-07-22. It advertises `sessionCapabilities.fork`. Its README lists no load or resume.

**MCP**
- Source: [spec](https://modelcontextprotocol.io/specification), revision 2026-07-28.
- Transports are stdio and Streamable HTTP. Methods `tools/list` and `tools/call`; `elicitation/create` exists.
- The spec is MIT.
- Every runtime above takes MCP servers, so MCP is the one way TeaIDE's tools reach every model.

**Licences, together.** Everything we would depend on is MIT or Apache-2.0. Claude Code is the person's own install. Nothing is GPL, AGPL or LGPL (memory: no copyleft deps).

## 3. The map

**native** means the runtime's documented API. **ACP** means the protocol, for any other agent. **ours** means the harness. **teagent** means a request.

| Capability | Native (Claude Code) | Native (Codex app server) | ACP agent | Ours (harness) | teagent |
| --- | --- | --- | --- | --- | --- |
| Start or resume a session | `--session-id <uuid>` on the first turn, `--resume <id>` after, `stream-json` both ways, one long process per live chat | `thread/start` (not `ephemeral`), then `thread/resume`; one app server per machine, many threads | `session/new`, `session/resume` or `session/load` | Bind chat → `(runtime, session id, machine)` as an event in the chat journal; the journal stays the people's record, the runtime's session is the model's memory | none (hosted models keep R-T14) |
| Fork a chat | `--resume <id> --fork-session` (at the tip); at a message: probe `resumeSessionAt` | `thread/fork {threadId, lastTurnId}` | `session/fork` (unstable RFD; both adapters advertise it) | `Chat.Fork.events` keeps the record; the lane forks at that turn's checkpoint; a fork to another vendor or person is a handover (summary, history, head checkpoint, open files) | none (hosted: R-T13 `Session.forked`) |
| Two attempts and compare | two forks from the turn before the task, or two fresh sessions blind to each other | two `thread/fork`s | two `session/fork`s or `session/new`s | two lanes from one checkpoint; Compare: tests, lines, cost, time | none |
| Subagents | `agents` / the `Agent` tool; `parent_tool_use_id` labels their calls | `collabToolCall`, `subAgent*` threads | agent-specific | Subagents inherit the MCP server, so they get the same tools and gates; the journal names the parent call; spend counts them (`total_cost_usd` includes them) | none |
| A second person's agent in a room | runs on her machine with her login | same | same | Room membership, role (driver, reviewer), the agent's mark; its MCP server is the room's, relayed to the owner | none |
| Model on the payer's machine, tools on the owner's | built-in tools off (`--tools ""`), `--strict-mcp-config`, `--mcp-config` → `teaide-mcp room …` | `sandbox: read-only`, cwd an empty scratch folder, `mcp_servers.teaide` → `teaide-mcp room …`; `thread/environment/attach` later, when it is stable | MCP in `session/new`; `fs/*` and `terminal/*` answered by the same relay when an adapter uses them | The relay: the MCP stream over the room's end-to-end encrypted channel (`docs/cloud.md`), served on the owner's core by the lane's handler | R-T192 (MCP served by the host); R-T189 for grants mid-turn |
| Tools to any model | MCP | MCP | MCP (session `mcpServers`) | One surface: `Integration.Surface` (built) plus teagent's file and shell calls on the lane's OS; hosted models call the same surface in programs | R-T192 |
| Lanes and worktrees | runtime sees only MCP paths | same | same | `core/worktree` per lane; a checkpoint is a commit with `TeaIDE-Room`, `TeaIDE-Turn`, `TeaIDE-Claim` trailers after each turn that wrote; continuous merge when tests pass; other lanes rebase | none (`Os.moved` exists) |
| Plan and leases | TodoWrite is shown, not trusted | `turn/plan/updated` shown | plan updates shown | The room's plan (`core/plan` grows tasks with owners); a lease is a claim on files or definitions with a version, compare-and-swap in the room store; the second claimant asks in the thread or waits | none |
| Agent-to-agent ("answering Claude") | delivered as a user message on stdin (`stream-json`) | `turn/steer` mid-turn, else the next `turn/start` | next `session/prompt` | `room.say {to}` as an MCP tool; the message joins the receiver's queue under the sender's name; a hop budget per task stops loops | none |
| Message queue with authors | stdin user messages | `turn/steer` / next turn | next prompt (no steer in ACP) | The queue with authors, Move up, Remove (built 2026-12-13, `core/chats`); delivery picks the runtime's verb | none |
| Consent and approvals | Our tools are auto-allowed (`--allowedTools mcp__teaide__*`); `--permission-prompt-tool mcp__teaide__approve` as a backstop | native requests `decline`d, since nothing native may write; same-machine fast path later maps them to our card | `session/request_permission` → our card | The consent card on the owner's side, from teagent's `Device.question`; addressed to the owner for his machine, to the payer for her money | R-T192 (host answers, not `elicitation/create` to the runtime) |
| Spend per person | `usage`, `total_cost_usd`, `modelUsage` | `thread/tokenUsage/updated`, `account/rateLimits/updated` | `usage_update {used, size, cost}` | A ledger per payer per room: tokens, and dollars where the provider gives them; plans show tokens only; tool steps charge the owner's job (`Job.charge`) | none |
| Out-of-credit handoff | the result's error | rate limits notification (the 80% relay) | `usage_update` | Detect, say it once on every screen, offer the two ways on; same vendor: native resume from a carried session file (Claude's `--resume` takes a `.jsonl` path); other vendor: the handover; both agree (payer for her account, owner for what her model sees) | none |
| One-chat scope | — | — | — | `Team.Sight`, `Team.Asks` (built); the guest's agent's MCP server is narrowed to the chat's lane and files | R-T189 to widen mid-turn |
| Replay for tests | — | — | — | Each adapter records its wire (both directions, JSONL) to a tape; fake runtimes play it (`test/e2e/fake-models.mjs` already fakes Codex); the tool side replays from teagent's journal; tests set `CLAUDE_CONFIG_DIR` and `CODEX_HOME` to scratch folders | none |

## 4. Head on Asya's machine, hands on Greg's

The scene from board L: Greg owns sqlgg. Asya joins the chat from her phone or laptop, brings her Codex, and pays for it.

1. **Asya's TeaIDE starts her runtime on her machine.** Example: `codex app-server` with `thread/start { cwd: <empty scratch>, sandbox: "read-only", approvalPolicy: "on-request", config.mcp_servers.teaide = teaide-mcp room <room> <lane> }`. Her login, her model, her rate limits. Her TeaIDE meters the turn and reports the usage to the room under her name.
2. **Codex calls a tool.** For example `teaide__edit {path: "lib/syntax.ml", …}`. `teaide-mcp room` carries the JSON-RPC line into her core.
3. **Her core forwards the call**, unread, over the room's channel to Greg's core. The channel is the cloud relay's sealed stream, or a direct link (`docs/cloud.md`). Asya's core never resolves a path: the call is data for Greg's core.
4. **Greg's core performs it.** The MCP server for that agent runs under a child job of the room (`agent codex (Asya), lane fix-cte/asya-codex`). The job's OS is the lane's worktree, narrowed to the chat's scope. `Surface.called` reads the call, and the lane's teagent handler performs it. On the way:
   - the job checks the lease;
   - consent: a question goes to Greg's card, never to Asya's runtime;
   - the journal writes the event;
   - the edit lands in the lane's overlay.
   
   At the end of the turn the overlay becomes a checkpoint commit.
5. **The result goes back** the same way, as the `tools/call` result. Codex never learns where the disk is.

A **fork** happens in the runtime, where the session lives: `thread/fork` on Asya's machine for her Codex, `--fork-session` on Greg's for his Claude. The harness forks the code to match: a new lane at the checkpoint of the forked turn. It also writes the `Forked` event in the chat journal.

Why MCP and not the runtime's own tools, or ACP's `fs/*` and `terminal/*`:
- MCP is the one channel every runtime has.
- Codex's own shell always runs on the app server's machine.
- ACP's client-side hands depend on whether each adapter routes its built-in tools through them.

Where an adapter does use `fs/*` or `terminal/*`, TeaIDE as the ACP client answers them through the same relay and the same handler.

## 5. What we built that native now covers

| Ours today | Native replacement | Keep |
| --- | --- | --- |
| `claude -p --tools "" --no-session-persistence` and `Claude.transcript` every turn (`core/claude/claude.ml:36-63`, `core/model/model.ml:789-814`) | Claude Code sessions: `--session-id`, `--resume`, `--fork-session`, `stream-json` input, our MCP server; Claude moves from `Hosted` to `Native` | `Claude.run`'s environment filter; the live process keeps the person's CLAUDE.md and skills (§10) |
| Codex `ephemeral` thread per turn, a process per turn, the transcript as the first prompt (`core/model/codex_server.ml:11,136,163`, `core/model/model.ml:776`) | A long-lived app server; `thread/resume`; `thread/fork {lastTurnId}` | `turn/steer`, `review/start`, `Acted.of_codex` |
| `codex exec --json` for planner and other turns (`core/model/model.ml:87-94`) | The same app-server thread | — |
| Planned forks and attempts through teagent `Session.forked` (R-T13) and resume through journal replay (R-T14) for agents on Claude or Codex | Native fork and resume | R-T13 and R-T14 for hosted models; journal replay for the tool side |
| Steering through the wheel's `steer` channel (R-T12) for every model | `turn/steer`, stdin messages | the channel for hosted models; the wheel's policy (who may interject) for all |
| Estimated tokens for native turns in `Servers.Meter` | The runtime's reported usage and cost | the job's quota as the budget |
| Subagents only as teagent `spawn` | The runtime's subagents | `spawn` for hosted models |
| Two MCP listings in waiting: TeaIDE's `Mcp_host` (integrations) and `teagent --mcp` (files, shell, programs) | — (ours, merged) | One server per agent: the surface and teagent's tools, through R-T192 |

**Order.** Steps 1 and 2 are built (§8).
1. **A runtime adapter in core**, one signature for Claude Code, the Codex app server, ACP and hosted. Codex goes first, because it is the smallest step. Drop `ephemeral` and store the thread id in the chat journal, then resume and fork natively. Then one app server per machine.
2. **Claude Code native.** A persistent `stream-json` process per live chat, the session id in the journal, `--resume`, `--fork-session`, and our MCP server with the built-in tools off. The queue's messages go to stdin. Probe `resumeSessionAt` for a fork at a message.
3. **One tool surface.** teagent's file and shell calls join the MCP listing under the lane's job (R-T192). Meanwhile, `Mcp_host` lists them and performs them through the turn's handler.
4. **Lanes, checkpoints and leases** in the room: a worktree per agent, a commit per turn that wrote, the plan's claims.
5. **The relay: head and hands apart.** `teaide-mcp room` and the room channel carry MCP. The owner's core serves each remote agent under a child job.
6. **ACP client** for every other agent (Gemini CLI, Qwen Code, Goose…), and as a second path to Claude and Codex through the adapters.
7. **Spend ledger per person, and handoff**, from the runtimes' usage and rate-limit notifications.
8. **Replay tapes per adapter.** Extend `test/e2e/fake-models.mjs` to Claude `stream-json` and ACP.

## 6. teagent requests

- **R-T192** (new): teagent's MCP server, served by the host. See the private request log.
- **R-T189** (prepared before): grants to a running session. The harness needs it for a room that widens what an agent may use mid-turn.
- R-T13 and R-T14 stay, for hosted models only.

## 7. Probes

Run on 2026-12-13 against the installed CLIs, Claude Code 2.1.346 and codex-cli 0.177.4, each pointed at a fake local endpoint (no model, no network). The recorded wires are the tapes in `test/pbt/runtimes/tapes/`.

**Claude Code: answered offline.**
- Every flag the live process uses is in `--help`: `--session-id`, `--resume`, `--fork-session`, `--input-format stream-json`, `--replay-user-messages`, `--mcp-config` (a JSON string works), `--strict-mcp-config`, `--allowedTools`, `--tools ""`, `--setting-sources ""`, `--disable-slash-commands`, `--include-partial-messages`.
- Hidden but present in the binary: `--system-prompt-file`, and `--resume-session-at <message id>`, which needs `--resume`. That is the CLI's `resumeSessionAt`.
- **Fork at a message works.** `--resume P --fork-session --session-id N --resume-session-at M` gives the new session N with the history up to assistant message M, and leaves P untouched. `--session-id` together with `--resume` needs `--fork-session`. So TeaIDE names the fork's id itself, and it is never the parent's.
- The mark of a turn is the `uuid` of its last assistant message. It matches the session file `$CLAUDE_CONFIG_DIR/projects/<cwd>/<session>.jsonl`.
- **`--safe-mode` drops `--mcp-config` servers** (init lists `mcp_servers: []`). The live process therefore runs without it. Since 2026-12-14 it loads the person's CLAUDE.md and skills and keeps their hooks and MCP servers out (§10).
- `--allowedTools mcp__teaide` allows every TeaIDE tool with no prompt. The tool is `mcp__teaide__<integration>__<tool>`.
- **The oldest Claude Code tried is 2.1.59** (2026-12-24, offline, a fake endpoint). `--permission-prompts` came with 2.1.259 and an older one exits on it, so TeaIDE does not pass it: without it, `-p` still denies what would ask. 2.1.59 does not know `disableSkillShellExecution`, and denies a skill's shell lines because Bash is not among `--tools`. A new flag must be one the oldest version knows (`pbt_runtimes`).
- A process that ends before it answers is told in the chat with its version, exit code and last lines of stderr (`Runtimes.Problem`, `runtime_closed`); the core's log also names the program's path.
- A message written to stdin while a turn runs is echoed (`isReplay`) when Claude takes it, and runs as its own turn with its own `result`. TeaIDE counts both within one TeaIDE turn.
- `result.usage` covers its own turn. `total_cost_usd` is cumulative for the process, and carries across `--resume`. `model_usage_since_last_result.*.costUSD` is the turn's own, and TeaIDE reads that.

**Codex: answered offline.**
- `codex app-server generate-json-schema` gives the protocol. `thread/fork` takes `lastTurnId` and requires `ephemeral`.
- Verified on one server: `thread/start` with no `ephemeral` flag, then two turns on the loaded thread. Verified across servers: a restart, `thread/resume` with the history kept, `turn/steer` on the running turn, and `thread/fork` through turn 1 (a new id with `forkedFromId`, history cut after that turn).
- Rollouts are kept at `$CODEX_HOME/sessions/YYYY/MM/DD/rollout-<time>-<thread>.jsonl`.
- `thread/tokenUsage/updated` carries `total`, which is cumulative per thread across resume and fork, and `last`. A resume replays the previous turn's usage. So a turn's usage is the sum of `last` over its own notifications.
- **TeaIDE's tools run without Codex's own approval.** Under `approvalPolicy: "never"`, 0.177.4 refuses an MCP call with "MCP tool call requires approval, but approval policy is never". `mcp_servers.teaide.default_tools_approval_mode = "approve"` lets it through (the values are `auto`, `prompt`, `writes`, `approve`). TeaIDE asks for consent inside the tool. Tape: `test/pbt/runtimes/tapes/codex-tools.jsonl`.
- **Codex's own tools are off** where config allows: `features.shell_tool = false` drops `exec_command` and `write_stdin`, `view_image = false` drops `view_image`. Also off: `image_generation`, `apps`, `plugins`, `browser_use`, `computer_use`, `in_app_browser`, `tool_suggest`, `sleep_tool`, `goals`, `hooks`, and web search. Spawned subagents get the same tools.
- **What is left**: code mode's `exec`, a V8 isolate with no file system or network, which reaches TeaIDE's tools; `apply_patch`, which the `read-only` sandbox refuses ("writing is blocked by read-only sandbox"); the MCP resource readers; `clock`; and the model catalog's subagent tools (`spawn_agent` and the rest). The catalog sets `apply_patch_tool_type` and `multi_agent_version`, and no config switch removes them.

**Needs a live run (the maintainer's yes).**
- One real turn on each runtime through TeaIDE: a new chat, a second turn in the same process, a restart (resume), "Fork this chat", and a queued message. Check usage and cost against the vendor's dashboard.
- Claude: `--resume <path.jsonl>` on another machine with another login (handoff).
- Claude: does a real model ever reply with no assistant `uuid`? A turn with no mark leaves the chat's binding unchanged.
- Codex: `thread/resume` from a rollout carried from another machine. When does `thread/environment/attach` become stable?
- `claude-agent-acp`: does it route Claude's Read, Write, Edit and Bash through ACP `fs/*` and `terminal/*` when the client offers them?
- The latency of one relayed tool call, measured. The budget is that a relayed `read` adds under 150 ms at the median on the relay. A same-machine fast path, where the runtime's native read tools run in the lane, waits for that measurement (memory: optimization last).

## 8. Steps 1 and 2 as built

- **Bookkeeping.** `Native_session` names a runtime's session: the runtime, the id and the mark (a Codex turn id, or a Claude assistant message uuid). After a native answer, the chat journal gets a `Bound (Answered_in {place; reply})` event. A fork gets `Bound (Fork_of place)` when its turn was answered natively. The event is local reach and never published. `Conversation.native` folds these events into the next turn's step: `Opening`, `Continuing` or `Branching`. A session of another runtime counts as `Opening`.
- **Live processes.** `Runtimes.Live` keeps one process per chat between turns, and stops it after 600 s idle (`Live.Idle`, a pure policy). It never stops a process while a turn runs. A process started with other settings (model, effort, folder) is stopped and replaced; the replacement resumes the session. Each live chat gets one `Mcp_host`, kept with the process. The host answers through the running turn's handler, and refuses calls between turns.
- **Codex** (`Runtimes.Codex_server`). A persistent app server: `thread/start` with no `ephemeral` flag, a loaded thread is not resumed again, `thread/resume` after a restart, `thread/fork {lastTurnId}` for a fork, and `turn/steer` for queued messages. A turn outside a chat (planner, maker, goal agents) runs one app server per turn on an ephemeral thread, because it has no session to keep. `codex exec` and `Streaming.Codex_exec` are gone.
- **Claude Code** (`Runtimes.Claude_live`, `Claude.live`). One `claude -p --input-format stream-json` process per chat. It starts with `--session-id` and continues with `--resume`. A fork uses `--resume P --fork-session --session-id N --resume-session-at M`. TeaIDE's MCP server is its only tool that touches anything; `Skill` only loads a skill's text (§10). Queued messages go to stdin. Claude chats move from `Hosted` to `Native`. Turns outside a chat keep the one-shot `Claude.run`.
- **Turns send only what the session has not heard.** The briefing goes with each turn, and the recalled history only on `Opening`. Claude's system prompt is the stable part and stays in the session.
- **Cost.** `Model.answer.cost`, then `Meter.spent.cost`, then `Agents.answered.cost`, then a new optional `cost_usd` on `question.answered`. Claude reports it; Codex reports none.
- **Wire tapes.** `Runtimes.Wire` is either a process or a tape. Set `TEAIDE_WIRE_RECORD=<folder>` to record a real run. A tape checks each line TeaIDE sends against the recorded one, field by field, maps the JSON-RPC ids, then plays the answers back. `test/pbt/runtimes` drives the real adapters through tapes: start, MCP call, resume, steer, fork, usage and cost. It also covers the flags against the CLI's accepted run, the idle stop, and the journal bookkeeping across a restart.

## 9. Step 5 as built: a brought agent

- **The link.** `teaide bring LINK [--project DIR] [--name N] [--email E]` runs on the guest's own device, against her TeaIDE project and her runtime's login (`CODEX_HOME`, Claude Code's own). It opens a WebSocket to the room owner's core at `/room/link`, a direct carrier (the LAN, or a tunnel to his core). Cloud v0 relays only within one account, so a cross-person relay waits for accounts that share a room. `Bringing.Link` keys the stream from fresh X25519 keys on both sides and the digest of her invite's secret (`Cloud_seal.Channel.shared`, `Team.Invite.link_key`). The secret itself never travels. Only a live invite opens a link, and revoking it ends the link.
- **The wire.** Defined in `Brought.Wire`. Up: offer, brought, the runtime's MCP messages unread, replies, spend, pause, take back, and her answers. Down: bring, granted, turns, MCP answers, pause, take back, and questions for her. Every message up passes `Brought.Wire.Outbound`, which refuses one that carries a credential her device holds (`pbt_brought`).
- **Rights only narrow.** `Brought.Rights.effective` is the intersection of the room's rule (Share → Agents), her role and reach, and her terms ("Your agent"). It never gives more than any of the three (`pbt_brought`).
- **One lane mechanism.** A brought agent is a room agent with a `host` (`Rooms.brought`). Its lane, turns and checkpoints are the room's own. `Agents.lane` takes `thinks = Afar`: the turn's words go down the link, and her runtime's MCP messages come back through `Agents.answer`, served by the lane's `lane` and `room` tools under the running turn's handler. Paths stay inside her lane (`Brought.Placement`, `pbt_brought`). `Lane.run` asks whomever the rights name: the owner's consent card, which reaches his phone like every card, or her. Her question is a card on her own page (`room.owner_asked`, answered by `room.owner_answer`), with her terminal as the fallback; whichever answers first settles it (`room.owner_answered`).
- **Commits.** Author and committer are she, with her email from her device, and the trailers `TeaIDE-Agent`, `TeaIDE-For`, `Assisted-by`, `TeaIDE-Host` and `TeaIDE-Checkpoint`. `Lanes.Repo.signing` is the typed hook for signing by her device. It has one case today, `Unsigned`.
- **Requests and spend.** Someone else's request goes to her by her terms. `Ask me` puts the question on her page as a card (Accept, Decline, Accept and always from that person in this room), and on her terminal as the fallback. Each turn's tokens are charged to her in `Brought.Ledger` against the smaller of the room's cap and her own, and a spent cap pauses the agent. Pause and Take back come from her "Your agent" sheet, or from the owner's Agents tab.
- **Her offer.** Her device offers each runtime with its login's kind, read from `CODEX_HOME/auth.json` (`auth_mode`, else the shape of its fields; never a token), its skills (folders with a `SKILL.md` under `CODEX_HOME/skills` and the project's `.codex/skills` and `.agents/skills`; Claude Code's under `~/.claude/skills` and `.claude/skills`), and `AGENTS.md` when the project or `CODEX_HOME` has one.
- **Her skills follow her term.** Used, not shown: loaded on her device and named nowhere. Shared in the room: their names go up with `brought` and show on her agent's row. Off, or a room whose rule says own skills are not here: her Codex app server starts with `-c skills.config=[{name="…",enabled=false},…]` (`Model.without_skills`). Checked on codex-cli 0.177.4: `skills/list` then lists those skills disabled, while `skills/config/write` would change her `config.toml` for good, so it is not used. Her Claude Code starts with `"skillOverrides": {"…": "off"}` in `--settings`; checked on 2.1.346, init then lists none of them.
- **Where her runtime runs.** In her project's folder, so her AGENTS.md, CLAUDE.md and project skills are found as on her own machine. Until 2026-12-14 it ran in `.teaide/brought` inside it, and Codex, which walks up only to a git root, missed her AGENTS.md in a folder that is not a repository.
- **When it joins and every turn after.** Each lane turn's briefing, brought or not, carries `Lanes.Catchup.caught`: on the first turn a digest of the chat before it (at most `Lanes.Catchup.bound` bytes, newest kept), the whole chat, or nothing from before it joined, by her term "When it joins" (a summary by default; the owner's own lane agents take the summary); on every later turn what people and agents said since its last turn that went through, tool steps left out. Messages come from the chat's own turns (`Converse.spoken`) and the room's lines (words, tasks given, checkpoints merged). Its owner's sight bounds them: a guest held to one chat reads that chat only, and "This chat" narrows a brought agent to it (`pbt_catchup`). `room__read` reads any earlier message the same sight allows, numbered. Before this, every lane turn, the owner's own agents' too, read only the plan and the one message it answered.
- **What waits on teagent.** R-T192: `Mcp.start` with `~person`, `~job` and `~settle` would replace `Agents.answer` and `Lane.run`. R-T189: a rule changed mid-turn takes effect from the next turn.

## 10. The person's own setup under the harness

Built 2026-12-14. People expect their CLAUDE.md, AGENTS.md and skills to apply when Claude Code or Codex runs inside TeaIDE, in the owner's lane agents and in brought agents alike. The harness rule stays for lanes, goals and brought agents: no shell or file tool of the runtime's own, TeaIDE's MCP is the only way to touch a project. The owner's own chats have the runtime's tools (section 12).

**What was off, and what is on now.**

| | Before | Now |
| --- | --- | --- |
| Claude: CLAUDE.md (project, parents up to the git root, `CLAUDE_CONFIG_DIR`) | Off: `CLAUDE_CODE_DISABLE_CLAUDE_MDS=1`, `--setting-sources ""` | **On**: no switch, `--setting-sources user,project,local` |
| Claude: skills (`.claude/skills`, `CLAUDE_CONFIG_DIR/skills`) | Off: `--disable-slash-commands`, `--tools ""` | **On**: `--tools Skill`. `Skill` loads a skill's text into the turn, nothing else. Her term Off sets `skillOverrides` to `off` for each of her skills |
| Claude: shell lines in skills (`` !`cmd` ``) | Off (no skills) | **Off**: `--settings {"disableSkillShellExecution": true}`; the probe saw "[shell command execution disabled by policy]" |
| Claude: hooks | Off (no settings) | **Off**: `--settings {"disableAllHooks": true}`; a `SessionStart` hook in the probe did not run |
| Claude: the person's MCP servers (`.claude.json`, `.mcp.json`) | Off: `--strict-mcp-config` | **On in the owner's own chats** since 2026-12-26, a changing call behind a card (below). Off for lane, goal and brought agents |
| Claude: auto memory | Off: `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1` | Off, unchanged: it is kept per folder and written with file tools the runtime does not have |
| Claude: skills bundled with Claude Code | Off | Off: `CLAUDE_CODE_DISABLE_BUNDLED_SKILLS=1`. Most need Bash or Read |
| Claude: one-shot `Claude.run` (planner and turns outside a chat) | Everything off, `--safe-mode` | Unchanged: TeaIDE's loop drives it as a text model |
| Codex: AGENTS.md (`CODEX_HOME`, git root down to cwd) | On | On, pinned by tests |
| Codex: skills (`CODEX_HOME/skills`, `.agents/skills`, `.codex/skills`) | Listed by name and path | Unchanged: listed by name and path; 0.177.4 omits descriptions by default (`omit_skill_descriptions`). Codex has no tool that opens a skill without a shell. In the owner's own chats the model opens one with `session__shell`, whose sandbox lets it read `~/.codex/skills` and `~/.claude/skills` and nothing else in those two folders (since 2026-12-26). A lane agent reads only the skills its repository carries, through `lane__read` (open question below) |
| Codex: hooks | Off: `features.hooks = false` | Off, unchanged |
| Codex: the person's MCP servers (`config.toml`, a trusted project's `.codex/config.toml`) | **On, a leak**: the thread's `mcp_servers` merges with theirs, and the model saw `mcp__personal` as a deferred namespace | **Off**: before each `thread/start`, `thread/resume` and `thread/fork`, TeaIDE sends `config/read {cwd}` and starts the thread with every other server `enabled = false`. A Codex that does not answer `config/read` runs no turn. **On in the owner's own chats** since 2026-12-26 (below) |
| Brought agent's folder | `<project>/.teaide/brought` | `<project>` |

**Lanes.** A lane is a git worktree under `.teaide/worktrees/`, a checkout of the repository, so its AGENTS.md, CLAUDE.md and skills are there. Probed in a lane whose files differ from the main checkout's: both runtimes read the lane's own files and the user-level ones, and neither read the main checkout's.

**Proof** (probes 2026-12-14, Claude Code 2.1.346 and codex-cli 0.177.4, scratch `CLAUDE_CONFIG_DIR`, `CODEX_HOME` and `HOME`, fake Messages and Responses endpoints on 127.0.0.1, no login, no network). Each test file carried a marker line; the fake endpoint recorded the model's request.
- Claude, live argv as built, in the project: the first request carried `MARKER-PROJECT-CLAUDE-MD`, `MARKER-USER-CLAUDE-MD` and the descriptions of the project's and the user's skills. Tools: `Skill` and `mcp__teaide__lane__run`. The fake model called `Skill(probe-shell-skill)`; the skill's text came back with its shell line refused. No hook ran; neither `.claude.json`'s nor `.mcp.json`'s server started. Tape: `test/pbt/runtimes/tapes/claude-own-setup.jsonl`.
- Claude, from a subfolder (`.teaide/brought`): the project's CLAUDE.md and skills were still found. With `skillOverrides` off for two skills, they were gone from the request and from init.
- Codex, TeaIDE's thread config, in the project: the first request carried `MARKER-PROJECT-AGENTS-MD` and `MARKER-USER-AGENTS-MD` in its "AGENTS.md instructions" message, and the skills list named the project's and the user's test skills. Before the fix it also listed `mcp__personal`; with `personal.enabled = false` only `mcp__teaide` was left, and TeaIDE's tool still ran.
- Codex in a folder that is not a repository, from `.teaide/brought`: only `MARKER-USER-AGENTS-MD`. From the folder itself: both.

**The person's own MCP servers in their chats** (built 2026-12-26). A chat the owner asks in starts the servers of their own Claude Code or Codex, whichever the chat's model runs on. Both behave the same:
- A tool its server marks as read-only (`readOnlyHint`) runs at once. Any other call waits on a card with the server, the tool and its arguments: Allow once, Always allow in this project, Not now. "Always" is kept per place, server and tool in `capabilities.json`.
- Claude Code runs without `--strict-mcp-config` and with `--permission-prompt-tool stdio`; `Claude_live` answers its `can_use_tool` requests and learns the read-only tools from `mcp_status`. Codex runs under `approvalPolicy: "on-request"` and asks by `mcpServer/elicitation/request`; its other requests are section 12's.
- Claude Code starts the servers of a repository's `.mcp.json` under `-p` without asking. So the trust card names them, a changed `.mcp.json` asks again, and until the folder is trusted they are listed in `disabledMcpjsonServers` and its allow rules are overruled by `ask: ["mcp__*"]`.
- These servers run beside TeaIDE, not in its sandbox: what they do is outside the lane and the journal, which keeps only the call. A server that starts slowly delays the chat's first answer.
- Lane, goal and brought agents still have none of them.

**Tests.** e2e `own-servers.mjs` walks the cards on both runtimes; `TEAIDE_REAL_RUNTIMES=yes` runs it on the installed programs against a fake endpoint. The tapes `claude-servers.jsonl` and `codex-servers.jsonl` were recorded that way. `pbt_runtimes`: the Claude tape above plays through `Claude_live` (the `Skill` call is heard); the live flags must match the run that loaded the setup; hooks, skill shell lines and the person's MCP stay off; Off writes `skillOverrides`; the one-shot run keeps `--safe-mode`. The Codex tapes carry `config/read` and pin `personal.enabled = false` on start, resume and fork. e2e `brought.mjs`: the fake Codex reads AGENTS.md as Codex does; her Codex's recorded prompt carries her project's AGENTS.md, and her `config.toml` server starts disabled.

**Open questions for the maintainer.**
- For a lane agent, Codex skills that live outside the lane (`CODEX_HOME/skills`, a guest's device) are listed but cannot be opened. Should TeaIDE's MCP serve the text of the runtime's own skills from the device it runs on?
- Lane agents and goals have none of the person's own MCP servers. Should they, and who answers a card when nobody is watching?

## 11. Lane agents: the shared browser, the network, dev servers

Built 2026-12-14, after a live room where Claude, a native lane agent, could not show the sqlgg docs: `npm ci` failed with no network and no card, the browser said "no turn of this lane is running", and Claude told the maintainer to run `npm start` in his own terminal.

- **One performer per lane.** A live runtime keeps the MCP host it started with between turns, and that host reads the lane's performer ref. `Agents.performer` gets or makes the one ref per lane (and per chat). The bug was `Option.value (find) ~default:(… Hashtbl.replace …)`: OCaml evaluates the default first, so each turn swapped a fresh ref in while the live process still read the first one, left refusing.
- **The shared browser from a lane.** A lane's hub calls pass `Agents.capable`, as a chat's do. `Capabilities.request` raises the "Allow for this goal" card in the room chat (`capability.asked` with `asked_by_room`, folded into the chat's `needs_capability` by `Chats`), on the owner's page and phone. `BrowserTools.*` then drive the owner's shared browser, the agent named on its steps. Brought agents list `capabilities__*` and `browsertools__*` too, and their card goes to the owner, whose browser it is.
- **The network for a lane's runs.** teagent's contained shell (`Tools`, macOS `sandbox-exec`, Linux `bwrap`) denies the network to the command. When `limits.net` lists hosts it runs an HTTP(S) proxy on loopback, sets `HTTP_PROXY`/`HTTPS_PROXY`, lets through only the hosts listed, exactly or as `*.suffix`, and appends `teagent: blocked connections to host:port, … which the profile's net does not list` to the output. TeaIDE's lanes ran with `net = []`: no proxy, so `npm ci` saw `getaddrinfo ENOTFOUND registry.npmjs.org` and nobody was asked. Now every lane run has a net (`Capability.Network.net`): the hosts the person always allows for the project, and `teaide.invalid`, which nothing reaches, so the proxy always runs and reports. When the report names hosts, the owner gets a card, "Claude wants to reach registry.npmjs.org to run npm ci", with Allow once, Always for this host here and Deny; on a yes the command runs again with those hosts, at most three rounds. Always keeps the hosts in `network.json` of the person's TeaIDE config, per project. Grants are host names, never wildcards (`pbt_web`, checked against teagent's own matcher).
- **Limits of the stopgap.** Only programs that honour `HTTP(S)_PROXY` reach a granted host (npm, pip, curl, git over https, opam); ssh, raw TCP and programs that ignore the proxy have no network at all. A blocked run runs twice. teagent sets `npm_config_ignore_scripts=true` in the sandbox, so install scripts do not run. R-T193 asks teagent to ask the host in flight instead.
- **Dev servers.** A lane's `Terminal.startProcess` (`terminal__start_process`) asks the owner on a card ("Codex wants to start a program that can reach the network and keeps running until someone stops it", then the command), writes the turn's staged edits into the lane first, and starts the process through the terminal integration with `cwd` set to the lane, so it outlives the call and the turn, runs as the person (outside the sandbox, with the network), and is listed by `terminal.list_processes` with its `cwd`. The call waits up to three minutes for the first local address the output announces (`Served.address`, shared with the terminal's own `url`, `pbt_web`) and answers `{name, state, url, output}`. The chat shows it as `action.served`: "npm start keeps running in this lane at http://localhost:3000/." with Stop, which calls `terminal.stop_process`; the agent's own `terminal__stop_process` ends only what was started in its lane. Installs belong in the same command: `Lane.run` runs in a sandboxed copy whose git-ignored files (node_modules) are not kept.
- **The person never goes to a terminal.** Each lane turn's briefing says so: do it with TeaIDE's tools, and when a yes is needed, call the tool and TeaIDE asks on a card. It also names the sandbox's limits, `Terminal.startProcess` for servers, and `Capabilities.request` then `BrowserTools.open` to show a page.
- **Tests.** `pbt_web`: a host grant never matches another host, in TeaIDE's report reading or in teagent's own `Tools.aimed`; a server's line yields its local address and only a local one. e2e `browser.mjs`: the chat becomes a room with the fake Codex (a native runtime that keeps its process and MCP host across turns) in Greg's lane; on its second turn it asks for the browser and opens a local docs page after the card; its `lane__run` of curl to a local "registry" is blocked, raises the network card, and after Allow once gets the package; it starts a dev server that keeps running, opens the URL it printed, and the chat's Stop ends it.
- **Brought agents** list `capabilities__*` and `browsertools__*` but not `terminal__*`: the terminal's reads would show a guest the owner's terminals. A guest's agent asks the owner for a server through the chat for now.

## 12. The runtime's own tools in the owner's chats

Built 2026-12-26. teagent is for widgets; a chat acts as the model would in a terminal. A chat the owner asks in, in a trusted folder that is a git repository with a commit, runs Claude Code or Codex with the runtime's own shell and file edits, under the runtime's own sandbox. Both behave the same.

| | Claude Code | Codex |
| --- | --- | --- |
| Tools | `--tools Bash,Read,Edit,Write,NotebookEdit,WebFetch,WebSearch,Skill` | `shell_tool`, `unified_exec` and `apply_patch` left on; its web search stays off, TeaIDE's asks first |
| Sandbox | `sandbox.enabled`, `autoAllowBashIfSandboxed` | a permission profile `teaide` that extends `:workspace` |
| Closed to commands: keys, `.env` files, TeaIDE's state (`Checkout_shell.Closed`) | `sandbox.filesystem.denyRead`, and `permissions.ask` for `Read` | `filesystem.<path> = "deny"` |
| Settings other tools obey: `.mcp.json`, `.vscode`, `.claude` and the like | `denyWrite`; an edit asks | `filesystem.<path> = "read"` |
| Asks TeaIDE by | `can_use_tool` | `item/commandExecution/requestApproval`, `item/fileChange/requestApproval` |
| From version | 2.1.113 | 0.158.0 |

- **What asks.** An edit of the project's files and a sandboxed command go on at once. A command outside the sandbox (an install, a commit, the network), a read or an edit outside the project, a closed file and an edit of a setting wait on a card. `Own_tools` reads each runtime's request into one type; `answering_own` in `agents.ml` answers it.
- **What the chat keeps.** `Checkout_shell.Watched` looks at the checkout when the turn starts and after each command or edit of the runtime's; what changed becomes the same staged and applied diff as before, so the diff and Discard work. A file the person saves by hand between two looks is told as the turn's.
- **The person answers, whatever their runtime is set to.** Codex gives such a question to a second model of its own by default (`approvalsReviewer: auto_review`), and Claude Code's settings may let everything through (`defaultMode`); TeaIDE sets `user` and `default`, and refuses a Codex thread that keeps its own reviewer.
- **A command Claude Code cannot read is not a step out.** It asks about some lines (a heredoc, some `awk`) that still run in its sandbox. TeaIDE reads its merged settings (`get_settings`) and lets such a line go on, unless the person's own settings let commands out (`excludedCommands`) or ask about them.
- **When TeaIDE ends, so does what a chat was running.** Claude Code would finish its turn after its input closed, so the core ends every runtime it started (`Wire.end_all`) before it exits.
- **Left out.** `Grep` and `Glob`: Claude Code's `Grep` prints lines of files a `permissions.ask` rule covers; `grep` in its shell cannot. Background commands (`CLAUDE_CODE_DISABLE_BACKGROUND_TASKS`): a server runs in TeaIDE's terminal. Subagents, for now.
- **On Linux** Claude Code's sandbox takes `bwrap` and `socat`; without them it runs commands with no sandbox and reads `.env` unasked. So `Own_tools.fit` checks both, and for Codex runs `codex sandbox -- /bin/true`; a machine where that fails keeps the Session tools. Claude Code is also told `failIfUnavailable`, so it never starts without its sandbox.
- **Everywhere else** the Session tools stay: an older runtime, an API key's model, a folder not trusted or with no commit, lanes, goals, brought agents and guests. They also serve the rest of a turn in which the chat moved to a new worktree, since the runtime's tools stay in the folder it started in.

**Probes** (2026-12-26, no network, fake endpoints): Claude Code 2.1.59 ignores `denyRead` and `denyWrite`; 2.1.113, 2.1.175, 2.1.235 and 2.1.356 keep them. Codex 0.132.0 and 0.145.0 refuse the profile; 0.158.0 and 0.180.0 keep it. On Ubuntu 24.04 Claude Code 2.1.356 with `bwrap` and `socat`, and Codex 0.180.0, close the same paths. TeaIDE reads the thread's `activePermissionProfile` and starts no turn without it.

**Tests.** e2e `own-tools.mjs`, on stand-ins or, with `TEAIDE_REAL_RUNTIMES=yes`, the installed programs. `pbt_checkout_shell`: the watcher, places and closed paths. `pbt_runtimes`: versions, scripts, flags.
