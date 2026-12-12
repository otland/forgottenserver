# Builds and runs the game client (opentibiabr/otclient) without a screen, and runs the tests that drive it.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    autoconf autoconf-archive automake build-essential ca-certificates cmake curl git jq \
    libgl1-mesa-dev libglu1-mesa-dev libltdl-dev libtool libtool-bin libx11-dev libxcursor-dev libxi-dev \
    libxinerama-dev libxrandr-dev linux-libc-dev make ninja-build perl pkg-config python3 tar tzdata unzip zip \
    libgl1-mesa-dri xvfb x11-apps imagemagick gdb \
    python3-pytest python3-pip python3-xlib \
    && pip install --break-system-packages websockets==13.1 \
    && rm -rf /var/lib/apt/lists/*
