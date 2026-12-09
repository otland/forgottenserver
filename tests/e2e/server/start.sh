#!/bin/sh
# Runs inside the container: starts the server from a scratch copy of the tree, so the source stays untouched.
set -e
mkdir -p /tmp/srv
cp -rs /src/. /tmp/srv/
rm -f /tmp/srv/config.lua
cp /src/config.lua.dist /tmp/srv/config.lua
echo 'serverName = "E2E"' >> /tmp/srv/config.lua
cp /harness/e2e.lua /tmp/srv/data/scripts/zz_e2e.lua
# party events are off by default, the tests use them
rm -f /tmp/srv/data/events/events.xml
sed '/class="Party"/s/enabled="0"/enabled="1"/' /src/data/events/events.xml > /tmp/srv/data/events/events.xml
cd /tmp/srv
exec /build/tfs
