# Software for TeaIDE

Design, 2026-12-04. Steps 1 and 2 of the order (below) are built, and so are servers, mounts and the network for apps (teagent 66be9d6, below); the rest is design. It builds on `docs/os.md` (TeaIDE as an operating system), `docs/kernel.md` (teagent as its kernel) and `docs/self.md` (TeaIDE knows itself).

The maintainer's words: TeaIDE should be like a real operating system, one that people write software for and ask their own LLMs to write software for. Anything can run in it, because almost everything in it is interpreted:
- a canvas drawn with GLSL shaders;
- a filesystem;
- a game, including one that turns the work itself into a game.

## What an app is

An app is a pack: Elm programs that teagent interprets, plus a manifest. The manifest names:
- what the app shows;
- what it serves;
- what it may call.

Nothing in an app is compiled into TeaIDE, so installing one is loading data. Its rights end at its manifest (R-T141's capability ceiling), and the person's consent decides the rest.

| Kind | What it is | Built on |
| --- | --- | --- |
| View | A panel, a tile, a full-screen app | widgets and presentations (`docs/os.md` §7) |
| Canvas | 2D or WebGL drawing, GLSL shaders as data | a surface primitive (below) |
| Server | Answers a scheme (`s3:`, `notion:`, `game:`) as a folder or a channel | teagent host servers (R-T166), namespaces (R-T168) |
| Filesystem | A server mounted as a folder in a person's or an agent's namespace | R-T168 roots, handles (R-T163) |
| Agent | A goal program with its own tools and budget | jobs (R-T164), `docs/kernel.md` |
| Layer | Changes to how TeaIDE itself looks and behaves | `docs/os.md` §2 |
| Game | Any of the above, reading the bus and the journal | the bus (`docs/os.md` §7.3) |

The self map (`docs/self.md`) includes every app's entries, so a person can open, move, share or ask about anything an app shows by name.

## Written by people and by their LLMs

An LLM can write an app as easily as a person, because the whole surface is small and typed:
- the Elm API of widgets;
- the manifest schema;
- the scheme protocol for servers.

TeaIDE publishes:
- **`llms.txt` and an app skill.** One page an LLM reads before it writes an app: the API, the manifest, five complete examples (a panel, a canvas, a server, a filesystem, a game) and the rules (no plain calls, everything through handles). This works the same for Claude, ChatGPT, Cursor or any other model.
- **An MCP server for building apps.** It offers `app.new`, `app.check`, `app.run` and `app.shot`, so an outside agent can create an app, type-check it in teagent, run it against fixtures and look at a screenshot of it. The widget maker (K1) is the built-in version of the same loop.
- **`teaide new app <name>`.** It creates a folder with the manifest, an example and a replay test. Edits load live (hot reload, last good, safe mode: `docs/os.md` §2.5).

## The manifest, `teaide new app` and `llms.txt` (step 1, built 2026-12-04)

**`app.json`.** An app is a folder with an `app.json`; a folder without one is a plain widget, and its manifest is still derived from its imports as before. `core/apps/app.ml` parses it at the boundary into `Apps.App.t` (strict: an unknown field, a repeated name or a misshaped value is refused with the field named) and prints it back the same:

```json
{ "name": "star-field", "title": "Star field", "version": "0.1.0", "author": "greg",
  "kinds": [ "canvas" ],
  "rights": { "modules": { "listen": "reads", "jira": "acts" }, "calls": [ "teaide.open_file" ],
              "files": "none", "commands": "none", "network": "none" },
  "entries": [ "StarField" ] }
```

`kinds` and `entries` are never empty (`'a * 'a list`), `rights.files` is none/reads/acts, `rights.commands` none/run, `rights.network` none or `{ "hosts": [...] }`. `scheme` (lowercase letters and digits, such as `recipes`) is there exactly when `kinds` holds `server` or `filesystem`. The rights become the ceiling's grants (`Module {name; access}`, `Call`, `Files`, `Commands`, `Hosts`).

**The ceiling.** `Widgets.Manifest.within` meets what the imports need (each imported integration module, plus `listen`) with what app.json grants: a call passes only when both let it. An imported module that app.json grants nothing of fails the load as `right_missing`, and the widget's card says "It imports jira, which app.json does not grant: add "jira": "reads" (or "acts") in rights.modules." A misshaped app.json fails as `app_unreadable` with the parser's sentence.

**Consent.** The first scan of an app offers its rights as one consent card (`consent_call.app_rights`: app, title, version, author, whether TeaIDE knows the author, and the rights as lines), with Deny and Allow and no Always. The system banner and phone pill name the app and keep its permissions in a collapsed **Details** list, one per line. **Review** shows the full request. It does not wait for the answer: an app TeaIDE shipped (byte for byte a shipped one) runs with its rights at once and asks for no card; any other app, whatever author its app.json names, runs narrowed until the person allows (modules read only, no changing single calls, no commands, files read only; there is no network for any widget yet). Deny keeps it narrowed. A changed app.json (other rights, another author) asks again. The card is drawn in the queue, on the phone and in the agents' tiles.

**Commands.** `rights.commands: "run"` lets an app run commands. Every command a widget runs is sealed (D111): a
one-shot terminal command runs in an APFS clone of the project under Seatbelt, with no network and no writes outside
the clone. What a reading command wrote stays in the clone. What a changing command wrote comes back as the widget's
diff (`diff.staged` by the widget), which reaches the project only when the person accepts it. A widget cannot start
a long-lived process or type into a terminal. A project's own CLI is better declared in `.teaide/commands.json` and
called as a typed function of the `Commands` module (`Commands.sqlggGenerateOnce`; D112). Its arguments are checked
against the declaration, its input goes on stdin, and its answer is `{ stdout, stderr, exitCode, durationMs,
timedOut }`. Its card says it in words. Only a typed command gets "Always", which binds to its declared shape.

**Last good.** When a saved change of an app does not build, the running program stays, a `widget.kept` event records why, and the card shows the last good version under a warning that names the failure. A plain widget still breaks as before.

**`teaide new app <name> [--kind view|canvas|server|filesystem|game] [--in <folder>]`.** It writes `<folder>/<name>/` (the person's `widgets` folder in TeaIDE's config by default): `app.json` with the owner as author, `<Name>.elm` made from the example of that kind (`examples/apps/`) and `tests/replay.json`. The core picks it up on its next scan and loads it live. The same comes as the palette's "new_app" form (the core-hosted `apps` integration, which agents can call too) and as words with no model: "new app called star-field", "make a new canvas app star field", "новое приложение star-field" (`core/self/new_app.ml`, read before the widget maker's words in the composer).

**`llms.txt` and the skill.** `Widgets.Llms.page` is generated from the sources the core loads: the outlines of `Widget`, `Live`, `Canvas`, `Bus` and `Scheme` as the host builds them, app.json, the rules, replay tests, the scheme protocol and the five examples whole, as compiled into the core from `examples/apps/`. The core serves it at `/llms.txt`; `docs/dune` promotes it to `docs/llms.txt`. The skill is `docs/skills/teaide-app/SKILL.md`.

**Replay tests.** `tests/replay.json` is `{ entry, steps }`: shows, hides, press, key, submit, pointer, feed, answer and ticks (that many ticks of the view's clock, fewer once it stops), run in teagent with no integration (`core/widgets/replay.ml`); after each step the view is checked as the display channel checks it.

**The five examples** (`examples/apps/`): `panel` (agents at work from the Bus, with a filter), `canvas` (a plasma shader that follows the pointer), `server` (a read-only `recipes:` scheme), `filesystem` (a `scratch:` folder in memory: list, read, write, remove), `game` (catch the star on an 8 by 8 grid, arrows or swipes).

Tests: `test/pbt/apps/test_examples.ml` (every example parses, loads within its own rights, passes its replay and appears whole in llms.txt; `teaide new app` of every kind gives an app whose replay passes); `test/pbt/apps/pbt_apps.ml` (app.json prints and parses back equal; the ceiling never lets through a call that app.json does not grant or the imports do not need, a withheld app no changing call, and a module granted nothing fails the load; words for a new app in English and Russian); `test/pbt/node` (`teaide new app` prints and parses back); `test/e2e/new-app.mjs` (a canvas app made by `teaide new app` loads live, draws, and its one consent card lists its rights).

What is left of step 1 (servers, mounts and the network are built since, below):
- **Installing.** The card comes on an app's first run; there is no install step, catalog or signature yet, and "known author" is only a word on the card: rights without a card come from provenance alone (docs/decisions.md, 2026-12-13).
- **Words** reach the composer's path only; a voice or roster summon does not make apps yet, and the self map does not yet list an app's entries apart from its widgets.
- The app-building MCP server (`app.new`, `app.check`, `app.run`, `app.shot`) is step 4.

## Servers, mounts and the network (built 2026-12-04, teagent 66be9d6)

teagent 29c20ad, 4416e24, 09f4e0e and 66be9d6 hold a program's `answer` and its model between requests, mount a scheme as a root, and give programs fetch to listed hosts. TeaIDE builds on them:
- **The protocol is teagent's.** `Scheme` is a module of teagent's now (TeaIDE's `core/widgets/lib/Scheme.elm` is gone), so the name is reserved. A server is `Scheme.server { scheme, init, answer }` with `answer : Scheme.Request -> model -> ( Scheme.Response, model, Cmd msg )`; an answer with commands is refused for now. The two examples moved to it; their views call their own `answer` on a copy, which their replays check.
- **An app's server runs on its own.** When an app whose `kinds` hold `server` or `filesystem` loads, and the person's standing for it is granted, the host compiles its first entry's `server` apart from its view and starts it with `Server.Program.started` under a job of its own, a child of the core's root (`app <name>, serving <scheme>:`). Each request's steps are charged to that job and bounded by 5,000,000 (the widget budget). The server's `scheme` must be app.json's. A new load of the app kills the old job and starts again, so the served model starts from `init` (the filesystem example's files are in memory and go with it).
- **Mounted for the person and every agent.** `Servers.Mounts` holds every mount by name. `Servers.Mounts.granted` is the OS that goals, questions and the core's root (`Agents.widest`) start from: the project with each mount's root put in by `Os.rooting` and a handle of that name, `Under /<scheme>`, with `Read` for a `server` app and `Read` and `Write` for a `filesystem` app. An agent reads and greps it like a folder (`readIn recipes "tea.md"`, `grepIn recipes { pattern, glob = "**" }`); an ambient `read "/recipes/tea.md"` is refused, and the contained shell does not see it. Writes and edits are staged in the overlay; the app's server sees `Write` or `Remove` only when the person accepts the diff and the agent's commit runs `Tools.commit`. A returned diff never reaches it.
- **One root, shared.** teagent tells two served roots apart by the identity of what `Tools.served` built, and a goal's OS must hold the same roots as the core's root. `Servers.Mounts` builds each mount's root once, when it is mounted (`Tools.served`), and `Servers.Mounts.granted` puts that same root into every OS it builds (`Os.rooting`, R-T179), whatever its APIs; each mount answers through the registry, so a restarted server keeps its root. A goal whose person skipped an API is still a child of the core's root.
- **Commits.** A filesystem app's mount answers `Scheme.Commit` (R-T180): each file is read first, written in order through its storage, and put back if one is refused, so an accepted diff lands whole or not at all. A `server` app answers `Unsupported`, and teagent writes file by file.
- **Another widget reads it.** The `Schemes` module (`core/widgets/lib/Schemes.elm`, a hosted device) has `Schemes.list scheme folder` and `Schemes.read scheme path`, both reading calls; a failure is `missing: …`, `refused: …` or `offline: …`. An app needs `"schemes": "reads"` for it.
- **Offline.** A mount answers `Unavailable` while its server is not running: its app waits for the person to allow its rights, it does not load, or its server does not build, start or answer the scheme app.json names. The registry remembers how each mount last answered and tells whoever mounted it when that changes: the host journals `mount.offline { mount, widget, why }` and `mount.online`, and the app's card shows "offline: <why>" over its view. When an agent's read, write, edit or grep under an offline mount fails, its step line says "offline: /<scheme>: <why>"; the program itself reads teagent's "the mount is offline: …; try again later". An SSH machine will be one more mount in the same registry, with a closure over its connection as the answer and no widget.
- **The network.** `Fetch` is plugged into every widget and layer. An app that imports it needs `rights.network` (else it does not load, and the card names `"network": { "hosts": [ ... ] }`). The ceiling grants `Handler.Ceiling.Hosts` with app.json's hosts, and the host answers `fetch.get` and `fetch.post` with `Device.fetched ~hosts` from the same grant, so a host outside the list is refused before any consent card, and so is every host while an unknown author's rights wait for the person. A personal widget can ask for a host when a control calls `Fetch.get`. The request waits for the person, and a single approval applies to the named host. An unattended plain widget (its `init`, a timer) reaches only a host the person already allowed always. `Media.load url` asks the same way, for the same host, and gives a sound, a picture or a video the widget draws (`core/widgets/lib/Media.elm`). Its address, `media/<widget>/<signature>/<the URL, base64url>`, is signed by the core and has no query, so a guest's veil leaves it whole. On this computer it redirects the screen to the URL; a phone or a guest through the cloud asks the core for the URL over its sealed stream (`TeaidePhone.media`, the shell's `x-media`) and loads it from there. A press that loads a sound or a video plays it for whoever pressed, in their own browser: the core answers that press's socket alone with `info media_loaded`, and their `x-media` starts the player. Anyone else watching the widget sees the player paused. A browser that lets a page play sound only within a press (Safari, an owner who took longer than five seconds to allow the host) keeps it waiting, and the player says Press play to hear it until they do. What fetch answers counts as text from outside (R-T142).
- **A fix on the way.** The scan offered an app's consent card again on every scan (an eager `Option.fold ~none:`), which a log that grows with mount events turned into a loop; it now offers once.

Tests:
- `test/pbt/apps/pbt_mounts.ml`: an agent's writes to the filesystem example's mounted folder never reach its server before the diff is approved, all of them do after, and none when it is returned.
- `test/pbt/apps/pbt_apps.ml`: a widget's fetch reaches only app.json's hosts and only once granted; any other host is refused by the ceiling before the person, and by the fetch device too.
- `test/pbt/apps/test_examples.ml`: the examples' replays on the new API.
- `test/e2e/apps-served.mjs` (10 checks, recorded model): another widget reads `recipes:tea.md`; an agent's grep through the `recipes` handle finds it; the `/notes` mount of an app by an unknown author is offline on its card and in the agent's step line; the agent's write to `/scratch/plan.txt` waits in review, is not on the server before Accept, and is there after.

What is left:
- A server's commands are refused; running them under the app's ceiling and journal is what an S3 or SQLite server needs (teagent).
- A server's model is lost when its app reloads; nothing persists a filesystem app's files.
- Text an app's server answers is not yet marked as from outside (R-T142): a read through a mount is a plain `read`, and the untrusted marks name calls. Only granted apps are mounted meanwhile.
- `Schemes` reads only; a widget writing to another app's filesystem would need a consent card per write.
- The person's own file views do not list mounts yet, and an app's mount is shown only on its card.

## Canvas and GLSL

Dartea compiles `elm-explorations/webgl` with GLSL shaders since b435d2f, so the shell can draw WebGL today. Widgets are interpreted by teagent, not compiled, so a widget's canvas needs a surface primitive:
- **The value.** A widget returns `Canvas.gl { width, height, vertex, fragment, meshes, uniforms }` or `Canvas.draw { width, height } shapes` (teagent R-T174, `docs/live.md` in teagent) as a value: shader source is a string, a mesh is a flat list of floats per attribute.
- **The shell's side.** It compiles the shaders once per source, keeps the GL context in the surface layer (`docs/os.md` §4.5) and sends only uniforms on each frame.
- **Frames run in the shell.** An animation's time runs there (the `Time` uniform), and the widget's `update` is asked only for events.
- **Budgets.** Shader and mesh size count against the program's space (R-T141).

Canvas 2D (paths, text, images) is the same primitive without shaders.

What is built (2026-12-04, teagent 74826b7):
- `Widget.drawing : Canvas.Canvas msg -> Widget msg` puts a canvas in a widget's view (`core/widgets/lib/Widget.elm`).
- On the host, `Widgets.Host.displayed` turns a view into what the display channel carries: each `Drawing` is parsed with teagent's `Canvas.of_value`, which checks the meshes and runs the shaders through Dartea's `Glsl` (parse, link, every attribute and uniform given with its type), and travels as `["Drawing", Canvas.to_json canvas]`. A canvas that does not pass fails the widget as `misshaped`, with the checker's report (a `SHADER PROBLEM` for a shader that does not parse). The same applies to Auto views, the self map's trees and a widget's sighting.
- `test/pbt/core/pbt_canvas.ml`: a `Canvas.gl` in a widget's view reaches the display channel as teagent's canvas, unchanged, and a broken shader becomes a `misshaped` failure with Dartea's own report.

The shell draws it (2026-12-04):
- `shell/src/Drawing.elm` parses `["Drawing", …]` into a typed canvas (WebGL shaders, meshes and uniforms, or Canvas 2D paths, text and images, with the path to its pointer handler) and gives it, re-encoded, to `<x-drawing>` (`shell/www/drawing.js`), a plain custom element beside `layer.js`. It sits in the widget's view, which is a surface of the layer (`docs/os.md` §4.5), so moving the view keeps the element, its GL context, its compiled shaders and its clock.
- **WebGL.** Each shader pair is compiled once per context, cached by a digest of its sources; meshes are uploaded when they change; a frame only sets the uniforms and draws. `Time` is the shell's clock (seconds since the element first drew), and only a picture that reads it asks for frames, and only while it is on screen. A lost context is restored and redrawn.
- **Canvas 2D.** Paths (move, line, quadratic, cubic, arc, close; fill and stroke), text in the shell's font, and images from `data:` URLs only, so a picture cannot reach the network.
- **Size.** As wide as its slot and as tall as the canvas says; the backing store is that times `devicePixelRatio`, resized with the slot and when the ratio changes. WebGL draws clip space over the whole box; Canvas 2D draws its coordinates at the one scale that fits.
- **Limits.** A side over 16384 (as the host's `Canvas.of_value`) or meshes over 4,194,304 numbers (a widget's 32 MiB of space at 8 bytes a number) is not drawn; a notice says why.
- **Pointer.** A press, a release and the moves while pressed (at most one a frame) go to the core as `widget.pointer` and reach the widget's `Canvas.onPointer` handler as `Canvas.pointer`, in the canvas's coordinates. `Canvas` declares no key handler, so keys are not sent.
- **Rows named beside a canvas.** `Widget.labelled { pitch, rows = [ { label, note } ] } body` puts a row a lane, `pitch` CSS pixels tall, down the left of `body`: the label in the primary text colour, ellipsised (the row's title holds it whole), the note in the secondary colour in a column of its own, both in label-01. A canvas draws no themed text, so a chart's lanes are named in the page's own type and colours, in g100 and g10 alike. The rows' column is as wide as its longest row and at most half the frame.
- **Reduced motion.** Under `prefers-reduced-motion` the clock stands still until the person presses Play on the canvas.
- **A widget's clock (D109, 2026-12-05).** Widgets have no `Time`, `Browser.Events` or `Process` kernel. `Widget.every ms msg body` sends `msg` every `ms` milliseconds and `Widget.onFrame msg body` on each frame the screen draws, never faster than every 33 ms, so a canvas that moves (particles, a game's loop) steps its model on each one. The shell draws the body inside `<x-ticker>` (`shell/www/ticker.js`), which fires on animation frames only while it is on screen (not while the page is hidden, the element is scrolled away or in a hidden dock) and stops for good once the widget closes; each tick is a `widget.event` on the path to `onTick`. The core lets a tick in only while some compositor shows the widget, 33 ms after the last one, and not while the one before is still being taken (`Widgets.Clock`, `test/pbt/core/pbt_clock.ml`), so no page can make a widget burn the machine. A frame's message carries no time; teagent R-T188 asks for `Live.every` and `Canvas.onFrame` with the elapsed milliseconds.
- **Showcase.** The Classic IDE's Agents' work view (`packs/classic-ide/IdeWork.elm`, a tab of the bottom panel): one ribbon per agent over time from the Bus `agents` rows, blue at work, magenta waiting for you, green done, red broken, in Carbon's palette; a ribbon at work shimmers and one that waits breathes; each ribbon is named at its left with its agent's title and a word for its state, and a press on a ribbon gives its tokens (`docs/design/drawing-work-1440.png`, `drawing-work-390.png`).
- Tests: `test/e2e/drawing-json.mjs` (any canvas decodes in the shell and re-encodes equal), `test/e2e/drawing.mjs` (pixels read back at 1440 and 390, the geometry probe, the pointer, the same element after a move, a restored context, reduced motion).

What is left:
- The widget maker's prompt and the catalog do not offer `Widget.drawing` yet.
- Under `prefers-reduced-motion` a widget's ticker still runs; only a canvas's own clock stands still.
- The rows give only when an agent last started something, so a ribbon starts where the chart first saw the agent; a chart of a past goal needs each agent's start and end in the `agents` rows.
- The 16384 and 32 MiB caps follow the stock widget space; a person's tuned `widget_space` does not reach the shell.
- Textures, keys and a resolution uniform need `Canvas` to declare them (teagent).

## Filesystems

An app can serve a folder: S3, a Notion workspace, a database's tables, a game's world. It is a host server that answers reads and writes on its scheme. A person or an agent mounts it with a handle in their namespace (R-T168).
- To an agent's file tools it looks like a folder, with the same rights, budgets and journal as the project.
- Writes go through review like any other change (`docs/os.md` §2.6).
- "IDE AirDrop" (`docs/collaboration.md`, "Sharing anything") is a drop onto another person's mounted folder.

An app of the kind `filesystem` is mounted this way today (`examples/apps/filesystem`, in memory, writable through review); see "Servers, mounts and the network" above.

## Games and gamification

TeaIDE's journal already records everything that happens to the work: goals, turns, reviews, approvals, rollbacks, budgets. A game is an app that reads it through the bus.
- **Gamification packs.** Quests ("review three changes today"), streaks, a team board, a map of the codebase as a world where agents walk to the files they change. They are off by default and fully configurable: a pack, never built in.
- **Real games.** Multiplayer through the session room's channels (`docs/collaboration.md`), drawn on the WebGL canvas, running in the same sandbox with the same budgets.
- **Rules that keep it honest.** A game may read the journal and show things. It may only change the work through the same calls and consent as a person.

## The Chat API (board K; milestone 1 built 2026-12-12)

Chats expose typed subjects and a widget's `app.json` claims what it does with them ([board K](design/mockups/ChatApi.dc.html)).

- **Subjects** (`chat_subject` in the protocol, `core/chat_api/subject.ml`): `file.changed {checkout, path, before, after, standing}`, `file.read {checkout, path, line?}`, `changes {chat}`, `link {url}`, `command.ran {command, outcome}`. A chat line's subject comes from the action records the chat already keeps (Read, Ran, Edited, web reads, links in the words).
- **The `chat` section of app.json**, parsed strictly in `core/apps/app.ml` (an unknown field, a claim made twice, words without listening, a cover over 60 s or a preview over 240 px is refused with the field named):
  ```json
  "chat": {
    "opens":    [ { "subject": "file.changed", "as": "diff" } ],
    "previews": [ { "subject": "link", "match": "figma.com/file/*", "height": 160 } ],
    "listens":  [ "chat.active", "turn.started", "turn.finished" ],
    "reads":    "words",
    "appears":  [ "inline", "banner", { "cover": { "seconds": 20 } } ],
    "acts":     [ "chat.say", "changes.rule" ]
  }
  ```
- **Rights.** Every claim adds a line to the app's consent card, the one the core already offers at scan (`app_rights`): "Know when I'm in a chat and for how long — not what I or the agents write", "Appear in my chats as a card", "Cover the screen for up to N seconds — always with Skip; the agents keep working". The card shows in the chat thread too. Nothing is granted by default; Allow lets the app into chats (`chat.access_granted`), and **Settings → Chats** (Apps with access to chats) takes it out again (`chat.access_remove`).
- **Level 2, a widget in every chat.** The core feeds a widget it let in the `chat` source: the chat the person is in (the shell says so with `chat.present`), their whole minutes in chats, and the newest turn as it starts and finishes. The turn's words come only with `"reads": "words"`; without it the kernel leaves them out of every event (`Chat_api.Activity.fed`). In Elm: `Chat.listen GotActivity`, and `Chat.appear Chat.Inline view`, `Chat.Banner` or `Chat.Cover { seconds, skipped }` as the root of the view. The core decides where it shows from the grant (`chat.appeared`/`chat.vanished`), clamps a cover to the granted seconds and ends it one second after. The shell draws the inline card in the thread with the widget's buttons, and the cover over the whole screen with a Skip that needs a one-second hold; the agents keep running underneath.
- **Level 3, the bar** (built 2026-12-14). `"bar": { "knows": [ "time.active" ], "shows": "above" }` in app.json gives a widget a place in the app bar, two lines on the consent card: "Know how long I'm in TeaIDE — not which app I'm in, nor what I or the agents write", and "Show above any app — a card in the open chat, a banner over the rest; until then only its place in the bar" (`"shows": "bar"` is the place alone). Every window says `person.active` every ten seconds while it is looked at and was touched in the last five minutes, and never which app is open; the core adds the time between these words, at most 20 seconds for each (`Chat_api.Stay`). In Elm: `Bar.countdown { number, seconds } Counted` counts that time down and stands still while the person is away, `Bar.waits { glyph, reading, body, links }` as the root of the view waits in the bar, and `Bar.asks { glyph, reading, heading, text, go, others }` asks for the person. The core says where it is (`chat.appeared` at `bar` or `above`). The shell draws it: on a desktop an item before Commands whose click opens what it holds, and when it asks the item is teal, the open chat has the card, and any other app has a banner at the top right. On a phone the agents' pill holds the bar's apps, and opens by itself when one asks outside a chat. Remove from the bar (`bar.place`, `bar.placed`; `Bars.place` for a widget, `bars__place` over MCP) takes it out of sight on every device, and Settings → Chats puts it back. A countdown starts again with the core.
- **The example**: `examples/apps/eye-break` (the 20-20-20 rule: after 20 minutes in TeaIDE it asks to look 6 m away; Start covers the screen with a dot and a 20 s countdown). `TEAIDE_CHAT_MINUTE` shortens a minute for tests.
- **Level 1, Open with.** An Edited line gets **▾** once some app the person let in claims `file.changed` (`chat.access_granted` carries the subjects an app opens). The menu lists the built-in Editor first, then each claiming widget, and "Always open changed files with X", kept per person and subject (`chat.opener`, `chat.opener_set`); the line then says where it opens, and a click on it opens there. Opening sends `chat.open {widget, subject}`; the core keeps it for that widget (`chat.handed`) and hands it over the `chat.opened` source only if the widget's app.json claims that subject (`Chat.opened Opened` in Elm). The shell draws the widget beside the chat in the editor's place, with Close. On a phone the menu is a bottom sheet. The example is `examples/apps/tiny-editor`.
- **For the LLM.** `llms.txt` § Chat API holds the subjects, the app.json section, the Elm API and both examples whole. Two reading tools of the `agents` integration, the same for every model and over MCP: `agents.chat_subjects` (each subject's name, fields and the line that carries it, from `Chat_api.Subject`) and `agents.chat_sample {subject}` (a real one from the person's chats, newest first, for a replay step). A widget is made by asking in a chat through the ordinary agent path, which reads llms.txt; nothing reads the person's words for keywords.
- **Left for milestone 2:** previews (Figma) in the thread, the banner over the composer (drawn inline for now), `chat.say` and `changes.rule` from Elm, opening `file.read`, `link` and `command.ran` from their lines, "Make another widget open this…" and Terminal in the menu, the bar's always-on widgets (level 3).

## People and Phone: the API base of Share (board L; built 2026-12-12)

A built-in app has no private API: whatever it does, a widget can do with the same rights (DESIGN.md §14, the ratchet in `shell/apiparity`, `docs/dev.md`). Share's People and Your phone ([board L](design/mockups/People.dc.html)) become factory widgets on two public modules of the widget library. This milestone is the API only. The shell's own views are unchanged.

- **`People`** (`core/widgets/lib/People.elm`):
  - `here : (List Person -> msg) -> Sub msg`: who is in the project and where (screen, file, item), each with a role and `Owner` or `Joined`.
  - `agents : (List Agent -> msg) -> Sub msg` (built 2026-12-13): the agents in the chat the owner is in, the one Share was pressed in. First the model the chat answers with (the one chosen for it, else the one that answered last, else the project's), then each other model its own agents ran on (`budget.tick`), once each by the name people know it by: "Claude", "Codex", "Qwen", or the model's own name. Every model counts the same; `colour` and `mark` (the maker's mark, `"claude"`, `"openai"`, `"qwen"` or `Nothing`) only draw its face. Only what `Team.Sight` holds of that chat counts (`Team.Crew`), so a guest held to one chat sees her chat's agents and none of another's (`test/pbt/team/pbt_held.ml`). Nothing while the owner is in no chat. Needs `"people"` like `here`.
  - `invites : (List Invited -> msg) -> Sub msg`: the links that still admit, never their secret.
  - `invite : { name, role, hours, scope } -> Task Problem Invite`: the link, its id, the person, the role, when it stops admitting and its scope.
  - `revoke : String -> Task Problem ()`.
  - Roles are a closed variant: `Watch | Comment | Drive | RunAndApprove`, which is guest, member, builder and approver on the roster.
  - Scope is `ThisProject | ThisChat String`.
  - Problems are typed: `NotAllowed`, `AboveYourRole`, `UnknownChat`, `NameEmpty`, `NameTooLong`, `NameNotText`, `UnknownInvite`, `Unreachable` (no address another computer reaches, so no link: never a loopback one), `NobodyPressed`, `Declined`, `NotGranted`, `Failed String`.
- **`Phone`** (`core/widgets/lib/Phone.elm`):
  - `paired : (List Device -> msg) -> Sub msg`.
  - `pair : Task Problem Pairing`: the code, a QR data URI, the link, its lifetime in seconds, and its reach, `SameWifi | Tailscale | NotReachable`.
  - `revoke : String -> Task Problem ()`.
  - Problems: `OwnerOnly`, `UnknownDevice`, `NobodyPressed`, `Declined`, `NotGranted`, `Unreachable` (a test notification that got no answer in 10 s), `Failed String`.
- **`Cloud`** (`core/widgets/lib/Cloud.elm`), this computer's TeaIDE account (docs/cloud.md). A module of its own, not a grown `Phone`: `Phone` is this computer's own LAN or Tailscale pairing and works with no account; `Cloud` trusts a server and spans computers, so it has its own right.
  - `account : (Account -> msg) -> Sub msg`: `Unconfigured` (no `TEAIDE_CLOUD` and no earlier sign-in), `SignedOut`, or `SignedIn { name, device }`.
  - `devices : (List Device -> msg) -> Sub msg`: this computer first (`ThisDevice`), then the account's other devices (`OnTheAccount`), then the phones paired here (`PairedHere`) when `"devices"` is granted too. Each carries its `form` (built 2026-12-13), what its enrolment recorded it is (docs/cloud.md): `Phone`, `Mac` (this computer, when the core knows it runs macOS), `Computer`, or `Unrecorded` for a device enrolled before kinds were, never guessed from its name. A phone paired here is a `Phone`.
  - `owner : (String -> msg) -> Sub msg` (built 2026-12-13): the owner's name as people see it, the account's name when signed in, else the computer's user name capitalised. It is the core's own rule for the owner's name (`host` in the listener), defined once in `core/bin/main.ml`.
  - `signIn : String -> Task Problem { name, device }`, `signOut : Task Problem ()` (removes this computer from the account, then forgets the sign-in), `revoke : Device -> Task Problem ()` (a phone paired here is unpaired, which needs `"devices": "pair"`).
  - Problems: `NoServer`, `OneAccountOnly` (the cloud keeps one account; another name is refused), `NotSignedIn`, `Unreachable`, `Refused`, `UnknownDevice`, `NameEmpty`, `NameTooLong`, `NameNotText`, `OwnerOnly`, `NobodyPressed`, `Declined`, `NotGranted`, `Failed String`.
  - `Phone` also gained `reach : (Reachable -> msg) -> Sub msg` (how a phone reaches this computer now, the origin, and the Wi-Fi switch: `WifiOn origin | WifiOff origin | WifiUnavailable why`), `test : String -> Task Problem ()` (a test notification) and `wifi : Switch -> Task Problem ()` (`TurnOn | TurnOff`, the person's Same Wi-Fi switch; needs `"devices": "reach"`).
- **Rights in app.json.** `"people": "none" | "see" | "invite"`, `"devices": "none" | "see" | "pair" | "reach"` and `"account": "none" | "see" | "sign-in"` sit in `rights` (`core/apps/app.ml`). `invite`, `pair` and `sign-in` include seeing; `reach` includes pairing and also turns Same Wi-Fi on and off. The modules `People`, `Phone` and `Cloud` cannot be granted through `modules` or `calls`, only through these sections. A widget with no app.json (a plain or pack widget) gets none of them.
- **The consent card's lines:**
  - "See who is here in this project and where they are"
  - "Make and revoke invite links to this project as you, never with a role above yours"
  - "See the phones and tablets paired with this computer"
  - "Pair a phone or tablet with this computer and unpair one, when you are its owner"
  - "Let phones on this Wi-Fi reach this computer, or stop them"
  - "See the TeaIDE account this computer is signed in to, and its devices"
  - "Sign this computer in to your TeaIDE account and out of it, and remove one of its devices, when you are its owner"
  - Until the person allows an unknown author's app, it may only see. Each invite, revoke, pair and unpair still asks on its own card, which names the person, the role, the hours and what the link opens.
- **As whom.** A widget acts for the person who pressed, through the same checks the person's own socket has (`runs` in `core/listener/listener.ml`):
  - Only an owner or an approver may invite.
  - An invite's role is never above the inviter's. The door refuses it (`invite_role_above`).
  - Only the computer's owner pairs. A phone may unpair only itself.
  - Only the computer's owner signs in, signs out and removes a device; a member or a phone is refused as `owner_only`.
  - A call nobody pressed for (at start or on a feed) is refused as `NobodyPressed`.
  - The widget never gets more rights than the person running it.
- **Factory widgets.** A factory widget ships as an app folder with `"author": "teaide"` inside TeaIDE's pack. It gets these rights through that app.json, by the same mechanism, with no bypass. An app in a shipped pack is TeaIDE's own, so it asks for no rights card; the person's press answers its irreversible calls, as for a shipped widget's integration calls. An app from anywhere else still gets both cards.
- **Your devices** (`packs/home/devices`, `"account": "sign-in"`, `"devices": "reach"`) is the first factory widget. Its view is a `Widget.sheet`: the opener (`OpenedByWords "Sign in"`, or `OpenedByFace name` once signed in) is the button in Home's top line, and the heading and blocks are the sheet it opens. Signed out it offers the server's providers as `Widget.ways` (full-width bordered buttons, each led by its brand's mark), Continue with SSO under At work, and a work email for it; while the person finishes in the browser it shows the page's code with `Widget.oneTimeCode` and closes the sheet's flow with `Widget.actions` (Cancel, Open the page again); signed in it lists the devices with Test notification and Revoke (which asks in the row), says how a phone reaches this computer, and shows a one-time code with its QR and countdown. Same Wi-Fi asks first in a system sheet (`Widget.asking`, with a `paragraph` of `Prose` and `Mono` phrases), and Change lists the ways with Turn off. The sheet's blocks are public widget constructors (`lede`, `section`, `listing`, `fact` with its own presses, `obstacle`, `scan`, `presses`, `entryField`, `paragraph`, `asking`), drawn by `Ui.Os`. `entryField`'s `start` is the text the field shows until the person types. Rows lead with the device's form: `MobileIcon` for a phone, the computer icon for a computer or a Mac, and the connect icon when unrecorded; the account row says "Signed in with GitHub · this Mac" (the provider, then this Mac when this computer is a known Mac, else its device name); the lede says "Your phone acts for you…" when a phone is listed and "Your devices act for you…" otherwise (the core does not know a phone's platform, so it never says "iPhone"). A widget with an `"account"` right is the owner's own: guests and members never get its frames. While a sign-in, sign-out or revoke is pending it says so and sends nothing again; when a project's own copy of the widget makes it ask on a card, `Cloud.waiting` lets it say "Waiting for your answer…". A project's `packs/<pack>` widget counts as Shipped only when it is byte for byte the shipped one (docs/decisions.md, 2026-12-13). e2e: `test/e2e/devices.mjs`, and `test/e2e/sign-in.mjs` for the sign-in sheet.
- **Waiting for you** (`packs/home/waiting`, entry `WaitingForYou`, `"waiting": "acts"`, `"listen": "reads"`, board M) is a `Widget.liveTile` whose face is `Widget.waitingTile` and whose screen is `Widget.waitingFeed`. The core reads it (`core/waiting`): each followed source through the official tools of its own MCP server, with the person's own sign-in: Sentry `find_organizations` and `search_issues` (unresolved, new), GitHub `list_notifications` (review requested, checks, mentions, assigned), Linear `list_issues` (assigned to me, started or unstarted), Datadog `search_datadog_monitors` (status:alert), Stripe `stripe_api_read` (failed payment intents), Grafana `alerting_rules_read` (firing). Each answer becomes one `Protocol.waiting_item` (`protocol/schema`), merged by key, newest first (`Waiting.Feed`, property tests in `test/pbt/waiting`). The core serves it as the `waiting` integration: `items`, `detail` (the error's stack, the failing job's log, the issue's text), `seen`, `later` (4 hours), `mute` (a kind), `follow` (add, drop) and `undo`, so agents and any model change it the same way; the person's choices live in `.teaide/waiting.json`. Ask an agent is the `AskAgent` action: `chat.new` with `waiting` set attaches the item (`application/vnd.teaide.item+json`) and starts with "Fix this.", "Review this." or "Look into this.". `items` also answers `connected` (the sources whose integration is connected now, by the hub: present and not off, failed or connecting) and `offers` (every source with its title and what it brings); with none connected and nothing listed the face is `Widget.waitingNone` and the screen `Widget.waitingNoneFeed`, whose one action is `Action.Open Action.StoreIntegrations`: the Store on its Integrations chip, the apps whose `store.json` page has `feeds` (the search answers it). A live tile's face runs local actions like the body does (the face is drawn with the shell's compositor). Sources are read every `TEAIDE_WAITING_EVERY` seconds (60); `TEAIDE_WAITING_NOW` stands the clock still for a demo world. An item that arrives from a source already read is pushed to every paired device (`Outbox.announce`). e2e: `test/e2e/waiting.mjs`, and with nothing connected `test/e2e/waiting-empty.mjs`.
- **People** (`packs/home/people`, entry `Share`, `"people": "invite"`, `"devices": "see"`) is the second. Its `Widget.sheet` opens with `OpenedByShare` from Share in the Chats app's bar: who is here now (`hereNow` of `PersonHere` and `AgentHere`: the people, the owner as "(you) · owner", then `People.agents` as "Claude · agent", each agent's face its maker's mark on its colour), an invite to this chat or the whole project (a `pair` of the name's `entryField` and a dropdown `oneOf` for how long the link works, a switcher `oneOf` of the four roles, radios of "This chat", the default when Share is pressed in a chat and `Unavailable` outside one, and "All of <project>", and who can open the link: a `helper` on a tailnet, else an info `notification`), then the link once with Copy (`linkField`) and the links that still let people in, each with Revoke asked in the row (rows led by `LeadPerson`); a revoked link leaves the sheet. Expiry times are said in the owner's local time (`People.zone`).
- **Scope.** An invite can carry a scope (`invite_scope` in the protocol, `"scope"` in the invite book). A one-chat scope (`chat:<key>`, the key as presence names it, such as "goal:g1@sqlgg") holds the guest to that chat by default-deny: `Team.Sight` classifies every logged event by an exhaustive match (the chat's goal, agents, steps, tool calls, diffs and hunks, decisions, consents, comments on its files, its thread's questions, the files it touched, and the desktop pack she is drawn in; nothing else), and `Team.Asks` every command and reply (writing in that chat as her role allows, commenting on its hunks, opening the files it touched read-only, following, leaving; another chat, a file outside it and the terminal come back as `outside_chat`). An unknown key is `invite_chat_unknown`. A guest's words never start a turn of the owner's model when it runs on the owner's Claude or ChatGPT plan: they come back as `plan_owner_only` (decisions.md, 2026-12-19).
- **The example** is `examples/apps/people-count`. It lists the people here and makes an invite link for a guest to comment for a day. Its replay feeds `people.here` and answers `people.invite` with an `answer` step (`{ "answer": { "call": "people.invite", "data": [...] } }`, or `"error": "<the problem's case>"`).

## Audio: sound from the microphone (board ConsentSheet, microphone; built 2026-12-19)

Sound is a platform API, never a Terminal workaround. **`Audio`** (`core/widgets/lib/Audio.elm`, the right `"audio": "acts"` in rights.modules):

- `recorder : (Recorder -> msg) -> Sub msg`: `Idle | Asking | Recording Duration | Stopped Clip | Denied | Unavailable String`.
- `clips : (List Clip -> msg) -> Sub msg`: the widget's own clips, the newest first.
- `record : Task Problem ()`: the system sheet names the widget, lists the inputs the OS names (System default first), and offers Deny and Allow once; there is no Always, so each recording asks again. Only a press records (`NobodyPressed` otherwise), one clip at a time (`Busy`).
- `stop : Task Problem ()`, `delete : ClipId -> Task Problem ()`, `player : Clip -> Widget msg` (native play and pause), and `id`, `duration`, `recorded`, `milliseconds`, `clock`.
- Problems: `Busy`, `NobodyPressed`, `Declined`, `Missing`, `NotGranted`, `Failed String`.

The device that allowed it streams 16 kHz mono PCM in chunks through the composer's own capture element, as a `dictation.audio` take named by the clip (owner only); each step is one `clip.changed` event (started, stopping, saved, failed, deleted), and `Audio.recorder` follows them; the core keeps a step only when the log's recorder for that clip is in the state it needs (`core/clips/recorder.ml`), caps a clip at 15 minutes, and saves a WAV in the widget's data folder (`<config>/apps/<name>/data/recordings/`), sent nowhere. The shell plays it from `/clips/<widget>/<clip>.wav` with a key the core signs (HMAC-SHA256); any other address plays nothing. Guests see none of it. Tests: `test/pbt/clips`, `test/e2e/recorder.mjs`.

## Distribution

- **The IDE Store** (`docs/store.md`, built 2026-12-05). Signed `.teaapp` packages and signed, hash-chained indexes, read from any number of stores in settings. An organization can pin its private store and block the public one. Installs and updates go through the consent card, and each app has its own storage folder.
- **Sharing.** An app is shared like anything else: a link, a drop onto a teammate, a fork.
- **Installing.** An install shows the manifest's rights as a consent card. An app from an unknown author runs with no network and no project writes until the person grants them.
- **Money.** There is no paid public marketplace at launch. The developer ecosystem comes first; a revenue share comes only when there is an audience. Running apps in our cloud (`docs/network.md`) is the paid seam.

## Order

1. **The app manifest and `teaide new app`.** The manifest is enforced as a ceiling (needs R-T141). `llms.txt` and the app skill, with five examples (built 2026-12-04; what is left is listed above).
2. **The canvas primitive.** Canvas 2D and WebGL with GLSL, drawn by the shell; the showcase is the Classic IDE's Agents' work view (built 2026-12-04).
3. **The IDE Store** (`docs/store.md`; built 2026-12-05). It covers:
   - app storage, packages with ed25519 seals, typed verdicts;
   - install, update and remove through the consent card, asking again when rights grow;
   - signed catalogs from settings, with an organization's pin;
   - the Store screen at every width, words with no model, agents' search and proposals;
   - `teaide app publish`.

   Left: a public store (the maintainer approves the hosting), ratings, key rotation.
4. **Filesystem servers.** One example (an S3-compatible bucket or a SQLite database as a folder), mountable by an agent.
5. **The app-building MCP server**, so outside LLMs write, check, run and look at apps.
6. **A game and a gamification pack.** A codebase-as-world view of the agents' work, plus quests and a team board, off by default.
7. **The public store**, hosted as `docs/store.md` describes, once the maintainer approves it.

Security comes before any of this reaches people outside the team: R-T140, R-T141 and R-T142 (the private request log).
