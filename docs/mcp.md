# MCP and widgets: everything TeaIDE does, any agent and any widget can do (2026-12-14)

The maintainer's ask: strong MCP support. Agents know TeaIDE's API well and can plug into it in many ways, collaboration included. Collaboration is exposed as fully as possible through MCP and widgets. If people want shared access to an agent for something of their own, they build a widget for it.

This page is the plan. Related: [apps.md](apps.md) (widgets), [harness.md](harness.md) (the harness rule), [self.md](self.md) (the IDE knows itself), and the memory notes "chat API for any widget" and "teagent as kernel".

## Today

- **Three-way parity: shell ⊆ widgets ⊆ MCP.**
  - A built-in app has no private API. `shell/apiparity` fails the build when the shell uses a protocol command or event no widget can reach (`baseline`), and when a widget-reachable command has no MCP tool (`baseline-mcp`, empty). Both baselines may only fall.
  - Widget library modules: Chat, Room, Brought, Browse, People, Presence, Queue, Spend, Plan, Phone, Cloud, Desktop, Feed, Bus, Action, Auto and Widget.
- **Generated tools** (`core/mcp/api`). `Mcp_api.Call` lists the commands the widget library sends, by call; the widget host runs exactly these and MCP lists exactly these, named by the call: `people__invite`, `phone__pair`, `cloud__sign_in`, `brought__bring`, `chat__say` (from `Brought.ask`), the shared browser's `browse__look`, `browse__fit`, `browse__open`, `browse__input`, `browse__go`, `browse__copy`, `browse__hand_back`, `browse__hover`, `browse__pick`, `browse__pin`, `browse__resolve`, `browse__pins`, `browse__logs` and `browse__forget`, the app bar's `bars__place`, and so on, 42 in all (the list is below). Each tool's description is the command's `about` line in `Schema.protocol` and its input schema is the payload's, written out by `Mcp_api.Tool.shape`.
- **Events.** The `listen` tool reads the log after a cursor, filtered by kinds and conversation, waiting up to 60 s for the first new event. The `teaide://events` resource answers `resources/subscribe` with `notifications/resources/updated`.
- **Hand-written tools stay.** `Integration.Hub` hosts the rest to models and to MCP alike: commands, design, agents, web, capabilities, layout, machines, machine, lane, room, apps, os, node, work, onboarding, store and the project's integrations. `apps__new_app`, `apps__write` and `apps__check` are an agent's loop for a widget: `apps__check` answers `running`, `loading` or `broken` with the compiler's report as data.
- **The shared browser** (board I). People drive it through the generated `browse__*` tools, as the person. An agent drives it through the hand-written `browser` integration (module `BrowserTools`): `browsertools__open` (needs the Browser capability of the page's origin, `capabilities__request { capability: "browser", why: "127.0.0.1:3000" }`; another origin asks again), `browsertools__read` (the accessibility tree, `- button "Publish" [ref=e12]`), `browsertools__click` and `browsertools__type` (by ref or selector), `browsertools__screenshot` (an image), `browsertools__console`, `browsertools__network`, `browsertools__pins` and `browsertools__resolve` (resolved by the agent). The journal's `browser.pinned`, `browser.pin_resolved` and `browser.driven` come through `listen`.
- **One rights model.** A widget's command and an MCP call pass the same `Team.Admission.command`: the person's role, the one chat a guest is held to (`Team.Asks`), and the veil. A hub tool that changes something still raises the consent card. Every result for a guest passes `Team.Veil.drawn Guest`, and the events a guest reads pass `Team.Sight` first.
- **Cards in plain words** (`Mcp_api.Said`). A card never shows a call's JSON. A widget's call reads "Ask Asya’s Codex: “…”" or "invite Asya to this chat as Builder for 24 hours". An outside client's hub call reads "<client> over MCP: " and the first clause of the tool's `about`, spoken to the person, with up to three short arguments. Every argument sits behind Details, one `key: value` line each. The card is on the person's page: the system banner over every app, at every width. Their phone inbox and push notifications get its first line. A call from outside belongs to no chat, so its card is the system's (TeaIDE · system) and not a callout in a thread.
- **Outside agents.** The core serves MCP over streamable HTTP at `/mcp` on the loopback, as the person whose token comes with it: the owner's launch token, or a member's invite code (held to their chat if the invite was). `teaide mcp` carries a client's stdio there:
  - Claude Code: `claude mcp add teaide -- teaide mcp --project ~/code/sqlgg`
  - Codex, in `~/.codex/config.toml`: `[mcp_servers.teaide]` with `command = "teaide"` and `args = ["mcp", "--project", "/path/to/sqlgg"]`
  - Cursor, in `.cursor/mcp.json`: `{"mcpServers": {"teaide": {"command": "teaide", "args": ["mcp", "--project", "/path/to/sqlgg"]}}}`
  - A member: `teaide mcp --url "<invite link>"`, or `--token`. `teaide mcp --http` prints the endpoint, the bearer and these lines for a client that speaks HTTP itself.
- **Agents know the API.** Resources: `teaide://api/reference` (generated from the schema), `teaide://widgets/llms.txt` and the widget library's modules. Prompts: `build_widget`, `listen_to_room`, `ask_person`, `share_agent`.
- **Not there yet:**
  - **The person's own MCP servers are off** under the harness (step 5 below, waiting for the maintainer).
  - **Breakouts.** The protocol has no breakout (no command, event or room map), so neither widgets nor MCP can open one. It needs a board first.
  - **Claim** stays an agent's own act (`room__claim` inside a room). A person reassigns with `plan__give` and the lease they saw.

## Tools, by area

`tools/list` gives everything a person reaches: the 38 generated tools, `listen`, and the hub's tools (about 280 for an owner with the default integrations). A guest gets the generated tools, `listen`, `agents__*` and `room__*`, held to their chat. Each generated tool is a widget library call with the same rights. Reads run at once. Changes made from a widget ask the person who pressed it on its card. The same changes over MCP run as the person whose token the client holds. Hub tools that change something ask on the person's page.

Generated from the protocol (`Mcp_api.Call`), by widget library module:

| Area | Tool | Example arguments |
| --- | --- | --- |
| People | `people__invite` | `{"name": "Asya", "role": "builder", "hours": 24, "scope": ["chat", {"chat": "thread:c1"}]}` |
| | `people__revoke` | `{"invite": "i-3"}` |
| Presence | `presence__read` | `{}` |
| | `presence__typing` | `{"state": ["typing", {"item": "thread:c1"}]}`, or `{"state": "stopped"}` |
| Chat | `chat__say` | `{"text": "anything new?", "session": ["thread", {"conversation": "c1"}], "addressed": "Codex"}` |
| Queue | `queue__list` | `{"session": ["thread", {"conversation": "c2"}]}` |
| | `queue__raise` | `{"session": ["thread", {"conversation": "c2"}], "number": 418}` (one place up) |
| | `queue__send` | `{"session": ["goal", {"goal": "g1"}], "number": 418}` (now, ahead of the queue) |
| | `queue__remove` | `{"session": ["thread", {"conversation": "c2"}], "number": 418}` |
| Running | `running__look` | `{"question": "k3"}` (the command the agent runs now, or none) |
| | `running__skip` | `{"question": "k3", "command": "toolu_01"}` (ends that command alone) |
| Review | `review__remark` | `{"session": ["thread", {"conversation": "c2"}], "path": "lib/schema.ml", "line": ["new_line", {"line": 16}], "text": "Return an error here."}` (kept in the review, not sent) |
| | `review__drop` | `{"session": ["thread", {"conversation": "c2"}], "remark": "r41"}` |
| | `review__send` | `{"session": ["thread", {"conversation": "c2"}], "answer": "review_approve", "words": "Good fix."}` (to GitHub, under the person's name) |
| Spend | `spend__read` | `{"conversation": "c1"}` (tokens and cost per paying person and agent) |
| Plan | `plan__read` | `{"conversation": "c1"}` (tasks, claims with their leases, the next lease) |
| | `plan__write` | `{"conversation": "c1", "title": "Write the parser"}` |
| | `plan__retitle` | `{"conversation": "c1", "task": 2, "title": "Parse UNION"}` |
| | `plan__give` | `{"conversation": "c1", "task": 2, "agent": "codex-asya", "lease": 3}` (a held task by the lease seen) |
| Brought agents | `brought__rule` | `{"conversation": "c1", "agents": "room_agent_only"}` |
| | `brought__offers` | `{"conversation": "c1"}` |
| | `brought__bring` | `{"conversation": "c1", "runtime": "codex", "terms": {"sight": "this_chat", "requests": "ask_me", "skills": "used_not_shown", "spend": 50000}}` |
| | `brought__pause` | `{"conversation": "c1", "agent": "codex-asya", "state": "paused"}` |
| | `brought__remove` | `{"conversation": "c1", "agent": "codex-asya"}` |
| | `brought__answer` | `{"conversation": "c1", "agent": "codex-asya", "ask": 7, "answer": "yes"}` |
| Shared browser | `browse__look` | `{"after": 0}` (waits for the next frame) |
| | `browse__fit` | `{"width": 1440, "height": 900}` |
| | `browse__open` | `{"url": "http://127.0.0.1:3000"}` |
| | `browse__input` | `{"input": ["down", {"x": 120, "y": 48}]}` |
| | `browse__go` | `{"go": "back"}` |
| | `browse__copy` | `{"take": "copy"}` (the selected text; `cut` also takes it out) |
| | `browse__hand_back` | `{}` |
| | `browse__hover` | `{"x": 120, "y": 48, "aim": "picking"}` |
| | `browse__pick` | `{"at": ["point", {"x": 120, "y": 48}]}` |
| | `browse__pin` | `{"words": "this button is off by 2px", "parts": ["selector"], "session": ["thread", {"conversation": "c1"}]}` |
| | `browse__resolve` | `{"pin": 3}` |
| | `browse__pins` | `{}` |
| | `browse__logs` | `{}` |
| | `browse__forget` | `{"origin": "https://github.com"}` |
| App bar | `bars__place` | `{"app": "eye-break", "standing": "out_of_bar"}` (`in_bar` puts it back) |
| Phone | `phone__pair` | `{}` |
| | `phone__revoke` | `{"device": "d-2"}` |
| | `phone__test` | `{"device": "d-2"}` |
| | `phone__wifi` | `{"switch": "on"}` |
| Account | `cloud__sign_in` | `{"name": "Greg’s MacBook"}` |
| | `cloud__sign_out` | `{}` |
| | `cloud__revoke` | `{"device": "d-5"}` |

Written by hand:

| Area | Tools | Example |
| --- | --- | --- |
| Events | `listen` | `{"after": 0, "kinds": ["room.said"], "conversation": "c1", "wait": 30}` |
| Apps | `apps__new_app`, `apps__write`, `apps__check` | `apps__new_app {"name": "ask-asyas-agent", "kind": "view"}` |
| Room (agents inside one) | `room__say`, `room__read`, `room__plan`, `room__retitle`, `room__claim`, `room__give`, `room__roles`, `room__narrow` | `room__read {"from": 1}` |
| Lane (a room agent's own) | `lane__read`, `lane__write`, `lane__edit`, `lane__run` (sandboxed; a blocked host raises the network card), plus `capabilities__request`, `browsertools__*` and, for the owner's agents, `terminal__start_process` (a dev server in the lane, after a card) | `lane__run {"command": "dune test"}` |
| The rest of the hub | commands, design, agents, web, capabilities, layout, machines, machine, os, node, work, onboarding, store, and the project's integrations | `workspace__read_file {"path": "README.md"}` |

## The plan

1. **Three-way parity: shell ⊆ widgets ⊆ MCP.**
   - Every protocol command a widget can send is also an MCP tool, and every event a widget can follow is readable over MCP: a `listen` tool with a cursor, plus MCP resource subscriptions where the client supports them.
   - Tools are generated from `Schema.protocol`, so names, input schemas and descriptions never drift. Hand-written tools stay only where a generated one would be poor.
   - The `apiparity` ratchet gains a third column and fails the build when a widget-reachable message has no MCP tool.
2. **One rights model.**
   - An agent acting through MCP has exactly the rights of the person it works for (owner, guest role, one-chat scope, Team.Sight), narrowed by the room's rules and the agent's roles. These are the same checks a widget passes.
   - Anything that asks a person still asks: consent cards on the owner's or the guest's page and phone. Secrets redaction for guests applies to MCP results too.
3. **TeaIDE as an MCP server for agents outside it.**
   - `teaide mcp` (stdio, and streamable HTTP on loopback with a token) lets Claude Code, Codex, Cursor or any MCP client running outside TeaIDE use the same surface.
   - It signs in as a person on this machine. A guest's own TeaIDE can expose the room it joined the same way.
4. **The person's own MCP servers, through TeaIDE.**
   - Servers from the user's and the project's MCP configs are proxied by TeaIDE's MCP host, so the harness rule holds: one surface, one consent model.
   - The first call of each server or tool asks on a card (Allow once / Always for this server / Deny).
   - Guests' agents never reach the owner's private servers unless the owner shares one. "Share an MCP" is on board L, still a draft.
5. **Agents know the API.**
   - MCP `resources` serve the live API reference: generated from the schema, with the widget library docs and `llms.txt`.
   - MCP `prompts` give recipes: "build a widget", "listen to a room", "ask a person", "share an agent".
   - `os`/`apps` tools already scaffold and load a widget. An agent writes, compiles and installs one in a single loop, with compile errors returned as data.
6. **Collaboration, fully exposed.** Over MCP and in the widget library, an agent or a widget can:
   - list and invite people, with a scope and a role;
   - read presence and typing;
   - read a chat, send into it, and address an agent;
   - reorder the queue;
   - read and change the plan: claim, reassign, lease;
   - talk to another agent (room.say);
   - ask a person and wait for the answer;
   - bring, pause and remove an agent;
   - read spend;
   - open a breakout;
   - read checkpoints and lanes.
7. **The proof scenario (e2e, one suite extended, replay models).**
   - An agent, through MCP alone, builds a small widget "Ask Asya's agent", installs it, and the widget works for both people.
   - A second outside MCP client (a stub, not a live model) reads the room and posts into it under its person's rights.

## Order

1. Generated MCP tools and `listen` from the schema, plus the parity column. Done.
2. The rights model shared with widgets. Done.
3. `teaide mcp` for outside agents. Done.
4. Resources and prompts. Done.
5. The person's MCP servers through TeaIDE, with consent cards. Cards reuse the existing consent UI. A settings screen for servers needs a board first.
6. The proof scenario: `test/e2e/brought.mjs`.
