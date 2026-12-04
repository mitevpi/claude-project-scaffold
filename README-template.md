# {{PROJECT_NAME}}

<!--
TEMPLATE USAGE (delete this block once filled in)

This file is for a person who just arrived. `CLAUDE.md` is for the agent. The
Documentation section of CLAUDE.md sets the split.

1. Fill every `{{PLACEHOLDER}}`. Delete any section that does not apply. A short
   README serves a reader better than a full one.
2. The first screen answers three questions: what is this, is it for me, and how do I
   run it.
3. Keep the file under 150 lines. Link to `docs/` for detail, and write a document
   there only when it is necessary. README_LINE_BUDGET changes the check's limit.
4. Do not copy CLAUDE.md. Give only the commands a contributor needs on the first day.
5. Run `.claude/scripts/check-claude-md.sh`. It fails while a placeholder or this
   comment block remains.
-->

{{ONE_SENTENCE: what this project does, in plain language.}}

{{OPTIONAL_BADGES: build status, package version, license.}}

## Why

{{ONE_SHORT_PARAGRAPH: the problem this solves, who it is for, and what it does
differently from the obvious alternative.}}

**Status:** {{prototype | active development | maintained | frozen}}.

## Quick start

**You need:** {{runtime and version, package manager, any system dependency}}.

```
{{clone or install command}}
{{install dependencies}}
{{run}}
```

{{One line on what the reader now sees, so that they know it worked.}}

{{OPTIONAL: `.env.example` lists every variable. Copy it to `.env` and fill it in.
Never commit a real value.}}

## Usage

{{The smallest complete example that does something useful, with its input and its
output.}}

```
{{example}}
```

## How it works

{{OPTIONAL. Delete this section when the code is easy to follow. Otherwise, three to
five lines: the main parts, and how a request or a record moves through them.}}

## Development

| Purpose | Command |
| --- | --- |
| Install deps | `{{...}}` |
| Run | `{{...}}` |
| Tests, lint, and typecheck | `.claude/scripts/check.sh` |

Every change arrives with the test that proves it, written first.

## Contributing

{{Delete or reduce this section for a private project.}}

1. Read `CLAUDE.md` first. It holds the working agreements and the git model.
2. {{Which branch to target, and how to name a branch.}}
3. {{Commit message format.}}

This repository is set up for [Claude Code](https://claude.com/claude-code). `CLAUDE.md`
and `.claude/` hold that configuration. A person reviews every change before it lands.

## Links

| Document | What it holds |
| --- | --- |
| [CLAUDE.md](CLAUDE.md) | The working agreements, commands, and git model. |

## License

{{SPDX identifier}}. See [LICENSE](LICENSE).
