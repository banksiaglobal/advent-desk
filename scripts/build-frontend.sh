#!/bin/sh
# Builds the web interface and puts it into frontend/dist, which IRIS serves at
# /advent-desk. Run by the one-shot `frontend` service of docker-compose.yml in a
# Node container: the repository is at /repo, the build happens in /build.
#
# The pages stay up while this runs. The build is made in /build and then moved
# into frontend/dist file by file, so that a complete set of files is there at
# every moment:
#   1. the scripts and styles of the new build, next to the ones being served
#      (their names carry a hash of their content)
#   2. the pages, which name those scripts
#   3. the files of the build before the previous one go. The previous build stays
#      until the next run: a page that was open during the update still finds the
#      parts it loads later.
# frontend/dist is never emptied and never renamed, so it does not matter how the
# folder is mounted into the SCO container.
set -eu

REPO="${REPO:-/repo}"
BUILD="${BUILD:-/build}"
DIST="$REPO/frontend/dist"
NEW="$BUILD/frontend/dist"
# What the previous run put into frontend/dist. Kept in the container, which
# compose starts again on every `up`; in a new container nothing is deleted once.
SERVED="$BUILD/served-before.list"

# ---------------------------------------------------------------- the build
# A clean copy of the sources: the container is kept between runs, and a file that
# was deleted from the repository must not be built again.
mkdir -p "$BUILD/frontend"
find "$BUILD/frontend" -mindepth 1 -maxdepth 1 ! -name node_modules -exec rm -rf {} +
rm -rf "$BUILD/api"
tar -C "$REPO" --exclude=frontend/node_modules --exclude=frontend/dist -cf - frontend api |
  tar -C "$BUILD" -xf -
cd "$BUILD/frontend"
npm ci --no-audit --no-fund
npx tsc -b
npx vite build

# ---------------------------------------------------------------- into place
files_of() { (cd "$1" && find . -type f | LC_ALL=C sort); }
# A file appears under its name complete, never half written. Its time is a whole
# second: IRIS compares the time of the file, fractions included, with the whole
# seconds a browser sends in If-Modified-Since, and answers 304 only when the file
# has no fraction. Otherwise every visit would download every file again.
BUILT="@$(date +%s)"
put() {
  mkdir -p "$DIST/$(dirname "$1")"
  cp "$NEW/$1" "$DIST/$1.part"
  touch -d "$BUILT" "$DIST/$1.part"
  mv -f "$DIST/$1.part" "$DIST/$1"
}
is_page='^\./[^/]*\.html$'

mkdir -p "$DIST"
files_of "$DIST" >"$BUILD/old.list"
files_of "$NEW" >"$BUILD/new.list"
[ -f "$SERVED" ] || cp "$BUILD/old.list" "$SERVED"

grep -v "$is_page" "$BUILD/new.list" | while IFS= read -r file; do put "$file"; done
grep "$is_page" "$BUILD/new.list" | while IFS= read -r file; do put "$file"; done

# In frontend/dist, neither in this build nor in the previous one
LC_ALL=C comm -23 "$BUILD/old.list" "$BUILD/new.list" | LC_ALL=C comm -23 - "$SERVED" |
  while IFS= read -r file; do
    rm -f "$DIST/$file"
    echo "removed $file"
  done
find "$DIST" -mindepth 1 -type d -empty -delete
cp "$BUILD/new.list" "$SERVED"

# The files belong to whoever owns the repository, not to root of this container
chown -R "$(stat -c %u:%g "$REPO/frontend/package.json")" "$DIST"
echo "frontend/dist: $(wc -l <"$BUILD/new.list" | tr -d ' ') files of this build in place"
