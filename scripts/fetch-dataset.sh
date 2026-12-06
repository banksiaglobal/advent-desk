#!/usr/bin/env bash
# Downloads the Holiday Rush contest dataset (CrunchCo snapshot of 2026-12-11)
# into ./dataset. The dataset is not stored in this repository.
#
#   scripts/fetch-dataset.sh            download missing files and verify checksums
#   scripts/fetch-dataset.sh --force    download everything again
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${DATASET_DIR:-$ROOT/dataset}"
SUMS="$ROOT/scripts/dataset.sha256"

# Pinned commit of https://github.com/isc-chlangle/sc-developer-contest-setup.
# AdventDesk.Setup.Dataset (REF and Checksums) has the same commit and checksums.
DATASET_REF="${DATASET_REF:-90f15b90705043aab2cd79092db925acc3604a62}"
BASE_URL="https://raw.githubusercontent.com/isc-chlangle/sc-developer-contest-setup/${DATASET_REF}/dataset"

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

command -v curl >/dev/null || { echo "curl is required." >&2; exit 1; }
if command -v sha256sum >/dev/null; then SHA="sha256sum"; else SHA="shasum -a 256"; fi

mkdir -p "$DEST"

checksum_ok() {
  # $1 file name, $2 expected sum
  [ -f "$DEST/$1" ] && [ "$($SHA "$DEST/$1" | cut -d' ' -f1)" = "$2" ]
}

failed=0
while read -r sum name; do
  [ -n "$name" ] || continue
  if [ "$FORCE" -eq 0 ] && checksum_ok "$name" "$sum"; then
    echo "ok        $name"
    continue
  fi
  echo "download  $name"
  curl -fsSL --retry 3 -o "$DEST/$name.part" "$BASE_URL/$name"
  mv "$DEST/$name.part" "$DEST/$name"
  if ! checksum_ok "$name" "$sum"; then
    echo "checksum mismatch: $name" >&2
    failed=1
  fi
done < "$SUMS"

if [ "$failed" -ne 0 ]; then
  echo "Some files did not match scripts/dataset.sha256." >&2
  echo "If the contest dataset was updated on purpose, set DATASET_REF and refresh the checksums." >&2
  exit 1
fi
echo "Dataset is ready in $DEST"
