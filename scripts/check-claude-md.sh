#!/usr/bin/env bash
# check-claude-md.sh: confirm that this project's CLAUDE.md setup is complete.
#
# Run it after you fill in CLAUDE.md, and again whenever you edit it.
#
# Usage:
#   .claude/scripts/check-claude-md.sh              check the repo it sits in
#   .claude/scripts/check-claude-md.sh <repo-dir>   check another repo
#
# It resolves the repository root in this order: the argument, then
# $CLAUDE_PROJECT_DIR, then two levels up from this script.
#
# Exit codes: 0 all checks pass. 1 at least one check failed.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ $# -ge 1 ]; then
  ROOT="$(cd "$1" 2>/dev/null && pwd)" || { echo "no such directory: $1" >&2; exit 1; }
elif [ -n "${CLAUDE_PROJECT_DIR:-}" ]; then
  ROOT="$(cd "$CLAUDE_PROJECT_DIR" 2>/dev/null && pwd)" || { echo "CLAUDE_PROJECT_DIR is not a directory" >&2; exit 1; }
else
  ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
fi

MANUAL="$ROOT/CLAUDE.md"
BUDGET="${CLAUDE_MD_LINE_BUDGET:-200}"
README_BUDGET="${README_LINE_BUDGET:-150}"

fail=0
warn=0

ok()      { printf '  ok    %s\n' "$1"; }
bad()     { printf '  FAIL  %s\n' "$1"; fail=$((fail + 1)); }
caution() { printf '  warn  %s\n' "$1"; warn=$((warn + 1)); }

echo "Checking $ROOT"
echo

# --- 1. The manual exists ----------------------------------------------------
if [ ! -f "$MANUAL" ]; then
  bad "CLAUDE.md not found at $ROOT"
  echo
  echo "Pass the repository root as an argument, or set CLAUDE_PROJECT_DIR."
  echo
  echo "1 check failed."
  exit 1
fi
ok "CLAUDE.md exists"

# --- 2. No unfilled placeholders, and no usage block ------------------------
# An unfilled placeholder is worse than a missing section. It teaches the agent
# to guess. The usage block is instructions to the person filling the file in,
# and it wastes context in every session once the file is filled.
for name in CLAUDE.md README.md; do
  file="$ROOT/$name"
  if [ ! -f "$file" ]; then
    if [ "$name" = "README.md" ]; then
      bad "README.md is missing. The Documentation section of CLAUDE.md requires it."
    fi
    continue
  fi

  # "{{" not preceded by "$", so that a GitHub Actions expression such as
  # ${{ secrets.X }} in a filled manual is not mistaken for a placeholder, and
  # not followed by a space, so that a Jinja, Go, or Handlebars expression
  # such as {{ user.name }} is not either. No scaffold placeholder has a space
  # after "{{".
  placeholder_re='(^|[^$])[{][{]([^[:space:]]|$)'
  placeholders=$(grep -cE "$placeholder_re" "$file" || true)
  if [ "$placeholders" -gt 0 ]; then
    bad "$placeholders line(s) with an unfilled {{PLACEHOLDER}} in $name:"
    grep -nE "$placeholder_re" "$file" | sed 's/^/          /' | head -20
  else
    ok "$name has no unfilled placeholders"
  fi

  if grep -q 'TEMPLATE USAGE' "$file"; then
    bad "the TEMPLATE USAGE comment block is still present in $name. Delete it."
  else
    ok "$name has no template usage block"
  fi
done

# --- 3. Line budget ----------------------------------------------------------
lines=$(wc -l < "$MANUAL" | tr -d ' ')
if [ "$lines" -gt "$BUDGET" ]; then
  caution "CLAUDE.md is $lines lines, over the ~$BUDGET budget. Move detail into a skill, a path-scoped rule, or docs/."
else
  ok "CLAUDE.md is $lines lines (budget ~$BUDGET)"
fi
# A README is for a person who just arrived. Detail goes into docs/.
if [ -f "$ROOT/README.md" ]; then
  lines=$(wc -l < "$ROOT/README.md" | tr -d ' ')
  if [ "$lines" -gt "$README_BUDGET" ]; then
    caution "README.md is $lines lines, over the ~$README_BUDGET budget. Cut it, and link to docs/ for detail. README_LINE_BUDGET changes the limit."
  else
    ok "README.md is $lines lines (budget ~$README_BUDGET)"
  fi
fi

# --- 4. Companion files ------------------------------------------------------
# The settings, the hooks, and land-branch.sh carry the mechanical controls,
# so they are always required.
for path in \
  ".claude/settings.json" \
  ".claude/hooks/block-subagent-git.sh" \
  ".claude/hooks/session-start-git-context.sh" \
  ".claude/scripts/land-branch.sh" \
  ".claude/scripts/check.sh"
do
  if [ -f "$ROOT/$path" ]; then
    ok "$path"
  else
    bad "$path is missing. It enforces part of CLAUDE.md."
  fi
done
# land-branch.sh refuses to land without a committed check.sh, and the stub
# that install.sh copies only says that it is not configured.
if [ -f "$ROOT/.claude/scripts/check.sh" ] && grep -q '^# scaffold: not configured' "$ROOT/.claude/scripts/check.sh"; then
  bad ".claude/scripts/check.sh is still the stub. Put the full test, lint, and typecheck commands in it, and delete its marker line."
fi
if [ -f "$ROOT/.claude/scripts/format.sh" ] && grep -q '^# scaffold: not configured' "$ROOT/.claude/scripts/format.sh"; then
  caution ".claude/scripts/format.sh is still the stub, so the format-on-edit hook does nothing. Put the project's formatter in it, and delete its marker line."
fi
# The rest are required only while the manual names them. A project may drop
# the Superpowers section or the ste-writing skill, together with its
# mentions, and still pass.
for pair in \
  ".claude/scripts/review-package.sh review-package" \
  ".claude/scripts/wave-status.sh wave-status" \
  ".claude/hooks/wave-implementer-stop.sh wave-implementer" \
  ".claude/hooks/format-on-edit.sh format.sh" \
  ".claude/scripts/format.sh format.sh" \
  ".claude/agents/wave-implementer.md wave-implementer" \
  ".claude/agents/researcher.md researcher" \
  ".claude/agents/reviewer.md reviewer" \
  ".claude/agents/implementer.md implementer" \
  ".claude/skills/parallel-agent-safety/SKILL.md parallel-agent-safety" \
  ".claude/skills/ste-writing/SKILL.md ste-writing"
do
  path=${pair%% *}
  word=${pair#* }
  if [ -f "$ROOT/$path" ]; then
    ok "$path"
  elif grep -qw -- "$word" "$MANUAL"; then
    bad "$path is missing. CLAUDE.md refers to $word."
  else
    ok "$path is not installed, and CLAUDE.md does not refer to it"
  fi
done

# --- 5. settings.json parses, registers the hooks, and holds the deny rules --
# A hook on disk that settings.json does not register never runs. A check that
# only looks for the file gives false confidence, so check the wiring too.
# The deny rules below are the ones that stand between the main session and
# lost work. The git hook backs them up only for the forms a rule cannot
# match, such as "git -C <path> reset --hard".
if [ -f "$ROOT/.claude/settings.json" ]; then
  if command -v python3 >/dev/null 2>&1; then
    settings_report=$(python3 - "$ROOT/.claude/settings.json" "$ROOT/.claude/settings.local.json" "$MANUAL" "$ROOT" <<'PY'
import json, os, re, sys
try:
    d = json.load(open(sys.argv[1]))
except ValueError:
    print("bad settings.json is not valid JSON")
    sys.exit(0)
print("ok settings.json parses as JSON")

# The manual calls the attribution rule and the subagent spawn limit
# mechanical. A merge keeps a value the project already set, and a local
# settings file overrides the shared one, so read both.
try:
    local = json.load(open(sys.argv[2]))
except (OSError, ValueError):
    local = {}
def effective(key):
    value = dict(d.get(key) or {})
    value.update(local.get(key) or {})
    return value
attribution = effective("attribution")
co_authored = local.get("includeCoAuthoredBy", d.get("includeCoAuthoredBy"))
for kind in ("commit", "pr"):
    value = attribution.get(kind)
    if value is None and not (kind == "commit" and co_authored is False):
        print("warn settings.json does not set attribution.%s to \"\", so Claude Code adds its own attribution, which the manual forbids" % kind)
    elif value:
        print("warn attribution.%s is set, so Claude Code adds attribution the manual forbids: %r" % (kind, value))
# The sandbox limits where Bash may write and what it may reach on the
# network. It is opt-in, because it also blocks tools that projects need.
# It is a fault only when the install chose the sandbox profile.
try:
    with open(os.path.join(sys.argv[4], ".claude", "scaffold-version")) as f:
        sandbox_profile = "profile sandbox" in f.read().splitlines()
except OSError:
    sandbox_profile = False
if effective("sandbox").get("enabled") is True:
    print("ok the Bash sandbox is on")
elif sandbox_profile:
    print("warn the install records profile sandbox, but the Bash sandbox is off. Set sandbox.enabled to true, or remove the profile line from .claude/scaffold-version")
else:
    print("ok the Bash sandbox is off. To limit what a command writes and reaches, run install.sh --update --sandbox")
if effective("env").get("CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH") != "1":
    print("warn CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH is not \"1\" in the env block, so a subagent may spawn subagents of its own")

def registered(event, script):
    for group in d.get("hooks", {}).get(event, []):
        for h in group.get("hooks", []):
            if script in h.get("command", ""):
                return group.get("matcher", "")
    return None

for group in d.get("hooks", {}).get("PreToolUse", []):
    for h in group.get("hooks", []):
        if "block-subagent-git.sh" in h.get("command", ""):
            print("wire " + h["command"])

m = registered("PreToolUse", "block-subagent-git.sh")
if m is None:
    print("bad settings.json does not register block-subagent-git.sh under PreToolUse. The hook never runs.")
elif m not in ("Bash", "*", ""):
    print("bad block-subagent-git.sh is registered with matcher %r. It must match Bash." % m)
else:
    print("ok settings.json registers block-subagent-git.sh for Bash")

if os.path.isfile(os.path.join(sys.argv[4], ".claude/hooks/format-on-edit.sh")):
    m = registered("PostToolUse", "format-on-edit.sh")
    if m is None:
        print("warn settings.json does not register format-on-edit.sh under PostToolUse, so edits are never formatted")
    elif not all(t in m for t in ("Edit", "Write")) and m not in ("*", ""):
        print("warn format-on-edit.sh is registered with matcher %r. It must match Edit and Write." % m)
    else:
        print("ok settings.json registers format-on-edit.sh after each edit")

if registered("SessionStart", "session-start-git-context.sh") is None:
    print("bad settings.json does not register session-start-git-context.sh under SessionStart")
else:
    print("ok settings.json registers session-start-git-context.sh")

# The wave-implementer must not finish with uncommitted work, and its worktree
# must start from the branch the wave lands on.
if os.path.isfile(os.path.join(sys.argv[4], ".claude/agents/wave-implementer.md")):
    m = registered("SubagentStop", "wave-implementer-stop.sh")
    if m is None:
        print("bad settings.json does not register wave-implementer-stop.sh under SubagentStop. A wave implementer can finish with uncommitted work.")
    elif m not in ("wave-implementer", "*", ""):
        print("bad wave-implementer-stop.sh is registered with matcher %r. It must match wave-implementer." % m)
    else:
        print("ok settings.json registers wave-implementer-stop.sh for wave-implementer")
    base_ref = effective("worktree").get("baseRef")
    if base_ref != "head":
        print("warn worktree.baseRef is %r, not \"head\", so a wave implementer's worktree starts from the remote default branch, not from the branch the wave lands on" % base_ref)

# A background agent's permission prompt waits in the main session until
# someone answers it, and a headless dontAsk run denies it. Without an allow
# rule for the test command, every wave implementer stops at its first test.
def covers(rule, cmd):
    if rule in ("Bash", "Bash(*)"):
        return True
    if not (rule.startswith("Bash(") and rule.endswith(")")):
        return False
    inner = rule[5:-1]
    for suffix in (":*", " *"):
        if inner.endswith(suffix):
            return cmd.startswith(inner[:-len(suffix)])
    return cmd == inner
try:
    manual = open(sys.argv[3]).read()
except OSError:
    manual = ""
# chr(96) is a backtick. A literal one here breaks bash 3.2, which parses
# this heredoc inside a command substitution.
tick = chr(96)
row = re.search(r"^\|\s*Test \(single file\)\s*\|\s*" + tick + "([^" + tick + "]+)" + tick, manual, re.M)
if row and "{{" not in row.group(1):
    test_cmd = row.group(1).strip()
    allow = d.get("permissions", {}).get("allow", []) + local.get("permissions", {}).get("allow", [])
    if any(covers(r, test_cmd) for r in allow):
        print("ok an allow rule covers the focused test command, so a background agent can run it")
    else:
        print("warn no allow rule covers the focused test command %r. Every background agent stops at it until someone answers the prompt. Add \"Bash(%s:*)\" to permissions.allow" % (test_cmd, test_cmd))

# land-branch.sh runs check.sh before every landing, and an agent runs it as
# its last check. Without an allow rule, a background agent stops at it.
if not any(covers(r, ".claude/scripts/check.sh") for r in d.get("permissions", {}).get("allow", []) + local.get("permissions", {}).get("allow", [])):
    print("warn no allow rule covers .claude/scripts/check.sh. Add \"Bash(.claude/scripts/check.sh)\" to permissions.allow")

required = [
    "Bash(git reset --hard:*)",
    "Bash(git clean:*)",
    "Bash(git push --force:*)",
    "Bash(git checkout -f:*)",
    "Bash(git switch --discard-changes:*)",
    "Bash(git branch -D:*)",
    "Bash(git worktree remove --force:*)",
    "Bash(git reflog expire:*)",
    "Bash(git stash clear:*)",
    "Bash(rm -rf:*)",
]
deny = d.get("permissions", {}).get("deny", [])
missing = [r for r in required if r not in deny]
if missing:
    print("bad settings.json lacks %d required deny rule(s): %s" % (len(missing), ", ".join(missing)))
else:
    print("ok settings.json holds the required deny rules")

# The files that enforce the rules must not change without the owner's yes.
# A deny rule counts too: it is stricter than ask.
protect = [
    "Edit(/.claude/settings.json)",
    "Edit(/.claude/settings.local.json)",
    "Edit(/.claude/hooks/**)",
    "Edit(/.claude/scripts/**)",
    "Edit(/.claude/agents/**)",
]
guarded = deny + d.get("permissions", {}).get("ask", [])
missing = [r for r in protect if r not in guarded]
if missing:
    print("bad settings.json lets an agent edit its own controls without asking: add %s to ask" % ", ".join(missing))
else:
    print("ok settings.json asks before an edit to the settings, hooks, scripts, or agents")
PY
)
    while IFS= read -r line; do
      case "$line" in
        ok\ *)  ok "${line#ok }" ;;
        bad\ *) bad "${line#bad }" ;;
        warn\ *) caution "${line#warn }" ;;
        wire\ *) wired_command=${line#wire } ;;
      esac
    done <<EOF
$settings_report
EOF
  else
    caution "python3 not found, skipped the settings.json checks"
  fi
fi

# --- 6. The hooks and scripts are executable ---------------------------------
# A hook that cannot execute exits 126, and Claude Code treats that as a
# non-blocking error. The command runs anyway, so the hook fails open silently.
hook="$ROOT/.claude/hooks/block-subagent-git.sh"
for f in "$hook" "$ROOT/.claude/hooks/session-start-git-context.sh" "$ROOT/.claude/hooks/wave-implementer-stop.sh" \
         "$ROOT/.claude/scripts/land-branch.sh" "$ROOT/.claude/scripts/wave-status.sh" \
         "$ROOT/.claude/scripts/check.sh" "$ROOT/.claude/scripts/format.sh" \
         "$ROOT/.claude/hooks/format-on-edit.sh"; do
  [ -f "$f" ] || continue
  if [ -x "$f" ]; then
    ok "${f#"$ROOT"/} is executable"
  else
    bad "${f#"$ROOT"/} is not executable. Run: chmod +x $f"
  fi
done

# --- 7. The hook actually enforces its policy -------------------------------
# A hook that is present but broken gives false confidence. Test it directly.
# The full matrix lives in the scaffold's own self-test.sh; these are the few
# cases that prove the policy is the intended one.
if [ -x "$hook" ] && command -v python3 >/dev/null 2>&1; then
  hook_case() {
    # $1 = label. $2 = expected exit code. $3 = caller (sub|main). $4 = command.
    local label=$1 want=$2 caller=$3 command=$4 code
    python3 - "$caller" "$command" <<'PY' | "$hook" >/dev/null 2>&1
import json, sys
caller, command = sys.argv[1], sys.argv[2]
d = {"hook_event_name": "PreToolUse", "tool_name": "Bash",
     "tool_input": {"command": command}}
if caller == "sub":
    d["agent_id"] = "a1"
    d["agent_type"] = "implementer"
print(json.dumps(d))
PY
    code=${PIPESTATUS[1]}
    if [ "$code" -eq "$want" ]; then
      ok "hook: $label"
    else
      bad "hook: $label [exit $code, wanted $want]"
    fi
  }

  hook_case "allows a subagent to read history"        0 sub 'git status --short'
  hook_case "allows a subagent to stage a named path"  0 sub 'git add src/foo.ts'
  hook_case "allows a subagent to commit"              0 sub 'git commit -m "feat: x"'
  hook_case "blocks blanket staging"                   2 sub 'git add -A'
  hook_case "blocks a hook bypass"                     2 sub 'git commit --no-verify -m "x"'
  hook_case "blocks a subagent push"                   2 sub 'git push origin main'
  hook_case "lets the main session reshape the repo"   0 main 'git rebase main'
  hook_case "blocks a destructive main-session command" 2 main 'git -C .worktrees/x reset --hard'

  # Run the hook exactly as settings.json registers it. A wrong path in the
  # command exits 127, which Claude Code treats as a non-blocking error: the
  # hook would fail open with no sign of it.
  if [ -n "${wired_command:-}" ]; then
    printf '%s' '{"agent_id":"a1","tool_input":{"command":"git push origin main"}}' \
      | CLAUDE_PROJECT_DIR="$ROOT" sh -c "$wired_command" >/dev/null 2>&1
    wired_code=$?
    if [ "$wired_code" -eq 2 ]; then
      ok "hook: the command registered in settings.json runs and blocks"
    else
      bad "hook: the command registered in settings.json exits $wired_code, not 2. It fails open."
    fi
  fi
fi

# --- 8. .gitignore covers the agent workspaces ------------------------------
# Both entries are load-bearing. An unignored .worktrees/ commits a whole
# second checkout. An unignored .superpowers/ commits the SDD ledger and every
# review package with it.
# git decides what is ignored, so ask git. A grep passes on a commented-out
# line and fails on an equivalent pattern.
if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  for probe in ".worktrees/probe" "worktrees/probe" ".claude/worktrees/probe" ".superpowers/probe"; do
    dir=${probe%/probe}/
    if git -C "$ROOT" check-ignore -q "$probe"; then
      ok ".gitignore covers $dir"
    else
      bad ".gitignore does not cover $dir. Superpowers or Claude Code writes there."
    fi
  done
else
  bad "$ROOT is not a git repository, so the .gitignore entries cannot be checked"
fi

# --- 9. No personal skill shadows a project skill -----------------------------
# Claude Code ranks a personal skill (~/.claude/skills/<name>) above a project
# skill with the same name, so the project copy silently never runs on this
# machine. Teammates without the personal copy run the project one. Two people
# then follow two different procedures under one name.
for skill in "$ROOT"/.claude/skills/*/SKILL.md; do
  [ -f "$skill" ] || continue
  name=$(basename "$(dirname "$skill")")
  personal="${HOME:-}/.claude/skills/$name/SKILL.md"
  [ -f "$personal" ] || continue
  # A symlink names the other copy's home, so the warning can say where it lives.
  where="~/.claude/skills/$name"
  if [ -L "${HOME:-}/.claude/skills/$name" ]; then
    where="$where -> $(cd "${HOME:-}/.claude/skills/$name" 2>/dev/null && pwd -P)"
  fi
  if ! cmp -s "$skill" "$personal"; then
    caution "the personal skill $where shadows .claude/skills/$name on this machine, and they differ. Teammates run the project copy; you run yours. Keep one source: delete the personal copy, or copy it over the project one and commit."
  else
    ok "the personal skill $where is identical to .claude/skills/$name. It still runs in place of the project copy, so change both together."
  fi
done

# --- 10. docs tree -----------------------------------------------------------
# The scaffold ships no docs/, but an older install shipped stubs with
# placeholders. A document in progress may hold one too, so this warns
# instead of failing.
for doc in "$ROOT"/docs/*.md; do
  [ -f "$doc" ] || continue
  n=$(grep -cE "$placeholder_re" "$doc" || true)
  left=""
  [ "$n" -gt 0 ] && left="$n placeholder line(s)"
  if grep -q 'TEMPLATE USAGE' "$doc"; then
    left="${left:+$left and }its usage block"
  fi
  [ -n "$left" ] && caution "${doc#"$ROOT"/} still holds $left. Fill it in, or delete it and its links."
done

# --- 11. The Superpowers alignment still holds ---------------------------------
# The manual overrides Superpowers at a few points, and those overrides name
# paths and behaviour of one plugin version. A plugin release can move them.
# This reads the installed plugin, if any, and warns when the version differs
# from the one the scaffold was checked against, or when a path or behaviour
# the scaffold depends on is no longer in the plugin's skills.
SUPERPOWERS_ALIGNED="7.0.2"
if grep -q '^## Superpowers workflow' "$MANUAL" && command -v python3 >/dev/null 2>&1; then
  config_dir="${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}"
  drift_report=$(python3 - "$config_dir/plugins/installed_plugins.json" "$SUPERPOWERS_ALIGNED" <<'PY'
import json, os, sys
try:
    plugins = json.load(open(sys.argv[1])).get("plugins", {})
except (OSError, ValueError):
    print("none")
    sys.exit(0)
entries = [e for k, v in plugins.items() if k.split("@")[0] == "superpowers" for e in v]
if not entries:
    print("none")
    sys.exit(0)
entry = entries[0]
version = entry.get("version") or "unknown"
root = os.path.join(entry.get("installPath") or "", "skills")
if version != sys.argv[2]:
    print("warn Superpowers %s is installed. The scaffold was checked against %s. Re-check the points in docs/maintaining.md in the scaffold." % (version, sys.argv[2]))
else:
    print("ok Superpowers %s matches the version the scaffold was checked against" % version)
def holds(rel, text):
    try:
        return text in open(os.path.join(root, rel)).read()
    except OSError:
        return False
anchors = [
    ("brainstorming/SKILL.md", "docs/superpowers/specs/", "the spec path"),
    ("writing-plans/SKILL.md", "docs/superpowers/plans/", "the plan path"),
    ("using-git-worktrees/SKILL.md", ".worktrees", "the worktree directory"),
    ("executing-plans/SKILL.md", ".superpowers/sdd/", "the SDD ledger path"),
    ("subagent-driven-development/implementer-prompt.md", "Commit your work", "the implementer commit"),
]
for rel, text, what in anchors:
    if holds(rel, text):
        print("ok Superpowers still holds %s" % what)
    else:
        print("warn Superpowers no longer holds %s: %s does not contain %s. The manual may now override nothing, or the wrong thing." % (what, rel, text))
PY
)
  while IFS= read -r line; do
    case "$line" in
      ok\ *)  ok "${line#ok }" ;;
      warn\ *) caution "${line#warn }" ;;
    esac
  done <<EOF
$drift_report
EOF
fi

# --- 12. The frontend profile ------------------------------------------------------
# install.sh --frontend installs the Impeccable rule file. While it is there,
# the design sources of truth and the plugin settings must be in place too.
if [ -f "$ROOT/.claude/rules/frontend-design.md" ]; then
  for doc in PRODUCT.md DESIGN.md; do
    if [ -f "$ROOT/$doc" ]; then
      ok "$doc exists for the frontend profile"
    else
      caution "$doc is missing. Run /impeccable init in Claude Code, and commit what it writes."
    fi
  done
  if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if git -C "$ROOT" check-ignore -q .impeccable/config.json; then
      bad ".gitignore hides .impeccable/config.json. Ignore only .impeccable/config.local.json: teammates and worktrees need the shared design config."
    else
      ok ".impeccable/config.json stays tracked"
    fi
    if git -C "$ROOT" check-ignore -q .impeccable/config.local.json; then
      ok ".gitignore covers .impeccable/config.local.json"
    else
      caution ".gitignore does not cover .impeccable/config.local.json, which holds one machine's settings"
    fi
  fi
  if command -v python3 >/dev/null 2>&1 && [ -f "$ROOT/.claude/settings.json" ]; then
    plugins=$(python3 -c 'import json, sys; p = json.load(open(sys.argv[1])).get("enabledPlugins") or {}; print(p.get("impeccable@impeccable"), p.get("frontend-design@claude-plugins-official"))' "$ROOT/.claude/settings.json" 2>/dev/null)
    case "$plugins" in
      "True False") ok "settings.json enables Impeccable and turns frontend-design off" ;;
      "True "*) caution "settings.json does not turn the frontend-design plugin off. Its skill competes with Impeccable for every UI request." ;;
      *) caution "settings.json does not enable impeccable@impeccable, so the frontend rules point at a plugin that is not on" ;;
    esac
  fi
  # The plugin is installed per machine. At user scope, one install serves
  # every project. The plugin record says which scope it has.
  if command -v python3 >/dev/null 2>&1; then
    config_dir="${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}"
    imp_report=$(python3 - "$config_dir/plugins/installed_plugins.json" <<'PY'
import json, sys
try:
    entries = json.load(open(sys.argv[1])).get("plugins", {}).get("impeccable@impeccable") or []
except (OSError, ValueError, AttributeError):
    entries = []
user = [e for e in entries if e.get("scope") == "user"]
install = "Install it once for every project: claude plugin install impeccable@impeccable"
if user:
    version = user[0].get("version")
    print("ok Impeccable%s is installed for every project" % (" " + version if version else ""))
elif entries:
    print("warn Impeccable is installed only for one project. " + install)
else:
    print("warn Impeccable is not installed on this machine. " + install)
PY
)
    case "$imp_report" in
      ok\ *) ok "${imp_report#ok }" ;;
      warn\ *) caution "${imp_report#warn }" ;;
    esac
  fi
  # A personal copy of the skill beside the plugin registers Impeccable twice,
  # often at two versions.
  if [ -f "${HOME:-}/.claude/skills/impeccable/SKILL.md" ]; then
    caution "a personal copy of Impeccable sits in ~/.claude/skills/impeccable beside the plugin. Two installs can run two versions. Keep the plugin, and delete the personal copy."
  fi
fi

echo
if [ "$fail" -gt 0 ]; then
  echo "$fail check(s) failed, $warn warning(s)."
  exit 1
fi
echo "All checks passed. $warn warning(s)."
