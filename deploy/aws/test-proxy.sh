#!/usr/bin/env bash
# Checks deploy/aws/nginx.conf, the list of what the online demo lets through:
#   deploy/aws/test-proxy.sh
# Starts the proxy in Docker in front of a stand-in for the Web Gateway and for the
# mailbox of the alerts, and asks it for paths that must pass and paths that must
# not. Needs Docker and curl, not SCO.
set -uo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
IMAGE="$(sed -n 's/^ *image: *\(nginx:[^ ]*\).*/\1/p' "$DIR/docker-compose.demo.yml")"
NET="advent-desk-proxy-test"
PORT="${PROXY_TEST_PORT:-18080}"
FAILED=0

cleanup() {
  docker rm -f "$NET-webgateway" "$NET-proxy" >/dev/null 2>&1
  docker network rm "$NET" >/dev/null 2>&1
}
trap cleanup EXIT
cleanup

docker network create "$NET" >/dev/null || exit 1
# The stand-in answers 200 to everything and says what it was asked for. One
# address knows an account, as the API of the desk does: /meta answers 401 to
# everyone but test:test, with the WWW-Authenticate IRIS sends. On port 8025 the
# stand-in is the mailbox, and says whether an Authorization reached it.
# shellcheck disable=SC2016  # the variables are nginx's
STAND_IN='server { listen 80; default_type text/plain;
  location = /api/advent-desk/v1/meta {
    if ($http_authorization != "Basic dGVzdDp0ZXN0") { add_header WWW-Authenticate "Basic realm=IRIS" always; return 401 "Unauthorized"; }
    return 200 "PASSED $request_method $request_uri"; }
  location / { add_header X-Seen-Upgrade $http_upgrade; return 200 "PASSED $request_method $request_uri"; } }
server { listen 8025; default_type text/plain;
  location / { add_header X-Seen-Upgrade $http_upgrade; return 200 "MAILBOX $request_method $request_uri$http_authorization"; } }'
docker run -d --name "$NET-webgateway" --network "$NET" --network-alias webgateway --network-alias mailpit -e STAND_IN="$STAND_IN" "$IMAGE" \
  sh -c 'printf "%s\n" "$STAND_IN" > /etc/nginx/conf.d/default.conf && exec nginx -g "daemon off;"' >/dev/null || exit 1
docker run -d --name "$NET-proxy" --network "$NET" -p "127.0.0.1:$PORT:80" \
  -v "$DIR/nginx.conf:/etc/nginx/conf.d/default.conf:ro" "$IMAGE" >/dev/null || exit 1

for _ in $(seq 1 30); do
  [ "$(curl -s --noproxy '*' -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/advent-desk/index.html")" = "200" ] && break
  sleep 1
done

# expect <status> <method> <path as sent> [more curl arguments: a header, a cookie]
expect() {
  local want="$1" method="$2" path="$3" got answer body
  shift 3
  answer="$(curl -s -i --noproxy '*' --path-as-is -X "$method" "$@" -w $'\n%{http_code}' "http://127.0.0.1:$PORT$path")"
  got="${answer##*$'\n'}"
  answer="${answer%$'\n'*}"
  body="${answer##*$'\n'}"
  if [ "$got" != "$want" ]; then
    echo "FAIL $method $path: status $got, expected $want"; FAILED=1; return
  fi
  # What passes reaches the Web Gateway with the path it was sent with
  if [ "$want" = "200" ] && [ "$body" != "PASSED $method $path" ]; then
    echo "FAIL $method $path: the Web Gateway saw '$body'"; FAILED=1; return
  fi
  # A 401 of the proxy asks no browser for a password
  if [ "$want" = "401" ] && printf '%s' "$answer" | grep -qi '^WWW-Authenticate:'; then
    echo "FAIL $method $path: the 401 comes with WWW-Authenticate"; FAILED=1; return
  fi
  echo "ok   $method $path${1:+ $*} ($got)"
}

# A WebSocket handshake reaches the Web Gateway as one: the proxy passes Upgrade
# on for the socket of the events (asked with a cookie), and for nothing else
upgrade() {
  local path seen
  for path in "/advent-desk/AdventDesk.Events.Socket.cls" "/api/advent-desk/v1/events"; do
    seen="$(curl -s --noproxy '*' --http1.1 -b "session=test" -H "Connection: Upgrade" -H "Upgrade: websocket" -D - -o /dev/null "http://127.0.0.1:$PORT$path" | tr -d '\r' | sed -n 's/^X-Seen-Upgrade: //p')"
    case "$path" in
      *Socket.cls) [ "$seen" = "websocket" ] || { echo "FAIL $path: the Web Gateway saw Upgrade '$seen', expected 'websocket'"; FAILED=1; continue; } ;;
      *) [ -z "$seen" ] || { echo "FAIL $path: the Web Gateway saw Upgrade '$seen', expected none"; FAILED=1; continue; } ;;
    esac
    echo "ok   Upgrade on $path ('$seen')"
  done
}

# The web interface and its API pass
expect 302 GET /
expect 302 GET /advent-desk
expect 302 GET /advent-desk/
expect 200 GET /advent-desk/index.html
expect 200 GET /advent-desk/swagger.html
# The documentation the API builds from its routes, and the page that opens it
expect 200 GET /advent-desk/docs/index.html
expect 200 GET /api/advent-desk/v1/docs
expect 200 GET /api/advent-desk/v1/openapi.json
expect 200 GET /api/advent-desk/v1/openapi.yaml
expect 200 GET /advent-desk/assets/index-B1a2c3.min.js
expect 200 GET "/api/advent-desk/v1/lots/next?item=PART003"
expect 200 POST /api/advent-desk/v1/writeoff
expect 404 GET /api/advent-desk
# The door of the suppliers, where a supplier answers a question of the desk. It asks
# for no account (the token of the question opens it), and neither does the proxy
expect 200 GET /api/advent-desk/supplier/v1/reply/0123456789abcdef0123456789abcdef01234567
expect 200 POST /api/advent-desk/supplier/v1/reply/0123456789abcdef0123456789abcdef01234567
# What the sign-in screen asks before a sign-in: whether the account of the server
# is a public one. No account there either
expect 200 GET /api/advent-desk/public/v1/welcome

# The WebSocket of the events: its two classes, and no other class of IRIS.
# The sign-in page passes with Authorization and the socket with a cookie; without,
# the proxy answers 401 itself. No other spelling of the two passes at all, and no
# class with something after its name, which IRIS would serve as the class.
expect 401 GET /advent-desk/AdventDesk.Events.Session.cls
expect 401 GET /advent-desk/AdventDesk.Events.Session.cls -b "session=test"
expect 200 GET /advent-desk/AdventDesk.Events.Session.cls -u test:test
expect 404 POST /advent-desk/AdventDesk.Events.Session.cls -u test:test
expect 401 GET "/advent-desk/AdventDesk.Events.Socket.cls?after=42"
expect 401 GET "/advent-desk/AdventDesk.Events.Socket.cls?after=42" -u test:test
expect 200 GET "/advent-desk/AdventDesk.Events.Socket.cls?after=42" -b "session=test"
expect 404 GET /advent-desk/adventdesk.events.session.cls
expect 404 GET /advent-desk/adventdesk.events.session.cls -u test:test
expect 404 GET /advent-desk/adventdesk.events.socket.cls
expect 404 GET /advent-desk/adventdesk.events.socket.cls -b "session=test"
expect 404 GET /advent-desk/AdventDesk.Events.Session.CLS -u test:test
expect 404 GET /advent-desk/AdventDesk.Events.Session.cls/
expect 404 GET /advent-desk/AdventDesk.Events.Session.cls/ -u test:test
expect 404 GET /advent-desk/AdventDesk.Events.Session.cls/x -u test:test
expect 404 GET /advent-desk/AdventDesk.Events.Session.cls%20
expect 404 GET /advent-desk/AdventDesk.Events.Socket.cls/ -b "session=test"
expect 404 GET /advent-desk/%25CSP.Broker.cls/
expect 404 GET /advent-desk/menu.csp/x
expect 200 GET /advent-desk/assets/index-B1a2c3.min.css
expect 404 GET /advent-desk/AdventDesk.Events.Log.cls
expect 404 GET /advent-desk/AdventDesk.API.Dispatch.cls
expect 404 GET "/advent-desk/%25CSP.Portal.Home.zen"
expect 404 GET /advent-desk/%25CSP.Broker.cls
expect 404 GET /advent-desk/assets/x.CLS
expect 404 GET /advent-desk/menu.csp
upgrade

# The mailbox of the alerts by e-mail. The proxy asks the API of the desk who is
# there, with the Authorization of the request: the account of the desk reads the
# mailbox and nobody else does. This 401 does come with WWW-Authenticate, once,
# because the mailbox has no sign-in screen of its own and the browser has to ask.
# What passes reaches the mailbox with its path and without the Authorization.
# mailbox <status> <method> <path as sent> [more curl arguments]
mailbox() {
  local want="$1" method="$2" path="$3" got answer body asks
  shift 3
  answer="$(curl -s -i --noproxy '*' --path-as-is -X "$method" "$@" -w $'\n%{http_code}' "http://127.0.0.1:$PORT$path")"
  got="${answer##*$'\n'}"
  answer="${answer%$'\n'*}"
  body="${answer##*$'\n'}"
  if [ "$got" != "$want" ]; then
    echo "FAIL $method $path: status $got, expected $want"; FAILED=1; return
  fi
  if [ "$want" = "200" ] && [ "$body" != "MAILBOX $method $path" ]; then
    echo "FAIL $method $path: the mailbox saw '$body'"; FAILED=1; return
  fi
  asks="$(printf '%s' "$answer" | grep -ci '^WWW-Authenticate: Basic realm="The mailbox')"
  if [ "$want" = "401" ] && { [ "$asks" != "1" ] || [ "$(printf '%s' "$answer" | grep -ci '^WWW-Authenticate:')" != "1" ]; }; then
    echo "FAIL $method $path: the 401 has to ask the browser for the account, once"; FAILED=1; return
  fi
  if [ "$want" != "401" ] && grep -qi '^WWW-Authenticate:' <<<"$answer"; then
    echo "FAIL $method $path: a $got with WWW-Authenticate"; FAILED=1; return
  fi
  echo "ok   $method $path${1:+ $*} ($got)"
}
mailbox 302 GET /mailbox
mailbox 401 GET /mailbox/
mailbox 401 GET /mailbox/ -u test:wrong
mailbox 401 GET /mailbox/ -b "session=test"
mailbox 401 GET "/mailbox/api/v1/messages?limit=50"
mailbox 401 GET /mailbox/dist/app.js
mailbox 401 GET /mailbox/api/events
mailbox 200 GET /mailbox/ -u test:test
mailbox 200 GET "/mailbox/api/v1/messages?limit=50" -u test:test
mailbox 200 GET /mailbox/api/v1/message/0V6n6UGl8szBPeHHzkm49I -u test:test
mailbox 200 GET /mailbox/view/0V6n6UGl8szBPeHHzkm49I -u test:test
mailbox 200 GET /mailbox/dist/app.js -u test:test
mailbox 200 GET /mailbox/api/events -u test:test
# Read only: nothing is deleted, marked or sent, with the account or without
mailbox 404 DELETE /mailbox/api/v1/messages -u test:test
mailbox 404 DELETE /mailbox/api/v1/messages
mailbox 404 PUT /mailbox/api/v1/messages -u test:test
mailbox 404 PUT /mailbox/api/v1/tags -u test:test
mailbox 404 POST /mailbox/api/v1/send -u test:test
mailbox 404 POST /mailbox/api/v1/message/0V6n6UGl8szBPeHHzkm49I/release -u test:test
mailbox 404 POST /mailbox/api/events -u test:test
# The mailbox fetches nothing from the internet for a visitor
mailbox 404 GET "/mailbox/proxy?data=eA==" -u test:test
mailbox 404 GET /mailbox/api/v1/message/0V6n6UGl8szBPeHHzkm49I/link-check -u test:test
# The question to the desk is the proxy's own: no visitor asks it, and nothing
# next to the mailbox is the mailbox
mailbox 404 GET /mailbox-account
mailbox 404 GET /mailbox-account -u test:test
mailbox 404 GET /mailboxes/ -u test:test
mailbox 404 GET /Mailbox/ -u test:test
mailbox 400 GET /mailbox/../csp/sys/UtilHome.csp -u test:test
mailbox 400 GET /mailbox/..%2fapi/advent-desk/v1/meta -u test:test
# Its WebSocket announces new mail: Upgrade passes for it, with the account
for path in "/mailbox/api/events" "/mailbox/api/v1/messages"; do
  seen="$(curl -s --noproxy '*' --http1.1 -u test:test -H "Connection: Upgrade" -H "Upgrade: websocket" -D - -o /dev/null "http://127.0.0.1:$PORT$path" | tr -d '\r' | sed -n 's/^X-Seen-Upgrade: //p')"
  case "$path" in
    */events) [ "$seen" = "websocket" ] || { echo "FAIL $path: the mailbox saw Upgrade '$seen', expected 'websocket'"; FAILED=1; continue; } ;;
    *) [ -z "$seen" ] || { echo "FAIL $path: the mailbox saw Upgrade '$seen', expected none"; FAILED=1; continue; } ;;
  esac
  echo "ok   Upgrade on $path ('$seen')"
done

# The truck map loads the Maps JavaScript API of Google from the page and shows a
# key that is restricted to the address of the site. The proxy adds nothing that
# would stop either: no Content-Security-Policy (it would have to name the hosts
# of Google) and no Referrer-Policy (Google has to see where the page is from).
for path in /advent-desk/index.html /advent-desk/assets/index-B1a2c3.min.js; do
  added="$(curl -s --noproxy '*' -D - -o /dev/null "http://127.0.0.1:$PORT$path" | tr -d '\r' | grep -i -E '^(Content-Security-Policy|Content-Security-Policy-Report-Only|Referrer-Policy):' || true)"
  if [ -n "$added" ]; then
    echo "FAIL $path: the proxy adds '$added': see that the map on Google Maps still loads, then change this check"; FAILED=1
  else
    echo "ok   $path: no Content-Security-Policy and no Referrer-Policy from the proxy"
  fi
done

# SCO Business KPIs can be read, not changed
expect 200 GET /api/SC/scbi/v1/kpi/definitions
expect 200 GET /api/SC/scbi/v1/kpi/definitions/SupplierOnTimeDelivery
expect 200 GET "/api/SC/scbi/v1/kpi/values/SupplierOnTimeDelivery?expandDimension=supplier"
expect 404 GET /api/SC/scbi/v1/kpi/values
expect 404 POST /api/SC/scbi/v1/kpi/definitions
expect 404 PUT /api/SC/scbi/v1/kpi/definitions/SupplierOnTimeDelivery
expect 404 DELETE /api/SC/scbi/v1/kpi/definitions/SupplierOnTimeDelivery

# Nothing else of IRIS and SCO is there
expect 404 GET /csp/sys/UtilHome.csp
expect 404 GET "/csp/sys/%25CSP.Portal.Home.zen"
expect 404 GET /csp/sc/
expect 404 GET /api/SC/scdata/v1/products
expect 404 POST /api/SC/scdata/v1/products
expect 404 GET /api/SC/scbi/v1/issues
expect 404 GET /api/SC/scmodel/v1/objects
expect 404 GET /api/deepsee/v3/SC/Info/Cubes
expect 404 GET /api/atelier/
expect 404 GET /api/mgmnt/v2/
expect 404 GET /api/monitor/metrics
expect 404 GET //csp/sys/UtilHome.csp

# No way around the list through the path
expect 400 GET /advent-desk/../csp/sys/UtilHome.csp
expect 400 GET /advent-desk//../csp/sys/UtilHome.csp
expect 400 GET /advent-desk/%2e%2e/csp/sys/UtilHome.csp
expect 400 GET /advent-desk/%2E%2E%2Fcsp/sys/UtilHome.csp
expect 400 GET /advent-desk/..%2fcsp/sys/UtilHome.csp
expect 400 GET '/advent-desk/..\csp/sys/UtilHome.csp'
expect 400 GET /api/advent-desk/v1/..%5c..%5ccsp/sys/UtilHome.csp

if [ "$FAILED" = "0" ]; then echo "PROXY_TEST=OK"; else echo "PROXY_TEST=FAILED"; docker logs --tail 20 "$NET-proxy"; exit 1; fi
