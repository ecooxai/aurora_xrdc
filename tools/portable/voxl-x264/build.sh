#!/bin/sh
# Run in the pinned Debian build container. /input is a verified, patched checkout.
set -eu
mkdir -p /build /prefix /out
cp -R /input/x264 /input/ffmpeg-7.1.3 /build/
cd /build/x264
./configure --prefix=/prefix --enable-static --disable-cli --disable-opencl --bit-depth=8 --chroma-format=420
make -j "${JOBS:-4}"
make install

cd /build/ffmpeg-7.1.3
export PKG_CONFIG_PATH=/prefix/lib/pkgconfig
./configure --prefix=/prefix --enable-static --disable-shared --disable-everything \
    --disable-autodetect --disable-doc --disable-debug --disable-network \
    --disable-ffprobe --disable-ffplay --enable-gpl --enable-libx264 --enable-libxcb \
    --enable-indev=xcbgrab,lavfi --enable-demuxer=rawvideo --enable-decoder=rawvideo,wrapped_avframe \
    --enable-encoder=libx264,wrapped_avframe --enable-muxer=h264,null \
    --enable-protocol=file,pipe --enable-bsf=h264_metadata \
    --enable-filter=color,format,scale --pkg-config-flags=--static --extra-ldflags=-static
make -j "${JOBS:-4}" ffmpeg
strip -o /out/ffmpeg-voxl ffmpeg
cp /build/x264/COPYING /out/x264-COPYING
for package in libc6-dev libxcb1-dev libxcb-shm0-dev libxcb-xfixes0-dev libxcb-shape0-dev libxau-dev libxdmcp-dev; do
    cp -L "/usr/share/doc/$package/copyright" "/out/$package-COPYRIGHT"
done
