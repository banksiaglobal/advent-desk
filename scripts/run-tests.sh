#!/usr/bin/env bash
# Runs the %UnitTest classes of AdventDesk.Test inside the SCO container:
#   docker compose exec -T sco /opt/advent-desk/scripts/run-tests.sh
# The classes are compiled by scripts/iris-init.sh, run that first after editing them.
set -uo pipefail

INSTANCE="${ISC_PACKAGE_INSTANCENAME:-IRIS}"
NAMESPACE="${ADVENT_DESK_NAMESPACE:-SC}"

OUT="$(iris session "$INSTANCE" -U "$NAMESPACE" <<'EOF_IRIS' 2>&1
do ##class(AdventDesk.Test.Runner).Run()
halt
EOF_IRIS
)"
echo "$OUT"
echo "$OUT" | grep -q "ADVENT_DESK_TESTS=OK"
