#!/bin/bash
# Optional Claude Code status line for AgentTracker.
# Claude Code passes session JSON on stdin, including rate_limits.five_hour / seven_day.
# This saves that JSON for AgentTracker and prints a short status line.
#
# Enable it in ~/.claude/settings.json:
#   "statusLine": { "type": "command", "command": "/path/to/AgentTracker/scripts/claude-statusline.sh" }
input=$(cat)
mkdir -p "$HOME/.agenttracker"
if printf '%s' "$input" | /usr/bin/grep -q '"rate_limits"'; then
  printf '%s' "$input" > "$HOME/.agenttracker/claude-usage.json.tmp" &&
    mv "$HOME/.agenttracker/claude-usage.json.tmp" "$HOME/.agenttracker/claude-usage.json"
fi
printf '%s' "$input" | /usr/bin/python3 -I -c '
import json, sys
d = json.load(sys.stdin)
r = d.get("rate_limits") or {}
parts = [(d.get("model") or {}).get("display_name", "")]
for key, label in (("five_hour", "5h"), ("seven_day", "周")):
    w = r.get(key) or {}
    if w.get("used_percentage") is not None:
        parts.append(f"{label} 剩 {100 - w[\"used_percentage\"]:.0f}%")
print(" · ".join(p for p in parts if p))
' 2>/dev/null
