---
name: teaide-app
description: "Write an app for TeaIDE: a folder with app.json and Elm (Dartea) modules that teagent interprets, a view, a shader canvas, a game on keys and swipes, or a server or filesystem for a scheme. Use when asked to make, change or fix a TeaIDE app or widget, its app.json, its rights or its replay test."
---

# A TeaIDE app

Read `docs/llms.txt` whole first (a running TeaIDE serves the same page at `/llms.txt`). It is generated from the
sources the core loads, so its modules, rules and examples are the ones that build:

- the widget API: `Widget`, `Live`, `Canvas`, `Bus`, `Scheme`, with keys, swipes and labelled fields;
- `app.json`: name, title, version, author, kinds, rights (`modules`, `calls`, `files`, `commands`, `network`),
  entries;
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
3. Keep the replay test true: a few steps that show the app's first view, one interaction and what it changes.
4. Save. TeaIDE reloads the app live; if the save does not load, the last good version keeps running and the card says
   why. The person sees the rights once, on one consent card.

## Do not

- Do not call anything that is not a module the core gives; there is no HTTP, no file access and no process outside
  them.
- Do not choose fonts or colours outside a canvas: the shell draws widgets in Carbon's styles.
- Do not use a module name that is taken (`Widget`, `Bus`, `Live`, `Canvas`, `Scheme`, `Feed`, `Auto`, `Action`,
  `Desktop`, `Layer`, or an integration's).
- Do not count on a scheme being routed to a server app or a filesystem being mounted yet: see "Not built yet" in
  `docs/llms.txt`.
