# Codex Kickoff

[English](README.md) | [简体中文](README.zh-CN.md)

Codex Kickoff 是一款非官方的 macOS 原生菜单栏工具。它会监控 Codex 账户的可用额度周期，并在每个额度周期刷新后自动发送一个最小请求，让新周期立即开始计时。

## 功能

- 当当前套餐同时提供 5 小时和每周额度时，显示这两项额度的使用情况。
- 监听常规额度重置和官方手动重置。
- 每小时检查一次，并在已知的额度重置时间再次检查。
- 电脑唤醒或网络恢复后重新连接并补查，操作失败时自动重试。
- 额度周期刷新后，通过一次临时、只读的 `codex exec` 请求启动新周期。
- 合并同时发生的重置事件，并持久化幂等令牌，避免重复发送请求。
- 提供简洁的菜单栏界面，自动适配 macOS 浅色或深色外观。
- 以 `LSUIElement` 应用方式运行，不显示 Dock 图标或普通窗口。

## 系统要求

- 搭载 Apple 芯片的 Mac，运行 macOS 14 或更高版本。
- 已登录 Codex 的 ChatGPT 桌面版，或其他可正常使用的 Codex CLI 安装。

Codex Kickoff 会优先使用 ChatGPT 桌面版内置的 Codex 可执行文件。你也可以设置 `CODEX_KICKOFF_CODEX_PATH` 来指定其他路径。

## 构建并运行

```bash
swift test
zsh scripts/package-app.sh
open "build/Codex Kickoff.app"
```

## 构建 DMG

```bash
zsh scripts/build-release.sh
```

构建产物为 `dist/Codex-Kickoff-0.4.5-arm64.dmg`。更新前请先退出旧版，再将 **Codex Kickoff** 拖入“应用程序”文件夹，并从该文件夹启动。本地构建使用临时签名，未经 Apple 公证。

## 休眠、恢复与诊断

电脑真正休眠时，程序无法保证按时发送请求。若要整夜准时执行，需要保持电脑唤醒并联网，屏幕可以关闭。程序不会自动修改电源设置，也不会自动阻止电脑休眠。

电脑唤醒或网络恢复后，程序会重新连接并检查错过的额度重置。额度查询超时为 30 秒，发送请求超时为 120 秒。自动操作失败后，依次等待 10 秒、30 秒、60 秒、300 秒重试，之后保持每 5 分钟重试。未完成的重置事件会保留到程序重启后继续处理；同一重置令牌已确认成功的请求不会重复发送。超时请求可能已经到达服务器，因此无法保证超时重试绝对不产生重复请求。

本地诊断日志位于 `~/Library/Logs/CodexKickoff/monitor.log`，并保留一份轮转日志（每份约 1 MB）。日志记录检查、唤醒、重试和成功发送的时间，不记录提示词、回复或凭据。菜单中可查看最近成功发送时间和错误。程序需要保持运行才能接收唤醒通知。

## 只读探测

如需查看账户额度周期而不发送 `hello`，可运行：

```bash
swift run CodexKickoffProbe
```

## 工作原理

Codex Kickoff 通过本地 Codex App Server 读取 `account/rateLimits/read`，并监听 `account/rateLimits/updated`。当已知额度周期刷新时，它会调用一次临时、只读的 Codex 请求，并在本地记录本次重置令牌，确保同一周期只处理一次。

本项目与 OpenAI 无关联，也未获得 OpenAI 的认可或背书。
