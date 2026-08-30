# Codex Kickoff

[English](README.md) | [简体中文](README.zh-CN.md)

Codex Kickoff is an unofficial native macOS menu bar utility that monitors the usage windows available to your Codex account and automatically starts each refreshed window with a minimal request.

## Features

- Shows the current 5-hour and weekly limits when both are available for the active plan.
- Listens for regular resets and official manual resets.
- Checks hourly and again at each known reset timestamp.
- Starts a refreshed window with one ephemeral, read-only `codex exec` request.
- Coalesces simultaneous resets and persists idempotency tokens to avoid duplicate requests.
- Uses a compact menu bar interface that follows the macOS light or dark appearance.
- Runs as an `LSUIElement` app with no Dock icon or ordinary window.

## Requirements

- macOS 14 or later on Apple silicon.
- ChatGPT desktop with Codex signed in, or another working Codex CLI installation.

Codex Kickoff prefers the Codex executable bundled with ChatGPT desktop. Set `CODEX_KICKOFF_CODEX_PATH` to override binary discovery.

## Build and run

```bash
swift test
zsh scripts/package-app.sh
open "build/Codex Kickoff.app"
```

## Build the DMG

```bash
zsh scripts/build-release.sh
```

The output is `dist/Codex-Kickoff-0.4.2-arm64.dmg`. Open it and drag **Codex Kickoff** into Applications. Local builds use an ad-hoc signature and are not Apple-notarized.

## Read-only probe

Inspect the account windows without sending `hello`:

```bash
swift run CodexKickoffProbe
```

## How it works

Codex Kickoff reads `account/rateLimits/read` from the local Codex App Server and listens for `account/rateLimits/updated`. When a known window resets, it invokes an ephemeral, read-only Codex turn and records the reset token locally so the same window is handled once.

This project is not affiliated with or endorsed by OpenAI.
