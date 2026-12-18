#!/usr/bin/env bash
# Installs or updates the online demo on its server. The deploy workflow
# (.github/workflows/deploy.yml) unpacks a release of the repository on the server and
# runs this script from it, as root, through AWS Systems Manager:
#
#   STACK=advent-desk-demo AWS_REGION=us-east-1 server-deploy.sh /opt/advent-desk-release
#
# Safe to run again and again. On an empty server it installs Docker first.
#   1. Docker, the compose plugin, swap
#   2. copy the release into /opt/advent-desk (the data of the stack stays where it is)
#   3. write .env: the demo compose file, the application account, the key of the AI
#      summary, the Telegram channel and the mailbox of the alerts, the keys of the
#      truck map
#   4. docker compose up, wait until Advent Desk is installed
#   5. smoke test on the server, then check what the public proxy passes and that
#      an e-mail of the desk arrives in the mailbox
#
# Settings, all from the environment:
#   STACK       name of the CloudFormation stack, the prefix of the settings in Parameter Store
#   AWS_REGION  region of the stack
#   APP_USER    application account (default: the one of .env.example)
#   RESET=true  wipe the data and install from scratch
#   REF         commit that is being deployed, for the log
#   PUBLIC_URL  where the web interface of the demo is, for the links in a message
#               (default: the address of the stack itself, as without this script)
set -euo pipefail

RELEASE_DIR="${1:?usage: server-deploy.sh <directory of the unpacked release>}"
STACK="${STACK:?STACK is not set}"
export AWS_REGION="${AWS_REGION:?AWS_REGION is not set}"
export AWS_DEFAULT_REGION="$AWS_REGION"
APP_USER="${APP_USER:-}"
RESET="${RESET:-false}"
REF="${REF:-unknown}"
PUBLIC_URL="${PUBLIC_URL:-}"

APP_DIR=/opt/advent-desk
LOG=/var/log/advent-desk-deploy.log
# The last release of the v2 line: it works with the Docker of Amazon Linux 2023 and
# knows the !override tag of docker-compose.demo.yml
COMPOSE_VERSION=v2.40.3
SWAP_GB=4

# The answer of Systems Manager is cut at 24,000 characters: steps go to the output,
# the noise of the tools goes to the log on the server.
: >"$LOG"
step() { echo "== $*" | tee -a "$LOG"; }
fail() {
  echo "DEPLOY FAILED: $*" | tee -a "$LOG"
  echo "-- last lines of $LOG"
  tail -n 40 "$LOG"
  exit 1
}
trap 'fail "line $LINENO"' ERR

[ -f "$RELEASE_DIR/docker-compose.yml" ] || fail "$RELEASE_DIR is not a release of advent-desk"
step "deploying $REF"

# ------------------------------------------------------------ 1. the server
if ! command -v docker >/dev/null || ! command -v rsync >/dev/null; then
  step "installing Docker"
  dnf install -y -q docker rsync >>"$LOG" 2>&1
fi
if [ ! -f /etc/docker/daemon.json ]; then
  # Container logs would otherwise grow for as long as the demo is up
  mkdir -p /etc/docker
  echo '{ "log-driver": "json-file", "log-opts": { "max-size": "20m", "max-file": "3" } }' >/etc/docker/daemon.json
  systemctl restart docker >>"$LOG" 2>&1 || true
fi
systemctl enable --now docker >>"$LOG" 2>&1

if ! docker compose version 2>/dev/null | grep -q "${COMPOSE_VERSION#v}"; then
  step "installing docker compose $COMPOSE_VERSION"
  mkdir -p /usr/local/lib/docker/cli-plugins
  curl -fsSL --retry 3 -o /usr/local/lib/docker/cli-plugins/docker-compose.part \
    "https://github.com/docker/compose/releases/download/${COMPOSE_VERSION}/docker-compose-linux-$(uname -m)"
  chmod +x /usr/local/lib/docker/cli-plugins/docker-compose.part
  mv /usr/local/lib/docker/cli-plugins/docker-compose.part /usr/local/lib/docker/cli-plugins/docker-compose
  docker compose version >>"$LOG" 2>&1
fi

if [ "$(swapon --noheadings | wc -l)" = "0" ]; then
  # Room for the peaks: building the cubes, building SCO Workbench
  step "adding ${SWAP_GB} GB of swap"
  if [ ! -f /swapfile ]; then
    dd if=/dev/zero of=/swapfile bs=1M count=$((SWAP_GB * 1024)) status=none
    chmod 600 /swapfile
    mkswap /swapfile >>"$LOG"
  fi
  swapon /swapfile
  grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >>/etc/fstab
fi

# ------------------------------------------------------------ 2. the release
# Whether the proxies have to read their configuration again
# (on an empty server the files are not there yet)
config_sum() {
  { cat "$APP_DIR"/webgateway/CSP.conf "$APP_DIR"/webgateway/CSP.ini "$APP_DIR"/deploy/aws/nginx.conf 2>/dev/null || true; } | sha256sum
}
config_before="$(config_sum)"

step "copying the release to $APP_DIR"
mkdir -p "$APP_DIR"
# Everything that is not in the release goes, apart from what the stack writes itself
rsync -a --delete \
  --exclude=/.env \
  --exclude=/frontend/dist/ \
  --exclude=/webgateway/durable/ \
  --exclude='/webgateway/*.log' \
  --exclude=/.cache/ \
  "$RELEASE_DIR"/ "$APP_DIR"/ >>"$LOG" 2>&1
cd "$APP_DIR"

# ------------------------------------------------------------ 3. settings
# The account of .env.example unless the deploy workflow was given another one.
# The password is not in the command that started this script: the workflow stores
# it in Parameter Store and the server reads it with its own role.
default_of() { sed -n "s/^$1=//p" .env.example | head -n 1; }
[ -n "$APP_USER" ] || APP_USER="$(default_of ADVENT_DESK_USER)"
if APP_PASSWORD="$(aws ssm get-parameter --name "/$STACK/app-password" --with-decryption \
    --query Parameter.Value --output text 2>>"$LOG")"; then
  step "application account $APP_USER, password from Parameter Store"
elif grep -q ParameterNotFound "$LOG"; then
  APP_PASSWORD="$(default_of ADVENT_DESK_PASSWORD)"
  step "application account $APP_USER, password of .env.example"
else
  fail "cannot read /$STACK/app-password from Parameter Store"
fi
case "$APP_USER$APP_PASSWORD" in
  *[!A-Za-z0-9._-]*) fail "the account name and the password may hold letters, digits, dot, dash and underscore only" ;;
esac
[ -n "$APP_PASSWORD" ] || fail "the password is empty"

# The key of the AI summary is optional and travels the same way. The workflow
# stores "none" when the GitHub secret ANTHROPIC_API_KEY is not set: the summary is
# then written from a template.
AI_KEY="$(aws ssm get-parameter --name "/$STACK/anthropic-api-key" --with-decryption \
    --query Parameter.Value --output text 2>>"$LOG" || true)"
case "$AI_KEY" in
  "" | none) AI_KEY="" && step "AI summary: no Anthropic API key, written from a template" ;;
  *[!A-Za-z0-9._-]*) fail "the Anthropic API key holds characters such a key does not have" ;;
  *) step "AI summary: Anthropic API key from Parameter Store" ;;
esac

# The Telegram channel of the alerts is optional and travels the same way: the
# token of the bot and the chat it writes to. "none", or no parameter at all (a
# deploy before the workflow stored one), leaves the channel off. The token goes
# into .env and nowhere else: no step names it and no log holds it.
TG_TOKEN="$(aws ssm get-parameter --name "/$STACK/telegram-token" --with-decryption \
    --query Parameter.Value --output text 2>>"$LOG" || true)"
TG_CHAT="$(aws ssm get-parameter --name "/$STACK/telegram-chat" \
    --query Parameter.Value --output text 2>>"$LOG" || true)"
[ "$TG_TOKEN" != none ] || TG_TOKEN=""
[ "$TG_CHAT" != none ] || TG_CHAT=""
case "$TG_TOKEN" in
  *[!A-Za-z0-9:_-]*) fail "the token of the Telegram bot holds characters such a token does not have" ;;
esac
case "$TG_CHAT" in
  *[!A-Za-z0-9@_-]*) fail "the Telegram chat is the number of a chat or the name of a channel as @name" ;;
esac
case "$PUBLIC_URL" in
  *[!A-Za-z0-9:/._-]*) fail "PUBLIC_URL is no address" ;;
esac
if [ -n "$TG_TOKEN" ] && [ -n "$TG_CHAT" ]; then
  step "alerts: Telegram chat $TG_CHAT, token of the bot from Parameter Store"
else
  TG_TOKEN=""
  TG_CHAT=""
  step "alerts: no Telegram channel, the token of the bot or the chat is not set"
fi

# The keys of the truck map on Google Maps are optional and travel the same way.
# The server key asks the Routes API for the roads and leaves the server in no
# answer; the browser key is the one the desk hands to its screen. "none", or no
# parameter at all, leaves a key empty: then the ways are arcs, or the screen says
# that the map has no key. Neither key is named in a step or held in a log.
GOOGLE_SERVER_KEY="$(aws ssm get-parameter --name "/$STACK/google-server-key" --with-decryption \
    --query Parameter.Value --output text 2>>"$LOG" || true)"
GOOGLE_BROWSER_KEY="$(aws ssm get-parameter --name "/$STACK/google-browser-key" --with-decryption \
    --query Parameter.Value --output text 2>>"$LOG" || true)"
[ "$GOOGLE_SERVER_KEY" != none ] || GOOGLE_SERVER_KEY=""
[ "$GOOGLE_BROWSER_KEY" != none ] || GOOGLE_BROWSER_KEY=""
case "$GOOGLE_SERVER_KEY$GOOGLE_BROWSER_KEY" in
  *[!A-Za-z0-9_-]*) fail "a key of Google Maps holds characters such a key does not have" ;;
esac
# The desk never hands its server key to a browser: the same key twice is a map
# with roads and no key for the screen
if [ -n "$GOOGLE_SERVER_KEY" ] && [ "$GOOGLE_SERVER_KEY" = "$GOOGLE_BROWSER_KEY" ]; then
  GOOGLE_BROWSER_KEY=""
  step "truck map: the server key and the browser key are the same key, the browser gets none"
fi
step "truck map: $([ -n "$GOOGLE_SERVER_KEY" ] && echo "roads from the Routes API" || echo "arcs, no server key"), $([ -n "$GOOGLE_BROWSER_KEY" ] && echo "a key for the map in the browser" || echo "no key for the map in the browser")"

umask 077
cat >.env <<SETTINGS
# Written by deploy/aws/server-deploy.sh on every deploy. Do not edit: change the
# GitHub variables DEMO_USER and ADVENT_DESK_TELEGRAM_CHAT_ID or the secrets
# DEMO_PASSWORD, ANTHROPIC_API_KEY, ADVENT_DESK_TELEGRAM_TOKEN,
# BACKEND_GOOGLE_MAPS_API_KEY and FRONTEND_GOOGLE_MAPS_API_KEY and deploy again.
COMPOSE_FILE=docker-compose.yml:deploy/aws/docker-compose.demo.yml
ADVENT_DESK_USER=$APP_USER
ADVENT_DESK_PASSWORD=$APP_PASSWORD
ANTHROPIC_API_KEY=$AI_KEY
# The alerts of the demo go to a Telegram chat when both values are set; empty,
# the channel is off. The account of the demo is public, so the demo keeps its
# channels: no visitor switches one off (README, "Telegram").
ADVENT_DESK_TELEGRAM_TOKEN=$TG_TOKEN
ADVENT_DESK_TELEGRAM_CHAT_ID=$TG_CHAT
ADVENT_DESK_ALERTS_LOCKED=1
# The alerts by e-mail go to a mailbox of the demo itself: the Mailpit of the
# Compose profile mail, which takes every message and delivers none. It is read
# at /mailbox/ of the demo with the account above (deploy/aws/nginx.conf). The
# recipient is the warehouse manager of the README; no such address exists.
COMPOSE_PROFILES=mail
ADVENT_DESK_SMTP_HOST=mailpit
ADVENT_DESK_SMTP_PORT=1025
ADVENT_DESK_ALERT_TO=sam@crunchco.example
# Where the links in a message lead. Empty: the address of the stack itself
ADVENT_DESK_PUBLIC_URL=$PUBLIC_URL
# The demo has no suppliers: a SIMULATOR answers the questions of the desk in
# their place. It does nothing until "The supplier answers himself" is in the
# release (the variable is unknown to the stack before that).
ADVENT_DESK_SUPPLIER_SIMULATOR=1
# The truck map on Google Maps: the first key stays on the server (roads from the
# Routes API), the second goes to the browser (Maps JavaScript API). Empty: arcs,
# and a screen that says the map has no key.
BACKEND_GOOGLE_MAPS_API_KEY=$GOOGLE_SERVER_KEY
FRONTEND_GOOGLE_MAPS_API_KEY=$GOOGLE_BROWSER_KEY
SETTINGS
umask 022

# ------------------------------------------------------------ 4. the stack
if [ "$RESET" = "true" ]; then
  step "RESET: removing the stack and its data"
  docker compose down --volumes --remove-orphans >>"$LOG" 2>&1
fi

# iris-init.sh runs when the SCO container starts. A container that is already
# running and stays as it is has to be told about the new classes by hand.
sco_before="$(docker compose ps -q sco 2>/dev/null || true)"
sco_was_running="false"
if [ -n "$sco_before" ]; then
  sco_was_running="$(docker inspect --format '{{.State.Running}}' "$sco_before" 2>/dev/null || echo false)"
fi

step "docker compose up (the first time it pulls the SCO image, 6.5 GB)"
docker compose up --detach --remove-orphans --quiet-pull >>"$LOG" 2>&1

step "building the web interface"
frontend="$(docker compose ps --all -q frontend)"
frontend_exit="$(docker wait "$frontend")"
if [ "$frontend_exit" != "0" ]; then
  docker compose logs --no-color --tail 40 frontend >>"$LOG" 2>&1
  fail "the web interface did not build (exit code $frontend_exit)"
fi

step "waiting for SCO and the Advent Desk installer"
sco="$(docker compose ps -q sco)"
status="starting"
for _ in $(seq 1 120); do
  status="$(docker inspect --format '{{.State.Health.Status}}' "$sco" 2>/dev/null || echo unknown)"
  [ "$status" = "healthy" ] && break
  sleep 10
done
if [ "$status" != "healthy" ]; then
  docker compose ps >>"$LOG" 2>&1
  docker compose exec -T sco tail -n 40 /durable/advent-desk/install.log >>"$LOG" 2>&1 \
    || docker compose logs --no-color --tail 40 sco >>"$LOG" 2>&1
  fail "SCO is $status after 20 minutes"
fi

if [ "$sco" = "$sco_before" ] && [ "$sco_was_running" = "true" ]; then
  step "loading the new classes into the running SCO"
  if ! docker compose exec -T sco /opt/advent-desk/scripts/iris-init.sh --strict >>"$LOG" 2>&1; then
    fail "iris-init.sh failed"
  fi
fi

if [ "$(config_sum)" != "$config_before" ] && [ -n "$sco_before" ]; then
  step "proxy configuration changed: restarting the Web Gateway and the proxy"
  docker compose restart webgateway proxy >>"$LOG" 2>&1
fi

# ------------------------------------------------------------ 5. checks
step "smoke test on the server"
if ! scripts/smoke-test.sh >>"$LOG" 2>&1; then
  grep -E '^(FAIL|SMOKE_TEST)' "$LOG" || true
  fail "the smoke test failed"
fi
grep -E '^application date' "$LOG" || true

step "what the public proxy passes"
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
expect() {
  local want="$1"; shift
  local got; got="$(code "$@")"
  [ "$got" = "$want" ] || fail "proxy: ${*: -1} answered $got, expected $want"
}
for _ in $(seq 1 15); do
  # the proxy may have been restarted a moment ago
  [ "$(code http://localhost/advent-desk/index.html)" = "200" ] && break
  sleep 2
done
expect 200 http://localhost/advent-desk/index.html
expect 200 -u "$APP_USER:$APP_PASSWORD" http://localhost/api/advent-desk/v1/meta
expect 401 http://localhost/api/advent-desk/v1/meta
expect 404 http://localhost/csp/sys/UtilHome.csp
expect 404 -u "$APP_USER:$APP_PASSWORD" http://localhost/api/SC/scdata/v1/products

step "the mailbox of the alerts"
# It opens for the account of the demo and for nobody else, and takes no orders
expect 401 http://localhost/mailbox/
expect 200 -u "$APP_USER:$APP_PASSWORD" http://localhost/mailbox/
expect 404 -u "$APP_USER:$APP_PASSWORD" -X DELETE http://localhost/mailbox/api/v1/messages
# A test e-mail of the desk arrives in it. A channel sends six test messages in an
# hour and visitors press the same button: when the hour is used up (429) there
# is nothing to look for, and that is no fault of the deploy.
in_mailbox() {
  curl -s -G -u "$APP_USER:$APP_PASSWORD" http://localhost/mailbox/api/v1/search \
    --data-urlencode 'query=subject:"Advent Desk: test message"' | sed -n 's/.*"messages_count":\([0-9]*\).*/\1/p'
}
mail_before="$(in_mailbox)"
mail_test="$(curl -s -u "$APP_USER:$APP_PASSWORD" -X POST -H 'Content-Type: application/json' \
  -d '{"channel":"email"}' -w '\n%{http_code}' http://localhost/api/advent-desk/v1/alerts/test)"
case "${mail_test##*$'\n'}" in
  200)
    case "$mail_test" in
      *'"sent":true'*) ;;
      *) fail "the desk could not send a test e-mail to the mailbox: $(printf '%s' "${mail_test%$'\n'*}" | head -c 300)" ;;
    esac
    mail_after="$mail_before"
    for _ in $(seq 1 10); do
      mail_after="$(in_mailbox)"
      [ "${mail_after:-0}" -gt "${mail_before:-0}" ] && break
      sleep 1
    done
    [ "${mail_after:-0}" -gt "${mail_before:-0}" ] || fail "the desk sent a test e-mail and the mailbox does not have it"
    step "the test e-mail of the desk is in the mailbox ($mail_after of them by now)"
    ;;
  429) step "no test e-mail: the test messages of this hour are used up" ;;
  *) fail "POST /alerts/test answered ${mail_test##*$'\n'}, expected 200" ;;
esac

docker image prune --force >>"$LOG" 2>&1 || true
step "done: Advent Desk $REF is up ($(df -h --output=avail / | tail -n 1 | tr -d ' ') of disk free)"
