<div align="center">

<img src="docs/images/logo.png" alt="Tidewatch logo" width="128">

# Tidewatch

### Your coding agents, at a glance.

**Claude Code · Codex · Antigravity · Grok** in one menu bar app.<br>
See what each agent is working on, which one needs you, and how much 5-hour and weekly quota is left.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white)
![No dependencies](https://img.shields.io/badge/dependencies-0-2ea44f)
![Local only](https://img.shields.io/badge/telemetry-none-2ea44f)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

**English** · [简体中文](README.zh-CN.md)

<picture><source media="(prefers-color-scheme: light)" srcset="docs/images/screenshot-light.png"><img src="docs/images/screenshot.png" alt="Tidewatch: the Activity tab lists live threads per agent, the Quota tab shows 5-hour and weekly limits" width="920"></picture>

</div>

## 📑 Contents

- [Why](#-why)
- [Features](#-features)
- [Supported agents](#-supported-agents)
- [Install](#-install)
- [Connect your agents](#-connect-your-agents)
- [Usage](#-usage)
- [Privacy](#-privacy)
- [Troubleshooting](#-troubleshooting)
- [Roadmap](#%EF%B8%8F-roadmap)
- [Contributing](#-contributing)

## 💡 Why

Running three agents in parallel is great until you lose track of them. Is one stuck on a permission prompt? Did one finish ten minutes ago? Are you about to hit the 5-hour limit halfway through a refactor?

Tidewatch answers all of that from the menu bar. It has no account, no server and no telemetry. It only reads what the agents already write on your Mac.

## ✨ Features

- 🧵 **Live threads.** Every running conversation, one line each, with status, current step and elapsed time.
- 🟡 **"Needs you" alerts.** Notifications that say exactly what's being asked, such as *"Claude Code needs your approval: Run `npm test`"* or the agent's question. Click one to jump to that conversation.
- 📊 **5-hour and weekly quotas** for all three agents in one table.
- ⏱️ **A pace marker** shows whether you'll run out before the reset.
- 📈 **Usage history.** How much of every 5-hour window and every week you actually used, so you know whether you're leaving quota on the table, plus tokens used per day.
- 📍 **A menu bar icon that means something.** One bar per agent in its logo's colour, height = active threads.
- 🌗 **Light and dark**, following your macOS appearance or set by hand. The menu bar icon follows the menu bar itself.
- 🌏 **English and 简体中文**, following your macOS language.
- 🪶 **Tiny.** Native SwiftUI with zero dependencies; reads logs incrementally.

## 🤖 Supported agents

| Agent | Live threads | 5h / weekly quota | "Needs you" | Tokens per day |
|---|:---:|:---:|:---:|:---:|
| **Claude Code** (CLI and desktop) | ✅ | ✅ | ✅ | ✅ |
| **Codex** (CLI and desktop) | ✅ | ✅ | ✅ | ✅ |
| **Antigravity** (IDE and `agy`) | ✅ | ✅ per model group | ✅ | ✅ |
| **Grok** (Grok Build, Grok Bot and `grok`) | — | ✅ weekly only | — | — |

You don't need all four. Agents that aren't installed are simply skipped.

## 📦 Install

**Requirements:** macOS 14 Sonoma or later, on Apple silicon or Intel.

### Download

1. Get `Tidewatch-<version>.zip` from [**Releases**](../../releases/latest) and move `Tidewatch.app` to `/Applications`.
2. The app isn't notarized yet, so clear the download flag once:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Tidewatch.app
   ```

3. Open it. The icon appears in your menu bar.

### Build from source

Building needs Xcode 15.3+ or the Swift 5.10+ toolchain.

```bash
git clone https://github.com/Nickeilf/Tidewatch.git && cd Tidewatch
make install    # builds and copies Tidewatch.app to ~/Applications
```

> [!TIP]
> To start it at login, open **System Settings → General → Login Items** and add Tidewatch under *Open at Login*.

## 🔌 Connect your agents

Tidewatch doesn't ask for keys or passwords, and it never reads stored credentials. Live threads come straight from each agent's local files. **For quota, the agent's own CLI must be installed and signed in:**

| Agent | Install and sign in | Quick check |
|---|---|---|
| Claude Code | `claude` with a Claude subscription | `claude -p "/usage"` |
| Codex | `codex`, then `codex login` with ChatGPT | `codex login status` |
| Antigravity | `agy` ([install](https://antigravity.google)) | `agy -p /usage` |
| Grok | `grok`, then `grok login` with the account you use in Grok Build and Grok Bot | `grok usage` |

Then confirm what Tidewatch sees:

```bash
make dump      # prints detected threads, quotas and token totals, no UI
```

> [!IMPORTANT]
> Apps opened from Finder don't use your shell's `PATH`. Tidewatch looks for the CLIs in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, `~/.npm-global/bin`, `~/.bun/bin` and `/usr/bin`. If yours lives elsewhere (for example under nvm), link it:
>
> ```bash
> ln -s "$(command -v claude)" ~/.local/bin/claude
> ```

<details>
<summary><b>How each agent is read</b></summary>

<br>

| | Threads and activity | Quota |
|---|---|---|
| **Claude Code** | Status from `~/.claude/sessions/<pid>.json`. Activity comes from the session transcript in `~/.claude/projects/`: the step in progress plus the latest tool call. **Needs you:** the session status says `waiting`; the request is the tool call that has no result yet. | `claude -p /usage`. Local, uses no tokens, leaves no session behind. |
| **Codex** | Rollout logs in `~/.codex/sessions/`, from `task_started` to `task_complete`. Activity comes from the plan step plus each tool call's title. **Needs you:** a call asking for `require_escalated` permissions that has no output yet, when you review approvals. | `codex app-server` → `account/rateLimits/read` |
| **Antigravity** | `conversation_summaries.db` in `~/.gemini/antigravity*/`. Activity comes from the thinking summaries in `brain/<id>/…/transcript.jsonl`. **Needs you:** a step in `conversations/<id>.db` with the waiting status. | `agy -p /usage`. Local, uses no tokens. |
| **Grok** | Not read yet. | `grok usage --json`. Grok Build, Grok Bot and `grok` share one weekly limit, so this covers all three. |

**Tokens** come from the same logs: `message.usage` in Claude Code transcripts (each reply counted once), `token_count` events in Codex rollouts, and the per-step counts in Antigravity's `transcript.jsonl`.

These are undocumented local formats, so any agent update can change them. Parsers fail soft: a changed format leaves a field empty rather than crashing the app.

</details>

<details>
<summary><b>Optional: feed Claude Code's status line</b></summary>

<br>

If you use Claude Code in a terminal, it can pass its rate limits to Tidewatch on every status line refresh. Add this to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "/path/to/Tidewatch/scripts/claude-statusline.sh"
  }
}
```

The script saves the limits to `~/.tidewatch/claude-usage.json`, which the app prefers while it is less than 10 minutes old. It also prints a status line like `Opus · 5h 81% left · wk 89% left`.

</details>

## 🚀 Usage

<p align="center"><img src="docs/images/menubar.png" alt="Menu bar icon: idle, only Codex running, 4 threads running, and 5 running with one waiting; on light and dark menu bars" width="560"></p>

| Menu bar icon | Meaning |
|---|---|
| dots | Nothing running. Grey on a light menu bar, whitish on a dark one |
| bars + `4` | 4 threads running. One bar per agent, in its logo's colour (Claude Code orange, Codex black or white, Antigravity blue); taller means more threads |
| bars + `5` + 🟡 | An agent is waiting for you |

**Activity tab.** The quota strip sits on top, with live threads grouped by agent below. Each agent is marked with its own app icon, taken from the app installed on your Mac; if the app isn't installed, a coloured box with its initials is shown instead (as in the screenshots).
- Click a row to open that conversation in the agent's app. Claude Code sessions open in the Claude app; one running in a terminal is imported into the app first (`claude://resume`). Every Codex thread opens in the Codex app, including ones started with the `codex` CLI; while that CLI is still running the thread, its terminal comes forward instead. Antigravity has no link to one conversation, so it brings the app forward. To go to the terminal instead, set **Settings → Open terminal sessions in → Terminal tab**: Claude Code and `agy` sessions then select their tab in Terminal or iTerm2 (macOS asks once to let Tidewatch control them), or bring forward the app they run in. Hover a row to see the full text.
- Finished threads fold into a **Done** row at the bottom. Click it to expand; it stays open until you collapse it. They drop off after 30 minutes.

**Quota tab.** Remaining share and reset time for each window.
- Antigravity has separate limits for Gemini and for Claude and GPT models. Only the Gemini row shows until you use the other group; then each row gets a small tag (*Gemini*, *Claude · GPT*).
- Grok has one weekly limit and no 5-hour window. Its row only shows if `grok` or Grok Bot is installed.
- The marker line shows where you'd be at an even pace.
- A bar left of the marker means you're burning fast. The note then turns amber (*fast*) or red (*runs out* before the reset).

**Stats tab.** Switch between **Quota use** and **Tokens** at the top left. Both views have the same size, so switching doesn't move the popover.

*Quota use* puts each 5-hour window you used on a timeline of the last 14 days, today on the right. Both Stats charts share this axis, with faint lines at midnight, so a day sits in the same place in each. A bar sits where its window started, and its height is that window's peak use. Idle time shows as a gap, and bars move left a day at a time.
- Below the bars: how many windows you used, their average use, and how many you maxed out. Hover a bar to see its time and peak use there instead.
- On the right: this week's usage so far and last week's total.
- Codex history is rebuilt from its own logs, so it fills in at once. Claude Code, Antigravity and Grok history builds up from the moment Tidewatch starts running.

<p align="center"><picture><source media="(prefers-color-scheme: light)" srcset="docs/images/stats-light.png"><img src="docs/images/stats.png" alt="Stats tab: bars for each 5-hour window and weekly totals per agent" width="560"></picture></p>

*Tokens* shows how many tokens each agent used in each 5-hour window over the last 14 days, counted from its own logs on this Mac. A window opens with the first call after the last one closed, the way a quota window does.
- The bars are drawn like the Quota use bars: same axis, same width, each where its window started. The faded bar is that window's total, and the solid part inside it is cache reads. The closer the solid part is to the top, the better the cache is working.
- Below the bars: the cache hit rate (cache reads ÷ all prompt tokens) and the daily average over the last 7 days. Hover a bar to see when that window started, its total and the share served from cache there instead.
- On the right: the total for the last 7 days and the change from the 7 before.
- Use on other machines or on the web isn't counted.

<p align="center"><picture><source media="(prefers-color-scheme: light)" srcset="docs/images/tokens-light.png"><img src="docs/images/tokens.png" alt="Stats tab, Tokens view: token bars for each 5-hour window over the last 14 days and the 7-day total per agent" width="560"></picture></p>

**⚙️ menu.** Refresh, toggle each notification type, choose the appearance (match system, light or dark), or quit. Threads refresh every 5 s, quotas every 2 min and token counts every 5 min.

**🌏 Language.** Tidewatch follows macOS. To pick a language for this app only:

```bash
defaults write app.tidewatch.Tidewatch AppleLanguages -array zh-Hans   # or en
```

## 🔒 Privacy

- 🏠 **Local only.** It reads files in your home folder and runs the agents' own CLIs. Tidewatch itself makes no network requests.
- 🔑 **No credentials.** Tokens, the Keychain and API keys are never touched.
- 📵 **No telemetry.** Nothing is collected.
- 👀 **Read-only.** It never writes to an agent's files. Token counts are read from the agents' logs and kept in memory. Its own usage history is a small file at `~/.tidewatch/history.json` (set `TIDEWATCH_HOME` to keep it elsewhere).

## 🧰 Troubleshooting

<details>
<summary><b>"… command not found" in a quota cell</b></summary>

The CLI isn't in one of the folders Tidewatch searches. Symlink it into `~/.local/bin` (see [Connect your agents](#-connect-your-agents)).
</details>

<details>
<summary><b>Claude Code quota is empty</b></summary>

If it says you're signed out, run `claude auth login`. The Claude desktop app has its own login, so it can keep working while the `claude` command is signed out. Otherwise run `claude -p "/usage"` to see what it returns. API-key accounts have no 5-hour or weekly limits. If the output format has changed, please [open an issue](../../issues/new?template=bug_report.yml).
</details>

<details>
<summary><b>A running thread doesn't show up</b></summary>

Run `make dump` to see what's detected.
- **Claude Code:** only live processes are shown.
- **Codex:** only logs from the last 6 hours are scanned.
- **Antigravity:** new conversations take a few seconds to appear.
</details>

<details>
<summary><b>"App is damaged and can't be opened"</b></summary>

That's Gatekeeper reacting to an unnotarized download. Run the `xattr` command from [Install](#-install), or build from source.
</details>

## 🗺️ Roadmap

- [x] English and Simplified Chinese UI
- [x] Usage history and stats
- [x] Tokens per day with cache hit rate
- [x] Light and dark mode
- [x] "Needs you" for all three agents
- [x] Click a thread to open that exact conversation (Claude and Codex apps, terminal tabs)
- [ ] Open Antigravity conversations directly
- [ ] Notarized build and Homebrew cask
- [x] Grok's weekly limit
- [ ] Live threads for Grok Build and Grok Bot
- [ ] More agents: Gemini CLI, Aider…

## 🤝 Contributing

Issues and PRs are welcome. When an agent update breaks a parser, a **redacted** sample of the new format is the most helpful thing you can send.

```bash
make test       # unit tests
make run        # build and launch
make snapshot   # re-render screenshots from sample data
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the project layout, how to add an agent or a language, and the design rules.

## 📄 License

[MIT](LICENSE). Tidewatch is an independent project. It is not affiliated with Anthropic, OpenAI or Google.

<div align="center">
<br>
<sub>If Tidewatch saves you a context switch, a ⭐ helps others find it.</sub>
</div>
