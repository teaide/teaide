<a href="https://teaide.dev"><img src="docs/readme/hero.png" alt="TeaIDE. An IDE you make by asking. A prompt reads “My eyes hurt”; TeaIDE asks to install Eye Break from the Store, and Eye Break’s timer opens from the top bar, 19:58 until your eyes rest" width="100%"></a>

<div align="center">

**Say what's missing. An agent writes it as a widget or finds one in the Store, and TeaIDE asks before installing it.**

![macOS · Linux](https://img.shields.io/badge/macOS%20%C2%B7%20Linux-111111?style=for-the-badge&labelColor=000000&logo=apple&logoColor=white)
![OCaml 5.4](https://img.shields.io/badge/OCaml-5.4-111111?style=for-the-badge&labelColor=000000&logo=ocaml&logoColor=white)
![Elm via Dartea](https://img.shields.io/badge/widgets-Elm%20%C2%B7%20Dartea-111111?style=for-the-badge&labelColor=000000&logo=elm&logoColor=white)
![Version](https://img.shields.io/badge/version-0.1.1-4589ff?style=for-the-badge&labelColor=000000)

[Install](#install) · [See it](#see-it) · [Why](#why) · [How it's built](#how-its-built) · [Build](#build) · [teaide.dev](https://teaide.dev)

</div>

<br>

<img src="docs/readme/facts.png" alt="At a glance: 1 line to install on Mac and Linux; 3 layers in one language, Dartea, teagent and TeaIDE; phone and Mac sealed end to end, the cloud relays ciphertext; your plan: Claude Code, Codex or an API key" width="100%">

## Install

```sh
curl -fsSL https://teaide.dev/download/latest/install.sh | sh   # that's it
```

Homebrew: `brew install --cask teaide/tap/teaide` on macOS, `brew install teaide/tap/teaide` on Linux.
Also a [`.dmg`](https://teaide.dev/download/TeaIDE.dmg), `.deb`, `.rpm` and tarballs ([SHA256SUMS](https://teaide.dev/download/latest/SHA256SUMS)).
The Mac app isn't notarized yet: the curl line needs nothing more, a downloaded `.dmg` opens once through
System Settings → Privacy & Security → Open Anyway.

## See it

"Make me a widget that…" asks an agent to write one in Elm. The widget is checked before you see it, and TeaIDE
asks before it reads anything. The Store already has a few that are not dashboards:

<img src="docs/readme/made.png" alt="In the Store of 0.1.1. Not only dashboards. Three apps as they run in TeaIDE: Snake, a game, at length 4; Plasma, a GLSL shader of blue and pink rings; and Eye Break’s panel from the top bar, 19:58 until your eyes rest" width="100%">

When the Store already has what you need, the agent picks that instead. Here I typed "my eyes hurt", it asked before
installing Eye Break, and a break timer landed in my top bar. That one is a recording of 0.1.1.

<img src="docs/readme/demo.gif" alt="Typing “my eyes hurt”: the agent says it is looking in the Store for something for tired eyes, TeaIDE asks to install Eye Break, and a countdown lands in the top bar with its panel open" width="100%">

## Why

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/readme/why-consent.png" alt="It asks first, by name: the card Install World clock? names the app, version 1.1.0 and its author, lists what it asks for, among them that it runs mcp-server-time from PyPI and TeaIDE does not sandbox it yet, says it is signed by teaide and verified, and offers Deny and Install" width="100%">

**It asks first, by name.** An app says what it reads, which hosts it calls and which commands it runs, and
nothing installs before your yes. When it brings a server of its own, the card says that TeaIDE doesn't sandbox it yet.

</td>
<td width="50%" valign="top">
<img src="docs/readme/why-review.png" alt="Still a real IDE: the Changes list of an agent’s edits, the row for lib/syntax.ml with Discard and Accept, beside that file’s diff, where infer_schema now handles both sides of a UNION" width="100%">

**Still a real IDE.** The editor, the terminal, and a review of each file an agent changed, with Accept and
Discard.

</td>
</tr>
<tr>
<td valign="top">
<img src="docs/readme/why-phone.png" alt="From any network: the Mac shows the code 7KQ2-M9XD under Waiting for you, and the phone, pairing with Max’s MacBook, has the same code typed in" width="100%">

**From any network.** Pair your phone once with a code from your Mac, then answer your agents from anywhere.
The cloud only relays bytes sealed end to end (X25519, ChaCha20-Poly1305).

</td>
<td valign="top">
<img src="docs/readme/why-agents.png" alt="Your agents, your plan: the model settings list Codex CLI on your ChatGPT sign-in, Claude Code on your Claude sign-in, the Anthropic API with your key, any OpenAI-compatible endpoint such as Qwen, and Replay of recorded replies" width="100%">

**Your agents, your plan.** Claude Code and Codex run as themselves, on the sign-ins you already have. Or the
Anthropic API with your key, or any OpenAI-compatible endpoint, such as Qwen through Ollama.

</td>
</tr>
</table>

## How it's built

<img src="docs/readme/stack.png" alt="How it’s built: widgets and agents speak Elm, and Dartea, under both, is written in OCaml. TeaIDE, 2026: each widget is an Elm program that declares what it reads and asks first, shown with an excerpt of a Sentry widget. teagent, 2026: the model writes one typed program, a wrong call is a type error and every effect is a Task the host rules, shown with a step that renames Foo.bar and runs dune build. Dartea, 2023: an Elm compiler by hand, shown with its MISSING PATTERNS report for a case that misses Reopen" width="100%">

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
