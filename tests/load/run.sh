#!/bin/bash
# Runs the load test against a source tree. See README.md.
#   run.sh --src <tree> [--build <dir>] [--out <dir>] [--mode asan|release] [--name <suffix>] [--recorded] [--perf] [-- <bot arguments>]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
src=""; build=""; out=""; mode=asan; name=tfsload; settle=20; recorded=(); perf=(); rest=()
while [ $# -gt 0 ]; do
  case "$1" in
    --src) src=$(realpath "$2"); shift 2;;
    --build) build=$2; shift 2;;
    --out) out=$2; shift 2;;
    --mode) mode=$2; shift 2;;
    --name) name=tfsload-$2; shift 2;;
    --settle) settle=$2; shift 2;;
    --recorded) recorded=(--profile /profile/players.json); export LOADTEST_SUPPLIES=1; shift;;
    # the server gets the first quarter of the CPUs for itself, everything else runs on the others
    --perf) cpus=$(nproc); perf=(-e PERFMON=1 --cpuset-cpus "0-$((cpus / 4 - 1))"); rest=(--cpuset-cpus "$((cpus / 4))-$((cpus - 1))"); shift;;
    --) shift; break;;
    *) echo "unknown argument: $1" >&2; exit 2;;
  esac
done
[ -n "$src" ] || { echo "--src is required" >&2; exit 2; }
build=${build:-$src/build-load-$mode}; out=${out:-$here/out/$(date +%Y%m%d-%H%M%S)}
mkdir -p "$build" "$out"; build=$(realpath "$build"); out=$(realpath "$out")
image=tfs-loadtest; net=$name; db=$name-db; srv=$name-srv
players=1000
# more arguments for the server container, e.g. SERVER_DOCKER_ARGS="--sysctl net.ipv4.tcp_wmem='4096 16384 65536'"
eval "extra=(${SERVER_DOCKER_ARGS:-})"
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do [ "${args[i]}" = --players ] && players=${args[i+1]}; done
user="$(id -u):$(id -g)"

docker image inspect $image >/dev/null 2>&1 || docker build -q -t $image "$here" >/dev/null

echo "== build ($mode)"
docker run --rm --user "$user" -e MODE="$mode" -v "$src":/src:ro -v "$build":/build \
  -v "$here/server/build.sh":/build.sh:ro $image /build.sh

echo "== database"
docker rm -f $srv $db >/dev/null 2>&1 || true
docker network create $net >/dev/null 2>&1 || true
docker run -d --name $db "${rest[@]}" --network $net --tmpfs /var/lib/mysql -e MARIADB_ROOT_PASSWORD=root \
  -e MARIADB_DATABASE=forgottenserver -v "$src/schema.sql":/docker-entrypoint-initdb.d/01-schema.sql:ro \
  mariadb:latest --max-connections=500 >/dev/null
sql() { docker run --rm -i --network $net $image mariadb -h $db -uroot -proot --skip-ssl forgottenserver; }
for _ in $(seq 90); do echo "SELECT 1 FROM server_config LIMIT 1" | sql >/dev/null 2>&1 && break; sleep 1; done
python3 "$here/seed.py" "$players" | sql

echo "== server"
docker run -d --name $srv "${perf[@]}" "${extra[@]}" --network $net --user "$user" --ulimit nofile=65536:65536 \
  -e LOADTEST=1 -e MYSQL_HOST=$db -e MYSQL_USER=root -e MYSQL_PASSWORD=root -e MYSQL_DATABASE=forgottenserver \
  -e ASAN_OPTIONS=detect_leaks=0:halt_on_error=0 $(env | grep '^LOADTEST_' | sed 's/^/-e /') \
  -v "$src":/src:ro -v "$build":/build:ro -v "$here/server":/harness:ro $image /harness/start.sh >/dev/null
for _ in $(seq 180); do
  docker logs $srv 2>&1 | grep -q "Server Online" && break
  [ "$(docker inspect -f '{{.State.Running}}' $srv)" = true ] || break
  sleep 1
done
if ! docker logs $srv 2>&1 | grep -q "Server Online"; then
  docker logs $srv > "$out/server.log" 2>&1; tail -20 "$out/server.log"; echo "server did not start" >&2; exit 1
fi
sleep 12 # two LOADSTAT lines without players, the baseline

echo "== bots"
docker run --rm --name $name-bots "${rest[@]}" --network container:$srv --user "$user" --ulimit nofile=65536:65536 \
  -v "$here/bot":/bot:ro -v "$here/profile":/profile:ro -v "$src/key.pem":/key.pem:ro -v "$out":/out -e LOADBOT_DEBUG=${LOADBOT_DEBUG:-} -e LOADBOT_SLOW=${LOADBOT_SLOW:-} $image \
  python3 /bot/main.py --key /key.pem --summary /out/bots.json "${recorded[@]}" "${args[@]}" 2>&1 | tee "$out/bots.log" | grep --line-buffered -E "BOTSTAT|Traceback|Error" | awk 'NR % 6 == 1 || !/BOTSTAT/' || true

echo "== shutdown"
sleep "$settle"
docker stop -t 600 $srv >/dev/null
code=$(docker inspect -f '{{.State.ExitCode}}' $srv)
docker logs $srv > "$out/server.log" 2>&1
docker rm -f $srv $db >/dev/null; docker network rm $net >/dev/null 2>&1 || true
python3 "$here/report.py" "$out" "$code"
