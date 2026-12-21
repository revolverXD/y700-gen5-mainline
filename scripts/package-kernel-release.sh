#!/usr/bin/env bash
# Package clean, redistributable GPL-2.0 kernel release artifacts for Lenovo Legion Y700 Gen 5 (TB323FU).
# Zero proprietary vendor firmware blobs are permitted in either the modules tree or the embedded initramfs.
#
# Usage:
#   scripts/package-kernel-release.sh --kernel-out <dir> --modules-out <dir> [--initramfs <file>] [--config <file>] [--out-dir <dir>]
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)

KERNEL_OUT=""
MODULES_OUT=""
INITRAMFS=""
CONFIG=""
OUT_DIR=""

usage() {
    cat >&2 <<'EOF'
Usage:
  scripts/package-kernel-release.sh --kernel-out <dir> --modules-out <dir> [options]

Package redistributable GPL-2.0 kernel Image, Image.gz, DTB, sanitized .config,
and stripped modules tarball into a release directory with SHA256SUMS. Aborts if
required Y700 modules are missing, vermagic mismatches, or any proprietary vendor
firmware blobs are detected.

Options:
  --kernel-out <dir>    Kernel build output directory (make O=...)
  --modules-out <dir>   Staging root from modules_install (contains lib/modules/<release>)
  --initramfs <file>    Optional .cpio.gz initramfs embedded in Image (audited for zero vendor firmware)
  --config <file>       Kernel config file (default: <kernel-out>/.config)
  --out-dir <dir>       Output directory (default: <repo>/out/release-<release>)
  -h, --help            Show this help message
EOF
    exit 2
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --kernel-out)
            KERNEL_OUT=${2:?missing --kernel-out value}
            shift 2
            ;;
        --modules-out)
            MODULES_OUT=${2:?missing --modules-out value}
            shift 2
            ;;
        --initramfs)
            INITRAMFS=${2:?missing --initramfs value}
            shift 2
            ;;
        --config)
            CONFIG=${2:?missing --config value}
            shift 2
            ;;
        --out-dir)
            OUT_DIR=${2:?missing --out-dir value}
            shift 2
            ;;
        -h|--help)
            usage
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage
            ;;
    esac
done

[ -n "$KERNEL_OUT" ] && [ -d "$KERNEL_OUT" ] || { echo "Error: --kernel-out dir not found: $KERNEL_OUT" >&2; exit 1; }
[ -n "$MODULES_OUT" ] && [ -d "$MODULES_OUT" ] || { echo "Error: --modules-out dir not found: $MODULES_OUT" >&2; exit 1; }

KERNEL_OUT=$(cd "$KERNEL_OUT" && pwd)
MODULES_OUT=$(cd "$MODULES_OUT" && pwd)

RELEASE_FILE="$KERNEL_OUT/include/config/kernel.release"
[ -s "$RELEASE_FILE" ] || { echo "Error: missing kernel.release at $RELEASE_FILE" >&2; exit 1; }
RELEASE=$(tr -d '[:space:]' < "$RELEASE_FILE")
[ -n "$RELEASE" ] || { echo "Error: empty kernel.release in $RELEASE_FILE" >&2; exit 1; }

IMAGE_RAW="$KERNEL_OUT/arch/arm64/boot/Image"
IMAGE_GZ="$KERNEL_OUT/arch/arm64/boot/Image.gz"
DTB_SRC="$KERNEL_OUT/arch/arm64/boot/dts/qcom/kaanapali-lenovo-baldur-display.dtb"

[ -s "$IMAGE_RAW" ] || { echo "Error: missing kernel image: $IMAGE_RAW" >&2; exit 1; }
[ -s "$IMAGE_GZ" ] || { echo "Error: missing compressed kernel image: $IMAGE_GZ" >&2; exit 1; }
[ -s "$DTB_SRC" ] || { echo "Error: missing DTB: $DTB_SRC" >&2; exit 1; }

# Verify raw Image header magic and embedded Linux version banner.
python3 - "$IMAGE_RAW" "$RELEASE" <<'PY'
import sys

img_path, release = sys.argv[1], sys.argv[2]
data = open(img_path, "rb").read()
if data[56:60] != b"ARM\x64":
    sys.exit(f"Error: {img_path} does not have arm64 Image magic")
needle = f"Linux version {release} ".encode("ascii")
if needle not in data:
    sys.exit(f"Error: banner {needle!r} not found in {img_path}")
PY

MOD_SRC="$MODULES_OUT/lib/modules/$RELEASE"
[ -d "$MOD_SRC/kernel" ] || { echo "Error: missing module tree: $MOD_SRC/kernel" >&2; exit 1; }
[ -s "$MOD_SRC/modules.dep" ] || { echo "Error: missing modules.dep: $MOD_SRC/modules.dep" >&2; exit 1; }

REQUIRED_MODS=(
    "nt36536_ts"
    "ath12k"
    "qcom_q6v5_pas"
    "fastrpc"
    "snd-soc-aw882xx"
    "qcom-iris"
)
for mod in "${REQUIRED_MODS[@]}"; do
    grep -qE "(^|/)${mod}\.ko:" "$MOD_SRC/modules.dep" || {
        echo "Error: missing required module in modules.dep: ${mod}.ko" >&2
        exit 1
    }
done

if command -v modinfo >/dev/null 2>&1; then
    for vm_mod in "fastrpc" "snd-soc-aw882xx" "qcom-iris" "nt36536_ts"; do
        mod_rel=$(grep -m1 -oE "[^ :]*${vm_mod}\.ko" "$MOD_SRC/modules.dep" || true)
        [ -n "$mod_rel" ] || { echo "Error: could not resolve path for ${vm_mod}.ko" >&2; exit 1; }
        vermagic=$(modinfo -F vermagic "$MOD_SRC/$mod_rel" 2>/dev/null || true)
        case "$vermagic" in
            "$RELEASE "*) ;;
            *)
                echo "Error: vermagic mismatch on $mod_rel: got '$vermagic', expected prefix '$RELEASE '" >&2
                exit 1
                ;;
        esac
    done
fi

if [ -n "$INITRAMFS" ]; then
    [ -s "$INITRAMFS" ] || { echo "Error: initramfs file not found: $INITRAMFS" >&2; exit 1; }
    CPIO_LIST=$(gzip -dc "$INITRAMFS" | cpio -t 2>/dev/null)
    if ! printf '%s\n' "$CPIO_LIST" | grep -qx "lib/modules/${RELEASE}.sqfs"; then
        echo "Error: initramfs is missing lib/modules/${RELEASE}.sqfs" >&2
        exit 1
    fi
    # Refuse any firmware entry other than open-source regulatory.db(.p7s).
    BAD_FW=$(printf '%s\n' "$CPIO_LIST" | awk '
        /^lib\/firmware\// {
            if ($0 != "lib/firmware/regulatory.db" && $0 != "lib/firmware/regulatory.db.p7s") print
        }
        /\.(mbn|fw|elf)$/ { print }
    ')
    if [ -n "$BAD_FW" ]; then
        echo "Error: refusing to release initramfs containing proprietary firmware:" >&2
        printf '%s\n' "$BAD_FW" >&2
        exit 1
    fi
fi

if [ -z "$CONFIG" ]; then
    CONFIG="$KERNEL_OUT/.config"
fi
[ -s "$CONFIG" ] || { echo "Error: missing config file: $CONFIG" >&2; exit 1; }

command -v zstd >/dev/null 2>&1 || { echo "Error: zstd is required on PATH" >&2; exit 1; }
command -v sha256sum >/dev/null 2>&1 || { echo "Error: sha256sum is required on PATH" >&2; exit 1; }

[ -n "$OUT_DIR" ] || OUT_DIR="$REPO_ROOT/out/release-$RELEASE"
mkdir -p "$OUT_DIR"
OUT_DIR=$(cd "$OUT_DIR" && pwd)

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

mkdir -p "$TMP_DIR/lib/modules"
cp -a "$MOD_SRC" "$TMP_DIR/lib/modules/$RELEASE"
STAGED_MOD="$TMP_DIR/lib/modules/$RELEASE"

# Strip host build/source symlinks so no build machine paths leak into the tarball.
rm -f "$STAGED_MOD/build" "$STAGED_MOD/source"

# Safety scan: refuse to package any proprietary firmware blobs or lib/firmware directories.
FW_HITS=$(find "$TMP_DIR" \( -path '*/lib/firmware' -o -path '*/lib/firmware/*' -o -name 'gen80200_*' -o -name 'novatek_ts_fw*' -o -name '*.mbn' -o -name '*.elf' -o -name '*.fw' \) -print)
if [ -n "$FW_HITS" ]; then
    echo "Error: refusing to package proprietary firmware entries:" >&2
    printf '%s\n' "$FW_HITS" >&2
    exit 1
fi

IMG_OUT="Image-$RELEASE"
IMG_GZ_OUT="Image-$RELEASE.gz"
DTB_OUT="kaanapali-lenovo-baldur-display.dtb"
MOD_TAR="modules-$RELEASE.tar.zst"
CFG_OUT="config-$RELEASE"

tar --sort=name --owner=0 --group=0 --numeric-owner -C "$TMP_DIR" -cf - "lib/modules/$RELEASE" \
    | zstd -f -19 -T0 -q -o "$OUT_DIR/$MOD_TAR"

cp "$IMAGE_RAW" "$OUT_DIR/$IMG_OUT"
cp "$IMAGE_GZ" "$OUT_DIR/$IMG_GZ_OUT"
cp "$DTB_SRC" "$OUT_DIR/$DTB_OUT"
# Sanitize runner/host absolute path in CONFIG_INITRAMFS_SOURCE.
sed 's|^CONFIG_INITRAMFS_SOURCE=.*|CONFIG_INITRAMFS_SOURCE=""|' "$CONFIG" > "$OUT_DIR/$CFG_OUT"

(
    cd "$OUT_DIR"
    LC_ALL=C sha256sum "$IMG_OUT" "$IMG_GZ_OUT" "$DTB_OUT" "$MOD_TAR" "$CFG_OUT" > SHA256SUMS
)

echo "== Packaged release artifacts for $RELEASE in $OUT_DIR =="
ls -lh "$OUT_DIR/$IMG_OUT" "$OUT_DIR/$IMG_GZ_OUT" "$OUT_DIR/$DTB_OUT" "$OUT_DIR/$MOD_TAR" "$OUT_DIR/$CFG_OUT" "$OUT_DIR/SHA256SUMS"
echo ""
echo "== SHA256SUMS =="
cat "$OUT_DIR/SHA256SUMS"
