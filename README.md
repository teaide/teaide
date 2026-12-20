<a href="https://teaide.dev"><img src="docs/readme/hero.png" alt="TeaIDE. An IDE you make by asking. A prompt reads “Make a widget with new Sentry errors and failing CI”; the Errors and CI widget it made sits over the editor’s diff, with today’s Sentry errors and the CI runs on main" width="100%"></a>

<div align="center">

**Say what's missing. An agent writes it as a widget, asks before it touches anything, and puts it where you work.**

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

"Make me a widget that…" is the whole interface. A dashboard over Sentry and CI, a shader for your Home, a game for
the build wait: the agent writes it in Elm, checks that it compiles, and asks before it reads anything.

<img src="docs/readme/made.png" alt="Made by asking. Not only dashboards. Two prompts and the widgets they made: “A calm shader for the background of my Home” and an Aurora GLSL shader; “A tiny game I can play until the build is green” and a Pong game" width="100%">

When the Store already has what you need, it picks that instead. Here I typed "my eyes hurt", it asked before
installing Eye Break, and a break timer landed in my top bar. That one is a recording of 0.1.1.

<img src="docs/readme/demo.gif" alt="Typing “my eyes hurt”: the agent says it is looking in the Store for something for tired eyes, TeaIDE asks to install Eye Break, and a countdown lands in the top bar with its panel open" width="100%">

## Why

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/readme/why-consent.png" alt="It asks first, by name: Allow Errors and CI to read Sentry and GitHub? It names Sentry, new issues in the dartea playground, and GitHub, Actions runs on main and open pull requests, with Always for this widget, Deny and Allow once" width="100%">

**It asks first, by name.** Every widget declares what it reads, which hosts it calls and which commands it
runs. Nothing happens before your yes, and it can't reach past what you allowed.

</td>
<td width="50%" valign="top">
<img src="docs/readme/why-review.png" alt="Still a real IDE: the diff of lib/syntax.ml, where infer_schema now handles both branches of a UNION, and the file's row with Discard and Accept" width="100%">

**Still a real IDE.** The editor, the terminal, and a review of every change an agent made, hunk by hunk, with
Accept and Discard.

</td>
</tr>
<tr>
<td valign="top">
<img src="docs/readme/why-phone.png" alt="From any network: the Mac shows the code 7KQ2-M9XD under Waiting for you, and the phone, pairing with Max’s MacBook, has the same code typed in" width="100%">

**From any network.** Pair your phone once with a code from your Mac, then answer your agents from anywhere.
The cloud only relays bytes sealed end to end (X25519, ChaCha20-Poly1305).

</td>
<td valign="top">
<img src="docs/readme/why-agents.png" alt="Your agents, your plan: Claude Code on your Claude plan, Codex on your ChatGPT plan, the Anthropic or OpenAI API with your key, any OpenAI-compatible endpoint, or a model on your machine" width="100%">

**Your agents, your plan.** Claude Code and Codex run as themselves, on the plans you already pay for. Or a key
for Anthropic, OpenAI, any OpenAI-compatible endpoint, or a model on your machine.

</td>
</tr>
</table>

## How it's built

<img src="docs/readme/stack.svg" alt="Elm all the way down, in three layers. TeaIDE, 2026: each widget is an Elm program that declares what it reads and asks first, shown with a Change type and a Sentry subscription from a real widget. teagent, 2026: the model writes one typed program, a wrong call is a type error and every effect is a Task the host rules, shown with a grep, edit and dune test step. Dartea, 2023: an Elm compiler written by hand, with System F type inference and Maranget's pattern matching, shown reporting a case that misses Reopen" width="100%">

- **[Dartea](https://github.com/jongleb/dartea)** is an Elm compiler I started by hand in 2023 to learn System F and
  Maranget's pattern matching. It compiles TeaIDE's shell, without a virtual DOM.
- **[teagent](https://github.com/jongleb/teagent)** is the kernel. The model writes one Elm program for the
  whole step; every effect, from a file write to a process, a fetch or a model turn, is a `Task` under a job
  with quotas and a journal. Agents and widgets pass the same gates.
- **TeaIDE is the harness, not the runtime.** Claude Code and Codex run as themselves, with their own file and
  shell tools off; TeaIDE's MCP server is their only way into the project. The core is OCaml 5.4.

## Build

```sh
# OCaml 5.4, jsonkit, and the packages in packaging/opam-packages
opam switch create teaide 5.4.0 && opam install jsonkit.1.1.0
# the Dartea that shell/dartea.pin names
export DARTEA=$(scripts/build-dartea.sh ../dartea)
(cd shell && npm ci && npm run kit)
dune build && dune test
dune exec teaide -- ~/some/project
# dist/TeaIDE.app and the .dmg
make app
```

More in [docs/dev.md](docs/dev.md).

## Status

| | 0.1.1 |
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
