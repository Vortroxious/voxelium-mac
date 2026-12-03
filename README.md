# Voxelium for Mac (working name)

A Minecraft: Java Edition launcher for macOS (Apple Silicon first, Intel second). It has its own OpenGL layer, VXGL, so Iris and OptiFine shader packs can use OpenGL 4.3+ features (compute shaders, SSBOs) that Apple's OpenGL 4.1 lacks.

**Status:** M1. The launcher installs and launches vanilla Minecraft on Apple's OpenGL, with the Voxelium for iOS design. The GL layer comes in M2. Read [PLAN.md](PLAN.md) and [docs/RESEARCH_TRANSLATION_LAYERS.md](docs/RESEARCH_TRANSLATION_LAYERS.md). The living docs are [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) and [docs/KNOWN_ISSUES.md](docs/KNOWN_ISSUES.md).

This folder is an APFS disk image on the SanDisk drive. To mount it:

```bash
diskutil image attach --mountPoint /Volumes/SanDisk/MinecraftLauncher /Volumes/SanDisk/MinecraftLauncher.sparsebundle
```

## Building and running

Every build output, cache and game file stays inside this folder. Always run the scripts with bash:

```bash
bash scripts/swift.sh test
```

```bash
bash scripts/run-app.sh
```

```bash
bash scripts/vxl.sh launch 26.3
```

- `swift.sh test` runs the LauncherCore tests.
- `run-app.sh` builds `build/app/Voxelium.app` and runs it with its data in `game/`.
- `vxl.sh` is the command-line launcher. Its commands include `list-versions`, `install <id> [--mirror DIR]`, `java`, `login`, `whoami` and `launch <id> [--dry-run]`.
- `build-mesa.sh` and `test-layer.sh` build Mesa (Zink + KosmicKrisp) and run the GL conformance test.

Not affiliated with Mojang or Microsoft. Game files are downloaded from Mojang and never redistributed.
