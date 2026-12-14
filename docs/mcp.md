# MCP and widgets: everything TeaIDE does, any agent and any widget can do (2026-12-14)

The maintainer's ask: strong MCP support. Agents know TeaIDE's API well and can plug into it in many ways, collaboration included. Collaboration is exposed as fully as possible through MCP and widgets. If people want shared access to an agent for something of their own, they build a widget for it.

This page is the plan. Related: [apps.md](apps.md) (widgets), [harness.md](harness.md) (the harness rule), [self.md](self.md) (the IDE knows itself), and the memory notes "chat API for any widget" and "teagent as kernel".

## Today

- **Shell ⊆ widgets.**
  - A built-in app has no private API. The ratchet in `shell/apiparity` fails the build when the shell uses a protocol command or event that no widget can reach.
  - Widget library modules: Chat, Room, Brought, People, Phone, Cloud, Desktop, Feed, Bus, Action, Auto and Widget.
- **MCP for agents inside TeaIDE.** `Integration.Hub` hosts these integrations to models:
  - commands, design, agents, web, capabilities;
  - layout, machines, machine;
  - lane, room;
  - apps, os, node;
  - work, onboarding, store.

  They are hand-picked, not the whole protocol.
- **Not there yet:**
  - **Collaboration over MCP:** people, invites, presence, chats, the queue, asks/consent, devices and brought agents are not tools.
  - **No outside entry point:** an agent running outside TeaIDE has no supported way in.
  - **The person's own MCP servers are off** under the harness.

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

1. Generated MCP tools and `listen` from the schema, plus the parity column.
2. The rights model shared with widgets.
3. `teaide mcp` for outside agents.
4. Resources and prompts.
5. The person's MCP servers through TeaIDE, with consent cards. Cards reuse the existing consent UI. A settings screen for servers needs a board first.
6. The proof scenario.
