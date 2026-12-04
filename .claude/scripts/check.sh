#!/bin/sh
# check.sh: this repository's full check. land-branch.sh runs the copy
# committed on the base branch before every landing.
#
# The scaffold's own payload ships scripts/check.sh as a stub. This file is
# the filled-in copy for the scaffold repository itself.
set -e
cd "$(git rev-parse --show-toplevel)"
./self-test.sh
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck --severity=error install.sh self-test.sh hooks/*.sh scripts/*.sh
else
  echo "note: shellcheck is not installed here, so it did not run. CI runs it." >&2
fi
