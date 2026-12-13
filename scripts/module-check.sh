#!/usr/bin/env bash
# module.xml names the packages of src/AdventDesk one by one (the comment there says
# why), so a new package, or a new class directly under AdventDesk or in AdventDesk.BI,
# has to be added to it by hand. This compares the two lists:
#   scripts/module-check.sh
# Prints MODULE_CHECK=OK. Needs nothing but a shell.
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
if [ -n "$MISSING$EXTRA" ]; then echo "MODULE_CHECK=FAILED"; exit 1; fi
echo "MODULE_CHECK=OK"
