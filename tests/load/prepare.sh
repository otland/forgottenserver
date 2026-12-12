#!/bin/bash
# Makes an instrumented copy of a revision for the load test: prepare.sh <git-ref> <directory>
# The copy is a detached git worktree with live-object counters added (see instrument.py). Never build a release from it.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
ref=$1; dir=$2
if [ -e "$dir/.git" ]; then
  git -C "$dir" reset -q --hard && git -C "$dir" clean -qfd src data && git -C "$dir" checkout -q -f --detach "$ref"
else
  git -C "$here" worktree add -q --detach "$dir" "$ref"
fi
python3 "$here/instrument.py" "$dir"
git -C "$dir" log -1 --format='prepared %h %s'
