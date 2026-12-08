# Lua and LuaJIT versions that TFS is built, tested and released with.
#
# They match what the vcpkg baseline in vcpkg.json resolves to, and the Docker image builds exactly these
# sources. CMake warns when a build finds a different version (for example a distribution package).
# .github/scripts/lua-pins.sh checks these values against the vcpkg baseline and updates them when the
# baseline moves; do not edit the file by hand without running it.

set(TFS_LUA_VERSION "5.5.1")
set(TFS_LUA_SHA256 "1c4b4068d67061f2a2231ad2b5422e77acea1487ea9890f6320af614f4373dce")

# LuaJIT has no releases: the vcpkg port pins a commit of the v2.1 branch. Its version is 2.1.<commit timestamp>.
set(TFS_LUAJIT_COMMIT "96f7b297326e9fd454b7186c6858b2773f94a0dc")
set(TFS_LUAJIT_RELVER "1795119671")
set(TFS_LUAJIT_SHA256 "ce9d03b33e4c28492e8dacacf69c6975a0502cf9225957a6b42dc28f92cbbd34")
