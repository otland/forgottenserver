# Lua and LuaJIT versions that TFS is built, tested and released with.
#
# They match what the vcpkg baseline in vcpkg.json resolves to, and the Docker image builds exactly these
# sources. CMake warns when a build finds a different version (for example a distribution package).
# .github/scripts/lua-pins.sh checks these values against the vcpkg baseline and updates them when the
# baseline moves; do not edit the file by hand without running it.

set(TFS_LUA_VERSION "5.5.1")
set(TFS_LUA_SHA256 "1c4b4068d67061f2a2231ad2b5422e77acea1487ea9890f6320af614f4373dce")

# LuaJIT has no releases: the vcpkg port pins a commit of the v2.1 branch. Its version is 2.1.<commit timestamp>.
set(TFS_LUAJIT_COMMIT "b82d612fe6d4d9901e63cb9fb9d7ddd201b03180")
set(TFS_LUAJIT_RELVER "1795877850")
set(TFS_LUAJIT_SHA256 "f3d3ac2702e8fac5e7db30d8ac8092e5180113f769d6f5ae0ac88d1f79c2ae9e")
