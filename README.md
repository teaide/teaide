# TeaIDE

An IDE you extend by asking. Say what's missing ("my eyes hurt", "show me Sentry next to the diff") and an agent
builds it as a live widget beside your code. The agents are yours: your own Claude Code, Codex or any command,
or a key for Anthropic, OpenAI, OpenRouter or a local model.

![Typing “my eyes hurt”: the agent finds Eye Break in the Store, asks to install it, and a break timer lands in the top bar](docs/readme/demo.gif)

## Install

```sh
curl -fsSL https://teaide.dev/download/latest/install.sh | sh
```

macOS 13+ on Apple silicon, Linux on x86_64 or arm64. Or Homebrew: `brew install --cask teaide/tap/teaide` (macOS),
`brew install teaide/tap/teaide` (Linux). The [`.dmg`](https://teaide.dev/download/TeaIDE.dmg), `.deb`, `.rpm`
and tarballs are listed in [SHA256SUMS](https://teaide.dev/download/latest/SHA256SUMS); the Mac app isn't notarized yet, so a downloaded one
opens the first time from System Settings → Privacy & Security → Open Anyway.

## How it works

- **Widgets are Elm programs.** An agent writes one, [teagent](https://github.com/jongleb/teagent) interprets it on
  your machine, and the shell draws it. Each widget declares its rights (files, network, commands) and asks before it
  uses them.
- **teagent is the kernel.** Every effect, from a file write to a process, a fetch or a model turn, is a call under a
  job with quotas and a journal. Agents and widgets get the same gates.
- **Claude Code and Codex run in their own sessions.** They edit code and build widgets in the chat on your
  existing sign-in. Their own file and shell tools are off. They use TeaIDE's MCP tools through teagent for
  project reads, edits and commands. If a widget needs a project command, the agent can propose it and TeaIDE
  saves it when you choose **Add command**.
- **The shell** is Elm compiled by [Dartea](https://github.com/jongleb/dartea), without a virtual DOM. The core is
  OCaml 5.4.
- **Shared sessions.** Invite a guest into one chat. A Claude or ChatGPT plan answers only its owner. Your phone
  reaches your Mac from any network through `cloud.teaide.dev`, sealed end to end (X25519, ChaCha20-Poly1305): the
  cloud relays bytes it can't read.

## Build

```sh
opam switch create teaide 5.4.0 && opam install jsonkit.1.1.0   # and packaging/opam-packages
export DARTEA=$(scripts/build-dartea.sh ../dartea)              # the compiler shell/dartea.pin names
(cd shell && npm ci && npm run kit)
dune build && dune test
dune exec teaide -- ~/some/project
make app                                                         # dist/TeaIDE.app and the .dmg
```

Details in [docs/dev.md](docs/dev.md).

## Status

0.1.2, macOS 13 or later and Linux. Windows and a browser version are next. [CHANGELOG](CHANGELOG.md)

## License

TeaIDE is under the [Functional Source License 1.1](LICENSE.md): use it, read it, change it, run it for your team, for
anything but a competing product. Each version becomes Apache 2.0 two years after its release.
[Dartea](https://github.com/jongleb/dartea) and [teagent](https://github.com/jongleb/teagent) are BSD-3-Clause.
