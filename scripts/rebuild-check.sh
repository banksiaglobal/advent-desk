#!/usr/bin/env bash
# Rebuilds the web interface of the running stack, as `docker compose up` does on
# every deploy, and asks for its pages the whole time. None of them may be missing
# for a moment, a file left by a build of long ago has to be gone afterwards, and a
# browser that asks for a page it already has must get a 304, not the page again.
# Run it on the host next to a running stack (GitHub Actions does):
#   scripts/rebuild-check.sh
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
URL="${ADVENT_DESK_URL:-http://localhost:${WEB_PORT:-52773}}/advent-desk"
LEFTOVER="frontend/dist/assets/left-by-an-older-build.js"
FAILED=0

code() { curl -s -o /dev/null -w '%{http_code}' "$1"; }

# The two pages and everything the first one loads
PATHS="index.html swagger.html $(curl -s "$URL/index.html" | grep -o 'assets/[^"]*' | sort -u | tr '\n' ' ')"
for path in $PATHS; do
  [ "$(code "$URL/$path")" = "200" ] || { echo "FAIL $path is not served before the rebuild"; exit 1; }
done
echo "console.log('left by an older build')" >"$LEFTOVER"

docker compose up --detach frontend || exit 1
BUILD="$(docker compose ps --all -q frontend)"
ASKED=0
MISSED=0
while [ "$(docker inspect --format '{{.State.Running}}' "$BUILD")" = "true" ]; do
  for path in $PATHS; do
    status="$(code "$URL/$path")"
    ASKED=$((ASKED + 1))
    if [ "$status" != "200" ]; then
      MISSED=$((MISSED + 1))
      echo "FAIL $path answered $status during the rebuild"
    fi
  done
  sleep 0.2
done
docker compose logs --no-color --tail 5 frontend

EXIT="$(docker inspect --format '{{.State.ExitCode}}' "$BUILD")"
[ "$EXIT" = "0" ] || { echo "FAIL the web interface did not build (exit code $EXIT)"; FAILED=1; }
[ "$MISSED" = "0" ] || FAILED=1
echo "asked $ASKED times during the rebuild, $MISSED not answered with 200"
[ "$ASKED" -ge 20 ] || { echo "FAIL the rebuild was over before the pages were asked for"; FAILED=1; }
if [ -e "$LEFTOVER" ]; then
  echo "FAIL $LEFTOVER is still there"; FAILED=1
else
  echo "ok   the file of an older build is gone"
fi
for path in index.html swagger.html $(curl -s "$URL/index.html" | grep -o 'assets/[^"]*' | sort -u); do
  [ "$(code "$URL/$path")" = "200" ] || { echo "FAIL $path is not served after the rebuild"; FAILED=1; }
done

# What a browser does on the next visit: it asks whether the page has changed
SINCE="$(curl -s -o /dev/null -D - "$URL/index.html" | tr -d '\r' | grep -i '^last-modified:' | sed 's/^[^:]*: *//')"
STATUS="$(curl -s -o /dev/null -w '%{http_code}' -H "If-Modified-Since: $SINCE" "$URL/index.html")"
if [ -n "$SINCE" ] && [ "$STATUS" = "304" ]; then
  echo "ok   index.html asked again with If-Modified-Since: $SINCE (304)"
else
  echo "FAIL index.html asked again with If-Modified-Since: ${SINCE:-no Last-Modified} answered $STATUS, expected 304"; FAILED=1
fi

if [ "$FAILED" = "0" ]; then echo "REBUILD_CHECK=OK"; else echo "REBUILD_CHECK=FAILED"; exit 1; fi
