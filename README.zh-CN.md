# Codex Kickoff

[English](README.md) | [简体中文](README.zh-CN.md)

Codex Kickoff 是一款非官方的 macOS 原生菜单栏工具。它会监控 Codex 账户的可用额度周期，并在每个额度周期刷新后自动发送一个最小请求，让新周期立即开始计时。

## 功能

- 当当前套餐同时提供 5 小时和每周额度时，显示这两项额度的使用情况。
- 监听常规额度重置和官方手动重置。
- 每小时检查一次，并在已知的额度重置时间再次检查。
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

构建产物为 `dist/Codex-Kickoff-0.4.2-arm64.dmg`。打开该文件后，将 **Codex Kickoff** 拖入“应用程序”文件夹即可安装。本地构建使用临时签名，未经 Apple 公证。

## 只读探测

如需查看账户额度周期而不发送 `hello`，可运行：

```bash
swift run CodexKickoffProbe
```

## 工作原理

Codex Kickoff 通过本地 Codex App Server 读取 `account/rateLimits/read`，并监听 `account/rateLimits/updated`。当已知额度周期刷新时，它会调用一次临时、只读的 Codex 请求，并在本地记录本次重置令牌，确保同一周期只处理一次。

本项目与 OpenAI 无关联，也未获得 OpenAI 的认可或背书。
