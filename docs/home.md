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
- A goal starts with the plan, written as a reply. A live line shows the current step; Stop takes Send's place in the composer. At the end comes a changes card with Review and Discard.
- The person can write while the agent works, and the agent hears it at its next step.
- A read-only question names its current work in the chat while it prepares the project's context, waits for the model or uses an integration. **Stop** ends the active question and keeps both the question and the text the agent has already shown. The open project gives references such as “this project” their meaning. For a Codex question in Chats, the App Server streams public messages and accepts a correction through the composer while its native turn is active. If the turn is still starting, TeaIDE holds the correction until Codex can accept it. The correction appears in the same thread after Codex confirms it. TeaIDE keeps the conversation history and opens an ephemeral native thread for each model call.
- Task history folds under **Show steps**, with one line per step. The model, turns, tokens and branch sit behind ⓘ.
- Question progress is visible while the answer is pending. In the chat list, active work, requests for the person's input and failures show a status. An answered question leaves its reply in the thread.
- The planner's output is interpreted by TeaIDE. The thread shows the plan's task titles or the planner's explanation in the conversation, and a clarification uses the current request's language and meaningful choices. If there are no suitable choices, the person answers in the composer. While a plan is being made, the thread says whether the planner is working from the original request or from the person's clarification.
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
   - `packs/home/Home.elm`, a starter beside `tiles`: the dock is Chats, Editor, Review, Terminal and the IDE Store (a place now, `Store` in the vocabulary); the pages hold an agent per running goal (Wide), the tests and the branch, and the widgets the project hosts. It is selectable as the Home preset and in the palette (Switch workspace: Home screen pack). It is the default workspace for a new person in a project (2026-12-06; the launcher opens on Home with its dock and the project field in the place of the agent prompt); a person who picked another workspace keeps it, and the e2e suites that drive the Classic IDE name it in their address.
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

**Model settings (board J).** The Model screen sets the project default for Codex CLI, Claude Code via `claude -p`, the Anthropic API, an OpenAI-compatible endpoint (base URL, model, optional key: Qwen through Ollama, vLLM or OpenRouter, or OpenAI itself) and Replay. The home prompt's model chip and Chats' "No model yet" message open it and keep any unsent text. TeaIDE writes the project default to `.teaide/model.json` and keeps an Anthropic API key in the owner's local TeaIDE configuration. The other Settings sheets cover keys, budgets and trust.

**A model for each chat.** The composer of every chat shows the model that will answer. Its chip opens a picker beside the composer on desktop and a bottom sheet on a phone. New chats follow the project default. The person can pick a configured model for this chat alone or return to **Project default** at any time, including during a run. A model call already in progress finishes with the model it started with. The next model call uses the new choice. The user's draft stays in the composer, and other chats keep their choices.

**Change model from an open app ([board J](design/mockups/ModelSettings.dc.html?start=quick)).** On desktop the 52 px app bar keeps Home and the app switcher at the left, centers the app title, and offers Commands at the right with ⌘K on macOS or Ctrl+K on Windows and Linux. On a phone, a tap on the home indicator opens Home and a hold opens the switcher, where Commands opens the palette. **Change model** offers the active chat and project default when the app is linked to a chat, or opens the project choices directly. Back returns to the previous step, and choosing a model returns to the app.

**Provider actions.** The palette offers the actions advertised by the configured project provider. Codex offers **Review uncommitted changes**, which opens a new chat and runs its native review against the project's working tree.

### Workspace navigation and project identity

- **Editor** on Home opens the editor for the project and checkout served by that TeaIDE window. The editor should make the project and branch or worktree visible when they can be confused with another open workspace.
- A widget made in Chats has **Open** on its card. **Back to chat** restores the thread and its draft after opening the widget. The same leading control is available for other apps opened from that thread. **Home** opens the launcher surface for the current workspace. Back between file screens within Editor is still a draft.
- **Review** is the place to accept or discard proposed agent changes. The preferred entry point is the change card in the chat that produced them. The approved Home board still shows the Review pin.
- Opening an existing workspace, repository or worktree is an IDE operation. Elm can express a navigation action such as showing a tiled workspace via `Action.Arrange (ShowSpace …)`, and the project launcher opens another project folder. A request to go there should reach the appropriate shell operation and name the destination. Ask for the repository or worktree when its identity cannot be resolved. Keep a request to create a new widget distinct from a request to navigate.
- Agent-generated choices use the language of the conversation and refer to the actual workspace and request. Use the user's interface locale through i18n for system labels and messages. Platform differences such as modifier keys belong to shell actions and their labels. Keep operating system, interface locale, and conversation language independent.
- Generated widgets have an Elm module identifier and a display title in the language of the request. The chat card uses the display title, and Open and Pin use the module identifier. Widget build progress describes the current operation. Public HTTPS requires a configured integration that provides it or an app with explicit network rights. The single-module maker can report missing access when neither is available.
- A follow-up sent while a widget is being made appears in the same chat. The maker picks up admitted instructions at its next model or build boundary and applies them before offering the result.
- A follow-up in an existing widget chat updates the widget last kept there by default. Naming a different widget or asking for a new one changes the target. Build and render checks only claim live data after a source answered.
- **Inline file changes.** Each staged agent edit adds a disclosure with the file name and added and removed line counts. Expand it to read the unified diff. Long code lines scroll inside the patch. **Open full diff** opens Review. **Back to chat** restores the draft, scroll position and open disclosures.
- **Message delivery in G.** While a turn is active, Enter queues a follow-up in that chat. Queued messages are visible above the composer in send order. A second Enter in the empty field sends the first queued message to the active turn, which hears it at its next step. The composer keeps its placeholder and has no extra button or hint while the agent works; Send becomes a square **Stop** in the same place. When the chat is idle, Enter starts a turn. Each action the agent took is one line that opens to its output or diff (Chats across projects), and the current operation stays visible while active.

#### Chats across projects (approved 2026-12-11, [board](design/mockups/Chats.dc.html?projects=draft))

- **One window.** TeaIDE is one window, never "TeaIDE within a project". Chats lists every project as a folder: its name, colour and path, its chats under it. Opening a project adds its folder to the list in the same window. There is no Open-project button: the model opens projects from words ("open puppetx").
- **A chat belongs to a git project** as a whole, and runs in one of its checkouts: the main folder or a worktree. A project usually has one folder and may have many worktrees. The row and the thread header name the checkout with its branch (`Main folder · master`, `worktree fix-cte`); a bare branch name never stands alone. **Change** under the composer picks another checkout or makes a new worktree for the chat. TeaIDE removes a worktree it made once the chat's work is merged or discarded; worktrees the person made stay.
- **General.** Questions that need no project live in **General**, a scratch folder outside the projects.
- **New chat** at the top starts in General, and its first message runs at once there. When the work is a project's, the model moves the chat itself in the same turn (`move_chat`): the thread shows `Moved to sqlgg`, "This is about sqlgg, so the chat is now in sqlgg and runs in its main folder." and **Keep it in General**, and the rest of the turn runs in that project. A general question is just answered and stays in General. "Open X" in a fresh chat moves the chat into X once it opens; in a chat with history the chat stays and the window goes to a new chat in X, with **Back to chat**. The model decides, not a keyword list. **+** beside a project starts a chat already in it.
- **The model mark.** Each row shows the mark of the model that answered last (board J's marks); switching the model in the composer changes it.
- **The log reads like a conversation** (herdr, Paseo, Cursor): the person's words, the agent's words, then each action as one plain line (`Read src/sql_parser.mly — 412 lines`, `Ran dune build — done in 6 s`, `Edited … — +3 −1`) that opens to its output or diff. Two or more action lines in a row fold into one summary line with a small triangle, closed by default (`Read 2 files, ran 1 command`, `Searched the web 1 time, read 1 page`), which opens to the lines; a single action stays a plain line, and the agent's words end a fold. A spinner line while it works, outside any fold, with Stop in Send's place in the composer. No status glyphs and no receipt lines.
- **Composer:** Attach (files and images, also by paste and drop), the microphone, the model chip and Send. Attached images show as thumbnails in the composer, then in the sent message; any image in the thread, the agent's screenshots included, opens full size.
- **Trust in the thread.** Before the first command that runs project code, the thread asks once: "Let TeaIDE run code from sqlgg?", naming the commands and the folder, and saying that reading and editing files does not need it. **Allow running code in sqlgg** or **Not now**.
- **Phone:** the list or the thread takes the whole screen; **‹ All chats** goes back.
- **Status (2026-12-11).** Step 1 is built: the thread reads like a conversation (`agent.acted` and `question.acted` carry Read, Searched and Ran from teagent tool calls and Codex command items; teagent edits show as `Edited … — +n −m` lines that open to the diff); each row shows its model's mark and names its checkout; the composer has Attach (picker, paste, drop), the microphone (the consent board), the model chip and Send, Enter sends and Shift+Enter breaks the line; images go with Ask turns to Codex (local image), `claude -p` (stream-json image blocks), the Anthropic API and replay, and are kept in `.teaide/chat/attachments` of the main checkout; trust is asked in the thread and Allow resumes the message; a read-only **Runs in …** line sits under the composer. Not yet: **Change**, General, filing a new chat, the cross-project list (steps 2 and 3); images on goal turns reach the planner as a line naming the file, not as pixels; the trust card names what the folder would run (its model, toolchain, integrations) rather than the agent's next command, because teagent's shell calls are not gated by trust yet.
- **Personal widgets.** A personal widget lives in the person's TeaIDE and can be created and used without a project. The draft network consent names the widget and the HTTPS host. Approval applies to that widget's request and resumes it in the same conversation.
- **Editor instances (draft).** Editor is a configurable surface. A layout can place several instances side by side or across screens, including editors pointed at different workspaces. Each instance retains its selected workspace, open files and cursor. Show project and checkout in the bar when there can be ambiguity, and include the machine when it distinguishes two checkouts. Opening another project focuses or creates the appropriate surface. Repointing an existing Editor is an explicit action.
- **Personal editors (draft).** A person can ask for a custom editor app using TeaIDE's editor and diff components. The built-in Editor and custom editors use the same workspace and file capabilities. An editor can work with a draft without a workspace and asks for access when opening or saving a file.
- **Navigation and placement (agreed).** Opening `sqlgg` focuses its existing workspace or opens its folder. Back returns to the source chat and draft. **Continue in sqlgg** explicitly changes the target for the next request in a chat that already has a checkout. A running agent keeps its checkout.
- **Starting work from Home (draft).** A chat that starts without a checkout can take the opened workspace as its first context. An explicit request to open `sqlgg` leads to a ready composer with a visible `sqlgg · main` context. Later questions and changes from that composer use that checkout. If the starting chat is already attached to a different workspace, opening `sqlgg` pushes that workspace's screen and offers **Continue in this workspace** to carry the conversation over. A context change takes effect on the next turn and leaves earlier turns attached to the context in which they ran.
- **Phone navigation (draft).** Home leads to Workspaces, a workspace leads to its Chats, Editor and Terminal, and an item opens as a full-screen destination. The leading Back button and system back return one screen at a time, restoring its selection and text. The workspace switcher changes which workspace is in the foreground without stopping its agents or terminals. The header identifies the workspace and branch. Desktop can show several of the same destinations side by side.
- **Discovering a project.** The model finds it, never a path field and never a fixed search order: words that open a project start an ordinary agent turn, and the model looks with the Node tools (`findProject` by name or glob, folder or origin remote, among the projects TeaIDE knows or under a folder it picks; `folders`; `command` for Spotlight's `mdfind` or `gh repo list` / `gh search repos`), then opens the project with `openProject` or clones it with `cloneProject` into the projects folder (`TEAIDE_PROJECTS`, `~/Work` by default). The thread shows what it did as one line per action (`Searched ~ for sqlgg — found ~/Work/sqlgg`, `Ran gh search repos sqlgg …`, `Cloned github.com/ygrek/sqlgg — ~/Work/sqlgg`, `Opened sqlgg — ~/Work/sqlgg`) and its own words. Several matches: it asks which (Person.ask, one answer per folder). None: it asks where in words (`askPerson`), the person answers in the composer, a vague answer ("somewhere in Home") included, and the same goal looks again. TeaIDE asks before it clones, and before a `command` that may change anything. Words that open a project are navigation, never filing. **Open in a separate worktree** identifies the repository first, then offers the existing worktrees or creation from the chosen base branch.
- **Worktree ownership (draft).** Git associates each worktree with its repository. TeaIDE records the checkout's identity, how it was created and which task, if any, it was created for. Chats, editor instances, terminals and layouts can refer to the same checkout. Closing any of them leaves its files and branch on disk. A user-managed checkout stays user-managed when TeaIDE opens it. A task-managed checkout can be offered for separate cleanup after the task, with its open references and outstanding changes visible before removal. **Open a worktree** is navigation. **Run this task in a new worktree** creates a checkout and places that task there.
- **One action from chat, Elm, or the palette.** Use the existing node tool schemas for project discovery and opening. Expose a typed result that lets the shell focus the relevant workspace on the requesting device and record the destination for Back. The chat can send that action directly once it has a resolved destination. An agent can use the same capability to resolve a request in conversation. Show actual progress and the result, with a direct action when a choice is needed.
- **Built: the core and the protocol (step 2, 2026-12-11).** A chat row and thread carry `place` (the project's key, name and kind, and the checkout: path, `branch`/`detached`/`unversioned`, main folder or worktree, and whether it is the person's or TeaIDE made it for a chat) and `filing` (unfiled, kept, arrived from a project by the model or the person, left). `agents.projects` lists this project, General and every opened project, each with its checkouts. `chat.new` starts a chat unfiled (the model files it by its first message; `chat.filed` says where) or in a project; `chat.place` picks a checkout, makes a worktree for the chat from a base branch, moves the chat, or keeps it in General (only after the model moved it out); `worktree.retire` removes a worktree TeaIDE made once its work is merged or discarded and it has no changes. Places live in `$TEAIDE_HOME/chats/places.jsonl`, TeaIDE's worktrees in `$TEAIDE_HOME/worktrees/`, each project's chat list in `$TEAIDE_HOME/chats/projects/` for the one window; why: `decisions.md`, 2026-12-11. Not yet: agents run in the core's own folder, not yet in the chat's chosen checkout; the screen is step 1, the one-window list step 3.
- **Built: the screen on step 2, runs in the chat's checkout, trust names the commands (step 2b, 2026-12-11).** The list groups chats by project as folders (General first, then this project, then the projects opened here, from `agents.projects`), each with its colour, name, path with `~` and a **+** that sends `chat.new` into it; **New chat** at the top sends `chat.new` unfiled. An unfiled chat says "Not in a project yet" in its header and under the composer; once filed, the agent's sentence ("This is about sqlgg, so the chat is now in sqlgg and runs in its main folder.") stands after the first message, with **Keep it in General** when the model moved it out of General; a clone shows `Cloned github.com/… — ~/Work/<name>`. A filing the model could not answer keeps the chat where it was opened and says so. **Change** opens the checkout menu (main folder and worktrees with branch and path, "Made by TeaIDE for this chat", **New worktree for this chat…** from the main folder's branch) and sends `chat.place`; a refusal shows its report under the composer. The model chip shows the chosen model's mark. Ask turns run with the model's working folder, mounts and repository map at the chat's checkout (Codex App Server, `claude -p` and command models); a goal's agents branch their worktree from that checkout's head and keep it while they run. The agent's shell commands go through trust: reads run, the first command that changes anything in an untrusted project pauses the turn with `run.asked` and the card names the commands and the checkout ("…wants to run `dune exec test/run.exe` and `dune test` in `~/Work/sqlgg`…"); **Allow** trusts the project and resumes the turn, **Not now** lets the agent explain and edit but run nothing until the next turn. A held first message keeps its attachments through filing, copied into the destination's attachments. Not yet: a chat filed into General or another project is answered by that project's core, so in this window it leaves the list until step 3 lists every project's chats; the trust card says "To go on" rather than the agent's purpose; images on goal turns still reach the planner as a line naming the file.
- **Built: one window (step 3, 2026-12-11).** The list shows General and every project opened on this machine or holding chats, each with its chats, from the window core's own rows, every other project's chat list and the places journal (`agents.window`): each chat once, in the project it was last filed into, and live (every core rewrites its list when its chats change; the window reads them every few seconds). Any chat opens and works in the same page: its thread, sending, Stop, Change, the trust card, attachments and the model chip go to the core of the chat's project through the window's core (`chat.relay`, `relay:` sources), which starts that core through the daemon when it is not running; the page keeps one address and one token, on a phone too. A chat filed into General or another project is answered there and stays in view (the page follows the thread to the project it went to). Opening a project by words stays in the window: the source chat says `Opened puppetx — ~/Home/puppetx`, "puppetx is open in this window. It has no chats yet.", with **New chat in puppetx** and **Stay in …**; the new chat keeps **Back to chat**, which returns to the source chat and its draft. Why: `decisions.md`, 2026-12-11, step 3. Not yet: the Home screen's agents, banner and pill show this window's project only; the Model screen opened from a chat of another project still sets the window project's default.
- **Built: opening a project by its name (2026-12-11).** "открой sqlgg проект" in any chat starts the model's search (Discovering a project above) instead of TeaIDE's own folder matching; the "Workspace not found … Enter its folder" card and its path field are gone, and a new chat whose first words open a project is not filed (no filing line). A real filing failure says only "This chat stays in General." In a scratch run (`TEAIDE_PROJECT_SEARCH_ROOTS`) every lookup, open and clone stays inside those folders (`~` is the first), and `command` answers only from `TEAIDE_COMMAND_STUB`, a file:// JSON of command lines and their output. Why: `decisions.md`, 2026-12-11, opening a project by its name. Suite: `test/e2e/find-project.mjs`.
- **Built: the model moves a chat, no filing turn (2026-12-11).** There is no separate filing turn and no "Finding where this chat belongs": a new chat's first message starts the ordinary agent turn where the chat is, and **New chat** at the top is General's, never the window project's. The model moves the chat with the node tool `move_chat {project}` (by name or folder) through the same move as **Change**; the move carries the chat's lines (words, actions, the project it opened, answers) and the message, and the destination's core goes on with it. A fresh chat whose words opened a project moves into it; one with history opens a new chat there. A core that does not take a moved message within a minute, or cannot start, says so in the thread; a missing model shows the Model setup message at once, and a project with no model of its own takes the window's when TeaIDE starts its core. Why: `decisions.md`, 2026-12-11, the model moves a chat. Suite: `test/e2e/chat-moves.mjs`. Not yet: Stop for a message waiting on another core (the minute's timeout ends it in words).
- **Built: a chat message is one model turn (2026-12-11).** Every message in a chat goes to one model turn with the tools, unless the chat's work is still running (then it steers that work). The model answers, reads, moves the chat, or starts new work with the node tool `start_work`; TeaIDE does not read the words to choose. Stop stops the turn and the work it started. "Write three paragraphs about boiling eggs" in General is answered with no action lines and no planner narration. Why: `decisions.md`, 2026-12-11, a chat message is one model turn. Suite: `test/e2e/chat-moves.mjs`.
- **Built: polish after the maintainer's preview (2026-12-11).** A chat from **New chat** stays in General until the model files it, opening words and filing failures included; General's core runs it with the model the chat had, and its folder is a git repository TeaIDE keeps. A chat keeps its model when it moves; the person's own choice for a chat needs no trust, and saving the model settings keeps a trusted project trusted. Opening words are read in any order, and the replay matches words in any case and order. After opening, the model's words are the only confirmation; the card keeps **New chat in …** and **Stay in …**. An answered question stays in the thread. The composer shows the microphone (rebuild the kit after pulling: `cd shell && npm run kit`), the model chip shows the model's mark and name only, General's composer has **Change**, and a short thread starts at the top. While the agent works, Send becomes a square **Stop** (board pj, 978d324a) and the live line is only a spinner and words; it never repeats the model's words already in the thread, nor a step the model has spoken after (it says "Working"). The model chip names a known model by its display name, aliases and dated ids included (`sonnet` reads "Claude Sonnet 5.5"). Why: `decisions.md`, 2026-12-11, chats polish.
- **Built: tools on request, the web first (2026-12-11, board pj, `?chat=eggs`).** Any turn's model can ask, mid-work, for a capability it lacks with `Capabilities.request` (the catalogue: `web`). The thread asks "Let the agent search the web?", naming the query and what the search service and the pages see; **Allow once** lets the same turn use `Web.search` and `Web.fetch`, **Always allow in General** (or in the chat's project) remembers it for that place, **Not now** makes the model answer from what it knows and say it did not check. Each search and page read is one line (`Searched the web for "…" — 5 results`, `Read example.com/eggs — 1,240 words`). Searches go to Claude Code's WebSearch on the person's login, or a SearXNG endpoint in `TEAIDE_WEB_SEARCH`; scratch runs answer from `TEAIDE_WEB_STUB`. Why and how: `decisions.md`, 2026-12-11, tools on request. Not yet: the remembered places in Settings › Projects (no board yet). Suite: `test/e2e/web-on-request.mjs`.
- **Built: every model is first-class (2026-12-11).** Claude Code, the Anthropic API, Codex, an OpenAI-compatible endpoint (Qwen) and Replay get the same TeaIDE tools in a chat's turn and decide the same way: answer, `start_work`, `move_chat`, `Capabilities.request` and the rest. The tools are defined once, from the hub's integrations (`Integration.Surface`): a teagent-hosted model calls them in its program (`Node.startWork`), Codex calls them over MCP (`node__start_work`) through `teaide-mcp chat`, which carries Codex's stdio to the core's turn, and every call goes through the same handler, so trust, the web capability and scratch confinement hold alike. No transport reads the person's words to choose. Codex runs with its own web search off and without the person's MCP servers. Why and how: `decisions.md`, 2026-12-11, every model first-class. Suite: `test/e2e/any-model.mjs` (the same four chats on replay, a fake Codex app server speaking MCP, a fake OpenAI-compatible endpoint).
- [Paseo](https://github.com/getpaseo/paseo/blob/main/public-docs/workspaces.md) groups sessions by workspace and chooses checkout isolation independently. [Herdr](https://github.com/herdrdev/herdr/blob/master/distribution/agent-guide.md) groups tabs and running panes under a workspace and keeps them running behind the client. [Cursor](https://cursor.com/changelog/04-24-26) exposes worktrees for isolated tasks and supports workspaces with explicit folder sets.

## 9. Open questions

- **How to reach everything that is not in the dock.** Candidates, which can combine: words or ⌘K ("open the terminal"), an "Everything" icon at the end of the dock, the IDE suggesting what you often open at this time or in this project.
- **The switcher key:** ⌃Tab or ⌥Tab.
- **The exact Store contract,** and how an app declares its area.
- **How many pages, and how many widgets per page on each width.**
