<div align="center">

# AgentTracker

**See what your coding agents are doing, and how much quota they have left, from the macOS menu bar.**

Claude Code · Codex · Antigravity

[![CI](https://github.com/Nickeilf/AgentTracker/actions/workflows/ci.yml/badge.svg)](https://github.com/Nickeilf/AgentTracker/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 5.10+](https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

English · [简体中文](README.zh-CN.md)

<img src="docs/images/screenshot.png" alt="AgentTracker popover: the Activity tab lists running threads per agent; the Quota tab shows 5-hour and weekly limits" width="900">

<sub>Screenshot rendered from built-in sample data (<code>make snapshot</code>).</sub>

</div>

---

When three agents are working in parallel, it's easy to lose track. Which one is waiting for your approval? Which one finished ten minutes ago? Are you about to hit the 5-hour limit halfway through a refactor?

AgentTracker is a small native menu bar app that answers those questions at a glance. It reads the files and commands each agent already provides on your Mac. There's no account, no server and no telemetry.

## Features

- **Live threads, one line each.** Every running conversation across Claude Code, Codex and Antigravity, grouped by agent, showing:
  - its status: running, waiting for you, or done;
  - what it is doing right now, such as *"Split token validation · Edit auth.ts"*;
  - how long it has been at it.
- **Waiting-for-you highlight.** A thread blocked on a permission prompt gets an amber row and a menu bar dot. Click **Review** to jump to the agent's app.
- **5-hour and weekly quotas** for all three agents in one table:
  - remaining percentage and reset time for each window;
  - a pace marker showing where you *should* be if you spread usage evenly;
  - a warning when you are on track to run out before the reset;
  - Antigravity's per-model-group limits (Gemini, Claude + GPT) shown separately.
- **A menu bar icon that says something.** Three bars, one per agent, whose height follows how many threads each one is running, plus the total count.
- **Notifications** when an agent starts waiting for you, or when any quota drops below 20%. Each can be switched off.
- **Light on resources.** Native SwiftUI with no dependencies. Logs are read incrementally from the end and cached until they change.

- **English and Simplified Chinese.** The app follows your macOS language; see [Language](#language) to override it.

## Supported agents

| Agent | Threads & live activity | 5-hour / weekly quota | "Waiting for you" |
|---|:---:|:---:|:---:|
| [Claude Code](https://docs.anthropic.com/en/docs/claude-code) (CLI and desktop app) | ✅ | ✅ | ✅ |
| [Codex](https://github.com/openai/codex) (CLI and desktop app) | ✅ | ✅ | ⚠️ partial |
| [Antigravity](https://antigravity.google) (IDE and `agy` CLI) | ✅ | ✅ per model group | ❌ |

## Requirements

- macOS 14 Sonoma or later, on Apple silicon or Intel.
- The command line tool of each agent you want quota for: `claude`, `codex` and/or `agy`. Each must be signed in. Activity tracking works from the agents' local files even without the CLI.
- To build from source: Xcode 15.3+ or the Swift 5.10+ toolchain.

You don't need all three agents. Any agent that isn't installed shows a short "not found" note in its quota cell, and its threads section stays empty.

## Install

### Option A: download a release

1. Download `AgentTracker-<version>.zip` from [Releases](https://github.com/Nickeilf/AgentTracker/releases) and unzip it.
2. Move `AgentTracker.app` to `/Applications` or `~/Applications`.
3. The app is ad-hoc signed, not notarized, so the first launch needs one extra step. Either right-click the app → **Open** → **Open**, or clear the quarantine flag:

   ```bash
   xattr -dr com.apple.quarantine /Applications/AgentTracker.app
   ```

### Option B: build from source

```bash
git clone https://github.com/Nickeilf/AgentTracker.git
cd AgentTracker
make install          # builds and copies AgentTracker.app to ~/Applications
open ~/Applications/AgentTracker.app
```

Other targets: `make app` (build only), `make run` (build and launch), `make test`, `make dump`, `make snapshot`. Use `scripts/build-app.sh --universal --zip` for a universal (arm64 + x86_64) zip.

### Start at login

Open **System Settings → General → Login Items & Extensions**, click **+** under *Open at Login*, and choose `AgentTracker.app`.

## Setup: connecting each agent

AgentTracker never asks for your passwords or API keys, and it doesn't read the agents' stored credentials. For quota it asks each agent's own CLI. For activity it reads the session files each agent already writes. The setup is mostly about making sure those CLIs are installed and signed in.

### 1. Make sure the CLIs can be found

Apps launched from Finder don't inherit your shell's `PATH`, so AgentTracker looks for `claude`, `codex` and `agy` in these folders, in order:

```
~/.local/bin   /opt/homebrew/bin   /usr/local/bin   ~/.npm-global/bin   ~/.bun/bin   /usr/bin
```

If a CLI lives somewhere else (for example under nvm or asdf), link it into one of those folders:

```bash
ln -s "$(command -v claude)" ~/.local/bin/claude
```

### 2. Claude Code

| | |
|---|---|
| **Threads** | Each running Claude Code process writes `~/.claude/sessions/<pid>.json` with its status (`busy` / `idle` / waiting). The current activity comes from the session transcript in `~/.claude/projects/<project>/<session>.jsonl`: the step in progress in its task list, plus the latest tool call (Bash commands use their own description). |
| **Quota** | `claude -p "/usage" --output-format json --no-session-persistence`. This runs locally, uses no tokens, and leaves no session behind. AgentTracker reads the *Current session* (5-hour) and *Current week (all models)* lines. |
| **You need** | The `claude` CLI, signed in with a Claude subscription. Check with `claude -p "/usage"`. API-key accounts have no 5-hour/weekly limits, so the quota cell stays empty. |

**Optional: status line feed.** If you mostly use Claude Code in a terminal, you can let it hand its rate limits to AgentTracker directly. Claude Code passes `rate_limits` to status line scripts, and [`scripts/claude-statusline.sh`](scripts/claude-statusline.sh) saves them to `~/.agenttracker/claude-usage.json`. That file is used whenever it is less than 10 minutes old. Add this to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "/path/to/AgentTracker/scripts/claude-statusline.sh"
  }
}
```

The script also prints a compact status line, for example `Opus · 5h 81% left · wk 89% left`. If you already have a status line, call the script from yours and pass the same stdin to it.

### 3. Codex

| | |
|---|---|
| **Threads** | Codex writes one log per thread under `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`. A thread is *running* between its `task_started` and `task_complete` events. Activity comes from its plan step plus the `title` Codex attaches to each tool call. Thread names come from `~/.codex/session_index.jsonl`. |
| **Quota** | `codex app-server`, JSON-RPC method `account/rateLimits/read`. It returns the primary (5-hour) and secondary (weekly) windows with exact reset times. |
| **You need** | The `codex` CLI, signed in with ChatGPT (`codex login`). Check with `make dump`. |

### 4. Antigravity

| | |
|---|---|
| **Threads** | The Antigravity app and the `agy` CLI each keep `conversation_summaries.db` (`~/.gemini/antigravity/` and `~/.gemini/antigravity-cli/`) with each conversation's title and run status. Activity comes from the readable thinking summary and latest tool call in `brain/<conversation>/.system_generated/logs/transcript.jsonl`. |
| **Quota** | `agy -p /usage --output-format json`. This is a local slash command and uses no tokens. Each model group (Gemini; Claude + GPT) has its own 5-hour and weekly limit, and AgentTracker shows both. A window you haven't used this period shows as *Unused*. |
| **You need** | The `agy` CLI ([install guide](https://antigravity.google)), signed in. Check with `agy -p /usage`. |

### 5. Verify everything

```bash
make dump
```

This prints exactly what the app sees, without opening the UI:

```
[CC] Running  Refactor auth middleware  —  Split token validation · Edit auth.ts  (12m)

Claude Code quota
    5h: 81% left, resets in 4h18m  weekly: 89% left, resets Mon 20:00
Codex quota
  Plus plan  5h: 100% left, resets in 3h08m  weekly: 76% left, resets Wed 09:01
Antigravity quota
  Gemini models  5h: 99% left, resets in 4h35m  weekly: 99% left, resets Fri 15:30
  Claude and GPT models  5h: Unused  weekly: Unused
```

An error line under an agent tells you what to fix, for example `error: agy command not found`.

## Using it

### The menu bar icon

| Icon | Meaning |
|---|---|
| three short grey bars | Nothing is running |
| bars + **4** | 4 threads running; each bar's height follows that agent's thread count (Claude Code, Codex, Antigravity, left to right) |
| bars + **5** + amber dot | At least one agent is waiting for you |

### Activity tab

- **Quota strip** at the top: the 5-hour and weekly remaining share for each agent. For Antigravity it shows the tighter of its two model groups. Numbers turn red below 20%.
- **Thread list** grouped by agent. Each row shows status dot, title, current activity, status and elapsed time. Hover a row for the full text and working directory.
- **Click a row** to bring that agent's desktop app to the front. Rows waiting for you are highlighted, with a **Review** button.
- Finished threads stay for 30 minutes, then drop off.

### Quota tab

One row per agent, or per model group for Antigravity:
- the remaining percentage and a bar for each window;
- the reset time, as a countdown when under 24 hours, otherwise weekday and time;
- the **white pace marker**, which shows how much *would* be left now if you used the window evenly. A bar ending left of the marker means you are using quota faster than the window allows. The note then turns amber (*fast*) or red (*runs out*, meaning it will run out before the reset).
- A window you haven't touched this period shows as *Unused*.

### Settings (gear menu)

- **Refresh now**
- **Notify when an agent is waiting for you**
- **Notify when a quota drops below 20%**
- **Quit AgentTracker**

Threads refresh every 5 seconds and quotas every 2 minutes.

### Language

AgentTracker is available in English and Simplified Chinese and follows the language order in **System Settings → General → Language & Region**. To use a different language for AgentTracker only, add it under **Applications** on that page, or run:

```bash
defaults write io.github.nickeilf.agenttracker AppleLanguages -array zh-Hans   # or en
```

Then quit and reopen the app. Translations live in `Resources/<language>.lproj/Localizable.strings`. New languages are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md#translations).

## Privacy

- **Local only.** AgentTracker reads files in your home folder and runs the agents' own CLIs. It makes no network requests of its own. Any network traffic comes from `claude`, `codex` and `agy` checking usage with their own providers, exactly as when you run `/usage` yourself.
- **No credentials.** It never reads tokens, the Keychain or API keys.
- **No telemetry.** Nothing is collected or sent anywhere.
- **Read-only.** It never writes to the agents' files. The only file it may create is `~/.agenttracker/claude-usage.json`, and only if you enable the optional status line script.

## Troubleshooting

<details>
<summary><b>A quota cell shows "… command not found"</b></summary>

The CLI isn't in any of the folders listed in [step 1](#1-make-sure-the-clis-can-be-found). Symlink it into `~/.local/bin`.
</details>

<details>
<summary><b>Claude Code quota is empty or shows an error</b></summary>

Run `claude -p "/usage"` in a terminal. If it asks you to log in, run `claude` once and sign in. If the text no longer contains `Current session:` / `Current week`, Claude Code changed its output format, so please [open an issue](https://github.com/Nickeilf/AgentTracker/issues/new?template=bug_report.yml) with the output (remove anything personal).
</details>

<details>
<summary><b>A thread I know is running doesn't appear</b></summary>

- **Claude Code**: only live processes are shown. Check that `~/.claude/sessions/` contains a `<pid>.json` for it.
- **Codex**: only logs modified in the last 6 hours, from today's and yesterday's folders, are scanned.
- **Antigravity**: the conversation must be in `conversation_summaries.db`. Brand-new conversations may take a few seconds to appear.

Run `make dump` to see what is detected.
</details>

<details>
<summary><b>macOS says the app is damaged or can't be opened</b></summary>

That's Gatekeeper reacting to an unnotarized download. Run `xattr -dr com.apple.quarantine /path/to/AgentTracker.app`, or build from source.
</details>

<details>
<summary><b>No notifications</b></summary>

Allow them in **System Settings → Notifications → AgentTracker**, and check both toggles in the gear menu.
</details>

## How it works

```
Sources/AgentTracker/
├── AgentTrackerApp.swift   MenuBarExtra, menu bar icon, --dump / --snapshot entry points
├── Store.swift             Refresh timers, sorting, notifications
├── ThreadReaders.swift     Claude Code / Codex / Antigravity thread + activity parsers
├── QuotaProviders.swift    Codex (app-server) and Antigravity (agy /usage) quotas
├── ClaudeQuota.swift       Claude Code quota (claude /usage, optional status line cache)
├── Views.swift             Popover UI
├── Snapshot.swift          Sample data and README image rendering
├── Localization.swift      L.t / L.f lookups; English text is the key
├── Models.swift            Agents, threads, quota windows
└── Util.swift              Process runner, log tailing, read-only SQLite, formatting
```

All agent formats used here are **undocumented local formats** that can change with any agent update. Each parser is defensive, so a format change degrades to an empty field rather than a crash. Parsers are covered by unit tests in `Tests/`.

## Roadmap

- [x] English UI, with Simplified Chinese
- [ ] More languages
- [ ] "Waiting for you" for Antigravity, and verified approval events for the Codex desktop app
- [ ] Click a thread to open that exact conversation or terminal, not just the app
- [ ] Notarized builds and a Homebrew cask
- [ ] Optional quota history sparkline
- [ ] More agents (Gemini CLI, Cursor, Aider…), contributions welcome

## Contributing

Bug reports, format-change reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). If an agent update breaks a parser, an issue with a redacted sample of the new format is the most useful thing you can send.

## License

[MIT](LICENSE)

AgentTracker is an independent project. It is not affiliated with, endorsed by, or sponsored by Anthropic, OpenAI or Google. Claude, Codex and Antigravity are trademarks of their respective owners.
