# The home screen and apps

**Priority 1 (decided 2026-12-06).** This is the first thing we work on. Every other direction in [`roadmap.md`](roadmap.md) stays; this page goes ahead of them.

**When.** The reorganisation was decided on 2026-12-06. `d08b43c` is the last commit before it; `47db6f9` is the first commit of it. The git tag `home-apps-decision` marks this point.

TeaIDE OS is a mix of the iPhone and the Mac. It has a permanent home screen. A Mac-style dock sits at the bottom, and pages of live widgets sit above it. Every icon launches an app full screen. The editor, the diff and the Store are our own built-in apps, in our style. Apps from the Store may look like anything, but the system layer is always ours and always on top. The programmer is an operator, not a typist.

Mock-ups: the canvas "TeaIDE OS: minimal shell concepts". Boards A–E are the directions we explored; board F is the home screen.

## 1. The home screen

**It is permanent.** The home screen is the factory part of TeaIDE OS. It is an Elm program that teagent interprets like any widget, and clicks on it take the same path as clicks in QueryLab. Only we replace it, if we ever choose to. This is the starter pack of [`os.md`](os.md) §2.7, now with a concrete look.

**The dock.**
- Static icons at the bottom, as on the Mac: Chats, the editor, Review, Terminal, Store.
- The person drags in what they use every day and drags out what they don't.
- It sits at the bottom or on the left.

**Pages, right to left, as on the iPhone.**
- **Page 1 is empty by default:** the prompt "Tell an agent what to do…" and nothing else. When an agent needs you, its decision card rises in the middle; when you answer, the page is empty again.
- **The next pages hold widgets** on a calm grid. One person keeps the screen empty, another loves a pile of widgets; both are fine.
- **Each page holds a finite number of widgets.** On the desktop that is a 4 × 3 grid: a small widget takes one cell, an agent two, a decision card four. When a page is full, new widgets go to the next page.
- Dots above the dock show the pages; a swipe or a click on a dot moves between them.

**Widgets.**
- Home widgets are the same TeaIDE widgets the maker writes. "Make a widget for sqlgg" puts QueryLab on the home screen.
- **An agent is a live activity,** like a pizza order on the iPhone's lock screen: name, the current step, a progress bar, tokens. A click opens the agent's steps.
- **An agent that needs you turns into its decision card in place.** You answer, and it is a live activity again.
- **Edit home** shows ✕ on each widget and an "Add a widget" row. Nothing shakes.

## 2. Apps

**An app and its home widget are one program** (decided 2026-12-06). What we call a widget today becomes an app: its full view opens full screen, and its small view is the widget on the home screen, as on the iPhone. Today's widgets move over as they are, because the maker already checks them at tile and full-screen sizes.

**Every app has an icon in the list of all apps,** like the iPhone's App Library. From there the person drags it into the dock, or pins its widget to the home screen. This answers part of the open question in §9.

**A mixed app is the model case.** "Make an app from Slack, Jira and the microphone": the maker writes it, a consent card lists exactly what it will use (Slack, Jira, the microphone), and its icon lands in the list of all apps. The app gets only what the card names. The microphone is designed in `roadmap.md` (devices called from any surface) but not built.

**Every icon launches an app full screen.** The editor, the terminal, review, chats, Slack and QueryLab are all apps. No one opens Slack itself any more: Slack is an app and a widget inside TeaIDE OS.

**Switching.**
- Go home, or use the app switcher.
- The switcher cannot be ⌘Tab: macOS keeps that key for itself, and Tauri cannot take it. Use ⌃Tab or ⌥Tab.
- On the phone, swipe up from the bottom.

**No overlapping windows**. When two things are needed at once, such as code and its diff, the screen splits in two. Nothing ever overlaps.

## 3. Built-in apps and the kit

The built-in apps are ours, like Phone and Clock on the iPhone:
- the editor;
- the git diff and review;
- the terminal;
- chats;
- the Store;
- settings.

They are built in our style (Carbon g100, IBM Plex) and set the standard.

**The editor is the classic IDE with less** (decided 2026-12-06). It opens with one file and nothing else around it. The file tree, problems, the terminal panel and the status line appear when asked for, by words or a key, and go away again. Today's header, side nav and status bar do not come along.

**Rule 0: the agent always talks** (decided 2026-12-06). All agent work happens as replies to the person in a chat thread, the way Cursor and Claude Code do it. Mock-up: board G, "An app open: Chats", and its phone board.
- The agent starts by saying what it is doing. It asks by a message with options, and it always ends with an answer: what was done, what changed, what comes next.
- A question stays a question. The agent answers it and offers "Do it"; nothing changes without that. When it is unclear whether something is a question or an order, it is a question.
- A goal starts with the plan, written as a reply. A live line with Stop shows the current step. At the end comes a changes card with Review and Discard.
- The person can write while the agent works, and the agent hears it at its next step.
- Steps fold under the reply ("▸ Read 3 files · 9 s · Show steps"), one line per step, with colour only on the glyph. The model, turns, tokens and branch sit behind ⓘ.
- The planner is not a separate agent on screen. Its plan is a reply in the thread, never raw JSON.
- The old goal and agent pages are not reachable from Home. "N agents working" opens the thread.

**Our components are our UIKit.** An iPhone developer uses Apple's buttons. In the same way, a TeaIDE app author uses our buttons, tables, editor and diff from the `Widget` library. An app built from it looks native at once. Our editor and diff can be embedded in any app.

## 4. Store apps: any style, one contract

Apps from the Store may look like anything: their own style, a canvas, GLSL, games. We do not impose a look.

**The system layer is always ours and always on top.** Whatever app is open:
- home and the app switcher work the same way;
- agents' decision cards and consent cards rise above the app;
- notifications, Stop and the agents indicator stay visible;
- the app cannot hide, redraw or forge any of them. It draws only inside its own area.

**At install, the Store checks the contract, not the style:**
- the app returns to home and the switcher;
- it leaves the system layer alone;
- it works at every width, 390 to 1440;
- it meets basic accessibility.

The strict design check of [`design.md`](design.md) applies to our built-in apps, to the home screen, and to widgets the maker writes in our style.

**One Store for apps and MCP servers** (decided 2026-12-06). An app has up to two parts:
- a screen and its home widget, which is our Elm program;
- an MCP server at a pinned version, run under the hood.

Once installed, the server is an integration like the terminal or LSP. The app's screen, agents and other apps can all use it, within their consents. An app may be:
- only a screen, like QueryLab;
- a screen and a server, like Playwright;
- **only a server**, like Postgres, GitHub or Sentry.

For a server-only app, TeaIDE generates the screen from its tool list: what it can do, its recent calls, and "Try it". Its card says what the app gives: a screen and a widget, tools for agents, and its rights. So any MCP server installs in one click with strict rights, not through a hand-written JSON config.

## 5. Arrangement: customisable and design-safe

Everything the person changes is **data**: dock icons, widgets on each page, their order, the dock's side. It goes into a journal with Undo ([`os.md`](os.md) §3).

The IDE may propose a change itself. For example, it can pin a widget you open every morning, or suggest a split while you review. **Every arrangement passes the design check before it is shown**, whether it comes from the person, an agent or the Store. The check covers geometry at 390, 1024 and 1440, the closed Carbon set, and the page limits. An arrangement that fails is not shown; the person sees why.

## 6. The phone

The same model on a phone, at full parity:
- the dock becomes a tray of four icons;
- pages hold a 2-column grid;
- the agents' live activity sits in a pill at the top;
- apps open full screen;
- the switcher is a swipe up.

## 7. How it maps to today

| Today | In this model |
| --- | --- |
| `shell/src/Main.elm` hard-codes the header, the side nav, the Code workbench | The home screen as a shipped Elm pack, interpreted in the core |
| Places: Code, Review, Agents, Store | Built-in apps launched from the dock |
| Slack Mode widgets | The Slack app plus a Slack widget |
| Widgets the maker writes | Home widgets and Store apps |
| The editor, terminal, diff as native surfaces | The same surfaces, owned by built-in apps; typing stays in the shell, at frame rate |
| Decision and consent cards | The system layer, above every app |

## 8. Steps

**Most of it is already built.** The Live tiles pack (`packs/tiles/Tiles.elm`) is a start screen of live tiles, interpreted in the core like a widget. Pressing a tile opens its thing full screen under a thin bar back to Start (⌘Esc, `shell/src/Start.elm`), and ⌥Tab switches between recent apps. Tiles draw a widget's own faces at each size (`Widget.liveTile`). The arrangement is kept per person and device. Packs are starters the core loads (`core/bin/main.ml`: classic-ide, tiled, tiles). The home screen grows out of that pack.

1. **Design round 2** on the canvas: board F (home) and board G (an app open: Chats) are approved. Still to draw: the switcher, a Store app with our card on top, and the phone.
2. **H1, the home screen as a pack (built, 2026-12-06).**
   - `Desktop.Home` (`core/widgets/lib/Desktop.elm`): a dock of pins and pages of pinned widgets. A `Page` is opaque and only `Desktop.page` builds one, refusing more than its 12 cells (a 4 × 3 grid: Small 1, Medium and Wide 2, Large 4); `Desktop.paged` flows widgets over as many pages as they need. A phone shows a page on as many screens of two columns and three rows as it needs (`Springboard.screens`, chosen by the home sheet's phone width), its rows shrinking to fit the screen's height, so a page never runs past the dots and the tray. The core reads and writes it (`core/layout/frame.ml`, `Frame.Page`; an overfull page on the wire is misshaped) and Save layout as code writes it back.
   - `packs/home/Home.elm`, a starter beside `tiles`: the dock is Chats, Editor, Review, Terminal and the IDE Store (a place now, `Store` in the vocabulary); the pages hold an agent per running goal (Wide), the tests and the branch, and the widgets the project hosts. It is selectable as the Home preset and in the palette (Switch workspace: Home screen pack). It is the default workspace for a new person in a project (2026-12-06; the launcher, before any project, keeps the Classic IDE's Open a project screen); a person who picked another workspace keeps it, and the e2e suites that drive the Classic IDE name it in their address.
   - The person's changes (Edit home: a widget taken off or put on) are kept per person and device (`layout_home` in the protocol, `Arrange.Homed`).
   - The compositor draws it (`shell/src/HomeScreen.elm`, `shell/www/home.css`, `home.js`) 1:1 to F, G and the phone at 360 to 1920 px: the first page is the prompt and the rising decision card; agents are live activities and an agent that needs you is its card in place; the dock, the dots, ← → and swipe; apps open full screen under G's bar (Home, the switcher with the key it uses, the agents at work), ⌘Esc goes home and ⌥Tab switches. Chats is the first app (`shell/src/Chats.elm`) on the real threads. Both compose only the OS layer's components, `Ui.Os` and `Ui.Chat`, whose one sheet `home.css` Law 0 admits as their closed set. `test/e2e/workspace-home.mjs` walks it and sweeps the widths.
   - **G, Chats on one notion of a chat (built, 2026-12-06).** `core/chats` folds the log and the Ask ledger into chats. Every goal and every Ask thread is one chat. A goal started from a thread (its context names the conversation) belongs to that thread, so each goal and each decision shows in exactly one chat. A chat stands one way (`chat_state` in the protocol): it needs you while one of its agents waits on a decision (the decision, its question and answers ride along), otherwise it is working (the step being taken), done, failed or idle. Its thread (`chat_thread`) holds the person's words, the steps done, the answers, the failures and the widgets made. The roster serves `agents.chats` and `agents.chat`. The shell parses both at the boundary and draws G's row word, the inline decision card (answering there answers the agent), the ◐ step line, the ✓ steps line and the widget card with Pin to home (the home edits). The composer sends `chat.say`: a question (`Sessions.Words.read`) is a read-only Ask, anything else is routed as the command line routes it (`input_submit`: Store, a new app, a widget blueprint, evidence, a goal), and the chat it opened comes back as `chat.opened`. Words in a picked thread reply there, start a goal owned by it, or follow up the goal. Every send is answered: the chat opens, or the refusal shows in place with the way out (no model: the `.teaide/model.json` to write; an untrusted folder: Trust and run). It never spins. Property tests: `test/pbt/chats`.
3. **H2, apps are widgets.**
   - The list of all apps.
   - Pin an app to the dock, or its widget to a page.
   - The widget's small face (`Widget.liveTile`) is the home widget.
   - Today's places (Code, Review, Agents, Store, Chats) open as built-in apps.
4. **H3, the system layer (built, 2026-12-06).** Decision cards, consent cards, notifications and Stop draw above any app, from the compositor, and an app cannot cover them.
   - One layer over the home screen and every app (`Ui.Os.system`, drawn after the surface layer, so no app surface paints over it). It holds one queue (`shell/src/System.elm`): what waits on the person, oldest first, each item once by its key, the ones put aside left out. Its property tests: `test/e2e/system.mjs`.
   - On a desktop the front item drops in as G's banner at the top right (380 px, 12 px under the app bar; under the prompt on the home screen below 1360 px), one at a time with "+N more" (the review queue), answerable in place (Allow, Deny, Review; an agent's options and Open chat) and put aside with ✕. Nothing that needs an answer goes away by itself. On a phone everything folds into the agents pill: it shows the count and turns magenta, and a tap opens it to the front card and the agents, each working one with Stop.
   - An agent's question keeps its H1 places on the home screen (the first page's card, its widget's cell) and is left out of the banner there; inside an app it is in the banner or the pill too.
   - The app bar's "N agents working" opens the agents with Stop in the banner's place.
   - In the Home workspace nothing goes to the toast host (`#notices`); in every workspace the host takes the pointer only on its toasts, never across its empty box.
   - A widget opened as an app is placed where its slot lands: the surface layer places surfaces again when an animation or transition ends (an app zooming open used to leave its surface at the zoom's first, shrunken frame, at the bottom of the screen), and an app with a surface fades in rather than zooming. No rule of `home.css` reaches into the surface layer.
5. **H4, the editor app.** The classic IDE with less: one file; panels on demand.
6. **H5, the phone.** The same pack at 390: a tray, a 2-column grid, a swipe up for the switcher.
7. **H6, the Store contract check** at install.

**Model settings (board J).** The Model screen sets the project default for Codex CLI, Claude Code via `claude -p`, the Anthropic API and Replay. The home prompt's model chip and Chats' "No model yet" message open it and keep any unsent text. TeaIDE writes the project default to `.teaide/model.json` and keeps an Anthropic API key in the owner's local TeaIDE configuration. The other Settings sheets cover keys, budgets and trust.

**A model for each chat.** The composer of every chat shows the model that will answer. Its chip opens a picker beside the composer on desktop and a bottom sheet on a phone. New chats follow the project default. The person can pick a configured model for this chat alone or return to **Project default** at any time, including during a run. A model call already in progress finishes with the model it started with. The next model call uses the new choice. The user's draft stays in the composer, and other chats keep their choices.

## 9. Open questions

- **How to reach everything that is not in the dock.** Candidates, which can combine: words or ⌘K ("open the terminal"), an "Everything" icon at the end of the dock, the IDE suggesting what you often open at this time or in this project.
- **The switcher key:** ⌃Tab or ⌥Tab.
- **The exact Store contract,** and how an app declares its area.
- **Model access outside Home and Chats.** Where to put a shortcut to the model settings or chat model picker while another app is open.
- **How many pages, and how many widgets per page on each width.**
