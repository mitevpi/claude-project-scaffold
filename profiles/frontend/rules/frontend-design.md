# Frontend design

This project uses the Impeccable plugin for visual design. These rules settle where it
meets the rest of this manual. `install.sh --frontend` installed this file. It has no
`paths:` list, so it loads in every session: the skill order below governs planning,
before any UI file is open.

## Install

Impeccable is a user-scope plugin: one install per machine serves every project. If the
`impeccable:impeccable` skill is missing, tell the owner to run
`claude plugin install impeccable@impeccable`. Do not copy the skill into
`~/.claude/skills/` or into the project: a second copy runs a second version.

## Which skill decides what

- **`superpowers:brainstorming` decides what to build and why.** It ends at an approved
  design of the behaviour.
- **`impeccable:impeccable` decides how it looks:** the visual direction, the comp, the
  build, the critique, and the polish. Load it for every UI change once brainstorming
  has settled the scope, and on its own for a design, critique, audit, or polish request.
- **When both apply, brainstorming runs first.** Its visual companion may show options
  for behaviour and layout. It does not choose a visual direction: Impeccable does.
- **Do not use the `frontend-design` plugin here.** `settings.json` turns it off. Two
  design skills give two answers to one question.

## Sources of truth

- **`PRODUCT.md`** says who the product serves and what it must do. **`DESIGN.md`** is
  the design system. Impeccable writes both. Read them. Do not restate them elsewhere.
- **Commit** `PRODUCT.md`, `DESIGN.md`, `.impeccable/config.json`, `.impeccable/design.json`,
  `.impeccable/surfaces/`, `.impeccable/live/config.json`, and
  `.impeccable/critique/ignore.md`. `.impeccable/config.local.json` stays on each
  machine, and `.gitignore` covers it. Impeccable's runtime directories ignore
  themselves. Never ignore all of `.impeccable/`: teammates and worktrees lose the design.
- **In a wave, these files are hotspots.** The orchestrator owns them. No
  `wave-implementer` edits them.

## Verification

- **Look at every UI change** rendered, at the sizes it ships at, with Impeccable's
  `shot` command or the browser. This needs no request.
- **The detector hooks come with the plugin.** Fix a real finding. Add an ignore only as
  Impeccable's hooks reference allows, with a reason.
- **Do not run `impeccable hooks on`.** It writes Claude Code settings from a binary,
  past the ask rules that guard them. The plugin already wires its hooks. If
  `impeccable hooks status` reports them unwired, tell the owner instead.
- **The launcher downloads its engine once per machine.** If the project uses the Bash
  sandbox, approve that network access when the sandbox asks for it.

## Copy

Product copy that users read in the UI follows the brand voice in `DESIGN.md`, not the
ASD-STE100 rules. Chat, docs, commits, and comments still follow the Style section.

## Agents

Impeccable's subagents, such as its finish reviewer and documenter, come with the plugin.
The git hook limits them like any subagent: they may read history and commit their own
work, but never branch, merge, or push.
