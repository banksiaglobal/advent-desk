#!/usr/bin/env bash
# Calls every implemented endpoint of the running stack and checks the answers.
# On the snapshot date (2026-12-11) the numbers are compared with the contest
# dataset. On a later date the daily feed has added data, so only the shape of
# the answers is checked. Run it on the host after `docker compose up -d`:
#   scripts/smoke-test.sh
# EXPECT_TODAY=YYYY-MM-DD also checks that the application date is the given one.
# SMOKE_WRITE=1 also logs and closes two issues, has SCO analyse what a late truck
# costs and answers the Workflow task that comes of it, writes a promise of a supplier down,
# asks three suppliers about their trucks (one answers through the door of the
# suppliers, one stays silent about a truck no basket waits for and nobody has to
# call, one stays silent until the desk gives the call to the warehouse manager),
# moves the humidity threshold and back, writes one expired lot off for real, lowers
# the threshold of the late-chance alerts and back and marks every alert as read,
# looks for the events of all that, logs and closes one more issue the way an AI
# assistant does it (the tools of POST /mcp), and at the end presses "order now" for a
# basket at risk: a purchase order in SCO, which it then takes back, so the baskets
# are as they were. It changes the data for good,
# so it is meant for a stack that is thrown away afterwards (GitHub Actions).
# MAILPIT_URL=http://localhost:8025 also sends a test e-mail and looks for it, and for
# the e-mail of the alerts, in the Mailpit mailbox of `docker compose --profile mail`
# (the stack needs ADVENT_DESK_SMTP_HOST=mailpit, ADVENT_DESK_SMTP_PORT=1025 and a
# recipient in ADVENT_DESK_ALERT_TO).
# Credentials come from ADVENT_DESK_USER / ADVENT_DESK_PASSWORD, or from .env,
# or, for what .env does not set, from the local demo defaults in .env.example.
# ADVENT_DESK_SHOW_ACCOUNT is taken the same way: give it as the stack has it.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ -z "${ADVENT_DESK_PASSWORD:-}" ]; then
  for file in "$ROOT/.env" "$ROOT/.env.example"; do
    [ -f "$file" ] || continue
    # A setting given on the command line wins over the files, and .env wins over
    # .env.example. Otherwise WEB_PORT=... for a second stack would be replaced by
    # the port of the main one. Both files are read: a .env that holds only an API
    # key leaves the account to the demo defaults.
    while IFS='=' read -r key value; do
      case "$key" in ''|\#*|*[!A-Za-z0-9_]*) continue ;; esac
      [ -n "${!key+x}" ] || export "$key=$value"
    done < "$file"
  done
fi
BASE="${ADVENT_DESK_URL:-http://localhost:${WEB_PORT:-52773}}/api/advent-desk/v1"
AUTH="${ADVENT_DESK_USER:-sam}:${ADVENT_DESK_PASSWORD:-}"
FAILED=0

# check <path> <expected status> [text the body must contain]...
# A path that starts with /api/ or /advent-desk/ is taken from the root of the server,
# for the SCO APIs and the pages of the web interface.
check() {
  local path="$1" expected="$2"; shift 2
  local body status url="$BASE$path"
  case "$path" in /api/* | /advent-desk/*) url="${BASE%/api/advent-desk/v1}$path" ;; esac
  body="$(curl -s -u "$AUTH" -w $'\n%{http_code}' "$url")"
  status="${body##*$'\n'}"
  body="${body%$'\n'*}"
  if [ "$status" != "$expected" ]; then
    echo "FAIL $path: status $status, expected $expected"; FAILED=1; return
  fi
  # No pipe into grep -q: it leaves at the first match, and a printf that is still
  # writing a long body then dies of SIGPIPE, which pipefail turns into a failure
  for text in "$@"; do
    if ! grep -qF -- "$text" <<<"$body"; then
      echo "FAIL $path: body does not contain $text"; FAILED=1; return
    fi
  done
  echo "ok   $path ($status)"
}

# send <path> <json body> <expected status> [text the body must contain]...
# POST, or the method named in METHOD: METHOD=PUT send ...
send() {
  local path="$1" json="$2" expected="$3"; shift 3
  local body status method="${METHOD:-POST}"
  body="$(curl -s -u "$AUTH" -X "$method" -H 'Content-Type: application/json' --data-raw "$json" -w $'\n%{http_code}' "$BASE$path")"
  status="${body##*$'\n'}"
  body="${body%$'\n'*}"
  if [ "$status" != "$expected" ]; then
    echo "FAIL $method $path $json: status $status, expected $expected"; FAILED=1; return
  fi
  for text in "$@"; do
    if ! grep -qF -- "$text" <<<"$body"; then
      echo "FAIL $method $path $json: body does not contain $text"; FAILED=1; return
    fi
  done
  echo "ok   $method $path $json ($status)"
}

# door <path> <expected status> <json to POST, "" for a GET> [text the body must contain]...
# The door of the suppliers (/api/advent-desk/supplier/v1), asked without an account
door() {
  local path="$1" expected="$2" json="$3"; shift 3
  local body status url="${BASE%/v1}/supplier/v1$path" shown="${json:0:120}"
  if [ -n "$json" ]; then
    body="$(curl -s -X POST -H 'Content-Type: application/json' --data-raw "$json" -w $'\n%{http_code}' "$url")"
  else
    body="$(curl -s -w $'\n%{http_code}' "$url")"
  fi
  status="${body##*$'\n'}"
  body="${body%$'\n'*}"
  if [ "$status" != "$expected" ]; then
    echo "FAIL supplier$path $shown: status $status, expected $expected"; FAILED=1; return
  fi
  for text in "$@"; do
    if ! grep -qF -- "$text" <<<"$body"; then
      echo "FAIL supplier$path $shown: body does not contain $text"; FAILED=1; return
    fi
  done
  echo "ok   supplier$path $shown ($status, no account)"
}

# mcp <revision of the protocol, "" for none> <json message> <expected status> [text the body must contain]...
# One message of the Model Context Protocol for POST /mcp. A client of the revision
# without a handshake (2026-07-28 and later) repeats the method and the name of the
# tool in headers, so these are taken from the message. ORIGIN=... sends the Origin
# header a browser would, MCP_HOST=... the Host header of a request that came to
# another name of the server.
mcp() {
  local revision="$1" json="$2" expected="$3"; shift 3
  local body status shown="${json:0:120}" method="" tool="" origin="${ORIGIN:-}" host="${MCP_HOST:-}"
  shown="$shown${origin:+ with Origin $origin}${host:+ to Host $host}"
  case "$revision" in "" | 2025-*) ;; *)
    method="$(sed -n 's/.*"method":"\([^"]*\)".*/\1/p' <<<"$json")"
    tool="$(sed -n 's/.*"method":"tools\/call","params":{"name":"\([^"]*\)".*/\1/p' <<<"$json")" ;;
  esac
  body="$(curl -s -u "$AUTH" -X POST -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
    ${revision:+-H "MCP-Protocol-Version: $revision"} ${method:+-H "Mcp-Method: $method"} ${tool:+-H "Mcp-Name: $tool"} ${origin:+-H "Origin: $origin"} ${host:+-H "Host: $host"} \
    --data-raw "$json" -w $'\n%{http_code}' "$BASE/mcp")"
  status="${body##*$'\n'}"
  body="${body%$'\n'*}"
  if [ "$status" != "$expected" ]; then
    echo "FAIL POST /mcp $shown: status $status, expected $expected"; FAILED=1; return
  fi
  for text in "$@"; do
    if ! grep -qF -- "$text" <<<"$body"; then
      echo "FAIL POST /mcp $shown: body does not contain $text"; FAILED=1; return
    fi
  done
  echo "ok   POST /mcp $shown ($status)"
}

# foreign <what is asked> <curl arguments>...
# The call as a page of another site makes it: with the Origin header of that page.
# The web interface is served from the address of the API, so the desk answers no
# other origin: no answer carries a CORS header (Access-Control-...), and a browser
# hands a page of another site nothing of what the desk said.
foreign() {
  local shown="$1"; shift
  local headers cors
  headers="$(curl -s -D - -o /dev/null -H 'Origin: http://elsewhere.example' "$@" | tr -d '\r')"
  if [ -z "$headers" ]; then
    echo "FAIL $shown from another origin: no answer"; FAILED=1; return
  fi
  cors="$(grep -i '^access-control-' <<<"$headers" | tr '\n' ' ')"
  if [ -n "$cors" ]; then
    echo "FAIL $shown from another origin: answered with $cors"; FAILED=1; return
  fi
  echo "ok   $shown from another origin: no Access-Control header (${headers%%$'\n'*})"
}

# welcome <method> <path> <expected status> [text the body must contain]...
# What the sign-in screen asks before a sign-in (/api/advent-desk/public/v1), asked
# without an account
welcome() {
  local method="$1" path="$2" expected="$3"; shift 3
  local body status url="${BASE%/v1}/public/v1$path"
  body="$(curl -s -X "$method" -w $'\n%{http_code}' "$url")"
  status="${body##*$'\n'}"
  body="${body%$'\n'*}"
  if [ "$status" != "$expected" ]; then
    echo "FAIL $method public$path: status $status, expected $expected"; FAILED=1; return
  fi
  for text in "$@"; do
    if ! grep -qF -- "$text" <<<"$body"; then
      echo "FAIL $method public$path: body does not contain $text"; FAILED=1; return
    fi
  done
  echo "ok   $method public$path ($status, no account)"
}

# count_of <path> <text>: how many times the body has the text
count_of() {
  local url="$BASE$1"
  case "$1" in /api/* | /advent-desk/*) url="${BASE%/api/advent-desk/v1}$1" ;; esac
  curl -s -u "$AUTH" "$url" | grep -oF -- "$2" | wc -l | tr -d ' '
}

# settle <path> <text> <count> [seconds]: waits until the body has the text that many
# times, "some" for at least once. For what the SCO production does a moment later.
settle() {
  local path="$1" text="$2" expected="$3" seconds="${4:-90}" found=""
  for attempt in $(seq 1 $((seconds / 3))); do
    found="$(count_of "$path" "$text")"
    if [ "$found" = "$expected" ] || { [ "$expected" = "some" ] && [ "$found" != "0" ]; }; then
      echo "ok   $path: $text, $found time(s)"; return
    fi
    sleep 3
  done
  echo "FAIL $path: $text $found time(s) after ${seconds}s, expected $expected"; FAILED=1
}

# fresh <path from the root of the server> <expected status>
# An answer of the web interface that a browser may not use again without asking the
# server: a new build is seen at once, and a 404 is not remembered. Without it IRIS
# lets browsers keep both for an hour (see CreateWebApps in the installer).
fresh() {
  local path="$1" expected="$2" headers status cache
  headers="$(curl -s -o /dev/null -D - "${BASE%/api/advent-desk/v1}$path" | tr -d '\r')"
  status="$(printf '%s\n' "$headers" | sed -n '1s/^HTTP[^ ]* \([0-9]*\).*/\1/p')"
  cache="$(printf '%s\n' "$headers" | grep -i -E '^(cache-control|expires):' | paste -sd ';' - | sed 's/;/; /g')"
  if [ "$status" != "$expected" ]; then
    echo "FAIL $path: status $status, expected $expected"; FAILED=1; return
  fi
  if ! printf '%s\n' "$headers" | grep -i -E -q '^cache-control:.*(no-cache|no-store)'; then
    echo "FAIL $path: a browser may keep this answer (${cache:-no Cache-Control and no Expires})"; FAILED=1; return
  fi
  echo "ok   $path ($status, $cache)"
}

# socket <id of an event> [text a message must contain]...
# Does what a browser does for the events of the desk: signs in to a session with
# the page AdventDesk.Events.Session, opens the WebSocket with the cookie it got and
# listens for a few seconds. The socket sends the events after the given id.
socket() {
  local after="$1"; shift
  local root="${BASE%/api/advent-desk/v1}" jar signin frames text
  jar="$(mktemp)"
  signin="$(curl -s -u "$AUTH" -c "$jar" -w $'\n%{http_code}' "$root/advent-desk/AdventDesk.Events.Session.cls")"
  if [ "${signin##*$'\n'}" != "200" ] || ! grep -qF '"socket":"AdventDesk.Events.Socket.cls"' <<<"$signin"; then
    echo "FAIL /advent-desk/AdventDesk.Events.Session.cls: status ${signin##*$'\n'}, no sign-in for the socket"; FAILED=1; rm -f "$jar"; return
  fi
  # curl speaks no WebSocket: it asks for one, and what the server sends is read as it comes
  frames="$(curl -s -i --http1.1 --max-time 6 -b "$jar" -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' "$root/advent-desk/AdventDesk.Events.Socket.cls?after=$after" | tr -c '[:print:]\n' '.')"
  rm -f "$jar"
  if ! head -1 <<<"$frames" | grep -q '^HTTP/1.1 101'; then
    echo "FAIL WebSocket of the events: $(printf '%s' "$frames" | head -1), expected 101"; FAILED=1; return
  fi
  for text in "$@"; do
    if ! grep -qF -- "$text" <<<"$frames"; then
      echo "FAIL WebSocket of the events after $after: no message with $text"; FAILED=1; return
    fi
  done
  echo "ok   WebSocket of the events after $after (101${1:+, $# text(s) found})"
}

# The web gateway may need a few seconds after the SCO container is healthy
for attempt in $(seq 1 30); do
  [ "$(curl -s -o /dev/null -u "$AUTH" -w '%{http_code}' "$BASE/meta")" = "200" ] && break
  sleep 2
done

SNAPSHOT="2026-12-11"
TODAY="$(curl -s -u "$AUTH" "$BASE/meta" | sed -n 's/.*"today":"\([0-9-]*\)".*/\1/p')"
echo "application date: ${TODAY:-unknown}"
if [ -n "${EXPECT_TODAY:-}" ] && [ "$TODAY" != "$EXPECT_TODAY" ]; then
  echo "FAIL /meta: application date is ${TODAY:-unknown}, expected $EXPECT_TODAY"; FAILED=1
fi

check "/meta" 200 '"dataLoaded":true' '"clock":"' '"snapshotDate":"2026-12-11"' '"daysGenerated":'
check "/items" 200 '"id":"PART003"'
check "/lots/next" 400 '"code":"bad_request"'
check "/lots/next?item=PART999" 404 '"code":"not_found"'
check "/lots?item=PART003" 200 '"status":"pack-next"' '"usedInBaskets"'
check "/suppliers/SUP-9999" 404 '"code":"not_found"'
check "/shipments/inbound" 200 '"name":"LateDelivery"' '"integratedML":true' '"sqlModel":"LateDelivery"' '"scoredAt":"20'
check "/shipments/inbound?supplier=SUP-9999" 200 '"shipments":[]'
# Soonest promised first, and no estimate that has passed
INBOUND="$(curl -s -u "$AUTH" "$BASE/shipments/inbound")"
PROMISED="$(grep -o '"committedDeliveryDate":"[0-9-]*"' <<<"$INBOUND" | sed 's/.*:"\(.*\)"/\1/')"
PASSED="$(grep -o '"eta":"[0-9-]*"' <<<"$INBOUND" | sed 's/.*:"\(.*\)"/\1/' | awk -v today="$TODAY" '$1 < today' | wc -l | tr -d ' ')"
if [ -n "$PROMISED" ] && [ "$PROMISED" = "$(sort <<<"$PROMISED")" ] && [ "$PASSED" = "0" ]; then
  echo "ok   /shipments/inbound: $(wc -l <<<"$PROMISED" | tr -d ' ') trucks by the committed date, soonest first, no estimate before $TODAY"
else
  echo "FAIL /shipments/inbound: not by the committed date, or $PASSED estimates before $TODAY"; FAILED=1
fi
check "/today" 200 '"code":"SUP"' '"code":"EXP"' '"todos"' '"revenueByBasket"'
# The price of a decision: every to-do line says what depends on it, and the list is
# ordered by that, safety lines first
check "/today" 200 '"impact":{"kind":"' '"display":"' '"explain":{"steps":[' '"todoOrder":"Safety lines first ' 'carry the value of that stock at purchase price, not revenue'
# And how many calls the warehouse manager is asked to make: the open tasks of GET /tasks
check "/today" 200 '"calls":{"open":'
# A line of the list is known by its kind and what it is about, and says whether it
# is done today. A key that is no line of today marks nothing.
check "/today" 200 '"kind":"' '"key":"' '"done":'
METHOD=PUT send "/today/todos/no-such-line/done" '' 404 "The to-do list of $TODAY has no line 'no-such-line'."
# What if a truck is late: the same count for one shipment on the road. It only reads.
SHIPMENT="$(curl -s -u "$AUTH" "$BASE/shipments/inbound" | sed -n 's/.*"shipments":\[{"id":"\([^"]*\)".*/\1/p')"
if [ -n "$SHIPMENT" ]; then
  check "/shipments/$SHIPMENT/delay" 200 "\"today\":\"$TODAY\",\"horizon\":\"" "\"shipment\":{\"id\":\"$SHIPMENT\"" '"slackDays":' '"slack":"' '"options":[{"days":' '"label":"Not here by ' '"arrivesInTime":false' '"impact":{"kind":"'
  check "/shipments/$SHIPMENT/delay?days=45" 200 '"options":[{"days":' '"label":"Not here by '
  # Every figure says where it is from: the scenario analysis of SCO when it has counted the same today, the desk otherwise
  check "/shipments/$SHIPMENT/delay" 200 '"source":"' '"scenario":'
  check "/shipments/$SHIPMENT/delay?days=45" 200 '"source":"desk","scenario":null},{"days":null' '],"source":"desk","scenario":'
  check "/shipments/$SHIPMENT/delay?days=0" 400 "'days' is a delay in whole days"
  check "/shipments/$SHIPMENT/delay?days=soon" 400 '"code":"bad_request"'
else
  echo "skip /shipments/{id}/delay: no shipment is on the road"
fi
check "/shipments/no-such-shipment/delay" 404 'is not on the road'
# The trucks on a map: the places of SC_Data.Location, a way, a position by the clock.
# The way is the arc on a server without a key for the Routes API of Google, which
# is every server this test is run on by itself; with a key it is the road, and
# the test reads what the server kept and asks Google for nothing itself.
MAP_ROUTES="$(curl -s -u "$AUTH" "$BASE/shipments/map?at=15:30" | sed -n 's/.*"map":{"provider":"google-maps","browserKey":[^,]*,"state":"[a-z-]*","routes":"\([a-z-]*\)".*/\1/p')"
if [ "$MAP_ROUTES" = "google-routes" ]; then
  echo "note /shipments/map: this server has a key for the Routes API, the ways are roads"
  check "/shipments/map?at=15:30" 200 '"route":"' 'It is content of Google: draw it on a Google map only.' '"routes":"google-routes"' '"attribution":"Google Maps"' '"encodedPolyline":"' '"fetchedAt":"20'
  MAP_WAY='"route":{"kind":"road","distanceKm":'
else
  check "/shipments/map?at=15:30" 200 '"route":"Illustrative: the great-circle arc' '"routes":"arc","routesReason":"' '"attribution":null,"terms":"The arcs are the desk'"'"'s own arithmetic' '"source":"arc","durationHours":null,"encodedPolyline":null,"fetchedAt":null}'
  MAP_WAY='"route":{"kind":"great-circle","distanceKm":'
fi
check "/shipments/map?at=15:30" 200 "{\"today\":\"$TODAY\",\"at\":\"${TODAY}T15:30:00Z\",\"horizon\":\"" '"notes":{"coordinates":"The places and their coordinates are those of SC_Data.Location' '"map":{"provider":"google-maps","browserKey":' '"warehouse":{"locationId":"LOC-WARE-001","name":"CrunchCo Distribution Center","city":"Harrisburg","region":"PA","country":"USA","lat":40.26407,"lon":-76.79541}' '"counts":{"onTheRoad":' '"suppliers":[{"locationId":"' '"trucks":['
if [ -n "$SHIPMENT" ]; then
  check "/shipments/map?at=15:30" 200 '"departedAt":"20' '"plannedArrival":"20' '"expectedArrival":"20' "$MAP_WAY" '"points":[[' '"source":"' '"progress":{"planned":' '"position":{"planned":[' '"notHere":{' '"atRisk":' '"target":"suppliers","params":{"supplier":"SUP-'
  # The same moment, the same map
  if [ "$(curl -s -u "$AUTH" "$BASE/shipments/map?at=15:30" | cksum)" = "$(curl -s -u "$AUTH" "$BASE/shipments/map?at=15:30" | cksum)" ]; then
    echo "ok   /shipments/map?at=15:30: asked twice, the same answer"
  else
    echo "FAIL /shipments/map?at=15:30: two answers for one moment"; FAILED=1
  fi
  # As many trucks as the inbound list has
  if [ "$(count_of "/shipments/map?at=15:30" '"departedAt":')" = "$(count_of "/shipments/inbound" '"shipDate":')" ]; then
    echo "ok   /shipments/map: every shipment of /shipments/inbound is on the map"
  else
    echo "FAIL /shipments/map: $(count_of "/shipments/map?at=15:30" '"departedAt":') trucks, /shipments/inbound has $(count_of "/shipments/inbound" '"shipDate":')"; FAILED=1
  fi
fi
check "/shipments/map" 200 "{\"today\":\"$TODAY\",\"at\":\"${TODAY}T"
check "/shipments/map?format=geojson&at=15:30" 200 '{"type":"FeatureCollection","today":"' '"map":{"provider":"google-maps"' '"features":[{"type":"Feature","geometry":{"type":"Point","coordinates":[-76.79541,40.26407]},"properties":{"locationId":"LOC-WARE-001"' '"kind":"warehouse"'
check "/shipments/map?at=25:99" 400 "'at' is a time of the day"
# A moment ahead is a forecast and says so; the facts stay those of now
MAP_TOMORROW="$(date -u -j -v+1d -f %Y-%m-%d "$TODAY" +%Y-%m-%d 2>/dev/null || date -u -d "$TODAY + 1 day" +%Y-%m-%d)"
MAP_HORIZON="$(curl -s -u "$AUTH" "$BASE/shipments/map?at=15:30" | sed -n 's/.*"horizon":"\([0-9-]*\)".*/\1/p')"
check "/shipments/map?at=15:30" 200 "\"asOf\":\"${TODAY}T15:30:00Z\",\"forecast\":false,\"moment\":{\"at\":\"${TODAY}T15:30:00Z\",\"asOf\":\"${TODAY}T15:30:00Z\",\"forecast\":false,\"trucks\":" '"departed":true,"arrived":{"planned":' '"moment":"The map of '"'"'at'"'"', with the facts of that moment.'
check "/shipments/map?at=${MAP_TOMORROW}T12:00:00Z" 200 "{\"today\":\"$TODAY\",\"at\":\"${MAP_TOMORROW}T12:00:00Z\",\"horizon\":\"" "\"asOf\":\"${TODAY}T" "\"forecast\":true,\"moment\":{\"at\":\"${MAP_TOMORROW}T12:00:00Z\",\"asOf\":\"${TODAY}T" '"notLeft":0,"arrived":{"planned":' '"onTheRoad":{"planned":' '"lateByThen":' '"summary":"By ' '"moment":"A forecast, not a fact:' '"arrived":{"planned":'
check "/shipments/map?at=${MAP_TOMORROW}" 200 "\"at\":\"${MAP_TOMORROW}T12:00:00Z\"" '"forecast":true'
check "/shipments/map?at=${MAP_HORIZON}T23:59:59Z&format=geojson" 200 '{"type":"FeatureCollection","today":"' "\"at\":\"${MAP_HORIZON}T23:59:59Z\"" '"forecast":true,"moment":{' '"arrivedPlanned":true,"arrivedExpected":true'
if [ "$(count_of "/shipments/map?at=${MAP_TOMORROW}T12:00:00Z" '"departedAt":')" = "$(count_of "/shipments/map?at=15:30" '"departedAt":')" ]; then
  echo "ok   /shipments/map: the map of tomorrow noon has the trucks of today"
else
  echo "FAIL /shipments/map: the map of tomorrow noon has other trucks than the map of today"; FAILED=1
fi
check "/shipments/map?at=${MAP_HORIZON}T24:00:00Z" 400 "'at' with a date is a moment, UTC"
check "/shipments/map?at=2020-01-01T12:00:00Z" 400 "'at' is a moment from ${TODAY}T00:00:00Z to ${MAP_HORIZON}T23:59:59Z, the day of the desk to the end of its horizon. 2020-01-01T12:00:00Z is outside."
check "/shipments/map?at=${MAP_TOMORROW}T12:00:00%2B04:00" 400 "'at' with a date is a moment, UTC"
check "/shipments/map?at=noon" 400 "'at' is a time of the day"
check "/shipments/map?format=kml" 400 'format is json or geojson.'
# The humidity over the same map, for the same moments. Whether there are points
# depends on the network of the server: without Open-Meteo the layer is empty and says why.
check "/humidity/grid?at=15:30" 200 "{\"type\":\"FeatureCollection\",\"today\":\"$TODAY\",\"at\":\"${TODAY}T15:30:00Z\",\"asOf\":\"${TODAY}T15:30:00Z\",\"forecast\":false,\"state\":\"" '"source":"open-meteo","attribution":"Weather data by Open-Meteo.com, CC BY 4.0"' '"threshold":' '"grid":{"points":' '"features":[' '"summary":{"points":' '"notes":{"source":"The forecast of Open-Meteo for every point of the grid'
check "/humidity/grid?at=${MAP_TOMORROW}T12:00:00Z" 200 "\"at\":\"${MAP_TOMORROW}T12:00:00Z\",\"asOf\":\"${TODAY}T" '"forecast":true,"state":"'
GRID_STATE="$(curl -s -u "$AUTH" "$BASE/humidity/grid?at=15:30" | sed -n 's/.*"forecast":false,"state":"\([a-z-]*\)".*/\1/p')"
if [ "$GRID_STATE" = "ready" ]; then
  check "/humidity/grid?at=15:30" 200 '"state":"ready","reason":null' '"fetchedAt":"20' '"bbox":[' '"coverage":{"from":"20' '"features":[{"type":"Feature","geometry":{"type":"Point","coordinates":[' '"properties":{"humidityPct":' '"kind":"humidity"},"id":"cell:' '"state":"A forecast for '
  if [ "$(count_of "/humidity/grid?at=15:30" '"kind":"humidity"')" = "$(count_of "/humidity/grid?at=${MAP_TOMORROW}T12:00:00Z" '"kind":"humidity"')" ]; then
    echo "ok   /humidity/grid: the layer of tomorrow noon has the points of today"
  else
    echo "FAIL /humidity/grid: the layer of tomorrow noon has other points than the layer of today"; FAILED=1
  fi
  if [ "$(curl -s -u "$AUTH" "$BASE/humidity/grid?at=15:30" | cksum)" = "$(curl -s -u "$AUTH" "$BASE/humidity/grid?at=15:30" | cksum)" ]; then
    echo "ok   /humidity/grid?at=15:30: asked twice, the same answer"
  else
    echo "FAIL /humidity/grid?at=15:30: two answers for one moment"; FAILED=1
  fi
else
  echo "note /humidity/grid: this server has no forecast for the grid (state ${GRID_STATE:-?}), the layer is empty"
  check "/humidity/grid?at=15:30" 200 '"features":[]' '"summary":{"points":0,"above":0,"minPct":null' 'The map is drawn without this layer.'
fi
# 'at' is the one of the map: what the map refuses, the layer refuses in the same words
check "/humidity/grid?at=2020-01-01T12:00:00Z" 400 "'at' is a moment from ${TODAY}T00:00:00Z to ${MAP_HORIZON}T23:59:59Z, the day of the desk to the end of its horizon. 2020-01-01T12:00:00Z is outside."
check "/humidity/grid?at=${MAP_HORIZON}T24:00:00Z" 400 "'at' with a date is a moment, UTC"
check "/humidity/grid?at=noon" 400 "'at' is a time of the day"
# The questions the desk sends suppliers about their trucks, and who keeps their word
check "/supplier-requests" 200 "{\"today\":\"$TODAY\",\"settings\":{\"autoAsk\":" '"linkHours":48' '"alertsOnly":' '"counts":{"waiting":' '"needCall":' '"requests":['
check "/supplier-requests?status=waiting&supplier=SUP-0001" 200 '"requests":['
check "/supplier-requests?status=sometime" 400 'status is one of: all, waiting, answered, escalated, closed, failed.'
check "/suppliers/word" 200 "{\"today\":\"$TODAY\",\"note\":\"A promise is kept when " '"suppliers":[{"supplierId":"' '"promises":{"made":' '"requests":{"asked":' '"grade":"' '"verdict":"'
check "/suppliers" 200 '"word":{"supplierId":"'
check "/suppliers/SUP-0001" 200 '"word":{"supplierId":"SUP-0001","supplierName":"North Pole Confections","promises":{"made":'
check "/suppliers/SUP-0001/call-sheet" 200 '"needsCall":' '"request":'
# The door of the suppliers asks for no account and opens to the token of a question
# only. (A few calls: twenty tokens that open nothing in a minute close it to everybody.)
door "/reply/0000000000000000000000000000000000000000" 404 "" '{"error":{"code":"not_found","message":"This link is not valid, or it has expired."}}'
door "/reply/not-a-token" 404 "" '"code":"not_found"'
# Nothing else is served there: no documentation, no list, no other address
door "/" 404 ""
door "/docs" 404 ""
door "/supplier-requests" 404 ""
door "/reply/0000000000000000000000000000000000000000" 404 '{"answer":"on-time"}' '"code":"not_found"'
# What the sign-in screen asks before anybody has signed in: is the account of this
# server a public one? With no setting only the published account is
# (.env.example); with ADVENT_DESK_SHOW_ACCOUNT=1 any is, with 0 none.
PUBLISHED="$(sed -n 's/^ADVENT_DESK_USER=//p' "$ROOT/.env.example"):$(sed -n 's/^ADVENT_DESK_PASSWORD=//p' "$ROOT/.env.example")"
SHOWN="{\"app\":\"advent-desk\",\"demo\":{\"user\":\"${AUTH%%:*}\",\"password\":\"${AUTH#*:}\"}}"
HIDDEN='{"app":"advent-desk","demo":null}'
case "${ADVENT_DESK_SHOW_ACCOUNT:-}" in
  0) WELCOME="$HIDDEN" ;;
  1) WELCOME="$SHOWN" ;;
  *) if [ "$AUTH" = "$PUBLISHED" ]; then WELCOME="$SHOWN"; else WELCOME="$HIDDEN"; fi ;;
esac
welcome GET "/welcome" 200 "$WELCOME"
# No parameter changes the answer, and no proxy or browser keeps it
welcome GET "/welcome?today=2026-12-24&scenario=storm&demo=1" 200 "$WELCOME"
kept="$(curl -s -D - -o /dev/null "${BASE%/v1}/public/v1/welcome" | tr -d '\r' | sed -n 's/^[Cc][Aa][Cc][Hh][Ee]-[Cc][Oo][Nn][Tt][Rr][Oo][Ll]: *//p')"
[ "$kept" = "no-store" ] && echo "ok   GET public/welcome: Cache-Control: no-store" || { echo "FAIL GET public/welcome: Cache-Control is '$kept', expected no-store"; FAILED=1; }
# Nothing else is served there, and nothing but a GET
welcome GET "/" 404
welcome GET "/meta" 404
welcome GET "/docs" 404
welcome GET "/welcome/${AUTH%%:*}" 404
welcome POST "/welcome" 405
welcome PUT "/welcome" 405
welcome DELETE "/welcome" 405
# The API itself still wants the account
status="$(curl -s -o /dev/null -w '%{http_code}' "$BASE/meta")"
[ "$status" = "401" ] && echo "ok   /meta without an account (401)" || { echo "FAIL /meta without an account: status $status, expected 401"; FAILED=1; }
# The Workflow tasks of the warehouse manager, from the scenario analyses of SCO
check "/tasks" 200 "{\"today\":\"$TODAY\",\"role\":\"Warehouse manager\",\"counts\":{\"open\":" '"tasks":['
check "/tasks?status=all" 200 '"counts":{"open":'
check "/tasks?status=later" 400 'status is open, done or all.'
check "/api/SC/scsam/v1/templates/ShipmentDelay" 200 '"name":"ShipmentDelay"' 'ShipmentArrivesLate' 'ShipmentDoesNotArrive' 'Advent Desk truck call' 'Advent Desk baskets lost' 'AdventDesk.Scenario.Comparator'
# Following a call through: the call sheet of a supplier and what it promised on the phone
check "/suppliers/SUP-0001/call-sheet" 200 "{\"today\":\"$TODAY\",\"horizon\":\"" '"supplier":{"id":"SUP-0001","name":"North Pole Confections"' '"headline":"' '"impact":{"kind":"' '"trucks":[' '"openPromises":[' '"history":{"kept":'
TRUCK="$(curl -s -u "$AUTH" "$BASE/suppliers/SUP-0001/call-sheet" | sed -n 's/.*"trucks":\[{"id":"\([^"]*\)".*/\1/p')"
if [ -n "$TRUCK" ]; then
  check "/suppliers/SUP-0001/call-sheet" 200 "\"trucks\":[{\"id\":\"$TRUCK\",\"supplierId\":\"SUP-0001\"" '"daysOverdue":' '"purchaseOrders":[' '"slackDays":' '"notHere":{"days":null,"arrival":null,"arrivesInTime":false,"label":"Not here by ' '"promise":'
  # What the first truck costs on the sheet is what its own answer says
  COST="$(curl -s -u "$AUTH" "$BASE/shipments/$TRUCK/delay" | sed -n 's/.*"label":"Not here by [^"]*","impact":{"kind":"[a-z]*","baskets":\([0-9]*\),.*/\1/p')"
  ON_SHEET="$(curl -s -u "$AUTH" "$BASE/suppliers/SUP-0001/call-sheet" | grep -o '"notHere":{"days":null,"arrival":null,"arrivesInTime":false,"label":"Not here by [^"]*","impact":{"kind":"[a-z]*","baskets":[0-9]*' | head -1 | sed 's/.*://')"
  if [ -n "$COST" ] && [ "$COST" = "$ON_SHEET" ]; then
    echo "ok   /suppliers/SUP-0001/call-sheet: the first truck costs $COST baskets, as /shipments/$TRUCK/delay says"
  else
    echo "FAIL /suppliers/SUP-0001/call-sheet: the first truck costs '$ON_SHEET' baskets, /shipments/$TRUCK/delay says '$COST'"; FAILED=1
  fi
else
  echo "skip the trucks of the call sheet: North Pole Confections has none on the road"
fi
check "/suppliers/SUP-9999/call-sheet" 404 "Supplier 'SUP-9999' does not exist."
check "/suppliers/SUP-0001/promises" 200 "{\"today\":\"$TODAY\",\"supplier\":{\"id\":\"SUP-0001\",\"name\":\"North Pole Confections\"},\"counts\":{\"open\":" '"record":"' '"promises":['
check "/suppliers/SUP-0001/promises?status=broken" 200 '"counts":{"open":' '"promises":['
check "/suppliers/SUP-0001/promises?status=lost" 400 'status is open, kept, broken or all.'
check "/suppliers/SUP-9999/promises" 404 '"code":"not_found"'
# A promise that cannot be written down is refused with the reason, and nothing is stored
PROMISES="$(count_of "/suppliers/SUP-0001/promises" '"promisedDate":"')"
send "/suppliers/SUP-0001/promises" '[1]' 400 'The body must be a JSON object'
send "/suppliers/SUP-0001/promises" "{\"promisedDate\":\"$TODAY\"}" 400 "'shipmentId' names the truck"
send "/suppliers/SUP-0001/promises" "{\"shipmentId\":\"no-such-shipment\",\"promisedDate\":\"$TODAY\"}" 404 "Shipment 'no-such-shipment' does not exist."
send "/suppliers/SUP-9999/promises" "{\"shipmentId\":\"no-such-shipment\",\"promisedDate\":\"$TODAY\"}" 404 "Supplier 'SUP-9999' does not exist."
if [ -n "$TRUCK" ]; then
  send "/suppliers/SUP-0001/promises" "{\"shipmentId\":\"$TRUCK\"}" 400 "'promisedDate' is the day the supplier named, as YYYY-MM-DD."
  send "/suppliers/SUP-0001/promises" "{\"shipmentId\":\"$TRUCK\",\"promisedDate\":\"tomorrow\"}" 400 "'promisedDate' is the day the supplier named"
  send "/suppliers/SUP-0001/promises" "{\"shipmentId\":\"$TRUCK\",\"promisedDate\":\"2026-11-30\"}" 400 "'promisedDate' is Nov 30, before today"
  send "/suppliers/SUP-0001/promises" "{\"shipmentId\":\"$TRUCK\",\"promisedDate\":\"2027-06-01\"}" 400 'more than 60 days ahead'
  send "/suppliers/SUP-0001/promises" "{\"shipmentId\":\"$TRUCK\",\"promisedDate\":\"$TODAY\",\"note\":5}" 400 "'note' is a string or null."
  send "/suppliers/SUP-0002/promises" "{\"shipmentId\":\"$TRUCK\",\"promisedDate\":\"$TODAY\"}" 400 'is a truck of North Pole Confections, not of '
fi
[ "$(count_of "/suppliers/SUP-0001/promises" '"promisedDate":"')" = "$PROMISES" ] || { echo "FAIL /suppliers/SUP-0001/promises: a refused promise was stored"; FAILED=1; }
# Alerts: what the rules raised, the unread first. How many there are depends on the
# day and on the weather, so the shape is checked; on the day of the contest dataset
# the model calls trucks likely late, and each of them is an alert.
check "/alerts" 200 "\"today\":\"$TODAY\"" '"unread":' '"total":' '"alerts":['
ALERTS="$(curl -s -u "$AUTH" "$BASE/alerts?limit=1" | sed -n 's/.*"total":\([0-9]*\).*/\1/p')"
if [ "${ALERTS:-0}" != "0" ]; then
  check "/alerts?limit=1" 200 '"alerts":[{"id":' '"at":"20' '"raisedOn":"20' '"kind":"' '"severity":"' '"title":"' '"text":"' '"target":"' '"params":{' '"read":' '"noLongerTrue":' '"delivery":{"email":"'
  [ "$(count_of "/alerts?limit=1" '"raisedOn":"')" = "1" ] || { echo "FAIL /alerts?limit=1: more than one alert"; FAILED=1; }
fi
if [ "$TODAY" = "$SNAPSHOT" ]; then
  check "/alerts" 200 '"kind":"shipment.likelyLate","severity":"' '"target":"suppliers","params":{"supplier":"SUP-' ' is likely late, ' '% chance' 'the desk warns from '
  # Every truck the list calls likely late has its alert. The list and the alerts read one
  # line; a line that was moved up takes no alert back, so this is counted at the line of the model
  if [ "$(count_of "/alerts/settings" '"lateChancePct":50,')" = "1" ]; then
    LIKELY="$(count_of "/shipments/inbound" '"pastDue":false,"lateChancePct":')"
    LATE="$(curl -s -u "$AUTH" "$BASE/shipments/inbound" | grep -oE '"pastDue":false,"lateChancePct":[0-9]+,"likelyLate":true' | wc -l | tr -d ' ')"
    RAISED="$(count_of "/alerts?limit=500" '"kind":"shipment.likelyLate"')"
    if [ "$LIKELY" != "0" ] && [ "$RAISED" -ge "$LATE" ] && [ "$LATE" != "0" ]; then
      echo "ok   /alerts: $RAISED alerts about likely late trucks, $LATE trucks are likely late now"
    else
      echo "FAIL /alerts: $RAISED alerts about likely late trucks, $LATE of $LIKELY scored trucks are likely late"; FAILED=1
    fi
  fi
fi
check "/alerts?unread=true&limit=5" 200 '"unread":' '"alerts":['
[ "$(count_of "/alerts?unread=true&limit=500" '"read":true')" = "0" ] || { echo "FAIL /alerts?unread=true: a read alert in the list"; FAILED=1; }
check "/alerts?since=2099-01-01" 200 '"alerts":[]'
check "/alerts?since=2026-12-01T00:00:00Z&limit=3" 200 '"alerts":['
check "/alerts?unread=maybe" 400 "'unread' is true or false."
check "/alerts?since=yesterday" 400 "'since' is a moment in UTC"
check "/alerts?limit=0" 400 "'limit' is a whole number from 1 to 500."
# The settings: the thresholds of the rules, and for each channel whether it is
# configured and on. No address, no token: a mask at most.
check "/alerts/settings" 200 '"thresholds":{"lateChancePct":' '"humidityPct":' '"shipWindowDays":' '"channels":{"email":{"configured":' '"telegram":{"configured":' '"state":"' '"lastError":' '"locked":'
# What cannot be taken is refused with the reason, and nothing changes
SETTINGS="$(curl -s -u "$AUTH" "$BASE/alerts/settings")"
METHOD=PUT send "/alerts/settings" '{}' 400 'Nothing to change'
METHOD=PUT send "/alerts/settings" '[50]' 400 'The body is a JSON object'
METHOD=PUT send "/alerts/settings" '{"thresholds":{"lateChancePct":0}}' 400 'lateChancePct is a whole number from 1 to 100.'
METHOD=PUT send "/alerts/settings" '{"thresholds":{"humidityPct":20}}' 400 'humidityPct is a whole number from 40 to 100.'
METHOD=PUT send "/alerts/settings" '{"thresholds":{"shipWindowDays":14}}' 400 'shipWindowDays is the rule of the lots'
METHOD=PUT send "/alerts/settings" '{"channels":{"sms":{"enabled":true}}}' 400 "No channel 'sms'"
METHOD=PUT send "/alerts/settings" '{"thresholds":{"lateChancePct":60},"channels":{"email":{"enabled":"yes"}}}' 400 'A channel is switched with'
METHOD=PUT send "/alerts/settings?today=$TODAY" '{"thresholds":{"lateChancePct":60}}' 400 "'today' looks at a later day and changes nothing"
[ "$(curl -s -u "$AUTH" "$BASE/alerts/settings")" = "$SETTINGS" ] || { echo "FAIL /alerts/settings: a refused change was stored"; FAILED=1; }
send "/alerts/read" '{}' 400 'The body is a JSON object'
send "/alerts/read" '{"ids":[]}' 400 'The body is a JSON object'
send "/alerts/read" '{"ids":["1"]}' 400 "'ids' holds the ids of alerts"
send "/alerts/read" '{"ids":[999999999]}' 404 'Alert 999999999 does not exist.'
send "/alerts/test" '{"channel":"sms"}' 400 'The body is {'
# A channel without its variables says so, cannot be switched on and sends no test
for CHANNEL in email telegram; do
  if grep -qF "\"$CHANNEL\":{\"configured\":false,\"enabled\":false,\"state\":\"not configured\",\"to\":null" <<<"$SETTINGS"; then
    send "/alerts/test" "{\"channel\":\"$CHANNEL\"}" 400 ' is not configured: the operator of the server gives it '
    METHOD=PUT send "/alerts/settings" "{\"channels\":{\"$CHANNEL\":{\"enabled\":true}}}" 400 ' is not configured: the operator of the server gives it '
  else
    echo "ok   /alerts/settings: $CHANNEL is configured"
  fi
done
# With a Mailpit mailbox next to the stack: a test e-mail goes out over SMTP and is
# there, and so is the e-mail of the alerts when the rules raised any
if [ -n "${MAILPIT_URL:-}" ]; then
  check "/alerts/settings" 200 '"channels":{"email":{"configured":true,"enabled":true,"state":"on","to":"' '***@'
  send "/alerts/test" '{"channel":"email"}' 200 '"channel":"email","sent":true,"error":null' '"lastSentAt":"20'
  mailbox() { curl -s -G "$MAILPIT_URL/api/v1/search" --data-urlencode "query=subject:\"$1\"" | sed -n 's/.*"messages_count":\([0-9]*\).*/\1/p'; }
  for attempt in $(seq 1 10); do
    [ "$(mailbox 'Advent Desk: test message')" != "0" ] && [ -n "$(mailbox 'Advent Desk: test message')" ] && break
    sleep 1
  done
  if [ "$(mailbox 'Advent Desk: test message')" != "0" ] && [ -n "$(mailbox 'Advent Desk: test message')" ]; then
    echo "ok   $MAILPIT_URL: the test e-mail is in the mailbox"
  else
    echo "FAIL $MAILPIT_URL: no test e-mail in the mailbox"; FAILED=1
  fi
  if [ "$(count_of "/alerts?limit=500" '"delivery":{"email":"sent"')" != "0" ]; then
    FOUND="$(mailbox 'Advent Desk')"
    if [ "${FOUND:-0}" -ge 2 ]; then
      echo "ok   $MAILPIT_URL: the e-mail of the alerts is in the mailbox ($FOUND messages of the desk)"
    else
      echo "FAIL $MAILPIT_URL: alerts say they were sent by e-mail, the mailbox has ${FOUND:-no} messages of the desk"; FAILED=1
    fi
  fi
fi
# A question in plain words. Without an API key the rules answer, and their answers
# are checked. With a key the language model would: a question to it costs money and
# its words differ from run to run, so only what never reaches it is checked then.
check "/ask/examples" 200 '"mode":"' '"maxLength":500' '"examples":[{"question":"Who should I call first?","topic":"call"}' '"topic":"cost"}]' '"limit":{"daily":' '"remaining":' '"resetsAt":"20' '"perMinute":'
send "/ask" '{}' 400 "'question' is required and is a string."
send "/ask" '{"question":7}' 400 "'question' is required and is a string."
send "/ask" '{"question":"   "}' 400 "'question' is empty."
send "/ask" '["Who should I call first?"]' 400 'The body is a JSON object with the question'
send "/ask" "{\"question\":\"$(printf 'x%.0s' $(seq 1 501))\"}" 400 "'question' is 501 characters long. The longest question is 500."
send "/ask?today=$TODAY" '{"question":"Who should I call first?"}' 400 "'today' looks at a later day and changes nothing"
ASK_BY="$(curl -s -u "$AUTH" "$BASE/ask/examples" | sed -n 's/^{"mode":"\([a-z]*\)".*/\1/p')"
if [ "$ASK_BY" = "template" ]; then
  send "/ask" '{"question":"Who should I call first?"}' 200 '"question":"Who should I call first?","answer":"' '"mode":"template","reason":"no_key","topic":"call","model":null,"links":[' '"sources":[{"operation":"GET /today","params":{}}' '"figures":null,"limit":{"daily":'
  send "/ask" '{"question":"What if North Pole is two more days late?"}' 200 '"answer":"North Pole Confections has ' '"topic":"supplier"' '"links":[{"label":"North Pole Confections","target":"suppliers","params":{"supplier":"SUP-0001"}}' '"sources":[{"operation":"GET /suppliers/{id}/call-sheet","params":{"id":"SUP-0001"}}'
  send "/ask" '{"question":"Why is PROD003 at risk?"}' 200 '"answer":"Chocolate Deluxe Basket: the stores ordered ' '"topic":"basket"' '"links":[{"label":"Chocolate Deluxe Basket","target":"baskets","params":{"basket":"PROD003"}}' '"sources":[{"operation":"GET /baskets/{id}","params":{"id":"PROD003"}}]'
  send "/ask" '{"question":"Do we have enough truffles?"}' 200 '"answer":"Milk Chocolate Truffles (12 ct): ' '"topic":"part"' '"target":"lots","params":{"item":"PART007"}}' '{"operation":"GET /lots","params":{"item":"PART007"}}'
  send "/ask" '{"question":"What is the most expensive problem today?"}' 200 '"topic":"cost"' '"sources":[{"operation":"GET /today","params":{}}]'
  send "/ask" '{"question":"Any new alerts?"}' 200 '"topic":"alerts"' '"sources":[{"operation":"GET /alerts","params":{}}]'
  send "/ask" '{"question":"What is the capital of France?"}' 200 '"answer":"Without the language model the desk answers a few kinds of questions' 'Try: \"Who should I call first?\"' '"mode":"template","reason":"no_key","topic":"other","model":null,"links":[],"sources":[],"figures":null,"limit":{"daily":'
  # Every example the desk offers is a question the rules know
  while IFS= read -r EXAMPLE; do
    [ -n "$EXAMPLE" ] || continue
    TOPIC="$(sed -n 's/.*"topic":"\([a-z]*\)".*/\1/p' <<<"$EXAMPLE")"
    send "/ask" "${EXAMPLE%%,\"topic\"*}}" 200 "\"mode\":\"template\",\"reason\":\"no_key\",\"topic\":\"$TOPIC\"" '"sources":[{"operation":"GET /'
  done <<<"$(curl -s -u "$AUTH" "$BASE/ask/examples" | grep -o '{"question":"[^"]*","topic":"[a-z]*"}')"
else
  echo "skip the answers of /ask: the model would answer them (mode ${ASK_BY:-unknown})"
fi
# The same desk for an AI assistant: the Model Context Protocol at POST /mcp. First the
# way of the clients with a handshake (2025-03-26 to 2025-11-25): the tools read what
# the screens read, a tool that finds nothing says so in its result, and only a
# message the protocol does not know is an error.
mcp "" '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"smoke-test","version":"1"}}}' 200 '"id":1,"result":{"protocolVersion":"2025-06-18","capabilities":{"tools":{' '"serverInfo":{"name":"advent-desk","title":"Advent Desk","version":"' '"instructions":"Advent Desk is the morning desk of Sam'
mcp "" '{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"2030-01-01","capabilities":{},"clientInfo":{"name":"smoke-test","version":"1"}}}' 200 '"result":{"protocolVersion":"2025-11-25"'
mcp 2025-06-18 '{"jsonrpc":"2.0","method":"notifications/initialized"}' 202
mcp 2025-06-18 '{"jsonrpc":"2.0","id":3,"method":"ping"}' 200 '{"jsonrpc":"2.0","id":3,"result":{}}'
mcp 2025-06-18 '{"jsonrpc":"2.0","id":4,"method":"tools/list"}' 200 '{"name":"today","title":"' '"inputSchema":{"type":"object","properties":{' '"annotations":{"title":"' '"readOnlyHint":true' '{"name":"supplier_call_sheet",' '{"name":"issues",' '{"name":"night_shift",'
mcp 2025-06-18 '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"today","arguments":{}}}' 200 '"id":5,"result":{"content":[{"type":"text","text":"{' "\"structuredContent\":{\"today\":\"$TODAY\"" '"isError":false' '"global.banksia.advent-desk/sources":[{"operation":"GET /today","params":{}}]'
mcp 2025-06-18 '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"supplier_call_sheet","arguments":{"supplier":"North Pole"}}}' 200 '"structuredContent":{' '"name":"North Pole Confections"' '"isError":false' '{"operation":"GET /suppliers/{id}/call-sheet","params":{"id":"SUP-0001"}}'
mcp 2025-06-18 '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"stores"}}' 200 '"structuredContent":{' '"isError":false' '{"operation":"GET /stores","params":{}}'
mcp 2025-06-18 '{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"basket","arguments":{"basket":"PROD999"}}}' 200 '"id":8,"result":{"content":[{"type":"text","text":"' '"isError":true'
mcp 2025-06-18 '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"order_reindeer","arguments":{}}}' 200 '"id":9,"error":{"code":-32602,"message":"Unknown tool: order_reindeer"}'
mcp 2025-06-18 '{"jsonrpc":"2.0","id":10,"method":"resources/list"}' 200 '"id":10,"error":{"code":-32601,"message":"Method not found: resources/list"}'
# The way of the newest revision (2026-07-28): no handshake, every message says who
# asks, and the headers repeat what the message says
MCP_META='"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{},"io.modelcontextprotocol/clientInfo":{"name":"smoke-test","version":"1"}}'
mcp 2026-07-28 "{\"jsonrpc\":\"2.0\",\"id\":11,\"method\":\"server/discover\",\"params\":{$MCP_META}}" 200 '"id":11,"result":{"supportedVersions":["2026-07-28","2025-11-25","2025-06-18","2025-03-26"]' '"capabilities":{"tools":{' '"ttlMs":' '"cacheScope":"public"' '"resultType":"complete"' '"_meta":{"io.modelcontextprotocol/serverInfo":{"name":"advent-desk"'
mcp 2026-07-28 "{\"jsonrpc\":\"2.0\",\"id\":12,\"method\":\"tools/list\",\"params\":{$MCP_META}}" 200 '"result":{"tools":[{"name":"today",' '{"name":"portfolio",' '"ttlMs":' '"resultType":"complete"'
mcp 2026-07-28 "{\"jsonrpc\":\"2.0\",\"id\":13,\"method\":\"tools/call\",\"params\":{\"name\":\"issues\",\"arguments\":{\"status\":\"open\"},$MCP_META}}" 200 '"structuredContent":{' '"openCount":' '"isError":false' '"resultType":"complete"' '{"operation":"GET /issues","params":{"status":"open"}}'
mcp 2026-07-28 "{\"jsonrpc\":\"2.0\",\"id\":14,\"method\":\"prompts/list\",\"params\":{$MCP_META}}" 404 '"id":14,"error":{"code":-32601,"message":"Method not found: prompts/list"}'
mcp 2026-07-28 '{"jsonrpc":"2.0","id":15,"method":"tools/list"}' 400 '"id":15,"error":{"code":-32602,"message":"Invalid params: params._meta has no io.modelcontextprotocol/protocolVersion"}'
mcp 2025-06-18 "{\"jsonrpc\":\"2.0\",\"id\":16,\"method\":\"tools/list\",\"params\":{$MCP_META}}" 400 '"id":16,"error":{"code":-32020,"message":"Header mismatch: MCP-Protocol-Version header value '"'2025-06-18'"' does not match body value '"'2026-07-28'"'"}'
mcp 1900-01-01 '{"jsonrpc":"2.0","id":17,"method":"tools/list"}' 400 '"id":17,"error":{"code":-32022,"message":"Unsupported protocol version","data":{"supported":["2026-07-28",' '"requested":"1900-01-01"}'
mcp "" '{oops' 400 '{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Parse error'
mcp "" '[{"jsonrpc":"2.0","id":18,"method":"ping"}]' 400 '"error":{"code":-32600,"message":"Invalid request'
# Every message is a POST, and a page of another site may not send one
check "/mcp" 405
ORIGIN="https://elsewhere.example" mcp 2025-06-18 '{"jsonrpc":"2.0","id":19,"method":"ping"}' 403 '"error":{"code":-32600,"message":"'
ORIGIN="http://localhost:6274" mcp 2025-06-18 '{"jsonrpc":"2.0","id":20,"method":"ping"}' 200 '"id":20,"result":{}'
# Nor a page whose name was made to lead to this server (DNS rebinding): its Origin
# is the Host of its own request, and that makes it no page of the desk
MCP_HOST="rebound.example:52773" ORIGIN="http://rebound.example:52773" mcp 2025-06-18 '{"jsonrpc":"2.0","id":22,"method":"ping"}' 403 '"error":{"code":-32600,"message":"This origin may not call the MCP endpoint of the desk."'
MCP_HOST="rebound.example:52773" mcp 2025-06-18 '{"jsonrpc":"2.0","id":23,"method":"ping"}' 200 '"id":23,"result":{}'
status="$(curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' --data-raw '{"jsonrpc":"2.0","id":21,"method":"ping"}' "$BASE/mcp")"
[ "$status" = "401" ] && echo "ok   POST /mcp wants the account (401 without)" || { echo "FAIL POST /mcp without an account: status $status, expected 401"; FAILED=1; }
# The late-delivery model against what happened. Whatever the sample, the answer
# says which one it is, and a bad number of weeks is refused.
check "/model/late-delivery/accuracy" 200 "\"today\":\"$TODAY\",\"weeks\":1,\"period\":{\"from\":\"" "\"to\":\"$TODAY\"}" '"likelyLatePct":50,"deskLikelyLatePct":' '"enough":true,"reason":null,"basis":{"kind":"' '"minRows":30' '"overall":{"shipments":' '"bands":[{"fromPct":0,"toPct":24,' '{"fromPct":75,"toPct":100,' '"summary":"' ' likely late, and ' '"model":{"name":"LateDelivery","trainedAt":"20'
check "/model/late-delivery/accuracy?weeks=3" 200 '"weeks":3' '"basis":{"kind":"'
check "/model/late-delivery/accuracy?weeks=0" 400 'weeks is a whole number from 1 to 12.'
check "/model/late-delivery/accuracy?weeks=13" 400 'weeks is a whole number from 1 to 12.'
check "/model/late-delivery/accuracy?weeks=two" 400 'weeks is a whole number from 1 to 12.'
# The contest checklist: the four tasks of the statement, the first two and the
# dashboard answered now (the humidity one waits for the forecast and its issues),
# and every README anchor it names is a heading of the README.
check "/contest" 200 "\"today\":\"$TODAY\",\"contest\":{\"name\":\"InterSystems Programming Contest: Holiday Rush Supply Chain\"" '"total":4' \
  '"id":"supplier-kpi","number":1,"title":"Supplier Performance KPI","asks":"A KPI for on-time delivery by supplier, using purchase orders and supply shipments, so Sam knows who delivers late and how often.","ok":true,"value":"' \
  '"evidence":"SCO Business KPI SupplierOnTimeDelivery on the cube AdventDeskDeliveries: ' ' purchase orders; late most often: ' \
  ' SCO Business KPI PurchaseOrdersOnTime on the cube AdventDeskPurchaseOrders: ' ' closed purchase orders had every supply shipment arrive by its committed day.' ' SCO expands both by supplier (' \
  '"target":"suppliers","params":{},"readme":"#cubes-and-business-kpis"' \
  '"id":"next-lot","number":2,"title":"Next-Expiring Lot API"' 'skipping expired lots and lots that expire within 21 days' '"target":"lots","params":{"item":"' \
  '"id":"humidity-alerts","number":3,"title":"Humidity Alerts"' '"target":"humidity","params":{},"readme":"#the-humidity-forecast"' \
  '"id":"dashboard","number":4,"title":"Warehouse Dashboard"' ' late store deliveries, $' '"target":"today","params":{},"readme":"#today"' \
  'Revenue by basket, below them, is one more: the SCO Business KPI RevenueByBasket on the SCO cube SalesOrderLineCube, expanded by basket.'
check "/contest?today=$TODAY" 200 "\"today\":\"$TODAY\""
while IFS= read -r ANCHOR; do
  [ -n "$ANCHOR" ] || continue
  if grep '^##* ' "$ROOT/README.md" | sed 's/^#* *//' | tr 'A-Z' 'a-z' | sed 's/[^a-z0-9 -]//g; s/ /-/g' | grep -qx "${ANCHOR#\#}"; then
    echo "ok   /contest readme $ANCHOR is a heading of the README"
  else
    echo "FAIL /contest readme $ANCHOR is not a heading of the README"; FAILED=1
  fi
done <<<"$(curl -s -u "$AUTH" "$BASE/contest" | grep -o '"readme":"#[^"]*"' | sed 's/"readme":"\(.*\)"/\1/' | sort -u)"
# The portfolio of decisions: what to pay for tonight under a budget. It is counted
# once and kept; a question about a budget reads what is kept. That the figures
# are right is checked on a problem done by hand in AdventDesk.Test.Portfolio.
check "/portfolio/curve" 200 "{\"today\":\"$TODAY\",\"horizon\":\"" '"computedAt":"20' '"method":{"name":"' '"scenarios":{"count":300,"seed":"advent-desk"' \
  '"points":[{"cost":0,"saved":{"expected":0,"p10":0,"p90":0,"baskets":0},"net":0,"actions":[],"adds":[],"drops":[],"best":' \
  '"degenerate":' '"interactionsNote":"' '"trucksNote":"' '"assumptions":[{"name":"expediteSharePct","value":15,' '"fromData":["The demand, the recipes'
check "/portfolio" 200 '"budget":null,"recommended":{"cost":' '"left":null,' '"rule":"No budget was given: this is the set that leaves the most after its own cost.'
check "/portfolio?budget=0" 200 '"budget":0,"recommended":{"cost":0,"left":0,"saved":{"expected":0,"p10":0,"p90":0,"baskets":0},"net":0,"actions":[],"summary":"'
check "/portfolio?budget=100000000" 200 '"budget":100000000,"recommended":{"cost":' '"next":null'
check "/portfolio?budget=1500.50" 200 '"budget":1500.5,"recommended":{"cost":'
check "/portfolio?budget=abc" 400 "'budget' is an amount of money from 0 to 100,000,000"
check "/portfolio?budget=-1" 400 "'budget' is an amount of money"
check "/portfolio?budget=100000001" 400 "'budget' is an amount of money"
if [ "$(curl -s -u "$AUTH" "$BASE/portfolio?budget=1500" | cksum)" = "$(curl -s -u "$AUTH" "$BASE/portfolio?budget=1500" | cksum)" ]; then
  echo "ok   /portfolio?budget=1500: asked twice, the same answer"
else
  echo "FAIL /portfolio?budget=1500: two answers for one budget"; FAILED=1
fi
# The set under a budget never costs more than the budget, and the largest budget buys the last point of the curve
LAST_COST="$(curl -s -u "$AUTH" "$BASE/portfolio/curve" | grep -o '{"cost":[0-9.]*,"saved":{"expected":[0-9.]*,"p10":[0-9.]*,"p90":[0-9.]*,"baskets":[0-9.]*},"net":[0-9.-]*,"actions":\[[^]]*\],"adds"' | tail -n 1 | sed 's/{"cost":\([0-9.]*\),.*/\1/')"
if [ -n "$LAST_COST" ]; then
  check "/portfolio?budget=100000000" 200 "\"recommended\":{\"cost\":$LAST_COST,"
else
  echo "FAIL /portfolio/curve: no point to read the cost of"; FAILED=1
fi
if [ "${SMOKE_WRITE:-}" = "1" ]; then
  # Counted again from the same data with the same seed: the same sets and figures
  points_of() { curl -s -u "$AUTH" -X POST "$BASE/portfolio/run" | sed 's/"computedAt":"[^"]*"//; s/"seconds":[0-9.]*//'; }
  FIRST_RUN="$(points_of)"
  if [ -n "$FIRST_RUN" ] && [ "$FIRST_RUN" = "$(points_of)" ] && grep -qF '"stale":false' <<<"$FIRST_RUN"; then
    echo "ok   POST /portfolio/run: counted twice, the same answer to the letter"
  else
    echo "FAIL POST /portfolio/run: two counts of the same data differ"; FAILED=1
  fi
  check "/portfolio/curve" 200 '"stale":false'
fi

# Every coupon of /today says how its figure was computed: the formula in words,
# the numbers behind the figure and where they come from. That the numbers give
# the figure is checked coupon by coupon in the unit tests (AdventDesk.Test.How)
# and by the server before it sends a block; here, that the desk user gets one
# with every coupon.
how_on_every_coupon() {
  local query="$1" body coupons hows
  body="$(curl -s -u "$AUTH" "$BASE/today$query")"
  coupons="$(grep -o '"code":"[A-Z]*","label"' <<<"$body" | wc -l | tr -d ' ')"
  hows="$(grep -o '"how":{"kind":"[a-z]*","formula":"' <<<"$body" | wc -l | tr -d ' ')"
  if [ "$coupons" -ge 6 ] && [ "$coupons" = "$hows" ]; then
    echo "ok   /today$query: how on each of the $coupons coupons"
  else
    echo "FAIL /today$query: $coupons coupons, $hows with how"; FAILED=1
  fi
}
how_on_every_coupon ""
check "/today" 200 '"how":{"kind":"share","formula":"Supply shipments delivered in the last 7 days (' ') that arrived on the committed day or earlier, as a share of all supply shipments delivered in those days. Over all deliveries since ' '"numerator":{"label":"arrived on the committed day or earlier","value":' '"source":"SCO Business KPI SupplierOnTimeLast7Days (cube AdventDeskDeliveries, level Window)","asOf":"'"$TODAY"'","period":{"from":"20'
check "/today" 200 '"numerator":{"label":"baskets short even if every truck arrives","value":' '"source":"Core/Baskets (bills of materials, sales orders, lots and supply shipments of SC_Data)","asOf":"'"$TODAY"'","period":{"from":"'"$TODAY"'","to":"'
check "/today" 200 '"how":{"kind":"sum","formula":"Issues in SCO Issue Management that are not closed, by what raised them.' '","numerator":null,"denominator":null,"pct":null,"terms":[' '"source":"SQL over SC_Data.Issue (API/Issues)","asOf":"'"$TODAY"'","period":null}'
check "/today" 200 '"how":{"kind":"highest","formula":"The highest daily average humidity among the days of the forecast for the warehouse, percent."' '(cube AdventDeskHumidity); the days are the forecast of Open-Meteo, read 20'
# The numbers of the Today screen are SCO Business KPIs, and SCO answers for them itself
check "/today" 200 '"source":"sco-kpi"' '"code":"SUP","label":"Suppliers on time","value":' '"kpi":"SupplierOnTimeLast7Days"' '"kpi":"InventoryExpiringSoon"' '"kpi":"InventoryExpired"' '"kpi":"SalesOrdersLate"'
check "/api/SC/scbi/v1/kpi/definitions/SupplierOnTimeDelivery" 200 '"cube":"AdventDeskDeliveries"' '"valueType":"percentage"'
# The headline of the coupon SUP: the same share in the last 7 days, on the level Window of that cube
check "/api/SC/scbi/v1/kpi/definitions/SupplierOnTimeLast7Days" 200 '"cube":"AdventDeskDeliveries"' '"valueType":"percentage"' '[Window].[H1].[Window].&[Last 7 days]'
check "/api/SC/scbi/v1/kpi/values/SupplierOnTimeLast7Days?expandDimension=supplier" 200 '"label":"SUP-0001"' '"baseValue":'
check "/api/SC/scbi/v1/kpi/values/SupplierOnTimeDelivery?expandDimension=supplier" 200 '"label":"SUP-0001"' '"baseValue":'
check "/api/SC/scbi/v1/kpi/values/SupplierOnTimeDelivery?expandDimension=week" 200 '"label":"2026-11-23"' '"rawValue":448,"baseValue":648'
check "/api/SC/scbi/v1/kpi/values/InventoryExpired" 200 '"kpiName":"InventoryExpired"' '"value":'
# Contest task 1 speaks of purchase orders and supply shipments: the purchase orders
# have a KPI of their own, and the Suppliers screen reads its figures from it
check "/api/SC/scbi/v1/kpi/definitions/PurchaseOrdersOnTime" 200 '"cube":"AdventDeskPurchaseOrders"' '"valueType":"percentage"' '"baseObject":"PurchaseOrder"' '"kpiConditions":["[Punctuality].[H1].[Punctuality].&[On time]"]'
check "/api/SC/scbi/v1/kpi/values/PurchaseOrdersOnTime?expandDimension=supplier" 200 '"label":"SUP-0001"' '"baseValue":'
check "/api/SC/scbi/v1/kpi/values/PurchaseOrdersOnTime?expandDimension=week" 200 '"label":"2026-11-23"' '"rawValue":294,"baseValue":465'
check "/suppliers" 200 '"orderKpi":{"name":"PurchaseOrdersOnTime","watchingThreshold":75,"warningThreshold":50,"source":"sco-kpi"}' '"orders":' '"ordersOnTime":' '"ordersOnTimePct":'
check "/suppliers/SUP-0001" 200 '"orders":' '"ordersOnTime":' '"ordersOnTimePct":'
ORDERS="$(curl -s -u "$AUTH" "${BASE%/api/advent-desk/v1}/api/SC/scbi/v1/kpi/values/PurchaseOrdersOnTime" | sed -n 's/.*"rawValue":\([0-9]*\),"baseValue":\([0-9]*\).*/"orders":\2,"ordersOnTime":\1,/p')"
if [ -n "$ORDERS" ]; then
  check "/suppliers" 200 "$ORDERS"
else
  echo "FAIL PurchaseOrdersOnTime: SCO gave no counts"; FAILED=1
fi
# Revenue by basket is a KPI on a cube of SCO, and the Today screen names it
check "/api/SC/scbi/v1/kpi/definitions/RevenueByBasket" 200 '"cube":"SalesOrderLineCube"' '"kpiMeasure":"lineValue"' '"valueType":"raw"' '"cubeDimension":"[productBrand].[H1].[productName]"'
check "/api/SC/scbi/v1/kpi/values/RevenueByBasket?expandDimension=basket" 200 '"expandDimension":"basket"' '"label":"Winter Wonderland Grand Basket","value":'
check "/today" 200 '"revenueSource":{"source":"sco-kpi","kpi":"RevenueByBasket"}' '"revenueByBasket":[{"productId":"PROD007","name":"Winter Wonderland Grand Basket","revenue":'
check "/api/deepsee/v3/SC/Info/Filters/SalesOrderLineCube" 200 '[productBrand].[H1].[productName]'
# The morning brief: three sentences. A server without an API key (GitHub Actions)
# writes them by the template, and those are checked word for word further down.
check "/summary" 200 '"source":"' '"sentences":["' '"generatedAt":"20' '"cached":'
BRIEF_BY="$(curl -s -u "$AUTH" "$BASE/summary" | sed -n 's/.*"source":"\([a-z]*\)".*/\1/p')"
if [ "$BRIEF_BY" = "template" ]; then
  check "/summary" 200 '"reason":"' ' to Christmas Eve, and ' 'Start with: '
else
  echo "skip the template of /summary: written by ${BRIEF_BY:-nobody}"
fi
# Baskets at risk: the demand plan up to Christmas Eve against the shelf and the road
check "/baskets" 200 "\"today\":\"$TODAY\"" '"horizon":"' '"summary":{"total":8,"short":' '"baskets":[{"id":"PROD' '"canBuild":' '"withTrucks":' '"limitingItemShared":'
check "/baskets/prod003" 200 '"id":"PROD003","name":"Chocolate Deluxe Basket","demand":' '"verdict":"' '"parts":[{"item":"PART' '"quantityPerBasket":' '"trucks":['
check "/baskets/PROD999" 404 '"code":"not_found"'
# Order now: what the desk would order for a basket, and the journal of its orders.
# A basket carries the open orders of the desk for its parts next to its figures.
check "/baskets" 200 '"covered":' '"onOrder":' '"limitingItemOnOrder":' '"orders":['
check "/baskets/prod003" 200 '"limitingItemOnOrder":' '"orders":[' '"onOrder":'
check "/baskets/prod003/order" 200 "\"today\":\"$TODAY\"" '"basket":{"id":"PROD003","name":"Chocolate Deluxe Basket"' '"orderable":' '"reasonCode":' '"orders":[' '"onOrder":[' '"summary":"' '"limits":{"daily":' '"placedToday":' '"remaining":' '"assumptions":[{"name":"orderHandlingDays"' '"name":"noRushPremium"' '"fromData":["The units: '
check "/baskets/PROD999/order" 404 '"code":"not_found"'
check "/orders" 200 "\"today\":\"$TODAY\"" '"summary":{"total":' '"open":' '"shipped":' '"delivered":' '"cancelled":' '"limits":{"daily":' '"orders":['
# Nothing is ordered on a day that has not come, for a basket that does not exist,
# or with units of one's own; no order is taken back that the desk did not place
send "/baskets/PROD003/order?today=$TODAY" '' 400 "'today' looks at a later day"
send "/baskets/PROD999/order" '' 404 '"code":"not_found"'
send "/baskets/PROD003/order" '{"units":5,"supplierId":"SUP-0001"}' 400 "Only a 'note' can go with the order"
send "/baskets/PROD003/order" '[1]' 400 "The body must be a JSON object with a 'note', or empty."
send "/orders/ADV-PO-NOTHING/cancel" '' 404 "The desk placed no purchase order 'ADV-PO-NOTHING'."
check "/today" 200 '"code":"BSK","label":"Baskets short by ' '"target":"baskets"' '"numerator":{"label":"baskets short even if every truck arrives","value":'
check "/api/SC/scbi/v1/kpi/definitions/BasketsShort" 200 '"cube":"AdventDeskBaskets"' '"baseObject":"Product"' '"kpiConditions":["[Board].[H1].[Standing].&[Short]"]'
check "/api/SC/scbi/v1/kpi/values/BasketsShort" 200 '"kpiName":"BasketsShort"' '"value":'
# The advent calendar: 24 windows, December 1 of 2026 is a Tuesday
check "/advent" 200 '"date":"2026-12-01","day":1,"weekday":"Tue"' '"date":"2026-12-24","day":24,"weekday":"Thu"' "\"date\":\"$TODAY\"" '"storeOrders":{"shipping":'
# The humidity history of the own dataset is an object of the SCO data model, and SCO serves it
check "/api/SC/scdata/v1/humidityreadings?kind=history" 200 '"uid":"hum-history-LOC-WARE-001-20261001T0000Z"' '"kind":"history"' '"relativeHumidity":81' '"source":"open-meteo-archive"'
# The Humidity screen is drawn from those readings. They do not depend on the application date.
check "/humidity/history" 200 '"source":"open-meteo-archive"' '"from":"2026-10-01","to":"2026-12-05"' '"readings":1584' '"threshold":80' '"daysAbove":17' '"date":"2026-12-05","label":"Dec 5","humidityPct":93,"peakPct":100,"lowPct":78'
check "/humidity/history?threshold=90" 200 '"threshold":90' '"daysAbove":1' '"longestSpell":{"from":"2026-12-05","to":"2026-12-05"'
check "/humidity/history?threshold=30" 400 '"code":"bad_request"'
# The humidity forecast. Whether there are days depends on the network of the server,
# so only the shape is checked. The threshold is the warning threshold of an SCO
# Business KPI; writing the value that is there already changes nothing.
check "/humidity" 200 '"location":{"id":"LOC-WARE-001"' '"scenario":"' '"kpi":{"name":"WarehouseHumidityHigh","watchingThreshold":' '"forecast":[' '"daysAbove":' '"softGoods":['
check "/api/SC/scbi/v1/kpi/definitions/WarehouseHumidityHigh" 200 '"cube":"AdventDeskHumidity"' '"kpiMeasure":"HumidityAhead"' '"baseObject":"HumidityDay"'
THRESHOLD="$(curl -s -u "$AUTH" "$BASE/humidity" | sed -n 's/.*"threshold":\([0-9]*\).*/\1/p')"
METHOD=PUT send "/humidity/threshold" "{\"threshold\":${THRESHOLD:-80}}" 200 "{\"threshold\":${THRESHOLD:-80}}"
METHOD=PUT send "/humidity/threshold" '{"threshold":39}' 400 '"code":"bad_request"'
METHOD=PUT send "/humidity/threshold" '{"threshold":"80"}' 400 '"code":"bad_request"'
# The days of the forecast are an object of the SCO data model as well. The week of
# the storm scenario comes from a file of the own dataset, so it is always there.
check "/api/SC/scdata/v1/humiditydays?scenario=storm" 200 '"uid":"hum-day-storm-LOC-WARE-001-' '"scenario":"storm"' '"source":"scenario-file"'
# The issues are the issues of SCO Issue Management: SCO raises one for every record
# behind an issue KPI, and the analysis process of the SCO production writes the
# recommendation, one issue every half a minute.
check "/issues" 200 '"openCount":' '"issues":['
check "/issues?status=closed" 200 '"openCount":' '"issues":['
check "/issues?status=sleeping" 400 '"code":"bad_request"'
check "/issues/no-such-issue/similar" 404 '"code":"not_found"'
for kpi in InventoryExpired HumidityDampDays SuppliersOnNaughtyList BasketsShort; do
  check "/api/SC/scbi/v1/kpi/definitions/$kpi" 200 '"issueKpi":true' '"analysisService":"Advent Desk issue analysis"'
done
check "/api/SC/scbi/v1/kpi/definitions/SuppliersOnNaughtyList" 200 '"cube":"AdventDeskSuppliers"' '"baseObject":"Supplier"'
if [ "$(count_of "/issues?status=open" '"kpi":"')" = "0" ]; then
  echo "skip the recommendations: no KPI has an open issue"
else
  check "/api/SC/scdata/v1/issues?status=open" 200 '"triggerType":"KPI"' '"processName":"Advent Desk issue analysis"'
  settle "/issues?status=open" '"recommendation":"' some 180
fi
# Similar past cases come from IRIS Vector Search over the casebook of the own
# dataset: an issue about a supplier finds what was done about late suppliers before
SUPPLIER_ISSUE="$(curl -s -u "$AUTH" "$BASE/issues?status=open" | grep -o '"id":"[^"]*","title":"[^"]*","source":"supplier"' | head -n 1 | sed 's/"id":"\([^"]*\)".*/\1/')"
if [ -z "$SUPPLIER_ISSUE" ]; then
  echo "skip the similar cases: no open issue about a supplier"
else
  # On a stack that has lived for some days the issues people closed with a note are
  # past cases too, and three of them may be nearer than any case of the casebook.
  # The answer then has no case of the casebook, and only its shape is checked.
  FROM='"source":"casebook","issueId":null'
  if [ "$(count_of "/issues/$SUPPLIER_ISSUE/similar" '"source":"casebook"')" = "0" ] && [ "$(count_of "/issues/$SUPPLIER_ISSUE/similar" '"source":"issue"')" != "0" ]; then
    FROM='"source":"issue","issueId":"'
  fi
  check "/issues/$SUPPLIER_ISSUE/similar" 200 '{"cases":[{"when":"20' '"what":"' '"fix":"' '"similarityPct":' "$FROM"
fi
# Logging an issue refuses what the contract does not know and what SCO does not have
send "/issues" '{"title":" ","source":"manual","severity":"low"}' 400 '"code":"bad_request"'
send "/issues" '{"title":"Smoke test","source":"weather","severity":"low"}' 400 '"code":"bad_request"'
send "/issues" '{"title":"Smoke test","source":"manual","severity":"urgent"}' 400 '"code":"bad_request"'
send "/issues" '{"title":"Smoke test","source":"supplier","severity":"low","impactedObjectId":"SUP-0001"}' 400 '"code":"bad_request"'
send "/issues" '{"title":"Smoke test","source":"supplier","severity":"low","impactedObjectType":"Supplier","impactedObjectId":"SUP-9999"}' 400 'SCO did not take the issue'
send "/issues/no-such-issue/resolve" '{}' 404 '"code":"not_found"'
# The morning report is a PDF file from its first line to its last
check "/report.pdf" 200 '%PDF-1.4' '(Advent Desk)' '(Today'"'"'s huddle)' '%%EOF'
REPORT_TYPE="$(curl -s -o /dev/null -u "$AUTH" -w '%{content_type}' "$BASE/report.pdf")"
case "$REPORT_TYPE" in
  application/pdf*) echo "ok   /report.pdf is $REPORT_TYPE" ;;
  *) echo "FAIL /report.pdf: content type $REPORT_TYPE, expected application/pdf"; FAILED=1 ;;
esac
# The events of the desk. Asked without an id: where to start from, and no events.
LAST_EVENT="$(curl -s -u "$AUTH" "$BASE/events" | sed -n 's/^{"lastId":\([0-9]*\),"events":\[\]}$/\1/p')"
if [ -z "$LAST_EVENT" ]; then
  echo "FAIL /events: no lastId next to an empty list of events"; FAILED=1; LAST_EVENT=0
else
  echo "ok   /events (the newest event is $LAST_EVENT)"
fi
check "/events?after=$LAST_EVENT" 200 '"lastId":' '"events":['
check "/events?after=soon" 400 '"code":"bad_request"'
check "/events?limit=0" 400 '"code":"bad_request"'
# The same events over a WebSocket, for a browser that signed in to a session
socket "$LAST_EVENT"
# The web interface runs those two classes and no other
check "/advent-desk/AdventDesk.API.Dispatch.cls" 404
check "/advent-desk/AdventDesk.Events.Log.cls" 404
# A GET can look ahead: ?today= answers for a later day and stores nothing
check "/meta" 200 "\"applicationDate\":\"$TODAY\"" '"previewUntil":"20'
AHEAD="$(curl -s -u "$AUTH" "$BASE/meta" | sed -n 's/.*"previewUntil":"\([0-9-]*\)".*/\1/p')"
check "/meta?today=$AHEAD" 200 "\"today\":\"$AHEAD\",\"clock\":\"preview\"" "\"applicationDate\":\"$TODAY\""
check "/today?today=$AHEAD" 200 "{\"today\":\"$AHEAD\"" '"coupons":[' '"code":"EXP"' '"impact":{"kind":"' '"todoOrder":"'
# The coupons of a later day say how they were computed too, as of that day: the
# lots are counted by SQL there, and the block says so
how_on_every_coupon "?today=$AHEAD"
check "/today?today=$AHEAD" 200 '"source":"Core/Lots (SQL over SC_Data.ProductInventory)","asOf":"'"$AHEAD"'","period":{"from":"'"$AHEAD"'","to":"' '"source":"Core/Lots (SQL over SC_Data.ProductInventory)","asOf":"'"$AHEAD"'","period":null}'
[ -n "$SHIPMENT" ] && check "/shipments/$SHIPMENT/delay?today=$AHEAD" 200 "{\"today\":\"$AHEAD\"" '"options":['
check "/shipments/map?today=$AHEAD&at=10:00" 200 "{\"today\":\"$AHEAD\",\"at\":\"${AHEAD}T10:00:00Z\""
check "/suppliers/SUP-0001/call-sheet?today=$AHEAD" 200 "{\"today\":\"$AHEAD\"" '"trucks":[' '"history":{"kept":'
check "/suppliers/SUP-0001/promises?today=$AHEAD" 200 "{\"today\":\"$AHEAD\"" '"counts":{"open":'
check "/writeoff?today=$AHEAD" 200 "\"today\":\"$AHEAD\"" '"lotCount":'
check "/summary?today=$AHEAD" 200 "{\"today\":\"$AHEAD\",\"source\":\"template\",\"reason\":\"preview\""
check "/advent?today=$AHEAD" 200 "\"today\":\"$AHEAD\""
check "/report.pdf?today=$AHEAD" 200 '%PDF-1.4' 'looking ahead from'
check "/meta?today=$TODAY" 200 "\"today\":\"$TODAY\"" '"clock":"'
check "/meta?today=2026-12-10" 400 'The desk can look ahead from'
check "/meta?today=${AHEAD%-*}-99" 400 'is not a date'
check "/today?today=tomorrow" 400 '"code":"bad_request"'
# Not with a request that changes something
send "/writeoff?today=$AHEAD" '{"lotIds":["no-such-lot"]}' 400 'it goes with GET only'
send "/issues?today=$AHEAD" '{"title":"Smoke test: an issue of a day that has not come","source":"manual","severity":"low"}' 400 'it goes with GET only'
METHOD=PUT send "/today/todos/writeoff/done?today=$AHEAD" '' 400 'it goes with GET only'
METHOD=DELETE send "/today/todos/writeoff/done?today=$AHEAD" '' 400 'it goes with GET only'
send "/suppliers/SUP-0001/promises?today=$AHEAD" "{\"shipmentId\":\"no-such-shipment\",\"promisedDate\":\"$AHEAD\"}" 400 'it goes with GET only'
# A GET can play the storm week of the own dataset: ?scenario=storm answers as in
# the storm, switches nothing and raises no issue
SCENARIO="$(curl -s -u "$AUTH" "$BASE/humidity" | sed -n 's/.*"scenario":"\([a-z]*\)".*/\1/p')"
check "/humidity?scenario=storm" 200 '"source":"scenario-file","scenario":"storm"' '"humidityPct":93'
# The damp dock of the played week is a safety line of the to-do list
check "/today?scenario=storm" 200 '"code":"HUM"' 'storm scenario' '"target":"humidity","params":{},"impact":{"kind":"safety"'
# ... and its peak says which days it is the highest of
how_on_every_coupon "?scenario=storm"
check "/today?scenario=storm" 200 '"source":"The days of the storm scenario file of the desk, read 20' '"value":93}'
check "/summary?scenario=storm" 200 '"source":"template","reason":"preview"'
check "/humidity?scenario=blizzard" 400 'The scenario is live or storm'
send "/issues?scenario=storm" '{"title":"Smoke test: an issue of a week that is only played","source":"manual","severity":"low"}' 400 'it goes with GET only'
for attempt in 1 2 3 4 5 6; do
  check "/humidity" 200 "\"scenario\":\"$SCENARIO\"" >/dev/null || true
done
[ "$FAILED" = "0" ] && echo "ok   /humidity shows the scenario in use ($SCENARIO) after the played one"
# And the next requests are about today again, whichever process answers them
for attempt in 1 2 3 4 5 6; do
  [ "$(curl -s -u "$AUTH" "$BASE/meta" | sed -n 's/.*"today":"\([0-9-]*\)","clock":"\([a-z]*\)".*/\1 \2/p' | grep -c "^$TODAY [lf]")" = "1" ] || { echo "FAIL /meta: not about today after a look ahead"; FAILED=1; }
done
echo "ok   /meta is about $TODAY after the looks ahead"
# The Swagger page with the API contract is built with the web interface and served next to it
check "/advent-desk/swagger.html" 200 '<title>Advent Desk API</title>'
# Browsers ask for the pages every time, also for one that is not there
fresh "/advent-desk/index.html" 200
fresh "/advent-desk/swagger.html" 200
fresh "/advent-desk/no-such-page.html" 404

# The API documents itself (AdventDesk.API.Docs): the page, and the description built
# from the UrlMap of the dispatch class and enriched from the contract. Every route
# is in the contract and every operation of the contract has a route.
check "/docs" 200 '<title>Advent Desk API</title>' 'swagger-ui-bundle.js' "var base = '"
check "/openapi.json" 200 '"openapi":"3.0.3"' '"title":"Advent Desk API"' '"class":"AdventDesk.API.Dispatch"' '"contract":"openapi.yaml"' '"notInContract":[]' '"notImplemented":[]' '"operationId":"getShipmentDelay"' '"route":"AdventDesk.API.Shipments:Delay"'
ROUTES="$(grep -c '<Route ' "$ROOT/src/AdventDesk/API/Dispatch.cls")"
check "/openapi.json" 200 "\"routes\":$ROUTES,\"described\":$ROUTES,"
check "/openapi.yaml" 200 'openapi: "3.0.3"' '  /shipments/{id}/delay:' 'title: Advent Desk API'
check "/docs/nothing" 404
# Like the rest of the API it wants the account, and gives no challenge
for path in docs openapi.json openapi.yaml; do
  status="$(curl -s -o /dev/null -w '%{http_code}' "$BASE/$path")"
  [ "$status" = "401" ] || { echo "FAIL /$path without an account: status $status, expected 401"; FAILED=1; }
done
echo "ok   /docs, /openapi.json and /openapi.yaml want the account (401 without)"
status="$(curl -s -o /dev/null -w '%{http_code}' -u "$AUTH" -X POST "$BASE/docs")"
[ "$status" = "404" ] && echo "ok   POST /docs (404)" || { echo "FAIL POST /docs: status $status, expected 404"; FAILED=1; }
# A page of another site gets no CORS header from any door of the desk: the API
# with the account, the question a browser asks before a POST, the documentation,
# the MCP endpoint, and the two doors that ask for no account
foreign "GET /meta" -u "$AUTH" "$BASE/meta"
foreign "OPTIONS /writeoff (the question of a browser before a POST)" -u "$AUTH" -X OPTIONS -H 'Access-Control-Request-Method: POST' -H 'Access-Control-Request-Headers: authorization, content-type' "$BASE/writeoff"
foreign "GET /docs" -u "$AUTH" "$BASE/docs"
foreign "POST /mcp" -u "$AUTH" -X POST -H 'Content-Type: application/json' --data-raw '{"jsonrpc":"2.0","id":24,"method":"ping"}' "$BASE/mcp"
foreign "GET public/welcome" "${BASE%/v1}/public/v1/welcome"
foreign "GET supplier/reply/{token}" "${BASE%/v1}/supplier/v1/reply/0000000000000000000000000000000000000000"
# The page that opens the documentation in a browser is a static file, asked every time
check "/advent-desk/docs/index.html" 200 '<title>Advent Desk API</title>' "/api/advent-desk/v1"
fresh "/advent-desk/docs/index.html" 200

# The dashboard for SCO Workbench (workbench/dashboard.json): SCO has every KPI,
# breakdown and cube its tiles ask for. Workbench itself is not started here.
DASHBOARD="$ROOT/workbench/dashboard.json"
for tile in $(tr -d ' \n' < "$DASHBOARD" | grep -o '"source":"kpi","kpi":"[A-Za-z]*"\(,"expandDimension":"[A-Za-z]*"\)\{0,1\}' | sed 's/"source":"kpi","kpi":"\([A-Za-z]*\)"/\1/; s/,"expandDimension":"\([A-Za-z]*\)"/?expandDimension=\1/' | sort -u); do
  check "/api/SC/scbi/v1/kpi/values/$tile" 200 '"values":[{"label":"'
done
for cube in $(tr -d ' \n' < "$DASHBOARD" | grep -o '"cube":"[A-Za-z]*"' | sed 's/"cube":"\([A-Za-z]*\)"/\1/' | sort -u); do
  check "/api/deepsee/v3/SC/Info/Measures/$cube" 200 '"name":"%COUNT"'
done
# The tile of the stores reads a cube of SCO itself: it still has the levels the tile names
check "/api/deepsee/v3/SC/Info/Filters/SalesShipmentCube" 200 '[customer].[H1].[name]' '[actualVsCommittedDelivery].[H1].[status]' '[status].[H1].[status]'

# The write-off button refuses anything that is not an expired lot with stock
send "/writeoff" '{"lotIds":"all"}' 400 '"code":"bad_request"'
send "/writeoff" '{"lotIds":[]}' 400 '"code":"bad_request"'
send "/writeoff" '{"lotIds":["no-such-lot"]}' 400 'Nothing was written off'
WRITTEN_OFF="$(curl -s -u "$AUTH" "$BASE/writeoff" | sed -n 's/.*"writtenOff":{"lotCount":\([0-9]*\).*/\1/p')"

if [ "$TODAY" = "$SNAPSHOT" ]; then
  # The contest dataset as it came
  check "/meta" 200 '"today":"2026-12-11"' '"lastDay":"2026-12-11"' '"daysGenerated":0'
  check "/lots/next?item=PART003" 200 '"lotCode":"LOT-003-006"' '"expirationDate":"2027-01-11"' '"tooCloseToShip":5'
  check "/today" 200 '"display":"34.6%","note":"in Dec 5–11; 59.6% of all deliveries since Nov 20","status":"warning","target":"suppliers","source":"sco-kpi","kpi":"SupplierOnTimeLast7Days"' '"numerator":{"label":"arrived on the committed day or earlier","value":112},"denominator":{"label":"supply shipments delivered in the last 7 days","value":324},"pct":34.6' '"period":{"from":"2026-12-05","to":"2026-12-11"}' '"code":"HUM","label":"Dampest day ahead"' '"display":"51 / 119"' '"kpi":"InventoryExpiringSoon","total":119,"params":{"item":"PART003"}' '"display":"1,054"' '"note":"26.8% of 3,934 delivered since Nov 20"'
  # How those were computed: the counts behind each figure
  check "/today" 200 '"numerator":{"label":"arrived on the committed day or earlier","value":112},"denominator":{"label":"supply shipments delivered in the last 7 days","value":324},"pct":34.6,"terms":[]' '"period":{"from":"2026-12-05","to":"2026-12-11"}'
  # The open issues of the snapshot: the expired lots and the baskets at risk are of
  # high severity, which makes the coupon a warning
  check "/today" 200 '"code":"ISS","label":"Open issues"' '"note":"10 of high severity","status":"warning","target":"issues"' ' 10 of them have high severity, which makes the coupon a warning.' '{"label":"Basket at risk","value":2}' '{"label":"Expiry rule","value":8}'
  check "/today" 200 '"numerator":{"label":"lots that expire within 21 days","value":51},"denominator":{"label":"lots of the warehouse with stock","value":119},"pct":42.9' '"period":{"from":"2026-12-11","to":"2027-01-01"}'
  check "/today" 200 '"numerator":{"label":"arrived after the committed time","value":1054},"denominator":{"label":"delivered store shipments","value":3934},"pct":26.8' '"period":{"from":"2026-11-20","to":"2026-12-09"}'
  check "/today" 200 '"formula":"Baskets whose store orders due by Dec 24 cannot be filled even if every truck on the road arrives, out of all baskets. 4 more baskets are covered only when the trucks on the road arrive, and are not counted here.","numerator":{"label":"baskets short even if every truck arrives","value":2},"denominator":{"label":"baskets","value":8},"pct":25,"terms":[]' '"period":{"from":"2026-12-11","to":"2026-12-24"}'
  check "/api/SC/scbi/v1/kpi/values/SalesOrdersLate" 200 '"rawValue":1054,"baseValue":3934'
  check "/api/SC/scbi/v1/kpi/values/PurchaseOrdersOnTime" 200 '"rawValue":672,"baseValue":1250'
  check "/suppliers" 200 '"orders":1250,"ordersOnTime":672,"ordersOnTimePct":53.8' '"openOrders":22,"orders":236,"ordersOnTime":120,"ordersOnTimePct":50.8'
  check "/api/SC/scbi/v1/kpi/values/RevenueByBasket" 200 '"value":361968.39'
  check "/api/SC/scbi/v1/kpi/values/RevenueByBasket?expandDimension=basket" 200 '"label":"Winter Wonderland Grand Basket","value":79641.15' '"label":"Fireside Snack Box","value":26091.3'
  check "/today" 200 '"revenueByBasket":[{"productId":"PROD007","name":"Winter Wonderland Grand Basket","revenue":79641,"currency":"USD"},{"productId":"PROD003","name":"Chocolate Deluxe Basket","revenue":53091,"currency":"USD"}' '{"productId":"PROD006","name":"Fireside Snack Box","revenue":26091,"currency":"USD"}],"revenueSource"'
  # The model against the last week of the dataset. A stack on the snapshot date has
  # kept no chances for deliveries, so the days are replayed.
  check "/model/late-delivery/accuracy" 200 '"period":{"from":"2026-12-05","to":"2026-12-11"},"delivered":324' '"basis":{"kind":"replay"' '(1,343 to 1,657 of them)' '"rows":324,"leftOut":0,"minRows":30,"from":"2026-12-05","to":"2026-12-11"}' '"overall":{"shipments":324,"late":212,"latePct":65.4}' '"called":{"shipments":159,"late":150,"latePct":94.3}' '"notCalled":{"shipments":165,"late":62,"latePct":37.6}'
  check "/model/late-delivery/accuracy?weeks=3" 200 '"delivered":1665' '"rows":1604,"leftOut":61,"minRows":30,"from":"2026-11-24","to":"2026-12-11"}' '61 deliveries are left out'
  if [ "$WRITTEN_OFF" = "0" ]; then
    check "/writeoff" 200 '"lotCount":8' '"totalQuantity":5091'
    # The checklist of the contest on the figures of the snapshot
    check "/contest" 200 '"value":"59.6% of 1,667 deliveries on time, 53.8% of 1,250 purchase orders; late most often: North Pole Confections, 55.6% on time"' '994 of 1,667 delivered supply shipments arrived by the committed day.' '672 of 1,250 closed purchase orders had every supply shipment arrive by its committed day.' 'SCO expands both by supplier (6 of them) and by week.' \
      '"value":"Butter Sugar Cookies: pack LOT-003-006, good until Jan 11; 5 older lots skipped"' 'Today 16 of 16 parts have a lot to pack; 8 expired and 51 too-close lots are skipped.' '"params":{"item":"PART003"}' \
      '"value":"51 of 119 lots expiring (42.9%), 1,054 late store deliveries, $361,967 revenue over 8 baskets"'
    # A week later, with nothing written off meanwhile
    check "/writeoff?today=2026-12-18" 200 '"today":"2026-12-18","lotCount":23,"totalQuantity":25622'
    check "/today?today=2026-12-18" 200 '"daysToChristmasEve":6' '"display":"23 lots","note":"25,622 units to write off","status":"warning","target":"writeoff","source":"sql"'
    check "/today" 200 '"display":"8 lots"' '"todos":[{"rank":1,"title":"Pull 8 expired lots off the shelves"' '"impact":{"kind":"safety","currency":"USD","display":"Safety first, $24,601 of stock","summary":"$24,601 of stock at purchase price: 5,091 expired units in 8 lots still on the shelves. No basket figure: ' '"protects":"It keeps 5,091 expired units in 8 lots out of the boxes that go to the stores.","stock":{"value":24600.5,"currency":"USD","units":5091,"unpricedUnits":0,"display":"$24,601 of stock"' '"parts":[{"item":"PART013","itemName":"Caramel Popcorn Tin","units":1815,"unitCost":6.5,"value":11797.5}'
    # The lots that can no longer ship have their price too: on the coupon and on the line that packs around them
    check "/today" 200 '"code":"LOT"' "\"note\":\"61,189 units can't ship, \$317,034 of stock\"" '"display":"No baskets at stake; $80,300 of stock"' '$80,300 of stock at purchase price: the 18,894 units of Butter Sugar Cookies in 5 older lots that expire before they could reach a store.'
    # How many numbers need a look depends on the weather: the humidity coupon is one of them
    # The brief starts with the top of the to-do list: the expired lots are a safety
    # line, then, when the forecast is damp, the dock, then the lines by their revenue
    if [ "$BRIEF_BY" = "template" ]; then
      check "/summary" 200 '"sentences":["13 days to Christmas Eve, and ' ' numbers on the desk need a look."' 'Baskets short by Dec 24: 2 / 8 (4 more wait for trucks on the road); Suppliers on time: 34.6% (in Dec 5–11; 59.6% of all deliveries since Nov 20); Expired, still on shelves: 8 lots (5,091 units to write off)' 'Start with: pull 8 expired lots off the shelves; then ' 'order 1,969 more Dark Chocolate Santas today (553 baskets, $31,609)'
      if [ "$(curl -s -u "$AUTH" "$BASE/today" | grep -c '"title":"Clear the loading dock')" = "0" ]; then
        check "/summary" 200 'Start with: pull 8 expired lots off the shelves; then order 1,969 more Dark Chocolate Santas today (553 baskets, $31,609); then call North Pole Confections (96 baskets, $5,489).'
      else
        check "/summary" 200 'Start with: pull 8 expired lots off the shelves; then clear the loading dock ' '; then order 1,969 more Dark Chocolate Santas today (553 baskets, $31,609).'
      fi
    fi
    # The answers of the rules to a question, on the figures of the snapshot
    if [ "$ASK_BY" = "template" ]; then
      send "/ask" '{"question":"What is the most expensive problem today?"}' 200 '"answer":"The most expensive line on today'"'"'s list: order 1,969 more Dark Chocolate Santas today (553 baskets, $31,609). ' ' Next: call North Pole Confections (96 baskets, $5,489).' '"links":[{"label":"Order 1,969 more Dark Chocolate Santas today","target":"baskets","params":{"basket":"PROD008"}}'
      send "/ask" '{"question":"Why is PROD003 at risk?"}' 200 'Chocolate Deluxe Basket: the stores ordered 517 by Dec 24. The shelf builds 46 today and 277 with the trucks on the road, so 240 are short.' '{"label":"Dark Chocolate Santas","target":"lots","params":{"item":"PART008"}}'
    fi
  else
    echo "skip /writeoff numbers: $WRITTEN_OFF lot(s) were written off on this stack"
  fi
  # The reported days are the last 7 with the day itself, Dec 5 to 11, and every supplier has enough deliveries in them to be judged by
  check "/suppliers" 200 '"deliveries":1667' '"onTime":994' '"onTimePct":59.6' '"week":{"from":"2026-12-05","to":"2026-12-11","label":"Dec 5–11","name":"in the last 7 days","days":7,"minDeliveries":3}' '"weekDeliveries":324,"weekOnTime":112,"weekOnTimePct":34.6' '"weekDeliveries":56,"weekOnTime":15,"weekOnTimePct":26.8,"weekJudged":true' '"verdict":"Coal in the stocking in the last 7 days."'
  [ "$(count_of "/suppliers" '"weekJudged":false')" = "0" ] || { echo "FAIL /suppliers: a supplier of the contest dataset is not judged by the last 7 days"; FAILED=1; }
  check "/today" 200 '"title":"Call North Pole Confections","why":"15 of 56 deliveries on time in the last 7 days. 13 shipments on the road, 3 already past the committed date."'
  check "/suppliers/SUP-0001" 200 '"weeks"' '"weekStart":"2026-12-07"' '"likelyLate":3'
  check "/shipments/inbound" 200 '"pastDue":true'
  check "/shipments/inbound?supplier=SUP-0005" 200 '"lateChancePct":63'
  check "/stores" 200 '"delivered":3934' '"late":1054'
  # Baskets: 2 short, 4 wait for trucks, 2 covered; the Santas are shared by the two short ones
  check "/baskets" 200 '"horizon":"2026-12-24","summary":{"total":8,"short":2,"dependOnTrucks":4,"covered":2,"onOrder":0}' '{"id":"PROD003","name":"Chocolate Deluxe Basket","demand":517,"canBuild":46,"withTrucks":277,"short":240,"status":"short","limitingItem":"PART008","limitingItemName":"Dark Chocolate Santas","limitingItemShared":true,"limitingItemOnOrder":0,"orders":[]}' '{"id":"PROD005","name":"Nutcracker Nut Sampler","demand":143,"canBuild":143,"withTrucks":143,"short":0,"status":"covered","limitingItem":null,"limitingItemName":null,"limitingItemShared":false,"limitingItemOnOrder":0,"orders":[]}'
  check "/baskets/PROD003" 200 '"verdict":"Even if all 8 trucks with Dark Chocolate Santas arrive on time, the warehouse is 1,969 units short across every basket that uses them. Order more today."' '{"item":"PART008","itemName":"Dark Chocolate Santas","quantityPerBasket":3,"needed":4247,"onShelf":380,"onRoad":1898,"onOrder":0,"status":"short"}' '"supplierName":"Harvest Hollow Nut Co.","committedDeliveryDate":"2026-12-06","quantity":110,"pastDue":true,"lateChancePct":null'
  check "/today" 200 '{"code":"BSK","label":"Baskets short by Dec 24","value":2,"unit":"count","display":"2 / 8","note":"4 more wait for trucks on the road","status":"warning","target":"baskets","source":"sql","total":8,"how":{"kind":"share",' '"title":"Order 1,969 more Dark Chocolate Santas today","why":"Office Party Sharing Tray and Chocolate Deluxe need 4,247 by Dec 24. Shelf plus every truck on the road gives 2,278."'
  # What the lines are worth on the contest dataset: the order of Santas, the call
  # to the supplier with two of the trucks that carry them, a lot no basket waits for
  check "/today" 200 '"params":{"basket":"PROD008"},"impact":{"kind":"revenue","baskets":553,"revenue":31609.47,"currency":"USD","display":"553 baskets, $31,609"' '{"id":"PROD008","name":"Office Party Sharing Tray","with":674,"without":361,"baskets":313,"price":54.99,"revenue":17211.87}' '{"item":"PART008","itemName":"Dark Chocolate Santas","needed":4247,"onShelf":380,"onRoad":1898,"units":1969,"baskets":553}'
  check "/today" 200 '"params":{"supplier":"SUP-0001"},"impact":{"kind":"revenue","baskets":96,"revenue":5489.04,"currency":"USD","display":"96 baskets, $5,489"' '"late":{"baskets":0,"revenue":0}' '"params":{"item":"PART003"},"impact":{"kind":"revenue","baskets":0,"revenue":0,"currency":"USD","display":"No baskets at stake; $80,300 of stock"'
  # A truck with 290 Santas promised for Dec 15: nine days in hand, the tenth costs 81 baskets
  check "/shipments/1a2c5e98-262c-4ae9-b0a0-178b0b37234e/delay" 200 '"slackDays":9,"slack":"Promised for Dec 15: it can be 9 days late and still be here by Dec 24."' '"options":[{"days":1,"arrival":"2026-12-16","arrivesInTime":true,"label":"1 day late","impact":{"kind":"revenue","baskets":0,"revenue":0,"currency":"USD","display":"No baskets lost"' '"label":"Not here by Dec 24","impact":{"kind":"revenue","baskets":81,"revenue":4629.19,"currency":"USD","display":"81 baskets, $4,629"'
  check "/shipments/1a2c5e98-262c-4ae9-b0a0-178b0b37234e/delay?days=9" 200 '"options":[{"days":9,"arrival":"2026-12-24","arrivesInTime":true,"label":"9 days late","impact":{"kind":"revenue","baskets":0,"revenue":0'
  check "/shipments/1a2c5e98-262c-4ae9-b0a0-178b0b37234e/delay?days=10" 200 '"options":[{"days":10,"arrival":"2026-12-25","arrivesInTime":false,"label":"10 days late","impact":{"kind":"revenue","baskets":81,"revenue":4629.19'
  # The call sheet of the supplier of that truck: 13 trucks, the dearest first, together
  # the 96 baskets of the to-do "Call North Pole Confections"; the oldest is 7 days past its date
  check "/suppliers/SUP-0001/call-sheet" 200 '"headline":"13 trucks on the road, 3 past the committed date. 96 baskets of the plan to Dec 24 can be built only if the trucks of North Pole Confections that are on the road arrive."' '"impact":{"kind":"revenue","baskets":96,"revenue":5489.04,"currency":"USD","display":"96 baskets, $5,489"' '"trucks":[{"id":"1a2c5e98-262c-4ae9-b0a0-178b0b37234e","supplierId":"SUP-0001","supplierName":"North Pole Confections","committedDeliveryDate":"2026-12-15","pastDue":false' '"daysOverdue":0,"carrier":"UPS","shipDate":"2026-12-11","purchaseOrders":["DD0445C2-1F20-4B14-976D-A12B0E377E30"],"slackDays":9,"slack":"Promised for Dec 15: it can be 9 days late and still be here by Dec 24.","notHere":{"days":null,"arrival":null,"arrivesInTime":false,"label":"Not here by Dec 24","impact":{"kind":"revenue","baskets":81,"revenue":4629.19' '"committedDeliveryDate":"2026-12-04","pastDue":true,"lateChancePct":null,"likelyLate":true' '"daysOverdue":7,'
  check "/api/SC/scbi/v1/kpi/values/BasketsShort" 200 '"value":2'
  check "/issues" 200 '"title":"Chocolate Deluxe Basket: 240 of 517 short by Dec 24","source":"basket","sourceLabel":"Basket at risk","severity":"high"' '"impactedObjectType":"Product","impactedObjectId":"PROD003","kpi":"BasketsShort"'
  # One issue per expired lot still on the shelves. No supplier is on the naughty
  # list: the worst of the last 7 days has 15 of 56 deliveries on time, not under 10%
  [ "$WRITTEN_OFF" = "0" ] && settle "/issues?status=open" '"source":"expiry"' 8 30
  check "/api/SC/scbi/v1/kpi/values/SuppliersOnNaughtyList" 200 '"value":0'
  [ "$(count_of "/issues" '"kpi":"SuppliersOnNaughtyList"')" = "0" ] || { echo "FAIL /issues: an issue about a supplier on the naughty list, and the list has none"; FAILED=1; }
  check "/advent" 200 '"date":"2026-12-11","day":11,"weekday":"Fri","state":"today"' '"supply":{"due":153,"onTime":84,"late":68,"missing":1,"topSupplier":"North Pole Confections","likelyLate":null}' '"storeOrders":{"shipping":250,"value":25409.93,"currency":"USD"}'
else
  # Days written by the daily feed: the numbers move, the diary of the dataset stays
  check "/meta" 200 "\"lastDay\":\"$TODAY\""
  check "/lots/next?item=PART003" 200 '"lotCode":"LOT-003-' '"expirationDate":"' '"skipped"'
  check "/writeoff" 200 '"lotCount":' '"totalQuantity":' '"writtenOff":{"lotCount":'
  check "/suppliers" 200 '"deliveries":' '"weekDeliveries":' '"weekJudged":' '"name":"in the last 7 days","days":7,"minDeliveries":3}'
  check "/suppliers/SUP-0001" 200 '"weeks"' '"weekStart":"2026-12-07"' '"likelyLate":'
  check "/stores" 200 '"delivered":' '"late":'
fi

if [ "${SMOKE_WRITE:-}" = "1" ]; then
  echo "SMOKE_WRITE=1: marking a line of the to-do list done and taking the mark back at $BASE"
  # The first line of the list, by its key. The mark says when and by whom, the line
  # stays in the list, a look ahead has no mark, and the brief of the template names
  # the line as done.
  DONE_KEY="$(curl -s -u "$AUTH" "$BASE/today" | grep -o '"key":"[^"]*","done":' | head -n 1 | sed 's/"key":"\([^"]*\)".*/\1/' || true)"
  if [ -n "$DONE_KEY" ]; then
    METHOD=PUT send "/today/todos/$DONE_KEY/done" '' 200 "\"today\":\"$TODAY\"" "\"key\":\"$DONE_KEY\",\"done\":{\"at\":\"" "\"by\":\"${AUTH%%:*}\"}"
    check "/today" 200 "\"key\":\"$DONE_KEY\",\"done\":{\"at\":\""
    check "/today?today=$AHEAD" 200 '"done":null'
    if curl -s -u "$AUTH" "$BASE/today?today=$AHEAD" | grep -q '"done":{'; then
      echo "FAIL /today?today=$AHEAD: a line is done on a day that has not come"; FAILED=1
    fi
    if [ "$BRIEF_BY" = "template" ]; then
      check "/summary" 200 'one today: '
    fi
    METHOD=DELETE send "/today/todos/$DONE_KEY/done" '' 200 "\"key\":\"$DONE_KEY\",\"done\":null"
    check "/today" 200 "\"key\":\"$DONE_KEY\",\"done\":null"
  else
    echo "skip the done mark of a to-do line: the list of today is empty"
  fi
fi

if [ "${SMOKE_WRITE:-}" = "1" ]; then
  echo "SMOKE_WRITE=1: logging and closing an issue at $BASE"
  # An issue Sam logs by hand is an issue of SCO, and SCO shows it closed afterwards
  OPEN="$(curl -s -u "$AUTH" "$BASE/issues" | sed -n 's/.*"openCount":\([0-9]*\).*/\1/p')"
  ISSUE="$(curl -s -u "$AUTH" -X POST -H 'Content-Type: application/json' --data-raw '{"title":"Smoke test: dock door 3 sticks – call maintenance","source":"manual","severity":"low"}' "$BASE/issues" | sed -n 's/.*"id":"\(ISS-[0-9]*\)".*/\1/p')"
  if [ -z "$ISSUE" ]; then
    echo "FAIL POST /issues: no issue came back"; FAILED=1
  else
    check "/issues?status=open" 200 "\"openCount\":$((OPEN + 1))" "{\"id\":\"$ISSUE\",\"title\":\"Smoke test: dock door 3 sticks – call maintenance\",\"source\":\"manual\",\"sourceLabel\":\"Logged by Sam\",\"severity\":\"low\",\"status\":\"open\"" '"closedAt":null,"impactedObjectType":null,"impactedObjectId":null,"kpi":null,"recommendation":null'
    check "/api/SC/scdata/v1/issues/$ISSUE" 200 '"status":"open"' '"triggerType":"API"'
    # The casebook has a dock door that stuck before
    check "/issues/$ISSUE/similar" 200 '"what":"Dock door 3 sticks halfway"' '"source":"casebook"'
    send "/issues/$ISSUE/resolve" '{"comment":"Maintenance fixed the door"}' 200 "\"id\":\"$ISSUE\"" '"status":"closed"' '"closedAt":"20'
    send "/issues/$ISSUE/resolve" '' 200 '"status":"closed"'
    check "/issues?status=closed" 200 "\"openCount\":$OPEN" "\"id\":\"$ISSUE\""
    check "/api/SC/scdata/v1/issues/$ISSUE" 200 '"status":"closed"' '"resolutionType":"manual"' '"resolutionNote":"Maintenance fixed the door"'
    # The other screens hear of both: asked for, and pushed over the WebSocket
    check "/events?after=$LAST_EVENT&limit=200" 200 "\"type\":\"issue.opened\",\"title\":\"New issue: Smoke test: dock door 3 sticks – call maintenance\",\"target\":\"issues\",\"params\":{\"issue\":\"$ISSUE\"}" "\"type\":\"issue.closed\",\"title\":\"Closed: Smoke test: dock door 3 sticks – call maintenance\",\"target\":\"issues\",\"params\":{\"issue\":\"$ISSUE\"}"
    socket "$LAST_EVENT" '"type":"issue.opened","title":"New issue: Smoke test: dock door 3 sticks' "\"type\":\"issue.closed\"" "\"params\":{\"issue\":\"$ISSUE\"}"
    # Closed with a comment, the issue is a past case for the next one like it
    AGAIN="$(curl -s -u "$AUTH" -X POST -H 'Content-Type: application/json' --data-raw '{"title":"Smoke test: dock door 3 sticks again","source":"manual","severity":"low"}' "$BASE/issues" | sed -n 's/.*"id":"\(ISS-[0-9]*\)".*/\1/p')"
    if [ -z "$AGAIN" ]; then
      echo "FAIL POST /issues: no second issue came back"; FAILED=1
    else
      check "/issues/$AGAIN/similar" 200 '"what":"Smoke test: dock door 3 sticks – call maintenance","fix":"Maintenance fixed the door"' "\"source\":\"issue\",\"issueId\":\"$ISSUE\""
      send "/issues/$AGAIN/resolve" '' 200 '"status":"closed"'
      check "/issues/$ISSUE/similar" 200 '"cases":['
    fi
  fi

  echo "SMOKE_WRITE=1: asking SCO what a late truck costs at $BASE"
  # The truck that costs the most baskets when it does not arrive, the truck of the
  # promise below aside. SCO analyses it in its production: one issue every half a
  # minute, so the answer is looked for at the end of this script.
  RISK=""; RISK_BASKETS=0
  for id in $(curl -s -u "$AUTH" "$BASE/shipments/inbound" | grep -o '{"id":"[^"]*","supplierId"' | sed 's/{"id":"\([^"]*\)".*/\1/'); do
    [ "$id" = "$TRUCK" ] && continue
    [ -z "$RISK" ] && RISK="$id"
    cost="$(curl -s -u "$AUTH" "$BASE/shipments/$id/delay" | sed -n 's/.*"label":"Not here by [^"]*","impact":{"kind":"[a-z]*","baskets":\([0-9]*\),.*/\1/p')"
    if [ "${cost:-0}" -gt "$RISK_BASKETS" ]; then RISK="$id"; RISK_BASKETS="$cost"; fi
  done
  if [ -z "$RISK" ]; then
    echo "skip POST /shipments/{id}/scenario: no shipment is on the road"
  else
    send "/shipments/$RISK/scenario" '{"days":0}' 400 "'days' is a delay in whole days"
    send "/shipments/$RISK/scenario?today=$TODAY" '' 400 "'today' looks at a later day"
    send "/shipments/no-such-shipment/scenario" '' 404 'is not on the road'
    ASKED="$(curl -s -u "$AUTH" -X POST "$BASE/shipments/$RISK/scenario")"
    SCENARIO_ISSUE="$(sed -n 's/.*"issueId":"\(ISS-[0-9]*\)".*/\1/p' <<<"$ASKED")"
    if [ -z "$SCENARIO_ISSUE" ] || ! grep -qF "{\"shipmentId\":\"$RISK\"" <<<"$ASKED" || ! grep -qF '"source":"sco-scenario-analysis","template":"ShipmentDelay"' <<<"$ASKED"; then
      echo "FAIL POST /shipments/$RISK/scenario: $(cut -c1-300 <<<"$ASKED")"; FAILED=1; SCENARIO_ISSUE=""
    else
      echo "ok   POST /shipments/$RISK/scenario: SCO analyses issue $SCENARIO_ISSUE ($RISK_BASKETS baskets wait for this truck)"
      # Asked again, the same run answers
      send "/shipments/$RISK/scenario" '' 200 "\"issueId\":\"$SCENARIO_ISSUE\"" '"started":false'
      check "/shipments/$RISK/delay" 200 "\"scenario\":{\"shipmentId\":\"$RISK\"" "\"issueId\":\"$SCENARIO_ISSUE\""
      check "/api/SC/scdata/v1/issues/$SCENARIO_ISSUE" 200 '"issueCategory":"supplier"' '"impactedObjectType":"SupplyShipment"' "\"impactedObjectId\":\"$RISK\"" '"description":"What if the truck '
    fi
  fi

  echo "SMOKE_WRITE=1: writing a promise of a supplier down at $BASE"
  # Sam calls North Pole Confections about its first truck and is promised it for today.
  # The promise is written into an issue of SCO: the one SCO raised about the supplier
  # when it is open, a new one otherwise. A promise for the committed day of the
  # truck or an earlier one opens no new issue: it is written down and checked,
  # and has an issue only when one was open about the supplier already
  if [ -z "$TRUCK" ]; then
    echo "skip POST /suppliers/SUP-0001/promises: no truck on the road"
  elif [ "$(count_of "/suppliers/SUP-0001/call-sheet" "\"shipmentId\":\"$TRUCK\",\"promisedDate\":\"$TODAY\"")" != "0" ]; then
    echo "skip POST /suppliers/SUP-0001/promises: this stack has the promise of an earlier run"
  else
    OPEN_PROMISES="$(curl -s -u "$AUTH" "$BASE/suppliers/SUP-0001/promises" | sed -n 's/.*"counts":{"open":\([0-9]*\),.*/\1/p')"
    SUPPLIER_ISSUES="$(count_of "/issues?status=open" '"impactedObjectId":"SUP-0001"')"
    PROMISE="$(curl -s -u "$AUTH" -X POST -H 'Content-Type: application/json' --data-raw "{\"shipmentId\":\"$TRUCK\",\"promisedDate\":\"$TODAY\",\"note\":\"Smoke test: the driver says this afternoon\"}" "$BASE/suppliers/SUP-0001/promises")"
    PROMISE_ID="$(sed -n 's/^{"id":\([0-9]*\),"supplierId":"SUP-0001".*/\1/p' <<<"$PROMISE")"
    PROMISE_ISSUE="$(sed -n 's/.*"issueId":"\([^"]*\)".*/\1/p' <<<"$PROMISE")"
    TRUCK_DUE="$(sed -n 's/.*"committedDeliveryDate":"\([0-9-]*\)".*/\1/p' <<<"$PROMISE")"
    ON_TIME=0; [ -n "$TRUCK_DUE" ] && [ ! "$TODAY" \> "$TRUCK_DUE" ] && ON_TIME=1
    if [ -z "$PROMISE_ID" ]; then
      echo "FAIL POST /suppliers/SUP-0001/promises: no promise came back: $PROMISE"; FAILED=1
    elif [ -z "$PROMISE_ISSUE" ] && { [ "$ON_TIME" = "0" ] || [ "$SUPPLIER_ISSUES" != "0" ]; }; then
      echo "FAIL POST /suppliers/SUP-0001/promises: a promise for $TODAY about a truck due $TRUCK_DUE came back without an issue ($SUPPLIER_ISSUES open about the supplier before it): $PROMISE"; FAILED=1
    elif [ -n "$PROMISE_ISSUE" ] && [ "$ON_TIME" = "1" ] && [ "$SUPPLIER_ISSUES" = "0" ] && [ "$(count_of "/issues?status=open" "\"id\":\"$PROMISE_ISSUE\",\"title\":\"North Pole Confections promised ")" != "0" ]; then
      echo "FAIL POST /suppliers/SUP-0001/promises: a promise for $TODAY about a truck due $TRUCK_DUE, on time, opened the issue $PROMISE_ISSUE"; FAILED=1
    else
      echo "ok   POST /suppliers/SUP-0001/promises: promise $PROMISE_ID, $([ -n "$PROMISE_ISSUE" ] && echo "written into issue $PROMISE_ISSUE" || echo "on time for the truck due $TRUCK_DUE: no issue is opened for it")"
      check "/suppliers/SUP-0001/promises" 200 "\"counts\":{\"open\":$((OPEN_PROMISES + 1))," "\"promises\":[{\"id\":$PROMISE_ID,\"supplierId\":\"SUP-0001\",\"supplierName\":\"North Pole Confections\",\"shipmentId\":\"$TRUCK\",\"promisedDate\":\"$TODAY\"" '"note":"Smoke test: the driver says this afternoon","status":"open","verdict":"Promised for today. The desk checks it on ' "\"madeOn\":\"$TODAY\"" "\"arrivalDate\":null,\"daysLate\":null,\"checkedOn\":null,\"issueId\":$([ -n "$PROMISE_ISSUE" ] && echo "\"$PROMISE_ISSUE\"" || echo null),\"lines\":[{\"item\":\""
      check "/suppliers/SUP-0001/promises?status=open" 200 "\"id\":$PROMISE_ID,"
      check "/suppliers/SUP-0001/call-sheet" 200 "\"promise\":{\"id\":$PROMISE_ID," "\"openPromises\":[{\"id\":$PROMISE_ID,"
      if [ -n "$PROMISE_ISSUE" ]; then
        # The issue is one of SCO Issue Management, open and about the supplier
        check "/issues?status=open" 200 "\"id\":\"$PROMISE_ISSUE\"" '"impactedObjectType":"Supplier","impactedObjectId":"SUP-0001"'
        # with an analysis by our process on its way: that is what renews its recommendation
        check "/api/SC/scdata/v1/issues/$PROMISE_ISSUE" 200 '"status":"open"' '"impactedObjectId":"SUP-0001"' '"latestAnalysis":{' '"processName":"Advent Desk issue analysis"'
      else
        [ "$(count_of "/issues?status=open" '"title":"North Pole Confections promised ')" = "0" ] || { echo "FAIL /issues: an issue about a promise to be on time"; FAILED=1; }
      fi
      # One open promise per truck
      send "/suppliers/SUP-0001/promises" "{\"shipmentId\":\"$TRUCK\",\"promisedDate\":\"$TODAY\"}" 400 'This truck has an open promise already, for '
      # A look ahead, in which no truck arrives: the promise for today would be broken,
      # and nothing of that is stored
      check "/suppliers/SUP-0001/promises?today=$AHEAD" 200 "\"id\":$PROMISE_ID," '"status":"broken","verdict":"Broken: promised for ' '"checkedOn":null'
      check "/suppliers/SUP-0001/promises" 200 "\"counts\":{\"open\":$((OPEN_PROMISES + 1)),"
    fi
  fi

  echo "SMOKE_WRITE=1: changing the humidity threshold at $BASE"
  # At 100% no day is damp. SCO has the threshold in its KPI definition; then it is put back.
  DAMP="$(count_of "/issues?status=open" '"kpi":"HumidityDampDays"')"
  CLOSED="$(count_of "/events?after=$LAST_EVENT&limit=200" '"type":"issue.closed"')"
  DAMP_UNREAD="$(count_of "/alerts?unread=true&limit=500" '"kind":"humidity.high"')"
  METHOD=PUT send "/humidity/threshold" '{"threshold":100}' 200 '{"threshold":100}'
  # An alert about damp air is no longer true at once: it says why, leaves the
  # unread ones, and the open screens hear of it
  [ "$(count_of "/alerts?unread=true&limit=500" '"kind":"humidity.high"')" = "0" ] || { echo "FAIL /alerts?unread=true: an alert about damp air is unread at a threshold of 100%"; FAILED=1; }
  if [ "$DAMP_UNREAD" != "0" ]; then
    check "/alerts?limit=500" 200 '"read":true,"readAt":null,"noLongerTrue":{"at":"20' ', not above the 100% threshold."}'
    check "/events?after=$LAST_EVENT&limit=200" 200 '"type":"alert.noLongerTrue","title":"No longer true: Damp air ' '"target":"humidity","params":{"alert":'
  fi
  check "/humidity" 200 '"threshold":100' '"watchingThreshold":90,"warningThreshold":100' '"daysAbove":0'
  check "/api/SC/scbi/v1/kpi/definitions/WarehouseHumidityHigh" 200 '"watchingThreshold":90,"warningThreshold":100'
  # SCO closes the issues of the days that are not damp any more, and they are open
  # again when the threshold is back
  settle "/issues?status=open" '"kpi":"HumidityDampDays"' 0
  settle "/events?after=$LAST_EVENT&limit=200" '"type":"issue.closed"' "$((CLOSED + DAMP))" 30
  METHOD=PUT send "/humidity/threshold" "{\"threshold\":${THRESHOLD:-80}}" 200 "{\"threshold\":${THRESHOLD:-80}}"
  check "/humidity" 200 "\"threshold\":${THRESHOLD:-80}"
  settle "/issues?status=open" '"kpi":"HumidityDampDays"' "$DAMP"
  settle "/events?after=$LAST_EVENT&limit=200" '"title":"Open again: ' "$DAMP" 30

  echo "SMOKE_WRITE=1: writing one expired lot off at $BASE"
  # Sam presses the button for the oldest expired lot. Last, because it changes the data.
  LOT="$(curl -s -u "$AUTH" "$BASE/writeoff" | sed -n 's/.*"lots":\[{"lotId":"\([^"]*\)".*/\1/p')"
  if [ -z "$LOT" ]; then
    echo "skip POST /writeoff: no expired lot on the shelves"
  else
    CLOSED="$(count_of "/events?after=$LAST_EVENT&limit=200" '"type":"issue.closed"')"
    send "/writeoff" "{\"lotIds\":[\"$LOT\"]}" 200 '"lotCount":1' "\"lotId\":\"$LOT\"" '"remaining":{"lotCount":'
    check "/events?after=$LAST_EVENT&limit=200" 200 '"type":"lots.writtenOff","title":"1 expired lot written off: ' '"target":"writeoff","params":{}'
    send "/writeoff" "{\"lotIds\":[\"$LOT\"]}" 400 'Nothing was written off'
    check "/writeoff" 200 "\"writtenOff\":{\"lotCount\":$((WRITTEN_OFF + 1))"
    [ "$TODAY" = "$SNAPSHOT" ] && [ "$WRITTEN_OFF" = "0" ] && check "/writeoff" 200 '"lotCount":7' '"totalQuantity":4861'
    # The KPI of the Today screen has heard of it already
    LEFT="$(curl -s -u "$AUTH" "$BASE/writeoff" | sed -n 's/.*"today":"[0-9-]*","lotCount":\([0-9]*\).*/\1/p')"
    check "/today" 200 "\"display\":\"$LEFT lot" '"kpi":"InventoryExpired"'
    check "/api/SC/scbi/v1/kpi/values/InventoryExpired" 200 "\"value\":$LEFT"
    # And SCO closes the issue of the lot: one issue for every expired lot that is left
    settle "/issues?status=open" '"kpi":"InventoryExpired"' "$LEFT"
    # which is an event too
    settle "/events?after=$LAST_EVENT&limit=200" '"type":"issue.closed"' "$((CLOSED + 1))" 30
  fi

  echo "SMOKE_WRITE=1: reading the alerts and moving their threshold at $BASE"
  # The first unread alert is marked as read, once, and leaves the unread list
  UNREAD="$(curl -s -u "$AUTH" "$BASE/alerts?limit=1" | sed -n 's/.*"unread":\([0-9]*\).*/\1/p')"
  FIRST="$(curl -s -u "$AUTH" "$BASE/alerts?unread=true&limit=1" | sed -n 's/.*"alerts":\[{"id":\([0-9]*\),.*/\1/p')"
  if [ -z "$FIRST" ]; then
    echo "skip POST /alerts/read: no unread alert"
  else
    send "/alerts/read" "{\"ids\":[$FIRST]}" 200 '"marked":1' "\"unread\":$((UNREAD - 1))"
    send "/alerts/read" "{\"ids\":[$FIRST]}" 200 '"marked":0' "\"unread\":$((UNREAD - 1))"
    [ "$(count_of "/alerts?unread=true&limit=500" "{\"id\":$FIRST,")" = "0" ] || { echo "FAIL /alerts?unread=true: alert $FIRST is read and still listed"; FAILED=1; }
    check "/alerts?limit=500" 200 "{\"id\":$FIRST,"
  fi
  # A lower threshold of the late chance is applied at once: the rules look again,
  # the trucks between the two lines become alerts, and each alert is an event.
  # A truck alerts once, so the way back raises nothing.
  WAS="$(curl -s -u "$AUTH" "$BASE/alerts/settings" | sed -n 's/.*"lateChancePct":\([0-9]*\).*/\1/p')"
  TOTAL="$(curl -s -u "$AUTH" "$BASE/alerts?limit=1" | sed -n 's/.*"total":\([0-9]*\).*/\1/p')"
  if [ -z "$WAS" ] || [ "$WAS" -le 15 ]; then
    echo "skip PUT /alerts/settings: the threshold of the late chance is ${WAS:-unknown}"
  else
    LOWER=$((WAS - 10))
    ABOVE="$(curl -s -u "$AUTH" "$BASE/shipments/inbound" | grep -oE '"pastDue":false,"lateChancePct":[0-9]+' | sed 's/.*://' | awk -v low="$LOWER" '$1 >= low' | wc -l | tr -d ' ')"
    ANSWER="$(curl -s -u "$AUTH" -X PUT -H 'Content-Type: application/json' --data-raw "{\"thresholds\":{\"lateChancePct\":$LOWER}}" "$BASE/alerts/settings")"
    RAISED="$(sed -n 's/.*"raised":\([0-9]*\).*/\1/p' <<<"$ANSWER")"
    ABOUT="$(count_of "/alerts?limit=500" '"kind":"shipment.likelyLate"')"
    if grep -qF "\"thresholds\":{\"lateChancePct\":$LOWER," <<<"$ANSWER" && [ -n "$RAISED" ] && [ "$ABOUT" -ge "$ABOVE" ]; then
      echo "ok   PUT /alerts/settings lateChancePct $LOWER: $RAISED alerts raised, $ABOUT about trucks, $ABOVE trucks at $LOWER% or more"
    else
      echo "FAIL PUT /alerts/settings lateChancePct $LOWER: ${RAISED:-no} alerts raised, $ABOUT about trucks, $ABOVE trucks at $LOWER% or more: $(cut -c1-200 <<<"$ANSWER")"; FAILED=1
    fi
    # One line for "likely late": with the setting moved the screens mark the same
    # trucks the alerts are about, and the model is still measured at its own line
    MARKED="$(curl -s -u "$AUTH" "$BASE/shipments/inbound" | grep -oE '"pastDue":false,"lateChancePct":[0-9]+,"likelyLate":true' | wc -l | tr -d ' ')"
    if [ "$MARKED" = "$ABOVE" ]; then
      echo "ok   /shipments/inbound: with the line at $LOWER% the $MARKED trucks at $LOWER% or more are likely late"
    else
      echo "FAIL /shipments/inbound: with the line at $LOWER% $MARKED trucks are likely late, $ABOVE are at $LOWER% or more"; FAILED=1
    fi
    check "/model/late-delivery/accuracy" 200 "\"likelyLatePct\":50,\"deskLikelyLatePct\":$LOWER," 'Called means 50% or more, the line of the model; the screens and the alerts are set to '
    check "/alerts?limit=1" 200 "\"total\":$((TOTAL + ${RAISED:-0}))"
    if [ "${RAISED:-0}" != "0" ]; then
      check "/events?after=$LAST_EVENT&limit=200" 200 '"type":"alert.raised","title":"' ' is likely late, ' '"alert":'
      socket "$LAST_EVENT" '"type":"alert.raised"'
    fi
    METHOD=PUT send "/alerts/settings" "{\"thresholds\":{\"lateChancePct\":$WAS}}" 200 "\"thresholds\":{\"lateChancePct\":$WAS," '"raised":0'
    check "/alerts?limit=1" 200 "\"total\":$((TOTAL + ${RAISED:-0}))"
  fi
  # A configured channel is switched off and on from the desk
  if [ -n "${MAILPIT_URL:-}" ]; then
    METHOD=PUT send "/alerts/settings" '{"channels":{"email":{"enabled":false}}}' 200 '"email":{"configured":true,"enabled":false,"state":"off"' '"raised":0'
    METHOD=PUT send "/alerts/settings" '{"channels":{"email":{"enabled":true}}}' 200 '"email":{"configured":true,"enabled":true,"state":"on"'
  fi
  # And everything is read
  send "/alerts/read" '{"all":true}' 200 '"marked":' '"unread":0'
  check "/alerts?unread=true" 200 '"unread":0' '"alerts":[]'
fi

# SCO has analysed the late truck by now, or does within some minutes: on a stack
# that has just started the issues of the KPIs stand in front of it in the production,
# and a slow machine takes longer than any wait that is worth having here. What
# depends on the desk was checked when the run was asked for (the issue is in SCO,
# the run is known, the answer has its shape). Here SCO gets SCO_WAIT seconds (600):
# when it is done by then, its figures are those of the desk, a truck that baskets
# wait for is a Workflow task of the warehouse manager, and the answer to the task
# closes the issue. When it is not, the test says so and goes on: that SCO and the
# desk count the same is what AdventDesk.Test.Scenario asserts, truck by truck.
SCENARIO_DONE=""
if [ -n "${SCENARIO_ISSUE:-}" ]; then
  SCENARIO_COMPLETE="\"status\":\"complete\",\"message\":null,\"source\":\"sco-scenario-analysis\",\"template\":\"ShipmentDelay\",\"issueId\":\"$SCENARIO_ISSUE\""
  # One answer is read for both looks: a run that completes between two answers is
  # complete, not "neither queued nor complete"
  for attempt in $(seq 1 $(( ${SCO_WAIT:-600} / 3 ))); do
    RUN_NOW="$(curl -s -u "$AUTH" "$BASE/shipments/$RISK/delay")"
    if grep -qF -- "$SCENARIO_COMPLETE" <<<"$RUN_NOW"; then SCENARIO_DONE=1; break; fi
    grep -qF -- '"status":"queued"' <<<"$RUN_NOW" || break
    sleep 3
  done
  if [ -n "$SCENARIO_DONE" ]; then
    echo "ok   /shipments/$RISK/delay: SCO finished the scenario analysis of $SCENARIO_ISSUE"
  elif [ "$(count_of "/shipments/$RISK/delay" "\"status\":\"queued\",\"message\":null,\"source\":\"sco-scenario-analysis\",\"template\":\"ShipmentDelay\",\"issueId\":\"$SCENARIO_ISSUE\"")" = "1" ]; then
    echo "skip /shipments/$RISK/delay: SCO did not finish the scenario analysis of $SCENARIO_ISSUE within ${SCO_WAIT:-600}s. The run is still queued; the comparison of its figures, the task and the closing of the issue are skipped here"
    check "/shipments/$RISK/delay" 200 "\"scenario\":{\"shipmentId\":\"$RISK\"" '"source":"desk"' '"options":['
  else
    echo "FAIL /shipments/$RISK/delay: the run of $SCENARIO_ISSUE is neither queued nor complete: $(curl -s -u "$AUTH" "$BASE/shipments/$RISK/delay" | grep -o '"scenario":{.\{0,400\}')"; FAILED=1
  fi
fi
if [ -n "$SCENARIO_DONE" ]; then
  check "/shipments/$RISK/delay" 200 "],\"source\":\"sco-scenario-analysis\",\"scenario\":{\"shipmentId\":\"$RISK\"" '"source":"sco-scenario-analysis","scenario":{"snapshotId":"' '"fresh":true' "\"atStake\":{\"currency\":\"USD\",\"baskets\":$RISK_BASKETS,"
  check "/api/SC/scdata/v1/issues/$SCENARIO_ISSUE" 200 '"scenarios":[{"optionNumber":"1","optionName":"Option 1","description":"ShipmentArrivesLate ( delayDays : 1 )","supportingData":"AtStake : ' '"description":"ShipmentDoesNotArrive"' '"statusMessage":"Completed (supplier)"'
  if [ "$RISK_BASKETS" = "0" ]; then
    check "/shipments/$RISK/delay" 200 '"followUp":"none","task":null'
    settle "/api/SC/scdata/v1/issues/$SCENARIO_ISSUE" '"status":"closed"' 1 30
    check "/api/SC/scdata/v1/issues/$SCENARIO_ISSUE" 200 '"resolutionNote":"SCO scenario analysis: no basket of the plan to ' '"resolutionUser":"Advent Desk"'
  else
    settle "/tasks" "\"shipmentId\":\"$RISK\"" 1 60
    TASK="$(curl -s -u "$AUTH" "$BASE/tasks" | grep -o "{\"id\":[0-9]*,\"status\":\"open\",\"role\":\"Warehouse manager\",\"subject\":\"[^\"]*\",\"message\":\"[^\"]*\",\"shipmentId\":\"$RISK\"" | sed 's/{"id":\([0-9]*\),.*/\1/')"
    if [ -z "$TASK" ]; then
      echo "FAIL /tasks: no open task about $RISK"; FAILED=1
    else
      SUPPLIER_OF_RISK="$(curl -s -u "$AUTH" "$BASE/tasks" | grep -o "\"shipmentId\":\"$RISK\",\"supplierId\":\"[^\"]*\"" | sed 's/.*"supplierId":"\([^"]*\)"/\1/')"
      check "/tasks" 200 "{\"id\":$TASK,\"status\":\"open\",\"role\":\"Warehouse manager\",\"subject\":\"Call " " at stake\",\"message\":\"SCO counted what a late arrival of the truck due " " costs the plan to " "\"issueId\":\"$SCENARIO_ISSUE\"" "\"baskets\":$RISK_BASKETS," '"outcomes":["on-time","new-date","not-coming","no-answer"],"outcome":null'
      check "/shipments/$RISK/delay" 200 "\"followUp\":\"task\",\"task\":{\"id\":$TASK,"
      # With a task open the "Call" line of the to-do list is the call of a task: it
      # names the truck and the task, not the supplier with the worst week
      check "/today" 200 '"title":"Call ' '"target":"suppliers","params":{"supplier":"' '","task":'
      [ "$(count_of "/today" '"calls":{"open":0}')" = "0" ] || { echo "FAIL /today: a task to call is open and calls.open is 0"; FAILED=1; }
      check "/suppliers/$SUPPLIER_OF_RISK/call-sheet" 200 "\"task\":{\"id\":$TASK,\"status\":\"open\""
      # SCO has the issue wait for the call action of the template, and the task is in its Workflow
      check "/api/SC/scdata/v1/issues/$SCENARIO_ISSUE" 200 '"status":"workflow action triggered"' '"resolutionNote":"Advent Desk plans for option '
      check "/events?after=$LAST_EVENT&limit=200" 200 '"type":"task.opened","title":"New task: Call ' "\"task\":$TASK}"
      send "/tasks/$TASK/complete" '{"outcome":"maybe"}' 400 "'outcome' is what the supplier said"
      send "/tasks/$TASK/complete" '{"outcome":"new-date"}' 400 "the day the supplier named"
      send "/tasks/$TASK/complete" "{\"outcome\":\"on-time\",\"date\":\"$TODAY\"}" 400 "goes with the outcome new-date only"
      send "/tasks/999999999/complete" '{"outcome":"on-time"}' 404 'does not exist'
      # The supplier names a day: the task is done, the day is a promise, SCO closes the issue
      send "/tasks/$TASK/complete" "{\"outcome\":\"new-date\",\"date\":\"$TODAY\",\"note\":\"Smoke test: the driver says tonight\"}" 200 "{\"id\":$TASK,\"status\":\"done\"" "\"outcome\":\"new-date\",\"promisedDate\":\"$TODAY\",\"note\":\"Smoke test: the driver says tonight\"" '"answeredBy":"' '"promiseId":'
      send "/tasks/$TASK/complete" '{"outcome":"on-time"}' 409 'is answered already'
      check "/tasks?status=done" 200 "{\"id\":$TASK,\"status\":\"done\""
      [ "$(count_of "/tasks" "{\"id\":$TASK,")" = "0" ] || { echo "FAIL /tasks: task $TASK is done and still listed as open"; FAILED=1; }
      check "/suppliers/$SUPPLIER_OF_RISK/promises" 200 "\"shipmentId\":\"$RISK\",\"promisedDate\":\"$TODAY\""
      settle "/api/SC/scdata/v1/issues/$SCENARIO_ISSUE" '"status":"closed"' 1 30
      check "/api/SC/scdata/v1/issues/$SCENARIO_ISSUE" 200 '"resolutionType":"bpl"' ' arrives on ' 'Smoke test: the driver says tonight' '"closeTime":"20'
      check "/events?after=$LAST_EVENT&limit=200" 200 '"type":"task.done","title":"Task done: '
      check "/shipments/$RISK/delay" 200 "\"task\":{\"id\":$TASK,\"status\":\"done\""
    fi
  fi
fi

# The analysis process of the SCO production renews the recommendation of the issue
# of the promise: one issue every half a minute, in the order they were asked for.
# On a stack that has just started the issues of the KPIs stand in front, so the
# answer is waited for two minutes and checked when it is there by then.
if [ -n "${PROMISE_ISSUE:-}" ]; then
  # Asked from the root of the server: the issue as the SCO data API shows it
  waiting() { curl -s -u "$AUTH" "${BASE%/api/advent-desk/v1}/api/SC/scdata/v1/issues/$PROMISE_ISSUE" | grep -c '"latestAnalysis":{[^}]*"status":"created"'; }
  for attempt in $(seq 1 40); do
    [ "$(waiting)" = "0" ] && break
    sleep 3
  done
  if [ "$(waiting)" = "0" ]; then
    check "/api/SC/scdata/v1/issues/$PROMISE_ISSUE" 200 '"recommendation":"North Pole Confections promised a truck for ' '"statusMessage":"Completed (supplier)"'
    check "/issues?status=open" 200 '"recommendation":"North Pole Confections promised a truck for '
  else
    echo "ok   /api/SC/scdata/v1/issues/$PROMISE_ISSUE: its analysis still waits behind the others in the production"
  fi
fi

# The night shift: the journal, the policy and what it never allows. Nothing here
# changes anything: every change below is one the desk refuses.
check "/night" 200 "{\"today\":\"$TODAY\",\"night\":\"$TODAY\",\"preview\":false,\"counts\":{\"done\":" '"actions":[' '"headline":"' '"line":"' '"policy":{"levels":{"truck.issue":"' '"kinds":[{"kind":"truck.issue","level":"'
check "/night?night=soon" 400 "'night' is a date, YYYY-MM-DD."
check "/night?night=2000-01-01" 200 '"night":"2000-01-01"' '"actions":[]' '"headline":"The night shift has not run for this day yet."' '"line":""'
if [ -n "$AHEAD" ]; then
  check "/night?today=$AHEAD" 200 "{\"today\":\"$AHEAD\",\"night\":\"$AHEAD\",\"preview\":true," '"ranAt":null' '"headline":"On this day the desk would '
  [ "$(count_of "/night?today=$AHEAD" '"status":"planned"')" = "$(curl -s -u "$AUTH" "$BASE/night?today=$AHEAD" | sed -n 's/.*"planned":\([0-9]*\)}.*/\1/p')" ] || { echo "FAIL /night?today=$AHEAD: the planned actions and their count differ"; FAILED=1; }
fi
check "/night/policy" 200 '{"levels":{"truck.issue":"' '"kinds":[{"kind":"truck.issue","level":"' '"default":"auto","allowed":["auto","sign","off"]' '"kind":"lot.writeoff","level":"' '"allowed":["sign","off"]' '"never":"Expired lots are never written off without a person' '"never":"A letter to a store never leaves without a person' '"letters":{"leave":'
POLICY="$(curl -s -u "$AUTH" "$BASE/night/policy")"
METHOD=PUT send "/night/policy" '{"levels":{"lot.writeoff":"auto"}}' 400 'Expired lots are never written off without a person: the level of lot.writeoff is sign or off.'
METHOD=PUT send "/night/policy" '{"levels":{"truck.issue":"sign","store.letter":"auto"}}' 400 'A letter to a store never leaves without a person: the level of store.letter is sign or off.'
METHOD=PUT send "/night/policy" '{"levels":{"truck.wash":"auto"}}' 400 "'truck.wash' is no kind of action."
METHOD=PUT send "/night/policy" '{"levels":{"truck.issue":"always"}}' 400 'The level of truck.issue is one of: auto, sign, off.'
METHOD=PUT send "/night/policy" '[]' 400 "The body is a JSON object with 'levels'"
[ "$(curl -s -u "$AUTH" "$BASE/night/policy")" = "$POLICY" ] || { echo "FAIL /night/policy: a refused change was stored"; FAILED=1; }
send "/night/run?today=$TODAY" '' 400 "'today' looks at a later day and changes nothing"
send "/night/actions/999999999/approve" '' 404 'The journal of the night shift has no action 999999999.'
send "/night/actions/soon/cancel" '' 404 'The journal of the night shift has no action soon.'
check "/summary" 200 '"night":'

# The supplier answers himself. Nothing is configured to reach a supplier on this stack
# and no simulator answers, so the desk holds the links: one question is answered
# through the door of the suppliers, as a supplier would, and one is left alone until
# the desk gives the call to the warehouse manager.
if [ "${SMOKE_WRITE:-}" = "1" ]; then
  echo "SMOKE_WRITE=1: asking suppliers about their trucks at $BASE"
  LAST_EVENT="$(curl -s -u "$AUTH" "$BASE/events" | sed -n 's/^{"lastId":\([0-9]*\),"events":\[\]}$/\1/p')"
  send "/shipments/no-such-shipment/request" '' 404 "is not on the road."
  FIRST="$(curl -s -u "$AUTH" "$BASE/shipments/inbound" | grep -o '{"id":"[^"]*"' | head -1 | sed 's/{"id":"\(.*\)"/\1/')"
  send "/shipments/$FIRST/request" '{"waitSeconds":1}' 400 "'waitSeconds' is how long the desk waits for the answer, in whole seconds from 5 to 172800."
  send "/shipments/$FIRST/request" '{"hold":"yes"}' 400 "'hold' is true or false."
  send "/shipments/$FIRST/request?today=$TODAY" '' 400
  if grep -qF '"ways":[]' <<<"$(curl -s -u "$AUTH" "$BASE/supplier-requests")"; then
    send "/shipments/$FIRST/request" '' 409 'No way to reach a supplier is configured'
  fi

  # A link the caller holds: the desk picks the truck that costs the most
  ANSWER="$(curl -s -u "$AUTH" -X POST -H 'Content-Type: application/json' --data-raw '{}' "$BASE/supplier-requests/demo")"
  ASKED="$(sed -n 's/^{"id":\([0-9]*\),"shipmentId":"\([^"]*\)","supplierId":"\([^"]*\)".*/\1 \2 \3/p' <<<"$ANSWER")"
  TOKEN="$(sed -n 's/.*"replyUrl":"[^"]*\/reply\/\([0-9a-f]\{40\}\)".*/\1/p' <<<"$ANSWER")"
  read -r REQUEST ASKED_TRUCK ASKED_SUPPLIER <<<"$ASKED"
  if [ -z "$TOKEN" ] || [ -z "${ASKED_TRUCK:-}" ] || ! grep -qF '"status":"waiting","needsCall":false' <<<"$ANSWER" || ! grep -qF '"held":true' <<<"$ANSWER" || ! grep -qF '"started":true' <<<"$ANSWER"; then
    echo "FAIL POST /supplier-requests/demo: $(cut -c1-300 <<<"$ANSWER")"; FAILED=1
  else
    echo "ok   POST /supplier-requests/demo: question $REQUEST to $ASKED_SUPPLIER about $ASKED_TRUCK, the link is held"
    send "/shipments/$ASKED_TRUCK/request" '{"hold":true}' 200 "{\"id\":$REQUEST,\"shipmentId\":\"$ASKED_TRUCK\"" '"started":false'
    # The production writes down how the question left a moment after it was asked
    # A question goes out over the channels of the alerts that are on: with a mailbox
    # next to the stack the e-mail is sent, without one the channel is off
    ALERT_CHANNELS="$(curl -s -u "$AUTH" "$BASE/alerts/settings")"
    # A channel that is on and kept for the alerts (a server that keeps its channels,
    # or a public Telegram channel) gets no question and says so
    way_of() {
      if ! grep -qF "\"$1\":{\"configured\":true,\"enabled\":true" <<<"$ALERT_CHANNELS"; then echo off
      elif grep -qF '"locked":true' <<<"$ALERT_CHANNELS"; then echo alerts-only
      elif [ "$1" = telegram ] && grep -qF '"telegram":{"configured":true,"enabled":true,"state":"on","to":"@' <<<"$ALERT_CHANNELS"; then echo alerts-only
      else echo "$2"; fi
    }
    TELEGRAM_WAY="$(way_of telegram on)"
    QUESTION_LEFT="\"channels\":{\"email\":\"$(way_of email sent)\",\"telegram\":\"$TELEGRAM_WAY\",\"link\":\"held\",\"simulator\":\"off\"}"
    # Whether Telegram itself took the message is not for this test to say
    if [ "$TELEGRAM_WAY" = "on" ]; then QUESTION_LEFT='"link":"held","simulator":"off"}'; fi
    settle "/supplier-requests?status=waiting" "$QUESTION_LEFT" 1 60
    check "/supplier-requests?status=waiting" 200 "{\"id\":$REQUEST,\"shipmentId\":\"$ASKED_TRUCK\",\"supplierId\":\"$ASKED_SUPPLIER\"" "$QUESTION_LEFT" '"productionSessionId":"'
    check "/suppliers/$ASKED_SUPPLIER/call-sheet" 200 "\"request\":{\"id\":$REQUEST,\"shipmentId\":\"$ASKED_TRUCK\""
    # What the supplier sees: his truck and the question, nothing of the plan of the warehouse
    door "/reply/$TOKEN" 200 "" "\"shipmentId\":\"$ASKED_TRUCK\"" '"cargo":[{"item":"' '"question":"' '"answers":[' '"status":"open","canAnswer":true' '"answered":null'
    # The cargo is his own and is left out of the search: a part of the dataset is
    # called "Gift Basket & Wrap Set"
    CARD="$(curl -s "${BASE%/v1}/supplier/v1/reply/$TOKEN" | sed 's/"cargo":\[[^]]*\]//')"
    for word in basket revenue supplierId replyCode '"id":'; do
      if grep -qiF -- "$word" <<<"$CARD"; then echo "FAIL supplier/reply: the card of the supplier says $word"; FAILED=1; fi
    done
    door "/reply/$TOKEN" 400 '{"answer":"maybe"}' "'answer' is one of: "
    door "/reply/$TOKEN" 400 '{"answer":"new-date"}' "With new-date, 'date' is the day the truck arrives, as YYYY-MM-DD."
    door "/reply/$TOKEN" 400 '{"answer":"new-date","date":"2020-01-01"}' "'date' is Jan 1, before today"
    door "/reply/$TOKEN" 400 'answer=on-time' 'The body must be a JSON object with answer.'
    door "/reply/$TOKEN" 413 "{\"answer\":\"on-time\",\"note\":\"$(printf 'x%.0s' $(seq 1 9000))\"}" 'An answer is 8192 bytes at most.'
    door "/reply/$TOKEN" 200 "{\"answer\":\"new-date\",\"date\":\"$TODAY\",\"note\":\"Smoke test: the driver is an hour away\"}" '"status":"answered","canAnswer":false' "\"answered\":{\"answer\":\"new-date\",\"date\":\"$TODAY\",\"note\":\"Smoke test: the driver is an hour away\"" '"via":"link"' '"message":"Thank you. We expect the truck on '
    door "/reply/$TOKEN" 409 '{"answer":"not-coming"}' '"code":"conflict","message":"This question is answered already."'
    door "/reply/$TOKEN" 200 "" '"status":"answered","canAnswer":false'
    # The process of the production weighs the answer: a promise of the supplier himself, and no call
    settle "/supplier-requests?status=answered" "{\"id\":$REQUEST,\"shipmentId\":\"$ASKED_TRUCK\"" 1 60
    check "/supplier-requests?status=answered" 200 '"status":"answered","needsCall":false,"noCall":false,"summary":"' "\"answer\":\"new-date\",\"promisedDate\":\"$TODAY\",\"note\":\"Smoke test: the driver is an hour away\",\"via\":\"link\"" '"price":{"currency":"USD","source":"desk","baskets":' '"replyUrl":null,"replyCode":null'
    check "/suppliers/$ASKED_SUPPLIER/promises" 200 "\"shipmentId\":\"$ASKED_TRUCK\"" '"source":"supplier"' 'Smoke test: the driver is an hour away'
    check "/suppliers/$ASKED_SUPPLIER/call-sheet" 200 "\"request\":{\"id\":$REQUEST,\"shipmentId\":\"$ASKED_TRUCK\",\"supplierId\":\"$ASKED_SUPPLIER\",\"supplierName\":\"" '"status":"answered","needsCall":false'
    check "/events?after=$LAST_EVENT&limit=200" 200 '"type":"request.sent","title":"Asked ' '"type":"request.answered","title":"'
    check "/suppliers/word" 200 '"bySupplier":1'
  fi

  # A question nobody answers. The call goes to the warehouse manager only when
  # baskets wait for the truck by the count of the desk: one truck of each kind.
  SILENT="" QUIET=""
  for id in $(curl -s -u "$AUTH" "$BASE/shipments/inbound" | grep -o '{"id":"[^"]*"' | sed 's/{"id":"\(.*\)"/\1/'); do
    [ -n "$SILENT" ] && [ -n "$QUIET" ] && break
    [ "$id" = "${ASKED_TRUCK:-}" ] && continue
    [ "$(count_of "/tasks?status=all" "\"shipmentId\":\"$id\"")" = "0" ] || continue
    [ "$(count_of "/supplier-requests" "\"shipmentId\":\"$id\"")" = "0" ] || continue
    WAITING="$(curl -s -u "$AUTH" "$BASE/shipments/$id/delay" | grep -o '"label":"Not here by [^"]*","impact":{"kind":"revenue","baskets":[0-9]*' | sed 's/.*://')"
    [ -n "$WAITING" ] || continue
    if [ "$WAITING" = "0" ]; then [ -n "$QUIET" ] || QUIET="$id"; else [ -n "$SILENT" ] || SILENT="$id"; fi
  done
  if [ -z "$SILENT$QUIET" ]; then
    echo "FAIL /shipments/inbound: no truck without a task and a question to ask about"; FAILED=1
  fi
  # No basket waits for the truck: the question is closed and says that no call is
  # needed. No task, no alert.
  if [ -z "$QUIET" ]; then
    echo "skip the question without a call: baskets wait for every truck that can be asked about"
  else
    ANSWER="$(curl -s -u "$AUTH" -X POST -H 'Content-Type: application/json' --data-raw '{"waitSeconds":5,"hold":true}' "$BASE/shipments/$QUIET/request")"
    read -r REQUEST QUIET_TRUCK QUIET_SUPPLIER <<<"$(sed -n 's/^{"id":\([0-9]*\),"shipmentId":"\([^"]*\)","supplierId":"\([^"]*\)".*/\1 \2 \3/p' <<<"$ANSWER")"
    if [ -z "${REQUEST:-}" ]; then
      echo "FAIL POST /shipments/$QUIET/request: $(cut -c1-300 <<<"$ANSWER")"; FAILED=1
    else
      echo "ok   POST /shipments/$QUIET/request {\"waitSeconds\":5,\"hold\":true}: question $REQUEST to $QUIET_SUPPLIER, no basket waits for the truck"
      settle "/supplier-requests?status=closed" "{\"id\":$REQUEST,\"shipmentId\":\"$QUIET\"" 1 60
      check "/supplier-requests?status=closed" 200 "{\"id\":$REQUEST,\"shipmentId\":\"$QUIET\",\"supplierId\":\"$QUIET_SUPPLIER\"" '"status":"closed","needsCall":false,"noCall":true,"summary":"' '. No call needed: no basket waits for the truck."' '"reason":"silent","price":{"currency":"USD","source":"desk","baskets":0,"revenue":0,' '"taskId":null'
      check "/supplier-requests" 200 '"needCall":0,"noCall":1'
      [ "$(count_of "/tasks?status=all" "\"shipmentId\":\"$QUIET\"")" = "0" ] || { echo "FAIL /tasks: a task to call about a truck no basket waits for"; FAILED=1; }
      if curl -s -u "$AUTH" "$BASE/alerts" | grep -qE "\"request\":$REQUEST[,}]"; then echo "FAIL /alerts: an alert about a question that needs no call"; FAILED=1; else echo "ok   /alerts: no alert about question $REQUEST"; fi
      check "/suppliers/$QUIET_SUPPLIER/call-sheet" 200 "\"request\":{\"id\":$REQUEST,\"shipmentId\":\"$QUIET\"" '"status":"closed","needsCall":false,"noCall":true'
      check "/events?after=$LAST_EVENT&limit=200" 200 '"type":"request.noCall","title":"' ', no basket waits for it. No call needed."'
    fi
  fi
  # Baskets wait for the truck: after its wait the call is a Workflow task of the
  # warehouse manager and an alert, and his answer closes the question
  if [ -z "$SILENT" ]; then
    echo "skip the question that ends in a call: no basket waits for a truck that can be asked about"
  else
    ANSWER="$(curl -s -u "$AUTH" -X POST -H 'Content-Type: application/json' --data-raw '{"waitSeconds":5,"hold":true}' "$BASE/shipments/$SILENT/request")"
    read -r REQUEST ASKED_TRUCK SILENT_SUPPLIER <<<"$(sed -n 's/^{"id":\([0-9]*\),"shipmentId":"\([^"]*\)","supplierId":"\([^"]*\)".*/\1 \2 \3/p' <<<"$ANSWER")"
    SILENT_TOKEN="$(sed -n 's/.*"replyUrl":"[^"]*\/reply\/\([0-9a-f]\{40\}\)".*/\1/p' <<<"$ANSWER")"
    if [ -z "${REQUEST:-}" ] || [ -z "$SILENT_TOKEN" ]; then
      echo "FAIL POST /shipments/$SILENT/request: $(cut -c1-300 <<<"$ANSWER")"; FAILED=1
    else
      echo "ok   POST /shipments/$SILENT/request {\"waitSeconds\":5,\"hold\":true}: question $REQUEST to $SILENT_SUPPLIER"
      settle "/supplier-requests?status=escalated" "{\"id\":$REQUEST,\"shipmentId\":\"$SILENT\"" 1 60
      check "/supplier-requests?status=escalated" 200 '"status":"escalated","needsCall":true,"noCall":false,"summary":"' ' did not answer about ' '"reason":"silent","price":{"currency":"USD","source":"desk","baskets":' '"taskId":'
      check "/supplier-requests" 200 '"needCall":1'
      settle "/tasks" "\"shipmentId\":\"$SILENT\"" 1 30
      TASK="$(curl -s -u "$AUTH" "$BASE/tasks" | grep -o "{\"id\":[0-9]*,\"status\":\"open\",\"role\":\"Warehouse manager\",\"subject\":\"[^\"]*\",\"message\":\"[^\"]*\",\"shipmentId\":\"$SILENT\"" | sed 's/{"id":\([0-9]*\),.*/\1/')"
      check "/tasks" 200 "{\"id\":$TASK,\"status\":\"open\",\"role\":\"Warehouse manager\",\"subject\":\"Call " ': no answer to the question of the desk about ' ' at stake' "\"kind\":\"supplier-request\",\"issueId\":null,\"scenarioAnalysisId\":null,\"source\":\"desk\",\"requestId\":$REQUEST"
      check "/alerts?unread=true" 200 '"kind":"request.unanswered","severity":"high"' "\"request\":$REQUEST"
      check "/suppliers/$SILENT_SUPPLIER/call-sheet" 200 '"status":"escalated","needsCall":true' "\"task\":{\"id\":$TASK,"
      check "/events?after=$LAST_EVENT&limit=200" 200 '"type":"request.escalated","title":"' '"type":"task.opened","title":"New task: Call '
      # The supplier may still say that he does not know: the call stays to be made
      door "/reply/$SILENT_TOKEN" 200 '{"answer":"dont-know"}' '"status":"answered","canAnswer":false' '"message":"Thank you. Our warehouse manager will call you."'
      check "/supplier-requests?status=escalated" 200 "{\"id\":$REQUEST," '"answer":"dont-know"' '"answeredLate":true'
      send "/tasks/$TASK/complete" '{"outcome":"no-answer","note":"Smoke test: nobody picked up"}' 200 "{\"id\":$TASK,\"status\":\"done\"" '"kind":"supplier-request"' '"outcome":"no-answer"'
      settle "/supplier-requests?status=closed" "{\"id\":$REQUEST,\"shipmentId\":\"$SILENT\"" 1 30
      check "/supplier-requests" 200 '"needCall":0'
      # Silent once, or twice when the question that needed no call went to the same supplier
      SILENT_TIMES=1
      if [ -n "${QUIET_SUPPLIER:-}" ] && [ "$QUIET_SUPPLIER" = "$SILENT_SUPPLIER" ]; then SILENT_TIMES=2; fi
      check "/suppliers/word" 200 "\"silent\":$SILENT_TIMES"
      send "/alerts/read" '{"all":true}' 200 '"unread":0'
    fi
  fi
fi

# The night shift, run by hand. For the test the desk does nothing by itself: every
# kind waits for a signature, so the run changes nothing until the test signs. One
# action is rejected, a letter is approved and taken back, an issue for a truck is
# logged and withdrawn; the expired lots are left alone.
if [ "${SMOKE_WRITE:-}" = "1" ]; then
  echo "SMOKE_WRITE=1: the night shift at $BASE"
  LAST_EVENT="$(curl -s -u "$AUTH" "$BASE/events" | sed -n 's/^{"lastId":\([0-9]*\),"events":\[\]}$/\1/p')"
  METHOD=PUT send "/night/policy" '{"levels":{"truck.issue":"sign","truck.ask":"sign"}}' 200 '{"levels":{"truck.issue":"sign","truck.ask":"sign","lot.writeoff":"'
  ANSWER="$(curl -s -u "$AUTH" -X POST "$BASE/night/run")"
  MADE="$(sed -n 's/.*"run":{"made":\([0-9]*\),"done":0,"awaiting":\([0-9]*\),"failed":0,.*/\1 \2/p' <<<"$ANSWER")"
  read -r MADE WAITING <<<"$MADE"
  if [ -z "${MADE:-}" ] || [ "$MADE" != "${WAITING:-}" ] || ! grep -qF '"ranAt":"20' <<<"$ANSWER"; then
    echo "FAIL POST /night/run: $(cut -c1-300 <<<"$ANSWER")"; FAILED=1
  else
    echo "ok   POST /night/run: $MADE action(s), all prepared for a signature"
    send "/night/run" '' 200 '"run":{"made":0,"done":0,"awaiting":0,"failed":0,"closed":0}'
    if [ "$MADE" != "0" ]; then
      # On a stack whose night shift has run already (the daily task, or a run by
      # hand before this test) the report counts what was done then as well
      DID="nothing itself"
      grep -qF '"counts":{"done":0,' <<<"$ANSWER" || DID=""
      check "/night" 200 '"status":"awaiting","nightOf":"'"$TODAY"'"' '"can":{"approve":true,"reject":true,"cancel":false}' "\"headline\":\"While the desk was closed it did $DID"
      check "/summary" 200 "\"night\":\"Night shift: the desk did $DID"
      check "/events?after=$LAST_EVENT&limit=200" 200 "\"type\":\"night.report\",\"title\":\"Night shift: the desk did $DID" "\"target\":\"today\",\"params\":{\"night\":\"$TODAY\"}"
    fi
    NIGHT="$(curl -s -u "$AUTH" "$BASE/night")"
    action_of() { grep -o "{\"id\":[0-9]*,\"kind\":\"$1\",\"level\":\"sign\",\"status\":\"awaiting\"" <<<"$NIGHT" | sed -n '1s/{"id":\([0-9]*\),.*/\1/p'; }
    LETTER="$(action_of store.letter)"; ISSUE="$(action_of truck.issue)"; LOTS="$(action_of lot.writeoff)"
    if [ -n "$LOTS" ]; then
      check "/night" 200 "{\"id\":$LOTS,\"kind\":\"lot.writeoff\",\"level\":\"sign\",\"status\":\"awaiting\"" '"what":"Write off ' 'Expired lots are never written off without a person.' '"impact":{"currency":"USD","display":"Safety first' '"baskets":null,"revenue":null}' '"lots":["'
      send "/night/actions/$LOTS/cancel" '' 409 'Nothing was done yet, so there is nothing to take back: reject it instead.'
    else
      echo "ok   /night: no expired lot on the shelves, nothing to write off"
    fi
    if [ -n "$LETTER" ]; then
      check "/night" 200 "{\"id\":$LETTER,\"kind\":\"store.letter\",\"level\":\"sign\",\"status\":\"awaiting\"" '"what":"Write to ' '"letter":{"toName":"' '"subject":"Your order for ' '"sent":false' '"target":"baskets"'
      send "/night/actions/$LETTER/approve" '' 200 "{\"id\":$LETTER,\"kind\":\"store.letter\",\"level\":\"sign\",\"status\":\"approved\"" '"result":"Approved. No letter leaves this server: it stays a draft."' '"decidedBy":"' '"can":{"approve":false,"reject":false,"cancel":true}'
      send "/night/actions/$LETTER/approve" '' 409 "Action $LETTER does not wait for a signature: it is approved."
      send "/night/actions/$LETTER/cancel" '' 200 "{\"id\":$LETTER,\"kind\":\"store.letter\",\"level\":\"sign\",\"status\":\"cancelled\"" 'Taken back: the letter is withdrawn, it was never sent.' '"cancelledBy":"' '"can":{"approve":false,"reject":false,"cancel":false}'
      send "/night/actions/$LETTER/cancel" '' 409 "Action $LETTER is cancelled: there is nothing to take back."
      SECOND="$(grep -o '{"id":[0-9]*,"kind":"store.letter","level":"sign","status":"awaiting"' <<<"$NIGHT" | sed -n '2s/{"id":\([0-9]*\),.*/\1/p')"
      if [ -n "$SECOND" ]; then
        send "/night/actions/$SECOND/reject" '' 200 "{\"id\":$SECOND,\"kind\":\"store.letter\",\"level\":\"sign\",\"status\":\"rejected\"" '"result":"Rejected: the desk leaves it alone and does not propose it again."'
        send "/night/actions/$SECOND/reject" '' 409 "Action $SECOND does not wait for a signature: it is rejected."
        send "/night/actions/$SECOND/cancel" '' 409 "Action $SECOND is rejected: there is nothing to take back."
      fi
    else
      echo "ok   /night: no basket is short, no letter to write"
    fi
    if [ -n "$ISSUE" ]; then
      check "/night" 200 "{\"id\":$ISSUE,\"kind\":\"truck.issue\",\"level\":\"sign\",\"status\":\"awaiting\"" '"what":"Log an issue in SCO: the truck ' 'and SCO Issue Management has no open issue about it.' '"target":"suppliers","params":{"supplier":"'
      ANSWER="$(curl -s -u "$AUTH" -X POST "$BASE/night/actions/$ISSUE/approve")"
      LOGGED="$(sed -n 's/.*"status":"approved".*"result":"Issue \([A-Za-z0-9-]*\) is in SCO Issue Management\.".*/\1/p' <<<"$ANSWER")"
      if [ -z "$LOGGED" ] || ! grep -qF "\"issueId\":\"$LOGGED\"" <<<"$ANSWER"; then
        echo "FAIL POST /night/actions/$ISSUE/approve: $(cut -c1-300 <<<"$ANSWER")"; FAILED=1
      else
        echo "ok   POST /night/actions/$ISSUE/approve: issue $LOGGED is in SCO"
        check "/api/SC/scdata/v1/issues/$LOGGED" 200 '"impactedObjectType":"SupplyShipment"' '"status":"open"'
        # SCO closes no issue while it analyses it: the desk says so, and the test waits
        TAKEN=""
        for attempt in $(seq 1 80); do
          ANSWER="$(curl -s -u "$AUTH" -X POST "$BASE/night/actions/$ISSUE/cancel")"
          if grep -qF '"status":"cancelled"' <<<"$ANSWER"; then TAKEN=1; break; fi
          grep -qF "SCO is still analysing issue $LOGGED" <<<"$ANSWER" || break
          sleep 3
        done
        if [ -n "$TAKEN" ]; then
          echo "ok   POST /night/actions/$ISSUE/cancel: issue $LOGGED is withdrawn"
          # The desk closed it itself and says so: such an issue is no past case
          check "/api/SC/scdata/v1/issues/$LOGGED" 200 '"status":"closed"' '"resolutionNote":"Withdrawn by ' '"resolutionUser":"Advent Desk"'
          send "/night/actions/$ISSUE/cancel" '' 409 "Action $ISSUE is cancelled: there is nothing to take back."
        elif grep -qF "SCO is still analysing issue $LOGGED" <<<"$ANSWER"; then
          echo "ok   POST /night/actions/$ISSUE/cancel: the analysis of $LOGGED still waits behind the others in the production"
        else
          echo "FAIL POST /night/actions/$ISSUE/cancel: $(cut -c1-300 <<<"$ANSWER")"; FAILED=1
        fi
      fi
    else
      echo "ok   /night: no truck at risk holds baskets without an open issue"
    fi
    send "/night/run" '' 200 '"run":{"made":0,"done":0,"awaiting":0,"failed":0,"closed":0}'
  fi
  METHOD=PUT send "/night/policy" '{"levels":{"truck.issue":null,"truck.ask":null}}' 200 '{"levels":{"truck.issue":"auto","truck.ask":"'
fi

if [ "${SMOKE_WRITE:-}" = "1" ]; then
  echo "SMOKE_WRITE=1: logging and closing an issue the way an AI assistant does at $BASE"
  # The tools that write take the road of POST /issues, so the issue is one of SCO. It
  # comes last and closes without a comment: no check above meets it as a past case.
  mcp 2025-06-18 '{"jsonrpc":"2.0","id":30,"method":"tools/call","params":{"name":"log_issue","arguments":{"title":"Smoke test: an assistant saw a wet pallet at the dock"}}}' 200 "'severity' is high, medium or low." '"isError":true'
  mcp 2025-06-18 '{"jsonrpc":"2.0","id":31,"method":"tools/call","params":{"name":"resolve_issue","arguments":{"issue":"ISS-NOTHING"}}}' 200 'SCO has no issue ISS-NOTHING.' '"isError":true'
  mcp 2025-06-18 '{"jsonrpc":"2.0","id":32,"method":"tools/call","params":{"name":"record_supplier_promise","arguments":{"supplier":"SUP-0001","shipment":"NO-SUCH-TRUCK","promisedDate":"2020-01-01"}}}' 200 '"isError":true'
  BY_TOOL="$(curl -s -u "$AUTH" -X POST -H 'Content-Type: application/json' -H 'MCP-Protocol-Version: 2025-06-18' --data-raw '{"jsonrpc":"2.0","id":33,"method":"tools/call","params":{"name":"log_issue","arguments":{"title":"Smoke test: an assistant saw a wet pallet at the dock","severity":"low"}}}' "$BASE/mcp" | sed -n 's/.*"structuredContent":{"id":"\(ISS-[0-9]*\)".*/\1/p')"
  if [ -z "$BY_TOOL" ]; then
    echo "FAIL POST /mcp log_issue: no issue came back"; FAILED=1
  else
    check "/issues?status=open" 200 "{\"id\":\"$BY_TOOL\",\"title\":\"Smoke test: an assistant saw a wet pallet at the dock\",\"source\":\"manual\",\"sourceLabel\":\"Logged by Sam\",\"severity\":\"low\",\"status\":\"open\""
    check "/api/SC/scdata/v1/issues/$BY_TOOL" 200 '"status":"open"'
    mcp 2026-07-28 "{\"jsonrpc\":\"2.0\",\"id\":34,\"method\":\"tools/call\",\"params\":{\"name\":\"resolve_issue\",\"arguments\":{\"issue\":\"$BY_TOOL\"},$MCP_META}}" 200 "\"structuredContent\":{\"id\":\"$BY_TOOL\"" '"status":"closed"' '"isError":false' "{\"operation\":\"POST /issues/{id}/resolve\",\"params\":{\"id\":\"$BY_TOOL\"}}"
    check "/api/SC/scdata/v1/issues/$BY_TOOL" 200 '"status":"closed"'
    check "/issues?status=closed" 200 "\"id\":\"$BY_TOOL\""
  fi
fi

if [ "${SMOKE_WRITE:-}" = "1" ]; then
  echo "SMOKE_WRITE=1: ordering for a basket at risk and taking the order back at $BASE"
  # The first basket that is short and that the desk can order for. It comes last:
  # the order closes the issue about the basket and taking it back opens it again.
  ORDER_FOR=""
  for id in $(curl -s -u "$AUTH" "$BASE/baskets" | grep -o '{"id":"[^"]*","name":"[^"]*","demand":[0-9]*,"canBuild":[0-9]*,"withTrucks":[0-9]*,"short":[0-9]*,"status":"short"' | sed 's/{"id":"\([^"]*\)".*/\1/'); do
    if curl -s -u "$AUTH" "$BASE/baskets/$id/order" | grep -q '"orderable":true'; then ORDER_FOR="$id"; break; fi
  done
  if [ -z "$ORDER_FOR" ]; then
    echo "skip POST /baskets/{id}/order: no basket is short and can be ordered for right now"
  else
    PROPOSAL="$(curl -s -u "$AUTH" "$BASE/baskets/$ORDER_FOR/order")"
    ORDER_UNITS="$(sed -n 's/.*"units":\([0-9]*\),"value":[0-9.]*,"currency":"[A-Z]*","onOrder":.*/\1/p' <<<"$PROPOSAL")"
    ORDER_SUPPLIER="$(sed -n 's/.*"orders":\[{"supplierId":"\([^"]*\)".*/\1/p' <<<"$PROPOSAL")"
    VERDICT_BEFORE="$(curl -s -u "$AUTH" "$BASE/baskets/$ORDER_FOR" | sed -n 's/.*"verdict":"\([^"]*\)".*/\1/p')"
    ORDERS_BEFORE="$(curl -s -u "$AUTH" "$BASE/orders" | sed -n 's/.*"summary":{"total":\([0-9]*\).*/\1/p')"
    LAST_EVENT="$(curl -s -u "$AUTH" "$BASE/events" | sed -n 's/^{"lastId":\([0-9]*\),"events":\[\]}$/\1/p')"
    case "$VERDICT_BEFORE" in *"Order more today.") echo "ok   /baskets/$ORDER_FOR: the verdict is to order" ;; *) echo "FAIL /baskets/$ORDER_FOR: the verdict of a short basket without an order does not say to order: $VERDICT_BEFORE"; FAILED=1 ;; esac
    PLACED="$(curl -s -u "$AUTH" -X POST -H 'Content-Type: application/json' --data-raw '{"note":"Smoke test of the order button"}' -w $'\n%{http_code}' "$BASE/baskets/$ORDER_FOR/order")"
    ORDER_ID="$(sed -n 's/^{"orders":\[{"orderId":"\(ADV-PO-[0-9]*\)","state":"open","cancellable":true.*/\1/p' <<<"$PLACED")"
    if [ "${PLACED##*$'\n'}" != "201" ] || [ -z "$ORDER_ID" ]; then
      echo "FAIL POST /baskets/$ORDER_FOR/order: status ${PLACED##*$'\n'}, no open order came back: ${PLACED:0:300}"; FAILED=1
    else
      echo "ok   POST /baskets/$ORDER_FOR/order (201): purchase order $ORDER_ID, $ORDER_UNITS units from $ORDER_SUPPLIER"
      # The answer has the order as SCO holds it, the issue it answered and the basket now
      for text in "\"basketId\":\"$ORDER_FOR\"" "\"supplierId\":\"$ORDER_SUPPLIER\"" "\"units\":$ORDER_UNITS," '"note":"Smoke test of the order button"' "\"placedBy\":\"${AUTH%%:*}\"" "\"sco\":{\"uid\":\"$ORDER_ID\",\"orderStatus\":\"Open\",\"supplierId\":\"$ORDER_SUPPLIER\"" '"dataSource":"advent-desk"' "\"basket\":{\"id\":\"$ORDER_FOR\"" "\"orders\":[{\"orderId\":\"$ORDER_ID\"" " on order from "; do
        if ! grep -qF -- "$text" <<<"$PLACED"; then echo "FAIL POST /baskets/$ORDER_FOR/order: body does not contain $text"; FAILED=1; fi
      done
      case "$PLACED" in
        *'"issue":{"id":"'*'"state":"closed"'*) echo "ok   the order closed the issue about the basket" ;;
        *'"issue":{"id":"'*'"state":"pending"'*) echo "ok   the issue about the basket is closed once SCO has finished analysing it" ;;
        *'"issue":null'*) echo "ok   no issue was open about the basket" ;;
        *) echo "FAIL POST /baskets/$ORDER_FOR/order: nothing about the issue of the basket"; FAILED=1 ;;
      esac
      # It is a purchase order of SCO: the SCO Data API gives it, lines included
      check "/api/SC/scdata/v1/purchaseorders/$ORDER_ID" 200 "\"uid\":\"$ORDER_ID\"" '"orderStatus":"Open"' "\"supplierId\":\"$ORDER_SUPPLIER\"" '"dataSource":"advent-desk"' "\"uid\":\"$ORDER_ID-10\""
      check "/orders" 200 "\"summary\":{\"total\":$((ORDERS_BEFORE + 1))," "\"orders\":[{\"orderId\":\"$ORDER_ID\",\"state\":\"open\",\"cancellable\":true,\"basketId\":\"$ORDER_FOR\""
      # The baskets afterwards: the board as it was, the order next to it
      check "/baskets/$ORDER_FOR" 200 '"status":"short"' "\"orders\":[{\"orderId\":\"$ORDER_ID\",\"supplierId\":\"$ORDER_SUPPLIER\"" " on order from " "($ORDER_ID), requested for "
      check "/baskets/$ORDER_FOR/order" 200 '"orderable":false,"reasonCode":"onOrder"' "purchase order $ORDER_ID" '"orders":[]'
      # The second press orders nothing and points at the first order
      send "/baskets/$ORDER_FOR/order" '' 409 '"code":"conflict"' "purchase order $ORDER_ID"
      check "/orders" 200 "\"summary\":{\"total\":$((ORDERS_BEFORE + 1)),"
      check "/events?after=$LAST_EVENT&limit=200" 200 '"type":"order.placed","title":"Ordered ' "\"target\":\"baskets\",\"params\":{\"basket\":\"$ORDER_FOR\",\"order\":\"$ORDER_ID\"}"
      # Taking it back: cancelled in SCO, and the basket is to be ordered for again
      send "/orders/$ORDER_ID/cancel" '' 200 "{\"order\":{\"orderId\":\"$ORDER_ID\",\"state\":\"cancelled\",\"cancellable\":false" "\"cancelledBy\":\"${AUTH%%:*}\"" "\"sco\":{\"uid\":\"$ORDER_ID\",\"orderStatus\":\"Cancelled\"" '"limitingItemOnOrder":0,"orders":[]'
      check "/api/SC/scdata/v1/purchaseorders/$ORDER_ID" 200 '"orderStatus":"Cancelled"'
      send "/orders/$ORDER_ID/cancel" '' 409 '"code":"conflict"' "Purchase order $ORDER_ID was taken back already"
      check "/orders" 200 "\"orders\":[{\"orderId\":\"$ORDER_ID\",\"state\":\"cancelled\",\"cancellable\":false"
      check "/baskets/$ORDER_FOR" 200 '"limitingItemOnOrder":0,"orders":[]' 'Order more today.'
      check "/baskets/$ORDER_FOR/order" 200 '"orderable":true' "\"units\":$ORDER_UNITS,"
      check "/events?after=$LAST_EVENT&limit=200" 200 "\"type\":\"order.cancelled\",\"title\":\"Purchase order $ORDER_ID taken back by ${AUTH%%:*}"
    fi
  fi
fi

if [ "$FAILED" = "0" ]; then echo "SMOKE_TEST=OK"; else echo "SMOKE_TEST=FAILED"; exit 1; fi
