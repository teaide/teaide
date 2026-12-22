<a href="https://teaide.dev"><img src="docs/readme/hero.gif" alt="An illustration from the teaide.dev landing page: An IDE? An OS? You decide. A switch flips from IDE to OS, and the IDE's chat, diff and terminal become windows of a desktop with Sentry, Lane Hop, a shared room, the Store, World Clock and a phone" width="100%"></a>

<div align="center">

**An IDE where your own agent writes the code, builds the tools you ask for, and works with your team in one chat.**

`curl -fsSL https://teaide.dev/download/latest/install.sh | sh`

[What it does](#what-it-does) · [See it](#see-it) · [Install](#install) · [How it's built](#how-its-built) · [Build](#build)

</div>

## See it

<img src="docs/readme/demo.gif" alt="A 44-second recording of TeaIDE. Max types “Make a widget with my service's error rate and p95 latency from Grafana” into a chat; the agent builds a live Service health widget in the thread, with a 5xx rate, a p95 latency, two area charts and a 1 h / 2 h / 6 h range, and Max adds it to Home. Max shares a link to the storefront project; Asya opens it in her own browser and joins. Both windows show the same chat side by side, and when Asya picks 6 h, Max's copy switches too. Max reviews a two-line retry change to lib/posts.ml and accepts it. It ends on Home: Waiting for you, two working agents, and the Tests, Branch and Service health tiles." width="100%">

<img src="docs/readme/made.png" alt="Apps from the Store. Not only dashboards. Snake, a game, at length 4; Lane Hop, a runner on three lanes of track with a train beside the runner; and Eye Break's panel from the top bar" width="100%">

<table>
<tr>
<td width="50%"><img src="docs/readme/consent.png" alt="Nothing installs without your yes. The card Install World clock? with the app, version 1.1.0 and author teaide, the first things it asks for, Signed by teaide, verified, and the Deny and Install buttons"></td>
<td width="50%"><img src="docs/readme/phone.png" alt="Your Mac, in your pocket. From any network. A phone shows the diff of syntax.ml with Discard and Accept, under a notification “A goal ended: Fix CTE with UNION · completed”; behind it the Mac's Changes list shows syntax.ml under Accepted"></td>
</tr>
</table>

## Install

```sh
curl -fsSL https://teaide.dev/download/latest/install.sh | sh
```

macOS 13 or later on Apple silicon, and Linux on x86_64 and arm64. Also `brew install --cask teaide/tap/teaide` on
macOS, `brew install teaide/tap/teaide` on Linux, a [`.dmg`](https://teaide.dev/download/TeaIDE.dmg), `.deb`, `.rpm`
and tarballs ([SHA256SUMS](https://teaide.dev/download/latest/SHA256SUMS)). The Mac app isn't notarized yet: the curl
line needs nothing more; a downloaded `.dmg` opens once through System Settings → Privacy & Security → Open Anyway.

**Plans and keys.** A Claude or ChatGPT plan answers only its owner, so in a shared chat the agent answers your
teammates when an API key is behind it. On the same Tailscale or Wi-Fi network they can also bring their own Claude
Code or Codex, which thinks on their machine and on their account.

**The cloud** (your phone from any network, guest links) is free for now. If TeaIDE takes off, I'm thinking about ~$20
a month for it. It only relays bytes sealed end to end (X25519, ChaCha20-Poly1305); its code is in
[cloud/server](cloud/server), and [docs/cloud.md](docs/cloud.md) says how to run your own and point TeaIDE at it with
`TEAIDE_CLOUD`.

## How it's built

<img src="docs/readme/stack.png" alt="How it’s built: every read, edit and command is a call you can see and allow. Your agent (Claude Code or Codex) reaches the project over MCP through TeaIDE, the IDE around your agent: its own tools are off and you see every read, edit and command. Each call runs as a Task under a job in teagent, the kernel: a step or a widget is an Elm program, and every effect is a Task with quotas and a journal. Dartea, an Elm compiler written by hand in 2023, checks every program’s types and compiles TeaIDE’s shell without a virtual DOM. The core is OCaml 5.4." width="100%">

- **[Dartea](https://github.com/jongleb/dartea)** is an Elm compiler I started by hand in 2023. It compiles TeaIDE's
  shell, without a virtual DOM.
- **[teagent](https://github.com/jongleb/teagent)** is the kernel. A model on an API key writes one Elm program for the
  whole step, widgets are Elm programs too, and every effect is a `Task` under a job with quotas and a journal.
- **TeaIDE is the IDE around your agent.** Your Claude Code or Codex stays as it is, with its own file and shell tools
  off: it reaches the project only through TeaIDE's MCP server, so each read, edit and command is a teagent call you
  can see and allow. The core is OCaml 5.4.

## Build

```sh
make setup                        # once: OCaml, its packages, Dartea and the npm packages
make run PROJECT=~/some/project
make test
make app                          # dist/TeaIDE.app and the .dmg
```

You need git, Node.js 24 and, on a Mac, Homebrew. On Linux, setup is for Ubuntu 24.04. The versions are
pinned in [packaging/opam-packages](packaging/opam-packages), [shell/dartea.pin](shell/dartea.pin) and
`shell/package-lock.json`, and CI builds with the same ones. Only the dependencies of those opam packages are left to
opam.

More in [docs/dev.md](docs/dev.md).

## Status

| | 0.1.3 |
| --- | --- |
| ✅ | macOS 13 or later on Apple silicon, Linux on x86_64 and arm64 |
| ✅ | Widgets from a prompt, the Store, consent before an app installs |
| ✅ | Your phone from any network, sealed end to end |
| ✅ | Edits and widgets on your own Claude Code or Codex |
| ✅ | Guests from any network, with no account: they see the chat's widgets live and use the shared browser |
| ⏳ | Guests bringing their own agent from any network |
| ⏳ | Windows, a notarized Mac app |

[CHANGELOG](CHANGELOG.md)

## License

TeaIDE is under the [Functional Source License 1.1](LICENSE.md): use it, read it, change it, run it for your
team, for anything but a competing product. Each version becomes Apache 2.0 two years after its release.
[Dartea](https://github.com/jongleb/dartea) and [teagent](https://github.com/jongleb/teagent) are BSD-3-Clause.
