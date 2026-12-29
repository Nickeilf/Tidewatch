# Changelog

All notable changes to this project are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.19.2] - 2026-12-29

### Fixed
- Claude Code's quota shows again with `claude` 2.1.358, which added the elapsed time to its usage lines. Extra parts in those lines are now skipped.
- The Activity strip says "No data" when a quota can't be read, instead of a cut-off message. The Quota tab still gives the reason.

## [0.19.1] - 2026-12-25

### Fixed
- Old quota numbers no longer stay up when an agent can't be read. If `claude` is signed out, Tidewatch says so and shows the command to run. After any other failure, the last numbers go after 15 minutes, or as soon as one of their windows resets.

## [0.19.0] - 2026-12-22

### Added
- Grok's weekly limit in the Quota tab, the Activity strip and Stats. Grok Build, Grok Bot and the `grok` command share it, and Tidewatch reads it with `grok usage --json`. The row only appears if `grok` or Grok Bot is installed. Grok's threads and tokens aren't read yet.

## [0.18.0] - 2026-12-06

### Changed
- Stats → Tokens shows one thin bar per 5-hour window instead of one per day, drawn like the Quota use bars on the same axis. A window opens with the first call after the last one closed. Hover a bar to see when it started, its tokens and the share served from cache.
- Both Stats hovers write the day as a short date (11/30) so the whole line fits.

## [0.17.2] - 2026-12-03

### Fixed
- A long Codex turn no longer disappears from the list while it runs. The Codex desktop app logs every step at length, so the turn's start fell out of the part of the log Tidewatch reads; Tidewatch now finds it further back.

## [0.17.1] - 2026-12-01

### Changed
- Stats: Quota use and Tokens share one 14-day axis, from midnight 13 days ago to tonight, with the same midnight lines. Each token bar fills its day, so a day sits in the same place in both charts.

## [0.17.0] - 2026-12-01

### Changed
- Stats → Quota use draws the 5-hour windows on a timeline of the last 14 days, matching the Tokens chart: each bar sits where its window started, as wide as a token bar, idle time shows as a gap, and bars move left as time passes, with a small gap between back-to-back windows. Hover a bar to see its time and peak use.
- Stats → Tokens: hover a day's bar to see its total and cache hit.

### Fixed
- Idle Codex and Antigravity windows no longer fill the chart with empty bars that pushed real windows out of view. Tidewatch stopped saving a new 0% window every few minutes, and ones already saved are left out of the chart and the average.

## [0.16.0] - 2026-11-30

### Added
- Claude Code sessions running in a terminal open in the Claude app too: clicking one imports it with `claude://resume`, and clicking again goes to the same session. Once imported, the terminal and app copies show as one row.
- Settings → **Open terminal sessions in**: the agent's app (the default) or the terminal tab. With Terminal tab, Claude Code and `agy` sessions in Terminal or iTerm2 select that exact tab (macOS asks once to let Tidewatch control the terminal the session runs in); in any other terminal or editor, that app comes forward.

### Changed
- Codex threads open in the Codex app, including ones started with the `codex` CLI. Tidewatch gives the terminal tab priority while its CLI directly holds the thread's writer lock.

### Known issues
- When a shared Codex daemon holds the writer lock, Tidewatch cannot identify the terminal tab from that lock. The desktop app can still show that the conversation is open elsewhere.
- Antigravity only comes forward: it has no link or working API to open one conversation (`SmartFocusConversation` is not implemented).
- An imported Claude Code session keeps running in its terminal too, so the two copies can drift apart.

## [0.15.0] - 2026-11-29

### Added
- Clicking a thread, its Review button or its "needs you" notification opens that exact conversation: Claude Code sessions in the Claude app (`claude://code/continue`) and threads started in the Codex app (`codex://threads/<id>`). Terminal sessions and Antigravity still bring the app forward.

## [0.14.1] - 2026-11-28

### Changed
- READMEs brought up to date: token stats in the agent table and in how each agent is read, `make dump` output, token refresh interval, `TIDEWATCH_HOME`, and the roadmap.

## [0.14.0] - 2026-11-28

### Changed
- Quota tab: a limit group you haven't used in this period is hidden, so Antigravity normally shows one Gemini row with no subtitle, like the other agents. Once both groups are in use, each row gets a short tag (Gemini, Claude · GPT) beside the bars.

## [0.13.0] - 2026-11-28

### Changed
- No plan names under agents. Antigravity doesn't report its plan, so none is shown for any agent. A subtitle now only names a limit group, and only for an agent with more than one (Antigravity's Gemini, and Claude and GPT, on the Quota tab).

## [0.12.1] - 2026-11-28

### Fixed
- Token bars: the faded bar is the day's total and the solid part inside it is cache reads, so a high cache hit fills most of the bar. Before, the solid part showed fresh tokens.
- Switching between Activity, Quota and Stats no longer makes the content jump. The content is pinned to the top and the window resizes in the same layout pass.

## [0.12.0] - 2026-11-28

### Changed
- The Stats switch says "Quota use" instead of "Windows".
- Token bars are as thin as the quota bars and split in two: fresh tokens solid, cache reads faded. The caption shows the cache hit rate and the daily average.

### Fixed
- Switching between the two Stats views no longer makes the popover jump: both views now have the same height.

## [0.11.0] - 2026-11-28

### Added
- Stats tab → Tokens: tokens used per day by each agent over the last 14 days, the last-7-days total and the change from the 7 days before. Counted from each agent's own logs on this Mac (Claude Code transcripts, Codex rollouts, Antigravity transcripts), read incrementally, with cached, input and output tokens in the tooltip.

## [0.10.0] - 2026-11-28

### Changed
- Idle dots in the menu bar follow its light or dark look: grey on a light menu bar, whitish on a dark one. They stay shorter and fainter than an active Codex bar.

### Removed
- The monochrome menu bar icon setting.

## [0.9.0] - 2026-11-28

### Added
- Settings → Appearance: match the system, or always light or dark.
- Settings → Menu bar icon: colour, or monochrome like other menu bar icons.

### Fixed
- The menu bar icon follows the menu bar's own light or dark look, which depends on the wallpaper, instead of the system setting.

## [0.8.0] - 2026-11-28

### Added
- Light mode. The popover follows the macOS appearance instead of always being dark. Codex's colour is black in light mode and white in dark mode, like its logo.
- README screenshots come in light and dark versions, and GitHub shows the one that matches the reader's theme.

### Changed
- The quota footer says "Line" rather than "White line", since the marker is dark in light mode.

## [0.7.4] - 2026-11-28

### Changed
- Tests are fully separated from real data. Under XCTest, Tidewatch's data folder is a temp folder, and every test writes its fixtures to its own temp folder, which is removed afterwards. A test fails if any data path points at `~/.tidewatch`.
- `TIDEWATCH_HOME` overrides the data folder (default `~/.tidewatch`).

## [0.7.3] - 2026-11-28

### Fixed
- Running the unit tests overwrote the real quota history in `~/.tidewatch/history.json`, erasing recorded Claude Code and Antigravity windows. Test histories now stay in memory.

## [0.7.2] - 2026-11-28

### Fixed
- Quota bars with a pace marker were drawn thicker than the others; all bars are now the same thin height, with the marker sticking out above and below.

## [0.7.1] - 2026-11-28

### Fixed
- Quota bars now use each agent's colour instead of plain white, and the even-pace marker has a dark outline so it stays visible on any bar and no longer pokes past the end at 100%.

## [0.7.0] - 2026-11-28

### Changed
- Agent colours now match their logos: Claude's orange, Codex's monochrome and Antigravity's blue. This applies to the Stats bars, the fallback boxes and the app icon.
- The menu bar bars are drawn in each agent's colour. Codex follows the menu bar's text colour, so it stays visible in light and dark mode. Agents with nothing running stay grey.

## [0.6.0] - 2026-11-28

### Changed
- Agents are shown with their own app icons, read from the apps installed on your Mac (no logo files are bundled). The coloured initials remain as a fallback and in README images.

### Fixed
- Clicking a Codex thread didn't open anything when Codex lives inside ChatGPT.app. Apps are now opened by bundle identifier.

## [0.5.0] - 2026-11-28

### Changed
- Finished threads no longer sit in the agent lists. They fold into a collapsible **Done** section at the bottom of the Activity tab, which remembers whether you left it open. Each finished row shows its agent's box.

## [0.4.1] - 2026-11-28

### Fixed
- **Closed sessions stayed "Running" or "Waiting".** Tidewatch now checks whether each thread is still open: Antigravity through its per-conversation lock file, and Codex through its thread lock plus the terminal session that owns it.

## [0.4.0] - 2026-11-28

### Added
- **"Needs you" for Antigravity.** Detected from the step status in each conversation's database, with the question and its options (or the command) in the notification.
- **Stats tab.** It shows the peak use of every 5-hour window over the last 7 days, with average use, the number of maxed-out windows, and this week's and last week's totals. History is stored in `~/.tidewatch/history.json`, and Codex's past week is rebuilt from its own logs.

### Fixed
- **Codex approvals were never detected.** Codex doesn't log an approval event, so Tidewatch now treats a call that asks for escalated permissions and has no output yet as waiting for you. Verified with a real Codex session.
- **Antigravity conversations from the `agy` CLI** showed up without a title or activity, because the IDE's database also lists them.
- Reading a database copy failed for WAL-mode SQLite files.

## [0.3.0] - 2026-11-28

### Added
- App icon and README logo (`make icon`).
- "Needs you" notifications now say exactly what is being asked: the command and its description, the file to edit, or the question with its options. Clicking a notification opens the agent's app.

### Changed
- **Renamed from AgentTracker to Tidewatch.** The bundle identifier is now `app.tidewatch.Tidewatch` and the optional status line cache moved to `~/.tidewatch/`. macOS treats the renamed app as a new app, so it asks for notification permission again, and a per-app language set with `defaults write` needs to be set again.
- Shorter README with a table of contents.

## [0.2.0] - 2026-11-28

### Added
- English interface. The app follows the macOS language and falls back to English; Simplified Chinese is still included.
- `--snapshot <dir> --lang zh-Hans` renders the screenshots in Chinese.

### Changed
- Wider tab buttons and elapsed-time column so that English labels fit.
- The optional status line script now prints English (`Opus · 5h 81% left · wk 89% left`).

### Fixed
- The status line script printed nothing because of a Python syntax error in its output line.

## [0.1.0] - 2026-11-28

First release.

### Added
- Menu bar app with an Activity tab and a Quota tab.
- Live threads for Claude Code, Codex and Antigravity, each with status (running, waiting for you, done), current activity and elapsed time.
- Activity lines built from each agent's plan step plus its latest real action:
  - Claude Code: task list step plus Bash descriptions;
  - Codex: plan step plus tool-call titles;
  - Antigravity: thinking summaries.
- 5-hour and weekly quotas for all three agents:
  - from `claude -p /usage`, `codex app-server` and `agy -p /usage`;
  - with a pace marker and run-out warnings;
  - with Antigravity's per-model-group limits shown separately.
- Menu bar icon whose three bars follow each agent's active thread count, with an amber dot when an agent is waiting.
- Notifications for "waiting for you" and for quota below 20%.
- `--dump` to print what the app reads, and `--snapshot` to render the README images from sample data.
- Optional Claude Code status line script that feeds rate limits to the app.

[Unreleased]: ../../compare/v0.19.2...HEAD
[0.19.2]: ../../compare/v0.19.1...v0.19.2
[0.19.1]: ../../compare/v0.19.0...v0.19.1
[0.19.0]: ../../compare/v0.18.0...v0.19.0
[0.18.0]: ../../compare/v0.17.2...v0.18.0
[0.17.2]: ../../compare/v0.17.1...v0.17.2
[0.17.1]: ../../compare/v0.17.0...v0.17.1
[0.17.0]: ../../compare/v0.16.0...v0.17.0
[0.16.0]: ../../compare/v0.15.0...v0.16.0
[0.15.0]: ../../compare/v0.14.1...v0.15.0
[0.14.1]: ../../compare/v0.14.0...v0.14.1
[0.14.0]: ../../compare/v0.13.0...v0.14.0
[0.13.0]: ../../compare/v0.12.1...v0.13.0
[0.12.1]: ../../compare/v0.12.0...v0.12.1
[0.12.0]: ../../compare/v0.11.0...v0.12.0
[0.11.0]: ../../compare/v0.10.0...v0.11.0
[0.10.0]: ../../compare/v0.9.0...v0.10.0
[0.9.0]: ../../compare/v0.8.0...v0.9.0
[0.8.0]: ../../compare/v0.7.4...v0.8.0
[0.7.4]: ../../compare/v0.7.3...v0.7.4
[0.7.3]: ../../compare/v0.7.2...v0.7.3
[0.7.2]: ../../compare/v0.7.1...v0.7.2
[0.7.1]: ../../compare/v0.7.0...v0.7.1
[0.7.0]: ../../compare/v0.6.0...v0.7.0
[0.6.0]: ../../compare/v0.5.0...v0.6.0
[0.5.0]: ../../compare/v0.4.1...v0.5.0
[0.4.1]: ../../compare/v0.4.0...v0.4.1
[0.4.0]: ../../compare/v0.3.0...v0.4.0
[0.3.0]: ../../compare/v0.2.0...v0.3.0
[0.2.0]: ../../compare/v0.1.0...v0.2.0
[0.1.0]: ../../releases/tag/v0.1.0
