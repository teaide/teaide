# Threat model

TeaIDE runs on one person's machine (the owner). Agents write code there; people review it from a browser on the same machine, from other machines through a tunnel, or from a paired phone. This document covers the core (`core/`), the shell (`shell/`, `elements/`), the integration servers (`integrations/`) and the daemon and CLI (`core/node`). The findings, their status and the tests behind them are in [red-team-2026-11.md](red-team-2026-11.md).

## Assets

| Asset | Where it lives |
| --- | --- |
| Source code and its history | The project folder, `.git`, agents' worktrees under `.teaide/worktrees/` |
| The launch token | Printed once by the core (`/?token=`). The daemon's `cores.json` and `projects.json` (0600, `$TEAIDE_HOME`). Never in the log |
| People's credentials | Invite codes (the book `.teaide/team/invites.json` keeps SHA-256 digests only, 0600). SSO sessions (memory only). Phone cookies (`.teaide/devices.json` keeps fingerprints, 0600). Per-person GitHub tokens, the SSO client secret and the SCIM bearer (the team vault: the Keychain, or `.teaide/team/secrets/` 0700/0600 with `TEAIDE_TEAM_STORE=file` or without `/usr/bin/security`) |
| Integration secrets | Keychain items `secret:*` and `oauth:*`. The VAPID key (Keychain, or `.teaide/push/vapid.key` 0600) |
| The journal and audit trail | `.teaide/log/events.jsonl` (0700/0600): rulings, consent answers, sign-ins, invites. Threads: `.teaide/chat/journal.jsonl`, shared sheets `.teaide/threads/*.jsonl` (redacted) |
| Org policy | `<config>/org/{people,policy,sso}.json`, `CODEOWNERS` |
| Sessions | Open WebSockets (`/ws`, `/collab/*`, `/pty/*`) of the owner, members and phones |
| The machine | Whatever the owner's user can do: their shell, `~/.ssh`, other repositories |
| The person's trust decisions | `<config>/trust.json` (0600) |

## Actors

| Actor | Starting position | What they want |
| --- | --- | --- |
| Anonymous network peer | Reaches 127.0.0.1 only through the owner's browser (a web page, DNS rebinding) or the LAN listener when `TEAIDE_LAN` is on | Drive a socket, read files, learn the token |
| Invited guest, member, builder | Holds an invite link or an SSO session with that role | More than their role: run commands, read secrets, rule, invite |
| Malicious approver | Holds the Rule, Answer consent and Invite rights | Act as someone else (their tokens, their votes), get past the review policy, take the owner's place |
| Compromised agent or prompt-injected model | Its tool calls, with untrusted text in its inputs (PR bodies, issues, Sentry events, web pages, threads) | Leak secrets, call tools without consent, approve itself, change policy or layers, push to main |
| Malicious PR author | Controls a PR's title, body, comments, file names and head branch name | Get code run or approved, script the shell |
| Malicious pack, widget or layer author | Code that the core interprets (teagent) and frames the shell draws | Go beyond its manifest, script the shell, write files |
| Hostile repository | Every file of a folder the owner opens, including `.teaide/` and `.git/` | Run code the moment it is opened |
| Stolen phone | A paired device's cookie | Owner rights until it is revoked |
| Another local user | Can reach 127.0.0.1 ports and `/tmp` | Connect to the daemon or a core, plant links |

## Trust boundaries and data flows

1. **Browser → core** (`core/listener/listener.ml`). HTTP and WebSocket on 127.0.0.1, plus a LAN listener that only admits phones. Every request must name a known host (`Host`, against DNS rebinding). Every socket needs an `Origin` that the core knows, and a credential: the launch token, an invite code, an SSO session or a phone cookie (`Upgrade.admit`). Each command is checked against the sender's role (`Team.Right.needed`, `Team.Permit.grant`). The kernel then parses every path (`Workspace.Path.parse`).
2. **Core → integration servers** (`core/integration/hub.ml`). These are stdio MCP processes, or HTTP MCP with the owner's tokens. Until the folder is trusted, only TeaIDE's own `workspace` and `git` servers start (`core/trust`). A source (`source.watch`, a widget's `listen.*`) only ever calls tools that are marked as reading.
3. **Core → agents** (teagent, `core/agents`). Agents run in their own worktrees. Their changing tool calls go through consent cards (`Consent.ask`), unless the session's allow-list frees them (`Sessions.Command_line`: plain words only). Their diffs land in the review queue, and only a person holding the Rule right settles it (`Team.Desk.rule`, through `/ws`).
4. **Core → shell** (the display channel and the log). The core sends widget trees as data. The shell builds the DOM through Elm (Dartea), which never parses HTML. Links leave the page only as `http(s):` or `mailto:`, with `rel=noopener noreferrer`.
5. **Folder → core.** Everything a folder brings is data until the owner trusts it (`core/trust`).
6. **Core → git and ssh** (`integrations/git.ml`, `core/node`). Commands are argument vectors. Names that start with `-` are refused, and remotes must be known ones. The values the remote shell reads are parsed types (`Remote_home`, `Remote_variable`).
7. **Daemon ↔ CLI** (`core/node/daemon.ml`). A Unix socket in a 0700 folder of this user; the folder is checked with `lstat`.
8. **Widget → commands** (`core/widgets/terminal_call.ml`, `core/contained`, `core/project_commands`, D111, D112).
   - A widget's one-shot terminal command (`run_command`, `run_task`, `pty_run`) and its typed project commands run
     `Contained`, as agents' shell does: an APFS clone of the project (with `.teaide` pruned), Seatbelt with writes
     only into the clone and its scratch, no network, and the real root and secrets unreadable.
   - A call that only reads keeps nothing it wrote. A changing call's writes become the widget's diff, which reaches
     the project only when a person accepts it.
   - A widget cannot start a long-lived process or type into a terminal (`start_process`, `pty_open`, `pty_write` are
     refused).
   - A raw script's reach comes from parsing it (`Shell_reach`): anything it does not follow is a change. A typed
     command's reach is its declaration in `.teaide/commands.json`, which no agent, widget or contained run can write.
   - An agent may propose a declaration (D112 amended 2026-12-21). The core writes it, and only on the person's yes to
     a card that shows the program, its arguments, its choices, its input, its reach and the whole entry; it never
     replaces a declared command. Every run of it is still contained and asked.

## STRIDE by component

| Component | Spoofing | Tampering | Repudiation | Information disclosure | Denial of service | Elevation of privilege |
| --- | --- | --- | --- | --- | --- | --- |
| Server (`/ws`, static files) | Launch token (256 bits, constant-time compare), invite codes (hashed), Origin and Host checks | Commands parsed by the generated protocol; paths parsed into `Workspace.Path.t` | Commands that change things are journaled with the person (`goal.asked`, `review.ruled`, `consent.answered`) | Private state (`.git`, `.teaide/` except its settings) refused; `Referrer-Policy: no-referrer` | 32 MB frame cap; file server reads regular files only | Rights per command; `/pty/*` and machine-level sources need Steer |
| Team (`core/team`) | Fresh handle for every invite and new SSO person; SSO: state, nonce, PKCE S256, HS256 only, `iss`/`aud`/`exp`, `email_verified` | Invite book written with temp + rename at 0600 | `invite.issued`, `invite.revoked`, `member.signed_in`, `member.departed` | Digests only on disk | — | Approver-only invites; SCIM bearer in the vault |
| Collaboration feed (`core/collab`) | Person from the door | Feed messages parsed and checked by `door.may` | Comments in the log | Guests see the log (by design) | 32 MB frames | Same rights as `/ws` |
| Integration hub | — | `integrations.json` honoured only in a trusted folder | `integration.call` spans | Sources only read; machine integrations need Steer | — | Changing tools need consent for agents and widgets (`Consent.ask`), except a Steer holder's own input in a widget of a pack TeaIDE ships, which runs as them (`Consent.answerer`, D103); the person's config folder holds LLM-written widgets, so its widgets still ask for every change. A widget's commands run Contained (boundary 8), and "Always" binds only to a typed command's declared shape, never to raw shell (D111, D112) |
| Workspace file server (`integrations/files.ml`) | — | Every path resolved under the real root; temp files `O_EXCL` | — | Vault and `.git` refused | — | `.git/config` (fsmonitor) unreachable |
| Agents and sessions | — | Diffs only through the queue | Every step journaled | Agent tools: `.teaide` withheld but rules, threads, workspace, brief (R-T140) | Budgets, watchdog | Allow-list: plain words that match exactly |
| Layers and widgets | Proposal path re-checked at accept | `.elm` only, inside layer folders | `layer.proposed` / `layer.accepted` | — | teagent fuel and space (R-T141) | Calls ceiled by the imports (R-T141) |
| Daemon and CLI | Socket in a 0700 folder; `lstat` | Remote home and variables are parsed types | `daemon.log` | Launch URLs in 0600 files | — | `node.*` sources need Steer |
| Phones and push | Cookie, 40-bit single-use codes, lockout | — | `device.paired` / `device.revoked` | Cookie `HttpOnly`, `SameSite=Strict` | — | No terminals over LAN; only the computer trusts a folder |

## Existing mitigations, by file

- `core/listener/listener.ml`: `Token` (constant-time); `Upgrade.admit` (Origin, credential); `addressed` (Host); `Frame.read` (size cap); `serve_file` (no `.` or `..`, regular files only, `Referrer-Policy`); `personal` (owner-only commands: pairing, trust); the pty route (Steer, loopback only).
- `core/team/right.ml`, `permit.ml`: the role matrix, with each command's right (`needed`), and permits as evidence.
- `core/team/door.ml`, `invite.ml`, `sso.ml`: invites (hashed, expiring, revocable; revoking ends their sockets), fresh handles, SSO verification.
- `core/trust/trust.ml`: workspace trust.
- `core/workspace/workspace.ml`, `integrations/files.ml`: path parsing (realpath, root prefix, private state, case), and temp files opened with `O_EXCL`.
- `core/integration/hub.ml`: `admitted` (trust), `fetch` (reading tools only), `answer` (OAuth `open` only for https).
- `core/sessions/command_line.ml`: the allow-list grammar.
- `core/contained/contained.ml`, `core/widgets/terminal_call.ml`: widget commands in a sealed clone; reads drop their writes, changes are staged as the widget's diff.
- `core/reach/shell_reach.ml`: a script parsed for what it writes; anything it does not follow is a change.
- `core/project_commands/project_command.ml`: typed commands; arguments checked against the declaration, each argv element quoted by the core, a word never a flag, the input on stdin; consent keyed by the declared shape.
- `core/layers/proposal.ml`: where an accepted layer may be written.
- `core/node/remote_home.ml`, `remote_variable.ml`, `home.ml`: remote shell values, and the run folder.
- `core/chat/redaction.ml`: secret-shaped values held back from shared threads.
- `shell/src/Markdown.elm`, `shell/src/Widget.elm`: link schemes.

## What stays open

These are accepted risks with their reasons. The red-team log has the full list.

- A builder's `tool.call` runs changing tools without a consent card. The role is documented as "start goals, steer agents, call tools" (`docs/collaboration.md`); give it only to people you would let run things on your machine.
- A paired phone holds the owner's review rights, and over `TEAIDE_LAN` its cookie travels in plain HTTP. Prefer `TEAIDE_ORIGIN` (HTTPS).
- With the file store, secrets live under the project's `.teaide/` (git-ignored by `.teaide/.gitignore` and refused by every file tool). Moving them to `$TEAIDE_HOME` is a follow-up.
- An agent's `terminal.run_command` through the integration hub still runs `/bin/sh -c` in its worktree with the person's rights. It is gated by a consent card, never by Always, and by the session's allow-list. An agent's own `shell` runs Contained.
- A widget's diff is held in memory: when the core restarts before the person answers, the change is lost. It is never applied unasked.
- A `reads` command keeps nothing it wrote, so a build a widget starts (`dune build`) only builds in the clone.
- teagent and Dartea items are filed in the private request log: R-T175, R-D120 and R-D121 (R-T140 to R-T142 are done).
