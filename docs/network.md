# The network

Design, 2026-11-21. A proposal for the author: nothing here is built, and each choice that the spec leaves open is listed again in section 15. Places where this document meets `docs/os.md` (written in parallel, not seen while writing this) are marked **Align with os.md**: there the local kernel's own definitions win, and this document only adds what crosses a node boundary.

## 0. In one page

Everyone lives in the network on their own and not alone at once. Each person has a **personal space**: their devices, their processes, their journals and their keys. It is private and works offline at full power. A person also **joins spaces**: a team, an org, a space shared with another company. There they see each other, their agents, the review queue, threads and packs. Their agents and watching widgets keep living with the laptop closed.

The same OCaml core runs everywhere as a **node**. A node can be a laptop, a person's own server, an org's server or our hosted fabric. What it does is a set of services switched on per node, not a different program.

Computation is **interpreted processes, not machines**. Widgets, workspace programs and watchers are Dartea Elm programs. Agents are teagent programs. They are pure, and their only effects are capability-checked calls through the kernel. So one node multiplexes thousands of processes from many people and orgs in one runtime, as BEAM does with Erlang processes. The interpreter is the sandbox: there is no ambient authority, every process has a budget of steps, heap and depth, and a misbehaving process is killed at its next yield without touching its neighbours. There are no VMs, microVMs or containers per user, and we never sell machines. A "personal twin" is not a box: it is your processes living on a fabric node.

What cannot be interpreted is native toolchains: compilers, test runners, language servers. They run under OS-level confinement (Seatbelt on macOS; bubblewrap with Landlock and seccomp on Linux, which teagent already has). They run on a node the code's owner chooses (their laptop, their own server or their CI), never on the shared fabric.

| Decision | Choice | Precedent |
| --- | --- | --- |
| Unit of computation | An interpreted process: code by hash, a journal, capabilities, a budget | Erlang processes, E vats, Unison Cloud |
| Isolation | No ambient authority, plus fuel, heap and depth limits per process, plus capabilities; preemption at step boundaries | BEAM reductions, EVM gas, wasm fuel; Workers isolates as the contrast |
| Unit of replication | Signed events with global ids in per-space logs | Automerge changes, Matrix events, AT repos |
| Ordering | Commutative events merge anywhere; sequenced events take effect at the position the space's one **authority** gives them | Figma's server per document, Durable Objects, CRDTs (Shapiro et al.) |
| Topology | One authority per space, hub and spoke per org; federation later through capabilities between authorities | AT Protocol PDS and relay, Durable Objects; Matrix as what to avoid |
| Shared programs | Replicate messages, not state, between nodes; send view trees to browsers | Croquet's reflector; spec section 10 |
| Durability and migration | Re-spawn from code hash, snapshot and journal by replay; never ship memory images | Temporal, teagent `--replay`/`--resume` |
| Single owner of effects | A lease per process with a fencing term | Chubby leases; Kleppmann's fencing tokens |
| Authority across nodes | Object capabilities: live references in CapTP sessions, macaroons at rest, a revoker per grant | E, Spritely Goblins and OCapN, macaroons (Fly.io, LND) |
| Names | `teaide://` URIs that designate and never authorize; petnames for people | AT URIs, Plan 9 name spaces, petname systems |
| Code moves by hash | BLAKE2b-256 of a canonical bundle, as teagent's OS image already is | Nix, IPFS, Unison |
| Native tools | Content-addressed actions on a toolchain host under OS confinement | Bazel Remote Execution API, teagent's contained shell |
| What we sell | Living processes: resident process-hours, fuel, storage, relay | Durable Objects' GB-seconds; never machine-hours |

## 1. Principles

- **Interpreters, not machines.** The fabric runs only interpreted programs whose effects pass the kernel. Anything native runs on a node its owner controls, under OS confinement. This is the user's constraint, and also why the economics work (section 13).
- **Local first.** A laptop alone has the whole product: agents, widgets, review, threads. The network adds liveness and company. Ownership stays with you (Ink & Switch, "Local-first software", 2019).
- **One binary.** The laptop, a home node, an org relay and a fabric node are the same core with different services switched on. The relay and the cloud runtime are separate services, as `docs/business.md` asks, but not separate code.
- **The log is the truth.** UI state is a fold of the log (spec section 3). Replicas converge because they fold the same events. Order is set by one host per space (spec section 10).
- **Names are not authority.** A URI says *which* object; only a capability says *what you may do* with it. There are no ambient rights across nodes and no access lists to confuse a deputy (Hardy, 1988).
- **People approve.** Irreversible and Egress effects, merges and any grant that widens rights wait for a person: a consent card, the review queue, or an org policy written in advance. Consent is never transferred between people (spec section 10).
- **Mature patterns, permissive licences.** Every precedent below is cited. We take ideas and specifications. Code is taken only under MIT, BSD, ISC or Apache-2.0 (spec section 2).

## 2. Vocabulary

| Word | Meaning |
| --- | --- |
| Node | A running core with an identity key and a set of services. |
| Fabric | All nodes that host processes. Anyone can run part of it; we run a hosted part. |
| Space | A replicated log with members, one authority and its objects: personal, team, org or shared. |
| Authority | The one node that orders a space's sequenced events, stores the space of record and hosts its capabilities. |
| Replica | A node or device that holds a copy of a space. Replicas are partial: you only hold the spaces you are in. |
| Process | An interpreted program with a code hash, a journal, capabilities and a budget: an agent session, a widget, the workspace program or a watcher. **Align with os.md:** the process table. |
| Home node | The node that holds your personal space when your laptop sleeps, on your own server or on the hosted fabric. This is the "personal twin". |
| Placement | Where a process prefers to live: following you, always on, or local only. |
| Lease | The right to run a process and perform its effects, held by one node at a time and numbered by a term. |
| Capability | An unforgeable, revocable, attenuable reference that designates an object and authorizes operations on it. |
| Toolchain host | A node service that runs native commands for its operator's code under OS confinement. |

## 3. Nodes

### 3.1 One binary, four services

| Service | What it does | Typical nodes |
| --- | --- | --- |
| Processes | Hosts interpreted processes within a quota; schedules, meters, supervises, hibernates them | Every node |
| Authority | Orders, stores and serves the spaces placed on it; holds their capability tables and presence | Laptop (personal space, while alone), home node, org relay |
| Toolchains | Runs native commands for its operator's code under Seatbelt or bubblewrap | Laptop, a person's or org's own server, never the hosted fabric |
| Relay | Stores and forwards sealed events of end-to-end spaces it cannot read | Hosted fabric, org relay |

### 3.2 Node shapes

| Shape | Operator | Services | Holds | When offline |
| --- | --- | --- | --- | --- |
| Laptop | The person | Processes, Toolchains, Authority of the personal space when there is no home node | The personal space, replicas of the person's spaces, worktrees | Everything local works; sequenced events of shared spaces wait as pending |
| Home node ("twin") | The person on their own server (free), or a tenant on the hosted fabric (paid) | Processes, Authority of the personal space; Toolchains only on the person's own server | The personal space of record, the person's journals and snapshots, the vault of secrets for always-on processes | Your devices keep working; they sync when it is back |
| Team or org node | The org on its own servers (enterprise), or us | Authority of team and org spaces, Processes for shared programs, Relay | Team and org spaces: review queue, threads, packs, work objects, presence, the org's capability tables and policy | Members work on local replicas; review decisions and merges wait as pending |
| Build node | The person or the org | Toolchains | Bare repositories, toolchain caches, an action cache | Agents fall back to another toolchain host or wait |

"Ephemeral sandboxes for agent work" from the brief become two things, neither of them a machine. An ephemeral **child process** is a teagent `spawn` with a narrower OS on any fabric node. An ephemeral **confined directory** on a toolchain host is an APFS clone or reflink copy with the agent's overlay applied, deleted after the action.

### 3.3 What is replicated where

| Object | Store of record | Replicas | On the hosted fabric |
| --- | --- | --- | --- |
| Personal space log: your layouts, viewer settings, cursors, schedules, personal threads | Home node, else the laptop | All your devices | Only if your home node is hosted; readable by it unless the space is end-to-end |
| Process journals and snapshots | The personal or team space the process belongs to | The node holding its lease, and the authority | As above |
| Team and org space logs: review queue, threads, comments, packs catalog, work objects | Org relay | Members' devices and home nodes, partially (the objects they follow) | If the org uses our relay |
| Yjs documents | The space's authority (`/collab/<doc>` as today) | Everyone in the room | As above |
| Repositories | The git remote (GitHub or another), as today | Laptops, build nodes, and home nodes as bare object stores | Bare objects only, for agents to read; nothing runs |
| Code bundles: widgets, packs, agent programs | Any node, by hash | Any node that runs them | Yes, verified by hash |
| Secrets: model keys, integration tokens | The person's vault (Keychain today), sealed to the nodes they trust | The node running a process that needs them, in memory | Only if you place an always-on process there and agree to it |
| Presence | Nowhere: ephemeral | The authority aggregates it, members see it | Yes, never logged |

### 3.4 Sketch

```ocaml
module Node : sig
  (** Who answers for a node; the price list reads only this. *)
  type operator =
    | Own of Person_id.t  (** A person's laptop or server. *)
    | Organization of Org_id.t  (** A server an organization runs itself. *)
    | Fabric of Region.t  (** A node of the hosted fabric. *)

  (** What a node offers; one binary, switched on per node. *)
  type service =
    | Processes of Quota.t  (** Hosts interpreted processes within this quota. *)
    | Authority  (** Orders, stores and serves the spaces placed on it. *)
    | Toolchains of Confinement.t  (** Runs native tools for its operator's code. *)
    | Relay  (** Stores and forwards sealed events it cannot read. *)

  type t = private {
    id : Node_id.t;
    key : Public_key.t;
    operator : operator;
    services : service * service list;
  }

  type refusal =
    | Toolchains_on_fabric  (** The hosted fabric never runs native code. *)
    | Not_operator  (** The certifying key does not belong to the operator named. *)

  val certify : Operator_key.t -> key:Public_key.t -> operator -> service * service list -> (t, [> `Node of refusal ]) result
end

module Confinement : sig
  (** How a toolchain host fences a native command. *)
  type t =
    | Seatbelt  (** macOS profile, deny by default, writes only in an APFS clone. *)
    | Bubblewrap of landlock  (** Linux namespaces and a seccomp filter. *)

  and landlock =
    | No_landlock  (** The kernel is older than 5.13. *)
    | Landlock of int  (** A second layer at this Landlock ABI. *)
end
```

`Toolchains` on a `Fabric` operator does not certify, so the rule "the fabric never runs native code" is checked once, where a node is made.

## 4. Processes on the fabric: the interpreter is the sandbox

### 4.1 What a process is

A process is four things that move between nodes as data:

1. **Code**, by hash: the compiled bundle of a widget, a workspace program, a watcher or an agent's programs (section 10.3).
2. **An image**: teagent's OS image hash covers the calls, mounts, boot layers, rules, drivers and limits (teagent `docs/abi.md`, section 4). A process never runs under a different image than the one its journal was written against.
3. **A journal**: every input it received (messages, task results, model replies, people's answers, ticks of time), in order (section 8).
4. **Capabilities and a budget**: what it may call and how much it may spend.

Four kinds exist today, as local things in the core. On the network they become one process table. **Align with os.md:** the process table and its kinds.

| Kind | Today | Effects |
| --- | --- | --- |
| Agent | A teagent `Session.solve` per part of a goal (`core/agents`) | teagent tools, integration calls through `Bridge`, `Person.ask`, the model |
| Widget | A teagent `Live.program` in the widget host | Integration calls, `listen.<source>` subscriptions |
| Workspace program | The person's layout, a `Live.program` (**align with os.md**) | Opening widgets and places; bus messages |
| Watcher | A program without a view (spec section 15, "a program without `view` is a daemon") | Subscriptions to integration feeds; `agents.start_goal` through a capability |

### 4.2 Isolation without machines

A process cannot touch anything except through calls the kernel answers. Three properties make this hold. They are the language's properties, not the host's:

- **No ambient authority.** Dartea has no FFI, no `eval` and no side effects. A program reaches the world only through `Task` values whose calls are in its call table, and a call outside the table does not compile (teagent `docs/micro-os.md`). A program cannot name a file, a socket or another process it was not given.
- **Budgets.** Each process has limits the interpreter enforces: steps per slice and in total (fuel), retained heap words, call depth, tokens and capability exercises. Exceeding one ends that process with a typed exit, never a hang of the node (spec section 8: "exceeding it is a widget error, not a core hang").
- **Capabilities.** Every effect is an exercise of a capability the process holds (section 9). Revoking it cuts the effect at the kernel, whatever the program does.

What still needs care in a shared runtime:

| Shared thing | Risk | Mitigation |
| --- | --- | --- |
| The OCaml heap and the major GC | A process that allocates heavily makes GC work for everyone | Charge allocation as fuel, cap retained heap, throttle a process whose allocation rate is far above its share; enterprises can have node pools of their own |
| Kernels (OCaml code behind calls: JSON, strings, integration clients) | A bug in a kernel is shared fate | OCaml is memory safe; every call runs behind an exception barrier (a crashed MCP server already becomes `Failed`); kernels are fuzzed with qcheck; a kernel's cost in steps grows with the bytes it touches |
| Time | Timing side channels between tenants | Programs have no clock; time arrives only as logged messages (section 7). Cloudflare Workers freeze `Date.now()` during execution for the same reason |
| Integration clients and sockets | One tenant exhausting connections | Per-payer connection pools and rate caveats on capabilities |

### 4.3 Scheduling and preemption

The interpreter today counts steps and raises `Budget_exhausted` when a budget runs out (`Interp.load ~budget:(Each n | Total n)`). A program runs to the end of its budget without letting anything else run. On a shared node that is not enough. Preemption is added in the interpreter, not in the OS:

- **Slices** (request R-T30). Every `slice` steps (say 100,000), the interpreter performs an OCaml 5 effect, `Yield`. The node's scheduler handles it by putting the continuation at the back of its run queue. OCaml 5 effect handlers make this a small change to a direct-style evaluator, with no rewrite into CPS (Sivaramakrishnan et al., PLDI 2021). Continuations are one-shot and never serialized: migration uses replay (section 8), not continuations.
- **Run queues per domain.** A node runs N domains, each with its own run queue of runnable processes. The Lwt loop keeps I/O and calls; slices run on the domains and hand finished calls back to Lwt. The exact bridge (a domain pool, as `lwt_domain` does) is chosen in phase N0 by measurement.
- **Calls block only their own process.** A process waiting on a call (an integration, the model, a person, a toolchain action) is off the run queue until the answer arrives. teagent already runs only the asking program's wait (`docs/session.md`).
- **Kernel costs** (request R-T31). A builtin's cost in steps grows with the bytes it touches, so a one-line `Json.decode` of 10 MB cannot hide inside one step. This is how EVM gas and wasm fuel price host functions.
- **Wall-clock guard.** At each yield the scheduler also checks how long the slice took. A slice that ran long because of an expensive kernel is charged and moved down in priority.

Precedents. BEAM preempts each Erlang process after a budget of reductions, a few thousand per slice. A process starts at about 327 words of memory, which is why one node holds millions (Erlang Efficiency Guide). Lua's count hooks, wasmtime's fuel and the EVM's gas meter interpreted code the same way. Cloudflare Workers are the contrast: thousands of V8 isolates per process with CPU limits per request. That is the closest density to ours, but it is isolation by the engine with a JIT, while ours is isolation by the language without one. We are slower per step and purer per effect (section 15 lists the risk).

### 4.4 Memory and hibernation

- **Allocation metering** (request R-T31). The interpreter counts the words it allocates per process (records, lists, closures, strings) and charges them as fuel.
- **A retained-heap cap.** After an update, when allocation since the last check passes a threshold, the scheduler measures the model's retained size (`Obj.reachable_words`). A model above its cap ends the process with `Exhausted Heap`. Sampling keeps the check amortised.
- **A depth cap.** The interpreter counts nested calls and stops at the process's depth with `Exhausted Depth` instead of overflowing the native stack.
- **Hibernation.** A process waiting only on subscriptions is written out as a snapshot (section 8.3) and leaves the heap. It is restored when one of its sources changes. An idle watcher then costs disk, not memory. Durable Objects hibernate idle WebSocket actors the same way.
- **Nobody watching, nothing drawn.** On a node with no viewer attached, `view` is never computed: only `update` runs. Drawing was the expensive part in the spike (21 ms median for 200 rows after R-T1), and it happens only where someone looks.
- **Admission control.** A node admits a process only if the sum of resident caps fits its memory times an overcommit factor, measured in N0.

### 4.5 Supervision and killing

Processes sit in a supervision tree, as in OTP: node → payer (person, team or org) → space → goal or widget group → process. Each supervisor has a strategy and an intensity. A crash restarts the process from its journal, so "let it crash" does not lose work: the restart replays to the last journaled input and goes on.

Killing never needs the process's cooperation. A process runs only between yields, for at most one slice. To kill it, the scheduler drops its continuation at the next yield, cancels its pending calls (Lwt cancellation, as `goal.stop` does today), journals the exit and tells its supervisor. Processes share no mutable state (values are immutable, and each process has its own handler state), so neighbours see nothing but a freed slot. Kill switches exist at every level: a process, a goal, every agent of a person, a space, a node (drain) and an org (section 9.5).

### 4.6 Sketch

```ocaml
module Process : sig
  type kind =
    | Agent of Protocol.agent_id  (** A teagent session. *)
    | Widget of Protocol.widget_id  (** A long-lived Live program with a view. *)
    | Workspace  (** The person's layout program. *)
    | Watcher of Watch_id.t  (** A program without a view that turns outside signals into goals. *)

  (** Where the process prefers to live. *)
  type placement =
    | Follow_me  (** On the person's active device; handed to their home node when it sleeps. *)
    | Always_on  (** On a fabric node; devices hold viewing replicas. *)
    | Local_only  (** Never leaves its device: it holds device-only capabilities. *)

  type state =
    | Running of Lease.t
    | Hibernating of Snapshot_id.t  (** Off the heap until one of its sources changes. *)
    | Handing_off of { from : Node_id.t; to_ : Node_id.t; head : Event_id.t }
    | Ended of Exit.t

  type t = private {
    id : Process_id.t;
    space : Space_id.t;
    kind : kind;
    code : Code_hash.t;
    image : Image_hash.t;  (** teagent's OS image: calls, mounts, boot layers, rules, limits. *)
    acting_for : Principal.t;
    payer : Payer.t;
    placement : placement;
    budget : Budget.t;
    state : state;
  }
end

module Limit : sig
  type t =
    | Unlimited
    | At_most of int
end

module Budget : sig
  (** What one process may consume; the interpreter or the kernel enforces every field. *)
  type t = private {
    slice : int;  (** Steps before the process yields its domain. *)
    steps : Limit.t;  (** Steps over its whole life: the fuel. *)
    heap : int;  (** Words its retained state may hold. *)
    depth : int;  (** Nested calls before it stops instead of overflowing. *)
    tokens : Limit.t;
    exercises : Limit.t;  (** Capability exercises. *)
  }

  type refusal = Above_ceiling of Ceiling.t

  val within : Ceiling.t -> t -> (t, [> `Budget of refusal ]) result
end

module Exit : sig
  type resource =
    | Steps
    | Heap
    | Depth
    | Tokens
    | Exercises

  type t =
    | Finished
    | Exhausted of resource
    | Killed of Principal.t
    | Crashed of string  (** The program failed, as [modBy 0] does; the interpreter's report. *)
    | Fenced of { term : int }  (** Another node holds the lease now; this run stopped. *)
    | Gave_up of { restarts : int }  (** Its supervisor reached the restart intensity. *)
end

module Slice : sig
  (** How one slice of a process ended. *)
  type outcome =
    | Yielded  (** Used its slice; back of its domain's run queue. *)
    | Waiting of Call_id.t  (** Blocked on a capability exercise until it is answered. *)
    | Settled of Value.t  (** The message was handled or the task ended. *)
    | Stopped of Exit.t
end

module Supervisor : sig
  type strategy =
    | One_for_one  (** Restart only the process that ended. *)
    | One_for_all  (** Restart every child, as a goal's agents that share a plan. *)
    | Rest_for_one  (** Restart the ended child and those started after it. *)

  type restart =
    | Permanent  (** Always restarted from its journal. *)
    | Transient  (** Restarted unless it finished. *)
    | Temporary  (** Never restarted. *)

  type intensity = private { restarts : int; seconds : int }
end
```

`Budget.within` only narrows, the way teagent's `Os.Kernel` only narrows an OS. A ceiling comes from the payer's quota and the org's policy, so a process cannot ask for more than its payer has.

### 4.7 What cannot be interpreted

Agents need native tools: `dune build`, `npm test`, `cargo`, compilers and language servers. They are native code with real file systems and processes, and no interpreter of ours will run them. This is stated plainly instead of hidden behind a sandbox product.

**Where they run.** On a **toolchain host** chosen by whoever owns the code:

| Host | When | Confinement |
| --- | --- | --- |
| The owner's laptop | While it is awake and online | teagent's contained shell: Seatbelt with an APFS clone on macOS, bubblewrap on Linux |
| The owner's own server, or an org build node | Always on; the overnight path for people who run one | bubblewrap with a seccomp filter, and Landlock as a second layer where the kernel has it (teagent `docs/research/sandboxing.md`) |
| CI through an integration | Always on; the path for everyone else | The CI provider's own runners: the agent pushes a branch, and the check results come back through the GitHub (or other) integration |
| The hosted fabric | Never | — |

**How a call reaches it.** An agent on the fabric holds a capability to a toolchain host instead of a local `shell`. Its `shell "dune test"` becomes an **action** (teagent's `shell` answered by the host, request R-T36): the commit the worktree starts from, the hash of the agent's staged overlay, the command, the pinned toolchain (compiler versions, lockfile hash) and limits. The host makes a confined clone at that commit, applies the overlay, runs the command and returns the output, the exit code and the files it wrote as staged changes. Writes come back as staged changes exactly as teagent's contained shell harvests them today. The action is content-addressed, so the same inputs return the cached result. This is the Bazel Remote Execution API's model (actions and an action cache keyed by digest), without its containers.

```ocaml
module Action : sig
  (** A native command as a content-addressed action: the same inputs give the cached outcome. *)
  type t = private {
    base : Git_sha.t;  (** The commit the worktree starts from. *)
    overlay : Overlay_hash.t;  (** The agent's staged edits on top. *)
    command : string;
    toolchain : Toolchain_hash.t;  (** Compiler versions and lockfiles, pinned. *)
    limits : Limits.t;
  }

  type outcome = private { out : string; code : int; staged : Change.t list }

  type refusal =
    | No_host  (** No toolchain host the owner trusts is reachable. *)
    | Base_unknown of Git_sha.t
    | Over_limits of Limits.exceeded

  val run : Cap.t -> t -> (outcome, [> `Action of refusal | `Cap of Cap.refusal ]) result Lwt.t
end
```

**What can move into interpreters over time.** Each row is something to evaluate, not a promise.

| Work | Feasible in-process | Notes |
| --- | --- | --- |
| Reading, grep, diff, edits on an overlay | Yes, today | teagent's tools; on the fabric over a git tree instead of a checkout (request R-T35) |
| Reading git objects, blame, log | Yes | A pure OCaml git reader (ocaml-git, MIT) over a bare object store |
| Type-checking Dartea | Yes, today | Our own compiler, already a library |
| Parsing and outlines | Likely | tree-sitter is C; an OCaml parser per language is a large effort; measure before deciding |
| Type-checking OCaml | Partly | `compiler-libs` and Merlin's library can type a file, but projects need dune rules and ppx executables, which are native |
| Type-checking TypeScript | To measure | `tsc --noEmit` inside an embedded JS interpreter with fuel (QuickJS has an interrupt handler). Expect it to be many times slower than V8; small projects only |
| Running tests, builds, language servers | No | Toolchain hosts |

## 5. Living together and alone at once

### 5.1 Spaces

| Space | Members | Authority | Default visibility |
| --- | --- | --- | --- |
| Personal | One person and their devices and home node | Home node, else the laptop | Private |
| Team | People of a team, with roles: builder, approver, member, viewer (`docs/business.md`) | The org relay | The team |
| Org | Everyone in the org | The org relay | The org |
| Shared | People from several orgs | One host org's relay, transferable | Members only |

A person is "on their own" in the personal space. Their agents, layouts, drafts, schedules, private threads and journals live there, and nothing leaves it unless they share it. They are "not alone" in the spaces they join, where presence, activity, review and threads are shared. The same person, the same agents and the same widgets exist in both. Sharing is moving or referencing an object into a space, an explicit and logged act.

### 5.2 Presence and activity

- **Presence** is ephemeral and never logged (spec section 10). It travels as awareness states, the same y-protocols encoding `/collab` uses today, on a presence channel per space. The space's authority stamps each state with the person behind the session, as the relay already does, so nobody shows up under another name.
- **Who is online and where:** avatars per space, each with the place, file or queue item.
- **Which agents run for whom:** the process table of a space lists its processes with `acting_for`. Personal agents are invisible to a team unless the person shares a read facet of their process table (section 9).
- **What changed while I was away:** a person keeps a cursor per space in their personal space, replicated to all their devices. This generalises today's `viewer.set seen {seq}` from a browser to a person. The digest is a fold of each space's events after the cursor: diffs waiting, threads with new replies, goals that ended, schedules that fired. A scheduled agent in the personal space may summarise it as a morning brief, using the person's read capabilities.

### 5.3 Feeds and subscriptions

A **feed** is a fold over the spaces a person is in, filtered by what they follow: a thread, a pull request, an agent, a widget, a whole space. Notifications today (`agents.notifications`) are already such a fold over one log. On the network they fold over several. A device subscribes to a space by syncing its log (section 6). Within a space it can ask for a partial replica of only the objects it follows, so a phone does not hold every keystroke of every room.

### 5.4 Invitations, joining, leaving

- **An invitation is a capability.** It is a sturdy reference to the space's "join" facet, with caveats: the role, an expiry, one use. A link carries it, as invite links do today. The 32-byte token that lives only in memory becomes a macaroon that survives a restart and can be revoked (section 9.2).
- **Joining** is a sequenced `member.joined` event. If the space's policy asks for an approver, the request waits in the queue like any decision. When an org connects SSO, joining the org space follows from the IdP, and SCIM deprovisioning revokes everything the person held.
- **Leaving** is `member.left`. The person's capabilities into the space are revoked by their revokers. An end-to-end space rotates its group key (MLS does this on remove, RFC 9420).
- **Guests today type into the owner's core with the owner's rights** (`docs/collaboration.md`). In the network every member is a principal with their own identity. Effects run on the node that holds the capability, so "invite only people you would let type in your terminal" stops being the rule.

### 5.5 Privacy by default

- New objects are born in the personal space.
- Sharing has three explicit forms: **move** (the object now belongs to the team space), **publish a copy** (a snapshot event in the team space), or **grant** (a capability to a live object that stays in the personal space).
- Each form is a logged event with its author, so the audit log shows who exposed what.
- Integration tokens never move with an object; they stay in the vault of whoever connected them.

## 6. Sync and state

### 6.1 The replication unit

The unit is a **signed event with a global id**, appended to its space's log. Threads are being built this way now, as grow-only events with globally unique ids and last-writer-wins metadata, synced over `/collab/feed`. The network generalises that to every event kind.

```ocaml
module Event_id : sig
  (** An event's global identity: its author and its place in that author's chain. *)
  type t = private { author : Replica_id.t; counter : int }

  val first : Replica_id.t -> t
  val next : t -> t
  val to_string : t -> string
  val of_string : string -> (t, [> `Event_id of string ]) result
end

module Ordering : sig
  (** How an event kind takes effect; fixed per kind in the protocol schema. *)
  type t =
    | Commutative  (** Folds to the same state in any causal order: grow-only sets, last-writer-wins fields. *)
    | Sequenced  (** Takes effect at the position the space's authority gives it; pending until then. *)
end

module Entry : sig
  (** Where an event stands in its space. *)
  type placement =
    | Unplaced  (** Authored and signed, not yet ordered by the authority. *)
    | Placed of { position : int; term : int }  (** Ordered at this position by the authority of that term. *)

  type t = private {
    id : Event_id.t;
    space : Space_id.t;
    deps : Event_id.t list;  (** The heads its author had seen. *)
    clock : Hlc.t;
    body : Protocol.body;
    signature : Signature.t;
    placement : placement;
  }

  type refusal =
    | Bad_signature
    | Not_a_member of Replica_id.t
    | Gap of Event_id.t  (** Its author's previous event is missing. *)
    | Malformed of Protocol.fault

  val authored : Chain.t -> Space_id.t -> deps:Event_id.t list -> Protocol.body -> Chain.t * t
  val received : Members.t -> Yojson.Safe.t -> (t, [> `Entry of refusal ]) result
end
```

- **Ids** are an author replica (a device or node key) and a counter in that author's chain. A replica never reuses a counter, so ids are globally unique with no coordination. If the threads work lands another unique id format first, the network adds `(author, counter)` as the sync position in one field. It does not become a second identity.
- **Today's `seq`** stays as the local position in a node's own file, so `log.since` and the shell's fold do not change.
- **Signatures** are by the authoring device's key (Ed25519), so an authority cannot forge a member's event. It can only order or withhold events, and a withheld event shows up as a gap in the author's chain.

### 6.2 Two orderings

Each event kind in `protocol/schema` declares its ordering. Generators already read the schema, so the shell knows which events to show as pending.

| Commutative: folds anywhere, merges offline | Sequenced: takes effect at its position |
| --- | --- |
| `comment.added`, thread replies, reactions | `diff.accepted`, `diff.returned`, `merge.resolve` |
| Thread metadata (title, labels, resolved) as last-writer-wins fields | `consent.answered`, `decision.answered`: first answer wins |
| `person.invited` profile fields | `member.joined`, `member.left`, role changes |
| A person's own layout messages (one writer) | `cap.granted`, `cap.revoked`, `policy.changed` |
| `agent.step`, `agent.touched`, `budget.tick` (one writer: the lease holder) | `process.handed_off`, lease terms |
| Work object fields edited by one person at a time (last-writer-wins) | Work object state transitions under rules ("only approvers close") |

Commutative events are folded as they arrive. A sequenced event authored offline shows as pending until the authority places it. If the authority places a competing event first, the fold says so ("Dana answered first"), as the queue does today on one node.

### 6.3 Causality and clocks

- **Causal delivery.** An event names the heads its author had seen (`deps`), as Automerge changes and git commits do. A replica applies an event only after its dependencies and the author's previous event.
- **State vectors.** Sync starts with each side's state vector: for every author, the gapless prefix of its chain. `Collab.State_vector` already computes exactly this for Yjs updates, and the log reuses the idea.
- **Hybrid logical clocks** (Kulkarni et al., 2014) stamp events. They order last-writer-wins fields across replicas whose wall clocks drift, with the replica id as the final tie-break. Clocks are never used for sequenced events; the authority's position is.

### 6.4 Partial replication

A node holds only the spaces it is in. Within a space, a device may hold only the objects it follows, plus the space's membership and capability events, which every replica needs to verify the rest. A home node holds its person's spaces in full. An org relay holds its org's spaces in full. No node holds a space it is not a member of, except a relay holding sealed events (section 6.9).

### 6.5 Offline and reconnecting

1. Offline, a device authors events into its own chain and folds them locally. Commutative effects are final for it. Sequenced ones show as pending.
2. On reconnect, it sends `Hello` with its state vector and the last position it knows. The authority answers with what is missing, in causal order, then the positions of everything placed since.
3. The device's own unplaced events go up. The authority verifies, places and broadcasts them. A sequenced event that lost its race is placed anyway and folds as "too late": the record of the attempt is kept.
4. Live events then flow both ways, and presence resumes.

This is the y-protocols sync handshake (step 1 with a state vector, step 2 with the missing updates) applied to logs, the same shape the relay already serves for Yjs.

### 6.6 Conflict semantics by object

| Object | Semantics |
| --- | --- |
| Threads and comments | Grow-only set of comments; last-writer-wins metadata by hybrid clock |
| Review decisions, consent answers, merges | Sequenced; first placed wins; later ones fold as too late |
| File contents | Git, as today: agents' diffs merge into the goal branch under a mutex, and conflicts become `merge.conflicted` in the queue. Live co-editing is Yjs |
| Process ownership | A lease per process (section 8.4): exactly one node performs its effects per term |
| A person's layout and viewer settings | One writer (the person); events from their devices are commutative per field |
| Work objects (issues, docs, boards) | Fields last-writer-wins; state transitions sequenced; long text in Yjs |
| Packs catalog | Code is content-addressed and never conflicts; "which version is approved" is sequenced |

### 6.7 Yjs rooms in the network

`/collab/<doc>` stays as it is. The relay never merges and only appends and forwards. On the network the room's authority is the space's authority, and other replicas fetch and push updates with the same y-websocket protocol between nodes. Room names gain the space: `file:<path>@<sha256>` within a space. Compaction is still missing (`docs/collaboration.md`, "not done yet"). The relay has no CRDT, so a compacted state has to come from a client that holds the document or from a Yjs implementation linked into the core (yrs, MIT). That choice is left to phase N2.

### 6.8 Storage and retention

- **Layout.** Per space, JSONL segments under `.teaide/spaces/<space>/log/`, the same discipline as `.teaide/log/events.jsonl` today: flushed per event, a torn last line cut on open, a corrupt complete line an error. Yjs logs stay under `.teaide/collab/`.
- **Snapshots of folds.** Periodically the authority writes the fold of a space at a position (queue, threads, members, capabilities). A new replica starts from the latest snapshot and the log after it, as Croquet's late joiners start from a model snapshot.
- **Retention.** Logs are append-only. Old segments may move to cold storage once a snapshot covers them, and the retention period is per space (an open question). Process journals are kept while their process can be replayed, and for the audit period after it ends.
- **Erasure.** Objects that may have to be erased (comments with personal data, for example) are encrypted under per-object keys. Erasure destroys the key (crypto-shredding), and the event stays as a tombstone. Append-only logs and erasure duties can then coexist.

### 6.9 Encryption

- **In transit.** Every link between nodes is TLS 1.3 (ocaml-tls, BSD-2), mutually authenticated by node keys. A node's identity is its key, as Syncthing device ids are hashes of their certificates. Browsers reach hosted nodes over HTTPS with passkeys (WebAuthn); local cores keep today's loopback-and-token rule.
- **At rest.** Each space has a data key, wrapped by the keys of its authority and its members' nodes (envelope encryption). On the hosted fabric the wrapping key is per org, in a KMS, and enterprises can bring their own.
- **End to end.** A space can be end-to-end: its group key is negotiated with MLS (RFC 9420) among members' trusted nodes, and its authority orders sealed events it cannot read. This has a hard consequence: **a process can only run where its data is readable.** Processes of an end-to-end space run only on members' own devices and self-hosted nodes. The hosted fabric can relay them but not host them. We do not offer confidential computing: it rests on hardware-isolated VMs or enclaves, outside our constraint.

### 6.10 Git is the free, slow layer

Code and the threads published next to it already replicate through git remotes, with no network of ours. That stays the free path for people who never connect a node. The network adds liveness (presence, live agents, the shared queue, review in seconds), not ownership.

## 7. Deterministic replication of Elm

### 7.1 Why it can work

`update : Msg -> Model -> (Model, Cmd Msg)` is pure, and the teagent interpreter is deterministic. The interpreter has no clock, no randomness and no I/O; a widget cannot even use `Time` today ("UNKNOWN KERNEL"). So the same code hash and image, fed the same message log, give the same model on every node. This is what spec section 10 relies on: "A shared canvas is synchronized not by state but by an ordered message log."

### 7.2 The Croquet model, mapped

Croquet runs the same "model" on every participant. Every input from a "view" is bounced off a **reflector**, which orders it and adds time ticks, and every model computes the same next state. Late joiners load a snapshot. Effects stay in the view (Croquet SDK tutorial, "Model, View, Reflector"; client library Apache-2.0).

| Croquet | TeaIDE |
| --- | --- |
| Reflector: orders events, emits ticks | The space's authority: places sequenced messages; time arrives as messages |
| Model: replicated, deterministic | The Live program's `init` and `update`, interpreted, same code hash and image everywhere |
| View: local, not replicated | `view` computed per node for its own viewers, sent to browsers as `widget.tree`/`widget.patch` |
| External I/O injected as events | Task results enter as journaled messages from the one node holding the process's lease |
| Snapshots for late joiners | Model snapshots with the image hash (request R-T33) |

### 7.3 Where it fits and where it does not

| Fits | Does not fit |
| --- | --- |
| Shared widgets with low message rates: a retro board, a release checklist, an incident panel | Effects: an integration call happens once, on the lease holder, and its result is a message for everyone else. Re-running effects on every replica would post to Slack N times |
| The workspace program across one person's devices: layout messages replay on laptop and phone, and each draws for its own screen | Time: a program never reads a clock; `Time.every` must be a subscription the host answers and journals |
| A shared canvas; camera and selection stay local, as spec section 10 allows | Randomness: a seed given as a message, never ambient |
| Viewing replicas of an always-on process on your devices | Model output (LLM replies): non-deterministic, journaled as results like any tool |
| Replay for audit, debugging, the timeline slider | High-rate text input: Yjs, not Elm messages |
| | Floating point in transcendental functions (`sin`, `exp`, `log`): libm results differ across platforms, so replicas can diverge (the Rapier engine documents the same problem for cross-platform determinism). Kernels must be bit-identical or such programs are not replicated (request R-T32) |
| | Version skew: replicas must run the same code hash under the same interpreter ABI; a node without that interpreter version cannot be a replica |

### 7.4 Requirements

- Every replica checks the code hash and the image before it folds a single message.
- Time and randomness are host-answered calls whose results are journaled. They are never kernels (request R-T32).
- Replicas compare a hash of the model at agreed positions (every K messages). A mismatch stops the diverging replica and re-seeds it from a snapshot. Croquet and deterministic physics engines detect divergence the same way.
- Messages that change shared state are sequenced. A person's local-only messages (scroll, hover) never leave their device.

### 7.5 Decision

- **Between nodes:** replicate messages for shared programs and the workspace program, when the conditions above hold.
- **To browsers:** send view trees, as today. A browser shell never runs interpreted code.
- **Everything else:** sync events (section 6). A program that fails the conditions (non-deterministic kernels, unknown interpreter) runs on one node, and other nodes receive its view tree. That is plain state sync, and it is the fallback, never an error.

## 8. Durable execution

### 8.1 A process is code plus a journal

teagent already treats a session as a pure function of its world. `--replay` answers every call from the log with no model and no disk and checks that the new events equal the logged ones. `--resume` replays and then goes on live (teagent README; `docs/abi.md`, section 3). This is durable execution in Temporal's sense: deterministic workflow code, an event history, replay on a new worker after a crash, and activities (our tool calls) whose results are recorded. Spelled out for the network:

- **A process survives any node restart** because its code is in the content store and its journal is in its space. Restarting means replaying the journal through the interpreter, answering every recorded call from the journal, until the end, then continuing live.
- **A process migrates the same way.** The target fetches the code by hash and the journal (plus the latest snapshot, if any), replays, takes the lease and continues. Memory images are never shipped. OCaml continuations are not serializable, and live migration of memory (CRIU, VM migration) is machine-level and node-specific. Replay is one mechanism for four needs: crash recovery, migration, audit and debugging.

### 8.2 What a journal holds

| Process | Journal |
| --- | --- |
| Agent | teagent's session log (ABI 2): `wrote`, `performed`, `staged`, `decided`, `held`, `exposed`, `committed`, `filled`, `answered`, `ended`; plus the core's own goal events |
| Widget, workspace program, watcher | The messages `update` received in order, including task results and source changes, with the code hash and image (request R-T33) |

### 8.3 Snapshots

- **Live programs** snapshot their model (a `Value.t` with the image hash) every K messages or on hibernation. Restoring is the snapshot plus the journal suffix.
- **Agent sessions** replay from their start, because a session is short and its replay answers model turns from the log without spending tokens. Long sessions need resume points, which is teagent's R-T14 ("a session's transcript and overlay as a value"). R-T14 moves from "nothing blocked" to blocking phase N1.

### 8.4 Handing off between the laptop and the home node

Exactly one node runs a process and performs its effects at a time. It holds the process's **lease**, issued by the authority of the process's space, with a **term** that grows with every new holder. Every journal entry and every effect carries the term. The authority refuses entries with a stale term, and a fresh lease confirmation is required before any `Irreversible` or `Egress` call. This is the fencing token pattern (Kleppmann, 2016) on top of leases (Burrows, Chubby, 2006).

```ocaml
module Lease : sig
  (** The right to run a process and perform its effects, numbered so a stale holder is refused. *)
  type t = private { process : Process_id.t; holder : Node_id.t; term : int; hold : hold }

  and hold =
    | Expiring of Hlc.t  (** Renewed by heartbeats; another node may take over after it. *)
    | Pinned  (** Kept until the same device lets go, or the person takes it over by hand. *)

  type refusal =
    | Held of { holder : Node_id.t; term : int }
    | Stale of { term : int; current : int }

  val take : Authority.t -> Process_id.t -> hold -> (t, [> `Lease of refusal ]) result Lwt.t
  val confirm : Authority.t -> t -> (t, [> `Lease of refusal ]) result Lwt.t
  val release : Authority.t -> t -> head:Event_id.t -> unit Lwt.t
end
```

**Closing the lid.** On the OS's sleep notification:

1. The laptop stops each `Follow_me` process at its next step boundary (between messages, or between tool calls of an agent).
2. It flushes the journal to the home node. Journals stream there all the time, so this is only the tail.
3. It releases each lease with the journal head (`process.handed_off`, sequenced).
4. The home node takes each lease at term + 1, fetches any code it lacks by hash, replays, and continues.
5. On wake, the laptop sees the processes running on the home node and shows them as viewing replicas. "Bring them back" hands them off the other way.

**The laptop vanishes without a handoff** (battery, crash, network gone). The home node waits until the lease expires (heartbeats missed, about a minute, tuned in N1), then takes over at term + 1 from the last journal entry it holds. At most one in-flight step is lost, and it is handled as below.

**The laptop was alive and offline** (a flight). If the person chose "take it with me", the lease is `Pinned` and nobody takes over. Otherwise the home node may have taken over, and both continued. The laptop's offline run could not perform `Irreversible` or `Egress` effects, because confirming the lease needs the network. Its work is local staged edits in its worktree. On reconnect its term is stale, so its journal suffix becomes a **fork** of the process (teagent R-T13). The fork appears in the queue as "two continuations of this agent; keep one or merge the branches".

### 8.5 Effects across a crash

A call that started but whose result was not journaled when its node died is **in doubt**. Temporal has the same problem with activities.

| Class | On replay |
| --- | --- |
| `Pure` | Run again |
| `Staged`, `Contained` | Run again: they change only the overlay or a clone |
| `Egress`, `Irreversible` | Never run again silently. If the integration supports idempotency keys (Stripe does; we derive the key from the process id and the journal position), retry with the same key. Otherwise the queue asks the person: "Did this Slack message go out?" with the arguments, and their answer is journaled |

### 8.6 Code versions

- **A running process stays on its code hash and image.** teagent already refuses to replay a log under another image, and we keep that rule.
- **Nodes keep several interpreter ABIs loaded,** so a process pinned to an older ABI finishes on it. Erlang keeps two versions of a module loaded for the same reason.
- **Widgets upgrade between messages** through the typed state migration of spec section 15: the compiler compares the old and new `Model` and requires a migration function.
- **Agents upgrade only between sessions.** A goal's next part starts on the new code.

### 8.7 Durable timers and schedules

Schedules are already a fold of the log (`schedule.created`, `schedule.fired`). The core fires what fell due while it was down once, on start. On the network, the node holding the personal space's authority fires schedules, so they fire with the laptop closed. A timer inside a program (a watcher's polling interval) is a journaled subscription the host answers, as in Temporal's durable timers.

## 9. Security across the network

### 9.1 Identity

| Principal | Identity | Keys |
| --- | --- | --- |
| Person | A self-certifying id: the hash of the genesis entry of their identity log, which lists their device keys. AT Protocol derives `did:plc` ids from a genesis operation the same way | One Ed25519 key per device, in the Keychain or Secure Enclave; never exported |
| Device | Enrolled from an existing device (a code or QR, as Signal's linked devices); revoked from any other device | Its own key; its events are signed with it |
| Org member | The org's IdP (OIDC or SAML) vouches for the person; the org node certifies their device keys; SCIM deprovisioning revokes them | As above |
| Agent | A process acting for a person: process id, code hash, image, `acting_for`. **An agent never holds a person's key.** Its actions are attested by the node holding its lease and recorded in the journal | None of its own |
| Node | Its key, certified by its operator: the person, the org, or us for the hosted fabric | One per node; hosted nodes in a KMS |
| Org | A key and a domain; `did:web`-style resolution at the org's domain | Org signing key |

Browsers log in to hosted nodes with passkeys bound to the person's identity.

### 9.2 Object capabilities

The model comes from E (Miller, "Robust Composition", 2006) and Spritely Goblins and OCapN, where it is carried over CapTP:

- **Live references** exist inside an authenticated session between two nodes, in its import and export tables. They cannot be forged, because they are just positions in those tables.
- **Sturdy references** are the persistent form, kept in logs, links and policies. OCapN models a sturdy reference as a node plus a secret "swiss number". We encode them as **macaroons** (Birgisson et al., NDSS 2014): an HMAC chain minted by the node that hosts the object, where any holder can append caveats offline and only the host can verify the chain. Fly.io uses macaroons for its API tokens and Lightning's LND for its RPC. They need only HMAC-SHA256 (`digestif`, ISC), so the encoding is small enough to write in OCaml.
- **Revokers.** Each grant has a revoker held by whoever minted it: a caretaker, in E's terms. The host keeps one root key per grant, and revoking the grant deletes that key, which kills every macaroon derived from it. A single attenuated child can be revoked by its caveat id. The holder never holds a revoker, so a holder cannot revoke.
- **Membranes.** An org policy wraps every capability exercised in the org's spaces. It is checked at exercise time, so a policy tightened today narrows yesterday's grants immediately.
- **Handoffs.** When I give you a capability to a third node's object, the third node learns who introduced whom (OCapN three-party handoff). The audit log then shows the chain of introductions.
- **Holder binding.** A `Holder` caveat names the principal who may present the capability, and the host checks it against the session's peer. A stolen macaroon is then useless to anyone else, while delegation stays possible by minting a new caveat for the delegate.

OCapN is still a pre-standard, with Spritely's Goblins as its most complete implementation. We take its model and message set (deliver, deliver-only, promise pipelining, abort, handoff), carry it as JSON over our WebSocket first, and keep wire interop with Goblins for later (section 15).

```ocaml
module Principal : sig
  type t =
    | Person of Person_id.t
    | Agent of { process : Process_id.t; acting_for : Person_id.t }  (** Holds only the capabilities it was given; never a key. *)
    | Node of Node_id.t
end

module Cap : sig
  (** A reference that designates an object and authorizes some operations on it. *)
  type t

  (** Held by whoever minted the capability; the holder cannot revoke. *)
  type revoker

  (** A restriction added to a capability; it only ever narrows. *)
  type caveat =
    | Operations of Operation.t * Operation.t list  (** Only these operations. *)
    | Until of Hlc.t
    | Uses of int  (** A consent card's "once" is [Uses 1]. *)
    | While of Process_id.t  (** Dies with the process: "always for this goal". *)
    | Holder of Principal.t  (** Only this principal may present it. *)
    | Arguments of Constraint.t  (** For example: only the channel #taxonomy-dev. *)
    | Rate of { exercises : int; seconds : int }
    | Spend of Budget.t  (** Exercises are paid from this budget. *)

  type refusal =
    | Forged
    | Revoked
    | Expired
    | Used_up
    | Not_permitted of Operation.t
    | Wrong_holder of Principal.t
    | Outside_policy of Policy.denial

  val mint : Ref.t -> Operation.t * Operation.t list -> t * revoker
  val attenuate : caveat -> t -> t
  val exercise : t -> Principal.t -> Operation.t -> Yojson.Safe.t -> (Yojson.Safe.t, [> `Cap of refusal ]) result Lwt.t
  val revoke : revoker -> unit Lwt.t
  val to_sturdy : t -> Sturdy.t
  val of_sturdy : Sturdy.t -> (t, [> `Cap of refusal ]) result
end
```

**Align with os.md:** capabilities are what manifests request and what the kernel checks. This sketch is their network form (sturdy, attenuable, revocable across nodes). The local kernel's representation is os.md's.

### 9.3 Mapping onto what exists

| Today | In the network |
| --- | --- |
| The integration call table of a widget or agent (`Lang.Calls`, `Live.powers`) | The capabilities its process holds; a call outside them does not compile |
| Consent card: `once` | A capability with `Uses 1` |
| Consent card: `always` for a goal or widget | A capability with `While process` |
| Consent card: `deny` | No capability; the refusal is journaled |
| teagent's `rules.elm` (`decide : Call -> List Source -> List Call -> Decision`; rules only take rights away) | The org policy, written in the same Dartea form: a membrane on every exercise in the org's spaces. "Policy as code" in the Enterprise tier is this module |
| A pack's requested integrations | A manifest of requested capabilities; installing a pack is minting them, behind one consent card; an update that requests more asks again (spec section 15, "permission diff on update") |
| The journal | The audit log: who asked, which agent wrote it, who approved it, which capability allowed it, which node performed it |

### 9.4 Laws

These are the properties the tests check (section 14):

1. **Attenuation never widens.** For every caveat `k`, the operations `attenuate k c` permits are a subset of what `c` permits.
2. **Attenuation commutes and repeats harmlessly.** Caveats are a conjunction, so their order does not matter and adding one twice changes nothing.
3. **Revocation is transitive.** After `revoke r`, every capability derived from the one `r` came with fails with `Revoked`, wherever it is.
4. **Revocation is local.** Revoking a derived capability's caveat id leaves its parent and siblings working.
5. **No forging.** Bytes not produced by `mint` and `attenuate` are refused (`Forged`), and so is any change to a valid capability.
6. **Names grant nothing.** Holding a `Ref.t` or its URI gives no operation.
7. **Policy only narrows.** With a policy, an exercise succeeds only if it would succeed without one, and the policy also allows it.

### 9.5 Kill switches as revocation

Every agent capability in an org descends from one root per org, per team and per person. "Stop all agents in the org" revokes the root's revoker. It is a sequenced `cap.revoked` event that every node obeys at the next exercise, and running agents then fail their next call and end. The same mechanism stops one person's agents, one space's, or one integration's ("revoke everything that can write to Slack"). Rate limits are `Rate` caveats, and spending limits are `Spend` caveats on top of the budgets in `docs/business.md`.

### 9.6 Secrets on the fabric

An always-on agent needs the model key and the integration tokens of its person. They stay in the person's vault, sealed to the nodes the person trusts. Placing a process on a hosted home node asks once: "Your home node on the TeaIDE fabric will hold your Sentry, GitHub and model keys." The node decrypts them in memory for the handler that answers calls, never for programs, exactly as the core keeps tokens away from widgets today. People and orgs that will not trust our fabric with secrets run their home node themselves.

## 10. Addressing and naming

### 10.1 URIs

Every object has one URI. It designates; it does not authorize (section 9.2).

```
teaide://<space>/<kind>/<id>[/<more>][?at=<version>][#<anchor>]
```

| Object | URI |
| --- | --- |
| Person | `teaide://p.3fz7…/person` |
| Node | `teaide://n.7qk2…/node` |
| Space | `teaide://s.k4m9…` |
| Process (agent, widget) | `teaide://s.k4m9…/process/pr.12` |
| Thread | `teaide://s.k4m9…/thread/<event id>` |
| File range | `teaide://s.k4m9…/repo/web/blob/<git sha>/app/api/posts/route.ts#L12C5-L18C2` (UTF-16 columns, as spec section 2 asks) |
| Code bundle | `teaide://code/<hash>` |
| Outside object | `teaide://s.k4m9…/outside/github/pull/shadcn-ui/taxonomy/412`, `…/outside/sentry/issue/TAXONOMY-4F` |

```ocaml
module Ref : sig
  (** A name for anything in the network; it designates and never authorizes. *)
  type t =
    | Person of Person_id.t
    | Node of Node_id.t
    | Space of Space_id.t
    | Process of { space : Space_id.t; process : Process_id.t }
    | Thread of { space : Space_id.t; thread : Event_id.t }
    | Range of { space : Space_id.t; repo : Repo_id.t; commit : Git_sha.t; path : Path.t; span : Span.t }
    | Code of Code_hash.t
    | Outside of { space : Space_id.t; integration : Integration_name.t; path : string * string list }
        (** An integration's object, named by the integration's own path. *)

  type refusal =
    | Not_teaide
    | Unknown_kind of string
    | Malformed of string

  val of_uri : string -> (t, [> `Ref of refusal ]) result
  val to_uri : t -> string
end
```

- **Ids are self-certifying:** `p.` is a person's genesis hash, `n.` a node key's hash, `s.` a space's genesis event hash. Anyone can check that a record about a space was signed by that space's key, with no registry. AT URIs (`at://<did>/<collection>/<rkey>`) work the same way.
- **File ranges carry the commit.** A range is stored with its document version and recomputed through change sets, never by line number alone (spec section 2, item 4).
- **Outside objects keep the integration's own path.** Their identity is the integration's, and the URI names it inside a space so it can carry threads and capabilities.

### 10.2 Resolution

- **A space resolves to a signed directory record:** its authority node, its relay, its key and the term of its authority. Members cache it, and the org relay serves it.
- **A node resolves to addresses** by the operator's record: DNS for org and hosted nodes, the home node's record for a person's devices.
- **Cross-org:** an org's records are found at a well-known path on its domain, as `did:web` does. Federation needs no global registry.
- **People see petnames, not ids.** Each person keeps their own names for people, spaces and agents, plus the names an org directory suggests (Stiegler, "An Introduction to Petname Systems", 2005). A name that collides is shown with its suggested origin, never silently merged.
- **Per-process name spaces.** A process resolves only the URIs its capabilities cover. Its view of the network is its capability set, as a Plan 9 process sees only the name space mounted for it (Pike et al., 1992).

### 10.3 Code by hash

```ocaml
module Code_hash : sig
  (** BLAKE2b-256 of a canonical bundle: modules sorted by name, their imports' hashes, the compiler's ABI. *)
  type t

  val of_bundle : Bundle.t -> t
  val to_string : t -> string
  val of_string : string -> (t, [> `Code_hash of string ]) result
end
```

- **The hash covers the inputs.** It hashes a module's normalised source, the hashes of what it imports and the compiler ABI. Two nodes with the same hash run the same program. This is Nix's input addressing, at module granularity.
- **Fetch from anyone, verify locally.** A node fetches a bundle by hash from any peer that has it and checks the hash before loading, as IPFS does with content ids. A pack installed from git resolves its commit into module hashes once.
- **Signatures are separate from hashes.** The publisher signs the hash; the org approves a hash. What a hash may do is decided by the capabilities granted at install, never by where the code came from.
- **teagent already hashes its OS image with BLAKE2b-256** (`docs/abi.md`, section 4), so a process is fully named by `(code hash, image hash)`.
- **Later:** Unison hashes the syntax tree instead, so renames and formatting do not change a definition's identity. It needs compiler work and stays a later option (request R-T34 asks only for the module digest).

**Align with os.md:** packs, their manifests and installation from git. This section only adds that code moves between nodes by hash.

## 11. Topology and protocols

### 11.1 Precedents

| System | What it does | What we take | What we leave | Licence of what we would touch |
| --- | --- | --- | --- | --- |
| AT Protocol | A PDS holds each user's signed repository; relays aggregate a firehose; AppViews index it; DIDs; account migration between PDSes | The home node as a personal data server; self-certifying ids; moving a person between nodes by their signed log | A public global firehose: our spaces are private | Reference implementation MIT/Apache-2.0; we take ideas only |
| Matrix | Rooms replicated across homeservers as an event graph, with state resolution v2 | Rooms as spaces, signed events, per-event auth rules | Multi-homed state resolution, a known source of complexity; Synapse (AGPL-3.0 since 2023) | Spec Apache-2.0 |
| ActivityPub | Actors with inboxes and outboxes; servers push activities | Inbox-style notifications between orgs, later | No ordering or replay guarantees | W3C Recommendation |
| Local-first, Automerge Repo | CRDT documents; a sync server as a store and relay; change graphs with dependency hashes | Local-first ideals; a relay that does not merge (we already run one for Yjs); `deps` as heads | CRDTs for everything: review decisions need an order | MIT |
| Figma multiplayer | A server process per document is the authority; last-writer-wins per property; clients are optimistic | One authority per space; last-writer-wins fields | — | Ideas only (Figma's blog, 2019) |
| Cloudflare Durable Objects | A single-threaded actor per id with storage beside it; hibernation of idle WebSockets | An actor per space as authority; hibernation of idle processes | A V8 isolate per object; vendor lock-in | Ideas only; `workerd` is Apache-2.0 |
| Erlang/OTP | Lightweight processes, preemption by reductions, links, monitors, supervisors, distribution | Processes, slices, supervision trees, restart intensity, several code versions loaded | Distribution's model: a shared cookie means full trust between nodes, which is wrong across orgs | Apache-2.0; ideas only |
| Urbit | A personal server per person; identity is keys; encrypted peer to peer | An always-on personal node | A bespoke stack and scarce identities | MIT; ideas only |
| Plan 9 | Per-process name spaces assembled from servers anywhere (9P) | A process sees only what its capabilities name | Files as the universal protocol | MIT; ideas only |
| Croquet, Multisynq | Replicated computation: a reflector orders inputs; identical models; snapshots | Messages, not state, for shared programs; time as messages; snapshots and divergence checks | Their hosted network | Apache-2.0; ideas only |
| E, Spritely Goblins, OCapN | Object capabilities, vats, CapTP, sturdy references, handoffs, promise pipelining, distributed GC | The security model and the message set | The Guile implementation; Syrup encoding until interop matters | Apache-2.0; ideas and spec |
| Temporal | Durable execution: deterministic workflows, event history, replay, activities, timers, versioning | Replay-based recovery, in-doubt activities, idempotency keys, durable timers, pinned versions | A separate cluster and per-language SDKs | MIT; ideas only |
| Unison, Unison Cloud | Content-addressed code shipped to nodes by hash | Code moves by hash | Syntax-tree hashing for now; Unison Cloud is a proprietary service | Language MIT; ideas only |
| Nix, IPFS | Input-addressed builds; content ids fetched from any peer | Hashes of inputs; fetch and verify | — | Ideas only |
| Bazel Remote Execution API | Actions and outputs by digest; an action cache; remote workers | Toolchain calls as cached, content-addressed actions | Container-based workers | Apache-2.0 spec |
| Macaroons | HMAC-chained bearer tokens with caveats added offline | The encoding of sturdy capabilities | — | Paper; our own code |
| Syncthing | Device ids are certificate hashes; mutual TLS; relays for NAT | Node identity as a key hash; relays that cannot read | — | Ideas only (MPL-2.0 code not used) |
| Fly.io Machines, Firecracker | A microVM per app or user | Nothing: a machine per user is the architecture we rule out | — | — |
| Cloudflare Workers | Thousands of isolates per process, CPU limits, a frozen clock | The contrast that shows density without VMs is real | A JIT engine and isolation by the engine | — |

### 11.2 Recommendation

**Spaces with one authority, hub and spoke per org, federation later through capabilities.**

```
        laptop ──┐                         ┌── laptop
  (personal      │   personal space        │   (personal
   replica,      ├──── home node A         │    replica)
   toolchains)   │     (authority of A's   │
                 │      personal space,    │
        phone ───┘      A's processes)     │
                              │            │
                              │  team/org spaces
                              ▼            │
                     ┌──── org relay ──────┴── home node B
                     │  (authority of team and org spaces:
                     │   review queue, threads, packs, presence;
                     │   capability tables; org policy)
                     │
     build node ─────┘  (toolchains for the org's code)

  later:  org relay X  ◄── CapTP sessions, shared spaces ──►  org relay Y
```

- **Every space has exactly one authority at a time.** It orders sequenced events, stores the space of record, hosts the space's capabilities and aggregates presence. This is the actor per room of Durable Objects, Figma's server per document and AT's PDS. A space's authority can move (a sequenced handover with a new term), but there are never two at once.
- **The personal space's authority** is the person's home node if they have one, else their laptop. With a laptop only, everything still works, and other devices sync when the laptop is reachable.
- **Team and org spaces** have the org relay as authority, hosted by us (Team tier) or run by the enterprise (Enterprise tier, "self-hosted relay" in `docs/business.md`).
- **Devices talk to authorities, not to each other.** Direct sync between one person's devices on a LAN is an optimisation, never required.
- **Placement is separate from authority.** A process can run on any fabric node with capacity, while its space's authority stays put. Small deployments put everything on one node: a laptop alone, or a home node.
- **Federation comes later and stays simple.** Orgs connect through CapTP sessions between their relays. A space shared across orgs has one host org as authority, with a transferable host. There is no multi-homed state resolution as in Matrix: two orgs that disagree about order never both decide.

This answers spec section 13's open question "Where the collaboration relay lives and who pays for it" with a proposal. The author decides (section 15).

### 11.3 The wire

All node-to-node and device-to-node traffic is WebSocket over TLS, as `/ws` and `/collab` are today. It crosses proxies, reuses our hand-written server, and keeps one framing.

| Endpoint | Speaks | Carries |
| --- | --- | --- |
| `/net/space/<space>` | `Sync` messages as JSON frames, in the shape of `/ws` frames | Log sync, placements, presence |
| `/collab/<doc>` | y-websocket, unchanged | Yjs rooms; the room's authority is the space's |
| `/net/captp` | CapTP operations as JSON: deliver, deliver-only, listen, abort, handoff, gc | Capability exercises between nodes |
| `/net/process/<id>` | Lease, handoff, journal stream, snapshots | Processes moving between nodes |
| `GET /net/code/<hash>` | HTTP | Code bundles by hash |
| `/ws`, `/collab/feed` | As today | Browser shells on a node |

```ocaml
module Sync : sig
  type refusal =
    | Not_a_member
    | Unknown_space
    | Moved of Node_id.t  (** The space has another authority now; ask this node. *)

  type message =
    | Hello of { space : Space_id.t; have : State_vector.t; placed : int }  (** Each author's gapless prefix, and the last position I know. *)
    | Entries of Entry.t list  (** What the other side lacks, in causal order. *)
    | Placed of { id : Event_id.t; position : int; term : int }  (** The authority ordered an event. *)
    | Presence of Yojson.Safe.t  (** An awareness state the authority stamped; never logged. *)
    | Refused of refusal
end
```

Event kinds stay described once, in `protocol/schema`. The schema gains the ordering per kind, so the OCaml and Elm generators also emit which events can be pending.

### 11.4 What changes in today's core

- **The listener.** A node gets an authenticated network listener (mutual TLS between nodes, passkeys for browsers). The local core keeps the 127.0.0.1, random port, launch token and `Origin` rule from spec section 16. A laptop node does not listen on the network at all: it dials out to its home node and relay.
- **Members replace guests.** Each member has their own identity and capabilities, and effects run where the capability is held, not on the owner's machine.
- **Logs per space.** The project log becomes the personal space's log (or a team space's, for a shared project). `seq` stays the local position.
- **Kernel calls.** Integration tools with schemas (**align with os.md**: the syscalls) gain a network form: a call on a remote object is a CapTP deliver to its host node.

## 12. Agents living in the network

### 12.1 Scheduled agents

Schedules fire on the authority of their space, so with the laptop closed they fire on the home node. The goal starts there with the person's capabilities and budget. Its diffs wait in the queue, and its checks run on the person's toolchain host or in CI (section 4.7).

### 12.2 Watchers

A watcher is an always-on program without a view. It subscribes to an integration feed (Sentry, Datadog, CI) and starts goals through a capability with caveats, granted on one consent card when it is created:

> This watcher may start goals in `web` when a new Sentry issue appears in project `taxonomy`, at most 3 a day, each with a budget of at most 100,000 tokens.

Feeds reach it by polling, as the hub does today every 3 s, or by webhooks. Webhooks need a public endpoint, and the org relay or the hosted fabric provides that ingress as a node service. Each goal it starts is journaled with the watcher as its asker.

### 12.3 My agent asks yours

1. Bob grants Alice's agents a capability on one consent card: `ask` on his agent's context facet for repository `web`, read-only, 20 asks a day, holder-bound to Alice's agents, spending Alice's budget.
2. Alice's agent calls `Peers.ask bob "Why does posts/route.ts retry twice?"`, where `bob` is the capability. It is a hosted driver call generated from the capability's interface, so it compiles only if the agent holds it (teagent R-T9 would let hosted modules plug in directly).
3. The call becomes a CapTP deliver from Alice's node to Bob's. Bob's node checks the macaroon chain, the holder, the rate and the org policy.
4. Bob's node runs an Ask-mode session (read-only, as `agents.ask` today) under Bob's capabilities. Its answer cites files of Bob's project, so returning it is an `Egress` carrying provenance labels. If the grant does not cover sharing such answers, Bob gets a consent card.
5. The answer returns. Alice's journal records the result; Bob's records the question, who asked and what was sent. Bob can revoke at any time.

### 12.4 Budgets and metering

Every process meters steps, resident heap over time, tokens and exercises in the process table, attributed to a payer (person, team or org). Budgets and ceilings apply at every level of the supervision tree. A goal over budget ends as `over_budget`, as it does today. A payer over its ceiling gets no new processes, and its running ones are hibernated, not killed.

### 12.5 Safety

| Risk | Control |
| --- | --- |
| A runaway program | Fuel, heap and depth limits; preemption; killed at the next yield |
| A runaway agent loop (asks, goals, posts) | Rate and use caveats on capabilities; budgets; teagent's silent no after three refusals |
| A compromised integration answer steering an agent | teagent's provenance labels: untrusted text cannot add a call, and labelled data going out asks |
| A malicious native command | Toolchain hosts only, under Seatbelt or bubblewrap with seccomp and Landlock; no network but a granted proxy; the owner's machine, never the fabric |
| An org-wide incident | Revoking the org root (section 9.5) |
| Lost device | Revoke its key from another device; its leases are fenced; its sessions die |

### 12.6 People stay the approvers

No capability, policy or schedule can answer a decision, a diff or a consent card on a person's behalf. The `agents` integration has no such tool on purpose, and that stays true across nodes. What an org policy pre-approves is written by people in advance and logged as a sequenced `policy.changed`. Autopilot levels (spec section 7) apply per space, and irreversible effects are never accepted automatically at any level.

## 13. Commercial seams

### 13.1 What is free and what is paid

| Free | Paid |
| --- | --- |
| Everything on your own devices: the whole local workspace OS | **Hosted home node:** your processes living on our fabric, metered |
| Sync between your own devices on a LAN or a tailnet you run | **Hosted sync and relay** for your devices when they are not on one network (Pro) |
| A self-hosted home node on your own server, single person | **Org relay** hosted by us: team and org spaces, review queue, presence, policy (Team) |
| Toolchain hosts on your own machines; CI you already pay for | **Enterprise self-hosting** of the org relay and of a multi-tenant fabric inside the company (licence) |
| git as the slow, ownerless exchange | **Storage** of journals, snapshots and space logs beyond a free quota |
| BYOK or local models | Hosted inference only as an option, at list price plus a small margin, always under budgets (`docs/business.md`) |

We do not sell machines, VMs, containers or build minutes. Native tools run on machines the code's owner already has.

### 13.2 Seams in the types

These go in now, with no billing behind them:

- `Payer.t` is on every process, and the supervision tree is rooted by payer.
- `Meter.reading` is the only thing billing will ever read, produced from the process table.
- `Node.operator` says who provides a node, and therefore whether a reading is billable.
- `Quota.t` sits on the `Processes` service, and `Ceiling.t` bounds budgets.
- `Meter.Sink` is the interface a future billing service implements. Until then readings go to telemetry.

```ocaml
module Payer : sig
  type t =
    | Person of Person_id.t
    | Team of Team_id.t
    | Org of Org_id.t
end

module Meter : sig
  (** What one process consumed on one node over an interval: the only input billing will read. *)
  type reading = private {
    process : Process_id.t;
    payer : Payer.t;
    node : Node_id.t;
    from : Hlc.t;
    to_ : Hlc.t;
    resident : int;  (** Word-seconds of retained state on the heap. *)
    steps : int;  (** Interpreter steps: the fuel. *)
    tokens : Usage.t;  (** Model tokens, when inference is hosted. *)
    exercises : int;  (** Capability exercises. *)
    stored : int;  (** Byte-days of journals, snapshots and space logs. *)
    relayed : int;  (** Bytes forwarded to other nodes. *)
  }

  module type Sink = sig
    val record : reading -> unit Lwt.t
  end
end
```

**Align with os.md:** the process table is os.md's; `Meter.reading` is the row billing reads from it.

### 13.3 Unit economics against a machine per user

The figures below are orders of magnitude to check in phase N1, not measurements.

| | A machine per user | A living process on the fabric |
| --- | --- | --- |
| What is always on | A VM or microVM with an OS, a runtime, often a language server | A model value and its subscriptions; or nothing but a snapshot on disk while it hibernates |
| Smallest resident size | 256 MB for the smallest always-on Fly Machine (shared-cpu-1x, $2.19 a month at the October 2026 price) | Tens of kilobytes: a model value and its subscriptions |
| A real dev environment | 2 cores, 8 GB: GitHub Codespaces lists $0.18 an hour, about $131 a month if always on | Not needed: native tools run on the owner's machines or CI |
| Idle cost | The whole machine | Disk only, once hibernated |
| CPU | Reserved or burstable per machine | Shared by actual work: a watcher that wakes every 30 s and spends 2 ms in `update` uses about 0.07 ms of CPU a second, so one core serves on the order of ten thousand of them |
| Density per GB of RAM | About 4 of the smallest VMs | Tens of thousands of resident watchers at 20–50 KB each, more with hibernation |
| What we pay per unit | Machine-hours, whether used or not | Fuel and resident memory actually used |

This is the same bet Cloudflare made with isolates against containers. Workers bill CPU milliseconds ($0.02 per million beyond the included 30 million) and Durable Objects bill GB-seconds of residence ($12.50 per million GB-s). Our pricing units follow from the same physics: **resident process-hours (memory times time), fuel (steps), storage and relay.** Agent processes are cheap for us to host, because their real costs (model tokens and native tool time) sit with the person's BYOK key and their own machines. That is also why "reselling tokens loses money" (`docs/business.md`) does not touch this line of revenue.

## 14. Phased plan

Smallest first. Each phase starts only after the previous one's criterion has been shown live (spec section 11).

| Phase | What we build | Done when |
| --- | --- | --- |
| **N0. Groundwork on one node** | A process table over today's widgets and agents with payers, budgets and a supervisor (**align with os.md**); event envelopes with `(author, counter)` ids, hybrid clocks and an ordering per kind in the schema; the personal space log as today's log; code hashes for widgets and packs; teagent requests R-T30–R-T36 (preemption, metering, deterministic kernels, snapshots, digest, tree workspaces, a host-answered shell) | 10,000 idle widget processes run on a laptop; one runaway process is killed while its neighbours' outputs stay identical to a run without it; after `kill -9` of the core, every process comes back from its journal to the same model |
| **N1a. Self-hosted home node** | `teaide node`: the same core, headless, on the person's own Linux server; laptop and node sync the personal space over `/net/space`; journals stream; leases; handoff on sleep and takeover on expiry; the web shell connects to the node from any device with a passkey; toolchain actions go to the laptop, the node itself or CI | Demo 1 runs on a self-hosted node |
| **N1b. Hosted fabric** | The same node, multi-tenant, on our servers: tenants by payer, quotas, admission control, hibernation, metering into `Meter.Sink`; secrets sealed to the node with consent; no toolchains | Demo 1 runs on the hosted fabric next to 1,000 other tenants' synthetic processes, with metering that adds up |
| **N2. Team space** | The org relay as authority of team and org spaces; members with identities replacing guest tokens; the shared review queue, threads, presence, feeds and "while you were away"; invites as capabilities; the packs catalog; SSO and SCIM | Two people on two laptops with their home nodes share a review queue: first answer wins across nodes, an offline comment merges on reconnect, presence shows who reviews what |
| **N3. Capabilities between people** | CapTP over `/net/captp`; macaroons for sturdy grants; consent cards that mint them; org policy as a membrane; root revocation as the kill switch; agent-to-agent asks; provisioning a new member's home node from org policy | Demos 2 and 3 |
| **N4. Federation and privacy** | Shared spaces across orgs; pack exchange by hash across orgs; end-to-end spaces with MLS on trusted nodes; data residency per space | A space shared by two orgs, each on its own relay, with one host; an end-to-end space whose processes run only on members' nodes |

### 14.1 Tests

Unit and property tests run under `dune test` with qcheck-core, as the property tests do today. Generators come from the protocol schema, so new kinds are covered without new tests. End-to-end tests run real cores as separate processes on one machine, each with its own directory and port, with partitions injected by a proxy between them.

**Properties (qcheck):**

1. **Convergence under partitions.** Generate events authored on k replicas, a random schedule of partitions, delays, reorderings and duplicates, then heal. All replicas have equal folds of commutative kinds, and the same placed order of sequenced kinds once the authority was reachable.
2. **Causal delivery.** No replica ever applies an event before its `deps` and its author's previous event.
3. **Idempotence.** Delivering any event twice gives the same fold as once.
4. **First placed wins.** For two competing sequenced answers, every replica's fold names the one with the lower position.
5. **Deterministic replay of Elm.** For generated Live programs (from a small grammar of models, messages and updates) and random message sequences, replaying the journal gives a model equal to the live one, and a snapshot plus the suffix gives the same model as the full replay. Two replicas fed the same log end with equal model hashes.
6. **Migration equivalence.** Run a process for n inputs on node A, hand it off, run m more on B. The final model and journal equal a run of n + m on A, and a fake integration records each effect exactly once.
7. **Fencing.** Under random crashes, partitions and lease expiries, no two nodes perform effects for one process in the same term, and every effect performed under a stale term is refused before it leaves the node.
8. **Capability laws:** the seven laws of section 9.4, over random chains of mint, attenuate, delegate and revoke.
9. **Isolation of budgets.** Run N generated processes, one of them looping or allocating without bound. The others finish with the same results and the same step counts as when run alone, and the bad one ends with the right `Exhausted` resource.
10. **Fair slices.** With R runnable processes, no runnable process waits longer than R slices plus a constant.
11. **Metering adds up.** The sum of readings per payer equals the node's totals for every interval.

**Fuzzing:** every kernel and every `Sync`, CapTP and macaroon parser gets random and mutated inputs: none may raise past its barrier, and none may accept a mutated signature or HMAC.

### 14.2 Demo scenarios

**Demo 1. Close the laptop; the review is waiting in the morning.**

1. On the laptop, a watcher subscribed to Sentry (the taxonomy world: GET /api/posts failing after the Prisma migration) starts a goal through its capability.
2. The planner and two agents run on the laptop. The person closes the lid.
3. The agents hand off to the home node. The board on the phone shows them moving there, with no step lost.
4. Overnight the agents read Sentry, edit `app/api/posts/route.ts` on their overlays and push a branch. CI is their toolchain host. They read the check results back and rework once.
5. Their wish to post to `#taxonomy-dev` waits on a consent card, because it is `Irreversible`.
6. In the morning, on any device, the queue holds the diff, the evidence (CI checks, the Sentry trace) and the consent card. The person accepts on the phone, and the merge runs on the home node.
7. The journal shows the whole chain: the watcher, each agent and node, each call, each decision.

**Demo 2. A teammate's agent asks mine for context.**

1. Bob grants Alice's agents `ask` on his agent's context for `web`, 20 a day, from a consent card.
2. Alice's agent, fixing a bug in a service that calls Bob's code, asks why the posts route retries twice. Bob's node answers from a read-only session with cited files.
3. A second ask would send a file outside the grant's scope. Bob gets a consent card and denies it, and Alice's agent receives the typed refusal.
4. Bob revokes the grant, and Alice's next ask fails with `Revoked`. Both journals show every step.

**Demo 3. A new hire joins.**

1. Dana signs in with the org's SSO on a new laptop. Her identity is created, and the org node certifies her device key.
2. The org policy for "builder" mints her capabilities. Her home node is placed on the org's fabric quota, and the role's starter pack installs by hash.
3. An onboarding agent is scheduled in her personal space with read capabilities on the team's spaces. Her "while you were away" digest starts from her first day.
4. Her first agent's diff lands in the team queue for an approver. The time to her first merged PR is measured, as `docs/business.md` names it the flagship outcome.

## 15. Risks and open questions

### 15.1 Risks

| Risk | How we find out | What we do |
| --- | --- | --- |
| Interpreted widgets and agents are too slow per step against a JIT | N0 benchmarks: messages per second per core | Do not draw what nobody watches; precise subscriptions (spec section 15); compile hot built-in screens to JS in the shell (spec section 12's fallback) |
| The shared OCaml heap and major GC let one tenant slow others | N1b with synthetic load | Allocation fuel, heap caps, throttling, node pools per enterprise |
| A bug in a kernel is shared fate on a node | Fuzzing in N0 | Exception barriers per call, qcheck fuzzing, supervisors restarting from journals |
| Overnight agents depend on a toolchain host or CI the person may not have | Demo 1 with design partners | Make CI-as-toolchain the default path; be explicit in the product that the fabric does not run native code |
| People do not trust the hosted fabric with their keys and tokens | Design-partner conversations | Self-hosted home nodes; enterprise self-hosted fabric; end-to-end spaces run only on members' nodes |
| Determinism breaks (floats, kernel versions) and replicas diverge | Model-hash checks in N0 and N2 | Deterministic kernels (R-T32); divergence detection and re-seeding; state sync as the fallback |
| Journals of long agent sessions grow and replay slowly | N1 handoff timings | Resume points (R-T14), snapshots, limits on session length |
| OCapN is pre-standard and may change | Its repository | Our JSON carrying first; interop with Goblins only once the spec settles |
| Scope: a distributed system on top of an IDE, a compiler and an agent | Every phase | Phases ship separately and each stands alone; N1a is useful with no team at all |
| Seatbelt is "deprecated" on macOS | Each macOS release | Shared with Chrome, Bazel, Nix, Codex and Claude Code; the profile is small and tested (teagent research) |

### 15.2 Open questions for the author

1. **Topology.** One authority per space, hub and spoke per org, federation later: approve? This is the answer proposed to spec section 13's "where the relay lives and who pays".
2. **The personal space without a home node.** The laptop is its authority, so other devices sync only while the laptop is reachable. Accept, or require a home node (free self-hosted, or Pro) for multi-device use?
3. **Default placement of agents:** `Follow_me` (run where you are, hand off on sleep) or `Always_on` (always on the home node, laptop as a viewer)?
4. **Overnight toolchains.** Is CI-as-toolchain the default, with a self-hosted build node as the upgrade? Should we ever operate build nodes ourselves? This document assumes never, because it would be selling machines.
5. **Secrets on the hosted fabric.** May a hosted home node hold a person's model key and integration tokens, with one consent? Or is that only for self-hosted nodes in some tiers?
6. **OCapN.** Adopt its model now with our own JSON carrying, and interop with Goblins later?
7. **Identity.** Self-certifying person ids plus org SSO certificates: enough? Do we want human handles by DNS, as AT does?
8. **Pricing units.** Resident process-hours, fuel, storage and relay: confirm, and choose free quotas for Community and Pro.
9. **Enterprise self-hosting.** Is a self-hosted multi-tenant fabric part of the Enterprise licence, next to the self-hosted relay?
10. **End-to-end spaces.** In the first team release, or N4 as proposed?
11. **Retention.** How long are space logs and journals kept by default, and who may shorten them?
12. **Visibility of personal agents.** Invisible to the team unless shared (proposed), or visible by default inside an org?
13. **Platforms of hosted nodes.** Linux only for the fabric? Laptops stay macOS and Linux.

## 16. Sources

Repository: `docs/spec.md` (sections 2, 3, 8, 10, 13, 15, 16), `docs/business.md`, `docs/collaboration.md`, `docs/decisions.md` (Live agents in the core, the agents integration, Rules and Ask mode, Property tests), `core/log`, `core/collab`, `core/agents`, `core/consent`; teagent `README.md`, `docs/abi.md`, `docs/live.md`, `docs/session.md`, `docs/micro-os.md`, `docs/research/sandboxing.md`.

Outside:

- Ink & Switch, "Local-first software: You own your data, in spite of the cloud" (2019): https://www.inkandswitch.com/local-first/
- Automerge Repo: https://github.com/automerge/automerge-repo
- Shapiro, Preguiça, Baquero, Zawirski, "Conflict-free Replicated Data Types" (SSS 2011)
- Kulkarni, Demirbas et al., "Logical Physical Clocks" (OPODIS 2014)
- Figma, "How Figma's multiplayer technology works" (2019): https://www.figma.com/blog/how-figmas-multiplayer-technology-works/
- Cloudflare Durable Objects: https://developers.cloudflare.com/durable-objects/ ; WebSocket hibernation: https://developers.cloudflare.com/durable-objects/best-practices/websockets/ ; pricing: https://developers.cloudflare.com/durable-objects/platform/pricing/
- Cloudflare Workers, how they work: https://developers.cloudflare.com/workers/reference/how-workers-works/ ; security model and frozen timers: https://blog.cloudflare.com/mitigating-spectre-and-other-security-threats-the-cloudflare-workers-security-model/ ; pricing: https://developers.cloudflare.com/workers/platform/pricing/
- AT Protocol overview: https://atproto.com/guides/overview ; account migration: https://atproto.com/guides/account-migration
- Matrix specification, room version 2 state resolution: https://spec.matrix.org/latest/rooms/v2/ ; Synapse relicensed to AGPL-3.0: https://element.io/blog/element-to-adopt-agplv3/
- ActivityPub, W3C Recommendation (2018): https://www.w3.org/TR/activitypub/
- Erlang Efficiency Guide, processes: https://www.erlang.org/doc/system/eff_guide_processes ; supervisor behaviour: https://www.erlang.org/doc/system/sup_princ ; distributed Erlang and cookies: https://www.erlang.org/doc/system/distributed.html
- Urbit overview: https://urbit.org/overview
- Pike, Presotto, Thompson, Trickey, Winterbottom, "The Use of Name Spaces in Plan 9" (1992)
- Croquet, "Model, View, Reflector": https://croquet.io/sdk/docs/tutorial-2_1_model_view_reflector.html ; library (Apache-2.0): https://github.com/croquet/croquet
- Rapier, determinism and transcendental functions: https://rapier.rs/docs/user_guides/javascript/determinism
- Miller, "Robust Composition: Towards a Unified Approach to Access Control and Concurrency Control" (PhD thesis, 2006): http://www.erights.org/talks/thesis/
- Hardy, "The Confused Deputy" (1988)
- Spritely Goblins: https://spritely.institute/goblins/ ; OCapN: https://github.com/ocapn/ocapn ; "Introducing OCapN": https://spritely.institute/news/introducing-ocapn-interoperable-capabilities-over-the-network.html
- Birgisson, Politz, Erlingsson, Taly, Vrable, Lentczner, "Macaroons: Cookies with Contextual Caveats for Decentralized Authorization in the Cloud" (NDSS 2014); Fly.io, "Macaroons Escalated Quickly": https://fly.io/blog/macaroons-escalated-quickly/
- Stiegler, "An Introduction to Petname Systems" (2005): http://www.skyhunter.com/marcs/petnames/IntroPetNames.html
- Temporal, workflow determinism and replay: https://docs.temporal.io/workflow-definition#deterministic-constraints
- Unison, "The big idea": https://www.unison-lang.org/docs/the-big-idea/
- Dolstra, "The Purely Functional Software Deployment Model" (PhD thesis, 2006)
- IPFS, content addressing: https://docs.ipfs.tech/concepts/content-addressing/
- Bazel Remote Execution API: https://github.com/bazelbuild/remote-apis
- Kleppmann, "How to do distributed locking" (2016): https://martin.kleppmann.com/2016/02/08/how-to-do-distributed-locking.html ; Burrows, "The Chubby lock service for loosely-coupled distributed systems" (OSDI 2006)
- Sivaramakrishnan et al., "Retrofitting Effect Handlers onto OCaml" (PLDI 2021)
- RFC 8446 (TLS 1.3), RFC 9420 (MLS), W3C Web Authentication Level 2
- Syncthing device ids: https://docs.syncthing.net/dev/device-ids.html
- Linux Landlock: https://docs.kernel.org/userspace-api/landlock.html ; bubblewrap: https://github.com/containers/bubblewrap
- Fly.io pricing: https://fly.io/docs/about/pricing/ ; GitHub Codespaces billing: https://docs.github.com/en/billing/concepts/product-billing/github-codespaces
- QuickJS: https://bellard.org/quickjs/
