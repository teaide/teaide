# teagent as TeaIDE's kernel

Design, proposed 2026-12-02. Built so far: K1 (2026-12-02), K2, K2b and K6 (2026-12-04), and apps' servers, mounts and fetch (2026-12-04), on teagent 1630702 (vendored 2026-12-05), ABI 6 (R-T12 to R-T14, R-T140 to R-T142, R-T160, R-T163 to R-T175, R-T177 to R-T183; see the private request log).

This note changes one line of `docs/os.md` §1: the kernel is teagent, not TeaIDE's core. TeaIDE becomes the compositor plus a set of servers. It continues teagent's `docs/micro-os.md` (in ~/Home/rune), which already turned teagent's call table into an OS value. Here that value becomes a capability system, built the way current small kernels are built.

## 0. Summary

- Every effect in TeaIDE goes through teagent: a file write, a process, a network request, a model turn, an integration call, a git operation, a layer write. It does not matter who causes it: an agent, the widget maker, a widget, a layer, the person, or an outside agent over MCP or ACP.
- teagent keeps the trusted core small: the interpreter, a handle table, jobs, channels, quotas and the journal. File systems, git, models, integrations, the toolchain and the UI are servers outside the kernel, reached over typed channels.
- A program has no ambient authority. It acts only through the handles it was given, and every handle it passes on can only be narrower.
- The hot path (keystrokes, drags, PTY bytes, frames) never enters the kernel. Only effects do.

## 1. What small kernels agree on, and where teagent stands

| Principle | Where it comes from | teagent today | teagent as the kernel |
| --- | --- | --- | --- |
| A small trusted core; drivers and services run outside it | seL4, Zircon, Hubris, Redox | The interpreter and handlers, about 3,500 lines; tools are built in | Kernel = interpreter, handle table, jobs, channels, quotas, journal. fs, git, model, integrations, shell and ui are servers |
| Capabilities, no ambient authority | seL4 caps, Zircon handles with rights | The OS value lists the call names, mounts and hosts. A program may use any listed call on any path inside the mounts | A program holds handles (`Handle Fs { read }`). A call takes a handle. `duplicate` can only drop rights |
| Jobs: a tree of processes with policy, budget and kill | Zircon jobs | `spawn` narrows the OS. Goals and agents exist only in TeaIDE | Job = quota + policy + namespace. Killing a job kills its subtree and settles it in the journal |
| IPC over typed channels | Zircon channels and FIDL, seL4 endpoints, Hubris IPC with leases | None between sessions | Channels whose protocol is a Dartea type; ports for waiting on several channels. Steering a running session (R-T12) is a write into its channel |
| A namespace per process; capability routing in manifests | Plan 9, Fuchsia components (use / offer / expose), Redox schemes | Mounts only | Per process: `/project` read-only, `/layer` read-write, `model:`, `git:`, `slack:`. Packs declare what they use, and the parent offers it |
| Resources as quotas, donated per request | Genode session quotas, seL4 untyped memory | One budget per session | Tokens, seconds, shells and bytes are quotas held by a job. A server charges the caller's quota, never its own |
| Supervision and restart | Hubris supervisor, Erlang | None; a failed integration breaks the shell (D61) | Servers restart from their last good state. A failure reaches the parent as a value |
| A static image, checked before boot | Hubris `app.toml`, MirageOS | The OS value typechecks; `Os.image` gives a hash | The same, plus routing: a process that uses something nobody offers does not boot |
| Deterministic record and replay | rr, Temporal | Session log, `--replay`, `--resume` | One journal for every process, people included. Eval (Q2) replays anything |
| Preemption | every kernel | None (R-T30) | Preemption by step count, so one runaway program cannot hold the core |

## 2. The kernel's objects and calls

Objects: `Process`, `Job`, `Handle` (an object plus rights), `Channel`, `Port`, `Namespace`, `Quota`, `Journal`.

Calls. Everything else is a server protocol on a channel.

- `spawn : Job -> Namespace -> Program -> Task Never Process` and `kill : Job -> Task Never ()`, plus `wait`.
- `duplicate : Handle o r -> Rights r' -> Task Never (Handle o r')`, where `r'` is at most `r`. Also `close`.
- `channel : Protocol p -> Task Never (End p, End (Dual p))`, `send`, `receive` and `wait_any : Port -> …`.
- `donate : Quota -> Amount -> Handle s r -> Task Never ()`: give a server part of your quota for one request.
- `mark` and `undo`: name a point in the journal, and put the world back to it.

## 3. Servers TeaIDE provides

| Server | Protocol, briefly | Replaces today |
| --- | --- | --- |
| fs | read, write, list, watch over a mount (overlay, layer, scratch, hidden) | `Out_channel` writes in maker, studio, layers, layout, trust, host |
| git | status, diff, worktree, commit, branch | `create_process "git"` in chat/home, converse, worktree, workspace, trust |
| model | `turn {messages, model} -> reply + usage`; charges the caller's token quota | `Llm.` calls in maker, studio, agents and model; `claude -p` in model.ml |
| integrations | the hub; each integration is a server; secrets stay inside the server and are granted as handles | `integration/hub.ml` spawning servers and holding env (D61) |
| shell | runs a command for a session's base and overlay (R-T36) | teagent's built-in contained shell, so toolchains can live elsewhere |
| ui | summon, show, layout, consent cards, questions to the person | `core/commands`'s `elsewhere` callbacks and the router |
| pty, lsp, dap | start, stop, resize. Byte streams have their own channels and are not journaled byte by byte | direct process ownership in core |

Consent is the ui server asking the person. A process that waits on it is blocked on a channel, so it can be killed like any other.

## 4. What runs as a process

- **The person.** A root job per person and device. Each UI command is a small program, or a single call on a handle the session holds. That gives people undo and replay for free.
- **Agents, the planner and the router.** The router is one process that reads the input channel and spawns the right program. It is the only place that decides routing (D62).
- **The widget maker and the critic.** The namespace is `/layer` read-write, `/project` read-only, the model with a quota, and `design.shot`. Writing into the project's `widgets/` folder is impossible by construction (D1, D58). A hang or Stop is a job kill (D55, D56).
- **Widgets and layers.** Live programs (R-T33) in the same process table, so the Activity Monitor from `os.md` §5.3 reads them from the kernel.
- **Outside agents.** Claude Code, Codex or Gemini CLI over MCP or ACP get a process whose namespace TeaIDE chooses (Q3). Its untyped calls are the POSIX-like layer that `micro-os.md` describes.
- **Us.** `teagent attach <session>` (CLI or MCP) gets a process in a running TeaIDE, with the namespace the person grants. Development, e2e and eval drive TeaIDE through the same calls as everything else.

## 5. What this closes on the list

- D1, D55, D56, D58: the maker as a process with a namespace and a job.
- D61: integrations as supervised servers that hold their own secrets.
- D62: one router process.
- Q2: one journal covers every process, so a replay or eval sees the maker and the critic too.
- Q3: outside agents as processes.
- Q4: real usage per model turn, charged to a quota.

## 6. The hot path stays out

Keystrokes, drags, scrolls, PTY bytes, LSP traffic and display frames do not cross the kernel. Only their effects do: a save, a run, a kill. Budget: a kernel call adds under 50 µs at the median, measured by a bench in teagent.

## 7. Order

### teagent (R-T163 to R-T169 in the private request log, together with R-T12, R-T13, R-T14, R-T30, R-T36 and R-T160)

1. **R-T163, handles with rights.** The OS value grants handles; calls take handles; `duplicate` narrows. Today's call-list OS maps onto ambient handles, so nothing breaks.
2. **R-T164, jobs.** A tree with a quota and a policy per job. Killing a job kills its subtree, and the journal settles it.
3. **R-T165, typed channels and ports** between processes. This covers R-T12.
4. **R-T166, host servers.** The host implements a protocol in OCaml, and it shows up in Dartea as a typed module. This generalizes R-T36 (the shell) and the model as a call.
5. **R-T167, donated quotas.** A server charges the caller's job.
6. **R-T168, namespaces per process** (mounts and schemes), narrowed on `spawn`, routed by manifest.
7. **R-T169, supervision.** A restart policy per server, and failure as a value to the parent.

All seven are built in teagent bac778a (ABI 6), with R-T12, R-T13 and R-T14; there are no ports yet (`receive` waits on one end), routing by manifest is not built, and the APIs are still ambient. R-T30 and R-T36 wait. R-T160 (images), R-T140 (withheld paths), R-T141 (space and manifest ceilings) and R-T142 (steered questions) are built in teagent `5030523`; attaching to a running kernel (K6, `b48c06c`), the measured turn estimate with cache reads at a tenth (`ba253c6`) and canvas shaders checked by Dartea (R-T174, `74826b7`) in `74826b7`, vendored in TeaIDE. Agents' session programs still have no space limit (R-T175).

### TeaIDE (K0 to K6)

- **K0.** A coverage test: no `Out_channel`, `create_process`, `Lwt_process` or `Llm.` outside `core/servers/`. It starts by listing today's violations; the list may only shrink.
- **K1.** The maker and the critic as teagent sessions with a narrowed OS. This can start before R-T163, on today's `Os.mounting` and `Os.only`. **Done 2026-12-02; on ABI 6 since 2026-12-04:** the maker writes its programs itself (`Session.solve ~author`, R-T170), with no fake model, no 8-program cap and no cap on its effort. Its OS is the project's with one handle, `layer : Handle Fs { read, write }`, on the folder it writes into, and no plain call: the person's widgets folder is bound as the root `/layer`, the shared widgets are a folder of the project, and teagent makes the folder on the first commit (R-T171). The shot store is granted the same way.
- **K2.** The model server: planner, critic and maker turns are metered and stoppable. **Done 2026-12-04.** Each goal is a teagent job whose token quota is its budget. Every model turn of the goal (the planner, the parts, the layer agent, the arranger, the maker and its critic) goes through `Server.Model.served` over `Model.turn` (`Servers.Meter`): held against the job before it starts, cut to what is left, charged what it used, and journaled in `.teaide/log/goals/<goal>.jsonl`. The goal's `budget.tick`s are those turns' counts, per turn; the job charges a token read from the provider's cache as a tenth (teagent `ba253c6`), and so does every budget TeaIDE shows. Stop kills the job, which ends a turn blocked on the model; a turn that cannot hold its estimate ends the job with `Spent Tokens`, which ends the goal over budget, as before, with "Raise budget and continue". `TEAIDE_REPLAY_GOALS` names a folder of such journals: their turns are then answered from them without the model. K2b closed what K2 left outside, see below and `docs/decisions.md`.
- **K2b.** Every model turn and agent session under a job. **Done 2026-12-04.** A question runs its session with `Session.within` under a job of its own (the session budget as its token quota, journaled in `.teaide/log/questions/<question>.jsonl`; spent, it fails as stopped by the budget). The `design.critique` tool's critic charges the calling agent's job inside a goal, and a bounded job of its own (journaled in `.teaide/log/reviews/<shot>.jsonl`) when the person calls it. Each agent of a goal (planner, part, layer agent, maker, arranger) gets a child job of the goal's job per attempt; its turns and the critic's hold and charge there. Since teagent 18daad4 (R-T173) the agent's child job is a true child in its own worktree: its OS is the goal's moved there with `Os.moved` and narrowed to the agent's calls, and its session runs under a child of it, so interpreter steps and shell commands are charged to the goal's job as they happen. The goal's OS offers every call, the usable APIs and the `steer` end, so each agent's OS fits inside it. Stop on an agent kills its session's job at once and then its child job; Stop on the goal kills the goal's job and with it every child and session. The maker keeps `Session.solve`, stopped by its job's end, with its steps not charged: its OS binds the person's widgets folder as the root `/layer`, which no child of the goal's job may bind and `Os.moved` does not move into. A Stop or Retry of one agent during its model turn gives back what that turn held (R-T172, teagent c85102b).
- **K3.** The integrations hub as supervised servers (D61, done properly).
- **K4.** The person's commands as calls in the one journal. `core/commands` shrinks to the router.
- **K5.** git, worktree, and layer, layout and trust writes through servers.
- **K6.** `teagent attach` from outside, for us and for Q3. **Done 2026-12-04**, on teagent 74826b7 (`Attach`, named and numbered jobs, `Job.seen`, `Job.watching`). The core holds one root job, `teaide` (`Servers.Core`), whose OS is the widest any of its work narrows: the project, the hub's APIs and the `steer` end. Each goal's, question's and person's review's job is a child of it, named for what it runs (`goal g12`, `agent a15, part, round 1` and its `…, session`, `agent a16, widget: <title>`, `question k20`, `review <shot>`). `Attach.served` serves the root at `PROJECT/.teaide/kernel.sock` (or `teaide-<digest>.sock` in the runtime folder when that path is too long), owner-only, so `teagent --attach SOCKET jobs | follow N | kill N` lists, follows and kills them (`docs/dev.md`). A goal killed from outside ends as stopped by the person. What is left: an integration that comes up later widens the APIs past the root's OS; the core then makes a new root and serves it at the same socket, so the old root's jobs drop out of the tree (and its listening socket stays open until the core exits). The maker's own session (`Session.solve`, bound to `/layer`) is not under the root.

### What teagent ABI 6 opens for TeaIDE

Vendored 2026-12-04 (`docs/decisions.md`). None of these is built in TeaIDE yet; each is now a TeaIDE change, not a teagent one.

- **The wheel through channels** (`docs/collaboration.md`, a shared wheel; R-T12). The core opens a hosted channel per running agent session, `End { channel = Hosted { name = "steer"; protocol = "String" }; side }`, grants one end to the session's OS with `Os.granting`, and wraps the agent's handler in `Handler.channelled` (without it, `send` and `receive` are `Denied`). An interjection from whoever holds the steer right is `Kernel.Channels.sent` into the other end; the agent's program receives it, and the journal logs it as the call's result, so a replay sees the same interjection. Handing the wheel is handing the steer right, not a new channel. `agents.tell` and heartbeats are the same write.
- **Sharing as a carried handle** (`docs/collaboration.md`, what can be shared). A grant to another person's running session is a message on such a channel that carries a handle: `Kernel.Channels.sent channels end (Value.carried ~name handle)` gives the session that handle under its next number, with no more rights than the giver's copy, live and in replay. A folder, a layer or a server (the model, the person, fetch) moves this way. What is open: a carried handle on a root reaches files only where the receiving session binds that root, and there is no revocation tree yet (`close` and ports are not built).
- **Fork in the review room** (`docs/collaboration.md`, fork; R-T13). `Session.forked log ~replies:n` cuts an agent's journal after its n-th model reply; `Session.solve ~resumed:fork` in a second worktree replays up to there and asks the model with the history the first run had, so two attempts at one change sit side by side in the review room. A fork past a `committed` event needs that commit in its worktree.
- **Resume after a restart** (R-T14). `Session.solve ~resumed:log` replaces the restart of a goal's agents from `world.recorded`: what `on` gets is only what follows the log, so the agent's journal is appended to, not rewritten.
- **Supervision and donations** (R-T169, R-T167). A session whose world raises ends with `Crashed`; TeaIDE already shows it as `run_broke` with teagent's reason. `Handler.supervised` is how K3 puts each integration behind a restart policy, and `Job.donated` is how a server such as the critic will charge a turn to its caller.

## 8. Open questions

- Is the OS value still written by hand, or is it derived from pack manifests plus the person's grants? The recommendation is manifests plus grants, with the value as the compiled form.
- How large can a namespace get before the typechecking at boot shows up? A bench is needed.
- Do the person's own UI commands need consent cards at all, or does a person's handle carry consent? The recommendation: their own actions do not ask, except irreversible ones.
