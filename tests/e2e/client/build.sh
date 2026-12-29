#!/bin/bash
# Runs inside the container: builds the client in /client into /cache/build. vcpkg and its packages stay in /cache.
set -euo pipefail
export HOME=/cache/home VCPKG_ROOT=/cache/vcpkg VCPKG_DEFAULT_BINARY_CACHE=/cache/vcpkg-binaries
mkdir -p "$HOME" "$VCPKG_DEFAULT_BINARY_CACHE" /cache/build
commit=$(jq -r '."builtin-baseline"' /client/vcpkg.json)
[ -d $VCPKG_ROOT/.git ] || git clone -q https://github.com/microsoft/vcpkg.git $VCPKG_ROOT
if [ "$(git -C $VCPKG_ROOT rev-parse HEAD)" != "$commit" ] || [ ! -x $VCPKG_ROOT/vcpkg ]; then
  git -C $VCPKG_ROOT cat-file -e "$commit" 2>/dev/null || git -C $VCPKG_ROOT fetch -q origin "$commit"
  git -C $VCPKG_ROOT checkout -q "$commit"
  $VCPKG_ROOT/bootstrap-vcpkg.sh -disableMetrics
fi
cd /client
cmake --preset linux-release -B /cache/build -DTOGGLE_BIN_FOLDER=ON -DOPTIONS_ENABLE_IPO=OFF \
  -DOPTIONS_ENABLE_CCACHE=OFF -DOTCLIENT_BUILD_TESTS=OFF -DBUILD_STATIC_LIBRARY=ON
cmake --build /cache/build --target otclient
