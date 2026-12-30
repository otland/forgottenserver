#!/bin/bash
# Compares the speed and memory use of several source trees under the recorded load, see README.md.
#   compare.sh <output dir> <rounds> <name>=<tree>... [-- <bot arguments>]
# The first tree is the baseline. A build goes to <tree>-build; the order rotates from round to round.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1"; out=$(realpath "$1"); rounds=$2; shift 2
trees=()
while [ $# -gt 0 ]; do [ "$1" = -- ] && { shift; break; }; trees+=("$1"); shift; done
[ $# -gt 0 ] || set -- --duration 270 --ramp 60
export LOADTEST_MONSTERS=${LOADTEST_MONSTERS:-2000}
for ((round = 1; round <= rounds; round++)); do
  for ((i = 0; i < ${#trees[@]}; i++)); do
    entry=${trees[(i + round - 1) % ${#trees[@]}]}; name=${entry%%=*}; tree=${entry#*=}
    "$here/run.sh" --src "$tree" --build "$tree-build" --mode release --out "$out/$round-$name" --name compare \
      --perf --recorded --settle 5 -- --seed "$round" "$@" > "$out/$round-$name.log" 2>&1 || true
    echo "round $round $name: $(tail -1 "$out/$round-$name.log")"
  done
done
python3 "$here/compare.py" "$out" "${trees[@]%%=*}"
