# Software for TeaIDE

Design, 2026-12-04. Nothing in this document is built yet. It builds on `docs/os.md` (TeaIDE as an operating system), `docs/kernel.md` (teagent as its kernel) and `docs/self.md` (TeaIDE knows itself).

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
- **Showcase.** The Classic IDE's Agents' work view (`packs/classic-ide/IdeWork.elm`, a tab of the bottom panel): one ribbon per agent over time from the Bus `agents` rows, blue at work, magenta waiting for you, green done, red broken, in Carbon's palette; a ribbon at work shimmers and one that waits breathes; each ribbon is named at its left with its agent's title and a word for its state, and a press on a ribbon gives its tokens (`docs/design/drawing-work-1440.png`, `drawing-work-390.png`).
- Tests: `test/e2e/drawing-json.mjs` (any canvas decodes in the shell and re-encodes equal), `test/e2e/drawing.mjs` (pixels read back at 1440 and 390, the geometry probe, the pointer, the same element after a move, a restored context, reduced motion).

What is left:
- The widget maker's prompt and the catalog do not offer `Widget.drawing` yet.
- The rows give only when an agent last started something, so a ribbon starts where the chart first saw the agent; a chart of a past goal needs each agent's start and end in the `agents` rows.
- The 16384 and 32 MiB caps follow the stock widget space; a person's tuned `widget_space` does not reach the shell.
- Textures, keys and a resolution uniform need `Canvas` to declare them (teagent).

## Filesystems

An app can serve a folder: S3, a Notion workspace, a database's tables, a game's world. It is a host server that answers reads and writes on its scheme. A person or an agent mounts it with a handle in their namespace (R-T168).
- To an agent's file tools it looks like a folder, with the same rights, budgets and journal as the project.
- Writes go through review like any other change (`docs/os.md` §2.6).
- "IDE AirDrop" (`docs/collaboration.md`, "Sharing anything") is a drop onto another person's mounted folder.

## Games and gamification

TeaIDE's journal already records everything that happens to the work: goals, turns, reviews, approvals, rollbacks, budgets. A game is an app that reads it through the bus.
- **Gamification packs.** Quests ("review three changes today"), streaks, a team board, a map of the codebase as a world where agents walk to the files they change. They are off by default and fully configurable: a pack, never built in.
- **Real games.** Multiplayer through the session room's channels (`docs/collaboration.md`), drawn on the WebGL canvas, running in the same sandbox with the same budgets.
- **Rules that keep it honest.** A game may read the journal and show things. It may only change the work through the same calls and consent as a person.

## Distribution

- **Catalogs.** Git repositories with an index of packs (`docs/os.md` §9): TeaIDE's public catalog first, an organization's private catalog second.
- **Sharing.** An app is shared like anything else: a link, a drop onto a teammate, a fork.
- **Installing.** An install shows the manifest's rights as a consent card. An app from an unknown author runs with no network and no project writes until the person grants them.
- **Money.** `docs/business.md` keeps "no paid public marketplace at launch". The developer ecosystem comes first; a revenue share comes only when there is an audience. Running apps in our cloud (`docs/network.md`) is the paid seam.

## Order

1. **The app manifest and `teaide new app`.** The manifest is enforced as a ceiling (needs R-T141). `llms.txt` and the app skill, with five examples.
2. **The canvas primitive.** Canvas 2D and WebGL with GLSL, drawn by the shell; the showcase is the Classic IDE's Agents' work view (built 2026-12-04).
3. **Filesystem servers.** One example (an S3-compatible bucket or a SQLite database as a folder), mountable by an agent.
4. **The app-building MCP server**, so outside LLMs write, check, run and look at apps.
5. **A game and a gamification pack.** A codebase-as-world view of the agents' work, plus quests and a team board, off by default.
6. **The public catalog.**

Security comes before any of this reaches people outside the team: R-T140, R-T141 and R-T142 (`docs/requests.md`).
