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

Rules that hold for every board:
- The OS layer is rounded: home, dock, widgets, cards, sheets and banners. Carbon buttons and fields inside it stay square.
- Colour carries meaning, not habit. Deny is not red when denying is the safe choice.
- Every board works at 390 and at 1440.
- Mock-up text is in English.

Changing a board: edit the board in place; don't add a new board to clarify an old one. Mark its status here.
