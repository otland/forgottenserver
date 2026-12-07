FROM alpine:3.22 AS build
RUN apk add --no-cache \
  build-base \
  boost-dev \
  cmake \
  curl \
  fmt-dev \
  mariadb-connector-c-dev \
  openssl-dev \
  pugixml-dev \
  samurai

# luajit or lua. Either is built from the sources pinned in cmake/LuaVersions.cmake, the same versions vcpkg
# and the release builds use, and linked statically.
ARG LUA_RUNTIME=luajit
COPY cmake/LuaVersions.cmake /tmp/lua/
RUN set -eu; \
  cd /tmp/lua; \
  eval "$(sed -n 's/^set(\(TFS_[A-Z0-9_]*\) "\([^"]*\)")$/\1=\2/p' LuaVersions.cmake)"; \
  case "$LUA_RUNTIME" in \
    luajit) \
      curl -fsSL -o luajit.tar.gz "https://github.com/LuaJIT/LuaJIT/archive/$TFS_LUAJIT_COMMIT.tar.gz"; \
      echo "$TFS_LUAJIT_SHA256  luajit.tar.gz" | sha256sum -c -; \
      tar xzf luajit.tar.gz; \
      make -C "LuaJIT-$TFS_LUAJIT_COMMIT" -j"$(nproc)" BUILDMODE=static PREFIX=/usr/local; \
      make -C "LuaJIT-$TFS_LUAJIT_COMMIT" install PREFIX=/usr/local ;; \
    lua) \
      curl -fsSL -o lua.tar.gz "https://www.lua.org/ftp/lua-$TFS_LUA_VERSION.tar.gz"; \
      echo "$TFS_LUA_SHA256  lua.tar.gz" | sha256sum -c -; \
      tar xzf lua.tar.gz; \
      make -C "lua-$TFS_LUA_VERSION" -j"$(nproc)" linux; \
      make -C "lua-$TFS_LUA_VERSION" install INSTALL_TOP=/usr/local ;; \
    *) \
      echo "LUA_RUNTIME must be luajit or lua, not '$LUA_RUNTIME'" >&2; \
      exit 1 ;; \
  esac; \
  rm -rf /tmp/lua

COPY cmake /usr/src/forgottenserver/cmake/
COPY src /usr/src/forgottenserver/src/
COPY CMakeLists.txt CMakePresets.json /usr/src/forgottenserver/
WORKDIR /usr/src/forgottenserver
RUN if [ "$LUA_RUNTIME" = luajit ]; then luajit=ON; else luajit=OFF; fi; \
  cmake --preset default -DUSE_LUAJIT=$luajit && cmake --build --config RelWithDebInfo --preset default

FROM alpine:3.22
RUN apk add --no-cache \
  boost-iostreams \
  boost-locale \
  boost-system \
  boost-json \
  fmt \
  mariadb-connector-c \
  openssl \
  pugixml

COPY --from=build /usr/src/forgottenserver/build/RelWithDebInfo/tfs /bin/tfs
COPY data /srv/data/
COPY LICENSE README.md *.dist *.sql key.pem /srv/

EXPOSE 7171 7172 8080
WORKDIR /srv
VOLUME /srv
ENTRYPOINT ["/bin/tfs"]
