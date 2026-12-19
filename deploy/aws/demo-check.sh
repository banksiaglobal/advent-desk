#!/usr/bin/env bash
# Looks at the online demo the way a visitor does, from the outside:
#   deploy/aws/demo-check.sh https://dxxxxxxxxxxxxx.cloudfront.net
# The web interface opens, the API answers for the application account, the events
# come over a WebSocket, the mailbox of the alerts opens for that account and is
# read only, the daily feed has written today, and what the demo must not show is
# closed.
# It only reads, and needs nothing but curl. Credentials come from ADVENT_DESK_USER / ADVENT_DESK_PASSWORD,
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
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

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

# The mailbox of the alerts by e-mail: for the application account, and to read.
# No message is deleted through the proxy, and none is sent.
status 401 "$URL/mailbox/"
status 200 -u "$AUTH" "$URL/mailbox/"
status 200 -u "$AUTH" "$URL/mailbox/api/v1/messages?limit=1"
status 404 -u "$AUTH" -X DELETE "$URL/mailbox/api/v1/messages"
status 404 -u "$AUTH" -X POST "$URL/mailbox/api/v1/send"

# The events of the desk. Without a sign-in the proxy answers 401: IRIS would show
# its login page, and start a session for it. And no class of IRIS is reached with
# a slash after its name.
status 401 "$URL/advent-desk/AdventDesk.Events.Session.cls"
status 401 "$URL/advent-desk/AdventDesk.Events.Socket.cls"
status 404 "$URL/advent-desk/AdventDesk.Events.Session.cls/"
status 404 "$URL/advent-desk/%25CSP.Broker.cls/"

# With a sign-in, what a browser does (frontend/src/api/events.ts): the page
# AdventDesk.Events.Session with the Authorization of the API, then the WebSocket
# with the cookie it got. curl speaks no WebSocket: it asks for one and reads what
# comes. 101 alone proves nothing, a socket nobody signed in for gets it too and is
# closed at once. So the socket must still be open after five seconds (curl gives
# up, exit code 28), or have sent an event.
websocket() {
  local page="$URL/advent-desk/AdventDesk.Events.Session.cls" signin code last rc first event=""
  signin="$(curl -s --max-time 60 -u "$AUTH" -c "$TMP/cookies" -w $'\n%{http_code}' "$page")"
  code="${signin##*$'\n'}"
  if [ "$code" = "503" ] && printf '%s' "$signin" | grep -qF '"code":"busy"'; then
    # Not a fault: the server has a few places, and visitors hold them all
    echo "note: every place for a live connection is taken, the WebSocket was not checked"; return
  fi
  if [ "$code" != "200" ] || ! printf '%s' "$signin" | grep -qF '"socket":"AdventDesk.Events.Socket.cls"'; then
    echo "FAIL $page: status $code, no sign-in for the WebSocket"; FAILED=1; return
  fi
  # From the event before the newest, so that there is one to send
  last="$(printf '%s' "$signin" | sed -n 's/.*"lastId":\([0-9]*\).*/\1/p')"
  [ "${last:-0}" -gt 0 ] && last="$((last - 1))"
  curl -s -i --http1.1 --max-time 5 -b "$TMP/cookies" -o "$TMP/socket" \
    -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' \
    -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' \
    "$URL/advent-desk/AdventDesk.Events.Socket.cls?after=${last:-0}"
  rc=$?
  first="$(head -n 1 "$TMP/socket" 2>/dev/null | tr -d '\r')"
  # What follows the headers are the frames; an event is JSON with an id
  if LC_ALL=C sed '1,/^[[:space:]]*$/d' "$TMP/socket" 2>/dev/null | LC_ALL=C grep -aqF '{"id":'; then event=", an event came"; fi
  case "$first" in
    "HTTP/1.1 101"*) ;;
    *)
      echo "FAIL WebSocket of the events with sign-in: ${first:-no answer}, expected 101"
      LC_ALL=C grep -ai -e '^server:' -e '^via:' -e '^x-cache:' "$TMP/socket" 2>/dev/null | tr -d '\r'
      FAILED=1; return ;;
  esac
  if [ "$rc" = "28" ]; then
    echo "ok   WebSocket of the events with sign-in (101, open after 5 s$event)"
  elif [ -n "$event" ]; then
    echo "ok   WebSocket of the events with sign-in (101$event)"
  else
    echo "FAIL WebSocket of the events with sign-in: 101, then closed at once with nothing sent (curl exit code $rc)"; FAILED=1
  fi
}
websocket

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
