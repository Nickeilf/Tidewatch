# Security and privacy

## What AgentTracker can access

AgentTracker runs as your user, without a sandbox, so it can see the agents' files in your home folder. By design it:

- **reads** session files under `~/.claude`, `~/.codex` and `~/.gemini`;
- **runs** `claude -p /usage`, `codex app-server` (to call `account/rateLimits/read`) and `agy -p /usage`;
- **writes** nothing, except `~/.agenttracker/claude-usage.json` when you enable the optional status line script;
- **does not** read credentials, tokens or the Keychain, make network requests of its own, or collect telemetry.

## Reporting a vulnerability

If you find a way AgentTracker could expose data or be abused, report it privately. Use [GitHub's private vulnerability reporting](https://github.com/Nickeilf/AgentTracker/security/advisories/new) rather than a public issue. You'll get a reply within a week.
