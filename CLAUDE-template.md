# CLAUDE.md

<!--
TEMPLATE USAGE (delete this block once filled in)

FULL variant. Use it when `main` is protected, when other people share the repo, or
when releases come from a separate branch. For a solo repo where you own `main`, use
`CLAUDE-light.md` instead. The two files differ only in the Git section's branch model.

1. Fill every `{{PLACEHOLDER}}`. Delete any section that does not apply. An unfilled
   placeholder is worse than a missing section: it teaches the agent to guess.
2. Put the full test, lint, and typecheck commands in `.claude/scripts/check.sh`, and
   the formatter in `.claude/scripts/format.sh`. Delete each file's marker line.
3. Run `.claude/scripts/check-claude-md.sh`. It fails while a placeholder, this block,
   or a stub script remains, and it checks the companion files and settings.
4. Delete the Superpowers workflow section if you do not use the plugin. Sections refer
   to each other by name, so nothing else needs to change.
5. Budget: keep the filled-in file under 200 lines. It is read in full in every
   session, and a longer file costs context and adherence. Move detail into a skill, a
   path-scoped rule in `.claude/rules/`, or `docs/`. CLAUDE_MD_LINE_BUDGET changes the
   check's limit.
6. For a non-Claude agent, symlink `AGENTS.md` to this file. Do not keep two copies.
7. Add an allow rule to `.claude/settings.json` for each focused test command, such as
   `"Bash(npm test:*)"`. A background agent waits at every prompt.
8. FULL variant only: add deny rules for the release branch to `.claude/settings.json`:
   `"Bash(git switch main)"`, `"Bash(git checkout main)"`, `"Bash(git push * main)"`,
   and `"Bash(git push *:main)"`. The shared settings cannot hold them, because a LIGHT
   project commits to `main`.
9. Keep `ask` rules for outward actions and dependencies only. An ask rule prompts even
   in auto mode and wins over every allow rule, so "don't ask again" never sticks.
-->

The internal operating manual for this repository, read first in every session. Files in
`.claude/` enforce parts of it: delete one only with its mentions here.

## Project

- **What it is:** {{ONE_PARAGRAPH: what this project does, and who uses it}}
- **Status:** {{prototype | active development | maintained | frozen}}
- **Stack:** {{languages, frameworks, runtimes, package manager, versions}}
- **Entry points:** {{the files or directories to read first}}

### Architecture

{{The mental model that no single file contains: how the pieces fit, what calls what,
where the boundaries are. 5 to 15 lines.}}

### Invariants and gotchas

{{The things that break silently when someone violates them. This section repays the
effort faster than any other. Examples: "IDs are ULIDs, never sequential"; "the worker
assumes UTC"; "the app reads config once at boot and never reloads it".}}

## Commands

Every command needed to work in this repo. A stale command costs more than a missing one.

| Purpose | Command |
| --- | --- |
| Install deps | `{{...}}` |
| Dev server | `{{...}}` |
| Build | `{{...}}` |
| Test (single file) | `{{...}}` |
| Full check: tests, lint, typecheck | `.claude/scripts/check.sh` |
| Format | `.claude/scripts/format.sh <file>` |

- **Ask before an expensive or slow operation:** {{the e2e suite, deploys, migrations,
  anything that costs money or touches production}}
- **Environment.** `{{.env.example}}` lists the required variables. Never commit a value.

## Superpowers workflow

The `superpowers` plugin's method is the default. These rules settle only the collisions.

- **The gate holds on every path:** nothing gets built before a yes. A small change earns
  a short design in chat and a yes, not a spec file and not silence.
- **Tests.** `superpowers:test-driven-development` is mandatory for every change that
  ships. An approved spike gets no tests and never ships. Never disable, skip, or weaken
  a test to pass a suite. Fix a wrong test as its own change.
- **Worktrees.** `superpowers:using-git-worktrees` may create one without asking, in
  `.worktrees/<branch>` when the harness has no native tool.
- **Specs and plans** keep the plugin's paths under `docs/superpowers/`, committed with
  their work. **`.superpowers/`** is git-ignored scratch. Never commit it. Removing a
  worktree deletes the SDD ledger inside it, so land its branch only when the plan is done.
- **Executing a plan.** The template is the brief; the agent grants the tools. Dispatch
  implementers as `implementer` and reviewers as `reviewer`, with a model tier each time.
  Per-task review: {{a mid tier}}. Whole-branch review: {{the most capable tier}}. The
  `reviewer` holds no shell: for a review the SDD scripts do not package, run
  `.claude/scripts/review-package.sh <base> <head>` and give it the printed path.
- **Finishing a branch.** Approving a plan or a design approves its landing (`Integration:`
  land, the default; keep; or PR). Skip the finish menu, run `land-branch.sh`, and report
  the SHAs and the undo. Show the menu if a finding remains or the script refuses.

## Git

### Branch model

- **The base branch is `{{feature-dev}}`, not `{{main}}`.** `{{main}}` belongs to the repo
  owner for releases. Never check it out, commit to it, merge into it, or delete it. Never
  delete `{{feature-dev}}` either. The owner promotes `{{feature-dev}}` to `{{main}}` by
  hand. Do not open or suggest a PR that targets `{{main}}`.
- **Cut one short-lived branch per plan or task from `{{feature-dev}}`.** Never reuse a
  branch for unrelated work. You may create these without permission.
- **Land a branch with `.claude/scripts/land-branch.sh <branch> {{feature-dev}}`.** It
  rebases, runs the check, fast-forwards the base, removes the branch's worktree, and
  deletes the branch. It runs with no prompt, and the hook blocks it for a subagent. It
  refuses, and loses nothing, when a worktree holds uncommitted work, the rebase
  conflicts, or the check fails: report the refusal and stop. Never land a branch by
  hand. When `{{feature-dev}}` tracks a remote, run `git pull --ff-only` there first.
- **Your own branches and worktrees need no permission:** switch, remove a clean one,
  delete a landed one with `git branch -d`. Anything you did not make needs a request in
  that turn. Never stash, reset, or commit someone else's work.
- **Use `git switch` for branches and `git restore` for files.** `git checkout` does both,
  and can discard edits.

These git rules are a deliberate override of the plugin's defaults, not drift.

### Commits

- **Commit each coherent piece of finished work when it completes,** and only after the
  check passes. Stage explicit paths, never `git add -A`.
- **The commit belongs to the repo owner.** No `Co-Authored-By: Claude` trailer and no
  other self-attribution. The `attribution` setting turns the harness default off.
- **Message format:** {{conventional commits | plain imperative subject}}. Keep the subject
  under 72 characters. The body explains why, not what.

### Never (`settings.json` denies most of these)

- A force push of any kind, or a rewrite of pushed history. A bypass of a hook or CI.
- Anything that destroys uncommitted work you did not create.
- A commit with a secret, a credential, a large binary, or a vendored dependency.
- A push or a PR that nobody asked for. A requested push needs no second confirmation.

## Parallel agents

These rules are absolute. They override any plan, skill, or subagent prompt.

- **One session per checkout.** Start each parallel session in its own worktree:
  `claude --worktree <name>`, or the desktop app's worktree option. Work you did not make
  belongs to someone else: report it, and never stash, restore, or commit it.
- **Sequential is the default.** Before any wave, read the `parallel-agent-safety` skill
  and follow it. A plan wave needs the owner's yes.
- **At most {{MAX_PARALLEL_WRITERS: 3}} write-capable agents,** each dispatched as
  `wave-implementer`, one writer per file. Never use agent teams for writers.
- **Grant tools. Do not request behaviour.** Use the agents in `.claude/agents/`. "Do not
  edit" in a prompt is not a control.

## Documentation

Keep documentation short. Write what a reader needs, and link to the rest.

- **`README.md`** is for a person who just arrived: what the project is, how to use
  it, how to develop it, and links. Keep it under 150 lines.
- **`CLAUDE.md`** is for the agent. Keep it under 200 lines, and keep a line only if
  the agent makes a mistake without it. Put guidance for some files only in
  `.claude/rules/<topic>.md` with a `paths:` list.
- **`docs/`** holds detail that neither file can hold. Write a document there only when
  the user asks for it, or when the work cannot continue without it. Answer research
  in chat unless the user asks for a document.
- **One fact, one file.** Other files give one line and a link. Record no count that
  goes stale, such as the number of tests.

**Update triggers.** In the same commit as the change, revise the file that holds the
fact when a change alters a command, an invariant, a boundary, or a dependency.

## Code comments

Explain the **why**, not the **what**, in the same commit as the code. Give every public
API a doc comment in {{TSDoc / PEP 257 docstrings / rustdoc / ...}}. Explain the
constraint behind each non-obvious decision. Do not narrate the next line. **A comment
that lies is worse than none.** Change it with the behaviour.

## Working agreements

### Verify before you conclude

Never invent a fact, a path, a command, an API, a version, or a number. A claim is
**verified** only when you ran the check or read the source. Label any other claim that
matters **unverified**, and say what would verify it. Report what you observed, first
anything unverified, unfinished, or broken. This binds every subagent too.

### Definition of done

A task ends when all of these hold, and you observed each one in this session:

1. `.claude/scripts/check.sh` passes.
2. You looked at each UI change, rendered, at the sizes it ships at: a screenshot or
   the browser. Any other browser use needs a reason stated first and a yes.
3. Comments and docs match the Documentation and Code comments sections.
4. The work sits committed on the correct branch.
5. You stated everything that is incomplete or uncertain.

### Stop and ask before

- You add, remove, or upgrade a dependency.
- You change a public API, a schema, or a data migration.
- You touch auth, payments, secrets, or anything user-facing and irreversible.
- You run a destructive or non-local operation: a deploy, production data, a force push.
- Two reasonable readings of a requirement exist. Ask once, and spell out both readings.

## Style

- **Write to the ASD-STE100 Simplified Technical English writing rules** in chat, docs,
  commits, comments, and briefs: active voice, one instruction per sentence, short
  sentences, simple tenses. The `ste-writing` skill holds the full rule set. Never claim
  STE compliance. Product copy that users read in the UI follows the brand voice
  instead, as `DESIGN.md` or the design brief states it.
- Be concise, but keep every word the grammar needs. No em-dash in prose.
- Name new files and folders in {{kebab-case, or the language's own convention}}.
