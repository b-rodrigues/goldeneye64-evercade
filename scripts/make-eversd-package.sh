#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
EVERSDK="${EVERSDK:-${ROOT_DIR}/result}"
BIN_SRC="${ROOT_DIR}/build/evercade-armhf/ge007.arm"
ROM_SRC="${ROOT_DIR}/rom/GoldenEye 007 (USA).z64"
SYSROOT_LIB="${EVERSDK}/toolchain/arm-linux-gnueabihf/sysroot/usr/lib"
STRIP="${EVERSDK}/toolchain/bin/arm-linux-gnueabihf-strip"
READELF="${EVERSDK}/toolchain/bin/arm-linux-gnueabihf-readelf"

OUT_DIR="${ROOT_DIR}/build/eversd"
TAR_PATH="${ROOT_DIR}/build/goldeneye64-evercade-eversd.tar.gz"
REQUIRE_ROM=0
ALLOW_MISSING_ROM=0
SCREENSHOT_SRC=""

for arg in "$@"; do
    case "$arg" in
        --require-rom)
            REQUIRE_ROM=1
            ;;
        --allow-missing-rom)
            ALLOW_MISSING_ROM=1
            ;;
        *)
            if [ -z "${SCREENSHOT_SRC}" ]; then
                SCREENSHOT_SRC="$arg"
            else
                echo "Unexpected argument: $arg" >&2
                exit 1
            fi
            ;;
    esac
done

if [ ! -f "${BIN_SRC}" ]; then
    echo "Missing armhf binary: ${BIN_SRC}" >&2
    echo "Run: ./scripts/build-evercade.sh (or nix run .#package)" >&2
    exit 1
fi

if [ ! -f "${SYSROOT_LIB}/libSDL2-2.0.so.0" ]; then
    echo "Missing EverSDK SDL2 library in ${SYSROOT_LIB}" >&2
    echo "Run: nix build .#eversdk" >&2
    exit 1
fi

if [ ! -f "${ROM_SRC}" ]; then
    if [ "${REQUIRE_ROM}" -eq 1 ] && [ "${ALLOW_MISSING_ROM}" -eq 0 ]; then
        echo "Missing ROM: ${ROM_SRC}" >&2
        exit 1
    fi
    echo "NOTE: ROM not found at '${ROM_SRC}'; creating EverSD package without ROM." >&2
    echo "      Place your USA ROM (SHA-1 abe01e4aeb033b6c0836819f549c791b26cfde83) at" >&2
    echo "      special/ge007/data/ge007.ntsc-final.z64 on the SD card (or in rom/ and rebuild)." >&2
fi

rm -rf "${OUT_DIR}"
mkdir -p "${OUT_DIR}/game" "${OUT_DIR}/special/ge007/data"

# EverSD NATIVE game placeholder + metadata
: > "${OUT_DIR}/game/ge007"
cat > "${OUT_DIR}/game/ge007.json" <<'JSON'
{
    "romFileName": "ge007",
    "romCore": "NULL",
    "romLaunchType": "NATIVE",
    "romTitle": "GoldenEye 007",
    "romPlatform": "Evercade",
    "romGenre": "First-Person Shooter",
    "romReleaseDate": "1997",
    "romPlayers": 4,
    "romDescription": "Native GoldenEye 007 port for Evercade VS-R.",
    "romMapping": {
        "a": "Use / Interact",
        "b": "C-Down (Look Down / Crouch)",
        "x": "Reload",
        "y": "Next Weapon",
        "dpad": "Move / Turn (Aim)",
        "select": "C-Up (Look Up / Zoom)",
        "start": "Start (Watch / Pause)",
        "l1": "C-Left (Strafe Left)",
        "l2": "R (Aim Mode)",
        "r1": "C-Right (Strafe Right)",
        "r2": "Z (Fire)"
    }
}
JSON

# Copy and strip target binary + EverSDK shared libraries
cp "${BIN_SRC}" "${OUT_DIR}/special/ge007/ge007.arm"
chmod 755 "${OUT_DIR}/special/ge007/ge007.arm"

BUNDLED_LIBS=(
    "usr/lib/libSDL2-2.0.so.0"
    "usr/lib/libz.so.1"
)
SYSROOT_ROOT="${EVERSDK}/toolchain/arm-linux-gnueabihf/sysroot"
for rel in "${BUNDLED_LIBS[@]}"; do
    lib="$(basename "${rel}")"
    if [ ! -f "${SYSROOT_ROOT}/${rel}" ]; then
        echo "Missing required EverSDK library: ${SYSROOT_ROOT}/${rel}" >&2
        exit 1
    fi
    cp -L "${SYSROOT_ROOT}/${rel}" "${OUT_DIR}/special/ge007/${lib}"
    chmod 755 "${OUT_DIR}/special/ge007/${lib}"
    if [ -x "${STRIP}" ]; then
        "${STRIP}" "${OUT_DIR}/special/ge007/${lib}"
    fi
done

if [ -x "${STRIP}" ]; then
    "${STRIP}" "${OUT_DIR}/special/ge007/ge007.arm"
fi

if ! command -v patchelf >/dev/null 2>&1; then
    echo "Missing required host tool: patchelf (run inside 'nix develop' or via 'nix run .#package')" >&2
    exit 1
fi
patchelf --set-rpath '$ORIGIN' "${OUT_DIR}/special/ge007/ge007.arm"

if [ -x "${READELF}" ]; then
    echo "==> DT_NEEDED (ge007.arm) <=="
    "${READELF}" -d "${OUT_DIR}/special/ge007/ge007.arm" | grep '(NEEDED)' || true
fi

# Stage ROM and 32-bit sidecar assets if available
ASSETS_DIR="${ROOT_DIR}/build/evercade-assets"
if [ -f "${ROM_SRC}" ]; then
    cp -f "${ROM_SRC}" "${OUT_DIR}/special/ge007/data/ge007.ntsc-final.z64"
    echo "Staged ROM -> special/ge007/data/ge007.ntsc-final.z64"
    for rel in \
        "pcmodels-ntsc-final/pcmodels.bin" \
        "pcmodels-ntsc-final/manifest.csv" \
        "pccg-ntsc-final/pccg.bin" \
        "pccg-ntsc-final/manifest.csv"; do
        if [ ! -f "${ASSETS_DIR}/${rel}" ]; then
            echo "Missing 32-bit sidecar asset: ${ASSETS_DIR}/${rel}" >&2
            echo "Run: ./scripts/build-evercade.sh (or nix run .#package)" >&2
            exit 1
        fi
        mkdir -p "${OUT_DIR}/special/ge007/data/$(dirname "${rel}")"
        cp -f "${ASSETS_DIR}/${rel}" "${OUT_DIR}/special/ge007/data/${rel}"
        echo "Staged sidecar -> special/ge007/data/${rel}"
    done
elif [ "${REQUIRE_ROM}" -eq 1 ] && [ "${ALLOW_MISSING_ROM}" -eq 0 ]; then
    echo "Missing ROM and 32-bit sidecars" >&2
    exit 1
fi

# Launcher script executed by EverSD for romFileName "ge007"
cat > "${OUT_DIR}/special/ge007.sh" <<'SH'
#!/bin/bash
_ge007_script="${BASH_SOURCE[0]:-$0}"
_ge007_script_dir="$(cd "$(dirname "${_ge007_script}")" && pwd)"
_ge007_sdcard="${_ge007_script_dir%/special}"
if [ "${_ge007_sdcard}" = "${_ge007_script_dir}" ]; then
    _ge007_sdcard="$(cd "${_ge007_script_dir}/.." && pwd)"
fi
_ge007_app_dir="${_ge007_sdcard}/special/ge007"

_ge007_rc=0
(
    set +x
    APP_DIR="${_ge007_app_dir}"
    RUN_DIR="/tmp/ge007"

    if [ -f "${APP_DIR}/debug" ]; then
        LOG_FILE="${APP_DIR}/ge007.log"
        if [ -f "${LOG_FILE}" ]; then
            mv -f "${LOG_FILE}" "${APP_DIR}/ge007.prev.log" 2>/dev/null || true
        fi
        export GE_DEBUG_LOG=1
        export EVERCADE_PERF_LOG=1
        exec > "${LOG_FILE}" 2>&1
        echo "=== goldeneye64-evercade launch $(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || true) ==="
        grep -E '^(processor|model name|Hardware|Features|CPU implementer|CPU architecture|CPU part)' /proc/cpuinfo 2>/dev/null | head -n 20 || true
        echo "governor=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo unknown)"
        if [ -f "${APP_DIR}/data/ge007.ini" ]; then
            echo "=== saved config video keys ==="
            grep -E '^(Fullscreen|Width|Height|VSync|FpsCap|MSAA|TextureFilter|Anisotropy|DrawDistance|LodDistance)' "${APP_DIR}/data/ge007.ini" 2>/dev/null || true
        fi
    else
        unset GE_DEBUG_LOG EVERCADE_PERF_LOG
        exec >/dev/null 2>&1
    fi

    cleanup() {
        rm -rf "${RUN_DIR}"
        sync
    }
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    mkdir -p "${RUN_DIR}"
    cp -f "${APP_DIR}/ge007.arm" "${RUN_DIR}/ge007.arm"
    for lib in "${APP_DIR}"/*.so*; do
        if [ -f "${lib}" ]; then
            cp -f "${lib}" "${RUN_DIR}/$(basename "${lib}")"
        fi
    done
    chmod +x "${RUN_DIR}/ge007.arm"

    if [ -f "${APP_DIR}/gamecontrollerdb.txt" ] && [ -z "${SDL_GAMECONTROLLERCONFIG_FILE:-}" ]; then
        export SDL_GAMECONTROLLERCONFIG_FILE="${APP_DIR}/gamecontrollerdb.txt"
    fi

    export GE007_HOME="${APP_DIR}"
    cd "${APP_DIR}" || exit 1
    unset LD_PRELOAD
    export LD_LIBRARY_PATH="${RUN_DIR}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

    "${RUN_DIR}/ge007.arm"
) || _ge007_rc=$?

unset _ge007_script _ge007_script_dir _ge007_sdcard _ge007_app_dir
return "${_ge007_rc}" 2>/dev/null || exit "${_ge007_rc}"
SH
chmod +x "${OUT_DIR}/special/ge007.sh"

# Copy checked-in EverSD artwork PNGs when available, otherwise generate from PPM/placeholder
ARTWORK_DIR="${ROOT_DIR}/artwork"
if [ -z "${SCREENSHOT_SRC}" ] \
    && [ -f "${ARTWORK_DIR}/ge0070_1080.png" ] \
    && [ -f "${ARTWORK_DIR}/ge0070_hd.png" ] \
    && [ -f "${ARTWORK_DIR}/ge0070.png" ] \
    && [ -f "${ARTWORK_DIR}/ge007_gamebanner.png" ]; then
    cp -f "${ARTWORK_DIR}/ge0070_1080.png" \
          "${ARTWORK_DIR}/ge0070_hd.png" \
          "${ARTWORK_DIR}/ge0070.png" \
          "${ARTWORK_DIR}/ge007_gamebanner.png" \
          "${OUT_DIR}/game/"
else
python3 - "${OUT_DIR}/game" "${SCREENSHOT_SRC}" <<'PY'
import math, os, struct, sys, zlib

out_dir = sys.argv[1]
src_ppm = sys.argv[2]

def write_png(path, w, h, rgb_rows):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    raw = b"".join(b"\x00" + row for row in rgb_rows)
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))

src_w = src_h = 0
src_rgb = None
if src_ppm:
    if not os.path.isfile(src_ppm):
        sys.exit(f"Screenshot file not found: {src_ppm}")
    with open(src_ppm, "rb") as f:
        tokens = []
        while len(tokens) < 4:
            line = f.readline()
            if not line:
                sys.exit(f"Truncated PPM header: {src_ppm}")
            line = line.split(b"#", 1)[0]
            tokens.extend(line.split())
        if tokens[0] != b"P6" or int(tokens[3]) != 255:
            sys.exit(f"Expected 8-bit binary PPM (P6, maxval 255): {src_ppm}")
        src_w, src_h = int(tokens[1]), int(tokens[2])
        src_rgb = f.read(src_w * src_h * 3)
        if len(src_rgb) < src_w * src_h * 3:
            sys.exit(f"Truncated PPM pixel data: {src_ppm}")

def make_resized(w, h):
    if src_rgb is None:
        # Clean 007 gunbarrel-inspired gold/dark placeholder art
        cx, cy = w * 0.5, h * 0.5
        r_inner = min(w, h) * 0.24
        r_outer = min(w, h) * 0.29
        r_band = max(4.0, min(w, h) * 0.03)
        rows = []
        for y in range(h):
            dy = y - cy
            row = bytearray(w * 3)
            for x in range(w):
                dx = x - cx
                dist = math.hypot(dx, dy)
                if dist < r_inner:
                    c = (158, 22, 22)
                elif dist < r_outer:
                    c = (212, 175, 55)
                elif abs(dy) < r_band or abs(dx) < r_band:
                    c = (32, 32, 36)
                else:
                    c = (16, 18, 22)
                row[x * 3 : x * 3 + 3] = bytes(c)
            rows.append(bytes(row))
        return rows
    if src_w * h >= w * src_h:
        crop_h, crop_w = src_h, max(1, (src_h * w) // h)
        x0, y0 = (src_w - crop_w) // 2, 0
    else:
        crop_w, crop_h = src_w, max(1, (src_w * h) // w)
        x0, y0 = 0, (src_h - crop_h) // 2
    rows = []
    for y in range(h):
        sy = min(src_h - 1, y0 + (y * crop_h) // h)
        srow = sy * src_w * 3
        row = bytearray(w * 3)
        for x in range(w):
            sx = min(src_w - 1, x0 + (x * crop_w) // w)
            off = srow + sx * 3
            row[x * 3 : x * 3 + 3] = src_rgb[off : off + 3]
        rows.append(bytes(row))
    return rows

targets = [
    ("ge0070_1080.png", 474, 666),
    ("ge0070_hd.png", 260, 358),
    ("ge0070.png", 112, 157),
    ("ge007_gamebanner.png", 1920, 551),
]
for name, w, h in targets:
    write_png(os.path.join(out_dir, name), w, h, make_resized(w, h))
PY
fi

tar -C "${OUT_DIR}" --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --mode='u+rwX,go+rX,go-w' -cf - . | gzip -n > "${TAR_PATH}"
echo "Created EverSD launch directory: ${OUT_DIR}"
echo "Created EverSD tarball:          ${TAR_PATH}"
ls -lh "${TAR_PATH}" "${OUT_DIR}/game" "${OUT_DIR}/special" "${OUT_DIR}/special/ge007"
