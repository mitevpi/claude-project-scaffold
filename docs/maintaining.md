# Maintaining the scaffold

## After a Superpowers update

The scaffold was checked against Superpowers 7.0.2. `check-claude-md.sh` warns when the
installed version differs, and it checks points 1, 2, 3, and 5 itself. Re-check all five:

1. **The spec and plan paths** in `brainstorming` and `writing-plans`:
   `docs/superpowers/specs/` and `docs/superpowers/plans/`.
2. **The worktree directory** that `using-git-worktrees` looks for: `.worktrees/`.
3. **The implementer in subagent-driven development still commits its own work.** If
   it stops, the git hook can block `add` and `commit` for a subagent again.
4. **The git commands in the subagent prompts.** A new read command needs a place on the
   hook's allowlist. A reviewer prompt that runs git itself needs `review-package.sh`.
5. **Where the subagent-driven-development ledger lives:** `.superpowers/sdd/` in the
   current worktree. Removing that worktree deletes it.

The plugin installs under `~/.claude/plugins/cache/`, so `grep` finds each point
quickly. Install it from one marketplace only. Two installs can leave an old version
registered.

## After a Claude Code update

These were observed on Claude Code 2.1.336. The parallel-agent tools depend on them:

1. A subagent worktree is `.claude/worktrees/agent-<id>`, on the branch
   `worktree-agent-<id>`. `land-branch.sh` removes worktrees at that path.
2. A `SubagentStop` hook gets the subagent's own worktree as `cwd`.
   `wave-implementer-stop.sh` reads it.
3. `worktree.baseRef: "head"` and `.worktreeinclude` apply to subagent worktrees too.
4. The sandbox keeps `.git/worktrees` and `.git/config` read-only. The
   `excludedCommands` entry for `land-branch.sh` exists for this reason.

## Decisions to keep

- **The git hook lets a subagent commit.** Subagent-driven development needs each
  implementer to commit its own work. The hook blocks the commands that change branches
  or history instead.
- **`land-branch.sh` takes no command.** It runs `check.sh` from the base branch's last
  commit. An earlier version took a command, and its allow rule then let any command run
  with no prompt. A branch must not change the check that judges it.
- **The scaffold is not a plugin.** A plugin cannot ship permission rules, Claude Code
  ignores the hooks in a plugin's agents, and each person must install a plugin before
  it works.
- **Impeccable installs at user scope.** One install serves every project on the
  machine, and one update reaches all of them.
- **`CLAUDE-light.md` is generated** from `CLAUDE-template.md` and
  `dev/light-variant.md`. The two manuals differ only in the git branch model.
- **A personal skill with the same name wins over a project skill.** The check warns
  when a personal `parallel-agent-safety` or `ste-writing` exists.
