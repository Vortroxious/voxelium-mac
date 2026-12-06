# Voxelium for Mac (working name)

A Minecraft: Java Edition launcher for macOS (Apple Silicon first, Intel second). It has its own OpenGL layer, VXGL, so Iris and OptiFine shader packs can use OpenGL 4.3+ features (compute shaders, SSBOs) that Apple's OpenGL 4.1 lacks.

**Status:** M2 in progress. The launcher installs and launches vanilla Minecraft with the Voxelium for iOS design, on Apple's OpenGL 4.1 or, for versions up to 1.21.11, on the GL layer (OpenGL 4.6 through Zink on Metal; Settings → Renderer). Read [PLAN.md](PLAN.md) and [docs/RESEARCH_TRANSLATION_LAYERS.md](docs/RESEARCH_TRANSLATION_LAYERS.md). The living docs are [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) and [docs/KNOWN_ISSUES.md](docs/KNOWN_ISSUES.md).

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
- `vxl.sh` is the command-line launcher. Its commands include `list-versions`, `install <id> [fabric|quilt|forge|neoforge] [--mirror DIR]`, `java`, `login`, `whoami`, `setup-loader <id>` (runs a Forge/NeoForge version's installer processors; `launch` also does it), `mod-add <id> <modrinth-project>…` and `launch <id> [--dry-run] [--jvm "<java options>"]`.
- `build-mesa.sh` and `test-layer.sh` build Mesa (Zink + KosmicKrisp) and run the GL conformance test.
- `build-glfw.sh` builds the patched GLFW 3.5.1 (`patches/glfw/`); `package-layer.sh` puts it and Mesa together in `build/vxgl/`, which `build-app.sh` copies into the app.
- `build-sdl3.sh` builds the patched SDL 3.4.22 (`patches/sdl3/`) for 26.x; `package-layer.sh` adds it to the layer too.
- `fetch-moltenvk.sh` downloads MoltenVK 1.4.2 (checked by SHA-256) for backend C; `package-layer.sh` adds it to the layer when present.
- Intel: `build-mesa.sh x86_64` cross-compiles Zink and EGL (no KosmicKrisp) for x86_64; with it built, `build-dmg.sh` makes a universal app (`VXL_ARCHS` picks the architectures for `build-app.sh` too). `ARCH=x86_64` runs `test-glfw.sh` and `test-sdl.sh` on the Intel builds under Rosetta. `side-by-side.sh` remakes `docs/screenshots/`.
- `test-glfw.sh` and `test-sdl.sh` open a window through the patched GLFW and SDL3: stock, on the layer, and on the layer over MoltenVK when it is packaged (`test-layer.sh` likewise runs the conformance test on backend C); `test-lwjgl.sh` does the same through Minecraft 1.21.11's LWJGL (GLFW) and 26.3's (SDL3) (needs a JDK for `javac`).
- `watch-game.sh` logs a running Minecraft's memory (footprint, resident, GPU) every 30 s to `build/logs/memory/` and prints whether it still grows after the first 5 minutes. Start it, then press Play.
- `vxl.sh launch <id> --backend zink-kosmickrisp` launches on the GL layer from the command line (`zink-moltenvk` for backend C).
- `bench-shaders.sh [N]` times shader compiles on each backend: N pack-sized programs on a first, second and third load (the conformance test's `compile` scene). In the game, KosmicKrisp prints its compile totals as `[kk-compile]` lines, and `pack-report.py` shows them per pack.
- The app's development switches, for screenshots: `VXL_UI_TAB=install|accounts|settings` opens it on that page, and `VXL_UI_TOAST="text"` shows a toast at start. `VXL_ACCOUNT_SERVICE` points it at another Keychain service (an empty one reads no account and asks nothing). Movement can be switched off in Settings → Appearance → Animations, and Reduce Motion does the same.
- `make-icon.swift` (run with `swift`) turns the iOS icon artwork into the macOS icon set behind `Resources/Icon/AppIcon.icns`; see its header.
- `build-dmg.sh` builds the release app (in `build/dmg/stage`, so a running `build/app` copy is left alone) and `build/dmg/Voxelium-<version>-<build>.dmg`, then runs `test-dmg.sh` on it. Everything is signed with the hardened runtime: ad hoc by default, with your Developer ID when `VXL_SIGN_IDENTITY` is set, and notarized and stapled when `VXL_NOTARY_PROFILE` names a `notarytool` keychain profile as well (see the script's header).
- `test-dmg.sh [dmg] [--no-launch]` mounts a DMG and checks what a new Mac would see: signatures and the hardened runtime, that every linked library is in the bundle or in macOS, no keys or Mojang files, Gatekeeper's verdict, and that an installed copy starts with an empty data folder and no account.

Not affiliated with Mojang or Microsoft. Game files are downloaded from Mojang and never redistributed.
