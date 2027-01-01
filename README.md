<p align="center">
  <img src="site/img/ascii_logo.svg" alt="Maple Harness" width="540">
</p>

# Maple Harness — binaries

<p>
  <a href="https://github.com/kinncj/maple-harness-dist/releases/latest"><picture><source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/github/v/release/kinncj/maple-harness-dist?label=release&style=for-the-badge&labelColor=43362F&color=E4572E&cacheSeconds=86400"><img alt="Latest release" src="https://img.shields.io/github/v/release/kinncj/maple-harness-dist?label=release&style=for-the-badge&labelColor=231A16&color=B23A1B&cacheSeconds=86400"></picture></a>
  <a href="https://github-release-stats.ghostbyte.dev/kinncj/maple-harness-dist"><picture><source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/github/downloads/kinncj/maple-harness-dist/total?label=downloads&style=for-the-badge&labelColor=43362F&color=E4572E&cacheSeconds=86400"><img alt="Total downloads" src="https://img.shields.io/github/downloads/kinncj/maple-harness-dist/total?label=downloads&style=for-the-badge&labelColor=231A16&color=B23A1B&cacheSeconds=86400"></picture></a>
  <a href="https://github.com/kinncj/maple-harness-dist/releases/latest"><picture><source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/github/downloads/kinncj/maple-harness-dist/latest/total?label=latest%20release&style=for-the-badge&labelColor=43362F&color=E4572E&cacheSeconds=86400"><img alt="Downloads of the latest release" src="https://img.shields.io/github/downloads/kinncj/maple-harness-dist/latest/total?label=latest%20release&style=for-the-badge&labelColor=231A16&color=B23A1B&cacheSeconds=86400"></picture></a>
  <a href="https://hub.docker.com/r/kinncj/maple-harness"><picture><source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/docker/pulls/kinncj/maple-harness?label=docker%20pulls&style=for-the-badge&labelColor=43362F&color=E4572E&cacheSeconds=86400"><img alt="Docker pulls" src="https://img.shields.io/docker/pulls/kinncj/maple-harness?label=docker%20pulls&style=for-the-badge&labelColor=231A16&color=B23A1B&cacheSeconds=86400"></picture></a>
  <a href="https://github.com/sponsors/kinncj" title="Sponsor Maple Harness on GitHub"><picture><source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/github/sponsors/kinncj?label=sponsors&style=for-the-badge&labelColor=43362F&color=E4572E&cacheSeconds=86400"><img alt="GitHub Sponsors" src="https://img.shields.io/github/sponsors/kinncj?label=sponsors&style=for-the-badge&labelColor=231A16&color=B23A1B&cacheSeconds=86400"></picture></a>
</p>

<!-- This file is the template for the README of the public binaries repository,
     kinncj/maple-harness-dist. The release workflow renders v4.1.5 and pushes it. -->

Pre-built binaries of **Maple Harness**, the harness that gets shit done: tested, verified, shipped. A terminal coding agent for the models you actually use, cloud or
local, all behind one local proxy that holds your sign-ins: Amazon Bedrock, your company's gateway, Claude,
GitHub Copilot (Copilot Fusion included), Azure, Google Vertex AI, Gemini, OpenRouter and any OpenAI-compatible
provider, and local models such as Qwen on vLLM, llama.cpp, Ollama or Lemonade. It proves its work, shows where
your tokens go, keeps going when an account runs out, and comes with a web page for driving a session from your
phone. Bring your own models; Maple brings the toque.

This repository holds **binaries and installers only**, plus the built website. It has no source code, no issue
tracker and no build; releases are published to it automatically. The latest is **v4.1.5**.

**Website and documentation: <https://kinncj.github.io/maple-harness-dist/>**  ·  **Downloads: [latest release](https://github.com/kinncj/maple-harness-dist/releases/latest)**

## Contents

- [Install](#install)
- [Sign in and connect models](#sign-in-and-connect-models)
- [Update](#update)
- [Licence](#licence)
- [Support](#support)

## Install

```sh
# macOS and Linux
curl -fsSL https://raw.githubusercontent.com/kinncj/maple-harness-dist/main/install.sh | bash
```

```powershell
# Windows
irm https://raw.githubusercontent.com/kinncj/maple-harness-dist/main/install.ps1 | iex
```

No account or token is needed. The installer detects your platform, downloads the programs, checks each one
against the release's `SHA256SUMS`, and refuses to install if a file is missing or does not match. It installs
to `/usr/local/bin`; change that with `--install-location DIR`, and choose a release with
`MAPLEHARNESS_VERSION=vX.Y.Z`. To read the installer before running it, open `install.sh` in this repository.

Platforms: macOS (Apple silicon and Intel), Linux (amd64, arm64), Windows (amd64).
[Full install guide](https://kinncj.github.io/maple-harness-dist/docs/install.html).

## Sign in and connect models

Start the proxy, open its setup page and connect your models under **Providers**: sign in to an account, add
your company's gateway, or add a model server. Or from a terminal:

```sh
maple-proxy serve                            # then open http://127.0.0.1:11539
maple-harness auth login claude              # an Anthropic API key
maple-harness auth login github-copilot      # a browser sign-in
maple-harness                                # start the agent in your project
```

- [Install and first run](https://kinncj.github.io/maple-harness-dist/docs/guide-install.html), then [your first session](https://kinncj.github.io/maple-harness-dist/docs/guide-first-session.html)
- [Amazon Bedrock](https://kinncj.github.io/maple-harness-dist/docs/bedrock.html)
- [Your company's gateway](https://kinncj.github.io/maple-harness-dist/docs/company-gateway.html)
- [Signing in to Claude, GitHub Copilot and other accounts](https://kinncj.github.io/maple-harness-dist/docs/sign-in.html)
- [Connecting vLLM, llama.cpp, Ollama, LM Studio or any OpenAI-compatible server](https://kinncj.github.io/maple-harness-dist/docs/endpoints.html)
- [Running local models well](https://kinncj.github.io/maple-harness-dist/docs/guide-local-models.html)
- [Setting up the proxy](https://kinncj.github.io/maple-harness-dist/docs/proxy.html)
- [Controlling a session from your phone](https://kinncj.github.io/maple-harness-dist/docs/remote-control.html)

## Update

```sh
maple-harness update --check    # is there a newer release?
maple-harness update            # install it, verified against SHA256SUMS
maple-proxy update              # the proxy updates itself the same way
```

## Licence

Copyright © 2026 Kinn Coelho Juliao. All rights reserved.

- **Free for everyone to use**, personal and commercial alike, and you may redistribute the unmodified
  binaries with the licence text attached.
- **Closed source:** the programs and the source code belong to the author, and the source code is not
  licensed for reuse.
- **Provided as is, without warranty.** You are responsible for how you use it, including the costs of the
  model providers you connect.

The full terms are in [LICENSE](LICENSE), and a copy is attached to every release. The licences of the
third-party software inside the binaries are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Support

Write to Kinn Coelho Juliao <kinncj@gmail.com> — for help, for access, or to begin a commercial conversation.

Made with ❤️ by Kinn Coelho Juliao in Ottawa, eh — fuelled by double-doubles, bud. 🍁
