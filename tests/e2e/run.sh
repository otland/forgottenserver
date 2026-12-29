#!/bin/bash
# Runs the end-to-end tests with real game clients against a source tree. See README.md.
#   run.sh --src <tree> [--build <dir>] [--out <dir>] [--mode asan|release] [--client <otclient tree>] [-- <pytest arguments>]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); load=$here/../load
cache=${TFS_E2E_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/tfs-e2e}
client_commit=0ddb025a37749a23ac635169f8651d74ad289e68
src=""; build=""; out=""; mode=asan; client=""; name=tfse2e
while [ $# -gt 0 ]; do
  case "$1" in
    --src) src=$(realpath "$2"); shift 2;;
    --build) build=$2; shift 2;;
    --out) out=$2; shift 2;;
    --mode) mode=$2; shift 2;;
    --client) client=$(realpath "$2"); shift 2;;
    --name) name=tfse2e-$2; shift 2;;
    --) shift; break;;
    *) echo "unknown argument: $1" >&2; exit 2;;
  esac
done
[ -n "$src" ] || { echo "--src is required" >&2; exit 2; }
build=${build:-$src/build-load-$mode}; out=${out:-$here/out/$(date +%Y%m%d-%H%M%S)}
mkdir -p "$build" "$out" "$cache"; build=$(realpath "$build"); out=$(realpath "$out"); cache=$(realpath "$cache")
net=$name; db=$name-db; srv=$name-srv; user="$(id -u):$(id -g)"

docker image inspect tfs-loadtest >/dev/null 2>&1 || DOCKER_BUILDKIT=0 docker build -q -t tfs-loadtest "$load" >/dev/null
docker image inspect tfs-e2e >/dev/null 2>&1 || DOCKER_BUILDKIT=0 docker build -q -t tfs-e2e "$here" >/dev/null
"$here/assets.sh" "$cache"

echo "== client"
if [ -z "$client" ]; then
  client=$cache/client
  [ -d "$client/.git" ] || git clone -q https://github.com/opentibiabr/otclient.git "$client"
  if [ "$(git -C "$client" rev-parse HEAD)" != $client_commit ]; then
    git -C "$client" fetch -q origin && git -C "$client" checkout -q $client_commit
  fi
  # client/patches/*.patch add what the tests need and the client lacks; they go on a copy of the checkout
  patched=$cache/client-patched
  [ -d "$patched/.git" ] || git clone -q --shared "$client" "$patched"
  stamp="$client_commit $(cat "$here"/client/patches/*.patch 2>/dev/null | sha1sum | cut -d' ' -f1)"
  if [ "$(cat "$patched/.patches" 2>/dev/null)" != "$stamp" ]; then
    git -C "$patched" fetch -q "$client" $client_commit
    git -C "$patched" checkout -q -f $client_commit
    for patch in "$here"/client/patches/*.patch; do
      [ -e "$patch" ] && git -C "$patched" apply "$patch"
    done
    echo "$stamp" > "$patched/.patches"
  fi
  client=$patched
fi
docker run --rm --user "$user" -v "$cache":/cache -v "$client":/client -v "$here/client/build.sh":/build.sh:ro \
  tfs-e2e /build.sh > "$out/client-build.log" 2>&1 || { tail -30 "$out/client-build.log"; exit 1; }
game=$out/game; rm -rf "$game"; mkdir -p "$game"
cp -r "$client"/{data,modules,mods,init.lua,otclientrc.lua,config.ini,cacert.pem} "$game/"
cp -r "$here/client/testctl" "$game/modules/"
cp "$(find "$cache/build" -name otclient -type f -perm -u+x | head -1)" "$game/otclient"
mkdir -p "$game/data/things/1310"

echo "== server build ($mode)"
docker run --rm --user "$user" -e MODE="$mode" -v "$src":/src:ro -v "$build":/build \
  -v "$load/server/build.sh":/build.sh:ro tfs-loadtest /build.sh

echo "== server"
cleanup() {
  docker rm -f $srv $db >/dev/null 2>&1 || true
  docker network rm $net >/dev/null 2>&1 || true
}
cleanup; trap cleanup EXIT
ctl=$out/ctl; rm -rf "$ctl"; mkdir -p "$ctl"
docker network create --internal $net >/dev/null
docker run -d --name $db --network $net --tmpfs /var/lib/mysql -e MARIADB_ROOT_PASSWORD=root \
  -e MARIADB_DATABASE=forgottenserver -v "$src/schema.sql":/docker-entrypoint-initdb.d/01-schema.sql:ro mariadb:latest >/dev/null
for _ in $(seq 90); do
  echo "SELECT 1 FROM server_config LIMIT 1" | docker run --rm -i --network $net tfs-loadtest \
    mariadb -h $db -uroot -proot --skip-ssl forgottenserver >/dev/null 2>&1 && break; sleep 1
done
docker run -d --name $srv --network $net --user "$user" -e E2E_CTL=/ctl -e MYSQL_HOST=$db -e MYSQL_USER=root \
  -e MYSQL_PASSWORD=root -e MYSQL_DATABASE=forgottenserver -e ASAN_OPTIONS=detect_leaks=1:halt_on_error=0 \
  -v "$src":/src:ro -v "$build":/build:ro -v "$here/server":/harness:ro -v "$ctl":/ctl tfs-loadtest /harness/start.sh >/dev/null
for _ in $(seq 180); do
  docker logs $srv 2>&1 | grep -q "Server Online" && break
  [ "$(docker inspect -f '{{.State.Running}}' $srv)" = true ] || break
  sleep 1
done
if ! docker logs $srv 2>&1 | grep -q "Server Online"; then
  docker logs $srv 2>&1 | tail -20; echo "server did not start" >&2; exit 1
fi

docker logs -f $srv > "$out/server.log" 2>&1 & # the tests read it: a Lua error fails the test that caused it

echo "== tests"
failed=0
# the clients share the server's network, so they reach it on 127.0.0.1 and nothing is published to the host
docker run --rm --name $name-tests --init --network container:$srv --user "$user" --shm-size 1g \
  -e E2E_OUT=/out -e E2E_CTL=/ctl -e PYTHONDONTWRITEBYTECODE=1 -v "$here":/e2e:ro -v "$out":/out -v "$ctl":/ctl \
  -v "$game":/game -v "$cache/things/1310":/game/data/things/1310:ro -w /e2e tfs-e2e \
  python3 -m pytest -p no:cacheprovider --junitxml=/out/junit.xml "$@" || failed=1

echo "== shutdown"
docker stop -t 300 $srv >/dev/null
code=$(docker inspect -f '{{.State.ExitCode}}' $srv)
docker logs $srv > "$out/server.log" 2>&1
rm -rf "$game" "$ctl"
asan=$(grep -c "^SUMMARY: AddressSanitizer" "$out/server.log" || true)
echo "server exit code $code, AddressSanitizer reports: $asan, logs in $out"
grep "^SUMMARY: AddressSanitizer" "$out/server.log" | sort | uniq -c || true
echo "Lua errors on the server: $(grep -c "^Lua Script Error" "$out/server.log" || true)"
grep -A3 "^Lua Script Error" "$out/server.log" | grep -oE "[^ ]+\.lua:[0-9]+: .*" | sort | uniq -c || true
[ $failed = 0 ] && [ "$code" = 0 ] && [ "$asan" = 0 ] && echo PASS || { echo FAIL; exit 1; }
