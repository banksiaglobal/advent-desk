#!/usr/bin/env bash
# Starts SCO Workbench next to the running stack and loads the Advent Desk
# dashboard into it. Workbench is the contest's own tool for cubes, KPIs,
# dashboards and issues; it is built from its public source the first time.
#   scripts/workbench.sh            start Workbench; load the dashboard if Workbench has none
#   scripts/workbench.sh --replace  also replace a dashboard that is already there
#   scripts/workbench.sh --down     stop Workbench (its saved data stays)
# Workbench talks to SCO with the application account (ADVENT_DESK_USER /
# ADVENT_DESK_PASSWORD from the environment, .env or .env.example) and listens
# on http://localhost:3000. That account can look at everything and build
# dashboards. To change cubes or processes from Workbench give it an account with
# more rights: WORKBENCH_SCO_USER and WORKBENCH_SCO_PASSWORD.
# The first run builds the Workbench image, and the build is heavy on memory: on a
# Docker machine with 3 GB it left IRIS without memory and SCO had to be restarted.
# With little memory, stop the SCO container while the image builds.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="https://github.com/intersystems-community/sco-workbench.git"
# Release 1.1.0. The dashboard file follows the tile format of this release.
COMMIT="2e003fbb2f98327d1b5c00f7d922e74fb4e9c4a8"
DIR="$ROOT/.cache/sco-workbench"
DASHBOARD="$ROOT/workbench/dashboard.json"
URL="http://localhost:3000"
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

compose() { docker compose -p advent-desk-workbench --project-directory "$DIR" -f "$DIR/docker-compose.yml" "$@"; }

if [ "$MODE" = "--down" ]; then
  [ -d "$DIR" ] && compose down
  exit 0
fi

command -v docker >/dev/null || { echo "Docker is required."; exit 1; }
command -v git >/dev/null || { echo "git is required."; exit 1; }
[ -n "${ADVENT_DESK_PASSWORD:-}" ] || { echo "ADVENT_DESK_PASSWORD is not set (see .env.example)."; exit 1; }

if [ ! -d "$DIR/.git" ]; then
  echo "== Getting SCO Workbench"
  git clone --quiet "$REPO" "$DIR"
fi
if [ "$(git -C "$DIR" rev-parse HEAD)" != "$COMMIT" ]; then
  git -C "$DIR" fetch --quiet origin
  git -C "$DIR" checkout --quiet "$COMMIT"
fi

# Workbench settings. No AI provider: dashboards, cubes and KPIs work without one.
umask 077
cat > "$DIR/.env" <<SETTINGS
SCO_HOST=host.docker.internal
SCO_WEB_PORT=${WEB_PORT:-52773}
SCO_SUPERSERVER_PORT=${SCO_SUPERSERVER_PORT:-1972}
SCO_NAMESPACE=SC
SCO_USER=${WORKBENCH_SCO_USER:-${ADVENT_DESK_USER:-sam}}
SCO_PASSWORD=${WORKBENCH_SCO_PASSWORD:-${ADVENT_DESK_PASSWORD}}
SETTINGS

echo "== Starting SCO Workbench (the first build takes a few minutes)"
compose up -d --build

for attempt in $(seq 1 60); do
  [ "$(curl -s -o /dev/null -w '%{http_code}' "$URL/config.json")" = "200" ] && break
  sleep 2
done
# Workbench hands its API token to whoever opens it on this machine
TOKEN="$(curl -s "$URL/config.json" | sed -n 's/.*"apiToken":"\([^"]*\)".*/\1/p')"
[ -n "$TOKEN" ] || { echo "Workbench did not start: $URL/config.json has no answer."; compose logs --tail 30; exit 1; }

# Workbench keeps one dashboard. Ours goes in when there is none, or when asked to.
TILES="$(curl -s -H "Authorization: Bearer $TOKEN" "$URL/api/dashboard/layout" | grep -o '"id":' | wc -l | tr -d ' ')"
if [ "$TILES" != "0" ] && [ "$MODE" != "--replace" ]; then
  echo "Workbench already has a dashboard with $TILES tile(s). It was left as it is."
  echo "To replace it with the Advent Desk dashboard: scripts/workbench.sh --replace"
else
  STATUS="$(curl -s -o /dev/null -w '%{http_code}' -X PUT -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' --data-binary "@$DASHBOARD" "$URL/api/dashboard/layout")"
  [ "$STATUS" = "200" ] || { echo "Workbench refused the dashboard (status $STATUS)."; exit 1; }
  echo "Advent Desk dashboard loaded."
fi

# Workbench shows its setup page instead of the dashboard when SCO does not answer its check
if curl -s -H "Authorization: Bearer $TOKEN" "$URL/api/preflight" | grep -q '"ok":true'; then
  echo "SCO Workbench: $URL"
else
  echo "SCO Workbench is running at $URL, but its check of SCO did not pass:"
  curl -s -H "Authorization: Bearer $TOKEN" "$URL/api/preflight"; echo
  echo "Is the stack up (docker compose up -d) and installed (scripts/iris-init.sh ran)?"
  exit 1
fi
