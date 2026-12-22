<a href="https://teaide.dev"><img src="docs/readme/hero.gif" alt="An illustration from the teaide.dev landing page: An IDE? An OS? You decide. A switch flips from IDE to OS, and the IDE's chat, diff and terminal become windows of a desktop with Sentry, Lane Hop, a shared room, the Store, World Clock and a phone" width="100%"></a>

<div align="center">

**Your code, your agents, your team, your apps. If something's missing, just ask.**

[Install](#install) · [See it](#see-it) · [Your phone](#your-phone) · [How it's built](#how-its-built) · [Build](#build)

</div>

## Install

```sh
curl -fsSL https://teaide.dev/download/latest/install.sh | sh
```

macOS 13 or later on Apple silicon, and Linux. Also `brew install --cask teaide/tap/teaide` on macOS, `brew install
teaide/tap/teaide` on Linux, a [`.dmg`](https://teaide.dev/download/TeaIDE.dmg), `.deb`, `.rpm` and tarballs
([SHA256SUMS](https://teaide.dev/download/latest/SHA256SUMS)). The Mac app isn't notarized yet: the curl line needs nothing more,
a downloaded `.dmg` opens once through System Settings → Privacy & Security → Open Anyway.

## See it

A chat whose agent edits two files, the review where you accept them, a widget asked for in words and installed
from the Store, and the same chat shared with a teammate:

<img src="docs/readme/demo.gif" alt="A recorded run in four parts. Chat: “Fix CTE with UNION”, the agent reads two files, writes two, and says infer_schema now takes both sides of a UNION. Review: Changes lists schema.ml and syntax.ml, the diff of syntax.ml, Accept all, nothing left to decide. Widgets: “Add a break timer to my top bar”, TeaIDE asks to install Eye Break, its countdown lands in the top bar with its panel open, then Snake from the Store. Together: Share invites Asya to drive the agents, her face appears, she writes “Nice. I'll add a UNION test for it.” and the agent answers her" width="100%">

<img src="docs/readme/made.png" alt="Apps from the Store. Not only dashboards. Snake, a game, at length 4; Lane Hop, a runner on three lanes of track with a train beside the runner; and Eye Break's panel from the top bar" width="100%">

## Your phone

<img src="docs/readme/phone.png" alt="Your Mac, in your pocket. From any network. A phone shows the diff of syntax.ml with Discard and Accept, under a notification “A goal ended: Fix CTE with UNION · completed”; behind it the Mac's Changes list shows syntax.ml under Accepted" width="100%">

Pair your phone once with the code your Mac shows. Open a chat's changes there and accept them, and the Mac has it at
once. The cloud only relays bytes sealed end to end (X25519, ChaCha20-Poly1305).

**Is the cloud free?** The cloud (your phone from any network, guest invites) is free for now. If TeaIDE takes off,
I'm thinking about ~$20 a month for it. The server's code is in [cloud/server](cloud/server), and
[docs/cloud.md](docs/cloud.md) says how to run it and point TeaIDE at it with `TEAIDE_CLOUD`. The phone page at
app.teaide.dev talks only to ours; `scripts/package-app.sh` builds one for another server.

## Why

<img src="docs/readme/consent.png" alt="Nothing installs without your yes. The card Install World clock? with the app, version 1.1.0 and author teaide, the first things it asks for, Signed by teaide, verified, and the Deny and Install buttons" width="100%">

Each app says what it reads, which hosts it calls and which commands it runs, and nothing installs before your yes; a
server an app brings isn't sandboxed yet, and the card says so.

**Your own agent does the work.** Claude Code and Codex edit code and build widgets in the chat, on your own sign-in.
Edits come back as a diff, and a widget shows its first running version while the agent is still working on it. If a
widget needs a command of your project, the agent proposes it and TeaIDE saves it when you press **Add command**. A build that needs the network or writes outside
the project asks you once and then runs, in any language; ask for the work in a separate worktree and it happens there.
Or use an API key: Anthropic, OpenAI, OpenRouter or any OpenAI-compatible endpoint.

**Invite a teammate with a link.** Sign in to the cloud, and the link opens in their browser from any network; they
need no account and install nothing.
They land in your chat, read it live and write in it; with an API key behind the chat, the agent answers them too. A
Claude or ChatGPT plan answers only its owner. On the same Tailscale or Wi-Fi network they can also bring their own
Claude Code or Codex, which thinks on their machine and on their account.

## How it's built

<img src="docs/readme/stack.png" alt="How it’s built: widgets and agents speak Elm, and Dartea, under both, is written in OCaml. TeaIDE, 2026: each widget is an Elm program that declares what it reads and asks first, shown with an excerpt of a Sentry widget. teagent, 2026: the model writes one typed program, a wrong call is a type error and every effect is a Task the host rules, shown with a step that renames Foo.bar and runs dune build. Dartea, 2023: an Elm compiler by hand, shown with its MISSING PATTERNS report for a case that misses Reopen" width="100%">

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

| | 0.1.2 |
| --- | --- |
| ✅ | macOS 13 or later on Apple silicon, Linux on x86_64 and arm64 |
| ✅ | Widgets from a prompt, the Store, consent before an app installs |
| ✅ | Your phone from any network, sealed end to end |
| ✅ | Edits and widgets on your own Claude Code or Codex |
| ✅ | Guests from any network, with no account |
| ⏳ | Guests bringing their own agent from any network |
| ⏳ | Windows, a notarized Mac app |

[CHANGELOG](CHANGELOG.md)

## License

TeaIDE is under the [Functional Source License 1.1](LICENSE.md): use it, read it, change it, run it for your
team, for anything but a competing product. Each version becomes Apache 2.0 two years after its release.
[Dartea](https://github.com/jongleb/dartea) and [teagent](https://github.com/jongleb/teagent) are BSD-3-Clause.
