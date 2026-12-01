#!/bin/sh
# Runs inside xlibre.Dockerfile. /input contains the verified Xserver source.
set -eu
arch=$1
mkdir -p /build /out/bin
cd /build
if [ "$arch" = aarch64 ]; then
    compiler=aarch64-linux-gnu-gcc
    strip=aarch64-linux-gnu-strip
    triple=aarch64-linux-gnu
    ln -s /arm64/usr/lib/$triple/libmd.a /usr/$triple/lib/libmd.a
    export PKG_CONFIG_SYSROOT_DIR=/arm64
    export PKG_CONFIG_LIBDIR=/arm64/usr/lib/$triple/pkgconfig:/usr/share/pkgconfig
    export CPPFLAGS=-I/arm64/usr/include
    export LDFLAGS="-static -L/arm64/usr/lib/$triple"
    cat > cross.ini <<'EOF'
[binaries]
c = 'aarch64-linux-gnu-gcc'
ar = 'aarch64-linux-gnu-ar'
strip = 'aarch64-linux-gnu-strip'
pkg-config = 'pkgconf'

[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'

[properties]
needs_exe_wrapper = true

[built-in options]
c_args = ['-I/arm64/usr/include']
c_link_args = ['-static', '-L/arm64/usr/lib/aarch64-linux-gnu']
EOF
    set -- --cross-file /build/cross.ini
    dest=/arm64
    host=--host=$triple
else
    test "$arch" = x86_64
    compiler=gcc
    strip=strip
    triple=x86_64-linux-gnu
    dest=
    host=
    export LDFLAGS=-static
    set --
fi

meson setup /build/pixman /src/pixman-0.44.0 "$@" --prefix=/usr --libdir="lib/$triple" \
    --buildtype=release --default-library=static -Dtests=disabled -Ddemos=disabled
ninja -C /build/pixman -j "${XLIBRE_JOBS:-2}"
DESTDIR=$dest meson install -C /build/pixman --no-rebuild

meson setup /build/xserver /input "$@" --buildtype=release --default-library=static --prefer-static \
    -Dc_link_args="$LDFLAGS" -Dxorg=false -Dxnest=false -Dxvfb=true -Dglamor=false -Dglx=false \
    -Ddrm=false -Ddri1=false -Ddri2=false -Ddri3=false -Dudev=false -Dudev_kms=false \
    -Dxdmcp=false -Dxdm-auth-1=false -Dnamespace=false -Dtests=false -Ddocs=false \
    -Ddevel-docs=false -Dsha1=libmd -Ddefault_font_path=built-ins \
    -Dxkb_dir=../../share/xkb -Dxkb_bin_dir=. -Dxkb_output_dir=/dev/null/
ninja -C /build/xserver -j "${XLIBRE_JOBS:-2}" hw/vfb/Xvfb

mkdir /build/xkbcomp
cd /build/xkbcomp
export CC=$compiler
export PKG_CONFIG='pkgconf --static'
/src/x11-xkb-utils-7.7+9/xkbcomp/configure $host --disable-silent-rules
make -j "${XLIBRE_JOBS:-2}"
"$strip" -o /out/bin/Xvfb /build/xserver/hw/vfb/Xvfb
"$strip" -o /out/bin/xkbcomp /build/xkbcomp/xkbcomp

if [ "$arch" = x86_64 ]; then
    mkdir /out/licenses
    cp /input/COPYING /out/licenses/xlibre-xserver-COPYING
    cp /src/x11-xkb-utils-7.7+9/xkbcomp/COPYING /out/licenses/xkbcomp-COPYING
    for package in xkb-data libxfont-dev libxkbfile-dev libx11-dev libxcb1-dev libxau-dev \
        libxdmcp-dev libfontenc-dev libfreetype-dev libpng-dev zlib1g-dev libbrotli-dev \
        libbz2-dev libmd-dev libc6-dev libgcc-14-dev; do
        cp -L "/usr/share/doc/$package/copyright" "/out/licenses/xlibre-$package-COPYRIGHT"
    done
    cp /src/pixman-0.44.0/COPYING /out/licenses/xlibre-pixman-COPYING
    tar -C /usr/share/X11 -cJf /out/xkb.tar.xz --sort=name --mtime=@0 --owner=0 --group=0 \
        xkb/compat xkb/geometry xkb/keycodes xkb/rules xkb/symbols xkb/types
fi
