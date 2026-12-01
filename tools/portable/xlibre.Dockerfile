FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0
RUN dpkg --add-architecture arm64 \
    && sed 's/^Types: deb$/Types: deb-src/' /etc/apt/sources.list.d/debian.sources > /etc/apt/sources.list.d/debian-src.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends build-essential gcc-aarch64-linux-gnu libc6-dev-arm64-cross meson ninja-build pkgconf python3 flex bison automake autoconf xutils-dev x11proto-dev xkb-data libx11-dev libxkbfile-dev libpixman-1-dev libxfont-dev libmd-dev qemu-user \
    && mkdir -p /src /arm64 \
    && cd /arm64 \
    && apt-get download libx11-dev:arm64 libxkbfile-dev:arm64 libpixman-1-dev:arm64 libxfont-dev:arm64 libmd-dev:arm64 libxau-dev:arm64 libxdmcp-dev:arm64 libxcb1-dev:arm64 libfreetype-dev:arm64 libfontenc-dev:arm64 libpng-dev:arm64 zlib1g-dev:arm64 libbrotli-dev:arm64 libbz2-dev:arm64 \
    && for package in ./*.deb; do dpkg-deb -x "$package" /arm64; done \
    && rm ./*.deb \
    && cp -r /usr/share/pkgconfig /arm64/usr/share/pkgconfig \
    && cp -rn /usr/include/X11 /arm64/usr/include/ \
    && cd /src \
    && apt-get source x11-xkb-utils=7.7+9 pixman=0.44.0-3 \
    && rm -rf /var/lib/apt/lists/*
