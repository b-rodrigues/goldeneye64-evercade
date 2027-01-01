# goldeneye64-evercade

Native GoldenEye 007 port for the Evercade VS-R, powered by [goldeneye-pc-port](https://github.com/jkdansereau/goldeneye-pc-port) and [EverSDK](https://github.com/JohnnyonFlame/EverSDK).

The flake fetches upstream commit `10862b4` and applies the series in `patches/`, adapting it for the Evercade VS-R (`armhf` 32-bit ARM, glibc 2.26, OpenGL ES 2.0 on Mali-450 MP, D-pad-only controllers, and Home/Menu overlay controls).

This repository contains build recipes and Evercade port patches, not a ROM (`*.z64`/`*.n64`/`*.v64`) or game assets. Unlike extracted-archive ports, `goldeneye-pc-port` reads the ROM at runtime from `special/ge007/data/ge007.ntsc-final.z64` (plus pre-generated 32-bit model/setup sidecars `pcmodels-ntsc-final/` and `pccg-ntsc-final/` once the ROM is supplied for asset conversion). Supply your own GoldenEye 007 (USA) ROM, and keep supplied ROMs, sidecars, saves, and compiled binaries out of git.

## Prerequisites

- Linux (`x86_64-linux` or `aarch64-linux`) with [Nix](https://nixos.org/) and flakes enabled (`nix --version`).
- Your own **GoldenEye 007 (USA)** big-endian ROM (`.z64`):
  - Expected SHA-1: `abe01e4aeb033b6c0836819f549c791b26cfde83`

## Building for Evercade VS-R (EverSD package)

1. Clone this repository and place your ROM at `rom/GoldenEye 007 (USA).z64`.

2. Build and package from the repository root:

   ```sh
   nix run .#package
   ```

   This verifies the ROM SHA-1, cross-compiles `ge007.arm` (`armhf` + OpenGL ES 2.0) using the pinned EverSDK toolchain, and packages everything (including the ROM) for EverSD.

   Outputs:
   - `build/eversd/` — ready-to-copy `game/` and `special/` directories
   - `build/goldeneye64-evercade-eversd.tar.gz` — deterministic tarball of `build/eversd/`

   To override the placeholder cover & banner art with a custom 8-bit binary PPM screenshot, pass it to the packaging script:

   ```sh
   ./scripts/make-eversd-package.sh path/to/screenshot.ppm
   ```

### Manual step-by-step build (works without the ROM)

```sh
nix build .#eversdk
nix develop
./scripts/build-evercade.sh
./scripts/make-eversd-package.sh --allow-missing-rom
```

### Desktop Linux GLES2 test build

```sh
nix develop
./scripts/build-desktop.sh
./build/desktop-gles2/ge007.x86_64 --version
```

Place `ge007.ntsc-final.z64` inside `data/` next to the working directory (or executable) to run and test the OpenGL ES 2.0 renderer and Evercade controls on desktop.

## Loading onto your EverSD card

> **Important:** Merge `game/` and `special/` directly into the **root** of your existing EverSD microSD card. Do **not** copy them inside a subfolder such as `eversd/`.

After copying, your EverSD card should contain:

```text
<EVERSD_ROOT>/
├── game/
│   ├── ge007                   # 0-byte EverSD native launcher pointer
│   ├── ge007.json              # Evercade menu metadata (romLaunchType: NATIVE, romCore: NULL)
│   ├── ge0070.png              # Box art (small)
│   ├── ge0070_hd.png           # Box art (HD)
│   ├── ge0070_1080.png         # Box art (1080p)
│   └── ge007_gamebanner.png    # Banner art
└── special/
    ├── ge007.sh                # EverSD launcher script (stages binary/libs to /tmp/ge007)
    └── ge007/
        ├── ge007.arm           # Compiled armhf binary
        ├── libSDL2-2.0.so.0    # Bundled EverSDK SDL2 library
        ├── libz.so.1           # Bundled EverSDK zlib library
        └── data/
            ├── ge007.ntsc-final.z64      # User-supplied GoldenEye 007 (USA) ROM
            ├── pcmodels-ntsc-final/      # Pre-converted 32-bit ARM model sidecars
            │   ├── pcmodels.bin
            │   └── manifest.csv
            └── pccg-ntsc-final/          # Pre-converted 32-bit ARM bg/stan/setup sidecars
                ├── pccg.bin
                └── manifest.csv
```

### Copy from tarball (Linux/macOS)

Replace `/path/to/eversd` with the mount point of your EverSD microSD card:

```sh
tar --no-same-owner --no-same-permissions -xzf build/goldeneye64-evercade-eversd.tar.gz -C /path/to/eversd
sync
```

### Updating an existing install

Extracting or copying the new `game/` and `special/` files over your existing EverSD card preserves your saves (`special/ge007/data/ge007.eep`) and settings (`special/ge007/data/ge007.ini`), as long as you do not delete `special/ge007/data/`.

### Troubleshooting / debug logging

Debug logging to `special/ge007/ge007.log` is **off by default**. To enable it, create an empty file named `debug` inside `special/ge007/` on the SD card:

```sh
touch /path/to/eversd/special/ge007/debug
```

Launch the game again; output is written to `special/ge007/ge007.log` (the previous log rotates to `special/ge007/ge007.prev.log`). Debug mode also enables `EVERCADE_PERF_LOG=1` (60-frame FPS / CPU / sync / swap breakdown) and logs `/proc/cpuinfo` and CPU governor. Delete `special/ge007/debug` when done to turn logging back off.

For crash backtraces with frame pointers, unwind tables, and minimal debug symbols, build with `EVERCADE_DIAGNOSTICS=ON ./scripts/build-evercade.sh` (defaults to `OFF` for release performance).

## Controls

### VS-R controls (d-pad pad, no stick)

Defaults use GoldenEye's `1.1 HONEY` stick role so D-pad movement and turning feel natural on a stick-less controller:

| VS-R | Game |
|---|---|
| D-pad | Move forward/back & Turn left/right (Aim in Aim mode / Menu navigation) |
| L1 | C-Left (Strafe Left) |
| R1 | C-Right (Strafe Right) |
| L2 | R (Aim Mode) |
| R2 | Z (Fire) |
| A | Use / Interact / Confirm |
| X | Reload |
| Y | Next Weapon |
| B | C-Down (Look Down / Crouch in gameplay / Cancel in menus) |
| Select | C-Up (Look Up / Zoom) |
| Start | Start (Pause / Watch menu) |
| Home / Menu | Open / close in-game Options Overlay (Resume Game, Exit Game, Settings) |
| Hold Select + Start (~1.5s) | Backup exit to Evercade menu |

If no SDL `GameController` mapping matches a connected pad on the VS-R, the raw-joystick fallback logs detected joysticks and inputs when debug logging is enabled (`special/ge007/debug`), and holding any two buttons for ~1.5s exits the game.

## Licensing

The original code, Nix build configuration, scripts, patches, and documentation written for this repository (`flake.nix`, `scripts/`, `patches/`, and `README.md`) are licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see [LICENSE](LICENSE).

All other code, tools, and assets in or referenced by this repository remain under their respective upstream licenses and terms:

- **Upstream sources** (`goldeneye-pc-port` and the GoldenEye 007 decompilation it builds on): governed by their respective upstream licenses and terms.
- **`EverSDK`** (pinned via `flake.nix` / `flake.lock`, providing the `armhf` toolchain and target libraries): governed by EverSDK's upstream license (GPLv2) and the respective licenses of the toolchain and libraries it builds.
- **Game ROMs and `artwork/`**: user-supplied GoldenEye 007 ROMs (`*.z64`) and related game artwork remain the property of their respective copyright holders and are not covered by the GPL-3.0 license.
