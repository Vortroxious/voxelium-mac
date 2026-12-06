# Engineering log

## 2026-12-03: M0 (workspace, toolchain, Mesa, conformance test)

- **Workspace.** An APFS sparse bundle on the exFAT SanDisk, mounted at `/Volumes/SanDisk/MinecraftLauncher`.
  - `hdiutil attach -mountpoint` failed with "Permission denied"; `diskutil image attach --mountPoint` works.
  - The volume has owners disabled.
  - `scripts/env.sh` points TMPDIR, the clang module cache, the pip/mamba/conda caches and Mesa's shader cache inside the workspace. It refuses to run if the image isn't mounted.
- **Mesa pin:** `main` at `d6cc2dc2e495` (2026-12-03). KosmicKrisp work lands on `main`; 26.3.1 is the newest stable release.
- **Patches** (`patches/mesa/`) are the Mac-relevant ones from Voxelium for iOS, renumbered:
  - 0001: Zink loads the Vulkan driver named by `ZINK_VULKAN_LIBRARY` (a bare ICD is fine);
  - 0002: `-lobjc` on darwin;
  - 0003: KosmicKrisp links Metal/QuartzCore/Foundation;
  - 0004: surfaceless EGL reaches Zink without DRM;
  - 0005: a libGL that exports every GL entry point, for LWJGL;
  - 0006: subgroups on KosmicKrisp without fp64.
  The iOS-only ones (MTLCreateSystemDefaultDevice, vm_remap, FIFO-only WSI) are left out.
- **Host tools:** micromamba 2.10.0 and conda-forge, inside `tools/`.
  - LLVM is pinned to 22.1. conda-forge has LLVM 23.1.7, but libclc stops at 22.1.8, and the set must match.
  - SPIRV-Tools 2026.4, meson 1.12.1, ninja 1.13.2, glslang 16.6.0.
  - These are build-time only.
  - The Mac build points pkg-config at an empty folder, so no conda library can leak into the shipped dylibs. `package()` fails if anything links outside `/usr/lib`, `/System` or `@rpath`.
- **ANGLE:** `scripts/build-angle.sh` is written and pinned to `main` `ec571b0bb94a` (2026-12-03). It refuses to download unless `ANGLE_DOWNLOAD_OK=1` is set, because the checkout is over 2 GB.
- **`vxgl-conformance`** (`Layer/conformance/`):
  - Two backends: `native` (Apple GL through CGL) and `zink` (Mesa EGL surfaceless + Zink on a Vulkan driver).
  - `--vulkan-info` prints the Vulkan driver's geometry-shader and transform-feedback support.
  - 16 scenes, each checked against values known in advance: clear, triangle, swizzle, MRT formats, UBO, `glGetTexImage`, `GL_CLAMP`, base vertex, geometry shader, compute SSBO, image load/store, MDI, subgroups, 32 KB shared memory, and fenced frames.

### Results (2026-12-03)

**Network.** Downloads ran at about 30 KB/s. The first micromamba run gave up on stalled downloads (LLVM, after 60 s below 30 B/s). It worked on retry with `MAMBA_REMOTE_MAX_RETRIES=20` and `MAMBA_REMOTE_READ_TIMEOUT_SECS=900`. `tools/` is 1.2 GB.

**Patch 0006 dropped.** Voxelium's subgroup patch no longer applies: upstream Zink stopped requiring `shaderFloat64` for subgroups. Five patches remain.

**The first Mac build leaked conda libraries.** `libgallium` and `libvulkan_kosmickrisp` linked `@rpath/libSPIRV-Tools.dylib` and conda's `@rpath/libc++.1.dylib`.
- Cause: meson found conda's clang first on `PATH`, and SPIRV-Tools through it.
- Fix: the Mac stage now builds with Apple's compilers (`CC=/usr/bin/clang` and the rest) and `-Dspirv-tools=disabled`. SPIRV-Tools is only needed for CLC, which the native host tools handle.
- `package()` now uses Apple's `install_name_tool`, `strip` and `codesign`, and fails if any `@rpath` library isn't one of the packaged files.
- The rebuilt dylibs link only `/usr/lib` and `/System` libraries, plus each other. Sizes: libgallium 13.1 MB, KosmicKrisp 8.3 MB, libEGL 0.87 MB, libGL 0.26 MB.

**KosmicKrisp** (`--vulkan-info`):
- Apple M4, Vulkan 1.4.368, 137 device extensions.
- **`geometryShader=1`** (new since Voxelium's October build), `tessellationShader=1`, `shaderFloat64=0`.
- **No `VK_EXT_transform_feedback`**, no `VK_EXT_custom_border_color`.
- `maxComputeSharedMemorySize=32768`.

**Conformance, Apple M4, macOS 27.0.** Logs are in `build/logs/conformance/`.

| Run | GL | Pass / fail / skip | Notes |
|---|---|---|---|
| Apple GL, core | 4.1 Metal - 91.7 | 10 / 0 / 6 | The 6 skips all need GL 4.3. 600 frames at 1080p: 0.84 ms, 104 MB flat. |
| Apple GL, legacy | 2.1 | 3 / 0 / 13 | `GL_CLAMP` accepted |
| Zink-KK, no override | 2.1 compat | 3 / 0 / 13 | Core 3.2–4.6 refused (`EGL_BAD_MATCH`), because there is no transform feedback. Cold first context 3.4 s. |
| **Zink-KK, override 4.6, core** | **4.6 core**, GLSL 4.60, 218 extensions | **15 / 0 / 1** | Compute, SSBO, image load/store, MDI, geometry shader, subgroups (8), 32 KB shared (36 KB rejected). 600 frames at 1080p: 1.18 ms, 291.5 → 291.8 MB. Context 0.23 s warm. |
| **Zink-KK, override 4.6, compat** | **4.6 compat** | **15 / 0 / 1** | Also `GL_CLAMP` |

**M0 exit check: met.** The conformance CLI gets GL 4.6 through Zink on KosmicKrisp on this M4. The compute SSBO scene passes, and so does every other applicable scene. Geometry-shader support is measured: present.

**Not done in M0:** ANGLE was not built, because the download is over 2 GB and the user needs to agree first. The MoltenVK backend (C) is M3.

## 2026-12-03: M1 (launcher on native GL)

- **LauncherCore** is VoxeliumCore from Voxelium for iOS (zalithios `218ba52`), copied with a provenance header on each file. It is a SwiftPM package at the repo root.
  - Left out: JIT, Mach-O checks, on-screen controls, offline identity, path migration and the GLES renderer choice.
  - Rules are evaluated as `osx` with `arm64` or `x86_64` and the macOS version.
  - Mojang's LWJGL is used as shipped: 1.19+ `natives-macos(-arm64)` jars go on the classpath and LWJGL unpacks them into `natives/lwjgl`. Legacy `natives` maps (1.18 and older) are still skipped.
  - The planner tests now expect the Mac counts, recomputed by an independent Python script: 1.20.1 has 58 libraries, 14 of them natives; 1.12.2 has 32.
- **Java** (`JavaDownloads`, `JavaInstaller`) asks Adoptium's v3 API (Temurin, JRE, mac) or, for Java 8 on Apple Silicon, Azul's metadata API (Zulu) for the newest GA build when installing.
  - Each download is checked against its published SHA-256 and unpacked with `/usr/bin/tar`. `Contents/Home` moves to `runtimes/<vendor>-<major>-jre`.
  - Installed today: Temurin 25.0.5.1+2 (56 MB) and 21.0.13.1+2 (48 MB).
- **Launching** (`GameLauncher`, `GameCommandBuilder`, `GameProcess`) runs the game as its own Java process. It starts with `-Xmx`/`-Xms`, then the backend's arguments and the version JSON's own JVM arguments (which include `-XstartOnFirstThread`).
  - `JAVA_TOOL_OPTIONS` and `_JAVA_OPTIONS` are cleared.
  - The access token is redacted in every log.
  - The game's raw output goes to `logs/game-<id>-<time>.log`. A log4j XML parser turns it into readable lines.
- **Accounts:** `AccountStore` keeps the Microsoft account in the login Keychain (`io.github.voxelium.mac.microsoft`).
  - The app signs in with `ASWebAuthenticationSession` (Live web sign-in, client `00000000402b5328`), as on iOS.
  - `vxl login` prints the sign-in URL and reads back the redirect address.
- **Local mirror:** `DownloadManager.mirrors` copies a file from another game folder only when its SHA-1 matches Mojang's, and checks it again after copying.
  - At about 30 KB/s, downloading 26.3 and 1.21.11 again would have taken hours.
  - From Voxelium for iOS's `build/gamedata/minecraft` (read only), 26.3 got 5,048 files from the mirror and 184 downloaded (the macOS natives among them); 1.21.11 got 80 from the mirror and 29 downloaded. No failures.
- **`vxl`** is the CLI, adapted from voxelium-cli. `scripts/vxl.sh` points it at `game/`.
- **The app** (`Sources/VoxeliumMac`) is the iOS screens copied and adapted, with the same theme, 25 accents, components and wording. The changes are listed in PLAN.md §3b:
  - a sidebar in the tab bar's order, drawn in the accent colours (a `List` selection would be system blue);
  - borderless buttons app-wide, because SwiftUI on the Mac draws push buttons where iOS draws tinted text;
  - Go ⌘1–⌘4 and Game ▸ Stop (⌘.);
  - Microsoft-only Accounts;
  - Settings → Game has memory only, up to half of the Mac's RAM, 4 GB by default (resolution and large interface are iOS full-screen settings);
  - new Renderer and Mac Diagnostics pages;
  - zipped worlds offer Share… and Show in Finder.
  - `scripts/build-app.sh` makes an ad-hoc signed `build/app/Voxelium.app`. Screenshots are in `build/screenshots/`.

### Results (2026-12-03)

- `swift test`: 125 tests in 27 suites pass. These include new tests for the Java APIs, unpacking a real tarball, the command and process, the mirror and the log4j parser.
- **26.3 on Apple GL 4.1 works end to end from the app.**
  - The user signed in with Microsoft and pressed Play.
  - The game logged `Using graphics backend OpenGL, using drivers: 4.1 Metal - 91.7`, after finding a Vulkan device (MoltenVK, which Mojang ships).
  - The user created a single-player world, played, saved and quit. Exit status 0.
- Found while testing: a rebuilt ad-hoc app can't read the Keychain item from the build before (KNOWN_ISSUES).
- **1.21.11 on Apple GL 4.1 works too:** Temurin 21 with Mojang's LWJGL 3.3.3 natives. The user made a new world, joined it, saved and quit (exit 0). The 26.3 world in the shared vanilla folder doesn't open in 1.21.11 (a downgrade; KNOWN_ISSUES).

**M1 exit check: met**, apart from the side-by-side screenshots with the iOS app. Vanilla 1.21.11 and 26.3 reach a world with a real account, logs work and `swift test` passes. The Mac screenshots are in `build/screenshots/`.

## 2026-12-03: M2 (the layer runs vanilla 1.21.11), first part

- **Window and context: a patched GLFW 3.5.1** (newest release, 2026-07-31), not a GLFW replacement. Minecraft up to 1.21.x opens its window through LWJGL's GLFW binding. LWJGL loads any GLFW named by `-Dorg.lwjgl.glfw.libname`, and any GL by `-Dorg.lwjgl.opengl.libname`.
  - GLFW 3.5 already supports Mesa's surfaceless EGL platform with a pbuffer as the window surface; on Cocoa it only offered ANGLE.
  - `patches/glfw/0001` is gated on `VXGL_EGL_LIBRARY`. When set: Mesa's libEGL is loaded from that path, Cocoa uses `EGL_PLATFORM_SURFACELESS_MESA`, a native-API context request becomes EGL, and the view gets a `CAMetalLayer`.
  - The new `src/vxgl_present.m` (adapted from Voxelium for iOS, `VXGLFW.m`) presents at `glfwSwapBuffers`: the pbuffer is read into one of two pixel-pack buffers with a fence; the previous frame's buffer is waited for, mapped, copied into one of three shared Metal buffers and drawn into the layer. At most two frames are queued. When the framebuffer size changes, the pbuffer is replaced and made current. `glfwSwapInterval` maps to `displaySyncEnabled`.
  - Unset, the library behaves like stock GLFW (the `stock` runs of both tests).
  - `scripts/build-glfw.sh` compiles GLFW's Cocoa source list with Apple's clang (no CMake in the workspace). It exports every one of the 133 functions in Mojang's LWJGL 3.3.3 `libglfw.dylib`; the only names LWJGL's classes have and ours lack are other platforms' (Win32, X11, Wayland, GLX, WGL).
- **Launcher:** `GLBackend.zinkKosmicKrisp` adds the two LWJGL library paths and the environment (`VXGL_EGL_LIBRARY`, Zink on KosmicKrisp, GL 4.6 / GLSL 460 override, a Mesa shader cache per backend). `GLLayer` finds the layer in `VXGL_LAYER_DIR` or the app's `Contents/Frameworks/vxgl`. Versions without `lwjgl-glfw` (26.x, SDL3) are refused on the layer. Settings → Renderer chooses the backend; the Play card shows it; `vxl launch --backend`. 133 tests pass (8 new).
- **Temurin's `java` has `com.apple.security.cs.disable-library-validation`**, so it loads the ad-hoc signed layer.

### Results (2026-12-03, Apple M4, macOS 27.0)

- `scripts/test-glfw.sh`: both paths pass. On the layer: GL 4.6 core on `zink Vulkan 1.4(Apple M4 (MESA_KOSMICKRISP))`, resize from 1708×960 to 2560×1440 pixels, pixel checks, 0 GL errors, and the frame visibly in the window (`build/screenshots/glfw-vxgl.png`).
- **Cost of the read-back presenter:** uncapped, 16.1–16.4 ms a frame at 2560×1440, against 1.2–2.7 ms on Apple GL. That is about 60 fps at most at that size. Zero-copy (IOSurface) stays in M5.
- `scripts/test-lwjgl.sh` (1.21.11's LWJGL 3.3.3 on Temurin 21, no game): on the layer, `GL.createCapabilities()` gives GL 4.6 core with `OpenGL43` and `OpenGL46`, 0 GL errors.
- **Vanilla 1.21.11 on backend B, from the app, with the user's account:** `[VXGL] Presenting Mesa EGL 1.5 (surfaceless) through Metal on Apple M4`, title screen at 5 s, world joined at 14 s, saved and quit at 38 s, exit 0, no warnings or errors from the game. The user's first try ran on Apple GL because the renderer setting was still on Apple GL; the Play card now shows the renderer.

## 2026-12-03: M2, second part (SDL3 for 26.x)

- **How 26.3 opens its OpenGL window** (client.jar, `com.mojang.renderpearl.backend.opengl.GlBackend`): `SDL_GL_LoadLibrary(<path of LWJGL's GL library>)`, then a check that `SDL_GL_GetProcAddress("glGetError")` equals LWJGL's own `glGetError` (else "glGetError mismatch" and no OpenGL), then GL 3.3 core forward-compatible with an sRGB-capable framebuffer, and `SDL_CreateWindow(…, SDL_WINDOW_OPENGL)` without high pixel density. It never enables `GL_FRAMEBUFFER_SRGB`. On the Mac it found a Vulkan device and still chose OpenGL itself (M1 log).
- **SDL 3.4.22**, the newest stable release (checked today; Mojang bundles 3.4.14, and SDL keeps its ABI within 3.x). `patches/sdl3/0001` adds `src/video/cocoa/SDL_cocoavxgl.m`, a Cocoa GL backend chosen when `VXGL_EGL_LIBRARY` is set:
  - `SDL_GL_LoadLibrary(path)` loads that GL library (else `VXGL_GL_LIBRARY`, else `libGL_mesa.dylib` next to EGL), and `SDL_GL_GetProcAddress` looks there first, so the `glGetError` check passes; Mesa's EGL is loaded from `VXGL_EGL_LIBRARY` on `EGL_PLATFORM_SURFACELESS_MESA`.
  - Contexts are EGL contexts with SDL's attributes (version, profile, forward-compatible, debug, robust, sharing). A window's default framebuffer is a pbuffer the size of the window in pixels, replaced when that changes.
  - `SDL_GL_SwapWindow` presents like the GLFW patch (two pixel-pack buffers with fences, three shared Metal buffers, at most two frames queued) into an SDL Metal view (`SDL_Metal_CreateView`), which already follows the window's size. The swap interval maps to `displaySyncEnabled`.
  - Unset, SDL is stock (the `stock` runs).
  - `scripts/build-sdl3.sh` builds it with CMake 4.4.4 (`tools/cmake`, copied from the iOS work), audio off (Minecraft uses OpenAL and starts SDL with video only).
- **Launcher:** the layer now includes `libSDL3.dylib`; backend B adds `-Dorg.lwjgl.sdl.libname` and, for versions with `lwjgl-sdl`, `--graphicsBackend opengl`. Only LWJGL 2 versions (no GLFW, no SDL) are refused. 134 tests pass.
- **Results:** `scripts/test-sdl.sh` passes on both paths (same `glGetError` address, GL 4.6 core on Zink-KK, resize followed, pixels right; `build/screenshots/sdl-vxgl.png`). `scripts/test-lwjgl.sh` now also runs 26.3's LWJGL 3.4.3 with SDL3 on Temurin 25 the way `GlBackend` does: both paths pass, GL 4.6 core with `OpenGL43`/`OpenGL46` on the layer.
- **Vanilla 26.3 on backend B, from the app, with the user's account:** `Using graphics backend OpenGL, using drivers: 4.6 (Core Profile) Mesa 27.0.0-devel` on `zink Vulkan 1.4(Apple M4 (MESA_KOSMICKRISP))`, with GL_ARB_multi_draw_indirect, buffer storage, DSA and clip control among the device extensions it uses (Apple GL listed only draw_indirect and anisotropy). SDL cocoa window at 4 s, `[VXGL] SDL: presenting 1708x960`, world joined at 25 s, saved and quit at 49 s, exit 0. The warnings that are not the forced-backend note also appear on Apple GL.
- **Finding:** uncapped frames on the layer take about 16 ms at 1280×720 too, as at 2560×1440 in the GLFW test. The floor is a wait, not the size of the copy (KNOWN_ISSUES).

**M2 exit check: not met yet.** Vanilla 1.21.11 and 26.3 now both reach a world on the layer. Still to do: the 30-minute run with flat memory (`scripts/watch-game.sh` is ready; it needs a real 30-minute session by the user), and the conformance scenes through the game's own window path.

## 2026-12-03: M3 (mod loaders, backend C)

- **Forge and NeoForge on the Mac.** `ForgeInstaller` (from iOS) already writes the processor plan (`voxelium-processors.txt`). On iOS the processors ran in the game's JVM through voxelium-boot. On the Mac, the new `ForgeProcessors` runs each as its own `java -cp <jar>:<classpath> <Main-Class> <args>` process before the first launch, on the version's own Java:
  - `Main-Class` comes from the jar's manifest;
  - a step whose outputs are already present with the right SHA-1 is skipped;
  - outputs are checked after each step, and a wrong file is deleted;
  - `<plan>.done` marks the set-up finished;
  - the log is `logs/loader-setup-<version>.log`.

  `GameLauncher.prepare` runs it, and Play's "not yet" error for Forge is gone. NeoForge 26.3.0.119 (1 step, 2 s) and 21.11.48 (2 steps, 6 s) are set up. On the GL layer, the launcher turns off NeoForge's early loading window (`config/fml.toml`), which opens its own GLFW window outside our patched GLFW.
- **`vxl`:** `install` takes `fabric|quilt|forge|neoforge`; `setup-loader <id>` runs the set-up on its own; `mod-add <id> <modrinth-project>…` installs mods with their dependencies (`ModrinthInstaller`). `launch --dry-run` doesn't run the set-up.
- **Installed for the exit check** (newest on Modrinth for each version, checked today): Fabric Loader 0.20.1 with Sodium 0.8.14 + Iris 1.10.8 on 1.21.11, and Sodium 0.9.3 + Iris 1.11.7 on 26.3. The 26.3 dry-run on B shows KnotClient, the SDL and GL library properties and `--graphicsBackend opengl`. 139 tests pass (5 new for the processors, 1 for backend C).

### Backend C: Zink on MoltenVK

- **MoltenVK 1.4.2** (newest release), the universal `libMoltenVK.dylib` from the release's `MoltenVK-macos.tar`, SHA-256 checked (`scripts/fetch-moltenvk.sh`). `scripts/package-layer.sh` adds it to the layer, with its Apache-2.0 licence. It is optional: Settings → Renderer offers "OpenGL 4.6 (Zink, MoltenVK)" only when it is there (`GLBackend.zinkMoltenVK`, `vxl launch --backend zink-moltenvk`).
- **Zink refused MoltenVK:** "Zink requires the nullDescriptor feature of KHR/EXT robustness2". MoltenVK reports `nullDescriptor=0` in 1.4.2 and on `main`. Patch 0006 makes that a warning.
- **Every window depth buffer failed on MoltenVK** (`GL_OUT_OF_MEMORY` in "Resizing framebuffer", at context creation and after each resize). The conformance app didn't show it, because its pbuffer has no depth buffer. A probe found the pattern: every config with depth or stencil failed, and only with the GL 4.6 override (without it there is no 3.3 core context to see it in). Upstream Zink already knows the cause, "MoltenVK cannot allocate a depth buffer with `VK_IMAGE_USAGE_HOST_TRANSFER_BIT_EXT`", but its MoltenVK workarounds are behind `MVK_VERSION`, defined only when Mesa is built against MoltenVK's headers. Our single Zink serves B and C, so **patch 0007** turns them on at run time by Vulkan driver ID: the host-transfer check, the flush/invalidate on mapped memory, no framebuffer fetch, and no dynamic vertex stride. KosmicKrisp's path is unchanged (B's tests give the same results). The game also gets `MVK_CONFIG_FULL_IMAGE_VIEW_SWIZZLE=1`, which upstream sets through MoltenVK's private API.

### Results (2026-12-03, Apple M4, macOS 27.0)

- **Conformance on C** (`scripts/test-layer.sh`, which now has the `zink-mvk-*` runs): 14 pass in compatibility (13 + `gl_clamp` skipped in core), 1 fail. The failure is the geometry shader: MoltenVK has no geometry shaders (`geometryShader=0`), an expected failure that the script allows. Compute, SSBOs, image load/store, MDI, subgroups and 32 KB shared memory pass. The `frames` scene: 0.72 ms at 1080p, 141.8 → 144.1 MB (B: 0.67 ms, 290.5 MB).
- **Window tests on C:** `test-glfw.sh`, `test-sdl.sh` and `test-lwjgl.sh` each have `*-mvk` runs, and all pass with 0 GL errors and GL 4.6 core on `zink Vulkan 1.4(Apple M4 (MOLTENVK))`. Uncapped frames hit the same 16 ms floor as B.

- **2026-12-04, first in-game run (1.21.11, Fabric + Sodium + Iris, B).** The user launched from the app, sat in menus with no pack for 4 minutes, then selected their own pack, Singularity, and created a world. Singularity requires `CUSTOM_IMAGES SSBO COMPUTE_SHADERS PER_BUFFER_BLENDING` and is written in `#version 460` with 7 compute programs, image atomics and shared memory, so Iris would refuse it on Apple GL 4.1. On the layer Iris reported `zink Vulkan 1.4(Apple M4 (MESA_KOSMICKRISP))`, GL 4.6 core, the pack loaded, and the world was joined 17 s later; the log has no errors. The user reports it works. This is the project's headline goal (a GL 4.3+ pack on a Mac) reached for one pack; FPS and memory were not measured.

- **2026-12-04, 26.3 (Fabric + Sodium + Iris, B).** The pair installed on 12-03, Sodium 0.9.3 + Iris 1.11.7, does not load: Sodium 0.9.3 breaks every Iris up to 1.12.0, which is not out for 26.3. Three launches exited 1 before the user swapped in Sodium 0.9.2 + Iris 1.11.6. With those, 26.3 reached a world on `zink Vulkan 1.4(Apple M4 (MESA_KOSMICKRISP))` through SDL3, first with no pack, then with Singularity, and quit with exit 0. Lesson: check the mods' `breaks` against each other, not only the newest release of each (KNOWN_ISSUES).

- **2026-12-04, backend C in the game.** The user launched 26.3 (Fabric, Sodium 0.9.2, Iris 1.11.6, Singularity on) with Settings → Renderer on "OpenGL 4.6 (Zink, MoltenVK)". Iris reported `zink Vulkan 1.4(Apple M4 (MOLTENVK))`, GL 4.6 core; the world was joined 18 s after start, played for about 77 s with the pack, rejoined, and played briefly with shaders off; exit 0. The log shows two copies of MoltenVK in the process: 26.3's LWJGL natives bring one for the game's own Vulkan probe, and Zink loads ours (KNOWN_ISSUES).

- **2026-12-04, two launcher fixes after the M3 runs.**
  - *One MoltenVK.* On backend C the launcher passes `-Dorg.lwjgl.vulkan.libname` with the layer's MoltenVK, so 26.3's Vulkan device probe and Zink share one copy. `scripts/test-lwjgl.sh` gained two runs of the SDL smoke test with LWJGL's Vulkan loaded first: without the flag the `implemented in both` warning appears (1 line), with it none.
  - *Mod check before launch* (`ModCheck`). For Fabric and Quilt versions it reads every enabled jar's `fabric.mod.json`/`quilt.mod.json` and the jars nested in it, keeps the newest copy of each id, and reports missing dependencies, versions outside a `depends` range (including Minecraft and the loader), `breaks` matches and the same mod twice. Ranges follow Fabric's rules (`*`, comparisons, `^`, `~`, `x` wildcards, pre-releases). Anything it can't read is let through. On the real jars it reports *Sodium 0.9.3+mc26.3 doesn't work with Iris 1.11.7+mc26.3 (it marks Iris <=1.12.0 as incompatible)*, the same conflict Fabric named, and nothing for the installed 1.21.11 and 26.3 sets. The app shows the list before launch (Play anyway / Cancel), `vxl launch` and `mod-add` print it, and `vxl mod-check <id>` runs it alone. 147 tests pass (8 new). The app's warning has not been seen on screen yet.

**M3 exit check: met.** Sodium + Iris render on B on 1.21.11 and 26.3, with no pack and with a compute pack (Singularity) that Apple GL 4.1 cannot run, and C launches into a world. NeoForge 26.3.0.119 and 21.11.48 are set up but not yet played; Quilt installs through `vxl install` but was not played either.

## 2026-12-04: M4 (shader-pack table)

- **Packs** (newest Modrinth releases, checked today; the same build serves 1.21.11 and 26.3): Complementary Reimagined r5.10.1, BSL 10.1.8, Sildur's Vibrant 2.02 (Extreme), MakeUp Ultra Fast 9.6b, Mellow 3.5, Noble 1.9.9, Photon v1.4. Installed into both Fabric versions with the new `vxl pack-add <id> <project>…` (the launcher's own Modrinth code). They stay in the user's game folder and are not redistributed.
- **Static scan:** none of the 8 packs (with the user's Singularity) has geometry or tessellation programs. Complementary and BSL have 3 compute programs each (optional coloured lighting), Mellow and Photon 10, Noble 8 and requires `SSBO COMPUTE_SHADERS`, Singularity 32. Sildur's and MakeUp are `#version 120` with no compute.
- **Frame statistics in the presenter** (patches `glfw/0002` and `sdl3/0002`): every 10 s the presenter writes `[VXGL] HH:MM:SS frames: N in 10.0 s, F fps, mean M ms, slowest S ms, footprint X MB` to stderr, which the launcher puts in the game log. `VXGL_FRAME_STATS=0` turns it off. Checked with the LWJGL SDL test (60.0 fps, 219–248 MB); the GLFW, SDL and LWJGL tests still pass on A, B and C.
- **`scripts/pack-report.py`** splits a game log at Iris's "Using shaderpack" / "Shaders are disabled" lines and prints each pack's time, FPS over the 10 s windows wholly inside it (the compile hitch is left out, but counted in "slowest"), peak footprint and its errors and shader warnings. `scripts/watch-game.sh` now finds Fabric, Forge and NeoForge games (it only knew vanilla's main class), tells B from C, and records its start time so its CSV can be matched to the log.
- **Limits of the measurement:** backend A has no presenter, so A gets no FPS from the log (only memory, from `watch-game.sh`). B and C are capped near 60 FPS by the presenter's 16 ms floor until M5, so FPS compares packs, not backends against A.
- **First pack session (1.21.11, backend C, the user):** Singularity, BSL, Complementary and MakeUp so far. MakeUp drew only its volumetric clouds. The log had 37 `[mvk-error] Render pipeline compile failed … Vertex attribute blockEntityId(4|5) of type int4 cannot be read using MTLAttributeFormatFloat`: MakeUp's vertex shaders declare Iris's block entity id as an `ivec4`, and some draws leave that attribute at GL's float current value. Vulkan leaves such values undefined and KosmicKrisp draws anyway; Metal refuses the pipeline, so Zink skips the draw. **Patch 0008** stores each vertex shader's integer inputs (`vs_int_inputs`/`vs_uint_inputs`, from `zink_shader_init`) and, on MoltenVK, swaps the float or normalized format of those attributes for an integer one of the same size and channel count in `zink_create_gfx_pipeline` (MoltenVK has neither dynamic vertex input nor pipeline libraries, so that is the only place). New conformance scene `int_attrib_float_source`: on the old layer with MoltenVK both draws are missing with the same Metal error; on the new one it passes, and so does everything else on A, B and C (only geometry_shader fails on C, as before). GLFW, SDL and LWJGL tests pass. `pack-report.py` now also lists MoltenVK and Mesa errors from stderr, counted.
- Seen in the same session: Complementary logs `Unknown variable: BIOME_SULFUR_CAVES` / `BIOME_ICE_CAVES` (Iris 1.10.8 doesn't know those biome names; the pack's, not the layer's), and the first 10 s after a switch on C are slow while pipelines compile (Singularity 6.3 fps, slowest frame 5 s).
- **Second C session (new layer):** MakeUp drew normally (0 errors, 39.3 fps over 180 s, 2296 MB), so patch 0008 is confirmed in the game. Mellow (6 s) and Noble (13 s) loaded and drew per the user. Photon failed to link `deferred4`: "Too many fragment shader texture samplers". `vk_info` and the conformance `info` scene now print the descriptor and texture-unit limits: MoltenVK 16 samplers per stage (any `MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS` value), so 16 GL texture units; KosmicKrisp 32 (Zink's cap); Apple GL 16. Photon is a no on A and C for this reason and still to try on B. Sildur's Vibrant wasn't chosen in either C log.
- **B session (1.21.11, KosmicKrisp, the user, about 2 minutes for all 7 packs):** BSL, Complementary, MakeUp, Mellow and Sildur's Vibrant load and draw. Every run was 5–15 s, so only Noble's first run has an FPS figure (19.2 over 20 s, while white). Peak footprint 2.6–3.2 GB, growing as packs were switched (not a leak check). Sildur's: 8 `GL_EXT_gpu_shader4 unsupported` warnings from Mesa (the pack asks for an extension core profiles don't have) and 5 missing option-menu entries; no errors.
- **Photon on B** gets past the sampler limit (KosmicKrisp gives 32) and stops at `deferred4_a: error: Too much shared memory used (36860/32768)`: Apple's 32 KB threadgroup memory, the limit Voxelium iOS hit. Recorded as won't-work on A, B and C.
- **Noble on B: white.** The log had `Failed to create MTLLibrary: … use of undeclared identifier 't5'` for `t5 = (null)(UNTYPED!), UNTYPED!), UNTYPED!), 00);` and `vkCreateGraphicsPipelines failed (VK_ERROR_INVALID_SHADER_NV)`, once per load. KosmicKrisp's `msl_type_inference.c` seeds types from each instruction and then only propagates from uses to definitions; `mov`/`vec` give no type themselves, so a vector whose uses carry no type stays `TYPE_NONE`. Its declaration is skipped (`msl_type_for_def` returns NULL) and its constants print `UNTYPED!`. Upstream `main` has the identical file (last change 2026-11-27). **Patch 0009:** after propagation, ALU values and register declare/load/store operands that are still untyped become `TYPE_GENERIC_DATA` (opaque `uint`, as registers are stored), and propagation runs again so typed uses refine them. It also dumps the first 3 failing MSL sources with line numbers to stderr (`[kk-msl]`). Conformance (B and C), GLFW, SDL and LWJGL tests pass as before. Which Noble program failed isn't known (the error came before the dump existed); the replay will show either a drawn world or the `[kk-msl]` source.
- **Noble replay on B with patch 0009:** the user reports it draws. The log has no `Failed to create MTLLibrary`, `[kk-msl]` or `vkCreateGraphicsPipelines failed` lines; 24.6 fps over its one clean 10 s window, peak footprint 3111 MB. Photon in the same session failed as before (36860/32768 shared memory); the 56.9 fps logged while it was "on" is with shaders off after Iris gave up, so it is not a Photon figure. Six of the seven public packs (plus Singularity) now draw on B, and five on C (Sildur's Vibrant not yet played there); Photon is the one won't-work.
- **A session (1.21.11, Apple GL 4.1, the user):** four launches between 21:34 and 21:36, each ending in the same crash: `IllegalStateException: Can only blur once per frame` from Iris's `FeatureMissingErrorScreen`. Iris opened that screen because Noble (first launch) and Singularity (later launches, saved as the pack and reloaded at start) require features Apple GL lacks, which is the expected refusal; drawing the screen with menu blur at 5 then crashes on 1.21.11 (open upstream issue IrisShaders/Iris#2968; no newer Iris for 1.21.11 than 1.10.8 on Modrinth today). Photon, loaded at the start of the second launch, failed as predicted: `fragment shader uses 17 samplers` against Apple's 16. Sildur's Vibrant was chosen in the last launch but the game crashed 0.3 s later on the same screen, so BSL, Complementary, MakeUp, Mellow and Sildur's are still untested on A. Workaround for the replay: Menu Background Blur 0.
- **A replay (menu blur 0, set in the 1.21.11 `options.txt` at the user's request):** no crash, quit normally. Sildur's Vibrant (39 s), Mellow (18 s), MakeUp (16 s), Complementary (5 s) and BSL (11 s) load with no errors, only Apple's compiler warnings (unsupported `GL_EXT_gpu_shader4` / `GL_ARB_shader_texture_lod`, `at_tangent` not found). Noble and Singularity are refused by Iris (`ClosedFileSystemException` in the log is how Iris 1.10.8 reports the refused load) and the refusal screen no longer crashes. Photon fails on `fragment shader uses 17 samplers`. Peak footprint 2.5 GB. No FPS on A (no presenter).

**M4 exit check: met.** Complementary, BSL, MakeUp and Sildur's Vibrant are recorded on A, B and C, except Sildur's on C, which wasn't played; the plan lists C and D as optional. The compute packs were tried on all three. Mellow draws everywhere. Noble draws on B and C after a fix (Mesa 0009) and is refused on A. Photon is an honest won't-work: Apple's 32 KB threadgroup memory on B, 16 samplers on A and C. Two layer bugs were found and fixed (0008 for MakeUp on C, 0009 for Noble on B), and one Iris crash was worked around. Runs were short (5–40 s a pack), so the FPS figures compare packs only roughly; proper timing belongs with M5's faster presenter.

## 2026-12-04: M5 (performance; signing and the DMG later)

- **Where the 16 ms went.** Timing each step of the GLFW presenter (a throw-away patch, not kept) showed that with vsync off the game thread still waited 9–14 ms a frame in `-[CAMetalLayer nextDrawable]`: the window server hands drawables back once a refresh (60 Hz on this screen; every 8.3 ms when the window is covered), whatever `displaySyncEnabled` says. The copy into the Metal buffer is about 0.8 ms at 2560×1440.
- **Mailbox presenter** (GLFW and SDL patches `0003`): 4 copy slots instead of 3. With vsync on, the frame is drawn on the game thread as before. With vsync off, the game puts its newest frame in a one-slot mailbox (an older, unshown frame there is dropped) and a serial present queue waits for drawables and draws. The GL fence on the previous frame still keeps at most 2 frames of GL work queued. Resize and teardown wait until the queue is idle and Metal has finished with every slot.
- **KosmicKrisp's extra 5 ms.** After the mailbox, uncapped frames were 1 ms on MoltenVK but 4.5–5 ms on KosmicKrisp, spent inside `glFlush`. `sample` and the unstripped Mesa (`build/mesa/symbols`) showed `st_ReadPixels` → `_mesa_readpixels` → `_mesa_map_renderbuffer` → `zink_image_map` → `zink_wait_on_batch` → `kk_timeline_wait`: the read-back into the pixel-pack buffer fell back to Mesa's CPU path, which waits for the GPU and copies. Blitting first into our own RGBA8 renderbuffer got past the early checks but still missed the GPU path (`try_pbo_readpixels`) for `GL_BGRA`. Reading `GL_RGBA` directly keeps it on the GPU (patches `0004`; Metal reads the bytes through an RGBA8 texture, so the colours don't change). Along the way: Mesa rejects `glIsEnabled(GL_RASTERIZER_DISCARD)` here (it needs transform feedback), so a game can't enable it either.
- **Results** (Apple M4, 2560×1440 GLFW / 1280×720 SDL, uncapped): B 1.2 / 0.85 ms, C 1.05 / 0.7 ms, Apple GL 0.9–1.2 / 0.7–1.0 ms; before, 16 ms and then 8.3 ms. Conformance (B, C), GLFW, SDL and LWJGL tests pass.
- **Colour check.** The window tests' still frame is now orange (1.0, 0.5, 0.0) instead of magenta, which looks the same with red and blue swapped. With `--hold`, `test-glfw.sh` and `test-sdl.sh` check the screenshots with `scripts/check-screenshot.py` (background (255, 128, 0), triangle (0, 255, 0)); all six match.
- **Open:** in-game FPS with the new presenter is not measured yet. No Developer ID identity is installed (`security find-identity -p codesigning`: 0), so notarization waits for the user's Apple Developer account; until then the app is signed ad hoc.
- **In the game (2026-12-05, the user):** 1.21.11 with Sodium + Iris on B, VSync off and max FPS 120. No pack: 111.6 and 105.8 fps over two clean 10 s windows (the old floor allowed about 60). BSL: 56.7 fps over 30 s with an even frame time (mean 17.6 ms, slowest 19.7 ms), then 32.3 fps in a later 10 s window after re-selecting it. 0 errors, normal quit, peak footprint 2.5 GB. BSL now looks GPU-bound rather than held by the presenter; a proper FPS table per pack and backend (M5's exit check) still needs longer runs at a fixed spot.
- **Vsync on at 60 Hz: not a bug (2026-12-05).** The "120 Hz display" was a misreading. This is a MacBook Air M4 (`Mac16,12`) with a 60 Hz screen: `NSScreen.maximumFramesPerSecond` is 60. A bare Metal window (scratch test, not kept) presents every 16 ms when it can be seen and every 8.3 ms when another window covers it, with or without `displaySyncEnabled`; the earlier 8.3 ms readings came from covered test windows. Asking for 120 Hz with a `CADisplayLink`'s `preferredFrameRateRange` changed nothing, as expected. Apple GL's 11–12 ms (and sometimes 5 ms) with vsync on means it lets frames through faster than the screen shows them. The presenter is unchanged. The GLFW and SDL tests now print the refresh rate (`glfwGetVideoMode`, `SDL_GetCurrentDisplayMode`) and fail if the layer's vsync-on frame time is outside 0.85–1.25 refreshes while the window is visible (`NSWindow.occlusionState`); covered windows are reported only, and Apple GL is reported only.
- **The DMG (2026-12-05).** `scripts/build-dmg.sh` builds the release app in `build/dmg/stage` (never in `build/app`, so a running copy is left alone), adds an `/Applications` link and writes `build/dmg/Voxelium-<version>-<build>.dmg` (HFS+, LZFSE; 13 MB at build 30). `build-app.sh` now signs inside out (the layer's dylibs, then the app) with the hardened runtime, using `VXL_SIGN_IDENTITY` (default ad hoc, plus `--timestamp` for a real identity). The app needs no entitlements: it loads no plug-in code, and Temurin's `java` carries its own (`allow-jit`, `disable-library-validation`, `allow-dyld-environment-variables`), which is what lets it load the layer's dylibs whoever signed them. With `VXL_NOTARY_PROFILE` the script runs `notarytool submit --wait` and `stapler staple`; it refuses to notarize an ad-hoc build. Release binaries keep their symbols in `build/dsym/Voxelium-<build>.dSYM` and ship stripped (`strip -S`); before that the binary's debug map named every object file under `.build`.
- **`scripts/test-dmg.sh`** mounts the image read-only (`diskutil image attach`; `hdiutil attach -mountpoint` is refused here) and checks: the image checksum, the app and the Applications link, `codesign --verify --deep --strict`, the hardened runtime on all 8 binaries, that every linked library is in the bundle or in macOS, no rpaths into this Mac's folders, no jars, keys or Mojang files, no workspace or home paths, and Gatekeeper's verdict (reported only). It then copies the app out as if installed and starts it with an empty data folder and `VXL_ACCOUNT_SERVICE` set to a Keychain service that holds nothing (new in `AccountModel`), so no account is read and macOS asks nothing; the app has to keep running for 8 s. Build 30 passes. Run against an old debug build, it fails 3 checks (no Applications link, no hardened runtime, an rpath into `.build`), so the checks do catch those.
- **Shader compile stutter (2026-12-05), measured.** New tools: the conformance test's `compile` scene (`--compile N --seed S`: N generated programs about the size of a pack's composite pass, with loops, five samplers and a GGX/shadow/bloom body, compiled, linked and drawn once each), `scripts/bench-shaders.sh` (runs it cold with a fresh seed, then twice more with the same seed, on A, B and C), and Mesa patch `0010`: KosmicKrisp adds up the time in each compile, each shader rebuilt from the pipeline cache, each Metal library and each Metal pipeline, and prints a `[kk-compile]` line at most every 2 s while compiling and at exit. `pack-report.py` turns those lines into "shader compiles" per pack.
  - Results, 60 programs: Apple GL 19 / 2.0 / 1.8 ms a program (first / second / third load); B 145 / 2.9 / 2.9; C 74 / 70 / 2.4.
  - On B, cold: 8.4 s in KosmicKrisp, of which 7.3 s is 136 Metal libraries and 1.0 s is 60 render pipelines. The rest (NIR to MSL and all of Mesa) is about 0.1 s. Warm: the same 136 libraries take 2 ms. That is Metal's own per-program cache, which works across processes with the old and the Metal 4 API alike (checked with a scratch program: 71–76 ms, then 0.5 ms). KosmicKrisp never takes a shader from the Vulkan pipeline cache here ("from cache 0"), which costs about 1 ms a program, so it doesn't matter.
  - Where the 54 ms a library goes: with the generated MSL of one program (101-line vertex, 966-line fragment shader), the vertex shader takes 6 ms and the fragment shader 52 ms. A trivial shader takes 1.6 ms, so including `metal_stdlib` isn't the cost. The optimization level `Size` is slower (87 ms). Dropping the 10 `#pragma METAL fp math_mode(safe)` blocks gives 49 ms, and dropping the null-texture branches gives 49 ms, so the cost is the amount of code. KosmicKrisp's `max_unroll_iterations` is 0, so loops reach Metal rolled. Run in parallel, the same compile takes 28 / 15 / 10 / 10 ms each at 2 / 4 / 8 / 16 at a time (10 cores).
  - Why that parallelism isn't used: Zink precompiles at link time (`gfx_program_precompile_job`) only through pipeline libraries or shader objects. KosmicKrisp fills in the pipeline-library properties but advertises neither extension (its comment: "we don't support GPL nor shader objects for now"), and no upstream merge request for either was found (searched 2026-12-05). KosmicKrisp's fragment MSL depends on pipeline state (target formats, blend, depth/stencil, samples), so compiling ahead with a guessed state would often miss.
  - MoltenVK: the second load still compiles (70 ms a program; `sample` shows the wait in `MVKShaderLibrary::compileLibrary`). The third is fast, so the code a second run generates differs from the first, probably because Zink rebuilds from Mesa's cache. MoltenVK's SPIRV-Cross output compiles twice as fast as KosmicKrisp's for the same programs.
  - Nothing is faster yet. The options are in KNOWN_ISSUES.
- **MSL 4.1 was the slow part (2026-12-05).** Compared with MoltenVK's SPIRV-Cross output for the same program, KosmicKrisp's fragment MSL is longer (966 lines against 203) but compiles nearly as fast: 48 against 43 ms. These timings come from a scratch program that changes a constant on every compile, so neither Metal's front end nor its back end can reuse earlier work. The earlier test only changed a comment and reused the back end. Inside the driver, though, the same fragment shader took 119 ms. A per-library log (`VXGL_KK_COMPILE_LOG=1`, added to patch 0010) showed why: KosmicKrisp compiles with MSL 4.1 on macOS 27 (`kk_physical_device.c`), and MSL 4.1 is slow for everything. KosmicKrisp's fragment shader takes 49 / 120 / 51 ms at 4.0 / 4.1 / 3.2, and MoltenVK's 45 / 113 / 46. KosmicKrisp uses 4.1 only to offer `shaderSharedFloat32AtomicAdd`.
  - Mesa patch `0011` (`mtl_new_library`): when 4.1 is asked for, compile with 4.0 first, quietly, and use 4.1 only if that fails. `VXGL_KK_MSL_4_1=1` turns this off. New conformance scene `shared_float_atomic` (64 × `atomicAdd(shared float, 0.5)` per group) needs 4.1. On B it fails at 4.0, falls back to 4.1 and gives 32. Every other shader in the conformance run compiled at 4.0.
  - Result, 60 programs: B's first load 145 → 74 ms a program (Metal libraries 7.3 → 3.1 s; render pipelines unchanged at 1.0 s), the same as MoltenVK's 74. Later loads stay at 2.9 ms. KosmicKrisp's own internal kernels compile once more at 4.0 (about 0.9 s on the first run after the update), then come from Metal's cache.
  - Found by the new scene: on C, float atomic add on shared memory gives −2 where 32 is expected. `test-layer.sh` lets that scene fail on C, like `geometry_shader`.
  - All tests pass: conformance on B (16 + 17 scenes) and C, GLFW, SDL and LWJGL.
- **In the game (2026-12-05, the user):** BSL on B, 1.21.11, the first load after patch 0011 (so every shader was compiled again). The `[kk-compile]` totals: 41 compiles in 3.6 s, slowest 236 ms. For BSL itself `pack-report.py` reports "40 in 3.5 s (89 ms each), 97% of it in Metal". The 16 internal kernels took 0.3 s once. Frames: the first two 10 s windows had a slowest frame of 1.4 and 1.6 s (several pipelines compiled in one frame) at 31–34 fps; after that 51.5 and 53.2 fps, slowest 56 and 161 ms. Peak footprint 2.5 GB, 0 errors. So a pack's whole first-load compile is a few seconds, not minutes, and it lands in the first 20 s. A later load of BSL should find Metal's cache (the benchmark: 3 ms a program).
- **BSL's second load (2026-12-05, the user):** same setup, next session. BSL was on at start, turned off before joining the world, and turned on again in the world. Session totals: 29 compiles in 0.31 s (slowest 102 ms), and 46 shaders taken from the Vulkan pipeline cache in 3 ms. The benchmark never used that cache ("from cache 0"); the game does. BSL turned on in the world: 8 compiles in 0.1 s and 36 from the cache. That 10 s window had one 480 ms frame, at the switch, when Iris rebuilds the pack's programs; the next window ran at 58.3 fps with the slowest frame 34.5 ms. The first load's 1.4–1.6 s frames didn't come back. The session's first window had a 3.4 s frame during start-up (resource reload, atlases, the title screen's pipeline), where KosmicKrisp compiled almost nothing (0.0 s). A `sessionserver.mojang.com` read timed out on a download thread (a network hiccup, unrelated to the layer). So on B a pack is slow to compile once, and later loads cost about what Apple GL's do.
- **App icon and a renderer per version (2026-12-05).**
  - *Icon:* Voxelium for iOS's 1024 px artwork (`zalithios` a05b565, `App/Voxelium/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`, copied to `Resources/Icon/AppIcon-ios-1024.png`). iOS masks a full square itself; macOS shows the file as is, so `scripts/make-icon.swift` draws it into Apple's macOS grid: an 824 px rounded square (radius 185.4) on a 1024 px transparent canvas with a soft shadow, at 16–1024 px. `iconutil` makes `Resources/Icon/AppIcon.icns`. `build-app.sh` copies it and sets `CFBundleIconFile`, and `test-dmg.sh` checks for it.
  - *Renderer per version:* `LauncherSettings.versionRenderers` (version ID → backend) with `renderer(for:)` and `setRenderer(_:for:)`. Old settings files load with none. A backend from a newer build drops that entry only, and a damaged value leaves the other settings alone (tests: `aVersionCanHaveItsOwnRenderer`, `versionRenderersTolerateOldAndNewFiles`). A version's Settings tab has a Renderer section ("Use the default" plus the three backends). Play launches with `renderer(for:)`. The Play card shows that renderer, and other installed versions show theirs only when it's their own. Settings → Renderer lists the versions with their own renderer. Deleting a version drops its entry.
  - Tests: 149 LauncherCore tests pass, and the DMG (build 35) passes `test-dmg.sh` with the icon. Not yet looked at in the running app by the user.

## 2026-12-05: UI motion and polish

The Mac app moved almost nothing: the skeleton shimmer was its only animation (Voxelium for iOS 2.5 is the same), and pages, tabs, banners, sign-in steps and loaded rows swapped instantly. Nothing answered the pointer on hover. The user asked for polish and more motion adapted from other launchers, keeping the iOS look, subtle and quick, with a hero backdrop on Play made from the user's own latest screenshot.

- **What other launchers do** (read in source: Modrinth App `apps/app-frontend`, X Minecraft Launcher `xmcl-keystone-ui`, GDLauncher Carbon `apps/desktop`; from notes and wikis: the official launcher, Lunar, CurseForge, Prism, ATLauncher).
  - Most motion is short (0.16–0.3 s) and optional. The official launcher's animated page transitions and Play button are opt-in settings, off by default. Prism (Qt Widgets) and ATLauncher (Swing) hardly animate and are well liked.
  - Patterns taken:
    - one Play button that changes state in place (XMCL's launch button: Launch → Install NN% → Cancel → Kill; GDLauncher's tile);
    - hover on cards with an accent edge and a lift (XMCL `common.css`, 0.3 s; Modrinth's instance card);
    - a first-load stagger, 250 ms fade + 40 ms a row, first load only, off under Reduce Motion (GDLauncher `Library/constants.ts`);
    - steps inside a modal that fade and resize, 200 ms (Modrinth `NewModal.vue`);
    - toasts that slide up with a slight scale and a timer bar (Modrinth `NotificationToast.vue`);
    - a very slow blurred backdrop that stops under Reduce Motion (XMCL `AppMoodBackground.vue`, 24 s drift);
    - directional slides only between sibling views (GDLauncher `modeTransitions.css`, 250 ms).
  - Not taken: animated 3D/seasonal key art (the official launcher, Lunar), anything looping besides the backdrop, and MeshGradient backdrops (macOS 15; the target is 14).
- **`Design/Motion.swift`.** Every animation uses one of a few tokens:
  - `hover`: `.snappy(0.18)`;
  - `content`: `.smooth(0.25)`;
  - `page`: `.smooth(0.2)`;
  - `layout`: spring 0.45 / 0.85;
  - `progress`: linear 0.25;
  - `toast`: `.bouncy(0.35)`;
  - `stagger(i)`: 40 ms × min(i, 10).
- **Turning motion off.** Settings → Appearance → **Animations** (on by default; `UserDefaults` key `VoxeliumAnimations`) and the system's Reduce Motion both turn movement off: scale, slides, lift, shimmer, zoom. Colour and opacity changes then use a 0.15 s fade. Views read this with `@MotionEnabled`, and actions use `vxWithAnimation`.
- **Step 1 (foundation):**
  - Hover on `RowCard` (surface → surfaceHigh plus an accent edge), `ToggleChip`, the round play buttons, the account pill and the accent swatches (with a lift).
  - Hover and a 0.98 press scale on `PrimaryButtonStyle` and `OutlineButtonStyle`. A disabled primary button is now dimmed by the style itself.
  - A 0.97 press scale on every former `.plain` button (`.vxPressable`).
  - The sidebar's selection is one shape that slides between entries (`matchedGeometryEffect`), and the chosen icon bounces once.
  - Pages cross-fade over 0.2 s, and so do accent colour changes.
- **Step 2 (Play page):**
  - *Backdrop.* `ScreenshotFinder` (LauncherCore, 4 tests) picks the backdrop in this order:
    1. the newest `screenshots/*.png` of the last-played version;
    2. the newest screenshot of any version;
    3. the last-played version's world icon (`saves/<world>/icon.png`, written when a world is left);
    4. any world icon.

    `HeroBackdrop` blurs it once with Core Image (at most 1280 px wide; a 64 px world icon is first smoothed up to 512 px) and caches it. The page darkens into its own colour below it, and it scrolls a little slower than the page. The slow zoom (1.0 → 1.06 over 24 s and back) stops while the game starts or runs, when the window isn't in front, and when motion is off. Without a picture there is an accent gradient. The last-played card sits on a material, so it stays readable over the backdrop.
  - *Idle CPU.* The zoom was first a SwiftUI `scaleEffect` animation, and the app used 12–15% CPU at idle redrawing the page every frame. As a Core Animation `transform.scale` animation on a plain layer, the window server runs it and the app sits at 0.0%: six samples of `top` over 12 s, the window in front, the zoom running (two screenshots 6 s apart differ).
  - *Play buttons.* They change in place (`LaunchButton`, `RowLaunchButton`): Play → the step in a few words (Signing in…, Getting Java…, Setting up…, Starting…) → Stop Minecraft while it runs. The banner above keeps the full sentence. The icon pulses while starting, labels and icons cross-fade (`contentTransition`), and the round row buttons show a spinner, then a stop icon.
  - *Progress fill.* `GameLauncher.Event.progress(completed:total:)` is new; Forge and NeoForge's first-launch set-up steps send it, and the big button fills from the left with a percentage. Nothing else at start-up can be counted (Java is one download with no progress callback, and Mojang's files were checked at install), so other steps shimmer instead. Not every step gets a bar, because there is nothing honest to fill it with.
  - *Banners and chips.* Banners slide in from the top and fade, and a failed start shakes its banner once (or flashes red with motion off). The Stop button moved from the running banner onto the Play button. Chip numbers roll (`numericText`), and the other installed versions appear with the stagger.
- **Step 3 (lists, loading, the version page):**
  - *Staggered rows.* Rows appear 40 ms apart, fading and rising 6 pt (`vxAppear`), on: the Install list (per Releases/Snapshots), mods, resource packs and shader packs, worlds, and the Modrinth, CurseForge and modpack results.
    - Rows that scroll into view more than 0.6 s after their list first appeared just show.
    - In search results, "Load more" staggers from its first new row (`PagedAppear`).
    - A first try animated the whole Install list as the placeholders went. A screenshot 0.9 s in showed the rows briefly covering the Releases/Snapshots chips, so only the rows animate now.
  - *Changes in lists.* Mods and packs switched on or off, removed, imported or updated, and worlds imported or deleted, animate in the list (item IDs stay stable across on/off). A switched-off item fades to 60%. Messages slide in.
  - *Images.* Project icons fade in over 0.2 s onto a placeholder tile (`FadingIcon`).
  - *Version page tabs.* One selected capsule slides between the chips (`matchedGeometryEffect`; also Releases/Snapshots on Install). The pane pushes in from the side of the new tab.
  - *Install progress.* The bar glides between updates and the counts and percentage roll. A finished install shows a bouncing tick, and a failure shakes.
  - *Colours.* The browse lists and the content rows use Voxelium's colours instead of the system's green, red, orange and secondary.
  - *Development switch.* `VXL_UI_TAB=install|accounts|settings` opens the app on that page, for screenshots (macOS doesn't let a script press keys without Accessibility access).
- **Step 4 (sheets, toasts, feedback):**
  - *Toasts* (`Design/Toast.swift`). Short notes at the bottom of the window. Each slides up while growing from 92% (`.bouncy(0.35)`), its icon bounces, and a thin bar shows the 3.5 s it stays. Pointing at it stops the clock; ✕ closes it. One shows at a time.
    - Used for: a version installed (`LauncherModel.announce`, successes only), a modpack installed, Minecraft closing normally (instead of the "Minecraft exited" banner, which stayed until the next launch), the sign-in code copied, and every success message of the mods, packs and worlds tabs.
    - Errors stay on the page as banners or sheets.
    - `VXL_UI_TOAST="text"` shows one at start, for screenshots.
  - *Steps inside cards and sheets.* The Microsoft sign-in card's steps (button → working → code → failed), the modpack install section (working → installed or failed) and the loader build row fade and blur into each other (`blurReplace`), so they change size smoothly. Failures shake once.
    - In the modpack install section, the counts roll, and "Installed" ticks with a bounce. Its text now says the pack is under Installed on the Play page (the Mac has no Versions page).
  - *Other one-off effects.* The install sheet's loader tiles get hover, and the Install button's title cross-fades as the loader changes. The game-ended sheet's warning icon bounces once and the log tail fades in. Play's empty state has a cube that bounces once. Nothing loops.
- **Step 5 (Mac cleanups found while surveying):**
  - *Refresh.* Pull to refresh (`.refreshable`, which does nothing with a Mac mouse) is now View → Refresh (⌘R): the installed versions and Mojang's version list.
  - *Mods and packs.* The footer said "Swipe left to remove one"; rows now have a right-click menu (Show in Finder, Remove…), and the footer says so. Worlds already had one.
  - *iOS-only and deprecated code.* Dropped `presentationDetents`, `presentationDragIndicator` and `submitLabel`. The one-parameter `onChange` (deprecated in macOS 14) is gone from the browse views.
  - *Colours and corners.* The browse and project views use Voxelium's colours instead of the system's green, red, orange and secondary. Corner radii come from `VX.Radius` instead of a literal 8.
  - *Warnings.* `Banner` has a button-less initialiser, which removes a compiler warning that will become an error in a later Swift language mode. The shake modifier is non-generic, which avoids a Sendable warning.
- **Checks (2026-12-05):** 153 LauncherCore tests pass (149 plus 4 for `ScreenshotFinder`). DMG build 41 passes `test-dmg.sh`. Screenshots taken by a script show: Play with the backdrop and the material card, the Install list's stagger (frames 0.5–2 s in), Install with Animations off (complete, no stagger), Accounts with a toast, and Settings ("animations on").
  - Idle CPU on Play with the zoom running: 0.0%.
  - Not checked by hand: hover, and a real launch through the Play button's steps. Both need the user: a script can't move the pointer or press keys without Accessibility access.

## 2026-12-06: the things that didn't need the user

- **Java arguments per version.** A version's Settings tab has a Java arguments field (`LauncherSettings.versionJVMArguments`, version ID → the text as typed).
  - *Parsing* (`JVMArguments.parse`): words split like a shell's (quotes and backslashes). Every word must be an option, and options that change what Java runs (`-cp`, `-jar`, `--module-path`…) are refused, because Voxelium builds them.
  - *Saving.* The field shows a problem as you type and saves only valid text. Text that is somehow invalid gives no arguments at launch, so a typo never stops the game.
  - *Order.* The arguments go after Voxelium's memory and renderer options (so `-Xmx` there wins) and before Minecraft's.
  - `vxl launch` takes `--jvm "<options>"`. Deleting a version drops its entry. Tests: 4 new (`JVMArgumentsTests`), 157 in all.
- **MoltenVK's float atomics (Mesa patch 0012).** On C, `shared_float_atomic` gave −2 where 32 is expected.
  - *Cause.* MoltenVK's MSL for the program (`MVK_CONFIG_DEBUG=1`) showed `atomic_fetch_add_explicit((threadgroup atomic_uint*)…, as_type<uint>(as_type<float>(1056964608u)))`: an integer add of 0.5's bits. Zink lowers shared memory and buffers to `uint` arrays, so its `OpAtomicFAddEXT` has a float result but a pointer to a `uint`. SPIRV-Cross follows the pointer's type; KosmicKrisp follows the instruction's and gets it right.
  - *Fix.* In Zink's `rewrite_bo_access`, on MoltenVK only, `nir_lower_atomics` turns float add, min and max on shared memory and buffers into a load and a compare-and-swap loop, so the float math happens in the shader.
  - *Checks.* `shared_float_atomic` passes on C (32.0) and B. A new scene, `buffer_float_atomic` (1 + 256 × `atomicAdd(buffer float, 0.25)` = 65, and the next float left alone), passes on both. It wasn't run against the build without 0012. `test-layer.sh` now allows only `geometry_shader` to fail on C.
- **Side by side with Voxelium for iOS 2.5 (M1's last check).** `docs/screenshots/side-by-side-{1-play,2-install,3-accounts,4-settings}.jpg`, Mac on the left.
  - *iOS.* The 2.5 app (`218ba52`) was built for the Simulator from the iOS repo, unchanged, with the build output in `build/ios-sim/`: `xcodebuild … -destination 'generic/platform=iOS Simulator' -derivedDataPath <here>/build/ios-sim ARCHS=arm64 CODE_SIGNING_ALLOWED=NO`. Its x86_64 Simulator slice doesn't compile (`JITSupport.m` reads arm64 thread registers), hence `ARCHS=arm64`. It ran on an iPhone 18 Pro Simulator (iOS 27.0) with no data.
  - *Mac.* `scripts/side-by-side.sh` opens the app on each page with an empty data folder, an empty Keychain service and the default accent. The accent is passed as `-VoxeliumAccent voxelium`, so the saved one (white on this Mac) isn't changed. The script captures each window and composes it with the iOS picture.
  - *What matches.* Titles, section names, wording, card and button styles, chips, colours and the order of the pages.
  - *What differs on purpose.* A sidebar instead of the tab bar, and no Controls page (touch controls). No JIT banner or JIT settings. A Renderer row in Settings. No offline profile: Microsoft sign-in only, a rule of this project. The Keychain wording says Mac. Also differing: the search field's blue focus ring (the Mac's own, when the page opens with the field focused) and the version in About (0.1).
- **An Intel build, checked under Rosetta on the M4.**
  - *Layer.*
    - `scripts/build-mesa.sh x86_64` cross-compiles Zink, EGL and libGL with a Meson cross file into `build/mesa/zink-x86_64/`, without KosmicKrisp (Metal 4, Apple silicon only) and so without LLVM or CLC.
    - `ARCH=x86_64` builds GLFW, SDL3 and the conformance app into their own folders.
    - `ARCH=x86_64 scripts/package-layer.sh` puts them with the universal MoltenVK into `build/vxgl-x86_64/`.
  - *Results under Rosetta (`arch -x86_64`).*
    - Conformance on C, core and compat: the same as arm64 (16 and 17 pass; only `geometry_shader` fails), including both float atomic scenes.
    - 300 frames at 1080p: 0.88 ms a frame against 0.74 ms native. Apple GL under Rosetta: 0.54 ms.
    - `ARCH=x86_64 scripts/test-glfw.sh --hold 3` and `test-sdl.sh`: stock (A) and vxgl-mvk (C) windows draw the right colours. Uncapped GLFW frames on C: 1.1–2.1 ms at 2560×1440.
    - Logs are in `build/logs/rosetta/`, `build/logs/glfw/*-x86_64.log` and `build/logs/sdl/*-x86_64.log`.
  - *App.*
    - `GLLayer` no longer requires KosmicKrisp: it needs GLFW, SDL3, EGL and libGL, and each Vulkan driver is checked per backend. KosmicKrisp counts only in an arm64 process.
    - Renderer settings say "Needs a Mac with Apple silicon" for B on Intel. New test `anIntelLayerHasNoKosmicKrisp` (158 in all).
    - `build-app.sh` takes `VXL_ARCHS="arm64 x86_64"`: it builds both slices (copied out one by one, since SwiftPM uses one product folder) and joins them and the layers with `lipo`.
    - `build-dmg.sh` makes the DMG universal once the Intel layer exists. `test-dmg.sh` checks both slices of every library and starts the x86_64 slice under Rosetta.
    - Build 45 (`Voxelium-0.1-45.dmg`, universal, 22 MB against 14.6 MB for arm64 only) passes `test-dmg.sh`, including the new checks. `test-layer.sh` now also runs the Rosetta conformance (A and C) whenever the Intel layer is built; all runs pass.
  - *Not checked.* Rosetta runs on the M4's GPU, so Intel GPUs and their MoltenVK limits aren't covered. No game was played under Rosetta: it needs x64 Java and a real launch by the user. No real Intel Mac was tested.
- **The sign-in callback ran on the wrong thread.** The app log had `data race detected: @MainActor function at VoxeliumMac/AccountModel.swift:77 was not called on the main thread`, from the Microsoft web sign-in on 2026-12-03. The `ASWebAuthenticationSession` completion closure was written inside the `@MainActor` `AccountModel`, so Swift made it main-actor code. AuthenticationServices calls it on a queue of its own. The runtime only warned there; a stricter runtime stops the app.
  - *Fix.* The handler now comes from a `nonisolated` static function (`liveCompletion`) and only resumes the continuation.
  - *Check.* A scratch repro has a session in a Swift 5 module that calls its handler on a background queue, like an SDK framework. With the old shape it traps (exit 133); with the new one it returns normally. A real sign-in with the fix hasn't been done yet: it needs the user.

