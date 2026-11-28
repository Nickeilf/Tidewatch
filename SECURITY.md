# Security and privacy

## What Tidewatch can access

Tidewatch runs as your user, without a sandbox, so it can see the agents' files in your home folder. By design it:

- **reads** session files under `~/.claude`, `~/.codex` and `~/.gemini`;
- **runs** `claude -p /usage`, `codex app-server` (to call `account/rateLimits/read`) and `agy -p /usage`;
- **writes** only its own files: the usage history `~/.tidewatch/history.json`, and `~/.tidewatch/claude-usage.json` if you enable the optional status line script;
- **does not** read credentials, tokens or the Keychain, make network requests of its own, or collect telemetry.

## Reporting a vulnerability

If you find a way Tidewatch could expose data or be abused, report it privately. Use [GitHub's private vulnerability reporting](../../security/advisories/new) rather than a public issue. You'll get a reply within a week.
