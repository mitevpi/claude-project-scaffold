# claude-scaffold

A starting setup for a repository that you work on with
[Claude Code](https://claude.com/claude-code) and the
[`superpowers`](https://github.com/obra/superpowers) plugin.

## Why

An agent works better when it knows the project's commands and rules, and when the
risky commands are blocked, not only discouraged. This scaffold gives a project both:
a short manual that the agent reads first, and settings and hooks that stop common
mistakes. The goal is work that you can review, not work that you must trust.

## What you get

| Part | What it does |
| --- | --- |
| `CLAUDE.md` | The manual that Claude reads at the start of each session: commands, architecture, and working rules. |
| `README.md` | A short template for people. |
| `.claude/settings.json` | Permission rules and the hooks. It also removes Claude's co-author line from commits. |
| `.claude/hooks/` | Stop a subagent from changing branches or pushing, block destructive git commands, format each edited file, and show each new session the work already in progress. |
| `.claude/agents/` | `researcher` and `reviewer` can only read. `implementer` and `wave-implementer` can write. Their brief names the files, and `wave-implementer` works in its own worktree. |
| `.claude/scripts/` | `check.sh` and `format.sh`, which you fill in. `land-branch.sh` rebases a finished branch onto the base and fast-forwards it after the check passes. `check-claude-md.sh` checks the install. |
| `.claude/skills/` | `parallel-agent-safety`, for agents that run at the same time, and `ste-writing`, for plain technical English. |

The installer also adds `.gitignore` entries for agent worktrees and scratch files.

## Install

The target must be a git repository with no uncommitted changes, so that the install
is one diff that you can review and undo.

```bash
git clone https://github.com/<your-account>/claude-scaffold.git
cd claude-scaffold
./install.sh /path/to/your-repo
```

Then, in the target repository:

1. Fill every placeholder in double braces in `CLAUDE.md` and `README.md`, and delete
   the usage comment at the top of each.
2. Put your test, lint, and typecheck commands in `.claude/scripts/check.sh`, and your
   formatter in `.claude/scripts/format.sh`.
3. Run `.claude/scripts/check-claude-md.sh`. It fails until the setup is complete.
4. Commit `CLAUDE.md`, `README.md`, and `.claude/`.

The installer never overwrites a file. It lists each file it skipped. `--force`
overwrites them. It merges its rules into an existing `.claude/settings.json`.

**An existing project:** run the same command. Then merge the template's `CLAUDE.md`
into yours by hand. Start with the Commands table and the invariants.

### Options

| Option | Use it when |
| --- | --- |
| *(none)* | Other people share the repository, or `main` is protected. The agent works on a separate base branch. |
| `--light` | You work alone and own `main`. The agent commits to `main`. |
| `--frontend` | The project has a UI. It sets up the [Impeccable](https://impeccable.style) design plugin. |
| `--sandbox` | You want the Bash sandbox. It limits where a command writes and which hosts it reaches, but it blocks some tools. See [docs/safety.md](docs/safety.md). |

With `--frontend`, each person installs the plugin once per machine:

```bash
claude plugin install impeccable@impeccable
```

### Update

```bash
./install.sh --update /path/to/your-repo
```

It refreshes each file that the project did not change, and adds new ones. It keeps
each file that the project changed, and names it. It merges new rules and hooks into
`settings.json`, and keeps the ones the project removed out. It never changes
`CLAUDE.md` or `README.md`. When their templates changed, it prints the command that shows the
change.

## Limits

- **It is not a security boundary.** The rules stop mistakes, not a determined agent or
  a prompt injection. Run untrusted work in a container.
- **It does not review for you.** Read every diff, and read with care any diff that
  changes `.claude/`.
- **Two sessions in one checkout share one working tree.** Start each parallel session
  in its own worktree.
- **The Superpowers workflow uses many tokens.** For a small change, it costs more than
  the work.

[docs/safety.md](docs/safety.md) lists what each control blocks and what it does not.

## Contributing

Read [CLAUDE.md](CLAUDE.md) first. It is this repository's own manual.

| Purpose | Command |
| --- | --- |
| Full check: self-test and shellcheck | `.claude/scripts/check.sh` |
| Self-test only | `./self-test.sh` |
| Rebuild `CLAUDE-light.md` | `python3 dev/build-light.py --write` |
| Try the installer | `./install.sh <scratch-repo>` |

- Add a self-test case for each change in behaviour, and watch it fail first. CI runs
  the self-test on Ubuntu and macOS.
- This repository uses its own `.claude/` setup through symlinks. The sandbox blocks
  shell writes to `hooks/` and `skills/`, so edit them with the Edit tool.

[docs/maintaining.md](docs/maintaining.md) has the checklist for a Superpowers or Claude
Code update, and the decisions that a change must not undo.

## License

MIT. See [LICENSE](LICENSE).
