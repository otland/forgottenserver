#!/bin/sh
# Runs inside the container: starts the server from a scratch copy of the tree, so the source stays untouched.
set -e
mkdir -p /tmp/srv
cp -rs /src/. /tmp/srv/
rm -f /tmp/srv/config.lua /tmp/srv/data/scripts/zz_loadtest.lua
cp /src/config.lua.dist /tmp/srv/config.lua
[ -f /harness/config.load.lua ] && cat /harness/config.load.lua >> /tmp/srv/config.lua
cp /harness/loadtest.lua /tmp/srv/data/scripts/zz_loadtest.lua
cd /tmp/srv
if [ -n "$PERFMON" ]; then
  cc -O2 -shared -fPIC -o /tmp/perfmon.so /harness/perfmon.c -lpthread
  export LD_PRELOAD=/tmp/perfmon.so
fi
exec /build/tfs
