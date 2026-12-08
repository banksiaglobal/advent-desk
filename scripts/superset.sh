#!/usr/bin/env bash
# Starts Apache Superset next to the running stack, with a dashboard over the
# SQL views of Advent Desk (the schema AdventDesk_BI). Superset reads IRIS with
# an account of its own that may read those views and nothing else.
#   scripts/superset.sh           start Superset; the first time it loads the dashboard
#   scripts/superset.sh --down    stop Superset (its saved data and the IRIS account stay)
#   scripts/superset.sh --remove  stop it, delete its saved data and the IRIS account
# The dashboard is loaded once, and what somebody changes in Superset stays. To get
# the dashboard of the repository back: --remove, and start again.
# Superset listens on http://localhost:8088 (SUPERSET_PORT), on this machine only.
# The passwords are made the first time and kept in superset/.env, which is not
# committed: the administrator of Superset, and the account of IRIS it reads with.
# Superset takes about half a gigabyte of memory on top of the stack.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$ROOT/superset"
SETTINGS="$DIR/.env"
MODE="${1:-}"

# The same rule as the smoke test: a setting given on the command line wins over the file
for file in "$ROOT/.env" "$ROOT/.env.example"; do
  [ -f "$file" ] || continue
  while IFS='=' read -r key value; do
    case "$key" in ''|\#*|*[!A-Za-z0-9_]*) continue ;; esac
    [ -n "${!key+x}" ] || export "$key=$value"
  done < "$file"
  break
done
URL="http://localhost:${SUPERSET_PORT:-8088}"

command -v docker >/dev/null || { echo "Docker is required."; exit 1; }

compose() { docker compose --project-directory "$DIR" -f "$DIR/docker-compose.yml" "$@"; }
# The account of IRIS is made and removed by the class that owns the views
reader() {
  (cd "$ROOT" && docker compose exec -T -e ADVENT_DESK_BI_USER -e ADVENT_DESK_BI_PASSWORD sco \
    iris session IRIS -U SC "##class(AdventDesk.BI.Views).Reader(\"$1\")")
}
setting() { sed -n "s/^$1=//p" "$SETTINGS" 2>/dev/null | head -1; }
secret() { LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c "$1"; }

case "$MODE" in
  --down)
    [ -f "$SETTINGS" ] && compose down
    exit 0 ;;
  --remove)
    if [ -f "$SETTINGS" ]; then
      export ADVENT_DESK_BI_USER="$(setting ADVENT_DESK_BI_USER)" ADVENT_DESK_BI_PASSWORD=""
      compose down --volumes
      reader disable || echo "The stack is not running: the IRIS account ${ADVENT_DESK_BI_USER} was left where it is."
      rm -f "$SETTINGS"
    fi
    exit 0 ;;
  '') ;;
  *) echo "Unknown option $MODE. See the head of $0."; exit 1 ;;
esac

if [ ! -f "$SETTINGS" ]; then
  umask 077
  cat > "$SETTINGS" <<SETTINGS
# Written by scripts/superset.sh. Not committed.
SUPERSET_SECRET_KEY=$(secret 48)
SUPERSET_ADMIN_USER=admin
SUPERSET_ADMIN_PASSWORD=$(secret 20)
ADVENT_DESK_BI_USER=${ADVENT_DESK_BI_USER:-advent_bi}
ADVENT_DESK_BI_PASSWORD=Bi1$(secret 24)
SETTINGS
fi
export ADVENT_DESK_BI_USER="$(setting ADVENT_DESK_BI_USER)" ADVENT_DESK_BI_PASSWORD="$(setting ADVENT_DESK_BI_PASSWORD)"

echo "== The account Superset reads IRIS with"
ANSWER="$(reader enable)" || { echo "The stack does not answer. Is it up (docker compose up -d)?"; exit 1; }
echo "$ANSWER" | grep -q "may read the views" || { echo "$ANSWER" | grep -v '^$'; exit 1; }
echo "${ADVENT_DESK_BI_USER} may read the views of AdventDesk_BI and nothing else."

echo "== Starting Superset (the first start takes a few minutes)"
compose up -d --build --force-recreate

for attempt in $(seq 1 120); do
  [ "$(curl -s -o /dev/null -w '%{http_code}' "$URL/health")" = "200" ] && break
  [ -n "$(compose ps --status running -q superset)" ] || break
  sleep 3
done
if [ "$(curl -s -o /dev/null -w '%{http_code}' "$URL/health")" != "200" ]; then
  echo "Superset did not start. Its last lines:"
  compose logs --tail 40 superset
  exit 1
fi

echo "Superset: $URL/superset/dashboard/advent-desk/"
echo "Sign in as $(setting SUPERSET_ADMIN_USER); the password is SUPERSET_ADMIN_PASSWORD in superset/.env"
