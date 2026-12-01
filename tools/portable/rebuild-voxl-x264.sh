#!/bin/sh
# Rebuild only the statically linked Voxl encoder. The regular FFmpeg is separate.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
work=${1:-"$root/.agentwork/voxl-rebuild"}
mkdir -p "$work"
work=$(CDPATH= cd -- "$work" && pwd)
if [ -e "$work/x264" ] || [ -e "$work/ffmpeg-7.1.3" ]; then
    echo 'Use a fresh Voxl build directory.' >&2
    exit 1
fi
set -- $(python3 - "$root/tools/portable/sources.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as source:
    pins = json.load(source)
print(pins["voxl_x264"]["x264_url"], pins["voxl_x264"]["x264_commit"],
      pins["source_archives_sha256"]["ffmpeg.tar.xz"])
PY
)
patches=$root/tools/portable/voxl-x264
git clone --quiet --no-checkout "$1" "$work/x264"
git -C "$work/x264" checkout --quiet --detach "$2"
test "$(git -C "$work/x264" rev-parse HEAD)" = "$2"
for patch in "$patches"/000*.patch; do
    git -C "$work/x264" apply "$patch"
done
curl -fsSL --retry 2 -o "$work/ffmpeg-7.1.3.tar.xz" https://ffmpeg.org/releases/ffmpeg-7.1.3.tar.xz
printf '%s  %s\n' "$3" "$work/ffmpeg-7.1.3.tar.xz" | sha256sum -c -
tar -xJf "$work/ffmpeg-7.1.3.tar.xz" -C "$work"
patch -d "$work/ffmpeg-7.1.3" -p1 < "$patches/ffmpeg-damage-map.diff"

mkdir "$work/context"
docker build -f "$patches/Dockerfile" -t aurora-voxl-build "$work/context"
docker run --rm --network none \
    --mount "type=bind,src=$work,dst=/input,readonly" \
    --mount "type=bind,src=$patches/build.sh,dst=/build-voxl.sh,readonly" \
    aurora-voxl-build sh -c 'sh /build-voxl.sh >&2 && tar -C /out -cf - .' \
    > "$work/artifacts.tar" 2> "$work/build.log" || { tail -80 "$work/build.log"; exit 1; }
mkdir "$work/artifacts"
tar -xf "$work/artifacts.tar" -C "$work/artifacts"
python3 - "$root" "$work/artifacts/ffmpeg-voxl" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]) / "tools/portable"))
from package import audit_elf
print(audit_elf(Path(sys.argv[2])))
PY
install -m 755 "$work/artifacts/ffmpeg-voxl" "$root/vendor/x86_64/bin/"
license_dir=$root/vendor/licenses/voxl-x264
mkdir -p "$license_dir"
install -m 644 "$work/artifacts/"*COPYRIGHT "$work/artifacts/x264-COPYING" "$license_dir/"
