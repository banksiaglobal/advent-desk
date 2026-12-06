#!/usr/bin/env bash
# Looks at the online demo the way a visitor does, from the outside:
#   deploy/aws/demo-check.sh https://dxxxxxxxxxxxxx.cloudfront.net
# The web interface opens, the API answers for the application account, the daily
# feed has written today, and what the demo must not show is closed.
# It only reads. Credentials come from ADVENT_DESK_USER / ADVENT_DESK_PASSWORD,
# or from the local demo defaults in .env.example.
set -uo pipefail

URL="${1:-}"
URL="${URL%/}"
case "$URL" in
  https://*) ;;
  *) echo "usage: demo-check.sh https://address-of-the-demo"; exit 2 ;;
esac

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
default_of() { sed -n "s/^$1=//p" "$ROOT/.env.example" | head -n 1; }
[ -n "${ADVENT_DESK_USER:-}" ] || ADVENT_DESK_USER="$(default_of ADVENT_DESK_USER)"
[ -n "${ADVENT_DESK_PASSWORD:-}" ] || ADVENT_DESK_PASSWORD="$(default_of ADVENT_DESK_PASSWORD)"
AUTH="$ADVENT_DESK_USER:$ADVENT_DESK_PASSWORD"
API="$URL/api/advent-desk/v1"
SNAPSHOT="2026-12-11"
FAILED=0

# status <expected> <curl arguments, the address last>
status() {
  local expected="$1"; shift
  local got
  got="$(curl -s -o /dev/null --max-time 60 -w '%{http_code}' "$@")"
  if [ "$got" = "$expected" ]; then
    echo "ok   ${*: -1} ($got)"
  else
    echo "FAIL ${*: -1}: status $got, expected $expected"; FAILED=1
  fi
}

# The server may be restarting its proxy at the end of a deploy
for _ in $(seq 1 12); do
  [ "$(curl -s -o /dev/null --max-time 30 -w '%{http_code}' "$URL/advent-desk/index.html")" = "200" ] && break
  sleep 5
done

# Open to everyone: the web interface. Open to the application account: its API
# and the SCO Business KPIs behind the Today screen.
status 302 "$URL/"
status 200 -L "$URL/"
status 200 "$URL/advent-desk/index.html"
status 401 "$API/meta"
status 200 -u "$AUTH" "$API/meta"
status 200 -u "$AUTH" "$API/today"
status 200 -u "$AUTH" "$URL/api/SC/scbi/v1/kpi/values/InventoryExpired"

# Closed: the Management Portal, the SCO APIs that write, everything else of IRIS
status 404 "$URL/csp/sys/UtilHome.csp"
status 404 -u "$AUTH" "$URL/api/SC/scdata/v1/products"
status 404 -u "$AUTH" -X POST "$URL/api/SC/scbi/v1/kpi/definitions"
status 404 -u "$AUTH" "$URL/api/atelier/"

# The calendar is live: the application date is today (UTC) and the feed has written it
META="$(curl -s --max-time 60 -u "$AUTH" "$API/meta")"
field() { printf '%s' "$META" | sed -n "s/.*\"$1\":\"\([0-9-]*\)\".*/\1/p"; }
TODAY="$(field today)"
LAST_DAY="$(field lastDay)"
NOW="$(date -u +%Y-%m-%d)"
EXPECTED="$NOW"
[ "$NOW" \< "$SNAPSHOT" ] && EXPECTED="$SNAPSHOT"
echo "application date ${TODAY:-unknown}, data up to ${LAST_DAY:-unknown}, clock $NOW UTC"
if ! printf '%s' "$META" | grep -qF '"dataLoaded":true'; then
  echo "FAIL /meta: the contest dataset is not loaded"; FAILED=1
fi
if [ "$TODAY" != "$EXPECTED" ]; then
  echo "FAIL /meta: application date is ${TODAY:-unknown}, expected $EXPECTED"; FAILED=1
elif [ "$LAST_DAY" != "$TODAY" ]; then
  # The feed runs at 00:05 UTC: until then the new day is not written yet
  if [ "$((10#$(date -u +%H%M)))" -lt 30 ]; then
    echo "note: the daily feed has not written $TODAY yet"
  else
    echo "FAIL /meta: the daily feed stopped at ${LAST_DAY:-unknown}"; FAILED=1
  fi
fi

if [ "$FAILED" = "0" ]; then echo "DEMO_CHECK=OK"; else echo "DEMO_CHECK=FAILED"; exit 1; fi
