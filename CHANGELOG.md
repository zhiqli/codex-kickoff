# Changelog

## 0.4.5 - 2026-09-02

### Fixes

- Keep reset events pending until the monitored window reports visible usage instead of accepting a completed request alone.
- Retry low-usage kickoff requests with persisted attempt counts and a six-attempt safety limit.
- Pin automatic kickoff requests to `gpt-5.6-sol`, matching the monitored Codex quota bucket.
- Recognize a window activated by another Codex client without sending a duplicate request.

## 0.4.4 - 2026-09-01

### Fixes

- Require a completed non-interactive Codex turn with positive token usage before recording a successful kickoff.
- Verify the refreshed quota window with two account reads while avoiding duplicate hello requests when verification is delayed.
- Remove inherited development sandbox and API-key variables from the background request so it uses the signed-in ChatGPT account.

## 0.4.3 - 2026-08-31

### Fixes

- Reconnect and check missed resets after system wake or network recovery.
- Bound account RPC and hello subprocess waits; handle server exit, EOF, and cancellation.
- Retry failures even after a failed startup, keeping pending reset events until successful delivery.
- Read account state after successful hello without recursively blocking on the refresh flag.
- Avoid cancelling a reset task while it is processing a request, and avoid rapid polling of expired timestamps.
- Persist diagnostic logs and the last successful check time; show the last hello and recent errors in the menu.
- Use XCTest so the full test suite runs with the project's Swift 5.9 toolchain.

## 0.4.2 - 2026-08-29

### Features

- Monitor Codex 5-hour and weekly usage windows from the macOS menu bar.
- Detect scheduled and official manual resets and automatically start refreshed windows.
- Follow the system light or dark appearance with a compact native interface.
- Package an original application icon and a signed, installable arm64 DMG.

### Fixes

- Remove the optional automation toggle so monitoring is always active while the app runs.
- Replace the menu bar percentage label with a monochrome template icon.
- Remove the development preview target that created an ordinary Dock window.
