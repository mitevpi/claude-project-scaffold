# Safety: what the controls do and what they do not

The scaffold makes an agent's work easier to review, and it stops common mistakes. It
is not a security boundary. Run untrusted work in a container.

## The controls, from strongest to weakest

1. **Settings and hooks.** They run outside the model, so the agent cannot ignore them.
   - `settings.json` denies destructive commands, such as `git reset --hard`, a force
     push, and `rm -rf`. It asks first before a pull request, a dependency change,
     Docker, `terraform apply`, kubectl, and an edit to the scaffold's own controls.
   - An ask rule prompts even in auto mode, and it wins over every allow rule, so
     "don't ask again" never removes it. The scaffold does not ask before a push,
     `land-branch.sh`, or `check.sh`.
   - The Bash sandbox limits where a command writes and which hosts it reaches. It is
     the only control that sees what a command does, not only its text. It is on only
     when the install used `--sandbox`.
   - `block-subagent-git.sh` limits what a subagent can do with git (see below).
2. **Agent definitions.** `researcher` and `reviewer` have no write tools and no shell,
   so they cannot change a file, whatever their prompt says.
3. **Written rules** in `CLAUDE.md` and in each brief. The agent follows them most of
   the time. Never rely on a written rule alone when a mistake destroys work.

## The git hook

A subagent can read the repository and commit its own work. It cannot change branches,
merge, push, or delete anything.

| A subagent can | A subagent cannot |
| --- | --- |
| Read: `status`, `diff`, `log`, `show`, and similar commands | `push`, `checkout`, `switch`, `restore`, `merge`, `rebase`, `reset`, `cherry-pick`, `revert`, `clean`, `tag` |
| List branches, worktrees, stashes, and remotes | Create, move, or delete a branch, worktree, stash, or remote |
| `git add` and `git rm` of named paths | Stage the whole tree (`add -A`, `.`, a glob), or force with `-f` |
| `git commit -m` | Commit with `-a`, `--amend`, or `--no-verify`, or bypass a hook |
| `git config --get` | Set a config value, or change `core.hooksPath` |
| | Run `land-branch.sh` |

The hook reads the whole command line. It finds git after `env`, `xargs`, `bash -c`,
`eval`, inside `$(...)`, in a heredoc, and in other places. It blocks any git command it
does not know. The self-test has a case for each form.

For the main session, the hook blocks only the destructive commands that the deny rules
also block, because a deny rule does not match forms such as `git -C <path> reset --hard`.
Every other git command depends on the permission mode.

## Limits

- **Permission rules match text.** A command spelled another way, put in a script, or
  run through an interpreter can get past them.
- **The hook cannot see git inside a script file or `python3 -c`.** It blocks a subagent
  command that mentions git when it cannot parse it. It allows the main session when it
  fails, so that a broken hook does not stop every session.
- **The `Read` deny rules keep secrets out of the file tools only.** They block `.env`,
  keys, and token files. They do not stop `cat .env` through Bash.
- **The `researcher` can fetch web pages.** A page can hold a prompt injection that
  tells it to leak a file through a URL. Give it a narrow brief, and keep secrets out of
  the tree.
- **Two sessions in one checkout share one working tree.** Each can commit, stash, and
  switch branches. The session-start hook warns, but it does not lock. Start each
  parallel session in its own worktree.
- **Without the sandbox, Bash can rewrite the scaffold's own controls.** The ask rules
  guard the settings, hooks, scripts, and agents against the Edit tool only, so `sed -i`
  or a redirect gets past them. The sandbox blocks Bash writes to the settings, hooks,
  agents, and skills, but not to `.claude/scripts/`. `land-branch.sh` runs `check.sh` from the base branch's last
  commit, so an uncommitted edit does not change the check. Read every diff that
  touches `.claude/`.
- **Agent teams share one working directory.** A teammate gets no worktree. With teams
  turned on, a named Agent call starts a teammate unless it sets isolation itself.
  `wave-implementer` always does. Do not use teams for agents that write.
- **Worktree isolation reads commands, not their effects.** A `cp` or a redirect from an
  isolated agent can still write into the main checkout.
- **Parallel agents share ports, databases, and caches** unless each brief names its own.
  `.worktreeinclude` copies local config into each worktree, but not installed packages.
- **The sandbox is opt-in.** It blocks tools that write outside the project, such as a
  tool's folder in the home directory, and hosts that are not on its list. It also keeps
  `.git/worktrees` and `.git/config` read-only, so `git worktree add` outside
  `land-branch.sh` needs a retry outside the sandbox. Without it, a command can write
  where you can write and reach any host. To turn it on, commit the install, then run
  `install.sh --update --sandbox`. This repository keeps it on.
- **Auto mode reads its trust settings from user settings only.** Put
  `autoMode.environment` in `~/.claude/settings.json`, and keep `"$defaults"` in it.
- **Prompt injection defeats written rules.** Never leave an agent with write tools
  alone with untrusted content.
- **A subagent can read `git config`,** which includes the user name and email.
