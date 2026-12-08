# Finds Lua 5.5 for CMake versions older than 4.3.
#
# CMake's FindLua learned about Lua 5.5 in CMake 4.3. Older versions neither search for it nor understand
# the version macros in its lua.h, so they cannot find Lua 5.5 even when LUA_INCLUDE_DIR is given.
#
# Sets the same variables as FindLua: LUA_FOUND, LUA_INCLUDE_DIR, LUA_LIBRARIES and LUA_VERSION_STRING.
# Set LUA_DIR (environment) or LUA55_INCLUDE_DIR / LUA55_LIBRARY (cache) to point it at a custom install.

find_path(LUA55_INCLUDE_DIR lua.h
  HINTS ENV LUA_DIR ${LUA_INCLUDE_DIR}
  PATH_SUFFIXES include/lua5.5 include/lua55 include/lua-5.5 include/lua include lua5.5 lua55 lua-5.5 lua)

unset(LUA55_VERSION_STRING)
if (LUA55_INCLUDE_DIR AND EXISTS "${LUA55_INCLUDE_DIR}/lua.h")
  file(STRINGS "${LUA55_INCLUDE_DIR}/lua.h" _lua55_defines
       REGEX "^#define[ \t]+LUA_VERSION_(MAJOR|MINOR|RELEASE)_N[ \t]+[0-9]+")
  foreach (_part MAJOR MINOR RELEASE)
    string(REGEX MATCH "LUA_VERSION_${_part}_N[ \t]+([0-9]+)" _ "${_lua55_defines}")
    set(_lua55_${_part} "${CMAKE_MATCH_1}")
  endforeach ()
  if (_lua55_MAJOR STREQUAL "5" AND _lua55_MINOR STREQUAL "5")
    set(LUA55_VERSION_STRING "${_lua55_MAJOR}.${_lua55_MINOR}.${_lua55_RELEASE}")
  endif ()
  unset(_lua55_defines)
  unset(_lua55_MAJOR)
  unset(_lua55_MINOR)
  unset(_lua55_RELEASE)
endif ()

find_library(LUA55_LIBRARY
  NAMES lua5.5 lua55 lua-5.5 lua
  HINTS ENV LUA_DIR
  PATH_SUFFIXES lib)

include(FindPackageHandleStandardArgs)
find_package_handle_standard_args(Lua55
  REQUIRED_VARS LUA55_LIBRARY LUA55_INCLUDE_DIR LUA55_VERSION_STRING
  VERSION_VAR LUA55_VERSION_STRING)

if (LUA55_FOUND)
  set(LUA_FOUND TRUE)
  set(LUA_INCLUDE_DIR "${LUA55_INCLUDE_DIR}")
  set(LUA_VERSION_STRING "${LUA55_VERSION_STRING}")
  set(LUA_LIBRARIES "${LUA55_LIBRARY}")
  if (UNIX AND NOT APPLE)
    find_library(LUA55_MATH_LIBRARY m)
    list(APPEND LUA_LIBRARIES "${LUA55_MATH_LIBRARY}" ${CMAKE_DL_LIBS})
  endif ()
endif ()

mark_as_advanced(LUA55_INCLUDE_DIR LUA55_LIBRARY LUA55_MATH_LIBRARY)
