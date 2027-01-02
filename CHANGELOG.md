# Changelog

## 0.1.28 · 2027-01-02

- **Opening your changes no longer freezes the window** when the project has long new or rewritten files.
- **"Open project" no longer waits for good** after you stop a chat that was asking to look in a folder. The next chat asks you again.
- **The agent is told to leave other copies of a project,** such as worktrees, out of its searches, so they take less time.

## 0.1.27 · 2026-12-30

- **A project that stops answering no longer keeps you waiting for good.** In about a minute TeaIDE says that it runs but does not answer. Long work that is still going is not cut.
- **Starting and stopping TeaIDE no longer hang** when its background process does not answer. You get an error in under a minute.
- **"Sending your answer" no longer stays for good.** If a permission answer is not accepted, the question comes back.
- **TeaIDE keeps taking connections** after the computer runs out of open files for a moment. Before, it stopped until a restart.
- **Connecting to a server says what really went wrong.** A site that is down for a minute is no longer reported as "this version is not published".
- **A command stopped for running too long always says so.**

## 0.1.26 · 2026-12-29

- **TeaIDE on Linux no longer stops** when a command with network access ends in a contained shell.

## 0.1.25 · 2026-12-29

- **A remote connection that drops while it is being opened now reconnects** instead of hanging.
- **TeaIDE on Linux no longer keeps a processor busy** while a terminal is open.
- **An integration that stops right as it starts says so at once.** Before, it could show "starting" for half a minute.
- **"connect to server" finds the machine you named "server".** Other everyday words work as names too.

## 0.1.24 · 2026-12-28

- **Have another model do a piece of the work.** Say "have Opus 5.6 check this" and the agent starts a helper on that model, from any provider set up in the project. Several can work at once, and your chat stays on its own model.
- **Each helper is a row in the chat:** its model, what it does now and its time. Open it to see its steps or stop it. Its answer stays in the chat.
- **The chat itself changes model only when you ask for that.**
- **A question from one project is no longer hidden** by an answer you gave in another. It showed "Sending your answer" for good.
- **An app from the Store can only write inside its own folder.** Before, a harmful package could write outside it during install. Please update.
- **Fewer needless questions** for commands that only read, and stricter reading of commands that could show secrets.
- **The terminal keeps a program's last output,** and never joins another terminal after a restart.
- **When a server does not connect, TeaIDE says why** in plain words.

## 0.1.23 · 2026-12-28

- **Ask for another model in your own words.** Say "do this with Opus 5.6" and the chat moves to it. The same request goes on there with everything said so far, and you go back the same way.
- **A chat shows all its agent does now.** Every running command is there with its last lines and its own Skip. Finished steps fold into one line when the answer is ready.
- **The terminal no longer hangs** on a large paste, or on a command that leaves something running in the background.
- **Stop ends an answer** even while your message is still on its way.
- **Search shows every match** that a replacement would change.
- **Test results and compiler messages are read right** when they come in colour or are cut short.
- **Files named in any alphabet** are shown and merged by their real names.
- **In a room, two people's agents never mix up** their branches or answers.

## 0.1.22 · 2026-12-28

- **Review a pull request in a chat.** Give it the link: the agent opens the pull request in its own folder and suggests comments under the lines. You edit them, add yours, and send one review to GitHub.
- **Reading GitHub is allowed once for a project.** A change is always asked.
- **Stop and Skip never end another command** when the one you meant has not started yet.

## 0.1.21 · 2026-12-27

- **See what your agent runs right now.** A chat shows the command's last lines, how long it has run, and whether it is working or doing nothing.
- **Skip this command** ends only that command. The agent goes on without it.
- **The seconds in a chat are true,** even after its window was covered.
- **Two messages sent close together no longer start two answers.** The second joins the first or waits for it.
- **A chat shows every permission it waits for,** and a card goes away when the agent that asked was stopped.
- **After a lost SSH connection, a new one never gets an old one's answers.**
- **A slow git in one worktree no longer holds up an agent's list of worktrees.**

## 0.1.20 · 2026-12-27

- **A light theme.** Choose Dark, Light or Like this computer in Edit home.
- **Big repositories: far fewer git runs, and finished ones never pile up.** They could freeze a chat and its Stop button.
- **A chat names the command it is running.**
- **An install on a server goes on from where the line broke,** not from the start.

## 0.1.19 · 2026-12-27

- **A chat cut off when TeaIDE closed says it was stopped,** and you can go on in it. Before, it showed Working for good and took no messages.
- **Big repositories no longer freeze chats.** Buttons such as Run it and Stop answer at once.

## 0.1.18 · 2026-12-27

- **Chats work with Claude Code's and Codex's own tools.** They edit and run commands as they do in your terminal, inside their own sandbox. Anything outside the project asks you first.
- **Your own MCP servers work in chats.** A call that changes something asks first.
- **Share with your company only.** Prove your domain once, and a link opens only for people who sign in with a work account there.
- **One search for everything,** by a button or ⌘K.
- **Approving is a button,** never a word to type. A suggested change has its own: Make this change.
- **A chat opens at its end** and follows the answer.
- **No more autocorrect** in the message field, on a computer or a phone.
- **Long lines in a diff keep their colour** to the end.
- **Home no longer freezes** while one widget waits for an answer, and Share shows at once on a first start.
- **Projects nobody uses rest** after ten minutes and wake when you open them.
- **Clearer errors** when an install on a server fails, or when Claude Code is too old for the chosen model.
- **The chat you press is the chat that opens,** even if the list changes at that moment.
- **A project that can't open says so in its own chat,** never in another one.

## 0.1.17 · 2026-12-26

- **Ask a chat for the diff and get the diff.** A button under the answer opens everything not yet committed in the branch the chat works in, file by file. Before, Changes held only what the chat's own agents had edited, so a chat in a branch you already worked on showed nothing.
- **A chat in a worktree works in that worktree.** Its git and its commands run there. Before, they ran in the project's main folder and could answer about another branch.
- **Name a branch to move a chat there.** "Go on in the billing branch" is enough; no need to paste the folder.
- **The list of Claude and Codex models comes from Claude Code and Codex themselves,** so a new model appears without updating TeaIDE.

## 0.1.16 · 2026-12-26

- **A chat opens in the worktree you name.** Write its folder in the chat, and the chat moves there and goes on with your request. Before, TeaIDE kept asking for access the project already had, and the chat stayed where it was or landed in the main folder.
- **A chat already in the project switches to another of its worktrees** the same way, wherever that worktree lies.

## 0.1.15 · 2026-12-26

- **TeaIDE asks before it runs a project's code, right where you are.** Opening the terminal, or a widget that needs to run something, in a new project now shows the question at once. Allow it and the terminal opens by itself. Before, the terminal said "unreachable" and a widget said its integration was off.
- **A terminal that can't start says why,** in plain words.

## 0.1.14 · 2026-12-25

- **A server no longer runs out of memory on a big repository.** TeaIDE read the whole project when it started and went on reading after you closed the window. With three test projects open, the largest of 600,000 files, it took 4.8 GB on Linux and kept growing; now it levels off at 1.3 GB, reads a folder when you open it, and rests while no window is open.
- **A server never stays on an older TeaIDE silently.** If its copy can't be updated, connecting says which version is there and why.
- **See the agent's plan while it works.** Work of several steps starts with a list in the chat: what is done and how long it took, what is running now, what comes next. A step that failed stays unticked.
- **Charts and key numbers in an answer.** Ask how something changed over time and the agent can draw it as a line chart, or show the few numbers that matter with how they moved.
- **Next steps are buttons.** Under an answer the agent can offer to apply the fix it described, run the tests or open the file. Running anything asks for permission as before.
- **Dictation keeps your last words.** The end of a phrase could be lost when you pressed Stop, and "Listening" now shows only once the microphone is really on.
- **Charts in widgets no longer pile up** each time their data changes.

## 0.1.13 · 2026-12-24

- **Works with older Claude Code.** A chat on a server whose Claude Code is months old answers again, back to version 2.1.59. No need to update it there.
- **When Claude Code or Codex can't start, the chat says why.** You see its version and its own words, and can choose another model right there. If it isn't installed on that machine, the chat says so.
- **Far less memory on big projects.** What TeaIDE knows about your code now lives on disk. On a test project of 40,000 files it went from 1.2 GB of memory to 190 MB, and a large data file lying in the project is no longer read into memory. Search is quick on every machine, with nothing to install.

## 0.1.12 · 2026-12-24

- **Think a task through with two models first.** Pick a second model in the chat's model menu. Both draft the task on their own, compare notes, and ask you only what is yours to decide. No code changes until you press Start.
- **One model is enough.** It gives its second opinion in a separate, clean chat.
- **A paused chat says so once,** without an extra "Not answered" line.

## 0.1.11 · 2026-12-23

- **Answers are easier to read.** Tables, code in colour with a Copy button, notes and checklists are drawn as such, and a file with a line number opens in the editor at that line.
- **A suggested change is one press away.** You see the lines that change, with only the differing words marked, and Apply asks the agent to make the edit.
- **See what a fix changes before you take it.** The agent can show what a command prints before and after, point to another place with the same problem, with "Fix this too" beside it, and say what it checked and what it didn't.
- **A widget can sit inside an answer,** live, where the agent talks about it.
- OCaml code has its full colours, in chats and in the editor.

## 0.1.10 · 2026-12-23

- **A server over SSH is a place of its own.** Connect, and TeaIDE shows the server's folders and which Claude Code account is signed in there. A folder opens in a new window, whose files, terminal, chats and Claude are the server's; the window's bar and the model under its chat field name the server.
- **You see a folder opening.** The steps show as soon as you ask, and a window that takes a moment to load says so.
- **Chats without a workspace open again.** With TeaIDE's data in its usual place, `~/.teaide`, starting one from a project's window could fail with "General didn't open".
- **A machine with no room for another process says so.** The chat explains it in plain words where it used to print `Unix.EAGAIN`.

## 0.1.9 · 2026-12-23

- **Try a widget while the agent still works on it.** Its preview in the chat takes your presses at once; before, it looked live but did nothing until the agent was done.

## 0.1.8 · 2026-12-23

- **Commands in a chat start at once, in any size of project.** They run in the project itself, inside your system's sandbox, instead of in a copy made for every command.
- **Stop stops.** It ends the running command and everything the command started, and the chat takes your next message.
- **Discard covers what commands changed,** not only the agent's own edits.
- A chat answers without waiting for the code index or for a slow integration.
- A terminal command that only reads no longer asks for permission.
- Linux: a command cannot create the settings files your project doesn't have yet, such as `.mcp.json`; and when your system bars the sandbox, as Ubuntu 24.04 does by default, the agent says so and which setting it is.

## 0.1.7 · 2026-12-22

- **A widget's sound plays for whoever pressed play,** guests and phones included. If a widget has to ask first, the ask names who pressed, and once you allow it the sound plays for them. If the browser holds it back, the player says "Press play to hear it."
- A guest sees a widget's sounds and videos instead of an error.

## 0.1.6 · 2026-12-22

- **Say it, get its screen.** Type "connect ssh" or a folder's path on Home and its own screen opens at once: your hosts from ~/.ssh/config, or the folder with its git state. Cancel stops a connect for real.
- An agent's question opens in its chat, is asked once, lists every choice that fits, and can be answered in your own words.
- Every agent writes in the language of your latest message.
- An older phone app signs in to a newer Mac; the phone app now ships with every release.
- Calmer screens: clearer Waiting for you, bigger touch targets, tidier Store and Share.

## 0.1.5 · 2026-12-22

- A greeting or a question gets a direct answer in your language, and a follow-up stays in its chat.

## 0.1.4 · 2026-12-22

- **Linux servers over SSH.** Connect to a host over SSH… installs TeaIDE on the server as you, no sudo, and opens its projects on your Mac.
- Linux runs without installing anything first, on any system with glibc 2.35 or later (Ubuntu 22.04, Debian 12 and newer).
- Guests: their answers are credited to them, they can't change your apps' rights or places, don't see your apps' reminders, and can't probe for private files.
- Fixes: the top bar no longer overlaps Share, Sign in sends the right email, long lists redraw faster, and an app whose integration failed says why.

## 0.1.3 · 2026-12-22

- Someone invited to one chat sees the widgets made in that chat, live, and can use them; before, they saw only the text around them.
- Someone invited to one chat opens the shared browser from a pin or the page card, and can point and click on the page; before, the click did nothing.

## 0.1.2 · 2026-12-22

- An agent on your own Claude Code or Codex reads the widget guide through TeaIDE, shows a first running version early, and the chat says what runs while you wait. Claude Code's updates show in the chat as they come.
- A command whose output is cut short, such as a build piped into `head`, ends as it does in a terminal instead of hanging the chat.
- A build that needs the network or writes outside the project asks you once, then runs on the agent's latest edits, whatever the language.
- A command you allowed may run as long as it needs: TeaIDE no longer stops waiting after 30 seconds, and a command has ten minutes unless the agent asks for more.
- Work asked for in a separate worktree is done there in the same turn, and the commands you allow run there too; before, the agent stopped once the worktree was made.
- A computer taken off the account signs itself out and says Sign in; before, Share went on making invite links that nobody could open.
- A project is one section of the chat list, with its worktrees' chats inside.
- A chat stopped by a model's usage limit goes on by itself once you pick another model for it.
- A chat that moved into a project follows that project's model when you change it.
- Chats open at once in a project with a long log: a page is sent each widget's state once, not every repeat.
- A project with a long log no longer stops the app for seconds each time an agent is asked: the log is read once.
- Pressing an app's question for the agent opens its chat at once. Pressing Install again while its card waits adds no second card.
- An agent's question about a call it wants to send says the app, the action and what goes with it, instead of the raw call.
- The GitHub app opens and closes pull requests, and New pull request lets you pick the branch.
- **Invite anyone, from any network.** Signed in to the cloud, your invite is an app.teaide.dev link that opens
  anywhere. The guest needs no account and signs in to nothing. The invite's secret stays in the link's fragment,
  which no server sees, and everything between the guest and your Mac is sealed end to end through TeaIDE's cloud,
  which cannot read it; it sees only that a guest of an invite is linked, when, and how much flows. Revoking the
  invite, or its expiry, cuts the guest off. Signed out, an invite is the Tailscale or Wi-Fi link, as before
  (`docs/cloud.md`, "Guests through the cloud").
- **Model sources in two groups.** Settings › Model offers **With a key**: Anthropic, OpenAI, OpenRouter, Qwen,
  DeepSeek, Gemini or any OpenAI-compatible address; and **Your own agent**: Claude Code, Codex or Any command. A key
  stays on this computer. Any command now answers your own chats in a release build, as Claude Code and Codex do.
  Replay is offered only in development builds. A release build treats a project that still names it as having
  no model yet.
- **Lane Hop, a new game in the Store.** Run three lanes of track at dusk: change lanes past the trains, jump the
  barriers and pick up the coins, with the keyboard or by touch.
- **A Grafana widget from your words.** Ask for one and the widget maker builds it on Grafana's real MCP server
  (`mcp-grafana`); the Grafana app (1.1.1) runs that server with its usage statistics to Grafana Labs turned off.
- **No demo items in a release.** Waiting for you in a release build shows only what is real; the demo stand-ins run
  in development builds only.
- **macOS 13 and later, for real.** 0.1.1's bundled core and `teaide-mcp` were marked as needing the macOS of the
  machine that built them (26), so on macOS 13 to 15 its core would not start. Every program in the app now targets
  macOS 13, and the build stops when one does not.
- **A fresh install always reaches Home.** Installed through the `curl` line, TeaIDE found its parts beside a
  symlink and could stall before Home; it now finds them, falls back to a built-in Home when yours fails, and says in
  words when git is missing instead of failing. Helpers such as `teaide-mcp` now exit with the core.
- **Chats that move keep their order.** Opening a project from a chat keeps your first message first, answers it
  once, and never says "Not answered" for a message that was only waiting. When another TeaIDE already holds the
  project, the chat says so at once.
- **A failed step reads as lines.** A program's failed output opens to real lines, its last twenty first. The
  chat says when it undoes a failed program's edits. A native turn pauses at 200 TeaIDE tool calls. Choose
  Continue to resume.
- **Edits and widgets on your own agent.** Claude Code and Codex edit and check code in the chat on your own
  login. Changes show as a diff. Those same sessions build and exercise widgets. A working widget stays in
  the chat, where you can undo it.
- **See a widget as it takes shape.** Chats show the first running preview, keep the previous one through a failed
  rebuild, and let you keep that version or send a correction. Replies stay between the collapsible groups of
  tool activity, which show build failures in plain words.
- **Sounds, pictures and videos from the network.** A widget can play or show what is at a URL. TeaIDE asks you about
  the site first, and "Always" covers its later reads too, also when the widget starts. It plays on the computer
  TeaIDE runs on, not yet on a phone or for a guest.
- **Any app or widget on Home.** Edit home offers everything you have, your own first; before, only the
  first four. An app you install from the Store goes on Home by itself, and leaves it when you remove it.
- **Store apps open on the real services.** GitHub connects to its full tool set, which its screens need. GitLab,
  Kubernetes, Sentry and Stripe read their first screen the way those servers answer today.
- **More reliable shared chats.** Projects opened before Cloud sign-in can create internet invites. Separate
  projects on the same Mac keep their own guest connections. A guest's sent message clears its sending state
  when it lands, even when the chat has no model available to answer.
- **Approve project commands.** When a widget needs a new project command, the agent can propose what to run.
  **Add command** saves the declaration in `.teaide/commands.json`. Running the command still uses its own consent.
- **Save a project's toolchain.** Claude Code and Codex can ask to save how the project builds. Later commands
  use the saved environment.
- **Share opens at once.** On a project with a long history the Share sheet took up to 20 s to open and Revoke
  needed several presses; the secrets check now keeps its result per event, so the sheet opens in under 0.1 s and
  Revoke takes one press. Widgets are compiled once and kept, so Share shows on a new project within a second.
- **A guest stays in their chat.** A guest invited to one chat sees that chat only, never your Home or apps; a link
  opened in a messenger's browser and handed to Safari still lets them in, and a dropped link says so with Try now.
- **Sign in on an iPhone.** Signing in to the cloud from Safari on an iPhone failed; it now finishes.
- **One TeaIDE at a time.** A TeaIDE of another build that still holds a project, or an older background service,
  is stopped and replaced, so an upgrade from 0.1.1 never leaves a project answered by the old one.
- **A message sent while a chat moves.** A second message sent before "open project …" has finished goes to the
  project with the chat, sits under the first one's answer, and its work carries its own words.
- **A model's limit in plain words.** Claude Code at its usage limit says "Claude Code's usage limit is reached. It
  resets at …" with Choose another model, never its raw result.
- **Known limits.** Images the core serves (screenshots, attachments) and the collaborative editor don't reach a
  guest or a phone through the cloud yet. A guest's words never run on your Claude or ChatGPT plan.

## 0.1.1 · 2026-12-20

- **Your phone from any network.** Open app.teaide.dev on your phone, sign in with the GitHub account your Mac uses, pick your Mac and type the code it shows under Waiting for you, once. Everything between the phone and the Mac is sealed end to end (X25519, ChaCha20-Poly1305) through TeaIDE's cloud, which cannot read it; it sees only which devices talk, when and how much (`docs/cloud.md`).
- **The disk image opens as an installer window**: drag TeaIDE to Applications.
- **Homebrew and .rpm** beside the .deb (`docs/release.md`, "Other Unixes"); an AUR package is scripted but not yet published.
- **Linux.** A `.deb` for Ubuntu 24.04 and a tarball for other distributions, on x86_64 and arm64 (`make linux`,
  `docs/release.md`). `teaide` opens the start screen in Chrome's or Chromium's app window, else the default browser.
- **One install script** for macOS and Linux (`curl -fsSL <base>/install.sh | sh`), checking every download against
  the release's `SHA256SUMS`. The Mac build adds a zip of the app for it.
- **Integrations in the Store.** GitHub, GitLab, Linear, Jira and Confluence, Notion, Sentry, Datadog, Grafana, Netlify,
  Cloudflare, AWS, Google Cloud, Azure, Postgres, Supabase, Stripe and Kubernetes, each on its vendor's official MCP
  server, except Postgres on Google's MCP Toolbox and Kubernetes on the containers project's server (`docs/store-catalog.md`). An app's server can now be one its vendor runs, signed in to with OAuth or a token
  of yours, and a local one can ask for secrets or use your own CLI sign-in. What you give stays in the app's own
  folder on this machine.

## 0.1.0 · 2026-11-29

The first release: an IDE where agents write the code and people review it, as `TeaIDE.app` for macOS on Apple
silicon (`docs/release.md`). It gathers what the sqlgg dogfood run (the private sqlgg dogfood notes) asked for.

- **The agent-first shell.** A project opens on the Agents canvas, the start prompt alone until the first goal. ⌘1
  Agents, ⌘2 Diff, ⌘E the code panel beside them. With no project open, the start screen opens a folder, clones a
  repository, connects to a host over ssh or reopens a recent project, all in the same window.
- **Chats.** Goals and questions are conversations, listed in a rail with New chat on top, search, pinning and what
  runs. Each holds your turns, the agents' work and the decisions it waits on (D23, D34).
- **Workspace by words.** Asks about TeaIDE itself ("move the terminal right", "a layout for review") are workspace
  chats. They arrange the IDE in one quick turn, with Undo and named layouts. Panels open and close by name with no
  model at all (D24).
- **Diff with your changes.** The Diff canvas lists what waits for your review: agents' diffs with Accept or Ask for
  changes. Beside it are your own working-tree changes, to stage, discard and commit. Its badge counts exactly what it
  lists (D35).
- **Built-in panels.** Search, Source control, Problems, Run and debug, Terminals, Timeline and Integrations ship with
  the Classic IDE and work in any repository, not only the demo projects (D17). Build output never counts as your
  changes (D36). Search keeps every keystroke (D40).
- **The widget maker with self-review.** "Make me a widget that…" builds it in your layer. It uses typed integration
  answers and is checked before you see it (D29). The maker looks at its own work: shots, zoom, diffs, a critic apart
  from the author, and accessibility and layout audits.
- **Workspace trust.** A folder runs nothing it brings until its owner trusts it: integration programs, the model
  command, toolchains, builds and language servers. One modal names what would run, with Not now and Trust and run.
  The decision is kept per folder and commit, with a fingerprint of what would run.
- **The watchdog.** An agent that goes silent shows as Not responding, with Retry and Stop, and the journal records it.
  A broken run ends as a fault instead of hanging (D7).
- **Accessibility.** Every editor, diff, terminal, tab, button and field has a name, and the workbench has landmarks.
  Every removed focus ring has a `:focus-visible` one, and the command centre's text passes AA contrast.
  `test/e2e/a11y.mjs` runs axe and IBM Equal Access over the main surfaces (D38).
- **The evaluation set.** 29 real tasks on sqlgg, taxonomy and Dream measure agents by numbers: accepted results,
  routing, tokens, minutes, questions asked and false consents. They replay at no cost, and variants compare in an
  A/B table (`docs/eval.md`, Q2).
- **The app.** `make app` builds `TeaIDE.app` and `TeaIDE-0.1.0.dmg`. The app is a small Swift launcher with a
  WKWebView window around the bundled core. It finds your tools through your login shell and stops what it started
  when you quit. The start screen shows the version and names the tools this Mac lacks (Q1).

Known limits are in `docs/release.md`: no signing or notarisation yet, Apple silicon only, no auto-update.
