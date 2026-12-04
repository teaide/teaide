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
- **The value.** A widget returns `Canvas.gl { meshes; shaders; uniforms }` as a value: shader source is a string, meshes are arrays.
- **The shell's side.** It compiles the shaders once per source, keeps the GL context in the surface layer (`docs/os.md` §4.5) and sends only uniforms on each frame.
- **Frames run in the shell.** An animation's time runs there, and the widget's `update` is asked only for events.
- **Budgets.** Shader and mesh size count against the program's budget (R-T141).

Canvas 2D (paths, text, images) is the same primitive without shaders.

Requests:
- a new teagent request for a `Canvas` value and its decoder;
- shell work in `layer.js`;
- a property test that a widget's canvas round-trips through the display channel.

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
2. **The canvas primitive.** Canvas 2D first, then WebGL with GLSL. One showcase: a live chart of agents' work drawn with shaders.
3. **Filesystem servers.** One example (an S3-compatible bucket or a SQLite database as a folder), mountable by an agent.
4. **The app-building MCP server**, so outside LLMs write, check, run and look at apps.
5. **A game and a gamification pack.** A codebase-as-world view of the agents' work, plus quests and a team board, off by default.
6. **The public catalog.**

Security comes before any of this reaches people outside the team: R-T140, R-T141 and R-T142 (`docs/requests.md`).
