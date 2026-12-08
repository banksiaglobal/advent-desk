#!/usr/bin/env bash
# What the Superset container runs: it brings its own database up to date, makes
# sure of the administrator, loads the Advent Desk dashboard the first time, and
# then serves. Safe to run again: once the dashboard is in, it is kept as somebody
# left it.
set -euo pipefail

: "${SUPERSET_SECRET_KEY:?is not set}"
: "${SUPERSET_ADMIN_PASSWORD:?is not set}"
: "${ADVENT_DESK_BI_PASSWORD:?is not set}"
ADMIN="${SUPERSET_ADMIN_USER:-admin}"
URI="iris://${ADVENT_DESK_BI_USER:-advent_bi}:${ADVENT_DESK_BI_PASSWORD}@${ADVENT_DESK_BI_HOST:-host.docker.internal}:${ADVENT_DESK_BI_PORT:-1972}/SC"
DATABASE="Advent Desk (IRIS)"
SOURCE=/app/advent-desk/dashboard
LOADED="$SUPERSET_HOME/advent-desk-dashboard.loaded"

echo "== Superset: its own database"
superset db upgrade

echo "== Superset: administrator and roles"
superset fab create-admin --username "$ADMIN" --firstname Advent --lastname Desk \
  --email "$ADMIN@advent-desk.invalid" --password "$SUPERSET_ADMIN_PASSWORD" >/dev/null
# The password of the .env file wins over the one of an earlier start
superset fab reset-password --username "$ADMIN" --password "$SUPERSET_ADMIN_PASSWORD" >/dev/null
superset init

if [ ! -f "$LOADED" ]; then
  echo "== Superset: the Advent Desk dashboard"
  # The export in the repository has no password in it. The archive Superset
  # imports gets the address of IRIS with the password of this installation.
  ARCHIVE="$(mktemp -d)/advent-desk.zip"
  ADVENT_DESK_BI_URI="$URI" python - "$SOURCE" "$ARCHIVE" <<'PYTHON'
import os, pathlib, re, sys, zipfile

source, archive = pathlib.Path(sys.argv[1]), sys.argv[2]
with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as bundle:
    for path in sorted(source.rglob("*.yaml")):
        text = path.read_text(encoding="utf-8")
        if path.parent.name == "databases":
            text = re.sub(r"(?m)^sqlalchemy_uri:.*$",
                          lambda _: "sqlalchemy_uri: " + os.environ["ADVENT_DESK_BI_URI"], text)
        bundle.writestr(str(pathlib.Path("advent-desk") / path.relative_to(source)), text)
PYTHON
  superset import-dashboards --path "$ARCHIVE" --username "$ADMIN"
  rm -f "$ARCHIVE"
  date -u +%Y-%m-%dT%H:%M:%SZ > "$LOADED"
fi

# The address and the password of IRIS may have changed since the dashboard came in
superset set-database-uri --database_name "$DATABASE" --uri "$URI" >/dev/null

echo "== Superset: serving on port ${SUPERSET_PORT:-8088}"
exec /app/docker/entrypoints/run-server.sh
