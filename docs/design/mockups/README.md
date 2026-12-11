# Mock-ups

The design of TeaIDE OS. Each board is an interactive HTML file (`*.dc.html`) with a picture of it (`*.png`). Read the markup for exact sizes, colours, spacing and wording. Build only **approved** boards, and build them 1:1.

To see a board, open its `.dc.html` in a browser. `support.js` is a small local renderer, and `fonts.css` loads IBM Plex from `shell/www/fonts`. To compare your build with a board, screenshot both at the same width (1440×900 for desktop, 390×844 for the phone) and put them side by side.

| Board | File | What it shows | Spec | Status |
|---|---|---|---|---|
| A | `Main.dc.html` | live dock and windows | [`home.md`](../../home.md) intro | explored, not chosen |
| B | `Spaces.dc.html` | spaces, no windows | [`home.md`](../../home.md) intro | explored, not chosen |
| C | `Rise.dc.html` | decisions rise from the dock | [`home.md`](../../home.md) §1 | explored, parts kept |
| D | `Phone.dc.html` | the phone: home screen and apps, iPhone-like | [`home.md`](../../home.md) §6 | **approved** |
| E | `Mix.dc.html` | the mix of C, B and A | [`home.md`](../../home.md) intro | explored, led to F |
| F | `Home.dc.html` | the home screen: dock and live widgets | [`home.md`](../../home.md) §1 | **approved** |
| G | `Chats.dc.html` | an app open: Chats; rule 0, the agent always talks | [`home.md`](../../home.md) §3 | **approved** |
| G phone | `ThreadPhone.dc.html` | the same chat thread on the phone | [`home.md`](../../home.md) §3 | **approved** |
| — | `ConsentSheet.dc.html` | the consent sheet of the system layer | [`DESIGN.md`](../DESIGN.md), system layer | **approved** |
| I | `Browser.dc.html` | the Playwright app: a browser shared by you and the agents | [`home.md`](../../home.md) §4 | draft, awaiting the maintainer |
| I phone | `BrowserPhone.dc.html` | the same on the phone | [`home.md`](../../home.md) §4 | draft, awaiting the maintainer |
| J | `ModelSettings.dc.html` | project model settings and the per-chat picker, at 1440 and 390 | [`home.md`](../../home.md) §8 | **approved** |

Open Model Settings and use **Save project default** or **Cancel** to return to the waiting draft. You can also [start from the Home model chip](ModelSettings.dc.html?start=source&from=home) or [open the model picker in a working chat](ModelSettings.dc.html?start=source&model=configured&picker=open). Pick a model, switch to **Tests for flip**, and return to confirm that each chat keeps its own choice and draft. See the Settings previews at [1440](ModelSettings.png) and [390](ModelSettingsPhone.png).

**Quick switching in J is approved.** [Start in Editor](ModelSettings.dc.html?start=quick) and open Commands with ⌘K on macOS, Ctrl+K on Windows and Linux, or from the app switcher on a phone. Choose **Change model**, pick the scope, then pick a configured model. [Try Editor without a linked chat](ModelSettings.dc.html?start=quick&chat=none). The command then opens the project model choices directly.

**Approved Home layout.** [The widget page's prompt and model picker](Home.dc.html?prompt=draft&icons=draft) sit above the centered widget rows. The field spans the first visible row, subject to a usable minimum width when there are few widgets. The model control follows the field's left edge. A short last row stays centered. [The Home model control](ModelSettings.dc.html?start=source&from=home&model=replay&copy=draft) names the selected model and explains Replay. [The file action bar](ModelSettings.dc.html?start=quick&navigation=draft) offers **‹ Files** and **Close file** inside Editor.

**Approved for G.** [Message delivery and work activity, 1440](Chats.dc.html?delivery=draft) and [390](Chats.dc.html?delivery=draft&device=phone). Enter adds a message to the queue during active work. The next Enter in the empty field sends the first queued message. Send now passes the draft to the active turn or takes the first queued message when the field is empty. The work history is a disclosure with readable rows.

**Approved Chats directory.** [All chats, 1440](Chats.dc.html?chats=draft) and [390](Chats.dc.html?chats=draft&device=phone). The directory groups chats by workspace and checkout. Carbon glyphs distinguish folders, worktrees and chats without a workspace. Workspace tints identify the project and carry into its thread header. Open a conversation and use **All chats** to return. On desktop, the sidebar and conversation toolbars share a divider. The Chats and conversation titles center over the conversation pane when the sidebar is visible. **All chats** lives in the sidebar while it is visible. **Hide panel** and **Show panel** toggle the optional list beside the thread. On phone, each screen has the full width.

**Approved navigation icons.** [Home](Home.dc.html?icons=draft) · [Home on phone](Phone.dc.html?icons=draft) · [Chats](Chats.dc.html?icons=draft) · [Chats on phone](ThreadPhone.dc.html?icons=draft) · [Editor and app switching](ModelSettings.dc.html?start=quick&icons=draft) · [Model settings](ModelSettings.dc.html?icons=draft). The shared Carbon glyphs cover destinations, the dock and familiar actions such as Back, Open, Pin and New chat. Choices written for one conversation keep their own wording.

**Approved inline file changes.** [Desktop](Chats.dc.html?diff=draft) · [Phone](Chats.dc.html?diff=draft&device=phone). Open **Edited telemetry.ml** in its conversation to see the changed lines, then **Open full diff** to see more context. **Back to chat** restores the open preview and the draft message.

**Workspace navigation draft.** [Open a project from chat, 1440](Chats.dc.html?workspace=draft) and [390](ThreadPhone.dc.html?workspace=draft). Open the project to give the composer its first checkout. Try Editor, switch to another worktree and use Back to return through the earlier screens.

**New chat workspace draft.** [All chats at 1440](Chats.dc.html?scope=draft&start=list), [All chats at 390](Chats.dc.html?scope=draft&start=list&device=phone), and [starting from Editor](Chats.dc.html?scope=draft&from=editor). The **+ New chat** action in each workspace heading starts a chat in that checkout. The global **New chat** starts **Without a workspace**. The context appears above the draft. **Change** opens a separate view to choose an existing workspace, create a workspace, or use no workspace. The draft text and attachments stay in place when the person returns from that view. Workspace creation in the board is simulated.

**Chats list refinement.** Workspace headers and chat rows share a 16 px leading icon column and the same text edge. The branch appears as secondary text. The workspace action uses a neutral foreground. The board assigns purple, teal, amber, green, and magenta to projects in creation order and repeats the palette after all five colors are used. A project keeps its assigned color across checkouts and list order. Chats without a workspace use gray. In a conversation row, the lead icon represents the model used for the latest reply when known. The generic chat icon covers older or unknown model records. The board shows example models. Brand marks are from [Lobe Icons](https://github.com/lobehub/lobe-icons/tree/master/packages/static-svg), with the license in `model-icons/LICENSE`.

**Streaming activity draft.** [Working at 1440](Chats.dc.html?activity=live), [finished at 1440](Chats.dc.html?activity=done), [working at 390](Chats.dc.html?activity=live&device=phone), and [finished at 390](Chats.dc.html?activity=done&device=phone). While the agent works, the latest public update stays visible below **Work activity**. Earlier updates can be expanded at any time. When the answer arrives, the status moves into the activity history and the answer appears in the thread.

**Widget network access draft.** [1440](ConsentSheet.dc.html?network=draft) and [390](ConsentSheet.dc.html?network=draft&device=phone). A personal widget lives in the person's TeaIDE and can ask for network access without a project. The system sheet shows the widget, the HTTPS host, and what the request fetches. Allow once resumes the pending request. Always for this widget allows future GET requests to the same host for that widget. Deny leaves the request blocked and explains why in the chat.

**Chat attachments draft.** [1440](Chats.dc.html?scope=draft&media=draft) and [390](Chats.dc.html?scope=draft&media=draft&device=phone). Pick a file, drop it on the field, or paste an image. The draft shows image previews and removable file names. A file, image or voice recording can accompany a message or be sent on its own. The message and its attachments travel together through immediate and queued delivery. Attachments belong to the chat, including chats without a workspace. Model limitations appear before sending.

**Approved microphone consent.** [1440](ConsentSheet.dc.html?microphone=draft) and [390](ConsentSheet.dc.html?microphone=draft&device=phone). The system sheet names the caller and shows the operating system's available inputs, starting with **System default**. The OS controls which device names are visible before permission. **Allow once** starts one recording with the selected input. **Recording** and **Stop recording** stay visible until capture ends. The recorder saves the result locally. In Chats, a stopped recording can be previewed and attached before sending. The board uses sample inputs and simulates capture by default. The [device preview](ConsentSheet.dc.html?microphone=draft&capture=device) uses the browser's microphone on localhost or HTTPS and offers local playback and download.

**Home at launch.** [Open the startup state](Home.dc.html?start=launcher). The dock stays visible before a project is open. The project field takes the place of the agent prompt. Pick an app from the dock, then choose its workspace, or choose a recent project to go to its Home.

Rules that hold for every board:
- The OS layer is rounded: home, dock, widgets, cards, sheets and banners. Carbon buttons and fields inside it stay square.
- Colour carries meaning, not habit. Deny is not red when denying is the safe choice.
- Every board works at 390 and at 1440.
- Mock-up text is in English.

Changing a board: edit the board in place; don't add a new board to clarify an old one. Mark its status here.
