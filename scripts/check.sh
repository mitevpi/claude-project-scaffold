#!/bin/sh
# check.sh: the project's full check. Fill it in once, at install.
#
# Put the full test suite, the linter, and the typechecker here, in the order
# a failure is cheapest to find. Exit non-zero when any of them fails.
#
#   npm test && npm run lint && npx tsc --noEmit
#
# Who runs it:
#   - land-branch.sh runs it in the rebased branch's checkout before it
#     fast-forwards the base. It takes this file from the base branch's
#     committed tree, never from the branch it lands, so a branch cannot
#     weaken the check that judges it.
#   - An agent runs it as the last step of its definition of done. An allow
#     rule in settings.json lets it run with no prompt.
#
# Why a committed file and not a command-line argument: an allow rule cannot
# tell a check command from any other command. A script that ran its argument
# would run anything with no prompt.
#
# check-claude-md.sh fails while the marker line below remains. Delete it when
# you fill this file in.

# scaffold: not configured
echo "check.sh is not configured. Put the project's test, lint, and typecheck commands in .claude/scripts/check.sh." >&2
exit 2
