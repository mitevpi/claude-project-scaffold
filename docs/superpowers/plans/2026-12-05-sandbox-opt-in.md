# Sandbox Opt-In Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Installed projects get the Bash sandbox only when they ask for it with `install.sh --sandbox`. This repository keeps it on.

**Architecture:** The `sandbox` block moves from `settings.json` to a new profile, `profiles/sandbox/settings.json`, that the installer merges like the frontend profile and records in `.claude/scaffold-version`. The three-way settings merge learns to drop a top-level key or sub-key that upstream dropped, when the project never changed its value. So `--update` turns the sandbox off in an existing install unless the project customised it or passes `--sandbox`.

**Tech Stack:** bash (install.sh, self-test.sh), POSIX sh (check-claude-md.sh), Python 3 (dev/merge-settings.py).

**Spec:** the short design approved in chat on 2026-12-05 (a small change, so no spec file). Its points:
1. Move the `sandbox` block, with the `land-branch.sh` exclusion, to `profiles/sandbox/settings.json`.
2. `--sandbox` merges it, records `profile sandbox`, and combines with `--light` and `--frontend`. `--update` keeps a recorded profile.
3. `--update` removes the sandbox block from a project that never changed it, and keeps a changed one. `--update --sandbox` keeps it on.
4. The check prints an ok line with the opt-in command when the sandbox is off, and warns when the profile is recorded but the sandbox is off.
5. Self-test cases fail first. Update `docs/safety.md`, the README, and the frontend rule line about the sandbox.
Non-goal: Impeccable allowances for `--frontend --sandbox`.

## Global Constraints

- Hooks and `check-claude-md.sh` run under `/bin/sh`: POSIX shell only.
- Every `mktemp` names a template under `$TMPDIR`.
- No new runtime dependency beyond POSIX shell, bash, git, and Python 3.
- `.claude/settings.json` (this repository's own) keeps the `sandbox` block unchanged.
- Prose follows ASD-STE100 (the `ste-writing` skill). No em-dash. Commit subjects are plain imperative, under 72 characters.
- Never weaken an existing self-test case to make the suite pass. Replace the case at `self-test.sh:214` only because its behaviour changes on purpose.
- Stage explicit paths. Never `git add -A`.

## Review Focus

1. A project installed before this change runs `--update`: the unchanged sandbox block goes, and the installer says so with the command to keep it (Task 2 test).
2. A project that changed its sandbox block (for example added `allowWrite`) runs `--update`: the block stays whole (Task 1 unit test, Task 2 integration test).
3. `--update --sandbox` on such an old install: the sandbox stays on, and `profile sandbox` is recorded (Task 2 test).
4. `--sandbox --frontend --light` together: all three apply, and the base hooks stay registered (Task 2 test).
5. A recorded `profile sandbox` with `"enabled": false` in `.claude/settings.local.json`: the check warns (Task 3 test).

---

### Task 1: The settings merge drops a setting that upstream dropped

**Files:**
- Modify: `dev/merge-settings.py` (docstring and the key loop at the end)
- Test: `self-test.sh` (a new block next to the dogfood merge case near line 1794)

**Interfaces:**
- Produces: `merge-settings.py SOURCE DEST OLD` removes `DEST[key]` when OLD has `key`, SOURCE lacks it, and `DEST[key] == OLD[key]`. For a key that SOURCE still holds as an object, it removes `DEST[key][sub]` under the same three conditions. Each removal adds 1 to the REMOVED count it prints. Without OLD, nothing is removed.

- [ ] **Step 1: Write the failing tests.** In a `mk_tmp` directory, write `old.json` = `{"sandbox": {"enabled": true}, "env": {"A": "1", "B": "2"}}` and `src.json` = `{"env": {"A": "1"}}`. Cases:
  - `merge-settings-drops-unchanged`: DEST = copy of old. Expect output `0 2`, and DEST no longer has `sandbox` or `env.B`, and keeps `env.A`.
  - `merge-settings-keeps-customised`: DEST = `{"sandbox": {"enabled": true, "filesystem": {"allowWrite": ["~/.x"]}}, "env": {"A": "1", "B": "3"}}`. Expect output `0 0` and DEST byte-identical.
  - `merge-settings-two-way-removes-nothing`: the first DEST with no OLD argument. Expect `0 0`.
- [ ] **Step 2: Run** `./self-test.sh 2>&1 | grep -i "merge"`. Expected: the first case FAILs.
- [ ] **Step 3: Implement** the removal after the existing key loop in `dev/merge-settings.py`, inside `if old is not None:`. Update the docstring's OLD list with one bullet for it.
- [ ] **Step 4: Run** `./self-test.sh`. Expected: all pass.
- [ ] **Step 5: Commit** `self-test.sh dev/merge-settings.py`: "Drop a setting on update when upstream dropped it and it is unchanged".

### Task 2: The sandbox profile and the `--sandbox` flag

**Files:**
- Create: `profiles/sandbox/settings.json` (the exact `sandbox` block that `settings.json` holds now)
- Modify: `settings.json` (remove `sandbox`), `install.sh` (header comment, flag parsing, usage line, profile block after the frontend block, version record, update note)
- Test: `self-test.sh:214` (replace), the install section near line 964, the end of the "Install versions and --update" section, the dogfood case near line 1794

**Interfaces:**
- Consumes: Task 1's merge behaviour.
- Produces: `install.sh --sandbox`; the line `profile sandbox` in `.claude/scaffold-version`; `--update` sets `sandbox=1` when that line exists. Old overlay path: `$SRC/.installed-sandbox-settings.json`, from `git show "$old_commit:profiles/sandbox/settings.json"`, empty when absent (as the frontend block does).
- Produces: on `--update` without the profile, when the old commit's `settings.json` had `sandbox` and the target no longer has it, install.sh prints a line containing `the Bash sandbox is now opt-in` and `install.sh --update --sandbox`.

- [ ] **Step 1: Write the failing tests.**
  - Replace `self-test.sh:214`: `settings.json` has no `sandbox` key, and `profiles/sandbox/settings.json` has `enabled` True and `excludedCommands == [".claude/scripts/land-branch.sh *"]`.
  - Dogfood: `merge-settings.py profiles/sandbox/settings.json <copy of .claude/settings.json>` prints `0 0` ("this repository keeps the sandbox on").
  - Fresh install `$target` (no flag): its `.claude/settings.json` has no `sandbox` key, and `scaffold-version` has no `profile sandbox`.
  - `install.sh --light --frontend --sandbox` into a new repo: `sandbox.enabled` is True, `impeccable@impeccable` is enabled, `block-subagent-git.sh` is registered, and `scaffold-version` has both `profile frontend` and `profile sandbox`. Then commit and run `--update`: both profile lines remain and `sandbox.enabled` is still True.
  - Old installs, at the end of the update section: commit to `$SNAP` a `settings.json` that has the sandbox block back (the pre-change scaffold). Install it into three repos: `old-plain`, `old-custom` (add `filesystem.allowWrite: ["~/.x"]` to its sandbox), and `old-keep`. Commit each. Commit to `$SNAP` the removal of that block. Then `--update old-plain`: no `sandbox` key, and the output has `the Bash sandbox is now opt-in`. `--update old-custom`: the sandbox block is unchanged. `--update --sandbox old-keep`: `sandbox.enabled` is True and `profile sandbox` is recorded.
- [ ] **Step 2: Run** `./self-test.sh`. Expected: the new cases FAIL.
- [ ] **Step 3: Implement** the profile file, the `settings.json` removal, and the `install.sh` changes listed under Files. Add `[--sandbox]` to the usage line. Add one sentence to the final "Next" output when `--sandbox` was not given: the sandbox is off, and `--sandbox` turns it on.
- [ ] **Step 4: Run** `./self-test.sh`. Expected: all pass.
- [ ] **Step 5: Commit** `profiles/sandbox/settings.json settings.json install.sh self-test.sh`: "Make the Bash sandbox an opt-in install profile".

### Task 3: The check reports an opt-in sandbox

**Files:**
- Modify: `scripts/check-claude-md.sh:190-195` (the python settings report, which already gets `$ROOT` as `sys.argv[4]`)
- Test: `self-test.sh`, beside the filled light and frontend install checks

**Interfaces:**
- Consumes: `profile sandbox` in `$ROOT/.claude/scaffold-version` (Task 2).
- Produces three outcomes:
  - sandbox on: `ok the Bash sandbox is on` (unchanged).
  - off, no profile recorded: an ok line that contains `the Bash sandbox is off` and `install.sh --sandbox`.
  - off, profile recorded: a warn line that contains `profile sandbox` and `sandbox.enabled`.

- [ ] **Step 1: Write the failing tests.** On the filled light install: the output has `ok    the Bash sandbox is off` and no `warn  the Bash sandbox`. On the `--sandbox` install from Task 2, filled the same way: `ok    the Bash sandbox is on`. Then write `{"sandbox": {"enabled": false}}` to its `.claude/settings.local.json`: the output has a `warn` line with `profile sandbox`.
- [ ] **Step 2: Run** `./self-test.sh`. Expected: the new cases FAIL.
- [ ] **Step 3: Implement** the three outcomes.
- [ ] **Step 4: Run** `./self-test.sh`. Expected: all pass.
- [ ] **Step 5: Commit** `scripts/check-claude-md.sh self-test.sh`: "Stop warning about a sandbox that the project did not opt into".

### Task 4: Documentation, full check, and plan removal

**Files:**
- Modify: `README.md` (line 20: settings no longer include the sandbox; options table: a `--sandbox` row), `docs/safety.md` (line 15 bullet and the "The sandbox has a cost" item: the sandbox is opt-in, why, and that this repository keeps it on), `profiles/frontend/rules/frontend-design.md:49` (approve the network access when the project uses the sandbox and it asks), `CLAUDE.md` Architecture (`profiles/frontend/` becomes `profiles/`)
- Delete: `docs/superpowers/plans/2026-12-05-sandbox-opt-in.md`

- [ ] **Step 1:** Make the edits. Keep README under 150 lines. `CLAUDE-template.md` and `dev/light-variant.md` do not mention the sandbox or install options, so `CLAUDE-light.md` needs no rebuild. Confirm with `python3 dev/build-light.py` (no diff).
- [ ] **Step 2: Run** `.claude/scripts/check.sh`. Expected: it passes.
- [ ] **Step 3: Commit** the edited docs and the plan deletion: "Document the opt-in sandbox".
