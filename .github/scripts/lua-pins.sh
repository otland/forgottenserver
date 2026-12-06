#!/usr/bin/env bash
# Keeps cmake/LuaVersions.cmake in step with the Lua and LuaJIT versions of the vcpkg baseline in vcpkg.json.
#
#   lua-pins.sh check   fail if the pinned versions differ from the baseline
#   lua-pins.sh update  rewrite the pins (versions, checksums, LuaJIT release number) to match the baseline
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
pins=cmake/LuaVersions.cmake
mode=${1:-check}

pin() { sed -n "s/^set($1 \"\\([^\"]*\\)\")\$/\\1/p" "$pins"; }

baseline=$(jq -r '."builtin-baseline"' vcpkg.json)
raw="https://raw.githubusercontent.com/microsoft/vcpkg/$baseline"
lua_version=$(curl -fsSL "$raw/versions/baseline.json" | jq -r '.default.lua.baseline')
luajit_commit=$(curl -fsSL "$raw/ports/luajit/portfile.cmake" | sed -n 's/^ *REF \([0-9a-f]\{40\}\).*/\1/p')
if [[ -z "$lua_version" || "$lua_version" == null || -z "$luajit_commit" ]]; then
	echo "could not read the Lua/LuaJIT versions of vcpkg baseline $baseline" >&2
	exit 1
fi

case "$mode" in
check)
	status=0
	if [[ "$(pin TFS_LUA_VERSION)" != "$lua_version" ]]; then
		echo "::error file=$pins::Lua is pinned to $(pin TFS_LUA_VERSION), vcpkg baseline $baseline has $lua_version. Run $0 update."
		status=1
	fi
	if [[ "$(pin TFS_LUAJIT_COMMIT)" != "$luajit_commit" ]]; then
		echo "::error file=$pins::LuaJIT is pinned to $(pin TFS_LUAJIT_COMMIT), vcpkg baseline $baseline has $luajit_commit. Run $0 update."
		status=1
	fi
	[[ $status == 0 ]] && echo "Lua $lua_version and LuaJIT $luajit_commit match vcpkg baseline $baseline"
	exit $status
	;;
update)
	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT
	curl -fsSL -o "$tmp/lua.tar.gz" "https://www.lua.org/ftp/lua-$lua_version.tar.gz"
	curl -fsSL -o "$tmp/luajit.tar.gz" "https://github.com/LuaJIT/LuaJIT/archive/$luajit_commit.tar.gz"
	relver=$(tar xzOf "$tmp/luajit.tar.gz" "LuaJIT-$luajit_commit/.relver")
	set_pin() { sed -i "s/^set($1 \"[^\"]*\")\$/set($1 \"$2\")/" "$pins"; }
	set_pin TFS_LUA_VERSION "$lua_version"
	set_pin TFS_LUA_SHA256 "$(sha256sum "$tmp/lua.tar.gz" | cut -d' ' -f1)"
	set_pin TFS_LUAJIT_COMMIT "$luajit_commit"
	set_pin TFS_LUAJIT_RELVER "$relver"
	set_pin TFS_LUAJIT_SHA256 "$(sha256sum "$tmp/luajit.tar.gz" | cut -d' ' -f1)"
	echo "Pinned Lua $lua_version and LuaJIT $luajit_commit (2.1.$relver) from vcpkg baseline $baseline"
	;;
*)
	echo "usage: $0 check|update" >&2
	exit 2
	;;
esac
