#!/bin/sh
# Build the vendored headless X server and keyboard compiler for both architectures.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
WORK=${1:-"$ROOT/.agentwork/xlibre-rebuild"}
mkdir -p "$WORK"
WORK=$(CDPATH= cd -- "$WORK" && pwd)
if [ -e "$WORK/xserver" ]; then
    echo 'Use a fresh XLibre build directory.' >&2
    exit 1
fi
set -- $(python3 - "$ROOT/tools/portable/sources.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as lock:
    source = json.load(lock)["xlibre"]
print(source["url"], source["tag"], source["commit"])
PY
)
git clone --depth 1 --branch "$2" "$1" "$WORK/xserver"
test "$(git -C "$WORK/xserver" rev-parse HEAD)" = "$3"
git -C "$WORK/xserver" apply "$ROOT/tools/portable/xlibre-standalone.patch"

image="aurora-xlibre-build:${2#xlibre-xserver-}"
mkdir "$WORK/docker-context"
docker build -f "$ROOT/tools/portable/xlibre.Dockerfile" -t "$image" "$WORK/docker-context"
for arch in x86_64 aarch64; do
    docker run --rm --network none \
        --mount "type=bind,src=$WORK/xserver,dst=/input,readonly" \
        --mount "type=bind,src=$ROOT/tools/portable/build-xlibre.sh,dst=/build-xlibre.sh,readonly" \
        "$image" sh -c 'sh /build-xlibre.sh "$1" >&2 && tar -C /out -cf - .' sh "$arch" \
        > "$WORK/$arch.tar" 2> "$WORK/$arch.log" || { tail -80 "$WORK/$arch.log"; exit 1; }
    mkdir "$WORK/$arch"
    tar -xf "$WORK/$arch.tar" -C "$WORK/$arch"
done

python3 - "$ROOT" "$WORK" <<'PY'
import sys
from pathlib import Path

root, work = map(Path, sys.argv[1:])
sys.path.insert(0, str(root / "tools/portable"))
from package import audit_elf

for arch, machine in (("x86_64", 62), ("aarch64", 183)):
    for binary in ("Xvfb", "xkbcomp"):
        path = work / arch / "bin" / binary
        audit_elf(path, machine=machine)
        print(f"{arch}/{binary}: static ELF verified")
PY
for arch in x86_64 aarch64; do
    mkdir -p "$ROOT/vendor/$arch/bin"
    install -m 755 "$WORK/$arch/bin/Xvfb" "$WORK/$arch/bin/xkbcomp" "$ROOT/vendor/$arch/bin/"
done
mkdir -p "$ROOT/vendor/share" "$ROOT/vendor/licenses/xlibre"
install -m 644 "$WORK/x86_64/xkb.tar.xz" "$ROOT/vendor/share/"
install -m 644 "$WORK/x86_64/licenses/"* "$ROOT/vendor/licenses/xlibre/"
