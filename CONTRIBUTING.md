# Contributing to Tidewatch

Thanks for helping. This project depends on undocumented local formats from three fast-moving agents, so reports from real use are as valuable as code.

## Reporting a broken parser

Agent updates are the most common cause of breakage. If a thread, an activity line or a quota stops showing up:

1. Run `make dump` and note what is missing or wrong.
2. [Open a bug report](../../issues/new?template=bug_report.yml) with:
   - the agent and its version (`claude --version`, `codex --version`, `agy changelog | head`);
   - a **redacted** sample of the relevant input. For example, one line of the session log, or the output of `claude -p "/usage"`. Remove prompts, file paths, project names, account IDs and anything else personal.

Please never paste tokens, `auth.json`, Keychain contents or full transcripts.

## Development

Requirements: macOS 14+, Xcode 15.3+ (or the Swift 5.10+ toolchain).

```bash
make test        # unit tests
make dump        # print what the readers see on your machine
make run         # build the .app and launch it
make snapshot    # re-render docs/images from sample data
```

### Project layout

| File | Responsibility |
|---|---|
| `ThreadReaders.swift` | One reader per agent: finds live threads, decides their status, builds the activity line |
| `QuotaProviders.swift`, `ClaudeQuota.swift` | One provider per agent: runs its CLI and turns the output into `QuotaWindow`s |
| `Store.swift` | Timers, sorting, notifications |
| `Views.swift` | SwiftUI popover |
| `Util.swift` | Process runner with timeout, log tailing, read-only SQLite, formatting |

### Adding an agent

1. Add a case to `AgentKind` in `Models.swift` (name, two-letter monogram, colour, app name).
2. Write a thread reader that returns `[AgentThread]`, and call it from `Store.refreshThreads()`.
3. If the agent exposes quota, write a provider that returns `AgentQuota`, and call it from `Store.refreshQuotas()`.
4. Add parser tests with a small fictional fixture.
5. Document the data source in both READMEs under *Setup*.

### Translations

UI text goes through `L.t("English text")` and `L.f("Format %@", value)` in `Localization.swift`. The English text is the key, so English needs no table.

To add a language:
1. Copy `Resources/zh-Hans.lproj` to `Resources/<code>.lproj` and translate the values.
2. Add the code to `CFBundleLocalizations` in `scripts/build-app.sh`.
3. Keep every `%@`, `%d` and `%1$@` placeholder. `make test` checks the Chinese table, so extend that test for yours.
4. Check that the text fits with `make snapshot`. Status labels have 52 pt, and the elapsed column has 52 pt.

### Guidelines

- **Read-only, local, no credentials.** Readers may read the agent's own files and run its own CLI. They must not read tokens or the Keychain, call private HTTP APIs directly, or write to the agent's files.
- **Fail soft.** A format change should leave a field empty or show a short error, never crash or block the UI. Long-running work stays off the main thread, and child processes always have a timeout.
- **Keep it cheap.** Readers run every 5 seconds. Read the end of large files only, and cache by file size.
- **Match the design.** The popover uses a 16 pt content edge, a 16 pt icon column with text from 40 pt, a 4 pt spacing rhythm, and 11/12/13/14 pt type. Colours live in `Theme`, each with a light and a dark value; never hard-code a colour in a view.
- **No hard-coded UI text.** Wrap user-visible strings in `L.t` / `L.f` and add the Chinese translation.
- **No third-party logos in the repo.** Agent icons are read at runtime from the installed apps; README images use the initials.
- **Tests never touch real data.** Every test class subclasses `IsolatedTestCase`. Under XCTest, `Paths.dataDir` is a throwaway temp folder instead of `~/.tidewatch`. Put fixtures in `fixture(_:)`, never under `~/.claude`, `~/.codex`, `~/.gemini` or `~/.tidewatch`. `IsolationTests` fails if any data path points at real user data.
- **Screenshots come from sample data.** Run `make snapshot` (English) and `make snapshot-zh` (Chinese). Each writes dark images and `-light` versions; check both. Never commit screenshots of real sessions.

## Pull requests

- Keep each PR focused on one change. Include a test for parser changes.
- Run `make test` before pushing; CI runs the same tests plus a release build.
- Describe what you verified by hand (for example "ran `make dump` with Codex 0.163 running two threads").
