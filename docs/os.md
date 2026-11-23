# TeaIDE as an operating system

Nov 21, 2026 · architecture design, accepted 2026-11-21. Built so far: part of OS-1 (the Classic IDE pack, `decisions.md`), OS-2, the display channel, OS-3, the workspace program, OS-8, onboarding and native work objects, and of OS-4 and OS-9 what the team's shared review queue needs: per-person desktops, the organization, seats and roles checked by the kernel (section 19 has their status). The author's decisions are in section 22.

The direction: the IDE-style workspace from [`research/visual.md`](research/visual.md) is a starter pack, not the product. Everything on screen is movable and editable; the workspace itself is an Elm program that people and agents edit live; the core is a kernel with processes, capabilities, a namespace and a journal; the model drives the decisions and people approve them. Teams build their whole working environment on it, and a new hire's first day happens inside it.

This page is the design. Section 20 is the amendment to [`spec.md`](spec.md), applied 2026-11-21; the matching entry is in [`decisions.md`](decisions.md); the requests to Dartea and teagent are in [`requests.md`](requests.md) (R-D7–R-D11, R-T20–R-T24).

## 0. Summary

**The inversion.** Today the shell is a compiled Dartea program that hard-codes its chrome (`shell/src/Main.elm`: the header, a side nav of places, the Code workbench, the palette's commands, the hotkeys). In the design, the shell becomes a **compositor**: it owns live geometry, input, focus and the native surfaces (editor, terminal, diff, canvas, preview) at frame rate, and draws a closed catalog of Carbon chrome. What the chrome *is* (the layouts, docks, rail, status bar items, header menus, palette commands, menus, key bindings, placement rules, "open with" routes) is declared by a **workspace program**: a stack of Elm layers (TeaIDE's starter pack, then team packs, then the project, then the person), interpreted in the core like a widget, hot-reloaded, falling back to the last good version when a layer breaks. The infinite canvas of spec §1 is one layout among others.

**Data and code are separate.** Dragging a pane, resizing, tabbing a widget next to the editor and pinning it are direct manipulation, as in VS Code, JetBrains and Zed: they change the person's **arrangement**, a small data overlay over the program's defaults, persisted per person and synced. They never require code. "Save as code" turns an arrangement into a layer; "Reset" drops the overlay.

**The kernel.** The core already is most of a kernel: teagent's micro-OS gives typed call tables that only narrow, effect classes, a boot stack of budget, journal and policy, and replay. The design names the rest: a **process table** (agents, widget instances, the workspace program, PTYs, language and debug servers, integration servers, running programs) with owners, capabilities, resource use and lifecycle; **syscalls** are integration tools with schemas; **capabilities** are pack manifests compiled into the call table and enforced by the existing consent card; **a namespace** of typed references (files, ranges, symbols, issues, pull requests, commits, agents, threads) that anything can present, drag, open or pass; a **typed bus** for focus, selection, drag and drop and "open with"; **packs** from git with manifests; the **journal** for persistence, replay and audit.

**AI-native, humans approve.** On first launch the person or the organization picks a model. From there the model makes the decisions: it assembles a newcomer's onboarding workspace, proposes layouts and packs, routes "open with", picks views for values, triages incoming errors into goals. Every such decision is a teagent program: typed, capability-limited, budgeted, journaled, replayable. Consequential changes go through consent or review. Without a model the workspace works fully and deterministically.

**Teams.** An organization keeps a shared workspace (packs, layouts, docs, boards, threads, the review queue) that members join with a role pack and their own overlay on top. Onboarding is the flagship scenario. Work objects (issues, docs, boards, threads) are integrated first (Jira, Linear, Notion over their APIs, as today), native later. The commercial seams (organization, seats, org policy, private catalog, metering, relay, headless runtime, audit export) are types and interfaces from the start, without billing.

## 1. The inversion

### 1.1 Kernel, compositor, clients

```
                ┌────────────────────────── webview (no rights) ──────────────────────────┐
                │  COMPOSITOR = the shell, compiled Dartea, TeaIDE's own code             │
                │  live geometry · drag/resize · focus · keys · scroll · hover · menus     │
                │  Carbon chrome catalog · surface layer: x-editor x-terminal x-diff       │
                │  x-canvas x-preview (native, never re-parented)                          │
                └───────▲ frames (display channel)            commits, events ▼──────────┘
                        │                                                     │
┌───────────────────────┴───────────── core = KERNEL (OCaml, Lwt) ────────────┴────────────┐
│ process table · capabilities (call tables, consent, budgets) · namespace (refs) · bus    │
│ journal (event log) · layout store · pack manager · org policy · model providers         │
│                                                                                          │
│  CLIENTS (interpreted by teagent, each a process):                                       │
│    workspace program (layers → Desktop)   widgets (Live.program → Widget tree)           │
│    agents and decision programs (Session)                                                │
│  DEVICES: integrations (MCP, OpenAPI, core-hosted: agents, os, …), PTYs, LSP, DAP        │
└──────────────────────────────────────────────────────────────────────────────────────────┘
```

The shape is a display server and its clients ([Wayland](https://wayland.freedesktop.org/architecture.html), [Arcan](https://arcan-fe.com/about/)): the compositor is authoritative for what is on screen *now* and reacts to input without asking anyone; clients describe structure and react to committed events. Unlike X11 and like Wayland, input, focus and geometry live in one place, so nothing interactive waits on a round trip.

### 1.2 What maps to what

| Operating system | TeaIDE today | TeaIDE as an OS |
| --- | --- | --- |
| Kernel | `core/`: kernel, log, hub, host, consent, agents | the same, plus `core/os`: process table, refs, bus, layout store, packs, org |
| Display server, compositor | `shell/src/Main.elm` with hard-coded places | the shell as compositor of a declared desktop (section 4) |
| Window manager config (`xmonad.hs`, `init.el`) | none | the workspace program: Elm layers (section 2) |
| Processes | widgets in `Host`, agents in `Agents`, PTYs and processes in `teaide-mcp terminal`, LSP and DAP sessions, MCP servers | one process table with ids, owners, capabilities, usage, lifecycle (section 5) |
| System calls | integration tools with JSON Schemas; `tool.call` | the same, every OS function included (`os.*`, `workspace_os.*`, `packs.*`); nothing the UI does lacks one (section 11.3) |
| Capabilities | `Lang.Calls.plugging (devices t)` gives every widget every tool; consent card for live changing calls | per-pack manifest compiled into a narrowed call table; consent; budgets; org policy narrows further (section 6) |
| IPC | `Teaide.activeFileFeed` (one value for everyone), `teaide-open-file` DOM events, `Widget.embed` | a typed bus: per-viewer focus and selection, typed drag payloads, "open with" routes, channels (section 7) |
| Namespace | `Context.item` (files, lines, selection, symbol, terminal, commit, diff, problem, url, tool result, goal) | `Ref`: one typed reference for everything, with a URI form (section 7.1) |
| Users and sessions | collab people (`owner`, `guest`), viewer settings by browser id | people with per-person arrangement, focus and widget instances; organizations with seats and roles (section 8) |
| Package manager | widgets in `widgets/`, integrations in `.teaide/integrations.json` | packs from git with manifests and a lock file; org catalogs (section 9) |
| Journal | `.teaide/log/events.jsonl` | the same, plus layout commits, process lifecycle, usage samples, workspace builds; audit export (section 10) |
| Init and safe mode | none | last good build and a fallback chain down to the starter pack (section 2.5) |

### 1.3 Invariants

These hold in every phase and every layer; a design choice that breaks one is wrong.

1. **Agents decide and write, people approve.** Code, shared workspace and pack changes, integration writes and access grants reach effect only through the review queue or the consent card. There is no tool that accepts a diff or answers a consent for the person (as today in `core/roster`).
2. **The effect boundary of spec §2.** No generated or third-party code runs in the webview; the webview has no network, files or secrets. The compositor is TeaIDE's own code (section 4.7).
3. **The compositor owns frame-rate interaction.** Drag, resize, scroll, hover, focus, typing and tab switching never wait on the core (section 4.3).
4. **Everything is a tool.** Every capability of the OS is a tool with a schema, reachable equally by the person (palette, keys, widgets), by widgets, by agents and by the model (section 11.3).
5. **Closed catalogs, Carbon only.** Programs compose chrome from the `Workspace` catalog and content from the `Widget` catalog; neither can emit HTML or CSS. Editability never escapes the design guideline ([`design.md`](design.md)).
6. **Deterministic without a model.** No model, offline, or budget spent: the workspace still works fully from the starter pack and manual arrangement (section 11.4).
7. **The system keys stay.** No layer can unbind the palette, Escape, the review queue or safe mode (section 6.3).

## 2. The workspace program

### 2.1 What a layer declares

A layer is a pure function from a context and the desktop below it to a new desktop. The desktop is data: views, layouts, rules, commands, key bindings, status items, routes and settings. Behaviour with state or effects lives in widgets, which are processes the desktop places. This is the split xmonad makes (`xmonad.hs` declares layouts, hooks and keys; xmobar, a separate process, shows dynamic data) and the one VS Code makes (contribution points are declarative JSON with `when` clauses; behaviour lives in extension code).

```elm
module Workspace exposing (..)

-- A layer: how one scope changes the desktop below it.
type alias Layer =
    { name : String
    , extend : Context -> Desktop -> Desktop
    }

type alias Desktop =
    { views : List View          -- everything that can be placed
    , layouts : List Layout      -- named arrangements; the first is the default
    , rules : List Rule          -- placement on events, never re-placement
    , commands : List Command    -- the palette's commands
    , keys : List Binding
    , status : List StatusItem
    , header : List HeaderItem
    , routes : List Route        -- "open with"
    , lenses : List Lens         -- moldable views per kind (section 7.5)
    , settings : List Setting    -- density, font size, editor options…
    }

type alias View =
    { id : String, title : String, icon : Icon, shows : Shows, instancing : Instancing }

-- What a view shows: a widget (a process), a native primitive, or a system view.
type Shows
    = WidgetNamed String
    | Editor EditorOptions
    | Terminal TerminalOptions
    | Review
    | Preview
    | Board
    | Queue
    | Lens Kind                  -- the view registered for the focused object of this kind

type alias Layout =
    { name : String, frame : Frame }

type alias Frame =
    { rail : List String                       -- view ids on the activity rail
    , left : Dock, right : Dock, bottom : Dock
    , center : Center
    }

type alias Dock =
    { grid : Maybe Grid, size : Rem, shown : Shown }

type Center
    = Documents Grid                           -- the editor area
    | Canvas (List Placed)                     -- spec §1: the infinite canvas

-- A split has two or more parts, so a one-part split cannot be written.
type Grid
    = Split Axis ( Weight, Grid ) ( Weight, Grid ) (List ( Weight, Grid ))
    | Stack (List String) String (List String) -- tabs before, the shown one, tabs after

type alias Rule = { on : Trigger, run : Action }

type Trigger
    = Started                  -- the desktop came up for this person
    | Opened Kind              -- an object of this kind was opened
    | Spawned ProcessKind      -- an agent, a dev server, a debug session started
    | Raised Attention         -- something needs the person
    | Entered String           -- a named layout was shown

type alias Command = { id : String, title : String, run : Action, when : When }
type alias Binding = { chord : Chord, run : Action, when : When }

-- Typed `when` clauses over the context (VS Code's context keys, without strings).
type When
    = Always
    | FocusIn String
    | Viewing Kind
    | Not When
    | All (List When)
    | Any (List When)

type alias StatusItem = { id : String, side : Side, rank : Int, shows : StatusShows }

type StatusShows
    = Fact { icon : Icon, text : String, tip : String, run : Maybe Action }
    | ByWidget String          -- a widget whose root is Widget.statusItem

type alias Route = { kind : Kind, matching : Pattern, view : String, rank : Int }
```

Names are placeholders, as in spec §4; the shape is the decision. `Action` is in 2.4, `Context` in 2.3, `Kind` and `Ref` in 7.1.

### 2.2 Layers, where they live, how they combine

| Scope | Where | Committed | Who changes it | How |
| --- | --- | --- | --- | --- |
| Starter | built into TeaIDE (`core/os/starter/Starter.elm`) | with TeaIDE | TeaIDE releases | read-only |
| Organization | `Org.elm` in the org workspace repository (section 8.2), pinned by commit like a pack | in its own repo | the org's builders, through review there | a member's core follows the pinned commit |
| Team packs | git repositories pinned in `.teaide/packs.json` and `.teaide/packs.lock` (project) or in the org workspace (section 8.2); cached by commit hash under `~/Library/Caches/teaide/packs/` | in their own repos | pack maintainers, through review in the pack repo | pack updates are diffs to the lock file |
| Role pack | one of the org's packs, picked per person (backend, frontend, SRE, PM) | in the pack repo | as above | the person's choice, recorded in their profile |
| Project | `.teaide/workspace/Project.elm` and `.teaide/workspace/*.elm` | yes, in the project | everyone with the builder role, through review | a diff like any code |
| Person, all projects | `~/.config/teaide/workspace/Person.elm` | no | the person | edits apply at once; agents' edits are proposals |
| Person, this project | `~/.config/teaide/projects/<project id>/PersonHere.elm` | no | the person | as above |

**Code layers compose as functions.** The core generates the harness for the stack in order:

```elm
desktop context =
    Starter.desktop context
        |> Org.layer.extend context           -- the org workspace's own layer
        |> Incident.layer.extend context      -- team packs, in packs.json order
        |> Backend.layer.extend context       -- the person's role pack
        |> Project.layer.extend context
        |> Person.layer.extend context
        |> PersonHere.layer.extend context
```

Function composition is associative and has an identity (`\_ d -> d`), so adding, removing or reordering a layer is local. This is how nixpkgs overlays compose (`final: prev:` functions applied in order, [manual](https://nixos.org/manual/nixpkgs/stable/#chap-overlays)) and how Emacs loads `site-start.el` before `init.el` ([init file](https://www.gnu.org/software/emacs/manual/html_node/emacs/Init-File.html)). A layer that wants to drop something from below does it with ordinary Elm (`List.filter`), so there is no merge language to learn.

**Settings are keyed values with scopes,** like [VS Code's settings](https://code.visualstudio.com/docs/getstarted/settings) (default → user → workspace → folder) and its [policies](https://code.visualstudio.com/docs/setup/enterprise) that lock a key for everyone. Each layer sets keys; the higher scope wins per key; an organization policy can lock a key, and a locked key resolves to the policy value whatever the layers say. The laws (associativity, identity, idempotence, top wins, lock wins) are property-tested (section 19).

**The person's arrangement is data, not a layer.** It sits on top of the effective desktop (section 3).

**As built (OS-3, 2026-11-22).** The starter is the Classic IDE pack's desktop module (`packs/classic-ide/ClassicIde.elm`, exposing `starter : Layer.Base Model Msg`), not a `core/os/starter/Starter.elm`; it stays where the pack is shipped and its `main` is the starter alone. A layer is a module exposing `layer : Layer.Layer msg`, an opaque type built with `Layer.make name extend` (the author library is `Layer`, not `Workspace`: that name is the files integration's module, and `core/os` is `core/layers`, because teagent has an `Os` library). The core writes the program `<Starter>Workspace` that applies `[ ( path, Module.layer ) … ]` over the starter with `Layer.program`, compiles it with teagent and runs it like a widget whose surface is that name. File-backed until OS-6: the organization's workspace checkout is `<config>/org/` (`Org.elm`, `teams/*.elm`, `roles/<Role>.elm` for the role named in `<config>/profile.json`), the project's `.teaide/workspace/` (`Project.elm` first), the person's `<config>/workspace/` (`Personal.elm` first, then saved layouts; `Person` is a teagent module), the person here `<config>/projects/<name>-<hash>/PersonalHere.elm`; other modules of those folders are their scope's helpers. Settings are not a field of the desktop but `settings.json` per scope (the starter's beside it) and `<config>/org/policy.json` locks, resolved by `Layers.Settings` in the core and given to every layer in `Context.settings` (`Layer.setting key decoder context`); the library honours `statusBar.hidden`. `Context` holds what the core knows (the agents running and needing the person, the branch, the mode, every layer with its state, the layers this program applies, the settings); the focus, the layout, the viewport and the model are per person or per compositor and wait for OS-4. The desktop is one surface per core, so a guest sees the owner's person layers.

### 2.3 Context and rules

`Context` is what a layer may read: a fixed, documented snapshot per person, not arbitrary sources.

```elm
type alias Context =
    { person : Person                  -- id, role pack, seat
    , focus : Kind -> Maybe Ref        -- the person's current file, range, symbol, issue, commit, agent, thread…
    , layout : String
    , agents : { running : Int, needYou : Int }
    , problems : { errors : Int, warnings : Int }
    , branch : Maybe String
    , viewport : Breakpoint            -- Carbon's sm, md, lg
    , packs : List String
    , model : ModelState               -- picked, none, offline, budget spent
    }
```

A layer that needs other data shows it through a widget (`StatusShows.ByWidget`, `Shows.WidgetNamed`), which can subscribe to any source it is granted. This keeps the desktop cheap to evaluate and safe to re-run: it is recomputed only when its context changes (debounced to one evaluation per animation frame, memoized by the context's hash) or its code changes.

**Rules fire on edges, never on levels.** A rule runs once when its trigger happens (a view opens, a debug session starts, an incident needs the person) and never again on re-evaluation, so a rule never fights the person who moved what it placed. This is how [xmonad's `manageHook`](https://xmonad.org/TUTORIAL.html) runs when a window maps and how [i3's `for_window`](https://i3wm.org/docs/userguide.html#for_window) runs when a window appears.

### 2.4 Actions

Commands, key bindings, status items and rules run an `Action`, a closed type the compositor and the kernel interpret (the interpreter pattern):

```elm
type Action
    = Open Ref                          -- route by kind (section 7.4)
    | OpenIn String Ref                 -- in this view
    | Show String | Hide String | Toggle String | Focus String
    | Arrange Arrangement               -- split, move, maximize, float, dock (section 3.3)
    | Switch String                     -- to a named layout
    | Run Tool Value                    -- an integration tool, checked against the layer's manifest
    | Goal String (List Ref)            -- start a goal with context
    | Ask String (List Ref)             -- a read-only question
    | Tell String Value                 -- a message to a widget's inbox
    | Palette String                    -- open the palette on a prefix
    | Steps (List Action)
```

`Show`, `Hide`, `Arrange`, `Switch`, `Focus` and `Palette` run in the compositor with no round trip. `Run`, `Goal`, `Ask` and `Tell` go to the kernel, which checks them against the manifest of the layer that declared them (section 6.2): a team pack's "Post the incident summary" command is `Run slack.slack_send_message …`, which needs that tool in the pack's manifest and, on a live integration, the consent card.

### 2.5 Hot reload, last good, safe mode

- **Watch and rebuild.** The core watches the layer files and the pack cache. On a change it compiles the whole stack (`Lang.compile_modules` with the `Workspace` library), evaluates the desktop once in a budget (1 M interpreter steps), and on success sends the new desktop to every attached compositor as a frame diff. The page is not reloaded; arrangements and widget models survive (the arrangement is data; widget models are kept when their type did not change, spec §8 item 9).
- **Last good.** The core keeps the last stack that compiled *and* evaluated: its sources' hashes and the compiled modules, in `.teaide/os/last-good/`. A layer that does not compile, or a desktop that crashes or runs out of budget, leaves the last good desktop running; the compiler report or the typed failure shows as a problem on the layer's file and as a toast with "Open the layer" and "Revert to last good". This is xmonad's recompile behaviour: `mod-q` recompiles, and a failed compile shows the errors and keeps the running window manager ([xmonad FAQ](https://wiki.haskell.org/Xmonad/Frequently_asked_questions)).
- **Fallback chain.** If even the last good desktop fails (it read a context it never saw before), the core drops layers from the top until one evaluates: person here → person → project → role pack → team packs → org → starter. The starter always evaluates; a property test generates broken layers and checks the effective desktop always comes from a compiling prefix (section 19). This is a bootloader's fallback entries, Emacs's `-q` ([initial options](https://www.gnu.org/software/emacs/manual/html_node/emacs/Initial-Options.html)) and Arcan, which runs its window manager as a script and switches to a fallback script that adopts the running clients when the first one fails ([Arcan wiki](https://github.com/letoram/arcan/wiki)).
- **Safe mode on demand.** `teaide --safe`, `?safe=1`, or the palette command "Restart in safe mode" starts with the starter only. The status bar shows which layers are off and why.
- **Journal.** `workspace.built {stack, hashes}`, `workspace.failed {layer, failure}` and `workspace.fell_back {to}` are logged, so a timeline shows which desktop was running when.
- **As built (OS-3, 2026-11-22).** The core looks at the layer files every 100 ms (and at once after an accepted proposal) and rebuilds the stack when a source changed: the whole stack first; if it fails, the last good stack (kept in `.teaide/os/last-good/stack.json` across restarts) when it builds, else the longest prefix that does (`Layers.Stack.resolve`, property-tested with a model of building and with teagent on random broken layers). The layer to blame is read from the compiler's report when it names one (so a broken layer with a last good stack costs two builds), else found by building prefixes down from the top. A layer fails to build when it does not compile, does not start or draw, does not draw a desktop, or binds ⌘P, ⌘⇧P, Escape or Space (`layer.binds_system_key`). The page is never reloaded and never blank: the shell draws the stack's surface once it has a tree and the starter's own surface until then, and a stack that stops building keeps its last frame. The failure shows in the starter's status bar ("Project layer does not build") and its Workspace view (every layer with its state and the compiler's report); there is no toast with "Revert to last good" yet. `teaide core --safe` builds the starter alone (`workspace.built {mode: safe}`); `?safe=1` and the palette's "Reload in safe mode" draw the starter alone in one window; "Restart in safe mode" as a system key is not built. Measured (Apple M5, headless Chrome, load average 11–16): save to painted 89–240 ms over seven saves, a broken layer to the status bar saying so 203 ms, an accepted proposal to painted 112 ms (decisions.md has the runs on battery and under heavy load).

### 2.6 Changes go through review

- **Agents' changes to project layers or packs** are diffs like any code: they reach the queue with the evidence card. The card for a workspace change adds two things the core computes in a sandbox: a **preview** (the proposed stack compiled and evaluated, the resulting desktop drawn as a static snapshot next to the current one: "adds a status item *Deploys*; adds the layout *Incident*") and a **capability diff** (section 6.2: what the change lets the layer call that it could not before).
- **Proposals to a person's own layer** come through `os.propose_layer {scope, source}` (a changing tool): the queue shows the same preview; Accept writes the file. The person's own edits to their layer need no review.
- **Shared org workspace changes** are pull requests to the org's workspace repository, reviewed by people with the approver role there (section 8.2).
- **As built (OS-3, 2026-11-22).** `os.propose_layer {scope, source}` is a tool of the core-hosted `os` integration (`core/widgets/proposals.ml`) for `person`, `person_here` and `project`; org, team and role layers are refused (`not_proposable`). The core builds the stack with the proposed source apart from the running one and, next to it, the current stack under the same data, and logs `layer.proposed` with what differs (`adds`, `removes`, `alters` of status items, views, layouts, commands, bindings, header items, rules), the status bar before and after, and the capability diff: the integration modules it now imports, the widgets it now places, the keys it now binds. The review queue's card shows them with the source; Accept and Decline are the owner's own commands (`layer.accept`, `layer.decline`), so no tool and no guest settles a proposal. The tool reads, not changes: it changes nothing until the person accepts, so an agent's call needs no consent card on top of the review, and proposing the same source again adds nothing. A project-scope proposal is written into the working tree on Accept, not staged as a diff of a goal branch.

### 2.7 The starter pack, the canvas, role packs

The starter pack is the IDE of [`research/visual.md`](research/visual.md) written as a layer: the header (project and branch menus, command centre, review queue, notifications, people), the rail (Explorer, Search, Source control, Agents, Run and debug, Tests, Widgets; Integrations and Settings at the bottom), the left dock (17 rem), the agent pane on the right (25 rem), the bottom panel (Problems, Terminal, Tests, Output), the editor grid in the centre, the status bar items of visual.md 2.7, today's key bindings (Space and ⌘P, ⌘⇧P, ⌘T, ⌘\, ⌘1–3, J/K/A/R in the queue, E, Esc), the routes (a file to the editor, a diff to a review tab, `localhost` URLs to the preview) and Auto as the lens of last resort.

Its layouts: **Code** (mockup a), **Review** (mockup b), **Screens** (mockup c: Overview, HTTP, Quality, Codebase), and **Canvas**: the agents board and widgets on X6 with zoom levels, which is spec §1's canvas as `Center.Canvas`. A person who prefers the canvas makes it their default layout; nothing else changes.

Role packs (backend, frontend, SRE, PM) are layers an organization writes on top of the starter: which views are on the rail, which widgets the layouts show, which routes win. Section 8.2.

**As built (2026-11-23): a second starter, the Tiled pack.** A starter is a pack, and the core runs a stack per starter it ships (`classic-ide`, `tiled`; `Host.workspace.starters`), each with its own `<Starter>Workspace` program, last good stack and `workspace.context`; the person's and the organization's layers apply over whichever starter the person runs, and a layout saved as code over one starter (`<Starter>Layout<Name>`) applies over that starter only. `packs/tiled/Tiled.elm` is the tiling window manager's take on the same IDE: no rail and no docks, the centre `Center.Tiles` (below and §3.3), a status line as the only bar, keys after a leader. dev.md has its key map; decisions.md, "The Tiled pack", the as-built details.

**As built (2026-11-23): a third starter, the Live tiles pack.** `packs/tiles/Tiles.elm` (`?workspace=tiles`; the Tiled pack's display name is now "Tiling WM", its id unchanged) is TeaIDE as a start screen of live tiles: the centre is `Center.Start` (below and §3.3), no rail, no docks, no status bar; one 48 px bar on the start screen and a 32 px bar over an app. The core builds it lazily like the Tiled pack (`Host.workspace.starters = [classic-ide; tiled; tiles]`). dev.md has its keys; decisions.md, "The Live tiles pack", the as-built details.

## 3. Direct manipulation and code

### 3.1 Precedents

| Product | Where defaults come from | What the person's changes are | Reset | Changes as code |
| --- | --- | --- | --- | --- |
| VS Code | contribution points (`viewsContainers`, `views`) in extensions ([reference](https://code.visualstudio.com/api/references/contribution-points)) | per-view location overrides kept apart from the contributions, keyed by view id; the grid's sizes as a snapshot ([custom layout](https://code.visualstudio.com/docs/editor/custom-layout)) | "Reset Location" per view, "Reset View Locations" | profiles bundle layout, settings and keys ([profiles](https://code.visualstudio.com/docs/editor/profiles)) |
| JetBrains | each tool window's default anchor | anchor, order, weight and view mode per tool window, kept in the project's workspace file ([tool windows](https://www.jetbrains.com/help/idea/tool-windows.html)) | "Restore Default Layout" | Window \| Layouts: "Save Current Layout as New…", "Store Current Layout as Default" |
| Eclipse RCP | perspective factories in code | the whole e4 application model persisted, user changes inside it ([modeled UI](https://wiki.eclipse.org/Eclipse4/RCP/Modeled_UI)) | "Reset Perspective" | "Save Perspective As…"; upgrades that change the model clash with persisted state (`-clearPersistedState`) |
| Zed | settings (`project_panel.dock`, default widths) | the centre pane tree and docks serialized per workspace in SQLite; "Dock left/right" writes the setting into the person's settings file ([configuring](https://zed.dev/docs/configuring-zed)) | — | the settings file |
| i3 / sway | the config file | the live container tree | restart | `i3-save-tree` dumps the tree to JSON, edited and loaded with `append_layout`, whose placeholders "swallow" windows by criteria ([layout saving](https://i3wm.org/docs/layout-saving.html)) |
| tmux | the config and `select-layout` presets | the live layout | `select-layout` | the layout string, tmuxinator and tmuxp files ([man](https://man.openbsd.org/tmux.1)) |
| Emacs | `init.el` | Customize | `M-x customize` resets | Customize writes `custom-set-variables` into the init file ([easy customization](https://www.gnu.org/software/emacs/manual/html_node/emacs/Easy-Customization.html)) |

**The pick:** VS Code's and JetBrains' model for what the person changes (a delta keyed by stable view ids over the program's defaults, plus a snapshot for geometry), JetBrains' and i3's model for saving it as code (named layouts; a generated layer the person edits), Eclipse's lesson as what to avoid (never persist the whole model: an upgrade of the defaults must not fight a stored copy of them).

### 3.2 Defaults are code, the arrangement is data

```
effective frame = Arrangement.apply (person's arrangement for this layout) (Desktop.frame of the layout)
```

The **arrangement** is per person and per named layout:

| Part | Kind | Keyed by |
| --- | --- | --- |
| Placements: which stack a view lives in, at what index; floating with a rectangle; on the rail only; hidden | delta | view id |
| Stacks the person made (splits of a dock or the centre) | delta | a stack id the compositor mints |
| Sizes of docks and split weights | snapshot | dock name, split id |
| Documents in the centre (open files, diffs, reviews, screens, and their groups) | snapshot | per device |
| The shown tab per stack, the zoomed (maximized) stack | snapshot | stack id |

`apply` is total: a placement that names a stack the program no longer has falls back to the view's default placement; a view the program no longer declares is not shown and its entries stay dormant (as JetBrains keeps the settings of an uninstalled plugin's tool window), so uninstalling and reinstalling a pack restores where its views were. A view the program adds appears where its defaults or rules put it.

### 3.3 Operations

The compositor applies these at frame rate and commits them when the gesture ends; the kernel stores them. Mature names, mature behaviour:

| Operation | Gesture | Precedent |
| --- | --- | --- |
| Move a view to a stack, before a tab | drag a tab or a view title onto a tab strip | VS Code, Zed, JetBrains |
| Split: open in a new stack beside, above, below | drag onto a stack's edge (drop zones), or ⌘\ | VS Code editor groups, i3 split |
| Move to a dock, or out of it | drag onto a dock, or the view's menu "Move to…" | VS Code "Move view", JetBrains "Move to" |
| Resize | drag a sash (the 1 px line with a 4 px hit area of visual.md 2.4) | all |
| Maximize, restore | double-click a tab strip, or ⌘K ⌘M | VS Code "Toggle Maximized Editor Group" (⌘K ⌘M), JetBrains' maximize tool window (⇧⌘') |
| Float, dock again | the view's menu "Float"; drag out of the window | JetBrains floating mode |
| Pin to the rail, unpin | the view's menu, or drag onto the rail | VS Code activity bar, JetBrains stripe |
| Hide, show | the view's close, the rail, the palette "Show …" | all |
| Switch layout | the layout menu in the header, the palette, a key | JetBrains layouts, Eclipse perspectives |

Invariants, property-tested over random operation sequences (section 19): a split has at least two parts; no split directly inside a split of the same axis; weights are positive; every view appears at most once in a frame; every stack has a shown tab; `apply` of an empty arrangement is the default frame; an operation and its undo give back the arrangement; operations never lose or duplicate a view; normalisation is idempotent; serialisation round-trips.

**As built (2026-11-23): a tiled centre.** A frame's centre may be `Tiles spaces` instead of `Documents refs` (`core/widgets/lib/Desktop.elm`): up to nine workspaces, each a name, a layout (`Tiled tiler axis | Monocle tiler axis`, tilers dwindle, master and even), the tiles it starts with (`ViewTile id | DocumentTile ref`) and the kinds of document it takes (i3's `assign`). The person's tiling is one snapshot per sheet (`layout.commit` `tiled {spaces: [{space, tiler, axis, zoom, tiles, focus}], current}`), kept by person and form like every sheet; a tile is a key (`view:<id>`, `view:<id>~n` for another terminal, `tab:<document>`), each on one workspace once; the tree is derived from a workspace's order and layout (`shell/src/Tiling.elm`, xmonad's model: a new tile goes before the focused one and takes the focus, a removed focused tile gives it to the next), so there is no free tree to normalise. Its splits are keyed by workspace, layout and place and their panes by position, so dragged sizes stay with the place. The operations (`Action.Arrange`: focus, swap and resize by direction, show and send to a workspace, promote, step, lay out, monocle, the other axis, close, spawn, open the next document in a new tile) run in the compositor and commit once each; a gap is an `x-split` sash (120 Hz, nothing to the core until one commit). Property-tested (`test/pbt/layout/pbt_tiling`, the shell's module interpreted): every tile once after any sequence, the focus a tile of its workspace, rectangles that tile the area, directional focus that comes back, layouts that keep the tiles and the focus, a tile sent away and back, the saved form reading back as itself.

**As built (2026-11-23): a start screen.** A frame's centre may also be `Start groups`: groups of pinned live tiles, each a `Pin` (a view, a document, a palette command, an agent's goal, an Ask thread, an integration) and a `Widget.TileSize` (small 1×1, medium 2×2, wide 4×2, large 4×4). The person's start screen is one snapshot per sheet (`layout.commit` `start {groups: [{name, tiles: [{key, size}]}]}`; the core keeps every key once across the groups, the first kept, and no group empty; reset drops it), per person and form of device. A tile is a key (`view:<id>`, `tab:<document>`, `command:<id>`, `agent:<goal>`, `thread:<id>`, `integration:<name>`). A group is packed on a grid six cells wide (four on a phone) by first fit in 2×2 blocks read row by row, so the same tiles and width always give the same places and a resize that does not fit flows the group without losing a tile (`shell/src/Mosaic.elm`, pure Elm, property-tested by `pbt_mosaic`, the shell's module interpreted); groups flow in as many columns as the window holds and the screen scrolls vertically. The operations (pin, unpin, resize, move within or between groups or into a new one, rename, remove a group) run in the compositor and commit once each; a drag is `x-start`'s at frame rate (the lifted tile follows the pointer by two CSS properties, the cell under the pointer reaches Elm only when it changes, the others move out of the way by CSS transitions) and commits once on the drop.

The operations are one Elm module (`Arrange.elm`) compiled into the shell and interpreted in the core, the spec's "two executions of one language" with its parity tests. The arrangement's JSON shape is described once in `protocol/schema`; the core parses a commit into its own type (`Os.Arrangement.parse`, section A) before storing it, so a malformed commit is refused, not stored.

### 3.4 Rules place, people move

When a program and the person disagree, the person wins: a rule places a view when its trigger fires and never again; a program's new default moves only views the person never moved; "Reset location" on a view drops its entry so the default applies. A program that wants to change everyone's arrangement (a team moves Problems to the right) changes its default, and only people who never moved Problems see it move. This is what VS Code does with contributed view locations.

### 3.5 Persistence, sync and devices

- **Commits, not motion.** The compositor sends `layout.commit {layout, change}` once per finished gesture (drop, sash released, close). The kernel logs it as `layout.committed {person, device, layout, change}`, so an arrangement is a fold of the log (spec §14) and the timeline can show the arrangement at any moment.
- **Compaction.** The kernel keeps a snapshot per person and layout in the layout store and folds the tail; the log keeps the commits.
- **Per person, per device.** Placements, stacks and sizes follow the person across devices; the documents snapshot is per device (a laptop and a large display open different files), as VS Code windows do.
- **Sync.** Placements are a map of last-writer-wins registers keyed by view id, with a hybrid logical clock per commit ([LWW register](https://inria.hal.science/inria-00555588)): two devices that move different views both keep their moves; the same view moved on both ends up where the later move put it. Locally the layout store is a file; with an account it syncs through the relay (section 15).
- **Identity.** Today a viewer is a random id in the browser's `localStorage`. Arrangements are keyed by the person (the owner's launch token or the guest's invite token, `core/collab/people`) and the device (the viewer id).
- **As built (2026-11-21).** `core/layout/store.ml`: the server takes the person from the socket's principal (owner, invited guest, or a paired phone as the owner on its device), logs `arrangement.committed {person, device, form, layout, changes}` once per gesture, keeps the fold as a snapshot in `.teaide/layout/arrangements.json` and folds only the log's tail at start. The sheets (sizes, docks, picks, placements, zoom) are keyed by person and form of device (desktop, tablet, phone), so they follow the person on every device of a form; the documents by person and device. Other sockets of the same person get the new arrangement after each commit. The LWW registers and the relay sync are not built; the store is local. Details and measurements: `decisions.md`, the pack's compositor.

### 3.6 Save as code, reset, named layouts

- **Save layout as…** (the layout menu, the palette): the compositor sends the effective frame; the kernel writes a layer to the person's file that adds a layout of that name, generated as readable Elm (the effective frame as a `Frame` value), then clears the arrangement entries the new default already expresses. As `i3-save-tree` does, the output is code the person edits.
- **Save as the project's layout**: the same layer text, proposed as a diff to `.teaide/workspace/Project.elm` through review.
- **Reset layout**: drops the person's arrangement for that layout. **Reset location** on a view drops one entry.
- A saved layout is a named entry like JetBrains' layouts; a team's layouts come from its packs.
- **As built (2026-11-21).** Save layout as code and Reset layout are in the pack's layout menu and the palette, Reset location in a view's menu. Saving does not yet clear the entries the new default expresses (Reset does); Save as the project's layout is not built.
- **As built (OS-3, 2026-11-22).** Save writes `<Pack>Layout<Name>.elm` into the person's layers (`<config>/workspace/`): a layer whose `extend` is `Layer.withLayout layout`, so the layout of that name below it gives way and a new name is added; the compositor no longer merges anything. The frame comes from `Placement.frozen` (each stack showing the person's pick, each split at the person's sizes), and a property test checks the round trip: the saved layer over the program with no arrangement shows what the program with the arrangement showed.

## 4. Rendering: the compositor and its clients

### 4.1 Today

- Dartea compiles Elm to JS without a virtual DOM: the static part of a `view` becomes a `<template>` cloned once per instance, the dynamic parts are holes compared by reference and written in place; keyed lists use a longest-increasing-subsequence diff with `moveBefore`; rendering is batched to animation frames; events are delegated to the program's root (`~/Home/dartea/docs/block-dom.md`, `runtime-top.md`). js-framework-benchmark puts it at 1.18 of vanilla, Elm at 1.52 (README).
- Built-in screens (board, queue, palette, Code, Composer, Notices) are compiled into the shell. Runtime widgets are interpreted in the core (`core/widgets/host.ml`); the core diffs each new tree against the last with `Wire.diff` and sends `widget.tree` or `widget.patch`; **both are appended to the persisted log** (`append t (Widget_patch …)`).
- In the shell, `shell/www/connect.js` applies a patch to its copy of the JSON tree (copying only along the path), then hands the **whole** tree to Elm as a `widget.tree`; Elm decodes it with `Widget.fromWire` and renders it again. The patch saves bytes on the socket; the decode and render are O(tree) per update.
- Every frame goes through the port as it arrives; there is no coalescing per animation frame and no backpressure.
- Lists are positional unless the renderer keys them; the Explorer bug of 2026-11-18 (decisions.md: "Dartea patches non-keyed children by index") was a tree drawn without keys.
- Measured: keystroke to paint p95 9 ms in the editor; the terminal 8.3 ms; widget update budget 50 ms (`perf.mjs`), which 138 demo widgets put at its edge (decisions.md, 2026-11-20).

### 4.2 The split

The compositor (the shell, compiled, TeaIDE's own code) owns:

- the desktop as the kernel last sent it, the person's arrangement, and the **live geometry** computed from both;
- input: keys (it resolves bindings locally from the desktop's `keys`), pointer, drag and drop with drop zones, sashes, scroll, hover, focus;
- the chrome catalog: header, rail, docks, tab strips, stacks, status bar, menus, palette, toasts, modals of the system, in Carbon;
- the surface layer of native primitives (4.5);
- local actions (`Show`, `Hide`, `Arrange`, `Switch`, `Focus`, `Palette`), applied at once and committed afterwards.

Clients (the workspace program, widgets) describe structure and react to committed events. They never see pixels, sizes or pointer positions: a widget's tree is laid out by CSS in the compositor (Carbon's grid, container queries for narrow panes, design.md §2–3), so resizing a pane needs no client at all. Wayland needs a configure and acknowledge handshake for every resize because its clients draw their own pixels ([xdg-shell](https://wayland.app/protocols/xdg-shell)); TeaIDE's clients send structure, so it does not.

As built (2026-11-21): a pack's view (`.wb-view`) and every table are size containers; a widget made for a page reads in a 17 rem dock through their queries alone (fields inset like text, one grid column, tables that give up width before they scroll), and the compositor's density (`Widget.Density`, carried by the drawing hooks) picks Carbon's `xs` rows and text-only empty states for a pack. No widget knows where it is drawn (decisions.md, "The Classic IDE pack's content half").

### 4.3 What never crosses the wire

| Interaction | Where it is handled | What crosses, and when |
| --- | --- | --- |
| Pointer moves, hover, tooltips | compositor | nothing |
| Dragging a tab, a pane, a sash; drop zones | compositor at frame rate | one `layout.commit` after the drop |
| Scrolling a pane, a table, a canvas | the element or the compositor | nothing (scroll positions are per device state kept in the compositor) |
| Switching tabs, opening a dock, maximizing | compositor | one `layout.commit` |
| Focus moving between panes and inside a widget | compositor | `focus.set {kind, ref}` when the focused *object* changes, coalesced to one per frame, never awaited |
| Typing in the editor | `x-editor` (CodeMirror) | collab room updates and LSP calls on their own sockets (spec §2 item 7), never the widget path |
| Typing in the terminal | `x-terminal` | bytes on `/pty` |
| Typing in a widget's field | the field element | the text on Enter or on change, as the widget asked (`Field`, `TextInput`) |
| Folding a tree node, paging a table | compositor (`Wiring.folds`, `x-paged`) | nothing, or the fold to the widget when it owns folds |
| Palette filtering of known commands, files recently used | compositor | the query only for remote searches (files, symbols, tools) |
| Key bindings that run local actions | compositor | nothing |
| Animations, the inline loading of a running agent | compositor (CSS, Carbon motion) | nothing |

### 4.4 The display channel

Frames move off the persisted log onto a **display channel**, a reply class like today's `reply` frames that is not journaled. A frame's content is derived from the journal and the processes, so storing it is redundant, and today every widget refresh grows `events.jsonl`.

- **Surfaces.** Each visible client has a surface id: the desktop, each widget instance, each system view. The compositor attaches with `display.attach {surfaces: [{surface, have}]}`, `have` being the version it still holds (connect.js keeps the last tree of every surface it saw).
- **Frames.** `frame {surface, version, base, edits}`: edits from `base` to `version`, or a full tree with `base = 0`. The kernel sends a diff from what the compositor has, a full tree only when it no longer has that base.
- **Acknowledged, one in flight.** The compositor acknowledges the versions it painted, once per animation frame (`display.acks [{surface, version}]`). The kernel keeps at most one unacknowledged frame per surface; views computed meanwhile replace the pending one, and the next frame is the diff from the acknowledged version to the latest. A slow webview gets fewer, larger frames instead of a queue. This is the discipline of Wayland's frame callbacks ([the Wayland book](https://wayland-book.com/surfaces-in-depth/frame-callbacks.html)) and of RFB's client-requested updates ([RFC 6143](https://www.rfc-editor.org/rfc/rfc6143)).
- **Coalesced per animation frame.** connect.js collects the frames that arrive within a frame and delivers them to Elm once, as a list, with superseded frames of the same surface folded together.
- **Structural patching, rendering O(change).** The compositor renders a widget straight from its wire JSON, node by node, each node behind `Html.Lazy` with the node's JSON and its path (a string) as arguments. connect.js already applies edits by copying only along the path, so an unchanged subtree keeps its JS identity and its lazy node is skipped by reference; a one-leaf change re-renders the nodes on its path and nothing else. The full-tree decode in `Widget.fromWire` per update goes away. Dartea is asked to guarantee and benchmark this (R-D8).
- **Keyed children are required.** Every list primitive of the catalog (table rows, list items, tree branches, tabs, canvas nodes, kanban cards, timeline entries) renders its children with `Html.Keyed`. A widget gives keys with `Widget.keyed : List ( String, Widget msg ) -> …` or through primitives whose items have ids; Auto uses the ids it already finds. A list without keys is allowed only for static structure and draws positionally. `Wire.diff` is asked to diff keyed arrays by key, with moves (R-T21); until then a reorder is a splice, which costs bytes but keeps identity, because the renderer keys by the items, not by the edit.
- **Visibility and lazy mounting.** The compositor reports `surface.visibility {surface, shown | hidden}` for surfaces in hidden tabs, collapsed docks, unshown layouts and cards scrolled out of view (today's `x-lazy`). For a hidden surface the kernel keeps the process running (its model follows its sources) but computes no view and sends no frame; when it is shown again it computes one view and sends the diff from the compositor's `have`. Hidden surfaces have no DOM. This is how Wayland stops sending frame callbacks to occluded surfaces, and how browsers throttle background tabs.
- **Reconnect.** On reconnect the compositor attaches again; the kernel answers with diffs or full frames for visible surfaces. `log.since` still restores everything that is journaled.
- **Granularity of the desktop.** The desktop is one surface; its diffs are small (a status item changed) and rare (context changes, code reloads).
- **As built (OS-2, 2026-11-21).** A surface is a widget, by its id (a pack's desktop is its program's widget). A frame is the reply `display.frame {surface, version, base, edits}`; a full tree is the one edit that sets the root (`base = 0`). Versions come from one counter per core seeded with its start time in microseconds, so a restarted core never repeats a version an earlier one gave; the kernel keeps the last four frames of a surface to diff from what an attaching compositor holds (`core/display`). The compositor shows a surface exactly while an `<x-surface surface="Name">` marker of it is in the document (`shell/www/display.js`): the marker sits next to every drawn widget (a card the lazy grid revealed, a screen, a pack's shown view, a document tab, an embed), so lazy cards, stacks that draw only their shown view and hidden layouts report themselves. The log keeps `widget.live {widget, shape, parts}`, written when a build's first view draws and when its shape changes: screen (with its title) or card, and whether it holds a terminal, finds in files or embeds others, which is all the shell read from trees before (the side navigation, the Terminal and Find in files commands, embedders). The renderer decodes two levels of a tree; deeper nodes stay `Wired` (JSON and path) and are drawn behind `Html.Lazy.lazy8` with the wiring's fields as arguments: the program's hooks (a top-level constant), the widget, the scope, the folds, the embeddable widgets (only for a widget that embeds) and the compositor (only for a pack's own programs, whose compositor carries the shell's state and so draws again with each view). Patterns that read a child's shape (a stack's labelled column, a page's header, a card's title, a table cell) look through `Widget.peek`.

### 4.5 Native primitives in a surface layer

The editor, terminal, diff and merge, canvas and preview stay native for latency (their data comes over their own channels), and become views the program places and configures like widgets (`Shows.Editor { … }`, `Shows.Terminal { … }`). Their internal state (cursor, undo, scroll, xterm buffer, CodeMirror view, iframe history) must survive any rearrangement. Re-parenting a DOM element destroys an iframe's page and, in most frameworks, recreates a custom element; `moveBefore` keeps state in Chrome but WebKit (Tauri's webview on macOS) must be checked.

So the compositor keeps native primitives in one **surface layer**: a flat keyed list of elements positioned over their slots (a slot is an empty box in the layout; a `ResizeObserver` gives its rectangle). Moving a pane moves the slot; the element only changes its position. A primitive in a hidden slot is hidden (`content-visibility: hidden`), not destroyed. This is how VS Code keeps webviews alive across editor groups: an overlay positioned over a placeholder ([`overlayWebview.ts`](https://github.com/microsoft/vscode/blob/main/src/vs/workbench/contrib/webview/browser/overlayWebview.ts)). Today a moved editor tab recreates its element and relies on the collab room outliving it by a second (decisions.md, editor groups); the surface layer removes that dependence.

**As built (2026-11-21).** `shell/www/layer.js`: `<x-layer>` holds the pack's dock views (`view:<id>`) and editor tabs (`tab:<key>`, `tab:<key>@<group>` for a copy in a later group) as surfaces; `<x-slot surface="key">` marks where each goes; a surface is positioned over its first shown slot in the `ResizeObserver` callback or a microtask after Elm's update, so in the same frame, and hidden (not destroyed) when its slot is gone. An `x-editor` moved to another group keeps its element and undo history, an `x-terminal` moved to another dock keeps its element and pty, both checked by `===` in `workspace-pack.mjs`. Floating views (`x-float`) are surfaces over a panel's slot. WebKit (Tauri) is not checked yet; nothing is re-parented, so `moveBefore` is not needed.

**As built (2026-11-23), the tiled centre.** Every tile's surface lives in the same layer: a document tile's editor is its tab's surface (`tab:<key>`, every tab drawn and none hidden by its group, `Code.Editing = Tiling`), a view tile's is `view:<key>`; surfaces of tiles on other workspaces, and of the tiles monocle hides, stay in the layer, placed away, without their display marker, so switching workspaces, swapping, moving, sending a tile elsewhere and back or changing the layout never recreates an `x-editor` or an `x-terminal` (checked by `===` and the pty count in `workspace-tiled.mjs`). A pointer pressed in a surface says `surface-focus`, which focuses its tile; the compositor puts the keyboard's focus into the focused tile's surface (`TeaideLayer.focus`).

**As built (2026-11-23), the start screen.** An app opened from a tile is a surface of the same layer under the app's slot: a view's `view:<id>`, a document's `tab:<key>` (`Code.tiled`: every tab a surface). The surfaces of the recent apps stay in the layer, placed away and without their display marker while Start or another app shows, so going back and forth, and the ⌥Tab switcher, never recreate an `x-editor` or an `x-terminal` (checked by `===` and the pty count in `workspace-tiles.mjs`). The start screen itself is not a surface: it is drawn only while it shows, and a tile's live face carries the display marker of the widget it summarizes, so the core computes views only for the widgets of tiles on screen.

### 4.6 Budgets

Measured on the reference machine (Apple M5, headless Chrome, on power) by tests in section 19; each is a failing assertion, not a target.

| What | Budget | How measured |
| --- | --- | --- |
| Dragging a pane, a tab or a sash | 120 Hz: p95 frame interval ≤ 9.2 ms, compositor work ≤ 4 ms per frame, no long task | CDP trace during a 2 s scripted drag |
| Messages to the core during a drag | 0 until the drop, then exactly one `layout.commit` | socket frame counter |
| Native element identity after a move | the same `x-editor` / `x-terminal` object; no new pty attach | `===` on the element, pty attach counter |
| Keystroke to paint in the editor | p95 < 16 ms with 120 surfaces mounted and 20 visible updating at 1 Hz | `editor.mjs` extended |
| One leaf of one widget changes | ≤ 1 ms render work; DOM mutations = the changed nodes | CDP trace, `MutationObserver` |
| Incoming frames | ≤ 4 ms main thread per animation frame with 100 surfaces updating; ≤ 1 delivery per frame | CDP trace |
| Widget event to painted update | p95 < 50 ms (today's budget), < 80 ms with 120 surfaces | `perf.mjs` extended |
| Hidden surfaces | 0 view computations, 0 DOM nodes | core counter, DOM count |
| Rendering in the log | 0 bytes per refresh | `events.jsonl` size across a 60 s run |
| Switching layout | ≤ 100 ms to paint, from held frames | CDP trace |
| Desktop evaluation | ≤ 5 ms p95 in the interpreter, cap 1 M steps | core histogram |
| Workspace hot reload | save to applied ≤ 500 ms p95; a broken layer to last good within the same | e2e timer |
| Cold start | ≤ 1 s to interactive (today's budget) | `perf.mjs` |

### 4.7 Should reviewed code be compiled to JS for the shell?

The question: a person's own layers and team packs that passed review could be compiled by Dartea into the shell instead of interpreted in the core.

**Gain.** Interpretation costs about 21 ms for a 200-row view today (decisions.md); compiled JS would be one to two orders faster, and an event would skip the socket round trip.

**Cost.**
- *Review is not a security boundary.* A merged pack is still third-party code; reviewers miss things; a pack's later version is new code.
- *The webview is the most privileged place for UI.* It holds the session token in its URL and draws the trusted surfaces (consent, review). Compiled Elm with `Html` can build an `<img src>` that leaks data, or a lookalike consent card; compiled Elm with ports or `Http` can reach the network.
- *Two executions of every pack* double the parity surface (spec §13's risk).
- *The gain lands on the wrong path.* Frame-rate interaction is the compositor's, not a client's (4.3). What clients spend is dominated by data and transport, which 4.4 fixes.

**Recommendation: one execution for clients, interpreted in the core.** Trust tiers change what a program may *call* (its manifest), never *where it runs*. Only TeaIDE's own code (the compositor, system views, the starter's chrome renderer) is compiled into the shell, as today.

**Kept open, behind a measurement.** If after R-T6 and 4.4 a real widget's view still costs more than 8 ms p95 per update, add a *pure worker tier*: Dartea compiles the widget's `view` against an allow-list of modules (no `Html`, `Browser`, `Http`, ports or kernels; R-D10), it runs in a Web Worker served with `Content-Security-Policy: default-src 'none'` (no network, no DOM), and its only output is `Widget` data the compositor parses. Effects still go to the core. This is Figma's plugin model, where plugin code runs in a sandbox with only a message API to the page ([Figma's plugin system](https://www.figma.com/blog/how-we-built-the-figma-plugin-system/)). Not built before the measurement asks for it.

## 5. Processes

### 5.1 The process table

One table in the kernel holds everything that runs on the person's behalf. Today these live in five places (`Host.entries`, `Agents`, the terminal server's sessions and processes, the LSP and DAP sessions, the hub's MCP children).

| Kind | Examples | Started by | Resource use read from |
| --- | --- | --- | --- |
| Agent | a goal's planner and parts, Ask sessions, decision programs (section 11) | a person, a schedule, another agent | tokens (`budget.tick`), interpreter steps, wall time |
| Widget instance | `Status`, `SentryIssues` for one person | the desktop when its view is shown, or resident | steps per update and view (`Widget_view`, `Widget_update` histograms), model size, frames and bytes |
| Workspace program | the desktop of one person | the kernel | steps per evaluation |
| PTY | a terminal tab | a person, a widget | pid: CPU, RSS |
| Running program | `npm run dev` | a person, a widget, an agent | pid: CPU, RSS, port |
| Language server, debug session | ocamllsp, js-debug | the core on demand | pid: CPU, RSS; latency per method (`lsp_status`) |
| Integration server | `teaide-mcp jira`, a remote MCP session | the hub | pid or connection; calls, errors |
| Test run | `tests_run` | a person, a widget, an agent | pid, duration |
| External agent | a pull request from Claude Code, Codex, Cursor or Copilot under review (section 15) | GitHub | provenance only |

Each entry: a pid (typed, minted by the kernel), the kind with its own ids, the owner (a person, a pack, a parent process, the core), the parent pid, the granted capabilities, the state, the usage, when it started. The OCaml sketch is in appendix A (`Os.Process`).

### 5.2 Lifecycle, instancing, supervision

- **States:** `Starting | Running | Suspended | Exited of status | Crashed of reason`, one constructor per state with its data; signals `Suspend | Resume | Terminate | Restart`. A widget suspends by not running its listens and views; a PTY or program by `SIGSTOP`/`SIGCONT`; an agent by cancelling at its next call (resuming needs R-T14).
- **Instancing**, declared by a view: `Shared` (one process for the project: a team dashboard) or `PerPerson` (one per person: anything that follows the person's focus, such as Types, Timeline, the Debugger). Today every widget is shared and `editor.focused` is "one value for everyone: the last one to switch wins" (decisions.md); `PerPerson` fixes that.
- **Residency:** `OnDemand` (started when first shown, suspended when hidden for a while, as Android stops a hidden activity) or `Resident` (keeps running unseen: watchers, alerts; what keeps working in the headless runtime, section 15).
- **Supervision.** A widget that crashes shows the error in its pane and does not affect others (spec §8); the kernel restarts it on the next source change with a backoff, and after five crashes in a minute leaves it crashed until the person restarts it. This is an Erlang/OTP `one_for_one` supervisor with a restart intensity ([supervisor principles](https://www.erlang.org/doc/design_principles/sup_princ.html)).

### 5.3 The `os` integration and the Activity Monitor

The kernel hosts an integration `os` (like `agents`, through `Hub.host`), so the palette, Auto, widgets and agents share it:

- reading: `os_processes {kind?, owner?}`, `os_process {pid}` (with usage history), `os_capabilities {pid}`, `os_surfaces`;
- changing: `os_suspend`, `os_resume`, `os_terminate`, `os_restart` `{pid}` (the consent card for a widget's or agent's call; the person's own call runs).

The **Activity Monitor** is a starter widget on these tools: a data table of processes with kind, owner, state, tokens, steps per second, CPU, memory, frames per second; sorting and filtering; Suspend, Restart and End on a row (a danger modal for End); a process's detail with its capabilities and a sparkline of its usage. A runaway widget or a stuck dev server is two clicks away.

## 6. Syscalls and capabilities

### 6.1 Syscalls are tools

Every function of the OS is an integration tool with a JSON Schema and an access class (`Reads` or `Changes`, and teagent's effect classes behind them). New core functions arrive as core-hosted integrations (`os`, `workspace_os` for layers and arrangements, `packs`, `org`), not as protocol commands only the shell can send. The protocol keeps the commands that are the compositor's own (frames, acks, commits, focus).

### 6.2 Manifests and least privilege

Today every widget is compiled against every device (`Lang.Calls.plugging (devices t) Lang.Calls.pure` in `host.ml`): any widget can call any tool of any integration; consent stops only changing calls on live integrations. The design narrows that in three layers, each an existing mechanism:

1. **Compile time: the manifest is the call table.** A pack's `teaide-pack.json` lists capabilities: tools by name or by integration and access (`jira: reads`), focus kinds it follows, kinds it publishes, whether it opens refs, whether it may start goals (with a budget), whether it may propose layers. The kernel compiles the pack's widgets and layer against a call table narrowed to exactly that (R-T20), so a call outside the manifest does not compile and the report names the missing capability. teagent's micro-OS already works this way for agents (the OS value only narrows; `Os.table` generates the call table, vendor/teagent `docs/micro-os.md`).
2. **Install time: consent for the manifest.** Installing a pack shows its capabilities, as an Android install lists permissions ([permissions](https://developer.android.com/guide/topics/permissions/overview)); a project-level install is also a diff through review. An update asks again only for what it adds (spec §15's permission diff): `Manifest.widened ~before ~after`.
3. **Run time: consent and budgets.** A changing call on a live integration still asks the consent card (`Consent.ask`), and "Always for this widget" is folded from the log as today. Every process has a budget: interpreter steps per entry, tokens for agents, a rate for tool calls.

Organizations narrow further: an org policy is a capability set every pack and agent in the org's workspaces is intersected with (section 15), enforced by the kernel where the call table is built, so no client can widen it. This follows Fuchsia, where a component uses only capabilities its parent offers it ([capabilities](https://fuchsia.dev/fuchsia-src/concepts/components/v2/capabilities)), Genode, where a parent routes services and lends resources to children ([Genode Foundations](https://genode.org/documentation/genode-foundations/)), and WASI's handles without ambient authority ([wasi.dev](https://wasi.dev/)).

The manifest is declared and checked, not inferred: the program's used calls must be a subset of the declared ones. Declared lists are what people review and consent to; inference would make the consent card change whenever code changes.

### 6.3 The trusted path: system surfaces and system keys

- **System surfaces** (the consent card, the review queue's decision buttons, the access request card, the safe-mode banner) are drawn by the compositor in a layer above every program surface, with the asker named. A widget's `Widget.modal` cannot cover the header or status bar, and has no consent styling. This is browsers' "line of death" between their own chrome and page content ([The Line of Death](https://textslashplain.com/2017/01/14/the-line-of-death/)).
- **System keys** cannot be bound by a layer: ⌘⇧P (the palette), Escape, the review queue's key, "Restart in safe mode". A layer that binds them fails to build with a typed error. Like Linux's magic SysRq ([sysrq](https://docs.kernel.org/admin-guide/sysrq.html)) and macOS's Force Quit, there is always a way out that no program controls.
- **Key changes are visible in review.** A pack's preview lists the bindings it adds or changes ("rebinds ⌘S").

## 7. Namespace, presentations and IPC

### 7.1 Refs

One typed reference for everything that can be pointed at, with a URI form ([RFC 3986](https://www.rfc-editor.org/rfc/rfc3986)) for drag payloads, links, the clipboard and the journal. `core/assist/context.ml`'s items are its first kinds.

| Kind | URI | Comes from |
| --- | --- | --- |
| File, folder | `teaide:file/app/api/posts/route.ts` | workspace |
| Range | `teaide:file/app/api/posts/route.ts#L12-L20` (lines as in [RFC 5147](https://www.rfc-editor.org/rfc/rfc5147)'s spirit) | editor selection, problems, search |
| Symbol | `teaide:symbol/lib/utils.ts#cn` | LSP |
| Commit, branch | `teaide:commit/1a2b3c4`, `teaide:branch/teaide/g12` | git |
| Diff, review | `teaide:diff/d42` | the queue |
| Goal, agent, question | `teaide:goal/g12`, `teaide:agent/a7`, `teaide:question/q3` | the log |
| Thread, comment | `teaide:thread/c9` | collaboration |
| Process, view, surface | `teaide:process/p31`, `teaide:view/sentry-issues` | the kernel |
| Terminal, output | `teaide:terminal/t2`, `teaide:terminal/t2#output=…` | PTYs |
| Foreign object | `teaide:jira/issue/TAX-12`, `teaide:github/pull/shadcn-ui/taxonomy/91`, `teaide:sentry/issue/TAXONOMY-4F` | an integration, typed by a kind its pack declares |
| Native work object | `teaide:issue/42`, `teaide:doc/runbooks/deploy` | section 13 |
| Web page | `https://…`, `http://localhost:3000/` | anywhere |

A **kind** names a type (`file`, `jira.issue`, `github.pull`); a pack that adds a foreign kind declares its JSON Schema and how to read an id from an object, so a tool result's objects become refs without code. `Ref.of_uri` and `Ref.to_uri` round-trip (a property test); a ref is parsed once at the boundary (parse, don't validate).

### 7.2 Presentations

Any object shown on screen is a typed, clickable, draggable input, as in CLIM and the Lisp machines, where output is recorded with its presentation type and is sensitive wherever that type is accepted ([McCLIM](https://mcclim.common-lisp.dev/), [Genera](https://en.wikipedia.org/wiki/Genera_(operating_system))).

- `Widget.presenting : Ref -> Widget msg -> Widget msg` marks content as an object. The compositor makes it focusable, draggable (`application/x-teaide-ref` plus `text/uri-list` and `text/plain` for other apps), and gives it a context menu of the actions that accept its kind (routes, commands with `Viewing kind`, "Copy link", "Ask about it", "Start a goal with it").
- `Widget.dropZone { accepts : List Kind, onDrop : Ref -> msg }` accepts refs. The compositor highlights compatible targets while dragging, locally.
- The command line accepts any ref as context (today's @-mentions become drops too); a stack's edges accept any ref and open it beside (route by kind); the agent pane accepts refs as context for the selected goal.
- Auto marks what it recognizes (ids, paths, URLs, a kind's schema) as presentations, so tool results are draggable without code.

### 7.3 The bus

- **Focus per person, per kind.** `focus.set {kind, ref}` from the compositor (an editor's active file and selection, the picked row of a widget that publishes `jira.issue`, the selected agent) updates the person's focus map; `Bus.focused kind toMsg` subscribes (capability `follows kind`). PerPerson instances see their person's focus; shared ones see none unless they ask for a person. This replaces `editor.focused` and `Teaide.activeFileFeed`.
- **Publishing.** A widget publishes its selection with `Bus.select ref` (capability `publishes kind`).
- **Channels.** A pack may declare typed channels between its own widgets (`incident/selected` of kind `pagerduty.incident`); messages are refs with an optional payload checked against the kind's schema. Subscriptions are the existing `Live.listen`.
- **Opening.** `Open ref` from anywhere (a widget's `Teaide.openFile` becomes `Workspace.open ref`) goes through the routes; the audience rule of today (it opens for the person whose event ran it) stays.

### 7.4 Plumbing: open with

Routes map a kind and an optional pattern to a view, ranked; the person can pick "Open with…" and "Always open with". Resolution is pure and total: the highest-ranked route of the highest layer that matches, the person's "always" above everything, Auto as the route of last resort. Plan 9's plumber matches text against rules and sends it to a port ([plumb](https://9p.io/sys/doc/plumb.html)), Acme runs and plumbs text with the mouse ([Acme](https://9p.io/sys/doc/acme/acme.html)), Android resolves intents through filters with a chooser and a default ([intents](https://developer.android.com/guide/components/intents-filters)), VS Code picks custom editors by priority and `workbench.editorAssociations`. Text plumbing joins it: today's terminal links (`src/main.ml:12` → `teaide-open-file`) become refs plumbed by the same routes, and the same patterns work in any output, log line or chat message.

### 7.5 Moldable views

A registry of views per kind (`lenses : List Lens` in the desktop: kind, name, widget, rank): any value a tool returns, any focused object, any ref can be shown by the right widget, with tabs for every lens that applies and Auto as the last. This is Glamorous Toolkit's moldable inspector, where each class contributes views (`<gtView>` methods) and the inspector shows all that apply ([gtoolkit.com](https://gtoolkit.com/), [moldable development](https://moldabledevelopment.com/)). The palette's tool results, the Pin dialog, the consent card's arguments and the agent pane's tool steps all draw through it.

## 8. People, sessions, organizations

### 8.1 Sessions and per-person state

Per person: the arrangement (3.5), focus (7.3), PerPerson widget instances (5.2), their layers (2.2), notification choices (today's `viewer.set`), their model choice (section 11). Shared: the journal, the project's layers and packs, Shared widgets, the review queue, threads. **Follow mode** follows the leader's focus and, optionally, shows their arrangement read-only; it never writes into the follower's own. Collaboration has no layout conflicts by construction, as in Figma and VS Code Live Share, where each participant keeps their own layout.

### 8.2 Shared org workspaces

People build the team's whole working environment on this: "everything in one, integrated and native-looking".

- **The org workspace** is a git repository the organization owns (`<org>/teaide-workspace`): its packs (or pins of pack repos), the org layer (`Org.elm`: views, layouts, routes, commands every member gets), role packs, docs (Markdown with live widgets, section 13), native boards and issues once used (section 13), the org's policy (section 15) and its catalog index (section 9). Members join it; every project they open runs the org layer between the starter and the project.
- **Role packs.** `Backend`, `Frontend`, `SRE`, `PM` are layers with their rail, layouts and widgets: an SRE's default layout has Incidents, Deploys and the Terminal; a PM's has the roadmap board, docs and the review queue as a reader. A person picks one at join (or the directory's group picks it, section 15) and can switch.
- **Shared threads and queue.** The org's threads (spec §10, `core/collab`) and review queue are shared surfaces in the org workspace; a person's overlay decides where they sit.
- **A person's overlay** sits on top: their layers and their arrangement, never written back to the org.
- **Proposing changes.** Anyone with the builder role proposes a change to the org workspace as a pull request to its repo, with the preview and capability diff of 2.6; approvers of the org workspace accept. An agent that tidies the workspace proposes the same way (section 11). A person can "Propose my layout to the team" from the layout menu: their saved layout becomes a diff to the role pack.

The precedents and the honest risks of "one place for everything" are in section 14.

## 9. Packs: the package manager

- **A pack** is a git repository with `teaide-pack.json`: name, version, the TeaIDE ABI it targets, what it provides (widgets, a layer, kinds with schemas, lenses, routes, commands, integration entries for the catalog), what it requires (capabilities, integrations, other packs), and a licence. Libraries of pure Elm stay Dartea packages (`dartea install`, npm); packs are the units that carry capabilities.
- **Install** (`packs.add {source, version}` from the palette, the Packs widget, or the CLI): resolve a git tag (semver), fetch, pin the commit hash in `.teaide/packs.lock` (Go modules, Cargo, Nix: content-addressed pins), check the manifest, show its consent card, add it to `.teaide/packs.json`. Project-level installs are diffs through review; person-level installs are the person's.
- **Update** shows the permission diff; **remove** leaves dormant arrangement entries (3.2).
- **Catalogs** are git repositories with an index of packs (like Homebrew taps or Cargo's alternative registries). TeaIDE's public catalog first; an org's private catalog later (section 15). No public marketplace with revenue share before there is an audience (the market report's advice).
- **Every installed pack is checked** in CI by the pack's own repo and locally on install: it builds against its manifest, its layer evaluates within budget, its lenses draw their kind's examples, and `layout.mjs`'s rules hold on its layouts (section 18).

## 10. The journal: persistence, replay, image

- The event log stays the one persisted channel (spec §3). New kinds: `layout.committed`, `workspace.built`, `workspace.failed`, `workspace.fell_back`, `process.spawned`, `process.signalled`, `process.exited`, `usage.sampled`, `pack.installed`, `pack.removed`, `access.requested`, `access.granted`, `model.picked`, `decision.proposed`, `decision.applied`.
- Leaving the log: `widget.tree` and `widget.patch` move to the display channel (4.4).
- **Replay** of the board, the queue, arrangements and the workspace builds is a fold, as today. Widget models are not journaled; a widget comes back by `init` and its sources.
- **Image-like restore, later.** On shutdown and every few minutes the kernel snapshots each widget's model (`Wire.json` of the model) next to its program's hash; on start a widget whose program hash and model type are unchanged resumes from the snapshot instead of `init`. This is the Smalltalk image, kept per process instead of per heap, and spec §15's "portable state".
- **Audit.** The journal is the audit log of what agents, widgets and people did, with what rights, at what cost, approved by whom (section 15). A hash chain over log lines (each line carries the hash of the previous one) makes tampering evident; it is a seam now, built when audit export is.

## 11. AI-native: the model drives, people approve

### 11.1 First launch: pick a model

The first screen (person or organization) asks for a model: a provider with the person's key (BYOK: the `anthropic` provider today), a local model (the `command` provider over a local runner), or TeaIDE's hosted inference (section 15). The organization sets a default and an approved list; a person overrides within the list. The choice is `model.picked {scope, provider, model}` in the log and `.teaide/model.json` as today (`core/model`). "No model for now" is a first-class answer (11.4). Demos and tests use the `replay` provider.

### 11.2 Decisions are agent programs

From there the model makes the decisions an OS needs: it assembles a newcomer's onboarding workspace, proposes layouts and packs, routes "open with" for kinds without a route, picks the lens for an unknown value, triages incoming errors and issues into draft goals, answers questions, and keeps the shared workspace tidy. Every such decision runs as a teagent program, a **decision program**: compiled against a call table narrowed to what that decision needs, budgeted, journaled, replayable, its result a typed value (a desktop patch, a route, a draft goal) rather than a diff (R-T24). A decision program is a process in the table (kind Agent, owner the person or the org).

Whether a decision applies itself or is proposed follows one rule: **it applies itself only if it is reversible with one undo, affects only the asking person's own surfaces, and spends within a decision budget the person or org pre-approved. Anything else is proposed.**

| Decision | Mode | Precedent |
| --- | --- | --- |
| Which lens shows a value | applied; "Show as…" to change, remembered | Glamorous Toolkit picks the first view by priority; VS Code custom editors with a default priority |
| A route for a kind with none | applied once; "Always open with" to keep | Android's chooser and "Always", macOS "Open With" |
| A layout for what is happening (an incident needs the person) | proposed: a low-contrast notification with one action, "Switch to Incident" | VS Code's one-action notifications on detected context ("Reopen in Container" when a dev container configuration is found) |
| A pack that fits the project | proposed: install through consent, and review at project level | VS Code's extension recommendations; JetBrains suggesting plugins for unknown file types |
| An incoming Sentry error or a new issue | proposed: a draft goal in the queue with the evidence; starting it spends budget, so the person starts it | GitHub Dependabot opens pull requests a person merges; Sentry's suggested assignees |
| An answer to a question | applied (read-only Ask, as today) | chat panels in every IDE |
| The newcomer's onboarding workspace | proposed as a pack diff: to the person's own layer, applied on their "Use it"; to the org workspace, through review | JetBrains' onboarding tour and IDE Features Trainer; Dependabot |
| Tidying the shared workspace (stale views, dead routes, unused packs) | proposed as a pull request to the org workspace | Renovate, Dependabot, stale bots that label and leave closing to people |
| Rearranging the person's own layout on request ("put tests next to the editor") | applied with undo, because the person asked | Notion AI and Cursor apply on request with undo |
| Code, integration writes, access grants, shared workspace edits | always review or consent | today's queue and consent card |

### 11.3 No gaps

Every capability of the OS is a tool with a schema, reachable equally by the person (palette, keys, widgets), by widgets, by agents through `Bridge`, and by decision programs. There are no dead ends where the model cannot act or a person has to leave the app.

- **Person-only tools** are explicit and few: accepting or returning a diff, answering a consent or an access request, merging, changing an org policy. They exist as tools (so a person's palette and keys reach them), answer only to the person whose shell called them (today's audience rule), and refuse any other caller with a typed `person_only` error. The model can propose; it never executes them.
- **The coverage check** is a test that fails on a gap:
  1. every `Action` constructor maps to a tool (`workspace_os.*`, `os.*`) — a table in the code, checked exhaustively by the compiler;
  2. every palette command and every key binding of the starter maps to an `Action`;
  3. a crawler built on `layout.mjs` visits every state (72 today) and activates every interactive element in each, recording the command or tool it issued; an element whose effect has no tool fails the test, unless it is listed as compositor-local (scroll, hover, a tab switch, which are also `Arrange` actions);
  4. every tool has a schema the palette can draw a form from (as `Form.of_schema` already requires) and is reachable through `Bridge` unless it is person-only;
  5. the list of person-only tools is fixed in the test, so adding one is a reviewed decision.

### 11.4 Degradation

No model, offline, or the budget spent: the workspace still works fully and deterministically. The starter pack and the layers run; arrangement is manual; routes and lenses fall back to their ranked defaults and Auto; triage shows raw incoming items; Ask and goals say "No model is set up" with the picker; nothing waits on a model. Demos and every test use the replay provider, so the AI path is tested without tokens.

### 11.5 Model choice as a seam

Org-approved models and per-person, per-team and per-goal budgets are org policy (section 15); BYOK is free on every plan; hosted inference is metered from the process table.

## 12. Onboarding: the flagship scenario

A new hire opens TeaIDE on day one and their onboarding happens inside, tailored to them.

1. **Join.** They accept the org invite (SSO later, section 15), pick or are given a role (backend), and the org's model is already chosen.
2. **The Welcome pack is assembled for them** by a decision program from: their role, the project's facts (`ocaml_describe`, packages, routes), the org's runbooks and docs, the people who own the code, and the work waiting. It is proposed as a layer for them; "Use it" applies it.
3. **Toolchain without asking.** `core/toolchain` detects the opam switch or `_opam` (or the project's equivalent) and applies it; the Welcome pack shows the Toolchain widget green, or the one missing step with a button that runs it in a terminal.
4. **A codebase tour.** A layout *Tour* of existing widgets: Modules, Libraries, Hot spots, Churn, Where it is used; each step a view with a short note the model wrote from the code; "next" moves focus through them.
5. **Who owns what.** Ownership from `CODEOWNERS` and git history (a new `git_owners {path?}` tool: owners by path from CODEOWNERS, then the most active authors by churn), shown as a People view: who owns which module, who to ask, their threads.
6. **First tasks.** Good-first issues from the tracker (Jira, Linear, GitHub labels) and from `NextSteps` (untested routes, FIXMEs), each "Start" a goal with the issue as context, budgeted for learning.
7. **Runbooks.** The org's docs (Markdown in git with live widgets, section 13), searchable, presented as refs the mentor cites.
8. **Access requests through consent.** "Request access to Sentry" files `access.requested {person, capability}` into an approver's queue as a card like consent; the approver's Allow writes the grant into the org's policy, and the newcomer's widgets rebuild with it.
9. **An agent mentor.** Ask mode (`agents.ask`) with the shared threads, the docs, the runbooks and the code as context, answering with sources that open at the line; questions it cannot answer become a thread to the owner of that code.
10. **Progress.** A Welcome view: toolchain ready, first build green, tour done, first goal started, first diff accepted, first pull request merged; and the metric **time to first merged PR**, computed from the journal (the person joined → their first merged change) for them and, aggregated, for the team.

This is the flagship demo (Step 3, on Dream: a backend newcomer joins the team). It touches every part of the OS: org workspace, role pack, decision programs, processes, capabilities through access requests, refs and routes, the mentor, the journal as the metric's source.

**As built (OS-8, 2026-11-23).** Step 3 of the demo (`demo/run.sh --step 3`, `docs/dev.md`). Joining is the person's `<config>/profile.json` (`{person, role, team}`, the role naming the role layer); the core logs `member.joined` the first time a project's journal sees them, and the metric starts there. The Welcome workspace is not assembled by a decision program yet (that needs R-T24 and OS-7): the role layer `roles/Backend.elm` gives it, two layouts placed first (Welcome: the Welcome screen and the handbook in the editor area, First tasks on the left, the agent pane and People on the right; Tour: the tour on the left, each stop's widget beside it), and the organization's layer `Org.elm` adds the team's menu, the handbook, People and the team's board. Their widgets are the team's pack in the organization's workspace (`<config>/org/packs/dream-team/`), which the core loads after the shipped packs, so they are pack programs and may run compositor actions (a project widget's actions are inert, by design). The tour's steps are the person's own picks (`Action.Choose "Tour/step"`, `Action.Steps` to move and open the stop's widget at once), so "toured" is read from `arrangement.committed`. `git_owners {path?}` is in `integrations/git.ml` over a CODEOWNERS parser of GitHub's rules (`integrations/codeowners.ml`, lines GitHub skips reported as problems) and `git log --numstat`. The mentor is Ask mode: its program reads the code and the shared thread through `Agents.thread`, and a source that is a shared thread's sheet reads as "Shared thread …" and opens it; a question it cannot answer does not become a thread to the owner yet. Access requests are sheets in the organization's workspace (`access/<id>.jsonl`, settled by the earliest answer): `onboarding.request_access` (a reading tool, like `os.propose_layer`: it changes nothing until an approver answers) logs `access.requested` in the requester's journal; every core whose owner the policy names an approver of the capability logs `access.asked`, a card in their review queue; Allow and Deny are `access.answer`, the owner's own command; Allow writes the grant into `policy.json`, and the requester's core logs `access.granted` and turns the integration on (the side the policy names: demo in the demo). The approver is another session: Maya Chen's own core on the organization's workspace, not a guest of the newcomer's. Progress (joined, toured, asked, allowed, started, accepted, merged) and the time to a first merged change (the first `diff.merged` into a goal branch minus `member.joined`) are folds of the journal (`Onboarding.Progress`); the organization keeps each member's time in `onboarding/<person>.json` for the team's median. Not built: the first build green step, the decision program that tailors the Welcome layer, SSO and invites from the directory, a question routed to an owner's thread.

## 13. Work objects: integrated first, native when ready

- **Stage 1, integrated (done).** Jira, Linear, Notion, Confluence, Slack, GitHub and fourteen more are reproduced as native-looking widgets over their real APIs (decisions.md, 2026-11-19 and 2026-11-20). No migration: the team's data stays where it is.
- **Stage 2, native objects.** Issues, boards, docs and threads stored by TeaIDE: structured objects as grow-only events with last-writer-wins fields (how threads already work: `comment.added`, `thread.resolved`), rich text as Yjs documents (already relayed and stored by `core/collab`). Where: in the org workspace repo as append-only JSONL per object (merging cleanly with git's `union` merge driver), or in the relay for teams that want them off git. Kinds `issue`, `doc`, `board` with lenses, routes and presentations like any foreign kind; agents read and write them through tools.
- **Docs are Markdown in git with embedded live widgets**: a fence such as ```` ```widget Hotspots since=90d ```` draws that widget in place, live, with the reader's rights. Blocks like Notion's, but every block is an Elm widget, so a runbook shows the deploy pipeline's current state next to its steps.
- **Stage 3, import.** One-way import from Jira and Notion that keeps ids and links (`teaide:issue/42` remembers `jira/TAX-12`), so a team drops the external tool when it is ready. Two-way sync is not planned: it is where most "replace X" efforts drown.
- **As built (OS-8, 2026-11-23).** `core/work`: issues and boards as events (`Work.Event`: `created`, `set` of a register: title, body, status, assignee, labels, a board's columns and each card's column; `linked {relation, direction, target}` and `commented` that only grow; `imported {origin}`), ULID ids and hybrid clocks from `core/chat`, folds where the latest writer by (stamp, id) holds each register (`Work.Issue`, `Work.Board`, `Work.Ledger`: union is the merge), one sheet per object in the organization's workspace (`work/<id>.jsonl`, `merge=union`). Threads stay `core/chat`'s (Ask threads) and `core/collab`'s (review comments). Docs are Markdown files under `docs/` with front matter for their title and origin; a ```` ```widget Name ```` fence draws that widget in place, live (`shell/src/Markdown.elm`; the core counts such a document as embedding, so the widget computes while the doc shows); arguments after the name are not passed yet (a widget is one process, not an instance per fence). Import is an inbox: an export dropped into `imports/jira/` (Jira Cloud's issue search JSON, ADF descriptions read as text) or `imports/notion/<export>/` (Markdown and CSV) is imported on start and when it changes. A Jira issue becomes the native issue whose id is derived from the site and the key and which remembers its key and address (`DREAM-12` stays its handle), each link between exported issues becomes one native link (recorded once from its outward side), a link to an issue outside the export keeps pointing at Jira, and the export's project becomes a board with its statuses as columns; importing again adds nothing. A Notion page becomes `docs/<slug>.md` whose front matter keeps its page id and address, and every link to an exported page (relative `.md` or notion.so, dashed or not) is rewritten to that doc. Tools of the `work` integration: `issues`, `issue` (links both ways, with the linked issue's key and title), `boards`, `docs`, `doc`, and the changing `create_issue`, `update_issue`, `comment`, `move_card`.

## 14. All-in-one: precedents and honest risks

| Product | Thesis | What worked | What hurt |
| --- | --- | --- | --- |
| Notion | blocks and databases for everything | one data model (the block) that every feature shares ([data model](https://www.notion.com/blog/data-model-behind-notion)); a daily loop (docs) | slow on large workspaces; weak offline for years; teams kept Jira for engineering |
| ClickUp | "one app to replace them all" | breadth sold well to small teams | complexity and performance backlash; a rebuild (3.0) to recover |
| Coda | docs as apps, with formulas and Packs | integrations as first-class packs | stayed a niche next to Notion; folded into a larger suite |
| Microsoft Loop | live components across Teams and Outlook | components embedded where people already are | slow adoption as a separate destination |
| GitLab | a single application for the DevOps lifecycle | consolidation sells to enterprises (one vendor, one permission model) | many categories stayed shallow next to best-of-breed tools |
| Linear | issue tracking, then projects and docs | depth and speed in one loop first, breadth later | — (expanding carefully) |
| Slack, Teams | the hub everything posts into | Teams won by bundling; Slack by integrations | Slack's own docs and lists stay secondary to the tools they post from |

**What decided it:** a core loop people use every day, done better than the alternatives; one data model under every feature; integration before replacement; speed; and never forcing a migration. Breadth without depth, slowness and admin complexity are what killed or hurt the rest.

**What agents and composition change:** the cost of a native view drops (the model writes a widget in minutes, and twenty products are already reproduced); integration first means no migration; composition means each team runs only the packs it uses, so the starter stays lean and bloat is opt-in; one data model exists (refs, kinds, lenses) for native and foreign objects alike.

**What they do not change, honestly:** depth per object type (Jira's workflows and permission schemes took a decade); data gravity and compliance of where the data lives; the performance of many live widgets (section 4 exists for this); the support surface of everything at once. TeaIDE's core loop is review of agent work; "replace Jira" is stage 3, an option teams take when ready, not a promise to sell.

## 15. Commercial seams

From the market research (in `reports/` of the author's checkout, not committed): money is in team and enterprise control of agents, not tokens. Paid seats are the people who launch agents or approve their work; viewers and guests are free; enterprises want SSO and SCIM, a self-hosted relay, policy as code and audit export. The seams below are types and interfaces in the architecture now, so none needs a rewrite later. No billing is built.

**Free and local, always:** the whole single-user OS (kernel, compositor, workspace program, processes, packs, the journal with replay and rollback, the personal review queue), every public pack, BYOK and local models.

**The paid org layer, by seam:**

| Seam | What it is | Interface now |
| --- | --- | --- |
| Organization | people, seats, roles, policy, catalogs | `Os.Org.t`; a single-user install is one local org with one owner holding every role |
| Seats | billing classes: **Full** (builders and approvers), **Member** (low price: threads, docs, boards, issues, onboarding, the mentor within a budget; no goals beyond the member budget, no approvals), **Guest** (free: view, comment) — Figma's full, collab and view seats, Retool's standard and end users | `Os.Org.Seat.t` |
| Roles | rights the kernel checks on commands: approver (accept, merge, answer consent and access), builder (start goals, edit shared layers, propose packs), member, guest | `Os.Org.Role.t`; `Os.Org.allows` returns evidence of the right (`Right.granted`) or a typed refusal; a seat bounds the roles it can hold |
| Org policy | capability sets intersected with every pack and agent (6.2), locked settings (2.2), approved models and budgets (11.5) | `Os.Policy.t` with `narrow` only, applied where call tables are built |
| Private catalog | the org's pack index | `Os.Pack.Catalog.t` with a git source |
| Metering | usage samples from the process table: tokens, agent-hours, hosted runtime minutes, per org, person, project and kind | `Os.Meter.sample`, journaled as `usage.sampled` every 5 s of activity; the billing source later |
| Relay | sync of arrangements, threads, native objects and shared sessions; hosted or self-hosted | `Os.Transport.t = Local | Relay of …`; today's collab relay is its first user |
| Headless runtime | the core without a compositor, in the cloud: agents and resident widgets keep running with the laptop closed | `Os.Runtime.t = Local | Hosted of …`; with no compositor attached every surface is hidden (4.4), so nothing renders |
| Audit export | the journal as an audit log to a SIEM: JSONL and OpenTelemetry logs, with the hash chain | `Os.Audit.export` |
| Agent-neutral review | pull requests from Claude Code, Codex, Cursor and Copilot enter the queue with the provenance that can be recovered | process kind `External_agent`, diff author `by_external {vendor, pull}` |
| Identity | launch token and invite tokens today; OIDC/SAML SSO and SCIM provisioning later | `Os.Identity.t` resolving a credential to a person id |
| Onboarding outcome | time to first merged PR per newcomer and team; org-curated Welcome packs | metrics from the journal; packs in the private catalog |

## 16. Precedents: what we take and what we leave

| Precedent | Take | Leave |
| --- | --- | --- |
| [xmonad](https://xmonad.org/) | config as code; layouts as values; hooks on window events; recompile with fallback | one config per user, no layers; X11 window geometry owned by clients |
| [Emacs](https://www.gnu.org/software/emacs/manual/) | init file layered on site files; Customize writes code; `-q` safe start | unrestricted code with ambient authority; advice that changes anything anywhere |
| Smalltalk, Pharo, Morphic | live objects; direct manipulation of anything on screen (halos); the image | one heap with no isolation between tools; the image as the only persistence |
| [Glamorous Toolkit](https://gtoolkit.com/) | moldable views per type | — |
| [Plan 9](https://9p.io/sys/doc/names.html), [Acme](https://9p.io/sys/doc/acme/acme.html) | one namespace; the plumber; text as a command and a link | everything as a byte-stream file (we keep typed tools) |
| [Oberon](https://people.inf.ethz.ch/wirth/ProjectOberon/) | tiled viewers; commands anywhere in text | a single-user, single-process system |
| Lisp machines, Genera, [CLIM](https://mcclim.common-lisp.dev/) | presentation types: output as typed input | — |
| [HyperCard](https://en.wikipedia.org/wiki/HyperCard) | user levels (browse, author, script): editability in steps; messages bubbling up a hierarchy | — |
| [Arcan](https://arcan-fe.com/) | a scriptable compositor; fallback script that adopts clients | Lua (we have Elm) |
| [Fuchsia](https://fuchsia.dev/fuchsia-src/concepts/components/v2/capabilities), [Genode](https://genode.org/), [WASI](https://wasi.dev/) | capabilities routed by a parent; no ambient authority; resource quotas | — |
| [Android](https://developer.android.com/guide/topics/permissions/overview) | permission lists at install, runtime prompts for dangerous ones; intents with a chooser | broad permission groups |
| [VS Code](https://code.visualstudio.com/api/references/contribution-points) | contribution points; `when` clauses; view location overrides; settings scopes and policies; profiles; webview overlays; the extension host off the UI thread | stringly-typed context keys; arbitrary DOM in webviews |
| [Eclipse RCP](https://wiki.eclipse.org/Eclipse4/RCP/Modeled_UI) | perspectives; Reset; Save As | persisting the whole model |
| [JetBrains](https://www.jetbrains.com/help/idea/tool-windows.html) | tool window anchors and modes; named layouts; Restore Default | — |
| [Zed](https://zed.dev/docs/configuring-zed) | docks plus a centre pane tree; the gesture writes the setting | — |
| [i3](https://i3wm.org/docs/layout-saving.html), [tmux](https://man.openbsd.org/tmux.1) | layout trees; save the tree as an editable file; placeholders that swallow by criteria | free tiling for everything (we keep docks) |
| [Wayland](https://wayland.freedesktop.org/architecture.html) | the compositor owns input and geometry; frame callbacks as backpressure | clients drawing pixels |
| [Erlang/OTP](https://www.erlang.org/doc/design_principles/sup_princ.html) | a process per component; supervisors with restart intensity | — |
| [Observable](https://observablehq.com/@observablehq/how-observable-runs), [Jupyter](https://jupyter-client.readthedocs.io/en/latest/messaging.html) | re-evaluate what depends on a change; kernel and frontend split | hidden mutable state in notebooks |
| [Notion](https://www.notion.com/blog/data-model-behind-notion) | everything a typed block; "turn into"; drag handles | its own storage as the only option |
| [nixpkgs overlays](https://nixos.org/manual/nixpkgs/stable/#chap-overlays) | layers as functions composed in order | — |
| [Figma plugins](https://www.figma.com/blog/how-we-built-the-figma-plugin-system/) | a sandbox with only a message API (the deferred worker tier) | — |

## 17. Elm and Dartea constraints

- **No nested TEA for composition.** Elm's guide warns against building "components" ([structure](https://guide.elm-lang.org/webapps/structure.html)): nesting update functions with `Html.map` and `Cmd.map` is boilerplate and couples failures. Here every widget is its own program (a process), composed by reference (layout slots, `Widget.embed`); the desktop is data with closed `Action`s, so it needs no message type at all.
- **Where code runs.** The compositor and system views: compiled by Dartea into the shell (trusted, TeaIDE's own). The workspace program, widgets, decision programs and agents: interpreted by teagent in the core. Layout operations: one Elm module in both (3.3).
- **What Dartea does today:** templates with holes, keyed LIS diff with `moveBefore`, rAF batching, delegated events, `Html.Lazy` (block-dom.md); one ES module per Elm module or a script with `globalThis.Dartea` (R-D3 open); one app per page (module-global ports and subscriptions, `tasks/dartea.md` 1.2); no `Process`; part of `Time`. In the interpreter (teagent's Dartea front end): no `Time.every` kernel, no `Json.Decode.keyValuePairs`, `port` reserved (decisions.md, 2026-11-20).
- **What the design needs and asks for:** incremental type checking for hot reload of stacks (R-D7, R-T22); `Html.Lazy` guarantees for recursive data views (R-D8); keyed `Wire.diff` (R-T21); call tables narrowed to named calls (R-T20); `Time.every` in the interpreter for clocks in status items (R-T23); typed answers from a session for decision programs (R-T24); `keyValuePairs` for lenses over unknown objects (R-D11). Later or gated: hot swap of the compiled shell in development (R-D9), the pure profile for the worker tier (R-D10).
- **Latency by place:** compositor ≤ 4 ms per frame during gestures; desktop evaluation ≤ 5 ms and off every interaction's path; widget event to paint < 50 ms; native primitives < 16 ms keystroke to paint (section 4.6).

## 18. Boundaries and risks

| Risk | Where it bites | What holds it |
| --- | --- | --- |
| A Turing-complete workspace with tool access | a pack's layer or widget calls more than it should; a key binding hijacks ⌘S | layers are pure; `Action`s run through the declaring layer's manifest; call tables narrowed at compile time (6.2); consent and budgets at run time; system keys and system surfaces (6.3); key changes listed in the preview |
| A lookalike consent card | a widget draws "Allow?" | system surfaces above program surfaces, asker named, no consent styling for programs; the widget's own changing call still asks the real card |
| A desktop that loops or explodes | evaluation on every context change | evaluation budget (1 M steps), debounced to a frame, memoized by context hash, never on a gesture's path; failure → last good (2.5) |
| Many widgets | the 138-widget demo already sits at the budgets | frames off the log, one in flight per surface, coalescing, structural patching, hidden surfaces compute nothing (4.4); OnDemand residency; the Activity Monitor shows the cost |
| Recovery | a broken stack at start | last good, fallback chain to the starter, `--safe`; the starter always evaluates (a property) |
| Layout conflicts in collaboration | two people, one layout | arrangements are per person; follow mode is read-only; per-device documents; LWW placements across a person's devices |
| Editability versus "mature patterns only, Carbon only" | packs that draw strange chrome | closed catalogs; chrome sizes and density from the compositor, not the program; `layout.mjs` rules run on every layout of every installed pack, and a property test renders random desktops through them |
| Upgrades of defaults fighting stored layouts | Eclipse's failure | deltas keyed by view id, dormant entries, total `apply` (3.2) |
| Scope | an OS, an IDE, a compiler and agents at once (spec §13) | phases that each ship a usable step (19); the starter pack is today's shell, moved, not rewritten |
| All-in-one bloat | section 14 | lean starter, opt-in packs, integration before replacement |
| Model decisions that annoy | unwanted layout switches, noisy proposals | edge-triggered, proposed not applied unless reversible and personal (11.2); a per-kind "don't suggest this" journaled as a preference |

## 19. Phased plan

Each phase ships something usable, keeps every invariant of 1.3, and has a done criterion shown live (spec §11's rule). The coverage check of 11.3 starts in OS-1 and grows each phase.

**Execution order** (decided 2026-11-21, section 22): OS-1, OS-2, OS-3, **OS-8**, OS-4, OS-5, OS-6, OS-7, OS-9. The labels stay as numbered below; onboarding runs right after the workspace program as the selling demo, on first-party packs only. OS-5's least privilege is a hard dependency: it lands before any third-party pack is installable (OS-6).

### OS-1 · The compositor's layout tree (static starter, in the shell)
- **Scope.** One layout tree replaces `Place`, the side nav and the Code workbench's zipper: frame with rail, three docks, a centre grid, floating; the operations of 3.3 with drop zones and sashes; `layout.commit` and `layout.committed` with per-person storage; the surface layer for editor, terminal, diff, preview and canvas; Reset, named layouts, the layout menu. The starter's desktop is still Elm code in the shell (data, not yet interpreted), built on whatever chrome the visual work has landed by then.
- **Done when.** The person drags the Sentry widget next to the editor, pins it, reloads, and it is there; the editor in a moved tab keeps its cursor and undo; nothing reaches the core during the drag.
- **Tests.** Property tests of `Arrange` (invariants of 3.3, undo, idempotent normalisation, JSON round trip), run through the core's interpreter and through the compiled module under node, which is also their parity test; `test/e2e/drag.mjs` (120 Hz, zero frames during a drag, element identity, pty attach count); `layout.mjs` on every starter layout at four viewports; the coverage check's first table (every compositor action has an `Action`).
- **Files.** `shell/src/Main.elm` (places → layout), `shell/src/Code.elm` (Workbench → grid stacks of documents), new `shell/src/Arrange.elm`, `shell/src/Compositor.elm`, `shell/src/Chrome.elm`; `shell/www/shell.css`; new `elements/x_surfaces.ml` and `elements/js/surfaces.js`; `protocol/schema/schema.ml` (`layout.commit`, `layout.committed`, the arrangement shape); new `core/os/arrangement.ml(i)`, `core/os/layout_store.ml(i)`; `core/kernel/kernel.ml` (the commit command).
- **Status (2026-11-21): built for the Classic IDE pack** (the built-in screens keep `Place`). Since 2026-11-22 the pack is the shell's default workbench; the built-in screens are `?workspace=builtin` (decisions.md, the Classic IDE pack is the default). The pack's compositor (`Chrome.elm`, `Placement.elm`, `Arrange.elm`, `shell/www/layer.js`) draws the frame with placements (a view moved to another dock or stack by drag, menu or palette), floating views, the maximized pane, Reset, Reset location and Save layout as code; the surface layer holds the dock views and editor tabs; `core/layout` holds the layout store keyed by person, form and device, the frame parser and the Elm writer. Built differently from the plan: the surface layer is `shell/www/layer.js` (plain JS beside `display.js`), the store is `core/layout/store.ml`, `Placement.elm` is the operations module the core's property tests interpret (it covers placements; splits the person makes, pinning to the rail and drop zones on a stack's edges are not built). Measurements and tests: `decisions.md`, the pack's compositor.

### OS-2 · The display channel
- **Scope.** Frames off the log; surfaces, versions, `display.attach`, acks with one frame in flight, coalescing per animation frame in connect.js; rendering from wire JSON with per-node `Html.Lazy`; keyed rendering for every list primitive and `Widget.keyed`; visibility and lazy views.
- **Done when.** 138 demo widgets mounted, 20 visible updating each second: every budget of 4.6 holds, and the log grows by 0 bytes from rendering.
- **Tests.** Existing `pbt.mjs` (`apply (diff a b) a = b`) extended: applying coalesced frames equals applying each; with random ack timing the painted tree ends equal to the latest view; a surface hidden and shown again converges; keyed reorders keep DOM identity (`MutationObserver`). `perf.mjs` extended with the 4.6 rows.
- **Files.** `core/widgets/host.ml` (frames, visibility, one in flight), `core/server/server.ml`, `protocol/schema/schema.ml`, `shell/www/connect.js`, `shell/src/Widget.elm` (render from wire, keyed lists), `shell/src/Board.elm`, `core/widgets/lib/Widget.elm` (`keyed`). Needs R-D8; R-T21 improves bytes.
- **Status (2026-11-21): built.** `core/display` (the kernel's side: the latest frames per surface, a lane per surface and compositor with at most one frame unacknowledged), `display.attach`, `display.acks`, `surface.visibility` and `display.frame` in the schema, `widget.tree` and `widget.patch` gone from the log; the host draws a widget's first view after each build and afterwards only while some compositor shows it and its model moved; `shell/www/display.js` (patching along paths, one delivery per animation frame, acks on the next, visibility markers); rendering from wire JSON node by node behind `Html.Lazy`; `Widget.keyed`, `Widget.keyedTable` and Auto keying a table by its rows' ids. The measurements and what is left are in `decisions.md` (2026-11-21, the display channel).

### OS-3 · The workspace program
- **Scope.** The `Workspace` author library (`core/os/lib/Workspace.elm`); the starter moved into `core/os/starter/Starter.elm`, interpreted; the desktop as a surface; layers of 2.2 with project and person files; hot reload, last good, the fallback chain, `--safe`; workspace changes in the queue with preview and capability diff; `os.propose_layer`; Save layout as code.
- **Done when.** An agent proposes a new status bar item ("Deploys: 2 running"), it reaches the queue with its preview, the person accepts, and it appears within 500 ms without a reload; breaking the project layer by hand keeps the last good desktop and shows the compiler report; deleting a pack's file mid-session falls back without a blank screen.
- **Tests.** Property tests: settings scope laws (associativity, identity, idempotence, top wins, lock wins); fallback (random broken layers → the effective desktop comes from a compiling prefix, never empty); save as code round trip (effective frame of program plus arrangement = effective frame of program plus saved layer with an empty arrangement); rules fire once per trigger. e2e: hot reload timing, safe mode, the review card. Coverage check: every palette command and key binding of the starter maps to an `Action`.
- **Files.** New `core/os/` modules `stack`, `desktop`, `settings`, and the libraries above; `core/widgets/host.ml` (shared host for layer and widgets); `core/kernel/kernel.ml`; `shell/src/Compositor.elm` (desktop from frames); `shell/src/Palette.elm` (commands from the desktop); `shell/src/Queue.elm` (workspace preview card). Needs R-D7/R-T22 for the 500 ms budget at scale.
- **Status (2026-11-22): built** (the as-built notes in 2.2, 2.5, 2.6 and 3.6; `decisions.md`, the workspace program). `core/layers` (`Settings`, `Desktop`, `Stack`, `Proposal`, the `Layer` library), the stack in `core/widgets/host.ml` with `core/widgets/proposals.ml` (the `os` integration), the desktop's `commands`, `keys` and `rules` (`Desktop.elm`), the starter's commands and bindings, `shell/src/Rules.elm` (edges, interpreted by the property tests), the palette's and the compositor's keys from the desktop (`Chrome.offered`, `Chrome.pressed`), the queue's workspace change card (`Queue.elm`, `Board.Proposed`), `--safe` and `?safe=1`. Every done-when holds end to end in `test/e2e/workspace-os.mjs` (47 checks), with the agent on the replay provider. Not built: per-person desktops (OS-4), manifests narrowing what a layer's actions may call (OS-5; the capability diff is computed from imports, placed widgets and bindings), org, team and role layers from git (OS-6), the toast with "Revert to last good", the `Opened`, `Spawned` and `Raised` triggers and `FocusIn`/`Viewing` clauses (they need OS-4's kinds and focus), keeping the starter's model across a reload (R-T61), and a desktop evaluation histogram for the 5 ms budget.

### OS-4 · Namespace, presentations, bus, plumbing, lenses
- **Scope.** `Ref` and kinds with URIs; `Widget.presenting`, `Widget.dropZone`; drag payloads; context menus by kind; per-person focus replacing `editor.focused`; publishing and channels; routes with "Open with…" and "Always"; text plumbing in the terminal and in Markdown; the lens registry with Auto last.
- **Done when.** The person drags a Sentry issue from its widget onto the command line and starts a goal with it as context; drags it onto the editor's edge and it opens beside in the Sentry lens; two people follow different files and each one's Types widget follows their own.
- **Tests.** Property tests: `Ref.of_uri (to_uri r) = Ok r`; route resolution is total, deterministic and respects layer order and "always"; focus is per person (one person's `focus.set` never changes another's). e2e: drag and drop between widgets, panes and the composer; context menu actions per kind.
- **Status (2026-11-23): per-person desktops built** (`decisions.md`, the shared review queue). Each person of the roster who comes into a core gets a workspace program of their own: their role layer (the roster's `layer`) and their own layers (`<config>/people/<handle>/`; the owner's stay `<config>/workspace/`), built lazily once their compositor shows it, as `<Starter>Workspace<Handle>`; the display channel aliases the surface a compositor asks for to its person's program (`Display.attach ~alias`). Save layout as code writes into the saving person's folder. Presence stays shared. Not built: surfaces per viewer for widgets (`PerPerson`), per-person focus, refs, presentations, the bus, plumbing and lenses; a person's layers synced from their own machine (the relay).
- **Note (2026-11-21).** A person's choice inside a pack program (the agent picked in the agent pane) is already per person: `Action.Choose` keeps it in the person's arrangement and `Widget.choice` draws it, so the program sends every alternative. Surfaces stay per widget; state that is not a pick among drawn alternatives (a draft, a filter) needs a view or an instance per viewer here.
- **Files.** New `core/os/ref.ml(i)`, `core/os/bus.ml(i)`, `core/os/plumb.ml(i)`; `core/assist/context.ml` (items as refs); `core/widgets/host.ml` (focus per person, `Teaide` module → `Workspace.open`); `core/widgets/lib/Widget.elm`, `Bus.elm`, `Auto.elm`; `shell/src/Widget.elm`, `Composer.elm`; `elements/js/terminal.js` (links as refs).

### OS-5 · Processes and capabilities
- **Scope.** The process table across host, agents, terminal, LSP, DAP and hub; the `os` integration; the Activity Monitor; instancing and residency; supervision; manifests for widgets and layers with narrowed call tables; the install consent card; permission diff on update.
- **Done when.** A widget stuck in a loop shows in the Activity Monitor with its steps per second and is suspended with one click; a widget that calls a tool outside its manifest fails to build with a report naming the capability; a pack update that adds a tool asks for it and nothing else.
- **Tests.** Model-based property test of the process state machine (random signals against a model; no transition out of `Exited`); capability properties: a program is accepted iff its calls ⊆ the manifest ∩ the policy; narrowing is monotone (`narrow p g ⊆ g`), and policies compose as intersection (commutative, idempotent); `Manifest.widened` is empty for equal manifests and exactly the added capabilities otherwise. e2e: Activity Monitor actions, install consent, the build failure.
- **Files.** New `core/os/process.ml(i)`, `core/os/capability.ml(i)`, `core/os/manifest.ml(i)`; `core/widgets/host.ml`, `core/agents/agents.ml`, `core/integration/hub.ml`, `integrations/terminal*.ml`, `integrations/lsp*.ml`, `integrations/debug*.ml` (report pids and usage); `core/consent/consent.ml` (install consent); a starter widget `ActivityMonitor.elm`. Needs R-T20.

### OS-6 · Packs and shared org workspaces
- **Scope.** Packs from git with lock, install, update and remove; a catalog index; the org workspace repo joined by members; role packs; "Propose my layout to the team".
- **Done when.** A team pack with a custom *Incident* layout (PagerDuty, Sentry, Deploys, a terminal, the runbook doc) is installed from a git URL through consent and review, and its layout appears in the layout menu for everyone on the project; a member switches role pack from backend to SRE and keeps their own arrangement.
- **Tests.** Lock file round trip and content pinning (a changed commit under the same tag is refused); install is idempotent; removing and reinstalling restores dormant placements; `layout.mjs` passes on every layout of the installed pack.
- **Files.** New `core/os/pack.ml(i)`, `core/os/catalog.ml(i)`; the `packs` integration; a starter widget `Packs.elm`; `docs/dev.md` (pack authoring).

### OS-7 · AI-native decisions and the no-gaps gate
- **Scope.** The first-launch model picker (person and org); decision programs for lenses, routes, layout and pack proposals, triage into draft goals, workspace tidying; the auto-or-propose rule of 11.2; the full coverage check as a gate; degradation paths.
- **Done when.** A Sentry error arriving during the demo becomes a draft goal in the queue with its evidence, through a replayed decision program; with no model configured, every scenario of OS-1 to OS-6 still passes.
- **Tests.** The coverage check (11.3) fails the build on a gap; replay transcripts for every decision program; a "no model" run of the whole e2e suite.
- **Files.** `core/model/model.ml` (cues for decisions), new `core/os/decide.ml(i)`; `core/agents/agents.ml` (decision sessions); `shell/src/Main.elm` (first launch); `test/e2e/coverage.mjs`. Needs R-T24.

### OS-8 · Onboarding and native work objects
- **Scope.** The Welcome pack decision program, the Tour layout, `git_owners`, the People view, access requests through the queue, the mentor over threads, docs and code, the Welcome progress view and the time-to-first-merged-PR metric; docs as Markdown with live widget fences; native threads, then issues and boards, with Jira and Notion import.
- **Done when.** Step 3 of the demo: a backend newcomer joins the Dream team, gets their Welcome workspace, the toolchain is ready, they take the tour, ask the mentor (answered from a thread and the code), request Sentry access (approved from another session), start a good-first goal and see it merged, and the metric shows their time.
- **Tests.** Property tests: native object folds (grow-only events with LWW fields converge in any order); the import keeps ids and links; CODEOWNERS parsing. e2e: the whole Step 3 on replay.
- **Files.** New `demo/agents/onboarding.json`, `demo/widgets/welcome/`; `integrations/git.ml` (`git_owners`); `core/collab/threads.ml`; `shell/src/Markdown.elm` (widget fences); `core/roster/roster.ml` (access requests).
- **Status (2026-11-23): built** (the as-built notes in 12 and 13; `decisions.md`, onboarding and native work objects). The done-when holds end to end in `test/e2e/onboarding.mjs` on the replay provider, with the approver in a second core. Built differently from the plan: the Welcome widgets are the team's pack in the organization's workspace (`demo/org/dream/packs/dream-team/`), not `demo/widgets/welcome/`; access requests live in the new `core/onboarding` (with the profile, the organization's people and policy, progress and the metric) and the native objects in the new `core/work`, not in `core/roster` and `core/collab`; the role layer, not a decision program, gives the Welcome workspace. Not built: the decision program that tailors it (R-T24, OS-7), "first build green", a question the mentor cannot answer becoming a thread to the owner, widget fences with arguments, two-way sync.

### OS-9 · Commercial seams, wired with the local org
- **Scope.** `Os.Org` with one local org; seats and roles checked by the kernel on commands; `Os.Policy` applied where call tables are built; `usage.sampled` from the process table; `Os.Audit.export` to JSONL; `teaide serve --headless` with resident widgets and agents and no compositor. No billing, no SSO, no SCIM.
- **Done when.** A guest invited by link can view and comment but gets a typed refusal on Accept; a policy that forbids `slack: changes` makes a pack using it fail to build; a headless core runs a resident watcher that files a draft goal while no shell is attached.
- **Tests.** Seat bounds roles (a property over all pairs); policy narrowing as in OS-5; usage samples sum to the process table's totals; the audit export's hash chain verifies and detects any edited line.
- **Files.** New `core/os/org.ml(i)`, `core/os/policy.ml(i)`, `core/os/meter.ml(i)`, `core/os/audit.ml(i)`; `core/kernel/kernel.ml`; `core/collab/people.ml` (roles); `core/bin/main.ml` (`serve --headless`).
- **Status (2026-11-23): the organization, seats and roles built** with the shared review queue (`decisions.md`), in `core/team` rather than `core/os/org.ml` (teagent has an `os` library): `Role`, `Seat` (bounds the roles), `Right` and `Permit` (evidence, or `Lacks`), checked on every command before it runs (`not_permitted`); the roster in the organization's `people.json`; invite links with a role and an expiry; OIDC SSO and SCIM deprovisioning, which this phase had left out. The done-when's first clause holds in `team.mjs` (a guest invited by link views and comments and gets a typed refusal on Accept). Not built: `Os.Policy` over capabilities, metering, the audit export, `serve --headless`.

## 20. Proposed amendment to `docs/spec.md`

Applied to `spec.md` on 2026-11-21, with the phase order of section 22, answer 10. Section numbers are spec.md's.

**§1, principles.** Replace "One infinite canvas" and "The look is not chosen yet" with:
- **A programmable workspace.** The arrangement of the screen is a program the person and agents edit, layered from TeaIDE's starter pack, team packs, the project and the person. The default is the IDE of `docs/research/visual.md`; the infinite canvas is one layout. Moving and resizing things is direct manipulation and never needs code.
- **The look is Carbon** (as decided in `docs/design.md`); programs compose closed catalogs and cannot escape it.
And add: **The model decides, people approve.** Decisions are typed agent programs; consequential changes go through review or consent; without a model everything works deterministically.

**§2, the table.** The UI shell row becomes "Compositor: layout geometry, input, focus, chrome catalog, surface layer of native primitives, `Widget` renderer — Dartea, compiled". Add a row "Workspace program — Dartea, layers of `.elm` files — interpreted in the core; only the finished desktop goes to the webview". **Effect boundary:** add "Only TeaIDE's own code is compiled into the shell; reviewed or trusted user and team code is interpreted in the core like any widget."

**§3, protocol.** Add a third channel next to the log and the low-latency channel: the **display channel** (frames per surface, acknowledged, not persisted). `widget.tree` and `widget.patch` move to it. Add the event kinds of `docs/os.md` §10 and the commands `layout.commit`, `focus.set`, `display.attach`, `display.acks`, `surface.visibility`.

**§4.** Add the `Workspace` catalog next to `Widget` (`docs/os.md` §2.1), and to `Widget`: `keyed`, `presenting`, `dropZone`, `statusItem`.

**§5, screens.** "Six states of one canvas" becomes "layouts of the starter pack: Code, Review, Screens, Canvas"; the screens' content is unchanged.

**§8, widgets.** Add: a widget belongs to a pack with a manifest; it is compiled against exactly the manifest's calls; it declares its instancing (shared or per person) and residency.

**§10, collaboration.** Add: arrangements, focus and per-person widget instances are per person; organizations share a workspace repository of packs, layers, docs and policy.

**§11, phases.** Add phases OS-1 to OS-9 of `docs/os.md` §19 after phase 7, with their done criteria.

**§14, working rules.** "All UI state is a fold of the log. Exceptions: camera, selection, the open portal" becomes "… Exceptions: live geometry during a gesture, scroll positions, focus within a surface, selection." Add: "Every new capability is a tool with a schema; the coverage check enforces it."

**§15.** "The IDE remakes itself" and "Permission diff on update" move from ideas to `docs/os.md` §2 and §6.2.

## 21. Requests to Dartea and teagent

Written in full in [`requests.md`](requests.md):

| Id | What | For | Blocks |
| --- | --- | --- | --- |
| R-D7 | Incremental type checking with cached module interfaces | hot reload of stacks and widgets within 500 ms | OS-3 at scale |
| R-D8 | `Html.Lazy` guarantees and a benchmark for recursive views over structurally shared JSON, in keyed lists and under `Html.map` | rendering O(change) | OS-2's one-leaf budget |
| R-D9 | Hot swap of the compiled shell in development, keeping the model | compositor development | nothing |
| R-D10 | A pure profile: check a module set against an allow-list of importable modules | the deferred worker tier | nothing until measured |
| R-D11 | `Json.Decode.keyValuePairs` (and in the interpreter) | lenses and Auto over unknown objects | nothing; worked around today |
| R-T20 | Narrow a call table to named calls | least privilege per manifest | OS-5 |
| R-T21 | Keyed `Wire.diff` with moves | bytes and identity for reordered lists | nothing; splices work meanwhile |
| R-T22 | Incremental `Lang.compile_modules` (mirror of R-D7) | hot reload | OS-3 at scale |
| R-T23 | `Time.every` in the interpreter | clocks in status items and widgets | nothing |
| R-T24 | Typed answers from a session | decision programs | OS-7 |

## 22. Decisions

The author accepted every recommended answer on 2026-11-21 (`decisions.md`).

1. **The inversion?** Accepted: the shell is a compositor, the chrome a workspace program, the canvas one layout (section 20 is applied to spec.md).
2. **Frames off the log?** Accepted: frames move to the display channel (4.4); past widget content in the timeline needs image snapshots (section 10), later.
3. **The starter's chrome during OS-1 and OS-2?** In the shell as data, until OS-3 moves it into the interpreted starter.
4. **Compile trusted code into the shell?** No: it is interpreted in the core; a worker tier only if measurement asks (4.7).
5. **The person's layer files?** Under `~/.config/teaide/`, synced through the network (`docs/network.md`, in progress).
6. **Seats and roles?** Seats Full, Member, Guest; roles approver, builder, member, guest (section 15).
7. **Native work objects storage?** In the org workspace's git by default, as JSONL with union merge (section 13).
8. **Onboarding?** Step 3 of the demo, on Dream (section 12).
9. **Budgets for auto-applied decisions?** By default the person approves for their own screen; the org sets the ceiling (11.2).
10. **Order?** Onboarding (OS-8) moves right after OS-3 as the selling demo; OS-5's least privilege lands before any third-party pack is installable (section 19).

## Appendix A. Core interfaces (OCaml sketch)

A new library `core/os`, interface first. Sketches: names settle during implementation; the shapes and the rules (illegal states unrepresentable, parse don't validate, no booleans to branch on, errors as polymorphic variants tagged by module) are the decision.

```ocaml
(** A reference to anything the person or a program can point at. *)
module Ref : sig
  (** A type of object: [file], [jira.issue], [github.pull]. *)
  module Kind : sig
    type t
    type refusal = Empty | Malformed of string

    val of_string : string -> (t, [> `Kind of refusal ]) result
    val to_string : t -> string
  end

  type t = private
    | File of { path : Workspace.Path.t }
    | Range of { path : Workspace.Path.t; first : int; last : int }  (** Lines, from 1. *)
    | Symbol of { path : Workspace.Path.t; name : string; line : int }
    | Commit of { hash : string }
    | Diff of { diff : Protocol.diff_id }
    | Goal of { goal : Protocol.goal_id }
    | Agent of { agent : Protocol.agent_id }
    | Thread of { thread : Protocol.comment_id }
    | Process of { pid : string }
    | View of { view : string }
    | Terminal of { session : string }
    | Foreign of { integration : string; kind : Kind.t; id : string }  (** An integration's object, by a kind its pack declares. *)
    | Native of { kind : Kind.t; id : string }  (** A TeaIDE work object: issue, doc, board. *)
    | Web of { url : string }

  type error = Unknown_scheme of string | Malformed of { uri : string; report : string } | Outside of string

  val of_uri : Workspace.t -> string -> (t, [> `Ref of error ]) result
  val to_uri : t -> string
  val kind : t -> Kind.t
  val of_context : Context.item -> t
end

(** The person's arrangement of one layout: placements by view id over the program's defaults. *)
module Arrangement : sig
  type t

  (** The centre's documents snapshot, built only by [parse_change]. *)
  type documents

  (** Where a view lives when the person moved it. *)
  type placement =
    | In_stack of { stack : string; index : int }
    | Floating of { x : int; y : int; width : int; height : int }
    | On_rail
    | Hidden

  type change =
    | Placed of { view : string; placement : placement }
    | Reset_view of { view : string }
    | Resized of { split : string; weights : float list }
    | Shown_tab of { stack : string; view : string }
    | Documents of documents  (** The centre's open documents and their groups, for one device. *)

  type error = Malformed of string | Not_positive of { split : string } | Twice of { view : string }

  val empty : t
  val parse_change : Yojson.Safe.t -> (change, [> `Arrangement of error ]) result
  val committed : change -> t -> t
  val to_json : t -> Yojson.Safe.t
end

(** A keyed overlay of settings across scopes, with locks from policy. *)
module Settings : sig
  type 'v entry = Set of 'v | Cleared  (** [Cleared] shadows lower scopes. *)
  type 'v t

  val empty : 'v t
  val over : top:'v t -> 'v t -> 'v t  (** Associative; [empty] is its identity; [over ~top:a a = a]. *)
  val resolve : locks:'v t -> 'v t -> string -> 'v option  (** A locked key resolves to the lock. *)
end

module Capability : sig
  type t =
    | Call of { integration : string; tool : string }
    | Calls of { integration : string; access : Integration.Client.access }
    | Follows of Ref.Kind.t
    | Publishes of Ref.Kind.t
    | Opens
    | Starts_goals of { budget : int }
    | Proposes_layers
end

(** What a process or a pack holds: a set of capabilities. *)
module Grant : sig
  type t

  val of_list : Capability.t list -> t
  val inter : t -> t -> t
  val without : t -> t -> t
  val to_list : t -> Capability.t list

  (** The call table a program with this grant is compiled against (R-T20). *)
  val calls : t -> Lang.Calls.t -> Lang.Calls.t
end

module Process : sig
  module Pid : sig
    type t
    val to_string : t -> string
  end

  type kind =
    | Agent of { goal : Protocol.goal_id; agent : Protocol.agent_id }
    | Question of { question : string }  (** An Ask session: read-only, no goal. *)
    | Decision of { agent : Protocol.agent_id; about : string }
    | Widget of { widget : Protocol.widget_id; instance : instance }
    | Desktop of { person : Protocol.person_id }
    | Pty of { session : string; pid : int }
    | Program of { name : string; pid : int }
    | Language_server of { language : string; pid : int }
    | Debug_session of { session : string; pid : int }
    | Integration of { name : string; link : link }
    | Test_run of { run : string }
    | External_agent of { vendor : string; pull : Ref.t }

  and instance = Shared | Per_person of Protocol.person_id
  and link = Child of { pid : int } | Remote of { url : string } | In_core

  type owner = Person of Protocol.person_id | Pack of string | Parent of Pid.t | Core

  type state =
    | Starting
    | Running
    | Suspended of { since : float }
    | Exited of { at : float; status : int }
    | Crashed of { at : float; reason : string; restarts : int }

  type usage = { tokens : int; steps : int; cpu_ms : int; rss_bytes : int option; frames : int; wire_bytes : int }
  type entry = private { pid : Pid.t; kind : kind; owner : owner; grant : Grant.t; state : state; usage : usage; started : float }
  type signal = Suspend | Resume | Terminate | Restart
  type error = Unknown_pid of string | Already_ended of Pid.t | Not_suspendable of Pid.t
  type t

  val list : t -> entry list
  val signal : t -> Pid.t -> signal -> (state, [> `Process of error ]) result Lwt.t
end

module Manifest : sig
  type t = private { pack : string; version : string; abi : int; capabilities : Grant.t; integrations : string list }
  type error = Malformed of string | Unknown_abi of int | Undeclared_call of { call : string }

  val parse : Yojson.Safe.t -> (t, [> `Manifest of error ]) result
  val widened : before:t -> after:t -> Grant.t
end

(** An organization: people with seats and roles, its policy. One local org on a single-user install. *)
module Org : sig
  module Seat : sig
    type t = Full | Member | Guest
  end

  module Role : sig
    type t = Approver | Builder | Member | Guest
  end

  module Right : sig
    type t = Accept_diff | Answer_consent | Grant_access | Start_goal | Edit_shared_layer | Install_pack | Change_policy | Comment | View

    (** Evidence that the kernel checked a right; commands that need one take it. *)
    type granted
  end

  type refusal = Not_a_member of Protocol.person_id | Lacks of { person : Protocol.person_id; right : Right.t } | Seat_too_low of { seat : Seat.t; role : Role.t }
  type t

  val local : owner:Protocol.person_id -> t
  val allows : t -> Protocol.person_id -> Right.t -> (Right.granted, [> `Org of refusal ]) result
  val assign : t -> Protocol.person_id -> Seat.t -> Role.t list -> (t, [> `Org of refusal ]) result
end

module Policy : sig
  type t

  val open_ : t  (** The local org's: narrows nothing. *)
  val narrow : t -> Grant.t -> Grant.t
  val locks : t -> Yojson.Safe.t Settings.t
  val models : t -> string list
end

module Meter : sig
  type sample = private { person : Protocol.person_id option; project : string; kind : string; tokens : int; agent_seconds : int; hosted_seconds : int; from_ : float; until : float }

  val sample : Process.t -> sample list
end

module Runtime : sig
  type t = Local | Hosted of { region : string }
end

module Audit : sig
  type format = Jsonl | Otlp_logs
  type error = Broken_chain of { seq : int }

  val export : Log.t -> since:int -> format -> (string Seq.t, [> `Audit of error ]) result
end
```

## Appendix B. Sources

Products and systems: [xmonad](https://xmonad.org/), [xmonad tutorial](https://xmonad.org/TUTORIAL.html), [xmonad FAQ](https://wiki.haskell.org/Xmonad/Frequently_asked_questions); Emacs [init file](https://www.gnu.org/software/emacs/manual/html_node/emacs/Init-File.html), [Customize](https://www.gnu.org/software/emacs/manual/html_node/emacs/Easy-Customization.html), [initial options](https://www.gnu.org/software/emacs/manual/html_node/emacs/Initial-Options.html); [Pharo by Example](https://books.pharo.org/pharo-by-example/); [Glamorous Toolkit](https://gtoolkit.com/), [moldable development](https://moldabledevelopment.com/); Plan 9 [names](https://9p.io/sys/doc/names.html), [plumbing](https://9p.io/sys/doc/plumb.html), [Acme](https://9p.io/sys/doc/acme/acme.html); [Project Oberon](https://people.inf.ethz.ch/wirth/ProjectOberon/); [McCLIM](https://mcclim.common-lisp.dev/); [Genera](https://en.wikipedia.org/wiki/Genera_(operating_system)); [HyperCard](https://en.wikipedia.org/wiki/HyperCard); [Arcan](https://arcan-fe.com/about/), [Arcan wiki](https://github.com/letoram/arcan/wiki); Fuchsia [capabilities](https://fuchsia.dev/fuchsia-src/concepts/components/v2/capabilities); [Genode Foundations](https://genode.org/documentation/genode-foundations/); [WASI](https://wasi.dev/); Android [permissions](https://developer.android.com/guide/topics/permissions/overview), [intents](https://developer.android.com/guide/components/intents-filters); VS Code [contribution points](https://code.visualstudio.com/api/references/contribution-points), [when clauses](https://code.visualstudio.com/api/references/when-clause-contexts), [custom layout](https://code.visualstudio.com/docs/editor/custom-layout), [settings](https://code.visualstudio.com/docs/getstarted/settings), [profiles](https://code.visualstudio.com/docs/editor/profiles), [enterprise policies](https://code.visualstudio.com/docs/setup/enterprise), [overlay webviews](https://github.com/microsoft/vscode/blob/main/src/vs/workbench/contrib/webview/browser/overlayWebview.ts); Eclipse [modeled UI](https://wiki.eclipse.org/Eclipse4/RCP/Modeled_UI); JetBrains [tool windows](https://www.jetbrains.com/help/idea/tool-windows.html); Zed [configuring](https://zed.dev/docs/configuring-zed); i3 [layout saving](https://i3wm.org/docs/layout-saving.html), [user guide](https://i3wm.org/docs/userguide.html); [tmux](https://man.openbsd.org/tmux.1); [Observable](https://observablehq.com/@observablehq/how-observable-runs); [Jupyter messaging](https://jupyter-client.readthedocs.io/en/latest/messaging.html); [Notion's data model](https://www.notion.com/blog/data-model-behind-notion); [nixpkgs overlays](https://nixos.org/manual/nixpkgs/stable/#chap-overlays); [Figma's plugin system](https://www.figma.com/blog/how-we-built-the-figma-plugin-system/).

Protocols and papers: Wayland [architecture](https://wayland.freedesktop.org/architecture.html), [xdg-shell](https://wayland.app/protocols/xdg-shell), [frame callbacks](https://wayland-book.com/surfaces-in-depth/frame-callbacks.html); [RFC 6143 (RFB)](https://www.rfc-editor.org/rfc/rfc6143); [RFC 3986 (URI)](https://www.rfc-editor.org/rfc/rfc3986); [RFC 5147 (text fragments)](https://www.rfc-editor.org/rfc/rfc5147); [Erlang supervisors](https://www.erlang.org/doc/design_principles/sup_princ.html); [CRDTs, Shapiro et al.](https://inria.hal.science/inria-00555588); [The Line of Death](https://textslashplain.com/2017/01/14/the-line-of-death/); [magic SysRq](https://docs.kernel.org/admin-guide/sysrq.html); [`moveBefore`](https://developer.chrome.com/blog/movebefore-api); Elm guide [structure](https://guide.elm-lang.org/webapps/structure.html).

Inside the repositories: `docs/research/visual.md` and its mockups; `docs/decisions.md` (the Explorer keying bug, editor groups, perf at 138 widgets, Step 2); `~/Home/dartea/README.md`, `docs/block-dom.md`, `docs/runtime-top.md`; `vendor/teagent/docs/micro-os.md`, `live.md`; `core/widgets/host.ml`, `shell/www/connect.js`, `shell/src/Main.elm`, `shell/src/Code.elm`; the market research in `reports/` (outside the repository).
