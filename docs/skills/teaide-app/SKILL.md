---
name: teaide-app
description: "Write an app for TeaIDE: a folder with app.json and Elm (Dartea) modules that teagent interprets, a view, a shader canvas, a game on keys and swipes, or a server or filesystem for a scheme. Use when asked to make, change or fix a TeaIDE app or widget, its app.json, its rights or its replay test."
---

# A TeaIDE app

Read `docs/llms.txt` whole first (a running TeaIDE serves the same page at `/llms.txt`). It is generated from the
sources the core loads, so its modules, rules and examples are the ones that build:

- the widget API: `Widget`, `Live`, `Canvas`, `Bus`, with keys, swipes and labelled fields;
- servers and the network: `Scheme` (a server built with `Scheme.server { scheme, init, answer }`), `Schemes` (another
  app's scheme, read from a widget) and `Fetch` (only to the hosts app.json lists);
- `app.json`: name, title, version, author, kinds, `scheme` (a server's or a filesystem's), rights (`modules`,
  `calls`, `files`, `commands`, `network`), entries;
- the rules: no plain calls, everything through a module the core gives, and the ceiling (what the imports need and
  app.json grants, both);
- replay tests;
- five complete examples, also in `examples/apps/`: `panel`, `canvas`, `server`, `filesystem`, `game`.

## How to work

1. Start from the example of the kind: `teaide new app <name> --kind view|canvas|server|filesystem|game`, or copy the
   folder from `examples/apps/`. It gives `app.json`, the entry module and `tests/replay.json`.
2. Change the module. Keep `app.json`'s rights to what the module imports: a module it imports that app.json grants
   nothing of does not load, and the failure names the right to add. Ask for `acts` only when the app changes
   something.
3. For a server or a filesystem: expose `server` from the first entry, with `answer : Scheme.Request -> model -> (
   Scheme.Response, model, Cmd msg )` answering `Cmd.none`, and name the same scheme in app.json's `scheme`. TeaIDE
   runs it on its own once the person allows the app and mounts it as `/<scheme>` for agents (read-only for a server,
   writable for a filesystem, each write only after the person approves the diff). The view is a separate program:
   it calls its own `answer` on a copy, which the replay test checks.
4. Keep the replay test true: a few steps that show the app's first view, one interaction and what it changes.
5. Save. TeaIDE reloads the app live; if the save does not load, the last good version keeps running and the card says
   why. The person sees the rights once, on one consent card.
6. To publish it (`docs/llms.txt`, "Publishing to a store"): fill in `store.json` (summary, licence, tags,
   screenshots), raise `version`, then `teaide app keygen` (once), `teaide app pack <folder>`,
   `teaide app sign <name>-<version>.teaapp` and `teaide app publish <file> --store <folder>`. app.json's `author`
   must be the handle the key is bound to.

## Do not

- Do not call anything that is not a module the core gives; there is no file access and no process outside
  them, and HTTP only through `Fetch` to the hosts app.json lists.
- Do not choose fonts or colours outside a canvas: the shell draws widgets in Carbon's styles.
- Do not compose a layout of your own: each part of the app is one Carbon component or pattern (a table, a form, an
  empty state, a notification, a page header over a grid), as `skills/carbon-design` ("Carbon's rules for widgets")
  and `docs/design/carbon/widgets.md` say.
- Do not use a module name that is taken (`Widget`, `Bus`, `Live`, `Canvas`, `Scheme`, `Schemes`, `Fetch`, `Feed`,
  `Auto`, `Action`, `Desktop`, `Layer`, or an integration's).
- Do not answer a request with commands: a server's commands are refused for now.
- Do not keep state outside `/data` (a server's or filesystem's own folder, under its quota); it is the only place
  that survives a reload.
- Do not publish a changed app under the same version: the store refuses it, and installed copies only update to a
  newer one.
- Do not reach a host app.json does not list: it is refused before anyone is asked, and an app from an author the
  person does not know has no network until they allow it.
