# Codex Kickoff

[English](README.md) | [简体中文](README.zh-CN.md)

Codex Kickoff is an unofficial native macOS menu bar utility that monitors the usage windows available to your Codex account and automatically starts each refreshed window with a minimal request.

## Features

- Shows the current 5-hour and weekly limits when both are available for the active plan.
- Listens for regular resets and official manual resets.
- Checks hourly and again at each known reset timestamp.
- Reconnects and catches up after system wake or network recovery; retries failed operations automatically.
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

The output is `dist/Codex-Kickoff-0.4.4-arm64.dmg`. Quit the old version before installing, then drag **Codex Kickoff** into Applications and launch it there. Local builds use an ad-hoc signature and are not Apple-notarized.

## Sleep, recovery, and diagnostics

The app cannot guarantee scheduled requests while the Mac is asleep. For overnight on-time execution, the Mac must remain awake and connected to the internet; the display may turn off. The app does not change your power settings or keep the Mac awake automatically.

On wake or network recovery, the app reconnects and checks for missed resets. Account requests time out after 30 seconds and hello requests after 120 seconds. Failed automatic operations retry after 10, 30, 60, then 300 seconds (remaining at five-minute intervals). Pending reset events survive app restarts; confirmed successes are not sent again for the same reset token. A timed-out request may already have reached the server, so retries cannot guarantee exactly-once delivery.

Local diagnostics are written to `~/Library/Logs/CodexKickoff/monitor.log`, with one rotated previous file (approximately 1 MB each). They record checks, wake events, retries and successful sends, but no prompts, responses or credentials. The menu shows the last successful send and recent errors. Keep the application running to receive wake notifications.

## Read-only probe

Inspect the account windows without sending `hello`:

```bash
swift run CodexKickoffProbe
```

## How it works

Codex Kickoff reads `account/rateLimits/read` from the local Codex App Server and listens for `account/rateLimits/updated`. When a known window resets, it invokes an ephemeral, read-only Codex turn and records the reset token locally so the same window is handled once.

This project is not affiliated with or endorsed by OpenAI.
