#!/bin/sh
# format.sh: format one file in place. Fill it in once, at install.
#
# Usage: .claude/scripts/format.sh <file>
#
# The format-on-edit hook runs it after each Edit or Write, with the file's
# absolute path, from the root of the checkout that holds the file. Format the
# file when the project formats files of its kind, and exit 0 when it does
# not. Exit non-zero only when the formatter fails, for example on a syntax
# error: the hook then shows the output to the agent.
#
#   case "$1" in
#     *.ts|*.tsx|*.js|*.css|*.md) npx --no-install prettier --write "$1" ;;
#     *.py) ruff format -q "$1" ;;
#   esac
#
# Why a hook and not a written rule: "run the formatter" in CLAUDE.md is a
# preference that an agent follows most of the time. A hook runs every time,
# so a diff never mixes formatting noise with the change.
#
# check-claude-md.sh warns while the marker line below remains. Delete it when
# you fill this file in. Until then the hook does nothing.

# scaffold: not configured
exit 0
