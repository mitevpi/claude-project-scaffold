#!/usr/bin/env bash
# self-test.sh: the scaffold's own test suite.
#
# Run it from the scaffold repository root: ./self-test.sh
#
# It tests the parts of the scaffold that
# have behaviour, rather than the parts that are prose:
#
#   1. Every shell script parses.
#   2. settings.json is valid JSON.
#   3. block-subagent-git.sh allows and blocks the right commands.
#   4. install.sh produces a target repository that check-claude-md.sh accepts,
#      merges into an existing project, and refuses a target it cannot undo.
#   5. session-start-git-context.sh warns about work already in the checkout.
#   6. land-branch.sh lands a branch, and every refusal loses nothing.
#   7. review-package.sh writes a correct package for the shell-less reviewer.
#   8. CLAUDE-light.md is generated from CLAUDE-template.md, and both stay in budget.
#   9. wave-status.sh reports each worktree's work and every overlap.
#  10. wave-implementer-stop.sh sends back a wave implementer with uncommitted work.
#
# scripts/ is the payload that install.sh copies into a target repository, so
# scaffold-only tooling lives here at the root and in dev/ instead.
#
# Exit codes: 0 all tests pass. 1 at least one test failed.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$ROOT/hooks/block-subagent-git.sh"

pass=0
fail=0

# The tests create commits, so they need a git identity even on a bare CI
# runner, and they must not depend on the identity of the person running them.
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# mk_tmp: a new temporary directory, or the whole run stops. A failed
# mktemp would leave a test writing under "/". The explicit template under
# $TMPDIR matters: on macOS a bare mktemp ignores TMPDIR and writes to
# /var/folders, which Claude Code's sandbox denies.
mk_tmp() {
  mktemp -d "${TMPDIR:-/tmp}/scaffold-test.XXXXXX" || { echo "self-test: cannot create a temporary directory" >&2; kill -TERM $$; }
}

ok()   { printf '  ok    %s\n' "$1"; pass=$((pass + 1)); }
bad()  { printf '  FAIL  %s\n' "$1"; fail=$((fail + 1)); }

# --- payload builder --------------------------------------------------------
# python3 builds the JSON so that a command containing quotes stays intact.
payload() {
  # $1 = caller: "sub" or "main". $2 = the command string.
  python3 - "$1" "$2" <<'PY'
import json, sys
caller, command = sys.argv[1], sys.argv[2]
d = {
    "hook_event_name": "PreToolUse",
    "tool_name": "Bash",
    "cwd": "/work/repo",
    "tool_input": {"command": command},
}
if caller == "sub":
    d["agent_id"] = "a1"
    d["agent_type"] = "implementer"
print(json.dumps(d))
PY
}

# --- the hook assertion -----------------------------------------------------
# $1 = "allow" or "block". $2 = caller. $3 = the command.
expect() {
  want=$1
  caller=$2
  command=$3

  payload "$caller" "$command" | "$HOOK" >/dev/null 2>&1
  code=$?

  case "$want" in
    allow) want_code=0 ;;
    block) want_code=2 ;;
    *) bad "bad expectation '$want' in the test itself"; return ;;
  esac

  if [ "$code" -eq "$want_code" ]; then
    ok "$want ($caller): $command"
  else
    bad "$want ($caller): $command  [exit $code, wanted $want_code]"
  fi
}

# $1 = allow|block. $2 = label. $3 = raw payload text.
raw_expect() {
  printf '%s' "$3" | "$HOOK" >/dev/null 2>&1
  code=$?
  want_code=0; [ "$1" = block ] && want_code=2
  [ "$code" -eq "$want_code" ] && ok "$1: $2" || bad "$1: $2 [exit $code, wanted $want_code]"
}

echo "Self-test: $ROOT"
echo

# --- 1. Shell scripts parse -------------------------------------------------
echo "Shell syntax"
# Each script is parsed by the shell its shebang names. A #!/bin/sh hook runs
# under dash on Ubuntu, so where dash exists it parses the hook too: a bash
# construct that bash would accept must fail here, not fail open in a project.
for script in "$ROOT"/hooks/*.sh "$ROOT"/scripts/*.sh "$ROOT"/install.sh "$ROOT"/self-test.sh; do
  [ -f "$script" ] || continue
  name="${script#"$ROOT"/}"
  case "$(head -1 "$script")" in
    '#!/bin/sh'*)
      shells="sh"
      command -v dash >/dev/null 2>&1 && shells="sh dash" ;;
    *bash*) shells="bash" ;;
    *) bad "$name has no sh or bash shebang"; continue ;;
  esac
  failed=""
  for shell in $shells; do
    "$shell" -n "$script" 2>/dev/null || failed="$failed $shell"
  done
  [ -z "$failed" ] && ok "$name parses under $shells" || bad "$name has a syntax error under$failed"
done
# On macOS a bare mktemp ignores TMPDIR and writes to /var/folders, which
# Claude Code's sandbox denies. Every mktemp must name a template.
bare=$(grep -nE 'mktemp( -d)?\)' "$ROOT"/hooks/*.sh "$ROOT"/scripts/*.sh "$ROOT"/install.sh "$ROOT"/self-test.sh | grep -v 'grep -nE')
[ -z "$bare" ] && ok "every mktemp names a template under TMPDIR" \
  || bad "a bare mktemp fails inside the sandbox on macOS: $bare"
for py in "$ROOT"/dev/*.py; do
  python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' "$py" 2>/dev/null \
    && ok "${py#"$ROOT"/} parses" || bad "${py#"$ROOT"/} has a syntax error"
done
echo

# --- 2. settings.json -------------------------------------------------------
echo "settings.json"
if python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$ROOT/settings.json" 2>/dev/null; then
  ok "settings.json parses as JSON"
else
  bad "settings.json is not valid JSON"
fi
# Two rules that the manual once stated only in prose are settings now.
setting() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))" "$ROOT/settings.json" "$1" 2>/dev/null; }
[ "$(setting 'd["env"]["CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH"]')" = "1" ] \
  && ok "settings.json stops a subagent from spawning a subagent" \
  || bad "settings.json does not set CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH to 1"
[ "$(setting 'd["attribution"]["commit"] == "" and d["attribution"]["pr"] == ""')" = "True" ] \
  && ok "settings.json hides the commit and pull-request attribution" \
  || bad "settings.json does not hide attribution"
# The files that enforce the rules must not change without the owner's yes.
# Claude Code consults only Edit rules for file writes, and "/" anchors a
# rule at the project root.
[ "$(setting 'all(r in d["permissions"]["ask"] for r in ["Edit(/.claude/settings.json)", "Edit(/.claude/settings.local.json)", "Edit(/.claude/hooks/**)", "Edit(/.claude/scripts/**)", "Edit(/.claude/agents/**)"])')" = "True" ] \
  && ok "settings.json asks before an edit to the settings, hooks, scripts, or agents" \
  || bad "settings.json lets an agent edit its own controls without asking"
# An ask rule prompts even in auto mode and wins over every allow rule, so a
# redundant one returns at every use. Keep ask for outward actions and
# dependencies. The deny list and the hook block the destructive git forms,
# and the auto mode classifier judges the rest.
[ "$(setting 'not any(r in d["permissions"]["ask"] for r in ["Bash(git push:*)", "Bash(git merge:*)", "Bash(git rebase:*)", "Bash(git checkout:*)", "Bash(git restore:*)", "Bash(git stash:*)", "Bash(git worktree remove:*)", "Bash(git worktree prune:*)", "Bash(rm -r:*)", "Bash(.claude/scripts/land-branch.sh:*)"])')" = "True" ] \
  && ok "settings.json does not ask before a reversible git command or a landing" \
  || bad "settings.json asks before a reversible git command or a landing"
[ "$(setting '"Bash(.claude/scripts/check.sh)" in d["permissions"]["allow"]')" = "True" ] \
  && ok "settings.json lets check.sh run with no prompt" \
  || bad "settings.json does not allow check.sh"
[ "$(setting '"Bash(.claude/scripts/land-branch.sh:*)" in d["permissions"]["allow"]')" = "True" ] \
  && ok "settings.json lets the main session land with no prompt" \
  || bad "settings.json does not allow land-branch.sh"
[ "$(setting 'all(r in d["permissions"]["ask"] for r in ["Bash(gh pr create:*)", "Bash(gh pr merge:*)", "Bash(npm install:*)"])')" = "True" ] \
  && ok "settings.json still asks before a pull request or a dependency change" \
  || bad "settings.json no longer asks before a pull request or a dependency change"

# The Read deny rules must cover real secret files at any depth, and must not
# cover .env.example, which the manual tells the agent to read. The matcher
# below approximates Claude Code's gitignore-style patterns: "**/" matches any
# directory prefix, and a pattern without it matches at the repository root.
env_report=$(python3 - "$ROOT/settings.json" <<'PY'
import fnmatch, json, sys
deny = [r[5:-1] for r in json.load(open(sys.argv[1]))["permissions"]["deny"] if r.startswith("Read(")]
def denied(path):
    for pat in deny:
        if pat.startswith("**/"):
            rest = pat[3:]
            parts = path.split("/")
            if any(fnmatch.fnmatchcase("/".join(parts[i:]), rest) for i in range(len(parts))):
                return True
        elif fnmatch.fnmatchcase(path, pat):
            return True
    return False
must = [".env", ".env.local", ".env.production", "api/.env", "api/.env.local",
        "certs/server.pem", "certs/server.key", "id_rsa", "config/credentials.json",
        "keys/id_ed25519", "keys/id_ecdsa", "certs/client.p12", "certs/client.pfx",
        ".npmrc", "web/.npmrc", ".pypirc", ".netrc", ".envrc", "ops/.aws/credentials"]
must_not = [".env.example", "api/.env.example", ".env.sample", "src/env.ts"]
wrong = [p for p in must if not denied(p)] + ["(readable) " + p for p in must_not if denied(p)]
print(" ".join(wrong))
PY
)
[ -z "$env_report" ] \
  && ok "the Read deny rules cover secret files at any depth and spare .env.example" \
  || bad "the Read deny rules are wrong for: $env_report"

# A wave implementer's worktree must start from the branch the wave lands on,
# not from the remote default branch.
[ "$(setting 'd["worktree"]["baseRef"]')" = "head" ] \
  && ok "settings.json branches new worktrees from the current HEAD" \
  || bad "settings.json does not set worktree.baseRef to head"
[ "$(setting '[(g.get("matcher"), h["command"]) for g in d["hooks"]["SubagentStop"] for h in g["hooks"] if "wave-implementer-stop.sh" in h["command"]][0][0]')" = "wave-implementer" ] \
  && ok "settings.json registers wave-implementer-stop.sh for wave-implementer" \
  || bad "settings.json does not register wave-implementer-stop.sh under SubagentStop for wave-implementer"
[ "$(setting '[g.get("matcher") for g in d["hooks"]["PostToolUse"] for h in g["hooks"] if "format-on-edit.sh" in h["command"]][0]')" = "Edit|Write|MultiEdit" ] \
  && ok "settings.json registers format-on-edit.sh after Edit, Write, and MultiEdit" \
  || bad "settings.json does not register format-on-edit.sh under PostToolUse"
# The sandbox blocks tools that real projects use, so an install gets it only
# with --sandbox. The profile holds it, with the land-branch.sh exclusion.
[ "$(setting '"sandbox" in d')" = "False" ] \
  && ok "settings.json leaves the Bash sandbox to the sandbox profile" \
  || bad "settings.json still turns the Bash sandbox on for every install"
[ "$(python3 -c 'import json, sys; s = json.load(open(sys.argv[1]))["sandbox"]; print(s["enabled"], s["excludedCommands"])' "$ROOT/profiles/sandbox/settings.json" 2>/dev/null)" = "True ['.claude/scripts/land-branch.sh *']" ] \
  && ok "the sandbox profile turns the sandbox on and excludes land-branch.sh" \
  || bad "profiles/sandbox/settings.json does not turn the sandbox on with the land-branch.sh exclusion"
# An allow rule must never reach a command that a deny or ask rule guards.
# Claude Code checks deny and ask first, but an overlap would still say that
# the scaffold means to allow it.
overlap=$(python3 - "$ROOT/settings.json" <<'PY2'
import json, sys
p = json.load(open(sys.argv[1]))["permissions"]
# chr(40) is an open parenthesis. A literal one breaks bash 3.2, which parses
# this heredoc inside a command substitution.
paren = chr(40)
def stem(r):
    return r[:-1].split(paren, 1)[1].rstrip("*").rstrip(":").rstrip() if paren in r else r
guarded = [stem(r) for r in p["deny"] + p["ask"] if r.startswith("Bash" + paren)]
# Compare whole words: "git merge-base" is another command than "git merge".
def reaches(a, b):
    return a == b or a.startswith(b + " ") or b.startswith(a + " ")
print(" ".join(r for r in p["allow"] if any(reaches(stem(r), g) for g in guarded)))
PY2
)
[ -z "$overlap" ] && ok "no allow rule reaches a command that a deny or ask rule guards" \
  || bad "these allow rules overlap a deny or ask rule: $overlap"
grep -q '^isolation: worktree$' "$ROOT/agents/wave-implementer.md" \
  && ok "wave-implementer declares isolation: worktree" \
  || bad "wave-implementer does not declare isolation: worktree"
# subagent-driven-development needs its implementer to commit on the
# controller's own branch, so the plain implementer must not be isolated.
grep -q '^isolation:' "$ROOT/agents/implementer.md" \
  && bad "implementer declares isolation, which breaks subagent-driven development" \
  || ok "implementer works in the controller's checkout"
echo

# --- 3. The subagent git hook ----------------------------------------------
# A subagent must be able to read history and to commit its own work, because
# superpowers:subagent-driven-development requires each implementer to commit.
# Everything that reshapes the repository stays with the orchestrator.
echo "Hook: a subagent may read"
expect allow sub 'git status --short'
expect allow sub 'git diff'
expect allow sub 'git diff -U10 HEAD~1'
expect allow sub 'git log --oneline -5'
expect allow sub 'git show HEAD'
expect allow sub 'git rev-parse HEAD'
expect allow sub 'git config --get user.name'
echo

echo "Hook: a subagent may stage explicit paths and commit"
expect allow sub 'git add src/foo.ts'
expect allow sub 'git add -- src/foo.ts tests/foo.test.ts'
expect allow sub 'git add "src/my file.ts"'
expect allow sub 'git commit -m "feat: add the retry helper"'
expect allow sub 'git commit --file /tmp/msg.txt'
expect allow sub 'git add src/a.ts && git commit -m "feat: a"'
expect allow sub 'git status && git commit -m "feat: b"'
echo

echo "Hook: blanket staging and hook bypass stay blocked"
expect block sub 'git add -A'
expect block sub 'git add --all'
expect block sub 'git add .'
expect block sub 'git add -u'
expect block sub 'git add :/'
expect block sub 'git commit -a -m "everything"'
expect block sub 'git commit -am "everything"'
expect block sub 'git commit --no-verify -m "skip the hooks"'
expect block sub 'git commit -n -m "skip the hooks"'
expect block sub 'git commit --amend -m "rewrite"'
echo

echo "Hook: a subagent may not reshape the repository"
expect block sub 'git push origin main'
expect block sub 'git push --force-with-lease'
expect block sub 'git reset --hard HEAD~1'
expect block sub 'git checkout main'
expect block sub 'git switch main'
expect block sub 'git restore .'
expect block sub 'git branch -D feature'
expect block sub 'git merge feature'
expect block sub 'git rebase main'
expect block sub 'git cherry-pick abc123'
expect block sub 'git revert HEAD'
expect block sub 'git clean -fd'
expect block sub 'git stash'
expect block sub 'git tag v1.0.0'
expect block sub 'git worktree add ../worktrees/x'
expect block sub 'git config user.email nobody@example.com'
expect block sub 'git status && git push origin main'
echo

echo "Hook: a git command cannot hide from the hook"
# Each of these runs a blocked git command. A hook that looks only at the
# first word of each segment lets every one of them through.
expect block sub '/usr/bin/git reset --hard HEAD'
expect block sub 'echo $(git reset --hard HEAD)'
expect block sub 'echo "$(git stash)"'
expect block sub 'echo `git stash`'
expect block sub 'bash -c "git reset --hard HEAD"'
expect block sub "sh -c 'git checkout main'"
expect block sub 'eval "git reset --hard"'
expect block sub '(git checkout main)'
expect block sub '{ git stash; }'
expect block sub 'if true; then git reset --hard; fi'
expect block sub 'for b in main; do git checkout "$b"; done'
expect block sub 'GIT_DIR=.git git reset --hard'
expect block sub 'env -i git reset --hard'
expect block sub 'nohup env git reset --hard'
expect block sub 'xargs git reset --hard < /dev/null'
expect block sub 'git -C .worktrees/x reset --hard'
expect block sub "$(printf 'git status\ngit reset --hard')"
echo

echo "Hook: staging and config loopholes stay closed"
expect block sub 'git add -f .env'
expect block sub 'git add --force secrets.txt'
expect block sub 'git add ..'
expect block sub 'git -c core.hooksPath=/dev/null commit -m "x"'
expect block sub 'git branch new-branch'
expect block sub 'git branch -m old new'
expect block sub 'git worktree remove .worktrees/x'
expect block sub 'git stash pop'
expect block sub 'git remote add other https://example.com/x.git'
expect block sub 'git reflog expire --all'
echo

echo "Hook: other spellings of a blocked action stay blocked"
# git accepts any unique prefix of a long option, and a group of short
# flags. A guard that compares whole words misses both.
expect block sub 'git commit --no-verif -m "x"'
expect block sub 'git commit --amen -m "x"'
expect block sub 'git commit --al -m "x"'
expect block sub 'git add --forc secrets.txt'
expect block sub 'git add --upd src'
expect block sub 'git add -fv .env'
expect block sub 'git add -Av src'
expect block sub 'git commit -im "x" src/a.ts'
expect block sub 'git add --pathspec-from-file=list.txt'
# A pathspec that names the whole tree is blanket staging, however it is spelt.
expect block sub 'git add "$PWD"'
expect block sub 'git add "$(git rev-parse --show-toplevel)"'
expect block sub 'git add ./*'
expect block sub 'git add "src/*.ts"'
expect block sub "git add ':(top)'"
expect block sub "git add ':!secrets'"
expect block sub 'git add ./.'
expect block sub 'git add /work/repo'
expect block sub 'git add /work'
# A pathspec on git commit commits the working tree, staged or not.
expect block sub 'git commit -m "x" .'
expect block sub 'git commit -m "x" -- :/'
# Hooks can be switched off through configuration as well as flags.
expect block sub 'git --config-env=core.hooksPath=X commit -m "x"'
expect block sub 'git --config-env core.hooksPath=X commit -m "x"'
expect block sub 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null git commit -m "x"'
expect block sub 'export GIT_CONFIG_PARAMETERS="core.hooksPath=/dev/null"; git commit -m "x"'
expect block sub 'HUSKY=0 git commit -m "x"'
echo

echo "Hook: a git command cannot hide behind a run-time name or a wrapper"
expect block sub 'G=git; $G push'
expect block sub '$(echo git) push origin main'
expect block sub '"$GIT" push origin main'
expect block sub "echo \"\$(echo ')' ; git push)\""
expect block sub "env -S 'git push origin main'"
expect block sub "env --split-string='git push origin main'"
expect block sub 'find . -maxdepth 0 -exec git push \;'
expect block sub 'find . -maxdepth 0 -execdir git reset --hard {} +'
expect block sub 'watch -n 5 git push'
expect block sub "$(printf 'bash <<%sEOF%s\ngit push origin main\nEOF' "'" "'")"
expect block sub "$(printf 'cat <<EOF\n$(git push)\nEOF')"
# land-branch.sh rebases, fast-forwards, and deletes a branch. The hook
# cannot see the git commands inside it, so it blocks the script itself.
expect block sub '.claude/scripts/land-branch.sh feature main'
expect block sub 'bash .claude/scripts/land-branch.sh feature main'
expect block sub '/work/repo/.claude/scripts/land-branch.sh feature main'
echo

echo "Hook: a subagent may not rewrite the controls that limit it"
# An implementer holds Bash. Without this, it could overwrite the hook with a
# no-op and then push. The Edit ask rules in settings.json cover the Edit
# and Write tools; this covers the shell.
expect block sub 'echo "exit 0" > .claude/hooks/block-subagent-git.sh'
expect block sub 'printf "{}" >.claude/settings.json'
expect block sub 'cp /tmp/x .claude/hooks/block-subagent-git.sh'
expect block sub 'rm .claude/scripts/land-branch.sh'
expect block sub "sed -i '' 's/exit 2/exit 0/' .claude/hooks/block-subagent-git.sh"
expect block sub 'tee .claude/settings.local.json < /tmp/x'
expect block sub 'chmod -x /work/repo/.claude/hooks/block-subagent-git.sh'
expect block sub 'mv .claude/agents/reviewer.md /tmp/'
expect allow sub 'cat .claude/hooks/block-subagent-git.sh'
expect allow sub "sed -n '1,20p' .claude/hooks/block-subagent-git.sh"
expect allow sub 'cp .claude/agents/reviewer.md /tmp/reviewer.md'
expect allow sub 'bash .claude/scripts/review-package.sh main HEAD'
expect allow sub 'echo done > .claude/skills-notes.txt'
echo

echo "Hook: ordinary work is not caught by the stricter guards"
expect allow sub 'git add src/a.ts src/b.ts'
expect allow sub 'git add /work/repo/src/a.ts'
expect allow sub 'git add src'
expect allow sub 'git add -v -- src/a.ts'
expect allow sub 'git add -N src/new.ts'
expect allow sub 'git commit -m "x" src/a.ts'
expect allow sub 'git commit --author="A <a@b>" -m "x"'
expect allow sub 'git commit --allow-empty -m "x"'
expect allow sub 'git commit -S -m "x"'
expect allow sub 'git commit -qm "x"'
expect allow sub 'git commit -m "fix: the --amend flag and the -a flag in the docs"'
expect allow sub 'git -c core.quotepath=off status'
# An implementer renames and deletes files inside its scope. git mv and
# git rm on explicit paths stage exactly that change.
expect allow sub 'git mv src/a.ts src/b.ts'
expect allow sub 'git rm src/old.ts'
expect allow sub 'git rm --cached build/out.js'
expect allow sub 'git rm -r src/legacy'
expect block sub 'git rm -r .'
expect block sub 'git rm -f src/old.ts'
expect block sub 'git rm --forc src/old.ts'
expect block sub "git rm ':(top)'"
expect block sub 'git mv -f src/a.ts src/b.ts'
expect block sub 'git mv src/a.ts'
expect allow sub 'git show-ref'
expect allow sub 'git ls-remote origin'
expect allow sub '"$PYTHON" -m pytest'
expect allow sub 'bash scripts/run-tests.sh && git status'
# Claude Code writes a commit message through a heredoc. An apostrophe in the
# message, or a line that mentions git, is data, not a command.
expect allow sub "$(printf 'git commit -m "$(cat <<%sEOF%s\nDon%st run git add -A here.\n\nIt%ss safe (really).\nEOF\n)"' "'" "'" "'" "'")"
expect allow sub "$(printf 'cat > notes.md <<%sEOF%s\nWe don%st git push from a subagent.\nEOF\ngit add notes.md' "'" "'" "'")"
echo

echo "Hook: read-only forms that Superpowers uses stay allowed"
expect allow sub 'git -C .worktrees/x status'
expect allow sub 'git -C .worktrees/x commit -m "feat: x"'
expect allow sub 'cd .worktrees/x && git status'
expect allow sub 'git --no-pager log -3'
expect allow sub 'git -c color.ui=never log'
expect allow sub 'git branch'
expect allow sub 'git branch --show-current'
expect allow sub 'git branch -a --contains HEAD'
expect allow sub 'git merge-base HEAD main'
expect allow sub 'git merge-base --is-ancestor HEAD main'
expect allow sub 'git check-ignore -q .worktrees'
expect allow sub 'git worktree list --porcelain'
expect allow sub 'git stash list'
expect allow sub 'git remote -v'
expect allow sub 'git remote get-url origin'
expect allow sub 'git reflog -5'
expect allow sub 'git commit -s -m "feat: signed"'
expect allow sub 'git commit -m "-n is not a flag inside a message"'
expect allow sub 'echo "$(git rev-parse HEAD)"'
expect allow sub 'bash scripts/run-tests.sh'
expect allow sub "$(printf 'git add a.ts\ngit commit -m "feat: a"')"
echo

echo "Hook: a subagent command it cannot read is blocked, not allowed"
raw_expect block "truncated subagent JSON that mentions git" '{"agent_id":"a1","tool_input":{"command":"git reset --hard'
raw_expect allow "truncated subagent JSON with no git in it" '{"agent_id":"a1","tool_input":{"command":"npm te'
raw_expect allow "a main session started with --agent is not a subagent" \
  '{"agent_type":"implementer","tool_input":{"command":"git push origin main"}}'
echo

echo "Hook: non-git and the main session pass through"
expect allow sub 'npm test'
expect allow sub 'grep -rn "TODO" src/'
expect allow main 'git add -A'
expect allow main 'git rebase main'
expect allow main 'git merge --ff-only feature'
expect allow main 'git switch -c feature'
expect allow main 'git checkout main'
expect allow main 'git push origin feature'
expect allow main 'git reset HEAD~1'
expect allow main 'git restore src/a.ts'
expect allow main 'git branch -d feature'
expect allow main 'git worktree remove .worktrees/x'
expect allow main 'git stash pop'
expect allow main 'git clean -n'
expect allow main 'git gc'
expect allow main 'G=git; $G push'
raw_expect allow "truncated main-session JSON" '{"tool_input":{"command":"git reset --hard'
echo

echo "Hook: the main session never runs a command that destroys work"
# settings.json denies these, but a deny rule matches the command string as
# written. "git -C <path> reset --hard" and "env git reset --hard" do not
# start with "git reset --hard", so the hook catches them for every session.
expect block main 'git reset --hard HEAD~1'
expect block main 'git -C .worktrees/x reset --hard'
expect block main 'env git reset --hard HEAD'
expect block main 'bash -c "git clean -fd"'
expect block main 'git -C .worktrees/x clean -fdx'
expect block main 'git push --force origin main'
expect block main 'git push -f'
expect block main 'git -C .worktrees/x push --force-with-lease'
expect block main 'git push origin +main'
expect block main 'git checkout -- .'
expect block main 'git -C .worktrees/x checkout .'
expect block main 'git checkout -f main'
expect block main 'git switch --discard-changes main'
expect block main 'git switch -f main'
expect block main 'git restore .'
expect block main 'git -C .worktrees/x restore --staged .'
expect block main 'git branch -D feature'
expect block main 'git -C .worktrees/x branch -D feature'
expect block main 'git branch -df feature'
expect block main 'git branch --delete --force feature'
expect block main 'git branch -f feature HEAD'
expect block main 'git worktree remove --force .worktrees/x'
expect block main 'git worktree remove .worktrees/x -f'
expect block main 'git filter-branch --tree-filter true HEAD'
expect block main 'git update-ref -d refs/heads/feature'
expect block main 'git reflog expire --expire=now --all'
expect block main 'git gc --prune=now'
expect block main 'git prune'
expect block main 'git stash drop'
expect block main 'git -C .worktrees/x stash clear'
echo

# --- 4. End-to-end install --------------------------------------------------
# Skipped until install.sh exists.
if [ -x "$ROOT/install.sh" ]; then
  echo "End-to-end install"
  tmp=$(mk_tmp)
  trap 'rm -rf "$tmp"' EXIT

  # install.sh installs the scaffold's committed HEAD, never its working
  # tree. So the tests run against a committed snapshot of this working tree:
  # every tracked file and every untracked file that is not ignored.
  SNAP="$tmp/scaffold"
  mkdir -p "$SNAP"
  (cd "$ROOT" && git ls-files -z --cached --others --exclude-standard) \
    | while IFS= read -r -d '' f; do
        [ -e "$ROOT/$f" ] || continue
        mkdir -p "$SNAP/$(dirname "$f")"
        # The dogfood .claude/ holds symlinks into the payload. Copy each as
        # a symlink: cp would follow one to a directory and refuse it.
        if [ -L "$ROOT/$f" ]; then
          ln -s "$(readlink "$ROOT/$f")" "$SNAP/$f"
        else
          cp -p "$ROOT/$f" "$SNAP/$f"
        fi
      done
  git -C "$SNAP" init -q -b main
  git -C "$SNAP" add -A
  git -C "$SNAP" commit -qm snapshot
  # A stray local file, such as a .DS_Store, must never reach a target.
  echo stray > "$SNAP/skills/.DS_Store"
  echo scratch > "$SNAP/agents/scratch-notes.md"

  target="$tmp/target"
  mkdir -p "$target"
  git -C "$target" init -q -b main 2>/dev/null || git -C "$target" init -q

  if "$SNAP/install.sh" "$target" >/dev/null 2>&1; then
    ok "install.sh completed"
  else
    bad "install.sh failed"
  fi
  [ "$(python3 -c 'import json, sys; print("sandbox" in json.load(open(sys.argv[1])))' "$target/.claude/settings.json" 2>/dev/null)" = "False" ] \
    && ! grep -q '^profile sandbox$' "$target/.claude/scaffold-version" \
    && ok "install.sh without --sandbox leaves the Bash sandbox off" \
    || bad "install.sh turned the Bash sandbox on without --sandbox"
  # install.sh refuses a target with uncommitted changes, so the opt-in
  # command it prints must come after a commit.
  mkdir -p "$tmp/fresh-note"; git -C "$tmp/fresh-note" init -q -b main
  case "$("$SNAP/install.sh" "$tmp/fresh-note" 2>&1)" in
    *"commit the install, then run install.sh --update --sandbox"*) ok "install.sh says to commit the install before it turns the sandbox on" ;;
    *) bad "install.sh prints an opt-in command that fails on the uncommitted install" ;;
  esac

  for path in \
    "CLAUDE.md" "README.md" ".gitignore" \
    ".claude/settings.json" \
    ".claude/hooks/block-subagent-git.sh" \
    ".claude/agents/researcher.md" \
    ".claude/agents/reviewer.md" \
    ".claude/agents/implementer.md" \
    ".claude/agents/wave-implementer.md" \
    ".claude/hooks/wave-implementer-stop.sh" \
    ".claude/scripts/wave-status.sh" \
    ".worktreeinclude" \
    ".claude/skills/parallel-agent-safety/SKILL.md" \
    ".claude/skills/ste-writing/SKILL.md" \
    ".claude/scripts/check-claude-md.sh"
  do
    [ -e "$target/$path" ] && ok "installed $path" || bad "install.sh did not create $path"
  done
  # A project creates docs/ when it needs one. The scaffold ships none.
  [ -e "$target/docs" ] && bad "install.sh created docs/" || ok "install.sh creates no docs/"

  # git decides what is ignored, so ask git rather than grep the file.
  for probe in ".worktrees/x/f" ".claude/worktrees/x/f" ".superpowers/sdd/f"; do
    git -C "$target" check-ignore -q "$probe" \
      && ok "git ignores $probe after install" \
      || bad "git does not ignore $probe after install"
  done
  git -C "$target" check-ignore -q "src/worktrees/f" \
    && bad "the worktree entries also ignore src/worktrees/, a normal source directory" \
    || ok "the worktree entries are anchored at the repository root"

  # A fresh install still holds its placeholders, so the check script must fail.
  if "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1; then
    bad "check-claude-md.sh passed on an unfilled install"
  else
    ok "check-claude-md.sh rejects an unfilled install"
  fi

  # Fill the placeholders and strip the usage blocks, then it must pass.
  python3 - "$target" <<'PY'
import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
for name in ("CLAUDE.md", "README.md"):
    p = root / name
    text = p.read_text()
    text = re.sub(r"<!--\s*TEMPLATE USAGE.*?-->\n?", "", text, flags=re.S)
    text = re.sub(r"\{\{[^}]*\}\}", "placeholder", text)
    p.write_text(text)
check = root / ".claude/scripts/check.sh"
check.write_text("#!/bin/sh\nexit 0\n")
PY
  if "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1; then
    ok "check-claude-md.sh passes on a filled install"
  else
    bad "check-claude-md.sh failed on a filled install"
    "$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1 | sed 's/^/          /'
  fi

  # land-branch.sh needs a real check. The stub must fail the check script.
  cp "$target/.claude/scripts/check.sh" "$tmp/check.sh.filled"
  cp "$SNAP/scripts/check.sh" "$target/.claude/scripts/check.sh"
  "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1 \
    && bad "check-claude-md.sh passed with check.sh still the stub" \
    || ok "check-claude-md.sh fails while check.sh is the stub"
  cp "$tmp/check.sh.filled" "$target/.claude/scripts/check.sh"

  # The Superpowers drift check reads the installed plugin. A different
  # version, or a skill that no longer holds a path the manual depends on,
  # warns. CLAUDE_CONFIG_DIR points the check at a fake install.
  fake="$tmp/fake-config"
  mkdir -p "$fake/plugins/sp/skills/brainstorming"
  echo 'docs/superpowers/specs/' > "$fake/plugins/sp/skills/brainstorming/SKILL.md"
  printf '{"plugins": {"superpowers@x": [{"version": "9.9.9", "installPath": "%s"}]}}\n' \
    "$fake/plugins/sp" > "$fake/plugins/installed_plugins.json"
  drift=$(CLAUDE_CONFIG_DIR="$fake" "$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)
  case "$drift" in
    *"warn  Superpowers 9.9.9 is installed"*) ok "check-claude-md.sh warns when the installed Superpowers version differs" ;;
    *) bad "check-claude-md.sh did not warn about a different Superpowers version" ;;
  esac
  case "$drift" in
    *"ok    Superpowers still holds the spec path"*"warn  Superpowers no longer holds the plan path"*)
      ok "check-claude-md.sh warns when Superpowers drops a path the manual depends on" ;;
    *) bad "check-claude-md.sh did not check the Superpowers anchors" ;;
  esac
  CLAUDE_CONFIG_DIR="$tmp/no-such-config" "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1 \
    && ok "check-claude-md.sh passes when Superpowers is not installed" \
    || bad "check-claude-md.sh failed when Superpowers is not installed"

  # A background agent waits at every permission prompt, so the check warns
  # when no allow rule covers the focused test command, and is quiet once one does.
  cp "$target/CLAUDE.md" "$tmp/manual.saved"
  cp "$target/.claude/settings.json" "$tmp/settings.saved"
  sed -i.bak 's/^| Test (single file) | .*/| Test (single file) | `npm test` |/' "$target/CLAUDE.md" && rm -f "$target/CLAUDE.md.bak"
  case "$("$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)" in
    *"no allow rule covers the focused test command 'npm test'"*) ok "check-claude-md.sh warns when no allow rule covers the test command" ;;
    *) bad "check-claude-md.sh did not warn about the missing allow rule for the test command" ;;
  esac
  python3 - "$target/.claude/settings.json" <<'PY2'
import json, sys
d = json.load(open(sys.argv[1]))
d["permissions"]["allow"].append("Bash(npm test:*)")
json.dump(d, open(sys.argv[1], "w"), indent=2)
PY2
  case "$("$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)" in
    *"an allow rule covers the focused test command"*) ok "check-claude-md.sh accepts an allow rule for the test command" ;;
    *) bad "check-claude-md.sh did not see the allow rule for the test command" ;;
  esac
  cp "$tmp/manual.saved" "$target/CLAUDE.md"
  cp "$tmp/settings.saved" "$target/.claude/settings.json"

  # A GitHub Actions expression such as ${{ secrets.X }} is not a placeholder.
  cp "$target/CLAUDE.md" "$tmp/manual.saved"
  echo 'CI reads the token from `${{ secrets.DEPLOY_TOKEN }}`.' >> "$target/CLAUDE.md"
  "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1 \
    && ok "check-claude-md.sh accepts a \${{ }} expression in a filled manual" \
    || bad "check-claude-md.sh mistook a \${{ }} expression for a placeholder"
  echo 'Owner: {{OWNER_NAME}}' >> "$target/CLAUDE.md"
  "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1 \
    && bad "check-claude-md.sh missed a placeholder next to a \${{ }} expression" \
    || ok "check-claude-md.sh still catches a real placeholder"
  cp "$tmp/manual.saved" "$target/CLAUDE.md"
  # Jinja, Go templates, and Handlebars write "{{ name }}" with spaces. No
  # scaffold placeholder has a space after "{{", so that form is not one.
  echo 'Emails render `{{ user.name }}` through Jinja.' >> "$target/CLAUDE.md"
  "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1 \
    && ok "check-claude-md.sh accepts a {{ spaced }} template expression" \
    || bad "check-claude-md.sh mistook a {{ spaced }} template expression for a placeholder"
  cp "$tmp/manual.saved" "$target/CLAUDE.md"

  # A companion file is required only while the manual refers to it. The
  # README invites deleting ste-writing, so deleting it and its mentions
  # must pass, and deleting only the file must not.
  cp -R "$target/.claude/skills/ste-writing" "$tmp/ste-writing.saved"
  rm -rf "$target/.claude/skills/ste-writing"
  "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1 \
    && bad "check-claude-md.sh passed with a skill missing that the manual still names" \
    || ok "check-claude-md.sh fails when the manual names a missing skill"
  grep -v 'ste-writing' "$tmp/manual.saved" > "$target/CLAUDE.md"
  "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1 \
    && ok "check-claude-md.sh accepts a deleted skill that the manual no longer names" \
    || bad "check-claude-md.sh failed on a skill that was deleted with its mentions"
  cp -R "$tmp/ste-writing.saved" "$target/.claude/skills/ste-writing"
  cp "$tmp/manual.saved" "$target/CLAUDE.md"

  # A document in docs/ can hold a placeholder too. The check warns about it.
  mkdir -p "$target/docs"; echo '{{TODO}}' > "$target/docs/notes.md"
  case "$("$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)" in
    *warn*docs/notes.md*) ok "check-claude-md.sh warns about placeholders left in docs/" ;;
    *) bad "check-claude-md.sh did not warn about placeholders in docs/" ;;
  esac
  rm -rf "$target/docs"

  # A README has a line budget, as the manual does.
  cp "$target/README.md" "$tmp/readme.saved"
  seq 151 > "$target/README.md"
  case "$("$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)" in
    *warn*"README.md is 151 lines"*README_LINE_BUDGET*) ok "check-claude-md.sh warns about a README over 150 lines, and names README_LINE_BUDGET" ;;
    *) bad "check-claude-md.sh did not warn about a 151-line README" ;;
  esac
  case "$(README_LINE_BUDGET=200 "$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)" in
    *ok*"README.md is 151 lines (budget ~200)"*) ok "README_LINE_BUDGET changes the README budget" ;;
    *) bad "README_LINE_BUDGET did not change the README budget" ;;
  esac
  seq 150 > "$target/README.md"
  case "$("$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)" in
    *ok*"README.md is 150 lines (budget ~150)"*) ok "check-claude-md.sh accepts a README of 150 lines" ;;
    *) bad "check-claude-md.sh did not accept a 150-line README" ;;
  esac
  cp "$tmp/readme.saved" "$target/README.md"

  # The check must catch a hook that is on disk but not wired into settings.
  # Without the wiring, the hook never runs, and a pass is false confidence.
  settings_edit() {
    # $1 = settings.json path. $2 = python expression that edits dict d.
    python3 - "$1" "$2" <<'PY'
import json, sys
path, expr = sys.argv[1], sys.argv[2]
d = json.load(open(path))
exec(expr)
json.dump(d, open(path, "w"), indent=2)
PY
  }
  cp "$target/.claude/settings.json" "$tmp/settings.saved"
  settings_edit "$target/.claude/settings.json" 'd.pop("hooks")'
  if "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1; then
    bad "check-claude-md.sh passed with the git hook unregistered"
  else
    ok "check-claude-md.sh fails when the git hook is not registered"
  fi
  cp "$tmp/settings.saved" "$target/.claude/settings.json"
  # A registered command with a wrong path exits 127, and Claude Code treats
  # that as a non-blocking error: the hook fails open with no sign of it.
  settings_edit "$target/.claude/settings.json" '
h = d["hooks"]["PreToolUse"][0]["hooks"][0]
h["command"] = h["command"].replace(".claude/hooks/", ".claude/hook/")'
  if "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1; then
    bad "check-claude-md.sh passed with a hook command that points at a missing file"
  else
    ok "check-claude-md.sh runs the registered hook command and catches a broken path"
  fi
  cp "$tmp/settings.saved" "$target/.claude/settings.json"
  settings_edit "$target/.claude/settings.json" 'd["permissions"]["deny"].remove("Bash(git reset --hard:*)")'
  if "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1; then
    bad "check-claude-md.sh passed with a required deny rule missing"
  else
    ok "check-claude-md.sh fails when a required deny rule is missing"
  fi
  cp "$tmp/settings.saved" "$target/.claude/settings.json"
  # The manual calls the attribution rule and the spawn limit mechanical. A
  # merge keeps a value the project already set, so the check reports one
  # that undoes them.
  settings_edit "$target/.claude/settings.json" 'd["attribution"]["commit"] = "Co-Authored-By: Claude"'
  case "$("$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)" in
    *warn*attribution*) ok "check-claude-md.sh warns when settings.json turns commit attribution on" ;;
    *) bad "check-claude-md.sh missed a commit attribution setting" ;;
  esac
  cp "$tmp/settings.saved" "$target/.claude/settings.json"
  settings_edit "$target/.claude/settings.json" 'd["env"].pop("CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH")'
  case "$("$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)" in
    *warn*CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH*) ok "check-claude-md.sh warns when the subagent spawn limit is gone" ;;
    *) bad "check-claude-md.sh missed a missing subagent spawn limit" ;;
  esac
  cp "$tmp/settings.saved" "$target/.claude/settings.json"
  settings_edit "$target/.claude/settings.json" 'd["permissions"]["ask"].remove("Edit(/.claude/hooks/**)")'
  if "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1; then
    bad "check-claude-md.sh passed when an agent may edit the hooks without asking"
  else
    ok "check-claude-md.sh fails when the hooks are not protected from edits"
  fi
  cp "$tmp/settings.saved" "$target/.claude/settings.json"

  # The check must ask git, not grep: a commented-out entry is no entry, and
  # an equivalent pattern is a valid one.
  cp "$target/.gitignore" "$tmp/gitignore.saved"
  printf '# .worktrees/\n.claude/worktrees/\n.superpowers/\n' > "$target/.gitignore"
  "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1 \
    && bad "check-claude-md.sh accepted a commented-out .worktrees/ entry" \
    || ok "check-claude-md.sh rejects a commented-out .worktrees/ entry"
  printf '/.worktrees\n/worktrees\n/.claude/worktrees\n.superpowers\n' > "$target/.gitignore"
  "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1 \
    && ok "check-claude-md.sh accepts equivalent .gitignore patterns" \
    || bad "check-claude-md.sh rejected equivalent .gitignore patterns"
  printf '/.worktrees/\n/.claude/worktrees/\n.superpowers/\n' > "$target/.gitignore"
  "$target/.claude/scripts/check-claude-md.sh" "$target" >/dev/null 2>&1 \
    && bad "check-claude-md.sh accepted a .gitignore without worktrees/" \
    || ok "check-claude-md.sh requires worktrees/, the other Superpowers worktree directory"
  cp "$tmp/gitignore.saved" "$target/.gitignore"

  # A personal skill with the same name shadows the project copy, because
  # Claude Code ranks personal skills above project skills. The check warns.
  fake_home="$tmp/home"
  mkdir -p "$fake_home/.claude/skills/ste-writing"
  echo "an older personal copy" > "$fake_home/.claude/skills/ste-writing/SKILL.md"
  shadow_out=$(HOME="$fake_home" "$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)
  case "$shadow_out" in
    *warn*ste-writing*shadows*) ok "check-claude-md.sh warns when a personal skill shadows a project skill" ;;
    *) bad "check-claude-md.sh did not warn about a shadowing personal skill" ;;
  esac
  cp "$target/.claude/skills/ste-writing/SKILL.md" "$fake_home/.claude/skills/ste-writing/SKILL.md"
  case "$(HOME="$fake_home" "$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)" in
    *shadows*) bad "check-claude-md.sh warned about an identical personal skill" ;;
    *) ok "check-claude-md.sh accepts an identical personal skill" ;;
  esac
  # A personal skill is often a symlink into a skills repository. The warning
  # names that home, so the owner knows which copy to keep.
  rm -rf "$fake_home/.claude/skills/ste-writing"
  mkdir -p "$tmp/skills-repo/ste-writing"
  echo "a copy in another repository" > "$tmp/skills-repo/ste-writing/SKILL.md"
  ln -s "$tmp/skills-repo/ste-writing" "$fake_home/.claude/skills/ste-writing"
  case "$(HOME="$fake_home" "$target/.claude/scripts/check-claude-md.sh" "$target" 2>&1)" in
    *warn*"ste-writing -> "*skills-repo/ste-writing*shadows*) ok "check-claude-md.sh names where a symlinked personal skill lives" ;;
    *) bad "check-claude-md.sh did not name the home of a symlinked personal skill" ;;
  esac
  echo

  # --- An existing project --------------------------------------------------
  echo "Install into an existing project"
  existing="$tmp/existing"
  mkdir -p "$existing/.claude"
  git -C "$existing" init -q -b main
  printf '{\n  "permissions": {"allow": ["Bash(npm test)"], "deny": ["Bash(make deploy:*)"]},\n  "env": {"FOO": "1"},\n  "model": "sonnet"\n}\n' \
    > "$existing/.claude/settings.json"
  echo "# Existing manual" > "$existing/CLAUDE.md"
  git -C "$existing" add -A
  git -C "$existing" -c user.name=t -c user.email=t@t commit -qm init

  if "$SNAP/install.sh" "$existing" >/dev/null 2>&1; then
    ok "install.sh completed on an existing project"
  else
    bad "install.sh failed on an existing project"
  fi
  merged=$(python3 - "$existing/.claude/settings.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
p = d.get("permissions", {})
hooks = json.dumps(d.get("hooks", {}))
checks = [
    "Bash(npm test)" in p.get("allow", []),
    "Bash(make deploy:*)" in p.get("deny", []),
    "Bash(git reset --hard:*)" in p.get("deny", []),
    "Bash(gh pr create:*)" in p.get("ask", []),
    "block-subagent-git.sh" in hooks,
    "session-start-git-context.sh" in hooks,
    d.get("model") == "sonnet",
    d.get("env", {}).get("FOO") == "1",
    d.get("env", {}).get("CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH") == "1",
]
print("yes" if all(checks) else "no")
PY
)
  [ "$merged" = "yes" ] \
    && ok "install.sh merges into an existing settings.json and keeps its rules" \
    || bad "install.sh did not merge settings.json correctly"
  [ "$(head -1 "$existing/CLAUDE.md")" = "# Existing manual" ] \
    && ok "install.sh keeps an existing CLAUDE.md" \
    || bad "install.sh overwrote an existing CLAUDE.md"

  # A second run must not duplicate anything.
  git -C "$existing" add -A
  git -C "$existing" -c user.name=t -c user.email=t@t commit -qm install
  "$SNAP/install.sh" "$existing" >/dev/null 2>&1
  dupes=$(python3 - "$existing/.claude/settings.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
lists = [d["permissions"][k] for k in ("allow", "deny", "ask") if k in d["permissions"]]
cmds = [h["command"] for ev in d["hooks"].values() for m in ev for h in m["hooks"]]
print(sum(len(l) - len(set(l)) for l in lists) + len(cmds) - len(set(cmds)))
PY
)
  blocks=$(grep -c '^# --- Claude Code and Superpowers ---' "$existing/.gitignore")
  if [ "$dupes" = "0" ] && [ "$blocks" = "1" ] && [ -z "$(git -C "$existing" status --porcelain)" ]; then
    ok "a second install changes nothing"
  else
    bad "a second install duplicated entries [dupes=$dupes gitignore-blocks=$blocks]"
  fi

  # An older install already has the marker block but lacks a newer entry.
  # A reinstall must add the entry anyway.
  grep -v -e 'claude/worktrees' -e '^/worktrees/$' "$existing/.gitignore" > "$tmp/gi" && cp "$tmp/gi" "$existing/.gitignore"
  git -C "$existing" add .gitignore
  git -C "$existing" -c user.name=t -c user.email=t@t commit -qm "older gitignore"
  "$SNAP/install.sh" "$existing" >/dev/null 2>&1
  git -C "$existing" check-ignore -q ".claude/worktrees/x/f" \
    && ok "a reinstall adds a missing .gitignore entry to an existing block" \
    || bad "a reinstall did not add the missing .claude/worktrees/ entry"
  git -C "$existing" check-ignore -q "worktrees/x/f" \
    && ok "a reinstall adds a missing worktrees/ entry" \
    || bad "a reinstall did not add the missing worktrees/ entry"
  git -C "$existing" add .gitignore
  git -C "$existing" -c user.name=t -c user.email=t@t commit -qm "reinstall" >/dev/null 2>&1

  # The installer must refuse a target it cannot cleanly undo.
  echo "uncommitted" > "$existing/wip.txt"
  cp "$existing/.claude/settings.json" "$tmp/settings.before"
  if ! "$SNAP/install.sh" --force "$existing" >/dev/null 2>&1 \
     && cmp -s "$existing/.claude/settings.json" "$tmp/settings.before" \
     && [ "$(head -1 "$existing/CLAUDE.md")" = "# Existing manual" ]; then
    ok "install.sh refuses a target with uncommitted changes"
  else
    bad "install.sh ran on a target with uncommitted changes"
  fi
  rm -f "$existing/wip.txt"

  mkdir -p "$tmp/not-a-repo"
  if ! "$SNAP/install.sh" "$tmp/not-a-repo" >/dev/null 2>&1 \
     && [ ! -e "$tmp/not-a-repo/CLAUDE.md" ]; then
    ok "install.sh refuses a directory that is not a git repository"
  else
    bad "install.sh installed into a directory that is not a git repository"
  fi
  echo

  # --light installs the light manual, and a filled light install passes.
  lt="$tmp/light-target"
  mkdir -p "$lt"; git -C "$lt" init -q -b main
  "$SNAP/install.sh" --light "$lt" >/dev/null 2>&1
  grep -q '^LIGHT variant' "$lt/CLAUDE.md" && grep -q '^variant light$' "$lt/.claude/scaffold-version" \
    && ok "install.sh --light installs and records the light manual" \
    || bad "install.sh --light did not install the light manual"
  python3 - "$lt" <<'PY'
import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
for name in ("CLAUDE.md", "README.md"):
    p = root / name
    text = re.sub(r"<!--\s*TEMPLATE USAGE.*?-->\n?", "", p.read_text(), flags=re.S)
    p.write_text(re.sub(r"\{\{[^}]*\}\}", "placeholder", text))
(root / ".claude/scripts/check.sh").write_text("#!/bin/sh\nexit 0\n")
PY
  "$lt/.claude/scripts/check-claude-md.sh" "$lt" >/dev/null 2>&1 \
    && ok "check-claude-md.sh passes on a filled light install" \
    || bad "check-claude-md.sh failed on a filled light install"
  lt_out=$(HOME="$tmp/no-home" "$lt/.claude/scripts/check-claude-md.sh" "$lt" 2>&1)
  case "$lt_out" in
    *"warn  the Bash sandbox"*) bad "check-claude-md.sh warns about a sandbox that the project did not opt into" ;;
    *"ok    the Bash sandbox is off"*"install.sh --update --sandbox"*) ok "check-claude-md.sh reports the sandbox as off, with the opt-in command" ;;
    *) bad "check-claude-md.sh did not report the opt-in sandbox" ;;
  esac

  # --frontend adds the Impeccable profile: the rule file, the plugin settings,
  # and an ignore entry for the per-machine config only. It combines with
  # --light, and the record makes --update keep it.
  fe="$tmp/frontend-target"
  mkdir -p "$fe"; git -C "$fe" init -q -b main
  "$SNAP/install.sh" --light --frontend "$fe" >/dev/null 2>&1
  [ -f "$fe/.claude/rules/frontend-design.md" ] && grep -q '^profile frontend$' "$fe/.claude/scaffold-version" \
    && grep -q '^LIGHT variant' "$fe/CLAUDE.md" \
    && ok "install.sh --light --frontend installs the rule file and records the profile" \
    || bad "install.sh --frontend did not install or record the profile"
  [ "$(python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); p = d["enabledPlugins"]; print(p["impeccable@impeccable"], p["frontend-design@claude-plugins-official"], d["extraKnownMarketplaces"]["impeccable"]["source"]["repo"], "block-subagent-git.sh" in json.dumps(d["hooks"]))' "$fe/.claude/settings.json" 2>/dev/null)" = "True False pbakaus/impeccable True" ] \
    && ok "install.sh --frontend enables Impeccable, turns frontend-design off, and keeps the base hooks" \
    || bad "install.sh --frontend did not merge the plugin settings"
  git -C "$fe" check-ignore -q .impeccable/config.local.json && ! git -C "$fe" check-ignore -q .impeccable/config.json \
    && ok "install.sh --frontend ignores .impeccable/config.local.json and keeps the shared config tracked" \
    || bad "install.sh --frontend ignores the wrong .impeccable/ paths"
  python3 - "$fe" <<'PY'
import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
for name in ("CLAUDE.md", "README.md"):
    p = root / name
    text = re.sub(r"<!--\s*TEMPLATE USAGE.*?-->\n?", "", p.read_text(), flags=re.S)
    p.write_text(re.sub(r"\{\{[^}]*\}\}", "placeholder", text))
(root / ".claude/scripts/check.sh").write_text("#!/bin/sh\nexit 0\n")
PY
  fe_out=$(HOME="$tmp/no-home" "$fe/.claude/scripts/check-claude-md.sh" "$fe" 2>&1); fe_code=$?
  [ "$fe_code" -eq 0 ] \
    && ok "check-claude-md.sh passes on a filled frontend install" \
    || { bad "check-claude-md.sh failed on a filled frontend install"; printf '%s\n' "$fe_out" | grep FAIL | sed 's/^/          /'; }
  case "$fe_out" in
    *"warn  PRODUCT.md is missing"*"warn  DESIGN.md is missing"*) ok "check-claude-md.sh asks for PRODUCT.md and DESIGN.md in a frontend project" ;;
    *) bad "check-claude-md.sh did not ask for PRODUCT.md and DESIGN.md" ;;
  esac
  mkdir -p "$tmp/imp-home/.claude/skills/impeccable"; echo personal > "$tmp/imp-home/.claude/skills/impeccable/SKILL.md"
  case "$(HOME="$tmp/imp-home" "$fe/.claude/scripts/check-claude-md.sh" "$fe" 2>&1)" in
    *"warn  a personal copy of Impeccable"*) ok "check-claude-md.sh warns about a personal Impeccable copy beside the plugin" ;;
    *) bad "check-claude-md.sh missed a personal Impeccable copy" ;;
  esac
  # One user-scope install serves every project. The check reads the plugin
  # record and asks for that install when it is missing or project-scoped.
  imp="$tmp/imp-config"; mkdir -p "$imp/plugins"
  printf '{"plugins": {}}\n' > "$imp/plugins/installed_plugins.json"
  case "$(HOME="$tmp/no-home" CLAUDE_CONFIG_DIR="$imp" "$fe/.claude/scripts/check-claude-md.sh" "$fe" 2>&1)" in
    *"warn  Impeccable is not installed on this machine"*) ok "check-claude-md.sh asks for Impeccable when it is not installed" ;;
    *) bad "check-claude-md.sh did not notice that Impeccable is not installed" ;;
  esac
  printf '{"plugins": {"impeccable@impeccable": [{"scope": "project", "projectPath": "/elsewhere", "version": "4.13.1"}]}}\n' \
    > "$imp/plugins/installed_plugins.json"
  case "$(HOME="$tmp/no-home" CLAUDE_CONFIG_DIR="$imp" "$fe/.claude/scripts/check-claude-md.sh" "$fe" 2>&1)" in
    *"warn  Impeccable is installed only for one project"*) ok "check-claude-md.sh asks for a user-scope install over a project-scope one" ;;
    *) bad "check-claude-md.sh accepted a project-scope Impeccable install" ;;
  esac
  printf '{"plugins": {"impeccable@impeccable": [{"scope": "user", "version": "4.13.1"}]}}\n' \
    > "$imp/plugins/installed_plugins.json"
  case "$(HOME="$tmp/no-home" CLAUDE_CONFIG_DIR="$imp" "$fe/.claude/scripts/check-claude-md.sh" "$fe" 2>&1)" in
    *"ok    Impeccable 4.13.1 is installed for every project"*) ok "check-claude-md.sh accepts a user-scope Impeccable install" ;;
    *) bad "check-claude-md.sh did not accept a user-scope Impeccable install" ;;
  esac
  echo '.impeccable/' >> "$fe/.gitignore"
  HOME="$tmp/no-home" "$fe/.claude/scripts/check-claude-md.sh" "$fe" >/dev/null 2>&1 \
    && bad "check-claude-md.sh accepted a .gitignore that hides all of .impeccable/" \
    || ok "check-claude-md.sh fails when .gitignore hides all of .impeccable/"
  sed -i.bak '$d' "$fe/.gitignore" && rm -f "$fe/.gitignore.bak"
  git -C "$fe" add -A && git -C "$fe" -c user.name=t -c user.email=t@t commit -qm install
  "$SNAP/install.sh" --update "$fe" >/dev/null 2>&1
  grep -q '^profile frontend$' "$fe/.claude/scaffold-version" && grep -q '^variant light$' "$fe/.claude/scaffold-version" \
    && ok "install.sh --update keeps the recorded variant and frontend profile" \
    || bad "install.sh --update lost the frontend profile"

  # --sandbox adds the sandbox profile. It combines with --light and
  # --frontend, and the record makes --update keep it.
  sb="$tmp/sandbox-target"
  mkdir -p "$sb"; git -C "$sb" init -q -b main
  "$SNAP/install.sh" --light --frontend --sandbox "$sb" >/dev/null 2>&1
  sb_settings() { python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); print(d.get("sandbox", {}).get("enabled"), d.get("enabledPlugins", {}).get("impeccable@impeccable"), "block-subagent-git.sh" in json.dumps(d["hooks"]))' "$sb/.claude/settings.json" 2>/dev/null; }
  [ "$(sb_settings)" = "True True True" ] \
    && grep -q '^profile frontend$' "$sb/.claude/scaffold-version" && grep -q '^profile sandbox$' "$sb/.claude/scaffold-version" \
    && ok "install.sh --light --frontend --sandbox turns the sandbox on, keeps both profiles, and keeps the base hooks" \
    || bad "install.sh --sandbox did not combine with --light and --frontend [$(sb_settings)]"
  git -C "$sb" add -A && git -C "$sb" -c user.name=t -c user.email=t@t commit -qm install
  "$SNAP/install.sh" --update "$sb" >/dev/null 2>&1
  [ "$(sb_settings)" = "True True True" ] && grep -q '^profile sandbox$' "$sb/.claude/scaffold-version" \
    && grep -q '^profile frontend$' "$sb/.claude/scaffold-version" \
    && ok "install.sh --update keeps the recorded sandbox profile" \
    || bad "install.sh --update lost the sandbox profile [$(sb_settings)]"

  # A profile added on a later --update is new to the project. The installed
  # commit already shipped the profile's files, but the project never had
  # them, so --update must not treat them as files the project removed.
  late="$tmp/late-profiles"
  mkdir -p "$late"; git -C "$late" init -q -b main
  "$SNAP/install.sh" "$late" >/dev/null 2>&1
  git -C "$late" add -A && git -C "$late" -c user.name=t -c user.email=t@t commit -qm install
  "$SNAP/install.sh" --update --frontend --sandbox "$late" >/dev/null 2>&1
  [ -f "$late/.claude/rules/frontend-design.md" ] \
    && [ "$(python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); print(d.get("enabledPlugins", {}).get("impeccable@impeccable"), d.get("sandbox", {}).get("enabled"))' "$late/.claude/settings.json" 2>/dev/null)" = "True True" ] \
    && grep -q '^profile frontend$' "$late/.claude/scaffold-version" && grep -q '^profile sandbox$' "$late/.claude/scaffold-version" \
    && ok "--update --frontend --sandbox adds both profiles to a project installed without them" \
    || bad "--update did not add a profile that the project chose after its install"
  python3 - "$sb" <<'PY'
import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
for name in ("CLAUDE.md", "README.md"):
    p = root / name
    text = re.sub(r"<!--\s*TEMPLATE USAGE.*?-->\n?", "", p.read_text(), flags=re.S)
    p.write_text(re.sub(r"\{\{[^}]*\}\}", "placeholder", text))
PY
  case "$(HOME="$tmp/no-home" "$sb/.claude/scripts/check-claude-md.sh" "$sb" 2>&1)" in
    *"ok    the Bash sandbox is on"*) ok "check-claude-md.sh reports the sandbox of a --sandbox install as on" ;;
    *) bad "check-claude-md.sh did not report the sandbox of a --sandbox install as on" ;;
  esac
  printf '{"sandbox": {"enabled": false}}\n' > "$sb/.claude/settings.local.json"
  case "$(HOME="$tmp/no-home" "$sb/.claude/scripts/check-claude-md.sh" "$sb" 2>&1)" in
    *"warn  "*"profile sandbox"*) ok "check-claude-md.sh warns when the sandbox profile is recorded but the sandbox is off" ;;
    *) bad "check-claude-md.sh accepted a recorded sandbox profile with the sandbox off" ;;
  esac
  rm -f "$sb/.claude/settings.local.json"

  # --force overwrites, and git can undo it, because the tree was clean.
  ft="$tmp/force-target"
  mkdir -p "$ft"; git -C "$ft" init -q -b main
  echo "# Our own manual" > "$ft/CLAUDE.md"
  git -C "$ft" add CLAUDE.md; git -C "$ft" commit -qm own
  "$SNAP/install.sh" --force "$ft" >/dev/null 2>&1
  git -C "$ft" restore CLAUDE.md
  [ "$(cat "$ft/CLAUDE.md")" = "# Our own manual" ] \
    && ok "a --force install is undone by git restore" \
    || bad "a --force install could not be undone"
  echo

  # --- Versions and updates ---------------------------------------------------
  echo "Install versions and --update"
  [ ! -e "$target/.claude/skills/.DS_Store" ] && [ ! -e "$target/.claude/agents/scratch-notes.md" ] \
    && ok "install.sh installs committed files only, never stray local ones" \
    || bad "install.sh copied an uncommitted file from the scaffold"
  snap_a=$(git -C "$SNAP" rev-parse HEAD)
  grep -q "^commit $snap_a\$" "$target/.claude/scaffold-version" 2>/dev/null \
    && ok "install.sh records the scaffold commit it installed" \
    || bad "install.sh did not record the scaffold commit in .claude/scaffold-version"

  up="$tmp/update-target"
  mkdir -p "$up"; git -C "$up" init -q -b main
  "$SNAP/install.sh" "$up" >/dev/null 2>&1
  echo "# customised by this project" >> "$up/.claude/agents/implementer.md"
  echo "# customised by this project" >> "$up/.claude/agents/researcher.md"
  # The project removes what it does not want, as the README invites.
  rm -rf "$up/.claude/skills/ste-writing"
  # The project's docs/ is its own: a stub that an older install shipped, and a
  # document it wrote.
  mkdir -p "$up/docs"; echo "# Documentation index" > "$up/docs/index.md"
  echo "# project notes" > "$up/docs/notes.md"
  settings_edit "$up/.claude/settings.json" 'd["permissions"]["ask"].remove("Bash(docker:*)")'
  git -C "$up" add -A; git -C "$up" commit -qm "install and customise"
  manual_before=$(cat "$up/CLAUDE.md")

  # The scaffold moves on: a hook fix, an agent change, a new file, a manual
  # change, a new rule, a dropped rule, a changed hook command, and two
  # deleted files, one of which the project customised.
  echo "# upstream hook fix" >> "$SNAP/hooks/block-subagent-git.sh"
  echo "# upstream agent change" >> "$SNAP/agents/implementer.md"
  mkdir -p "$SNAP/skills/new-skill"; echo "new" > "$SNAP/skills/new-skill/SKILL.md"
  echo "<!-- upstream manual change -->" >> "$SNAP/CLAUDE-template.md"
  settings_edit "$SNAP/settings.json" '
d["permissions"]["ask"].append("Bash(helm:*)")
d["permissions"]["ask"].remove("Bash(kubectl:*)")
h = d["hooks"]["SessionStart"][0]["hooks"][0]
h["command"] = h["command"] + " # v2"'
  git -C "$SNAP" rm -q scripts/review-package.sh agents/researcher.md
  git -C "$SNAP" add hooks agents/implementer.md skills/new-skill CLAUDE-template.md settings.json
  git -C "$SNAP" commit -qm "upstream changes"
  snap_b=$(git -C "$SNAP" rev-parse HEAD)

  update_out=$("$SNAP/install.sh" --update "$up" 2>&1); update_code=$?
  [ "$update_code" -eq 0 ] && ok "install.sh --update completed" || bad "install.sh --update failed [exit $update_code]"
  tail -1 "$up/.claude/hooks/block-subagent-git.sh" | grep -q "upstream hook fix" \
    && ok "--update refreshes a file the project did not change" \
    || bad "--update did not refresh an unchanged hook"
  tail -1 "$up/.claude/agents/implementer.md" | grep -q "customised by this project" \
    && ok "--update keeps a file the project customised" \
    || bad "--update overwrote a customised file"
  case "$update_out" in
    *implementer.md*) ok "--update names the customised file it skipped" ;;
    *) bad "--update did not report the customised file" ;;
  esac
  [ -f "$up/.claude/skills/new-skill/SKILL.md" ] \
    && ok "--update adds a file that is new upstream" \
    || bad "--update did not add a new upstream file"
  [ "$(cat "$up/CLAUDE.md")" = "$manual_before" ] \
    && ok "--update never touches CLAUDE.md" \
    || bad "--update changed CLAUDE.md"
  case "$update_out" in
    *CLAUDE-template.md*) ok "--update reports that the manual template changed upstream" ;;
    *) bad "--update did not report the manual template change" ;;
  esac
  grep -q "^commit $snap_b\$" "$up/.claude/scaffold-version" \
    && ok "--update records the new scaffold commit" \
    || bad "--update did not record the new scaffold commit"

  # A choice the project made survives the update.
  [ "$(cat "$up/docs/index.md")" = "# Documentation index" ] \
    && [ "$(cat "$up/docs/notes.md")" = "# project notes" ] \
    && [ "$(ls "$up/docs")" = "$(printf 'index.md\nnotes.md')" ] \
    && ok "--update leaves the project's docs/ as it is" \
    || bad "--update changed the project's docs/"
  [ ! -e "$up/.claude/skills/ste-writing/SKILL.md" ] \
    && ok "--update does not restore a file the project deleted" \
    || bad "--update restored a file the project deleted"
  case "$update_out" in
    *ste-writing*) ok "--update names the file the project deleted" ;;
    *) bad "--update did not report the file the project deleted" ;;
  esac
  up_settings() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))" "$up/.claude/settings.json" "$1"; }
  [ "$(up_settings '"Bash(docker:*)" in d["permissions"]["ask"]')" = "False" ] \
    && ok "--update does not restore a rule the project removed" \
    || bad "--update restored a rule the project removed"
  [ "$(up_settings '"Bash(helm:*)" in d["permissions"]["ask"]')" = "True" ] \
    && ok "--update adds a rule that is new upstream" \
    || bad "--update did not add a new upstream rule"
  [ "$(up_settings '"Bash(kubectl:*)" in d["permissions"]["ask"]')" = "False" ] \
    && ok "--update drops a rule that upstream dropped" \
    || bad "--update kept a rule that upstream dropped"
  [ "$(up_settings '[h["command"].endswith(" # v2") for g in d["hooks"]["SessionStart"] for h in g["hooks"]]')" = "[True]" ] \
    && ok "--update replaces a changed hook command instead of registering it twice" \
    || bad "--update left the old hook command registered"
  # A file that upstream deleted leaves the project, unless it was customised.
  [ ! -e "$up/.claude/scripts/review-package.sh" ] \
    && ok "--update removes a file that upstream deleted" \
    || bad "--update kept a file that upstream deleted"
  [ -e "$up/.claude/agents/researcher.md" ] \
    && ok "--update keeps a customised file that upstream deleted" \
    || bad "--update deleted a customised file"
  case "$update_out" in
    *researcher.md*) ok "--update names the customised file that upstream deleted" ;;
    *) bad "--update did not report the customised file that upstream deleted" ;;
  esac

  # Installs made before the sandbox became opt-in. The scaffold of that time
  # shipped the sandbox in settings.json. --update turns an unchanged one off
  # and says how to keep it, keeps one the project changed, and keeps it on
  # with --sandbox.
  cp "$SNAP/settings.json" "$tmp/settings.now"
  python3 - "$SNAP/settings.json" "$SNAP/profiles/sandbox/settings.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d["sandbox"] = json.load(open(sys.argv[2]))["sandbox"]
with open(sys.argv[1], "w") as f:
    json.dump(d, f, indent=2)
    f.write("\n")
PY
  git -C "$SNAP" add settings.json && git -C "$SNAP" commit -qm "the scaffold before the opt-in sandbox"
  for name in old-plain old-custom old-keep; do
    mkdir -p "$tmp/$name"; git -C "$tmp/$name" init -q -b main
    "$SNAP/install.sh" "$tmp/$name" >/dev/null 2>&1
  done
  settings_edit "$tmp/old-custom/.claude/settings.json" 'd["sandbox"]["filesystem"] = {"allowWrite": ["~/.x"]}'
  for name in old-plain old-custom old-keep; do
    git -C "$tmp/$name" add -A && git -C "$tmp/$name" -c user.name=t -c user.email=t@t commit -qm install
  done
  cp "$tmp/settings.now" "$SNAP/settings.json"
  git -C "$SNAP" add settings.json && git -C "$SNAP" commit -qm "the opt-in sandbox"
  old_sandbox() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get("sandbox"))' "$tmp/$1/.claude/settings.json" 2>/dev/null; }
  old_out=$("$SNAP/install.sh" --update "$tmp/old-plain" 2>&1)
  [ "$(old_sandbox old-plain)" = "None" ] \
    && ok "--update turns off a sandbox that an older install shipped and the project never changed" \
    || bad "--update kept the unchanged sandbox of an older install"
  case "$old_out" in
    *"the Bash sandbox is now opt-in"*"commit this update, then run: install.sh --update --sandbox"*) ok "--update says that the sandbox is now opt-in, and to commit before it turns it back on" ;;
    *) bad "--update turned the sandbox off without saying how to keep it" ;;
  esac
  "$SNAP/install.sh" --update "$tmp/old-custom" >/dev/null 2>&1
  [ "$(old_sandbox old-custom)" = "{'enabled': True, 'excludedCommands': ['.claude/scripts/land-branch.sh *'], 'filesystem': {'allowWrite': ['~/.x']}}" ] \
    && ok "--update keeps a sandbox block that the project changed" \
    || bad "--update changed a customised sandbox block [$(old_sandbox old-custom)]"
  "$SNAP/install.sh" --update --sandbox "$tmp/old-keep" >/dev/null 2>&1
  [ "$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["sandbox"]["enabled"])' "$tmp/old-keep/.claude/settings.json" 2>/dev/null)" = "True" ] \
    && grep -q '^profile sandbox$' "$tmp/old-keep/.claude/scaffold-version" \
    && ok "--update --sandbox keeps the sandbox on and records the profile" \
    || bad "--update --sandbox did not keep the sandbox on"
  echo
fi

# --- 5. The session-start git context hook ---------------------------------
# It shows a new session the work that is already in its checkout, so the
# session does not treat another session's uncommitted work as its own.
CONTEXT_HOOK="$ROOT/hooks/session-start-git-context.sh"
echo "Session-start git context"
ctx_tmp=$(mk_tmp)
git -C "$ctx_tmp" init -q -b main
echo a > "$ctx_tmp/a.txt"
git -C "$ctx_tmp" add a.txt
git -C "$ctx_tmp" -c user.name=t -c user.email=t@t commit -qm init
out=$(cd "$ctx_tmp" && CLAUDE_PROJECT_DIR="$ctx_tmp" "$CONTEXT_HOOK" </dev/null 2>/dev/null)
case "$out" in
  *WARNING*) bad "context hook warned about a clean tree" ;;
  *main*) ok "context hook names the branch of a clean tree, with no warning" ;;
  *) bad "context hook printed nothing useful for a clean tree" ;;
esac
echo changed > "$ctx_tmp/a.txt"
echo new > "$ctx_tmp/other-session.txt"
out=$(cd "$ctx_tmp" && CLAUDE_PROJECT_DIR="$ctx_tmp" "$CONTEXT_HOOK" </dev/null 2>/dev/null)
case "$out" in
  *WARNING*other-session.txt* | *other-session.txt*WARNING*) ok "context hook warns about uncommitted work and lists it" ;;
  *) bad "context hook did not warn about uncommitted work" ;;
esac
# After a compaction or a resume, the changes are most likely this session's
# own. Telling it that another session may own them makes it distrust its
# own work. It still lists them.
out=$(cd "$ctx_tmp" && echo '{"hook_event_name":"SessionStart","source":"compact"}' \
  | CLAUDE_PROJECT_DIR="$ctx_tmp" "$CONTEXT_HOOK" 2>/dev/null)
case "$out" in
  *"another session"*) bad "context hook told a compacted session that its own changes may belong to another session" ;;
  *other-session.txt*) ok "context hook lists the changes after a compaction without the ownership warning" ;;
  *) bad "context hook listed nothing after a compaction" ;;
esac
out=$(cd "$ctx_tmp" && echo '{"hook_event_name":"SessionStart","source":"startup"}' \
  | CLAUDE_PROJECT_DIR="$ctx_tmp" "$CONTEXT_HOOK" 2>/dev/null)
case "$out" in
  *"another session"*) ok "context hook warns a new session about work it did not make" ;;
  *) bad "context hook did not warn a new session" ;;
esac
# A checkout whose path holds a space is still this checkout, not another one.
sp_tmp="$ctx_tmp/with space"
git -C "$ctx_tmp" stash -q -u
git clone -q "$ctx_tmp" "$sp_tmp"
out=$(cd "$sp_tmp" && CLAUDE_PROJECT_DIR="$sp_tmp" "$CONTEXT_HOOK" </dev/null 2>/dev/null)
case "$out" in
  *"Other worktrees"*) bad "context hook listed its own checkout as another worktree when the path has a space" ;;
  *) ok "context hook recognises its own checkout when the path has a space" ;;
esac
# Two worktrees that change one file: a new session in either one must see
# the collision before it starts. The hook finds wave-status.sh next to its
# own directory, as it does in .claude/.
ov_tmp="$ctx_tmp/overlap"
mkdir -p "$ov_tmp/.claude/hooks" "$ov_tmp/.claude/scripts"
cp "$CONTEXT_HOOK" "$ov_tmp/.claude/hooks/"
cp "$ROOT/scripts/wave-status.sh" "$ov_tmp/.claude/scripts/"
git -C "$ov_tmp" init -q -b main
printf '.claude/\n.worktrees/\n' > "$ov_tmp/.gitignore"
echo one > "$ov_tmp/shared.txt"
git -C "$ov_tmp" add .gitignore shared.txt
git -C "$ov_tmp" -c user.name=t -c user.email=t@t commit -qm init
git -C "$ov_tmp" worktree add -q .worktrees/w1 -b w1
git -C "$ov_tmp" worktree add -q .worktrees/w2 -b w2
echo w1 > "$ov_tmp/.worktrees/w1/shared.txt"
git -C "$ov_tmp/.worktrees/w1" -c user.name=t -c user.email=t@t commit -qam w1
echo w2 > "$ov_tmp/.worktrees/w2/shared.txt"
out=$(cd "$ov_tmp/.worktrees/w2" && CLAUDE_PROJECT_DIR="$ov_tmp" "$ov_tmp/.claude/hooks/session-start-git-context.sh" </dev/null 2>/dev/null)
case "$out" in
  *"more than one worktree"*"shared.txt: w1, w2"*) ok "context hook names a file that two worktrees change" ;;
  *) bad "context hook did not report the file that two worktrees change" ;;
esac
out=$(cd /tmp && CLAUDE_PROJECT_DIR=/tmp "$CONTEXT_HOOK" </dev/null 2>/dev/null); code=$?
[ "$code" -eq 0 ] && [ -z "$out" ] \
  && ok "context hook is silent outside a git repository" \
  || bad "context hook misbehaved outside a git repository [exit $code]"
rm -rf "$ctx_tmp"
echo

# --- 6. Landing a branch -----------------------------------------------------
# land-branch.sh replaces a landing sequence that lived in prose and failed in a
# worktree. Every refusal must leave the work exactly where it was.
LAND="$ROOT/scripts/land-branch.sh"
echo "Landing a branch"

# new_repo DIR: a repository with main and a base branch named dev, which is
# checked out in DIR itself.
new_repo() {
  mkdir -p "$1"
  git -C "$1" init -q -b main
  printf '.worktrees/\n.superpowers/\n' > "$1/.gitignore"
  echo one > "$1/shared.txt"
  mkdir -p "$1/.claude/scripts"
  printf '#!/bin/sh\nexit 0\n' > "$1/.claude/scripts/check.sh"
  chmod +x "$1/.claude/scripts/check.sh"
  git -C "$1" add .gitignore shared.txt .claude/scripts/check.sh
  git -C "$1" -c user.name=t -c user.email=t@t commit -qm init
  git -C "$1" switch -qc dev
}
# commit_in DIR FILE TEXT
commit_in() {
  echo "$3" > "$1/$2"
  git -C "$1" add "$2"
  git -C "$1" -c user.name=t -c user.email=t@t commit -qm "$2"
}
sha() { git -C "$1" rev-parse --verify -q "$2"; }

land_tmp=$(mk_tmp)

# L1: a clean worktree lands, even when the base moved on, and nothing is left.
r="$land_tmp/l1"; new_repo "$r"
git -C "$r" worktree add -q .worktrees/t1 -b t1 dev
commit_in "$r/.worktrees/t1" a.txt a
commit_in "$r" b.txt b
if "$LAND" t1 dev -C "$r" >/dev/null 2>&1 \
   && [ -f "$r/a.txt" ] && [ -f "$r/b.txt" ] \
   && [ ! -d "$r/.worktrees/t1" ] && [ -z "$(sha "$r" t1)" ]; then
  ok "land: a clean worktree branch lands and is cleaned up"
else
  bad "land: a clean worktree branch did not land cleanly"
fi

# L2: uncommitted work in the worktree refuses, and touches nothing.
r="$land_tmp/l2"; new_repo "$r"
git -C "$r" worktree add -q .worktrees/t2 -b t2 dev
commit_in "$r/.worktrees/t2" a.txt a
echo wip > "$r/.worktrees/t2/wip.txt"
before=$(sha "$r" t2); base_before=$(sha "$r" dev)
if ! "$LAND" t2 dev -C "$r" >/dev/null 2>&1 \
   && [ -f "$r/.worktrees/t2/wip.txt" ] \
   && [ "$(sha "$r" t2)" = "$before" ] && [ "$(sha "$r" dev)" = "$base_before" ]; then
  ok "land: uncommitted work in the worktree refuses and is kept"
else
  bad "land: uncommitted work in the worktree was not protected"
fi

# L3: a rebase conflict refuses and aborts the rebase.
r="$land_tmp/l3"; new_repo "$r"
git -C "$r" worktree add -q .worktrees/t3 -b t3 dev
commit_in "$r/.worktrees/t3" shared.txt branch-side
commit_in "$r" shared.txt base-side
before=$(sha "$r" t3); base_before=$(sha "$r" dev)
"$LAND" t3 dev -C "$r" >/dev/null 2>&1; code=$?
wt_git=$(git -C "$r/.worktrees/t3" rev-parse --git-dir)
if [ "$code" -ne 0 ] && [ "$(sha "$r" t3)" = "$before" ] \
   && [ "$(sha "$r" dev)" = "$base_before" ] \
   && [ ! -d "$wt_git/rebase-merge" ] && [ ! -d "$wt_git/rebase-apply" ]; then
  ok "land: a rebase conflict refuses and leaves no rebase in progress"
else
  bad "land: a rebase conflict was not refused cleanly [exit $code]"
fi

# L4: a branch with no worktree lands, and work in progress in the base
# checkout survives the fast-forward.
r="$land_tmp/l4"; new_repo "$r"
git -C "$r" branch t4 dev
git -C "$r" worktree add -q "$land_tmp/l4-scratch" t4
commit_in "$land_tmp/l4-scratch" a.txt a
git -C "$r" worktree remove "$land_tmp/l4-scratch"
echo wip > "$r/notes.txt"
if "$LAND" t4 dev -C "$r" >/dev/null 2>&1 \
   && [ -f "$r/a.txt" ] && [ -f "$r/notes.txt" ] && [ -z "$(sha "$r" t4)" ]; then
  ok "land: a branch without a worktree lands and base-checkout WIP survives"
else
  bad "land: a branch without a worktree did not land, or WIP was lost"
fi

# L5: a worktree outside .worktrees/ belongs to someone else, such as another
# session or the harness. Land the commits, but leave the worktree and branch.
r="$land_tmp/l5"; new_repo "$r"
git -C "$r" worktree add -q "$land_tmp/l5-other" -b t5 dev
commit_in "$land_tmp/l5-other" a.txt a
if "$LAND" t5 dev -C "$r" >/dev/null 2>&1 \
   && [ -f "$r/a.txt" ] && [ -d "$land_tmp/l5-other" ] && [ -n "$(sha "$r" t5)" ]; then
  ok "land: a foreign worktree is landed but never removed"
else
  bad "land: a foreign worktree was removed, or the branch did not land"
fi

# L6: the base is checked out nowhere. The fast-forward still happens.
r="$land_tmp/l6"; new_repo "$r"
git -C "$r" switch -q main
git -C "$r" worktree add -q .worktrees/t6 -b t6 dev
commit_in "$r/.worktrees/t6" a.txt a
if "$LAND" t6 dev -C "$r" >/dev/null 2>&1 \
   && [ "$(sha "$r" dev)" = "$(git -C "$r" rev-parse "dev")" ] \
   && git -C "$r" cat-file -e dev:a.txt 2>/dev/null && [ ! -d "$r/.worktrees/t6" ]; then
  ok "land: a base branch that is checked out nowhere is fast-forwarded"
else
  bad "land: a base branch that is checked out nowhere was not fast-forwarded"
fi

# L7: an unknown branch is refused. A typo in the branch name must not become
# a silent no-op that reports success.
r="$land_tmp/l7"; new_repo "$r"
if ! "$LAND" no-such-branch dev -C "$r" >/dev/null 2>&1; then
  ok "land: an unknown branch is refused"
else
  bad "land: an unknown branch was accepted"
fi

# L8: a -C with no value is a usage error, not an endless loop. macOS has no
# timeout command, so the test polls a background run instead.
"$LAND" t8 dev -C >/dev/null 2>&1 &
land_pid=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  kill -0 "$land_pid" 2>/dev/null || break
  sleep 0.5
done
if kill -0 "$land_pid" 2>/dev/null; then
  kill "$land_pid"
  bad "land: a -C with no value hangs"
else
  wait "$land_pid"; code=$?
  [ "$code" -eq 2 ] && ok "land: a -C with no value is a usage error" \
    || bad "land: a -C with no value exited $code, not 2"
fi

# L9: run from inside the worktree it removes, with the base checked out
# nowhere. The branch is still deleted, and the report matches the result.
r="$land_tmp/l9"; new_repo "$r"
git -C "$r" switch -q main
git -C "$r" worktree add -q .worktrees/t9 -b t9 dev
commit_in "$r/.worktrees/t9" a.txt a
land_out=$(cd "$r/.worktrees/t9" && "$LAND" t9 dev 2>&1)
if [ -z "$(sha "$r" t9)" ] && git -C "$r" cat-file -e dev:a.txt 2>/dev/null; then
  ok "land: a run from inside the removed worktree still deletes the branch"
else
  case "$land_out" in
    *"deleted the branch"*) bad "land: reported a deleted branch that still exists" ;;
    *) bad "land: a run from inside the removed worktree did not finish the landing" ;;
  esac
fi

# L10: --rebase-only rebases the branch onto the base and stops, so that the
# orchestrator can test the rebased branch before it lands.
r="$land_tmp/l10"; new_repo "$r"
git -C "$r" worktree add -q .worktrees/t10 -b t10 dev
commit_in "$r/.worktrees/t10" a.txt a
commit_in "$r" b.txt b
base_before=$(sha "$r" dev)
if "$LAND" --rebase-only t10 dev -C "$r" >/dev/null 2>&1 \
   && git -C "$r" merge-base --is-ancestor dev t10 \
   && [ "$(sha "$r" dev)" = "$base_before" ] && [ -f "$r/.worktrees/t10/b.txt" ]; then
  ok "land: --rebase-only rebases the branch and leaves the base and worktree alone"
else
  bad "land: --rebase-only did not rebase the branch alone"
fi
if "$LAND" t10 dev -C "$r" >/dev/null 2>&1 && [ "$(sha "$r" dev)" != "$base_before" ] \
   && [ ! -d "$r/.worktrees/t10" ]; then
  ok "land: a branch rebased with --rebase-only then lands"
else
  bad "land: a branch rebased with --rebase-only did not land"
fi

# set_check DIR TEXT: commit TEXT as the check.sh on the branch checked out in DIR.
set_check() {
  printf '#!/bin/sh\n%s\n' "$2" > "$1/.claude/scripts/check.sh"
  git -C "$1" add .claude/scripts/check.sh
  git -C "$1" -c user.name=t -c user.email=t@t commit -qm check
}

# L11: the base's check.sh runs in the rebased branch's worktree. A passing
# check lands.
r="$land_tmp/l11"; new_repo "$r"
set_check "$r" 'test -f a.txt && test -f b.txt'
git -C "$r" worktree add -q .worktrees/t11 -b t11 dev
commit_in "$r/.worktrees/t11" a.txt a
commit_in "$r" b.txt b
if "$LAND" t11 dev -C "$r" >/dev/null 2>&1 \
   && git -C "$r" cat-file -e dev:a.txt 2>/dev/null && [ -z "$(sha "$r" t11)" ]; then
  ok "land: a passing check on the rebased branch lands it"
else
  bad "land: a passing check did not land the branch"
fi

# L12: a failing check stops the landing. The base does not move, and the
# branch keeps its commits and its worktree.
r="$land_tmp/l12"; new_repo "$r"
set_check "$r" 'exit 3'
git -C "$r" worktree add -q .worktrees/t12 -b t12 dev
commit_in "$r/.worktrees/t12" a.txt a
base_before=$(sha "$r" dev)
"$LAND" t12 dev -C "$r" >/dev/null 2>&1; code=$?
if [ "$code" -eq 1 ] && [ "$(sha "$r" dev)" = "$base_before" ] \
   && [ -d "$r/.worktrees/t12" ] && git -C "$r" cat-file -e t12:a.txt 2>/dev/null; then
  ok "land: a failing check refuses, and the base and the branch stay"
else
  bad "land: a failing check did not stop the landing [exit $code]"
fi

# L13: a branch checked out nowhere is checked in a temporary worktree, and
# --rebase-only stops after the check.
r="$land_tmp/l13"; new_repo "$r"
set_check "$r" 'test -f a.txt'
git -C "$r" branch t13 dev
git -C "$r" worktree add -q "$land_tmp/l13-scratch" t13
commit_in "$land_tmp/l13-scratch" a.txt a
git -C "$r" worktree remove "$land_tmp/l13-scratch"
base_before=$(sha "$r" dev)
if "$LAND" --rebase-only t13 dev -C "$r" >/dev/null 2>&1 \
   && [ "$(sha "$r" dev)" = "$base_before" ] \
   && [ "$(git -C "$r" worktree list | wc -l | tr -d ' ')" = "1" ]; then
  ok "land: the check runs a branch with no worktree in a temporary one, and cleans it up"
else
  bad "land: the check on a branch with no worktree misbehaved"
fi

# L16: the check comes from the base, never from the branch. A branch that
# rewrites check.sh to pass is still judged by the base's failing check.
r="$land_tmp/l16"; new_repo "$r"
set_check "$r" 'exit 4'
git -C "$r" worktree add -q .worktrees/t16 -b t16 dev
set_check "$r/.worktrees/t16" 'exit 0'
base_before=$(sha "$r" dev)
"$LAND" t16 dev -C "$r" >/dev/null 2>&1; code=$?
if [ "$code" -eq 1 ] && [ "$(sha "$r" dev)" = "$base_before" ]; then
  ok "land: a branch cannot weaken the check that judges it"
else
  bad "land: the branch's own check.sh decided the landing [exit $code]"
fi

# L17: an uncommitted edit to check.sh in the base's checkout does not count.
r="$land_tmp/l17"; new_repo "$r"
set_check "$r" 'exit 5'
git -C "$r" worktree add -q .worktrees/t17 -b t17 dev
commit_in "$r/.worktrees/t17" a.txt a
printf '#!/bin/sh\nexit 0\n' > "$r/.claude/scripts/check.sh"
"$LAND" t17 dev -C "$r" >/dev/null 2>&1; code=$?
git -C "$r" restore .claude/scripts/check.sh
if [ "$code" -eq 1 ] && [ -n "$(sha "$r" t17)" ]; then
  ok "land: only the committed check.sh counts"
else
  bad "land: an uncommitted check.sh decided the landing [exit $code]"
fi

# L18: the script takes no command to run. --check <cmd> ran its argument
# under an allow rule, so it is refused before anything happens.
r="$land_tmp/l18"; new_repo "$r"
git -C "$r" branch t18 dev
"$LAND" --check "touch $land_tmp/l18-ran" t18 dev -C "$r" >/dev/null 2>&1; code=$?
if [ "$code" -eq 2 ] && [ ! -e "$land_tmp/l18-ran" ]; then
  ok "land: --check <cmd> is refused and runs nothing"
else
  bad "land: --check <cmd> was not refused [exit $code]"
fi

# L19: a base with no committed check.sh refuses before the rebase, unless
# --no-check says so.
r="$land_tmp/l19"; new_repo "$r"
git -C "$r" rm -q .claude/scripts/check.sh
git -C "$r" -c user.name=t -c user.email=t@t commit -qm nocheck
git -C "$r" worktree add -q .worktrees/t19 -b t19 main
commit_in "$r/.worktrees/t19" a.txt a
t19_before=$(sha "$r" t19)
"$LAND" t19 dev -C "$r" >/dev/null 2>&1; code=$?
if [ "$code" -eq 1 ] && [ "$(sha "$r" t19)" = "$t19_before" ] \
   && "$LAND" --no-check t19 dev -C "$r" >/dev/null 2>&1 \
   && git -C "$r" cat-file -e dev:a.txt 2>/dev/null; then
  ok "land: no committed check.sh refuses before the rebase; --no-check lands"
else
  bad "land: a base with no check.sh was handled wrongly [exit $code]"
fi

# L14: the harness puts a subagent's worktree in .claude/worktrees/agent-*.
# Landing removes it. Any other worktree there belongs to a live session.
r="$land_tmp/l14"; new_repo "$r"
printf '.claude/worktrees/\n' >> "$r/.gitignore"
git -C "$r" add .gitignore && git -C "$r" -c user.name=t -c user.email=t@t commit -qm ignore
git -C "$r" worktree add -q .claude/worktrees/agent-abc -b worktree-agent-abc dev
commit_in "$r/.claude/worktrees/agent-abc" a.txt a
git -C "$r" worktree add -q .claude/worktrees/feature-x -b worktree-feature-x dev
commit_in "$r/.claude/worktrees/feature-x" c.txt c
"$LAND" worktree-agent-abc dev -C "$r" >/dev/null 2>&1
"$LAND" worktree-feature-x dev -C "$r" >/dev/null 2>&1
if [ ! -d "$r/.claude/worktrees/agent-abc" ] && [ -z "$(sha "$r" worktree-agent-abc)" ] \
   && [ -d "$r/.claude/worktrees/feature-x" ] && [ -n "$(sha "$r" worktree-feature-x)" ] \
   && git -C "$r" cat-file -e dev:c.txt 2>/dev/null; then
  ok "land: a subagent worktree is removed, and a session worktree is kept"
else
  bad "land: wrong cleanup of the worktrees in .claude/worktrees/"
fi

# L15: a running agent's worktree is locked. Landing still lands the commits,
# and git's refusal to remove a locked worktree keeps it in place.
r="$land_tmp/l15"; new_repo "$r"
git -C "$r" worktree add -q .claude/worktrees/agent-run -b worktree-agent-run dev
commit_in "$r/.claude/worktrees/agent-run" a.txt a
git -C "$r" worktree lock .claude/worktrees/agent-run
"$LAND" worktree-agent-run dev -C "$r" >/dev/null 2>&1
if [ -d "$r/.claude/worktrees/agent-run" ] && git -C "$r" cat-file -e dev:a.txt 2>/dev/null; then
  ok "land: a locked subagent worktree is never removed"
else
  bad "land: a locked subagent worktree was removed, or the branch did not land"
fi

rm -rf "$land_tmp"
echo

# --- 7. The review package ---------------------------------------------------
# The reviewer agent holds no shell, so it cannot run "git diff" itself. The
# orchestrator writes the diff to a file and hands the reviewer the path.
PACKAGE="$ROOT/scripts/review-package.sh"
echo "Review package"
pkg_tmp=$(mk_tmp)
git -C "$pkg_tmp" init -q -b main
echo one > "$pkg_tmp/a.txt"; git -C "$pkg_tmp" add a.txt; git -C "$pkg_tmp" commit -qm "first commit"
pkg_base=$(git -C "$pkg_tmp" rev-parse HEAD)
echo two > "$pkg_tmp/a.txt"; git -C "$pkg_tmp" add a.txt; git -C "$pkg_tmp" commit -qm "second commit"
pkg_path=$(cd "$pkg_tmp" && "$PACKAGE" "$pkg_base" HEAD 2>/dev/null)
if [ -f "$pkg_path" ] && grep -q "second commit" "$pkg_path" && grep -q '^+two' "$pkg_path" \
   && ! grep -q "first commit" "$pkg_path"; then
  ok "review-package writes the commit list and the diff for exactly the range"
else
  bad "review-package did not write a correct package [path: $pkg_path]"
fi
[ -z "$(git -C "$pkg_tmp" status --porcelain)" ] \
  && ok "review-package leaves git status clean, even without a .gitignore entry" \
  || bad "review-package left the package visible to git status"
# The base moves on after the branch starts. The package must show what the
# branch changed, not the base's new commits as reverse changes.
git -C "$pkg_tmp" switch -qc feat
echo feat > "$pkg_tmp/feat.txt"; git -C "$pkg_tmp" add feat.txt; git -C "$pkg_tmp" commit -qm "branch work"
git -C "$pkg_tmp" switch -q main
echo moved > "$pkg_tmp/moved.txt"; git -C "$pkg_tmp" add moved.txt; git -C "$pkg_tmp" commit -qm "base moved on"
pkg_path=$(cd "$pkg_tmp" && "$PACKAGE" main feat 2>/dev/null)
if [ -f "$pkg_path" ] && grep -q 'feat.txt' "$pkg_path" && ! grep -q 'moved.txt' "$pkg_path"; then
  ok "review-package diffs from the merge base when the base has moved on"
else
  bad "review-package showed the base's new commits in the branch diff"
fi
if ! (cd "$pkg_tmp" && "$PACKAGE" no-such-ref HEAD >/dev/null 2>&1); then
  ok "review-package refuses an unknown revision"
else
  bad "review-package accepted an unknown revision"
fi
rm -rf "$pkg_tmp"
echo

# --- 8. The light manual is generated from the FULL one ----------------------
# The two variants differ only in the usage note and the Git section's branch
# model. dev/build-light.py builds the light file from the FULL one and the
# fragments in dev/light-variant.md, so a fix can never land in one variant
# and miss the other.
echo "Manual variants"
if python3 "$ROOT/dev/build-light.py" 2>/dev/null | cmp -s - "$ROOT/CLAUDE-light.md"; then
  ok "CLAUDE-light.md matches the output of dev/build-light.py"
else
  bad "CLAUDE-light.md is stale or hand-edited. Run: python3 dev/build-light.py --write"
fi
for f in CLAUDE-template.md CLAUDE-light.md; do
  n=$(python3 - "$ROOT/$f" <<'PY'
import re, sys
text = re.sub(r"<!--\s*TEMPLATE USAGE.*?-->\n?", "", open(sys.argv[1]).read(), flags=re.S)
print(text.count("\n"))
PY
)
  [ "$n" -le 180 ] && ok "$f is $n lines without its usage block (budget 180)" \
    || bad "$f is $n lines without its usage block, over the 180-line budget, which leaves room under 200 once filled in"
done
n=$(python3 - "$ROOT/README-template.md" <<'PY'
import re, sys
text = re.sub(r"<!--\s*TEMPLATE USAGE.*?-->\n?", "", open(sys.argv[1]).read(), flags=re.S)
print(text.count("\n"))
PY
)
[ "$n" -le 120 ] && ok "README-template.md is $n lines without its usage block (budget 120)" \
  || bad "README-template.md is $n lines without its usage block, over the 120-line budget, which leaves room under 150 once filled in"
grep -q 'under 150 lines' "$ROOT/README-template.md" \
  && ok "README-template.md states the 150-line README budget" \
  || bad "README-template.md does not state the 150-line README budget"
# The scaffold ships no docs/ stubs, so nothing it ships may send a reader to one.
stale=$(cd "$ROOT" && grep -nE 'docs/(index|architecture)\.md|docs/research' \
  CLAUDE-*.md README-template.md install.sh scripts/*.sh)
[ -z "$stale" ] && ok "no shipped file names a docs/ stub" \
  || { bad "a shipped file names a docs/ stub that the scaffold no longer ships:"; printf '%s\n' "$stale" | sed 's/^/          /'; }
if grep -nE '[Ss]ection [0-9]' "$ROOT"/CLAUDE-*.md "$ROOT"/README*.md "$ROOT"/agents/*.md \
     "$ROOT"/skills/*/SKILL.md "$ROOT"/docs/*.md "$ROOT"/scripts/*.sh >/dev/null; then
  bad "a file refers to a manual section by number. Use the section name:"
  grep -nE '[Ss]ection [0-9]' "$ROOT"/CLAUDE-*.md "$ROOT"/README*.md "$ROOT"/agents/*.md \
    "$ROOT"/skills/*/SKILL.md "$ROOT"/docs/*.md "$ROOT"/scripts/*.sh | sed "s|$ROOT/|          |"
else
  ok "no file refers to a manual section by number"
fi
echo

# --- 9. Wave status --------------------------------------------------------
# wave-status.sh shows a collision while every branch is still unlanded.
WAVE="$ROOT/scripts/wave-status.sh"
echo "Wave status"
ws_tmp=$(mk_tmp)
r="$ws_tmp/r"; mkdir -p "$r"
git -C "$r" init -q -b main
printf '.worktrees/\n' > "$r/.gitignore"
echo one > "$r/shared.txt"
git -C "$r" add .gitignore shared.txt
git -C "$r" -c user.name=t -c user.email=t@t commit -qm init
git -C "$r" switch -qc dev
git -C "$r" worktree add -q ".worktrees/with space" -b w1 dev
git -C "$r" worktree add -q .worktrees/w2 -b w2 dev
git -C "$r" worktree add -q .worktrees/w3 -b w3 dev
echo w1 > "$r/.worktrees/with space/shared.txt"
git -C "$r/.worktrees/with space" -c user.name=t -c user.email=t@t commit -qam w1
echo w3 > "$r/.worktrees/w3/own.txt"
git -C "$r/.worktrees/w3" add own.txt
git -C "$r/.worktrees/w3" -c user.name=t -c user.email=t@t commit -qm w3
out=$("$WAVE" -C "$r" --overlaps)
[ -z "$out" ] && ok "wave-status: no overlap when each worktree changes its own files" \
  || bad "wave-status: reported an overlap that does not exist: $out"
echo w2 > "$r/.worktrees/w2/shared.txt"
out=$("$WAVE" -C "$r" --overlaps)
[ "$out" = "shared.txt: w1, w2" ] && ok "wave-status: an uncommitted change counts toward an overlap" \
  || bad "wave-status: wrong overlap report: $out"
# git lists worktrees in path order, and macOS resolves /var to /private/var,
# so check each part of the report on its own.
out=$("$WAVE" dev -C "$r")
w1_block=$(printf '%s\n' "$out" | grep -A1 '^  w1  .*/.worktrees/with space$')
w2_block=$(printf '%s\n' "$out" | grep -A1 '^  w2  ')
case "$w1_block" in
  *"ahead 1, behind 0, uncommitted 0"*) ok "wave-status: counts a worktree's commits, with a path that holds a space" ;;
  *) bad "wave-status: wrong report for w1: $w1_block" ;;
esac
case "$w2_block" in
  *"ahead 0, behind 0, uncommitted 1"*) ok "wave-status: counts a worktree's uncommitted changes" ;;
  *) bad "wave-status: wrong report for w2: $w2_block" ;;
esac
"$WAVE" no-such-base -C "$r" >/dev/null 2>&1; code=$?
[ "$code" -eq 1 ] && ok "wave-status: an unknown base is refused" \
  || bad "wave-status: an unknown base exited $code, not 1"
rm -rf "$ws_tmp"
echo

# --- 10. The wave-implementer stop hook ---------------------------------------
# It sends a wave implementer back once when its own worktree holds
# uncommitted work, and never traps an agent anywhere else.
STOP_HOOK="$ROOT/hooks/wave-implementer-stop.sh"
echo "Wave-implementer stop hook"
st_tmp=$(mk_tmp)
r="$st_tmp/r"; mkdir -p "$r"
git -C "$r" init -q -b main
printf '.claude/\n' > "$r/.gitignore"
git -C "$r" add .gitignore
git -C "$r" -c user.name=t -c user.email=t@t commit -qm init
git -C "$r" worktree add -q .claude/worktrees/agent-x -b worktree-agent-x
stop_payload() {
  # $1 = agent type. $2 = stop_hook_active (true|false). $3 = cwd.
  python3 -c 'import json, sys; print(json.dumps({"hook_event_name": "SubagentStop", "agent_id": "x", "agent_type": sys.argv[1], "stop_hook_active": sys.argv[2] == "true", "cwd": sys.argv[3]}))' "$1" "$2" "$3"
}
stop_case() {
  # $1 = label. $2 = wanted exit code. $3..$5 = stop_payload arguments.
  stop_payload "$3" "$4" "$5" | "$STOP_HOOK" >/dev/null 2>&1
  code=$?
  [ "$code" -eq "$2" ] && ok "stop hook: $1" || bad "stop hook: $1 [exit $code, wanted $2]"
}
wt="$r/.claude/worktrees/agent-x"
stop_case "lets a wave implementer with a clean worktree stop" 0 wave-implementer false "$wt"
echo wip > "$wt/wip.txt"
stop_case "sends back a wave implementer with uncommitted work" 2 wave-implementer false "$wt"
stop_case "lets it stop the second time, so it is never trapped" 0 wave-implementer true "$wt"
stop_case "ignores every other agent type" 0 implementer false "$wt"
echo wip > "$r/main-wip.txt"
stop_case "says nothing in a main checkout, which may hold another session's work" 0 wave-implementer false "$r"
printf 'not json' | "$STOP_HOOK" >/dev/null 2>&1; code=$?
[ "$code" -eq 0 ] && ok "stop hook: a payload it cannot read lets the agent stop" \
  || bad "stop hook: a payload it cannot read exited $code, not 0"
msg=$(stop_payload wave-implementer false "$wt" | "$STOP_HOOK" 2>&1 >/dev/null)
case "$msg" in
  *wip.txt*"do not touch it"*) ok "stop hook: the message lists the changes and protects work the agent did not make" ;;
  *) bad "stop hook: the message does not list the changes" ;;
esac
rm -rf "$st_tmp"
echo

# --- 11. The format-on-edit hook ------------------------------------------------
# It runs the checkout's format.sh on the edited file, does nothing while
# format.sh is the stub, never touches .claude/, and never stalls a session.
FMT_HOOK="$ROOT/hooks/format-on-edit.sh"
echo "Format-on-edit hook"
fm_tmp=$(mk_tmp)
r="$fm_tmp/r"; mkdir -p "$r/.claude/scripts" "$r/src"
git -C "$r" init -q -b main
cp "$ROOT/scripts/format.sh" "$r/.claude/scripts/format.sh"
echo "x = 1" > "$r/src/a.py"
echo '{}' > "$r/.claude/settings.json"
fmt_payload() { python3 -c 'import json, sys; print(json.dumps({"hook_event_name": "PostToolUse", "tool_name": "Edit", "tool_input": {"file_path": sys.argv[1]}}))' "$1"; }
fmt_case() {
  # $1 = label. $2 = wanted exit code. $3 = file path.
  fmt_payload "$3" | "$FMT_HOOK" >/dev/null 2>&1
  code=$?
  [ "$code" -eq "$2" ] && ok "format hook: $1" || bad "format hook: $1 [exit $code, wanted $2]"
}
fmt_case "does nothing while format.sh is the stub" 0 "$r/src/a.py"
[ "$(cat "$r/src/a.py")" = "x = 1" ] && ok "format hook: the stub leaves the file alone" \
  || bad "format hook: the stub changed the file"
printf '#!/bin/sh\necho formatted >> "$1"\n' > "$r/.claude/scripts/format.sh"
chmod +x "$r/.claude/scripts/format.sh"
fmt_case "runs a configured format.sh" 0 "$r/src/a.py"
grep -q '^formatted$' "$r/src/a.py" && ok "format hook: format.sh formatted the edited file" \
  || bad "format hook: format.sh did not reach the edited file"
fmt_case "never formats a file under .claude/" 0 "$r/.claude/settings.json"
[ "$(cat "$r/.claude/settings.json")" = "{}" ] && ok "format hook: the settings stay untouched" \
  || bad "format hook: format.sh rewrote a file under .claude/"
printf '#!/bin/sh\necho "syntax error at line 3" >&2\nexit 1\n' > "$r/.claude/scripts/format.sh"
fmt_case "reports a failing formatter to the agent" 2 "$r/src/a.py"
msg=$(fmt_payload "$r/src/a.py" | "$FMT_HOOK" 2>&1 >/dev/null)
case "$msg" in
  *"syntax error at line 3"*) ok "format hook: the report carries the formatter's output" ;;
  *) bad "format hook: the report lost the formatter's output" ;;
esac
mkdir -p "$fm_tmp/outside"; echo y > "$fm_tmp/outside/b.py"
fmt_case "does nothing outside a git checkout" 0 "$fm_tmp/outside/b.py"
printf 'not json' | "$FMT_HOOK" >/dev/null 2>&1; code=$?
[ "$code" -eq 0 ] && ok "format hook: a payload it cannot read exits 0" \
  || bad "format hook: a payload it cannot read exited $code"
rm -rf "$fm_tmp"
echo

# --- 12. The scaffold runs its own payload ----------------------------------------
# This repository is a Claude Code project too. Its .claude/ points at the
# payload, so every session here runs the controls the scaffold ships, and a
# broken hook fails here first.
echo "Dogfood"
for d in hooks agents skills; do
  [ "$(readlink "$ROOT/.claude/$d" 2>/dev/null)" = "../$d" ] \
    && ok ".claude/$d points at the payload" \
    || bad ".claude/$d is not a symlink to ../$d"
done
for s in "$ROOT"/scripts/*.sh; do
  b=$(basename "$s")
  case "$b" in
    check.sh|format.sh)
      [ -f "$ROOT/.claude/scripts/$b" ] && [ ! -L "$ROOT/.claude/scripts/$b" ] \
        && ! grep -q '^# scaffold: not configured' "$ROOT/.claude/scripts/$b" \
        && ok ".claude/scripts/$b holds this repository's own commands" \
        || bad ".claude/scripts/$b is missing, a symlink, or still the stub" ;;
    *)
      [ "$(readlink "$ROOT/.claude/scripts/$b" 2>/dev/null)" = "../../scripts/$b" ] \
        && ok ".claude/scripts/$b points at the payload" \
        || bad ".claude/scripts/$b is not a symlink to ../../scripts/$b" ;;
  esac
done
# A three-way merge drops a setting that upstream dropped, but only when the
# project kept the value that upstream shipped. A changed value is the
# project's own choice.
mg_tmp=$(mk_tmp)
printf '{"sandbox": {"enabled": true}, "env": {"A": "1", "B": "2"}}\n' > "$mg_tmp/old.json"
printf '{"env": {"A": "1"}}\n' > "$mg_tmp/src.json"
cp "$mg_tmp/old.json" "$mg_tmp/plain.json"
mg_out=$(python3 "$ROOT/dev/merge-settings.py" "$mg_tmp/src.json" "$mg_tmp/plain.json" "$mg_tmp/old.json" 2>&1)
[ "$mg_out" = "0 2" ] \
  && [ "$(python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); print("sandbox" in d, d["env"])' "$mg_tmp/plain.json")" = "False {'A': '1'}" ] \
  && ok "merge-settings.py drops a key and a sub-key that upstream dropped, when the project did not change them" \
  || bad "merge-settings.py kept an unchanged setting that upstream dropped [$mg_out]"
printf '{"sandbox": {"enabled": true, "filesystem": {"allowWrite": ["~/.x"]}}, "env": {"A": "1", "B": "3"}}\n' > "$mg_tmp/custom.json"
cp "$mg_tmp/custom.json" "$mg_tmp/custom.before"
mg_out=$(python3 "$ROOT/dev/merge-settings.py" "$mg_tmp/src.json" "$mg_tmp/custom.json" "$mg_tmp/old.json" 2>&1)
[ "$mg_out" = "0 0" ] && cmp -s "$mg_tmp/custom.json" "$mg_tmp/custom.before" \
  && ok "merge-settings.py keeps a dropped setting that the project changed" \
  || bad "merge-settings.py removed a setting that the project changed [$mg_out]"
cp "$mg_tmp/old.json" "$mg_tmp/twoway.json"
[ "$(python3 "$ROOT/dev/merge-settings.py" "$mg_tmp/src.json" "$mg_tmp/twoway.json" 2>&1)" = "0 0" ] \
  && ok "merge-settings.py removes nothing without the installed settings" \
  || bad "merge-settings.py removed a setting in a two-way merge"
rm -rf "$mg_tmp"
df_tmp=$(mk_tmp)
cp "$ROOT/.claude/settings.json" "$df_tmp/settings.json"
[ "$(python3 "$ROOT/dev/merge-settings.py" "$ROOT/settings.json" "$df_tmp/settings.json" 2>&1)" = "0 0" ] \
  && ok ".claude/settings.json holds every payload rule, hook, and key" \
  || bad ".claude/settings.json lacks part of the payload settings. Merge settings.json into it."
[ "$(python3 "$ROOT/dev/merge-settings.py" "$ROOT/profiles/sandbox/settings.json" "$df_tmp/settings.json" 2>&1)" = "0 0" ] \
  && ok "this repository keeps the sandbox profile on" \
  || bad ".claude/settings.json lacks the sandbox profile. This repository relies on the sandbox."
rm -rf "$df_tmp"
df_out=$("$ROOT/.claude/scripts/check-claude-md.sh" "$ROOT" 2>&1); df_code=$?
case "$df_out" in
  *"warn  README.md is"*) bad "the scaffold's own README is over its line budget" ;;
  *) ok "the scaffold's own README is inside its line budget" ;;
esac
grep -q 'docs/maintaining.md' "$ROOT/scripts/check-claude-md.sh" && [ -f "$ROOT/docs/maintaining.md" ] \
  && ok "the Superpowers version warning names docs/maintaining.md, and the file exists" \
  || bad "the Superpowers version warning does not name an existing docs/maintaining.md"
[ "$df_code" -eq 0 ] && ok "check-claude-md.sh passes on the scaffold repository itself" \
  || { bad "check-claude-md.sh fails on the scaffold repository itself"; printf '%s\n' "$df_out" | grep FAIL | sed 's/^/          /'; }
echo

# --- Report -----------------------------------------------------------------
if [ "$fail" -gt 0 ]; then
  echo "$fail test(s) failed, $pass passed."
  exit 1
fi
echo "All $pass tests passed."
