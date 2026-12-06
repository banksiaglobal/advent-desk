#!/usr/bin/env bash
# Runs inside the SCO container after IRIS has started (iris-main --after).
# Installs or updates Advent Desk. Safe to run on every start:
#   1. download the contest dataset if it is not there yet
#   2. load and compile the AdventDesk classes from /opt/advent-desk/src
#   3. run AdventDesk.Setup.Installer (web applications, dataset load, settings)
#
# It can also be run by hand:  docker compose exec sco /opt/advent-desk/scripts/iris-init.sh
set -uo pipefail

APP_DIR="${ADVENT_DESK_DIR:-/opt/advent-desk}"
STATE_DIR="${ADVENT_DESK_STATE_DIR:-/durable/advent-desk}"
export DATASET_DIR="${DATASET_DIR:-$STATE_DIR/dataset}"
# An empty DATASET_REF (compose passes it through) means "use the pinned default".
[ -n "${DATASET_REF:-}" ] || unset DATASET_REF
INSTANCE="${ISC_PACKAGE_INSTANCENAME:-IRIS}"
NAMESPACE="${ADVENT_DESK_NAMESPACE:-SC}"
MARKER="$STATE_DIR/installed"
LOG="$STATE_DIR/install.log"

mkdir -p "$STATE_DIR"
rm -f "$MARKER"

log() { echo "[advent-desk] $*" | tee -a "$LOG"; }

log "install started $(date -u +%Y-%m-%dT%H:%M:%SZ)"

if ! "$APP_DIR/scripts/fetch-dataset.sh" >>"$LOG" 2>&1; then
  log "WARNING: the contest dataset could not be downloaded. Advent Desk is installed without data."
  log "Check the network and run: docker compose exec sco /opt/advent-desk/scripts/iris-init.sh"
fi

# ObjectScript run through 'iris session' cannot return an exit code reliably,
# so the installer prints a marker line and we look for it.
# The cube classes were renamed to carry the names of their cubes. On an instance
# installed before that, the old classes go first: two classes cannot define one cube.
OUT="$(iris session "$INSTANCE" -U "$NAMESPACE" <<EOF 2>&1
for old="DeliveryCube:AdventDeskDeliveries","LotCube:AdventDeskLots" { set class="AdventDesk.Analytics."_\$piece(old,":",1) if ##class(%Dictionary.ClassDefinition).%ExistsId(class) { do ##class(%DeepSee.Utils).%KillCube(\$piece(old,":",2),0) do \$system.OBJ.Delete(class,"-d") write !,"[advent-desk] removed the old cube class ",class } }
set sc=\$system.OBJ.ImportDir("$APP_DIR/src","*.cls;*.inc;*.mac","ck",.errors,1)
if 'sc { do \$system.Status.DisplayError(sc) write !,"ADVENT_DESK_INSTALL=FAILED",! halt }
set sc=##class(AdventDesk.Setup.Installer).Run("$APP_DIR","$DATASET_DIR","${ADVENT_DESK_TODAY:-}")
if 'sc { do \$system.Status.DisplayError(sc) write !,"ADVENT_DESK_INSTALL=FAILED",! halt }
write !,"ADVENT_DESK_INSTALL=OK",!
halt
EOF
)"
echo "$OUT" >>"$LOG"

if echo "$OUT" | grep -q "ADVENT_DESK_INSTALL=OK"; then
  date -u +%Y-%m-%dT%H:%M:%SZ >"$MARKER"
  log "install finished. API: /api/advent-desk/v1/meta"
else
  log "install FAILED, see $LOG"
  echo "$OUT" | tail -40
  # As the start hook of the container a failure must not stop IRIS: the container
  # stays up and unhealthy, so the log can be read and the script run again.
  # Run by hand with --strict to get a non-zero exit code.
  if [ "${1:-}" = "--strict" ]; then exit 1; fi
fi
