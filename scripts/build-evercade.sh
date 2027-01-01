#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GE_DIR="${ROOT_DIR}/build/src"
EVERSDK="${EVERSDK:-${ROOT_DIR}/result}"
GOLDENEYE_SRC="${GOLDENEYE_SRC:-}"

if [ ! -d "${EVERSDK}/toolchain" ]; then
    echo "Missing EverSDK toolchain at ${EVERSDK}/toolchain (run 'nix build .#eversdk' or set EVERSDK)" >&2
    exit 1
fi

if [ -z "${GOLDENEYE_SRC}" ] || [ ! -d "${GOLDENEYE_SRC}" ]; then
    echo "Missing GOLDENEYE_SRC (run inside 'nix develop' or via 'nix run .#package')" >&2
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

ARMHF_BUILD="${ROOT_DIR}/build/evercade-armhf"
TOOLCHAIN_FILE="${ARMHF_BUILD}/armhf-toolchain.cmake"
mkdir -p "${ARMHF_BUILD}"

cat > "${TOOLCHAIN_FILE}" <<CMAKE
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR arm)
set(TARGET_ABI "linux-gnueabihf")

set(EVERSDK_TOOLCHAIN "${EVERSDK}/toolchain")
set(CMAKE_SYSROOT "\${EVERSDK_TOOLCHAIN}/arm-linux-gnueabihf/sysroot")
set(CMAKE_C_COMPILER   "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-gcc")
set(CMAKE_CXX_COMPILER "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-g++")
# Use -mfpu=fp-armv8 (hardware VFPv5 without NEON auto-vectorization) so GCC does
# not emit alignment-trapping NEON vld1/vst1 :64/:128 instructions against
# 4-byte-aligned N64 DRAM display-list/model/level buffers (SIGBUS BUS_ADRALN).
set(CMAKE_C_FLAGS_INIT   "-mcpu=cortex-a53 -mfpu=fp-armv8 -mfloat-abi=hard")
set(CMAKE_CXX_FLAGS_INIT "-mcpu=cortex-a53 -mfpu=fp-armv8 -mfloat-abi=hard")
set(CMAKE_AR                  "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-gcc-ar" CACHE FILEPATH "ar")
set(CMAKE_RANLIB              "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-gcc-ranlib" CACHE FILEPATH "ranlib")
set(CMAKE_C_COMPILER_AR       "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-gcc-ar" CACHE FILEPATH "c-ar")
set(CMAKE_CXX_COMPILER_AR     "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-gcc-ar" CACHE FILEPATH "cxx-ar")
set(CMAKE_C_COMPILER_RANLIB   "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-gcc-ranlib" CACHE FILEPATH "c-ranlib")
set(CMAKE_CXX_COMPILER_RANLIB "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-gcc-ranlib" CACHE FILEPATH "cxx-ranlib")
set(CMAKE_LINKER       "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-ld" CACHE FILEPATH "linker")
set(CMAKE_OBJCOPY      "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-objcopy" CACHE FILEPATH "objcopy")
set(CMAKE_STRIP        "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-strip" CACHE FILEPATH "strip")
set(CMAKE_CPP          "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-cpp" CACHE FILEPATH "cpp")
set(PKG_CONFIG_EXECUTABLE "\${EVERSDK_TOOLCHAIN}/bin/\${CMAKE_SYSTEM_PROCESSOR}-\${TARGET_ABI}-pkg-config")
set(ENV{PKG_CONFIG_EXECUTABLE} "\${PKG_CONFIG_EXECUTABLE}")

set(CMAKE_FIND_ROOT_PATH "\${CMAKE_SYSROOT}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
CMAKE

# Invalidate CMake cache when toolchain flags or diagnostics mode change so
# CMAKE_*_FLAGS_INIT and IPO settings are always applied.
EVERCADE_DIAGNOSTICS="${EVERCADE_DIAGNOSTICS:-OFF}"
TOOLCHAIN_STAMP="${ARMHF_BUILD}/.toolchain-stamp"
TOOLCHAIN_SIG="$(sha256sum "${TOOLCHAIN_FILE}" | awk '{print $1}')-diag=${EVERCADE_DIAGNOSTICS}"
if [ ! -f "${TOOLCHAIN_STAMP}" ] || [ "$(cat "${TOOLCHAIN_STAMP}")" != "${TOOLCHAIN_SIG}" ]; then
    rm -rf "${ARMHF_BUILD}/CMakeCache.txt" "${ARMHF_BUILD}/CMakeFiles"
    printf '%s\n' "${TOOLCHAIN_SIG}" > "${TOOLCHAIN_STAMP}"
fi

echo "==> Cross-compiling GoldenEye 007 for Evercade VS-R (armhf, GLES2) <=="
# Clear host compiler env vars from Nix stdenv/shellHook so cross-compile uses the toolchain file cleanly.
env -u CC -u CXX -u LD -u PKG_CONFIG_PATH -u PKG_CONFIG_LIBDIR \
    cmake -S "${GE_DIR}" -B "${ARMHF_BUILD}" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="${TOOLCHAIN_FILE}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DTARGET_EVERCADE=ON \
    -DEVERCADE_DEVICE=ON \
    -DEVERCADE_DIAGNOSTICS="${EVERCADE_DIAGNOSTICS}" \
    -DUSE_OPENGLES2=ON \
    -DROMID=ntsc-final \
    -DGE_BUILD_HASH=10862b4 \
    -DPython3_EXECUTABLE="$(command -v python3)"

cmake --build "${ARMHF_BUILD}" -j"$(nproc)"
echo "==> Built Evercade armhf binary: ${ARMHF_BUILD}/ge007.arm <=="

ROM_SRC="${ROOT_DIR}/rom/GoldenEye 007 (USA).z64"
if [ -f "${ROM_SRC}" ]; then
    ASSETS_DIR="${ROOT_DIR}/build/evercade-assets"
    mkdir -p "${ASSETS_DIR}/pcmodels-ntsc-final" "${ASSETS_DIR}/pccg-ntsc-final"
    echo "==> Generating 32-bit ARM (--ptr32) sidecar assets <=="
    (
        cd "${GE_DIR}"
        python3 tools_pc/d43_emit.py ntsc-final --ptr32 --rom "${ROM_SRC}" --out "${ASSETS_DIR}/pcmodels-ntsc-final"
        python3 tools_pc/d69_emit.py ntsc-final --ptr32 --rom "${ROM_SRC}" --out "${ASSETS_DIR}/pccg-ntsc-final"
        python3 tools_pc/d88_emit.py ntsc-final --ptr32 --regen --rom "${ROM_SRC}" --out "${ASSETS_DIR}/pccg-ntsc-final"
    )
    echo "==> Sidecar assets ready in: ${ASSETS_DIR} <=="
fi
