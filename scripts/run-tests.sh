#!/usr/bin/env bash
# Runs the %UnitTest classes of AdventDesk.Test inside the SCO container:
#   docker compose exec -T sco /opt/advent-desk/scripts/run-tests.sh
# The classes are compiled by scripts/iris-init.sh, run that first after editing them.
#
# How to read the output: %UnitTest.Manager ends every class with "All PASSED" or
# "Some FAILED", and that line speaks of the one class only. The end of the output
# is the run as a whole: the list of what failed, when anything did, and as the
# last line ADVENT_DESK_TESTS=OK or ADVENT_DESK_TESTS=FAILED. The exit code says
# the same: 0 or 1.
set -uo pipefail

INSTANCE="${ISC_PACKAGE_INSTANCENAME:-IRIS}"
NAMESPACE="${ADVENT_DESK_NAMESPACE:-SC}"

# Run as the command of the session, not typed into it: the output then ends with
# the last line the runner writes, and no prompt of the terminal comes after it.
OUT="$(iris session "$INSTANCE" -U "$NAMESPACE" '##class(AdventDesk.Test.Runner).Run()' </dev/null 2>&1)"
echo "$OUT"
# No pipe after echo or into grep -q: grep -q leaves at the first match, and an
# echo that is still writing then dies of SIGPIPE, which pipefail turns into exit
# code 141 for tests that passed.
VERDICT="$(grep -x -e 'ADVENT_DESK_TESTS=OK' -e 'ADVENT_DESK_TESTS=FAILED' <<<"$OUT" | tail -n 1)"
if [ -z "$VERDICT" ]; then
  # A run that broke off before the runner gave its verdict has failed too
  VERDICT="ADVENT_DESK_TESTS=FAILED"
  echo
  echo "The run ended without a verdict of AdventDesk.Test.Runner: its classes are not compiled, or the session broke off."
  echo "$VERDICT"
elif [ "$(tail -n 1 <<<"$OUT")" != "$VERDICT" ]; then
  # Whatever was written after it, the verdict is the last line
  echo "$VERDICT"
fi
[ "$VERDICT" = "ADVENT_DESK_TESTS=OK" ]
