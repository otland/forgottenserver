#!/bin/bash
# Downloads the 13.10 game assets into <cache>/things/1310, once. This is the package that the client's own installer
# uses; it cannot install 13.10 by itself because that tag is not a GitHub release. Git checks every file against the
# pinned commit. Only assets/ is taken. The assets are not ours: do not commit or redistribute them.
set -euo pipefail
cache=$1; commit=e020bd5a33ae959323655697b4594428d788b596; dir=$cache/things/1310
[ -f "$dir/.complete-$commit" ] && exit 0
echo "== assets (about 110 MB, once)"
rm -rf "$cache/assets.git" "$dir"; mkdir -p "$cache/things"
git init -q "$cache/assets.git"; cd "$cache/assets.git"
git remote add origin https://github.com/dudantas/tibia-client.git
git config remote.origin.promisor true; git config remote.origin.partialclonefilter blob:none
git sparse-checkout set --no-cone /assets/ /assets.json
git fetch -q --depth 1 --filter=blob:none origin $commit
git checkout -q FETCH_HEAD
mv assets "$dir"
sha256sum assets.json | cut -d' ' -f1 > "$dir/assets.json.sha256"
rm -rf "$cache/assets.git"; touch "$dir/.complete-$commit"
