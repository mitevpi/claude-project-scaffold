#!/bin/sh
# format-on-edit.sh
#
# PostToolUse hook for Edit, Write, and MultiEdit. It runs the project's
# .claude/scripts/format.sh on the file that the tool changed.
#
# Why this exists: CLAUDE.md lists a format command, and an agent runs it most
# of the time. A diff that mixes formatting noise with a change costs the
# reviewer more than either alone. A hook runs every time.
#
# What it does:
#   1. Reads tool_input.file_path from the payload. Claude Code always gives
#      an absolute path for the file tools.
#   2. Finds the checkout that holds the file, so that a subagent in its own
#      worktree uses that worktree's format.sh, and runs it from that root.
#   3. Does nothing when format.sh is missing, not executable, or still the
#      unconfigured stub, when the file is outside a git checkout, or when the
#      file is under .claude/: a formatter must never rewrite the settings,
#      hooks, scripts, or agents that enforce the rules.
#
# Exit codes: 0 in every normal case, and on every error of the hook itself:
# a broken formatter hook must never stall a session. 2 when format.sh ran
# and failed, so that Claude Code shows its output to the agent, which can
# then fix the syntax error that the formatter found.

payload=$(cat)
command -v python3 >/dev/null 2>&1 || exit 0

file=$(HOOK_PAYLOAD=$payload python3 -c '
import json, os
d = json.loads(os.environ["HOOK_PAYLOAD"])
print((d.get("tool_input") or {}).get("file_path") or "")
' 2>/dev/null) || exit 0

[ -n "$file" ] && [ -f "$file" ] || exit 0
# Resolve symlinks on both sides, such as /var and /private/var on macOS, so
# that the .claude/ test below compares like with like.
dir=$(cd "$(dirname "$file")" 2>/dev/null && pwd -P) || exit 0
file="$dir/$(basename "$file")"
top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || exit 0
top=$(cd "$top" 2>/dev/null && pwd -P) || exit 0

case "$file" in
  "$top"/.claude/*) exit 0 ;;
esac

formatter="$top/.claude/scripts/format.sh"
[ -x "$formatter" ] || exit 0
grep -q '^# scaffold: not configured' "$formatter" && exit 0

out=$(cd "$top" && "$formatter" "$file" 2>&1)
code=$?
[ "$code" -eq 0 ] && exit 0

{
  echo "format.sh failed on $file (exit $code). The edit is in place, but the file"
  echo "may not parse. Its output:"
  printf '%s\n' "$out" | tail -20 | sed 's/^/    /'
} >&2
exit 2
