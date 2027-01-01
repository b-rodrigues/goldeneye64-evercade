#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GE_DIR="${ROOT_DIR}/build/src"
GOLDENEYE_SRC="${GOLDENEYE_SRC:-}"

if [ -z "${GOLDENEYE_SRC}" ] || [ ! -d "${GOLDENEYE_SRC}" ]; then
    echo "Missing GOLDENEYE_SRC (run inside 'nix develop')" >&2
    exit 1
fi

# Writable copy of the patched source, refreshed when the store path changes.
STAMP="${GE_DIR}/.source-path"
if [ ! -f "${STAMP}" ] || [ "$(cat "${STAMP}")" != "${GOLDENEYE_SRC}" ]; then
    rm -rf "${GE_DIR}"
    mkdir -p "${GE_DIR}"
    cp -r "${GOLDENEYE_SRC}/." "${GE_DIR}/"
    chmod -R u+w "${GE_DIR}"
    printf '%s\n' "${GOLDENEYE_SRC}" > "${STAMP}"
fi

DESKTOP_BUILD="${ROOT_DIR}/build/desktop-gles2"
echo "==> Building GoldenEye 007 for Desktop Linux (GLES2, TARGET_EVERCADE) <=="
cmake -S "${GE_DIR}" -B "${DESKTOP_BUILD}" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DTARGET_EVERCADE=ON \
    -DUSE_OPENGLES2=ON \
    -DROMID=ntsc-final \
    -DGE_BUILD_HASH=10862b4 \
    -DPython3_EXECUTABLE="$(command -v python3)"

cmake --build "${DESKTOP_BUILD}" -j"$(nproc)"
echo "==> Built desktop GLES2 binary: ${DESKTOP_BUILD}/ge007.x86_64 <=="
