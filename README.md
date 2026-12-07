# Voxelium for Mac

A Minecraft: Java Edition launcher for macOS, with the look of [Voxelium for iOS](https://github.com/Vortroxious/Voxelium-launcher). It has its own OpenGL 4.6 layer, VXGL (Mesa Zink on Metal), so Iris shader packs that need compute shaders, SSBOs or image load/store can run on a Mac, where Apple's OpenGL stops at 4.1. **Experimental.**

![Voxelium for Mac (left) next to Voxelium for iOS (right)](docs/screenshots/side-by-side-1-play.jpg)

## Download

Get the DMG from the [latest release](https://github.com/Vortroxious/voxelium-mac/releases/latest). It's one universal app for Apple silicon and Intel Macs, and needs macOS 14 or later.

The app is signed ad hoc and not notarized yet, so macOS blocks it the first time:

1. Open the DMG and drag **Voxelium** to Applications.
2. Open Voxelium. macOS says it can't check it for malicious software.
3. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Voxelium.

Your games, Java runtimes and settings go in `~/Library/Application Support/Voxelium for Mac`, and your sign-in in your Mac's Keychain.

## What it does

- **Microsoft sign-in.** The account must own Minecraft: Java Edition. There are no offline accounts.
- **Installs** releases and snapshots with Vanilla, Fabric, Quilt, Forge or NeoForge, and downloads the Java each version needs.
- **Mods, resource packs, shader packs and worlds** for each version. You can find them on Modrinth, or on CurseForge with your own API key. Modpacks install too.
- **Three renderers** (Settings → Renderer, or per version):
  - **Apple OpenGL 4.1**, the default.
  - **OpenGL 4.6 on KosmicKrisp**: Apple silicon and macOS 26 or later.
  - **OpenGL 4.6 on MoltenVK**: the one for Intel Macs; it has no geometry shaders.
- **Per-version Java arguments**, logs and a crash viewer, accent colours, and animations that follow Reduce Motion.

Which shader packs run on which renderer is in [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md). What doesn't work yet, and why, is in [docs/KNOWN_ISSUES.md](docs/KNOWN_ISSUES.md). Among those:
- A shader pack loads slower the first time on the GL layer.
- Photon can't run on Apple GPUs.
- Minecraft 1.12.2 and older use Apple OpenGL only.
- Intel Macs have only been checked under Rosetta.

The plan and its milestones are in [PLAN.md](PLAN.md), the research behind the layer in [docs/RESEARCH_TRANSLATION_LAYERS.md](docs/RESEARCH_TRANSLATION_LAYERS.md), and the day-by-day record in [docs/ENGINEERING_LOG.md](docs/ENGINEERING_LOG.md).

## Building from source

You need Xcode (Swift 6) on macOS 14 or later. `build-mesa.sh` fetches its own build tools (LLVM, Meson and others) into `tools/`; `build-sdl3.sh` expects CMake 4.4.4's `CMake.app` copied into `tools/cmake/`. Every build output, cache and game file stays inside the project folder; the author keeps it on an APFS disk image (`diskutil image attach --mountPoint <folder> <image>.sparsebundle`), but any folder works. Always run the scripts with bash:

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
