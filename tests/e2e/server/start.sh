#!/bin/sh
# Runs inside the container: starts the server from a scratch copy of the tree, so the source stays untouched.
set -e
mkdir -p /tmp/srv
cp -rs /src/. /tmp/srv/
rm -f /tmp/srv/config.lua
cp /src/config.lua.dist /tmp/srv/config.lua
echo 'serverName = "E2E"' >> /tmp/srv/config.lua
echo 'exivaRestrictions = true' >> /tmp/srv/config.lua
echo 'rewardChest = true' >> /tmp/srv/config.lua
echo 'preySystem = true' >> /tmp/srv/config.lua
cp /harness/e2e.lua /tmp/srv/data/scripts/zz_e2e.lua
# party events are off by default, the tests use them
rm -f /tmp/srv/data/events/events.xml
sed '/class="Party"/s/enabled="0"/enabled="1"/' /src/data/events/events.xml > /tmp/srv/data/events/events.xml
cd /tmp/srv
rm -f "$E2E_CTL/exited"
# not exec: when the server ends, it leaves its exit code for the tests, which then stop instead of waiting on it
/build/tfs &
pid=$!
trap 'kill -TERM $pid' TERM INT
while :; do
  wait $pid && code=0 || code=$?
  kill -0 $pid 2>/dev/null || break  # wait was interrupted by docker stop, the server is shutting down
done
echo $code > "$E2E_CTL/exited.tmp" && mv "$E2E_CTL/exited.tmp" "$E2E_CTL/exited"
exit $code
