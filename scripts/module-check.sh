#!/usr/bin/env bash
# module.xml names the packages of src/AdventDesk one by one (the comment there says
# why), so a new package, or a new class directly under AdventDesk or in AdventDesk.BI,
# has to be added to it by hand. This compares the two lists:
#   scripts/module-check.sh
# It also compares the account that the repository publishes in its three places
# (see below). Prints MODULE_CHECK=OK. Needs nothing but a shell.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

expected() {
  for entry in src/AdventDesk/*; do
    name="$(basename "$entry")"
    if [ -f "$entry" ]; then
      echo "AdventDesk.${name%.cls}.CLS"
    elif [ "$name" = "BI" ]; then
      for file in "$entry"/*.cls; do echo "AdventDesk.BI.$(basename "${file%.cls}").CLS"; done
    else
      echo "AdventDesk.$name.PKG"
    fi
  done | sort
}
listed() { grep -o '<Resource Name="[^"]*"' module.xml | sed 's/.*"\(.*\)"/\1/' | sort; }

MISSING="$(comm -23 <(expected) <(listed))"
EXTRA="$(comm -13 <(expected) <(listed))"
[ -z "$MISSING" ] || echo "FAIL in src/ and not in module.xml: $(echo $MISSING)"
[ -z "$EXTRA" ] || echo "FAIL in module.xml and not in src/: $(echo $EXTRA)"

# The account the sign-in screen shows without being told to (AdventDesk.API.Public,
# GET /welcome) is the published one and no other: the two parameters of the class
# have to be the defaults of .env.example, and so do the defaults of docker-compose.yml.
ACCOUNT=""
for pair in ADVENT_DESK_USER:DEMOUSER ADVENT_DESK_PASSWORD:DEMOPASSWORD; do
  variable="${pair%%:*}"; parameter="${pair#*:}"
  published="$(sed -n "s/^$variable=//p" .env.example)"
  if [ -z "$published" ]; then echo "FAIL .env.example has no $variable"; ACCOUNT=1; continue; fi
  if [ "$(sed -n "s/^Parameter $parameter = \"\(.*\)\";\$/\1/p" src/AdventDesk/API/Public.cls)" != "$published" ]; then
    echo "FAIL $parameter of AdventDesk.API.Public is not $variable of .env.example"; ACCOUNT=1
  fi
  if [ "$(sed -n "s/^ *$variable: \${$variable:-\(.*\)}\$/\1/p" docker-compose.yml)" != "$published" ]; then
    echo "FAIL the default of $variable in docker-compose.yml is not the one of .env.example"; ACCOUNT=1
  fi
done
if [ -n "$MISSING$EXTRA$ACCOUNT" ]; then echo "MODULE_CHECK=FAILED"; exit 1; fi
echo "MODULE_CHECK=OK"
