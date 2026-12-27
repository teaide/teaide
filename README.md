<h1><img src="shell/www/icons/icon-192.png" width="40" height="40" alt=""> TeaIDE</h1>

<p id="winter-note">🎅 Happy holidays</p>

<p id="intro">
  An IDE for Claude Code and Codex. Review changes file by file and turn a request into a tool you can use in chat.
</p>

<p id="quick-links">
  <a href="#get-started"><img src="docs/readme/readme-install.png" width="144" height="40" alt="Install TeaIDE"></a>
  &nbsp;
  <a href="docs/readme/teaide-winter-demo.mp4"><img src="docs/readme/readme-watch-demo.png" width="138" height="40" alt="Watch demo"></a>
</p>

<p id="demo-cover">
  <a href="docs/readme/teaide-winter-demo.mp4">
    <picture>
      <source media="(max-width: 560px) and (prefers-reduced-motion: reduce)" srcset="docs/readme/winter-demo-cover-phone.jpg">
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/readme/winter-demo-cover.jpg">
      <source media="(max-width: 560px)" srcset="docs/readme/winter-demo-cover-phone.gif">
      <img src="docs/readme/winter-demo-cover.gif" width="880" alt="Play the 22-second TeaIDE demo. A live snow globe in Chats sits beside the sqlgg test diff.">
    </picture>
  </a>
</p>

<p id="demo-caption"><a href="docs/readme/teaide-winter-demo.gif">GIF version</a></p>

## What you can do

- **Work on a branch.** Ask an agent to make a change in your branch or worktree, then inspect the diff. Open the editor or terminal to take over.

- **Build a widget in chat.** Ask for a test runner or a view of your Grafana metrics. Try it in chat and pin it to Home. [Browse the Store](docs/store-catalog.md)

- **Share a chat.** Invite a teammate to follow the conversation and use its widgets in a browser. Pair your phone to answer an agent or review a diff when you're away. [Sharing guide](docs/collaboration.md#people-and-invites) · [Phone setup](docs/cloud.md#signing-in-and-enrolling)

## Get started

**macOS 13+ on Apple silicon · Linux on x86_64 and arm64**

```sh
curl -fsSL https://teaide.dev/download/latest/install.sh | sh
```

Open **TeaIDE** from Applications on macOS, or run `teaide` on Linux. Open a project and select your model in Chats. Use your Claude Code or Codex sign-in to edit code and make widgets. TeaIDE also works with API keys and OpenAI-compatible endpoints. [Model setup](docs/dev.md#development-and-release-builds)

<details>
<summary>Homebrew, packages and first launch on macOS</summary>

- **macOS** · `brew install --cask teaide/tap/teaide` or [download the disk image](https://teaide.dev/download/TeaIDE.dmg).
- **Linux** · `brew install teaide/tap/teaide` or [download a package](https://teaide.dev/#install). Linux requires glibc 2.35 or later.
- [Release checksums](https://teaide.dev/download/latest/SHA256SUMS)

If macOS blocks the first launch after installing from the disk image, go to **System Settings → Privacy & Security → Open Anyway**.

</details>

<details>
<summary>Models in shared chats and cloud access</summary>

A Claude or ChatGPT plan answers only its owner. To let a guest prompt the agent in a shared chat, configure an API key or a shared model pool. A teammate on the same network or tailnet can also bring their own agent.

The hosted relay for guests and phones is free for now. A plan around $20/month is under consideration. Relay traffic is end-to-end encrypted. You can run your own relay from [the server source](cloud/server). [Cloud setup](docs/cloud.md)

</details>

## Build from source

```sh
make setup
make run PROJECT=~/some-project
make test
```

The OCaml core uses [teagent](https://github.com/jongleb/teagent) to run agent actions and widgets. [Dartea](https://github.com/jongleb/dartea) compiles the Elm interface. The [developer guide](docs/dev.md) covers prerequisites, the pinned toolchain and packaging.

TeaIDE uses the [Functional Source License 1.1](LICENSE.md). Each release becomes available under Apache 2.0 two years after publication.

[Website](https://teaide.dev) · [Changelog](CHANGELOG.md)
