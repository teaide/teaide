<a href="https://teaide.dev"><img src="docs/readme/hero.png" alt="TeaIDE. An IDE you make by asking. The prompt “Add a break timer to my top bar”; step 1, TeaIDE asks to install Eye Break from the Store; step 2, Eye Break’s panel opens from the top bar, 19:58 until your eyes rest" width="100%"></a>

<div align="center">

**Ask for what's missing. An agent writes it as a widget or finds one in the Store, and TeaIDE asks before installing it.**

[Install](#install) · [See it](#see-it) · [Your phone](#your-phone) · [How it's built](#how-its-built) · [Build](#build)

</div>

## Install

```sh
curl -fsSL https://teaide.dev/download/latest/install.sh | sh
```

macOS on Apple silicon and Linux. Also `brew install --cask teaide/tap/teaide` on macOS, `brew install
teaide/tap/teaide` on Linux, a [`.dmg`](https://teaide.dev/download/TeaIDE.dmg), `.deb`, `.rpm` and tarballs
([SHA256SUMS](https://teaide.dev/download/latest/SHA256SUMS)). The Mac app isn't notarized yet: the curl line needs nothing more,
a downloaded `.dmg` opens once through System Settings → Privacy & Security → Open Anyway.

## See it

"Make me a widget that…" asks an agent to write one in Elm. The widget is checked before you see it, and TeaIDE
asks before it reads anything. When the Store already has one, the agent picks that instead:

<img src="docs/readme/demo.gif" alt="Typing “Add a break timer to my top bar”: the agent says it is looking in the Store for a break timer, TeaIDE asks to install Eye Break, and a countdown lands in the top bar with its panel open" width="100%">

<img src="docs/readme/made.png" alt="In the Store of 0.1.1. Not only dashboards. Three apps as they run in TeaIDE: Snake, a game, at length 4; Plasma, a GLSL shader of blue and pink rings; and Eye Break’s panel from the top bar" width="100%">

## Your phone

<img src="docs/readme/phone.png" alt="From any network. Your Mac shows, under Waiting for you, that “iPhone” asks to reach this Mac, with the code E95P-7Y6Y; the phone, pairing with MacBook-Pro, has the same code typed in" width="100%">

Pair your phone once with the code your Mac shows, then answer your agents from anywhere. The cloud only relays
bytes sealed end to end (X25519, ChaCha20-Poly1305).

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
</table>

Claude Code and Codex run as themselves on your own sign-in; or an API key (Anthropic, or any OpenAI-compatible
endpoint).

## How it's built

<img src="docs/readme/stack.png" alt="How it’s built: widgets and agents speak Elm, and Dartea, under both, is written in OCaml. TeaIDE, 2026: each widget is an Elm program that declares what it reads and asks first, shown with an excerpt of a Sentry widget. teagent, 2026: the model writes one typed program, a wrong call is a type error and every effect is a Task the host rules, shown with a step that renames Foo.bar and runs dune build. Dartea, 2023: an Elm compiler by hand, shown with its MISSING PATTERNS report for a case that misses Reopen" width="100%">

- **[Dartea](https://github.com/jongleb/dartea)** is an Elm compiler I started by hand in 2023. It compiles TeaIDE's
  shell, without a virtual DOM.
- **[teagent](https://github.com/jongleb/teagent)** is the kernel. The model writes one Elm program for the whole
  step, and every effect in it is a `Task` under a job with quotas and a journal.
- **TeaIDE is the harness, not the runtime.** Claude Code and Codex run with their own file and shell tools off;
  TeaIDE's MCP server is their only way into the project. The core is OCaml 5.4.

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
| ✅ | Widgets from a prompt, the Store, consent before an app installs |
| ✅ | Your phone from any network, sealed end to end |
| ✅ | Shared chats with your own agent and plan |
| ⏳ | Guests from another network without Tailscale |
| ⏳ | Windows, a notarized Mac app |

[CHANGELOG](CHANGELOG.md)

## License

TeaIDE is under the [Functional Source License 1.1](LICENSE.md): use it, read it, change it, run it for your
team, for anything but a competing product. Each version becomes Apache 2.0 two years after its release.
[Dartea](https://github.com/jongleb/dartea) and [teagent](https://github.com/jongleb/teagent) are BSD-3-Clause.
