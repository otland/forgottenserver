# Build and run environment for the load test: compiler toolchain, server dependencies, and Python for the bots.
FROM debian:trixie
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential cmake ninja-build git ca-certificates gdb \
    libboost-system-dev libboost-iostreams-dev libboost-locale-dev libboost-json-dev libboost-dev \
    libfmt-dev libmariadb-dev libmariadb-dev-compat libssl-dev libpugixml-dev liblua5.4-dev zlib1g-dev \
    mariadb-client python3 python3-cryptography python3-numpy \
    && rm -rf /var/lib/apt/lists/*
