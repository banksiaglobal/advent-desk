#!/usr/bin/env bash
# Checks the IPM installation of Advent Desk from start to finish, on a throwaway
# container of the plain SCO image:
#   1. start SCO as it comes out of the image
#   2. install IPM (InterSystems Package Manager) into it
#   3. build the package from this folder, as "zpm publish" would
#   4. start a second plain SCO, install that package there: nothing of this
#      repository is on that server except the package file
#   5. run the unit tests
#
#   scripts/ipm-check.sh           run the check, remove the containers afterwards
#   scripts/ipm-check.sh --keep    leave the second container running (advent-desk-ipm-check)
#
# Needs Docker and a network that reaches pm.community.intersystems.com and
# raw.githubusercontent.com. Prints IPM_CHECK=OK.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="${SCO_IMAGE:-containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3}"
NAME="advent-desk-ipm-check"
KEEP=0
[ "${1:-}" = "--keep" ] && KEEP=1

# Before anything is started: module.xml names every package of src/
"$ROOT/scripts/module-check.sh" || { echo "IPM_CHECK=FAILED"; exit 1; }

WORK="$(mktemp -d)"
cleanup() {
  [ "$KEEP" -eq 1 ] || docker rm -f "$NAME" >/dev/null 2>&1 || true
  docker rm -f "$NAME-build" >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

session() { # container, namespace; ObjectScript on stdin
  { cat; echo; echo halt; } | docker exec -i "$1" iris session IRIS -U "$2" 2>&1 | sed $'s/\x1b\\[[0-9;]*[A-Za-z]//g'
}

start_with_ipm() { # container name, extra docker arguments
  local name="$1"; shift
  docker rm -f "$name" >/dev/null 2>&1 || true
  docker run -d --name "$name" "$@" "$IMAGE" >/dev/null
  for _ in $(seq 1 90); do
    docker exec "$name" iris qlist IRIS 2>/dev/null | grep -q running && break
    sleep 2
  done
  sleep 10
  # The SCO image keeps routine mappings of an earlier IPM, so IPM goes into %SYS
  # and is mapped from there (see docs/sco-notes.md).
  session "$name" %SYS <<'IRIS' | grep -E "IPM_INSTALL|zpm [0-9]" || true
set r=##class(%Net.HttpRequest).%New(),r.Server="pm.community.intersystems.com",r.SSLConfiguration="ISC.FeatureTracker.SSL.Config" set sc=r.Get("/packages/zpm/latest/installer") if sc set sc=$system.OBJ.LoadStream(r.HttpResponse.Data,"c-d")
write !,"IPM_INSTALL=",$select(sc=1:"OK",1:$system.Status.GetErrorText(sc)),!
zpm "enable -map -globally"
IRIS
  session "$name" SC <<'IRIS' | grep -q "IPM_READY" || { echo "IPM did not install into $name"; exit 1; }
if ##class(%Dictionary.CompiledClass).%ExistsId("%IPM.Main") write !,"IPM_READY",!
IRIS
}

echo "== 1/5 plain SCO with IPM, to build the package"
start_with_ipm "$NAME-build" -v "$ROOT:/opt/advent-desk:ro"

echo "== 2/5 load the module from this folder and build the package"
session "$NAME-build" SC <<'IRIS' >"$WORK/build.log"
zpm "load /opt/advent-desk"
zpm "advent-desk package"
IRIS
grep -E "^\[installer\]   |Activate SUCCESS|Package SUCCESS|ERROR" "$WORK/build.log" || true
grep -q "Package SUCCESS" "$WORK/build.log" || { tail -40 "$WORK/build.log"; echo "IPM_CHECK=FAILED"; exit 1; }
PACKAGE="$(docker exec "$NAME-build" sh -c 'ls -t /usr/irissys/mgr/Temp/*/advent-desk-*.tgz | head -1')"
mkdir -p "$WORK/pkg"
docker cp "$NAME-build:$PACKAGE" "$WORK/pkg/advent-desk.tgz" >/dev/null
docker rm -f "$NAME-build" >/dev/null
echo "package: $(basename "$PACKAGE"), $(wc -c <"$WORK/pkg/advent-desk.tgz" | tr -d ' ') bytes"

echo "== 3/5 a second plain SCO with IPM and nothing but the package file"
start_with_ipm "$NAME" -v "$WORK/pkg:/pkg:ro"

echo "== 4/5 install the package"
session "$NAME" SC <<'IRIS' >"$WORK/install.log"
zpm "load /pkg/advent-desk.tgz"
zpm "list"
IRIS
grep -E "^\[installer\]|^\[dataset\] loading|^\[own dataset\]|Activate SUCCESS|^advent-desk|ERROR" "$WORK/install.log" || true
grep -q "Activate SUCCESS" "$WORK/install.log" || { tail -40 "$WORK/install.log"; echo "IPM_CHECK=FAILED"; exit 1; }
# SCO holds the lock of a cube while it synchronises it, every minute, and the loader
# of the dataset builds again when it meets that (AdventDesk.Setup.Dataset.BuildCubes).
# A build that was tried again and went through is no error; one that gave up is.
lock_met="$(grep -c '^\[dataset\] cube build failed: .*Unable to obtain the lock on cube' "$WORK/install.log" || true)"
builds="$(grep -c '^\[dataset\] building SCO analytics cubes' "$WORK/install.log" || true)"
if [ "$lock_met" -gt 0 ] && [ "$builds" -le "$lock_met" ]; then
  echo "the cubes of SCO were not built: the lock was met $lock_met time(s) in $builds build(s)"; echo "IPM_CHECK=FAILED"; exit 1
fi
[ "$lock_met" -eq 0 ] || echo "the cube build met the lock of SCO $lock_met time(s) and went through on the next try"
if grep -v "Unable to obtain the lock on cube" "$WORK/install.log" | grep -q "ERROR"; then echo "IPM_CHECK=FAILED"; exit 1; fi

echo "== 5/5 unit tests on the installed package"
session "$NAME" SC <<'IRIS' >"$WORK/tests.log"
do ##class(AdventDesk.Test.Runner).Run()
IRIS
grep -E "^    AdventDesk\.Test\.[A-Za-z]+ (passed|failed)|ADVENT_DESK_TESTS" "$WORK/tests.log" || true
grep -q "ADVENT_DESK_TESTS=OK" "$WORK/tests.log" || { grep -n -i "failed" "$WORK/tests.log" | head -20; echo "IPM_CHECK=FAILED"; exit 1; }

[ "$KEEP" -eq 1 ] && echo "The container $NAME is left running: docker exec -it $NAME iris session IRIS -U SC"
echo "IPM_CHECK=OK"
