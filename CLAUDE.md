# CLAUDE.md

The internal operating manual for the claude-scaffold repository, read first in every
session. It is the light manual, filled in for this repository. Files in `.claude/`
enforce parts of it: delete one only with its mentions here.

## Project

- **What it is:** a starting configuration for a repository worked on with Claude Code
  and the `superpowers` plugin: two manual templates, a permission ruleset, hooks,
  subagent definitions, skills, an installer, and an optional frontend profile.
- **Status:** maintained.
- **Stack:** POSIX shell for the hooks, bash for the scripts and the installer, Python 3
  for JSON and the light-manual build. No package manager, no dependencies.
- **Entry points:** `README.md`, then `install.sh`, `settings.json`, and `hooks/`.

### Architecture

The repository holds two things: the **payload** that `install.sh` copies into a target,
and the **scaffold tooling** that never leaves.

- **Payload:** `settings.json`, `agents/`, `hooks/`, `scripts/`, `skills/`, `docs/`,
  `.worktreeinclude`, the two `CLAUDE-*.md` templates, `README-template.md`, and
  `profiles/frontend/`. `install.sh` copies it from the committed `HEAD`, never from the
  working tree, and `install.sh --update` merges it three ways against the commit that
  `.claude/scaffold-version` records.
- **Tooling:** `install.sh`, `self-test.sh`, and `dev/`. `dev/build-light.py` generates
  `CLAUDE-light.md` from `CLAUDE-template.md` and `dev/light-variant.md`.
  `dev/merge-settings.py` merges settings for the installer.
- **Dogfood:** this repository runs its own payload. `.claude/hooks`, `agents`, and
  `skills` are symlinks to the payload, and so is each file in `.claude/scripts/`
  except `check.sh` and `format.sh`, which hold this repository's own commands.
  `.claude/settings.json` is the payload's settings plus this repository's allow rules.

### Invariants and gotchas

- **`CLAUDE-light.md` is generated.** Edit `CLAUDE-template.md` or
  `dev/light-variant.md`, then run `python3 dev/build-light.py --write`.
- **Hooks run under `/bin/sh`:** dash on Ubuntu, bash 3.2 on macOS. Write POSIX shell in
  them. bash 3.2 misparses a heredoc with unbalanced parentheses inside `$(...)`.
- **Every `mktemp` names a template under `$TMPDIR`.** A bare one fails in the sandbox.
- **A hook fails open for the main session and closed for a subagent git command.** A
  hook that blocks on its own errors stalls every session.
- **`docs/` is payload.** It holds only the stubs that ship. This repository's own specs
  and plans go to `dev/specs/` and `dev/plans/`, never `docs/superpowers/`.
- **`.claude/settings.json` holds every payload rule, hook, and key.** The self-test
  fails when the payload gains one that this file lacks.
- **`README.md` is the document of record** for what the scaffold does and why.

## Commands

| Purpose | Command |
| --- | --- |
| Install deps | none |
| Full check: self-test and shellcheck | `.claude/scripts/check.sh` |
| Self-test only | `./self-test.sh` (about a minute) |
| Rebuild the light manual | `python3 dev/build-light.py --write` |
| Check a filled install | `.claude/scripts/check-claude-md.sh <target>` |
| Try the installer | `./install.sh [--light] [--frontend] <scratch-repo>` |

- **Ask before** running `install.sh` against a real repository other than a scratch one.

## Superpowers workflow

The `superpowers` plugin's method is the default. These rules settle only the collisions.

- **The gate holds on every path:** nothing gets built before a yes. A small change earns
  a short design in chat and a yes, not a spec file and not silence.
- **Tests.** `superpowers:test-driven-development` is mandatory for every change that
  ships: add a `self-test.sh` case, and watch it fail first. An approved spike gets no
  tests and never ships. Never disable, skip, or weaken a test to pass the suite.
- **Specs and plans go to `dev/specs/` and `dev/plans/`,** not the plugin's default
  `docs/superpowers/`, because `docs/` ships to every target. **`.superpowers/`** is
  git-ignored scratch. Never commit it.
- **Executing a plan.** The template is the brief; the agent grants the tools. Dispatch
  implementers as `implementer` and reviewers as `reviewer`, with a model tier each time.
  Per-task review: a mid tier. Whole-branch review: the most capable tier. The
  `reviewer` holds no shell: run `.claude/scripts/review-package.sh <base> <head>` and
  give it the printed path.
- **Finishing a branch.** Approving a plan or a design approves its landing (`Integration:`
  land, the default; keep; or PR). Skip the finish menu, run `land-branch.sh`, and report
  the SHAs and the undo. Show the menu if a finding remains or the script refuses.

## Git

### Branch model

- **The base branch is `main`.** You own it. Commit to it directly for a small,
  finished, tested change. Cut a branch for anything larger.
- **Cut one short-lived branch per plan or task from `main`.** Never reuse a branch for
  unrelated work. You may create these without permission.
- **Land a branch with `.claude/scripts/land-branch.sh <branch> main`.** It rebases, runs
  the check, fast-forwards `main`, removes the branch's worktree, and deletes the branch.
  It refuses, and loses nothing, when a worktree holds uncommitted work, the rebase
  conflicts, or the check fails: report the refusal and stop. Run `git pull --ff-only`
  on `main` first when it tracks a remote.
- **Your own branches and worktrees need no permission:** switch, remove a clean one,
  delete a landed one with `git branch -d`. Never stash, reset, or commit someone else's
  work. Use `git switch` for branches and `git restore` for files.

### Commits

- **Commit each coherent piece of finished work when it completes,** and only after the
  check passes. Stage explicit paths, never `git add -A`.
- **Message format:** a plain imperative subject under 72 characters that says what the
  change does for a user of the scaffold. The body explains why.

### Never (`settings.json` denies most of these)

- A force push of any kind, or a rewrite of pushed history. A bypass of a hook or CI.
- Anything that destroys uncommitted work you did not create.
- A push or a PR that nobody asked for. A requested push needs no second confirmation.

## Parallel agents

These rules are absolute. They override any plan, skill, or subagent prompt.

- **One session per checkout.** Start each parallel session in its own worktree.
- **Sequential is the default.** Before any wave, read the `parallel-agent-safety` skill
  and follow it. At most 2 write-capable agents, each a `wave-implementer`. `self-test.sh`
  and `README.md` are hotspots: one writer at a time, and that writer is the orchestrator.

## Documentation

- **`CLAUDE.md`** stays under 200 lines. **`README.md`** is the public document and the
  record of every design decision. Change it in the same commit as the behaviour.
- **The scaffold's prose follows the `ste-writing` rules,** the templates included. A
  file that instructs an agent, such as a skill or an agent definition, is not
  documentation: keep it as short as its job allows.
- **Update triggers.** In the same commit, revise the README and both manual templates
  when a change alters a command, a control, a path the scaffold depends on, or the
  version of Superpowers or Claude Code it was checked against. Record no count that
  goes stale.

## Working agreements

### Verify before you conclude

Never invent a fact, a path, a command, an API, a version, or a number. A claim about
Claude Code or Superpowers behaviour is **verified** only when you read the current docs
or the installed plugin, or observed it. Label any other claim **unverified**.

### Definition of done

1. `.claude/scripts/check.sh` passes.
2. Every changed behaviour has a self-test case that failed before the change.
3. `CLAUDE-light.md` is rebuilt, and the README says what changed and why.
4. The work sits committed on the correct branch.
5. You stated everything that is incomplete or uncertain.

### Stop and ask before

- You weaken a control: a deny rule, an ask rule, a hook guard, or a tool grant.
- You add a runtime dependency beyond POSIX shell, bash, git, and Python 3.
- Two reasonable readings of a requirement exist. Ask once, and spell out both readings.

## Style

- **Write to the ASD-STE100 Simplified Technical English writing rules** in chat, docs,
  commits, comments, and briefs. The `ste-writing` skill holds the full rule set.
- Be concise, but keep every word the grammar needs. No em-dash in prose.
- Name new files in kebab-case.
