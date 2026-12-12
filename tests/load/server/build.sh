#!/bin/sh
# Runs inside the container: builds /src into /build. MODE is asan or release.
set -e
if [ "$MODE" = asan ]; then
  # recover: keep running after a report, so one run shows every problem and not only the first
  FLAGS="-fsanitize=address -fsanitize-recover=address -fno-omit-frame-pointer -O1"
  LINK="-fsanitize=address"
else
  FLAGS=""
  LINK=""
fi
cmake -S /src -B /build -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo -DSKIP_GIT=ON \
  -DCMAKE_CXX_FLAGS="$FLAGS" -DCMAKE_EXE_LINKER_FLAGS="$LINK" -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF \
  > /build/configure.log 2>&1 || { tail -30 /build/configure.log; exit 1; }
ninja -C /build > /build/ninja.log 2>&1 || { grep -E "error|FAILED" /build/ninja.log | head -30; exit 1; }
