<a href="https://teaide.dev"><img src="docs/readme/hero.png" alt="TeaIDE. Say what’s missing. It builds it. A prompt reads “my eyes hurt”; beside the editor’s diff, an Eye Break widget has landed" width="100%"></a>

<div align="center">

**The IDE that grows the tool you're missing, while you keep coding.**

![macOS · Linux](https://img.shields.io/badge/macOS%20%C2%B7%20Linux-111111?style=for-the-badge&labelColor=000000&logo=apple&logoColor=white)
![OCaml 5.4](https://img.shields.io/badge/OCaml-5.4-111111?style=for-the-badge&labelColor=000000&logo=ocaml&logoColor=white)
![Elm via Dartea](https://img.shields.io/badge/widgets-Elm%20%C2%B7%20Dartea-111111?style=for-the-badge&labelColor=000000&logo=elm&logoColor=white)
![Version](https://img.shields.io/badge/version-0.1.1-4589ff?style=for-the-badge&labelColor=000000)

[Install](#install) · [See it](#see-it) · [Why](#why) · [How it's built](#how-its-built) · [Build](#build) · [teaide.dev](https://teaide.dev)

</div>

<br>

<img src="docs/readme/facts.svg" alt="At a glance: 1 line to install on Mac and Linux; 3 layers in one language, Dartea, teagent and TeaIDE; 0 bytes the relay can read between your phone and your Mac; any agent, yours: Claude Code, Codex or any key" width="100%">

## Install

```sh
curl -fsSL https://teaide.dev/download/latest/install.sh | sh   # that's it
```

Homebrew: `brew install --cask teaide/tap/teaide` on macOS, `brew install teaide/tap/teaide` on Linux.
Also a [`.dmg`](https://teaide.dev/download/TeaIDE.dmg), `.deb`, `.rpm` and tarballs ([SHA256SUMS](https://teaide.dev/download/latest/SHA256SUMS)).
The Mac app isn't notarized yet: the curl line needs nothing more, a downloaded `.dmg` opens once through
System Settings → Privacy & Security → Open Anyway.

## See it

I typed "my eyes hurt". The agent looked in the Store, asked before installing anything, and a break timer
landed in my top bar.

<img src="docs/readme/demo.gif" alt="Typing “my eyes hurt”: the agent says it is looking in the Store for something for tired eyes, TeaIDE asks to install Eye Break, and a countdown lands in the top bar with its panel open" width="100%">

## Why

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/readme/why-ask.png" alt="A prompt “my eyes hurt” and the Eye Break widget it produced" width="100%">

**Ask for what's missing.** A timer, a Sentry panel next to the diff, a dashboard for your build. An
agent writes it as a live widget, in the place you work.

</td>
<td width="50%" valign="top">
<img src="docs/readme/why-consent.png" alt="A consent card: TeaIDE wants to install Eye Break, with Install, Deny and Review" width="100%">

**Nothing runs on trust.** Every widget declares what it may touch: files, hosts, commands. It asks you
first, and it can't reach past what you allowed.

</td>
</tr>
<tr>
<td valign="top">
<img src="docs/readme/why-review.png" alt="The editor's review: three changed files and a diff of infer_schema with Accept and Discard" width="100%">

**Still a real IDE.** The editor, the terminal and a review of every change the agent made, hunk by hunk.
Your agents are yours: Claude Code, Codex, any command, or a key for Anthropic, OpenAI, OpenRouter or a
local model.

</td>
<td valign="top">
<img src="docs/readme/why-phone.png" alt="The Mac shows a pairing code under Waiting for you; the phone pairs with it" width="100%">

**Your phone, from any network.** Answer your agents, allow and review while you're away. The phone pairs
with a code from your Mac, and the cloud only relays bytes sealed end to end (X25519,
ChaCha20-Poly1305).

</td>
</tr>
</table>

## How it's built

<img src="docs/readme/stack.svg" alt="Three layers, one language. Dartea, 2023: an Elm compiler written by hand, with System F type inference and Maranget's pattern matching. teagent, 2026: the model writes one typed Elm program instead of tool calls; a wrong call is a type error and every effect is a Task the host rules. TeaIDE, 2026: each widget is an Elm program that declares its rights and asks first, running on your machine" width="100%">

- **[Dartea](https://github.com/jongleb/dartea)** is an Elm compiler I started by hand in 2023 to learn System F and
  Maranget's pattern matching. It compiles TeaIDE's shell, without a virtual DOM.
- **[teagent](https://github.com/jongleb/teagent)** is the kernel. The model writes one Elm program for the
  whole step; every effect, from a file write to a process, a fetch or a model turn, is a `Task` under a job
  with quotas and a journal. Agents and widgets pass the same gates.
- **TeaIDE is the harness, not the runtime.** Claude Code and Codex run as themselves, with their own file and
  shell tools off; TeaIDE's MCP server is their only way into the project. The core is OCaml 5.4.

## Build

```sh
opam switch create teaide 5.4.0 && opam install jsonkit.1.1.0   # and packaging/opam-packages
export DARTEA=$(scripts/build-dartea.sh ../dartea)              # the compiler shell/dartea.pin names
(cd shell && npm ci && npm run kit)
dune build && dune test
dune exec teaide -- ~/some/project
make app                                                         # dist/TeaIDE.app and the .dmg
```

More in [docs/dev.md](docs/dev.md).

## Status

| | |
| --- | --- |
| ✅ | macOS on Apple silicon, Linux on x86_64 and arm64 |
| ✅ | Widgets from a prompt, the Store, consent before anything runs |
| ✅ | Your phone from any network, sealed end to end |
| ✅ | Shared chats with your own agent and plan |
| ⏳ | Guests from another network without Tailscale |
| ⏳ | Windows, a notarized Mac app |

[CHANGELOG](CHANGELOG.md)

## License

TeaIDE is under the [Functional Source License 1.1](LICENSE.md): use it, read it, change it, run it for your
team, for anything but a competing product. Each version becomes Apache 2.0 two years after its release.
[Dartea](https://github.com/jongleb/dartea) and [teagent](https://github.com/jongleb/teagent) are BSD-3-Clause.
