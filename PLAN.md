# PLAN: a Minecraft: Java Edition launcher for macOS with its own GL layer

Status: **approved 2026-12-03. M0 and M1 done** (the side-by-side screenshots with iOS 2.5 since 2026-12-06: `docs/screenshots/`). **M2:** vanilla 1.21.11 and 26.3 (patched SDL3) both reach a world on backend B; the 30-minute run is still to do (the faster presenter is M5). **M3 done (2026-12-04):** Forge/NeoForge set-up runs on the Mac; Fabric + Sodium + Iris render on backend B on 1.21.11 and 26.3, including the user's compute pack Singularity (needs GL 4.3+); backend C (Zink on MoltenVK 1.4.2) passes the conformance and window tests apart from geometry shaders and runs 26.3 with Sodium + Iris in game. NeoForge and Quilt are set up but not yet played (see docs/ENGINEERING_LOG.md). **M4 done (2026-12-04):** all 7 packs recorded on A, B and C (Sildur's Vibrant not played on C). On B six of the seven draw, after Mesa patch 0009 fixed Noble. On C five draw, after patch 0008 fixed MakeUp. Photon can't run on any backend: Apple's 32 KB threadgroup memory on B, and 16 texture samplers on A and C. **M5 started (2026-12-04):** the presenter's 16 ms floor is gone (uncapped frames about 1 ms at 2560×1440 on B and C). The DMG builds and passes its checks (`scripts/build-dmg.sh`, 2026-12-05): hardened runtime throughout, signed ad hoc until the user's Developer ID is installed; the same script then signs with it, notarizes and staples. Shader compiles are measured (`bench-shaders.sh`; game logs carry `[kk-compile]` totals): a pack's first load on B was 7.6 times Apple GL's. Compiling with MSL 4.0 instead of 4.1 (Mesa 0011) halved it to about 4 times. Later loads are as fast as Apple GL's. Float atomics on C give the right sums since Mesa 0012 (2026-12-06). Still to do: the FPS table and a clean-Mac install. Faster first loads would need pipeline libraries or shader objects in KosmicKrisp.
Written 2026-12-03 on an Apple M4 (16 GB) running macOS 27.0, with Xcode 27.2 and Swift 6.4.2.
The research behind it is in [docs/RESEARCH_TRANSLATION_LAYERS.md](docs/RESEARCH_TRANSLATION_LAYERS.md).

Working name: **Voxelium for Mac.** It shares its look with Voxelium for iOS. Mojang's brand rules don't allow "Minecraft" in a product name, so the folder name is not the app name. The layer is called **VXGL**.

## 1. Goal, and the honest headline

The goal is to make Iris and OptiFine shader packs run well on a Mac. Apple's OpenGL stops at 4.1 and is deprecated.

What the layer can and can't do:
- **Apple's GL 4.1 is already a decent baseline.** It has geometry shaders, GLSL 4.10 and float render targets. Many popular packs run on it today: BSL, Complementary with coloured lighting off, MakeUp, Sildur's. A layer only helps if it gives *more* than 4.1.
- **What 4.1 lacks, and Iris checks for, is GL 4.3-class features:** compute shaders, SSBOs and image load/store. Packs that use them (Mellow, Noble, Photon, Visual Vibrance, and the coloured-lighting options of Complementary/BSL) either fail or turn those features off on a Mac.
- **The brief's pipeline can't provide those.** It was GL → OpenGL ES 3.x → ANGLE → Metal, but ANGLE's Metal backend stops at **OpenGL ES 3.0**: `kMaxSupportedGLVersion = gl::Version(3, 0)` on ANGLE `main` today. It has no compute, SSBOs, image load/store or geometry shaders, so it is *less* than Apple's GL 4.1. On Voxelium for iOS this path (MobileGlues on ANGLE) ran BSL and MakeUp after 12 patches, and every compute pack failed.
- **Mesa's Zink on KosmicKrisp is what works.** Zink is OpenGL on Vulkan; KosmicKrisp is Mesa's Vulkan on Metal 4. On this M4 and on an iPhone it gave **GL 4.6 core with working compute shaders**, and Minecraft 1.21.11 with Sodium, Iris and Mellow (a compute pack) ran.
- **So the layer is built Zink-first** (the user's decision, 2026-12-03). It is our own front end over Mesa Zink + KosmicKrisp. ANGLE and Apple's native GL stay as switchable backends for comparison.
- **Limits no layer can hide:**
  - Apple GPUs have 32 KB of threadgroup memory. Photon needs 36 KB, and fails on a MacBook with any API.
  - KosmicKrisp has no transform feedback, so Zink needs a GL version override. Geometry shaders now work: measured at M0.

## 2. Workspace

- `/Volumes/SanDisk` is **exFAT**. It has no symlinks and no real permissions, and it scatters `._` files, which would break JDK bundles, the Mesa/ANGLE builds and code signing. So the project lives on an **APFS sparse bundle stored on the SanDisk**: `/Volumes/SanDisk/MinecraftLauncher.sparsebundle`. It holds up to 200 GB, grows on demand, and is **mounted at `/Volumes/SanDisk/MinecraftLauncher`**. Nothing else on the drive was touched.
- **To mount it after a reboot or replug:**
  ```bash
  diskutil image attach --mountPoint /Volumes/SanDisk/MinecraftLauncher /Volumes/SanDisk/MinecraftLauncher.sparsebundle
  ```
  Later, the launcher will check this on start and offer to do it.
- The volume has owners disabled, so every file belongs to the current user. That is fine for builds and signing.
- **Nothing goes on the internal disk.** Every build and run script sets these inside the workspace:
  - `DERIVED_DATA` (Xcode `-derivedDataPath build/DerivedData`);
  - `SWIFTPM` caches (`--cache-path .cache/swiftpm`, `--scratch-path .build`);
  - `CLANG_MODULE_CACHE_PATH`, `TMPDIR`, `MESA_SHADER_CACHE_DIR`, `GRADLE_USER_HOME`;
  - `PIP_CACHE_DIR` and micromamba's root.

  The internal disk has about 24 GB free today. It is treated as off-limits anyway.

```
MinecraftLauncher/
├─ PLAN.md, README.md, LICENSE (GPL-3.0)
├─ Package.swift               SwiftPM: LauncherCore + tests
├─ Sources/LauncherCore/       from VoxeliumCore (provenance in each file header)
├─ Launcher/                   SwiftUI macOS app (Xcode project)
├─ Layer/                      VXGL: C/ObjC/C++ (libVXGL.dylib, window shims, presenter)
├─ Tests/                      swift-testing; Layer/conformance (vxgl-conformance)
├─ scripts/                    build-mesa.sh, build-angle.sh, build-glfw.sh, … (pinned, reproducible)
├─ patches/                    mesa/, angle/, glfw/, sdl3/ (numbered, one reason each)
├─ docs/                       COMPATIBILITY.md, KNOWN_ISSUES.md, research, engineering log
├─ tools/        (ignored)     cmake, ninja, meson, depot_tools, micromamba: local copies
├─ third_party/  (ignored src) pinned sources fetched by scripts
├─ build/        (ignored)     all build output, DerivedData
└─ game/         (ignored)     instances/, runtimes/, assets/, libraries/, versions/, logs/
```

## 3. Launcher architecture

**Language:** Swift 6.4 and SwiftUI for macOS 14+. The VXGL layer needs macOS 26+ on Apple Silicon (KosmicKrisp requires Metal 4). C, Objective-C and C++ are used only in `Layer/`.

**Reuse from Voxelium for iOS.** The code is copied from the iOS repo (zalithios, github.com/Vortroxious/Voxelium-launcher) at `218ba52`; the iOS repo itself is not touched. VoxeliumCore is already a SwiftPM library with no UIKit, tested on macOS.

| Area | Reused files | Change for macOS |
|---|---|---|
| Version manifest, version JSON, rules | `Manifest/*` | Add the `osx`/`arm64` (and `x86_64`) platform. Keep Mojang's macOS LWJGL natives for native GL. |
| Downloads | `Download/*` | None: bounded concurrency, retry, SHA-1 check, atomic move |
| Install and launch planning | `Launch/{GameFilePlanner,GameInstaller,LaunchPlanner,VersionResolver,ModLoaders,ForgeInstaller,ForgeLaunch,UpdateCheck}` | Launch the game as a child `java` process instead of the in-process JNI bridge. Add the renderer arguments (§4). |
| Microsoft sign-in | `Accounts/{MicrosoftAuth,Keychain}` | macOS Keychain. `ASWebAuthenticationSession` on macOS. |
| Content | `Content/{Modrinth,CurseForge,ContentManager,IrisSettings,Modpack,ZipReader,WorldManager,GameOptions}` | Shader-pack management is already there |
| Logging, settings, paths | `Logging/*`, `Config/*`, `Paths/AppPaths` | Root is `game/` in the workspace (in release builds, a folder the user picks) |
| Dropped | `StikDebugJIT`, `JITReadiness`, `NetworkRoute`, `MachO` (iOS checks), `Controls/*`, `RulePlatform.iOSDefault` | Not needed on a Mac |

**New pieces:**
- **Game process.** `Process` runs the instance's Java with the planned classpath and arguments. stdout and stderr stream into the log view and into `game/instances/<id>/logs/launcher-jvm.log`. On exit, the crash viewer reads `crash-reports/` and `hs_err_pid*.log`.
- **Java runtimes.**
  - The major version comes from the version JSON's `javaVersion.majorVersion`; very old versions without it get Java 8.
  - 17, 21 and 25 are **Eclipse Temurin** JREs for macOS aarch64, from `api.adoptium.net/v3`; 25.0.5.1+2 is the newest 25.
  - 8 is **Azul Zulu 8** for macOS aarch64 (8.0.514 today), because Adoptium has no macOS aarch64 Java 8.
  - The checksum comes from the API, is verified, and is recorded. Runtimes are unpacked to `game/runtimes/<vendor>-<version>-<arch>/`.
  - Intel gets the x64 builds. Adoptium will not build JDK 27 for macOS x64.
- **Instances.** Each instance has its own folder, mod loader, JVM arguments and memory, renderer backend (§4), environment overrides, and shader-pack folder.
- **Mod loaders.** Fabric, Quilt and NeoForge come first, reusing ModLoaders and ForgeInstaller; Forge comes after that.
- **Content.**
  - Modrinth and CurseForge browsing and modpacks.
  - The CurseForge API key is read from git-ignored `Config/curseforge.key`, as in Voxelium.
  - OptiFine can't be redistributed, so the user supplies its jar and the launcher places it.
- **Sign-in** (decided 2026-12-03):
  - The official flow uses the user's own Azure app ID (device code, `consumers` tenant) once Mojang approves it.
  - Until then, the Live web sign-in Voxelium uses: Microsoft's own launcher client `00000000402b5328` in `ASWebAuthenticationSession`.
  - Either way, the chain is Xbox Live → XSTS → Minecraft services, with an entitlement check.
  - Tokens go in the Keychain only.
  - The launcher never sees a password, and there are no offline accounts.
- **Licence: GPL-3.0.** VoxeliumCore is GPL-3.0 and contains ZalithLauncher2-derived code. Every dependency we plan to use is compatible (§9 and the research doc).

### 3b. UI: as close as possible to Voxelium for iOS 2.5

Voxelium for iOS 2.5 has dark slate surfaces with one accent colour, light and dark modes, and 25 accent colours in Settings → Appearance. The Mac app reuses the design files as source (`Design/{VoxeliumTheme,Accent,Components}.swift`) and ports the screens with the same structure and wording.

| iOS screen (`App/Voxelium/…`) | macOS | Differences |
|---|---|---|
| Tab bar: Play, Install, Accounts, Controls, Settings | Sidebar: Play, Install, Accounts, Settings (done, M1) | No Controls: keyboard and mouse. Drawn in the accent colours. Go ⌘1–⌘4 |
| `Play/PlayView`, `LaunchFlow` | Same: last-played card, installed versions, launch (done, M1) | No JIT banner. A Stop button while the game runs. A renderer chip on the last-played card (M2) |
| `Install/InstallView`, `InstallVersionSheet` | Same | Sheet becomes a window-modal sheet |
| `Version/VersionView`, `ContentLibraryView`, `WorldsView` | Same: mods, resource packs, shader packs, worlds, per-version settings | Adds a renderer section and Java arguments per version (done 2026-12-05 and 2026-12-06) |
| `ModrinthBrowseView`, `CurseForgeBrowseView`, `ModpackBrowseView` | Same | Wider grid on large windows |
| `Accounts/AccountsView` | Same | Microsoft only |
| `Settings/{SettingsView,GameSettingsView,AppearanceView,LogsView}`, `AboutView` | Same | JIT and Diagnostics dropped; **Renderer** section added (backends, VXGL diagnostics) |
| Game-ended sheet | Same, plus a crash viewer | Opens `crash-reports/` and `hs_err` |
| `Design/Orientation.swift`, UIKit-only bits | Removed | Mac windows resize; menu-bar commands and keyboard shortcuts. Pull to refresh is View → Refresh (⌘R); swipe to remove is a right-click menu |
| Motion (iOS 2.5: the skeleton shimmer only) | **Mac only (2026-12-05):** `Design/Motion.swift`, `Design/Toast.swift`, `Play/HeroBackdrop.swift`, `Play/LaunchButton.swift` | Same layout, colours and wording, with motion added. Hover and press feedback, a sliding sidebar and tab selection, page cross-fades, staggered lists, fading icons, sliding banners, toasts. A Play button that shows the start-up steps and becomes Stop. A blurred backdrop from the user's own newest screenshot. Settings → Appearance → Animations and Reduce Motion turn the movement off. The iOS app could take `Motion.swift` as is later (not done; the iOS repo isn't touched from here) |

M1's exit check includes screenshots side by side with the iOS app: `docs/screenshots/side-by-side-*.jpg` (2026-12-06, `scripts/side-by-side.sh`).

## 4. Rendering backends (chosen per instance)

| # | Backend | Path | Hardware | Role |
|---|---|---|---|---|
| A | **Native** | Apple GL 4.1 (Mojang's LWJGL natives as shipped) | All Macs | Baseline, M1 |
| B | **VXGL / Zink-KK** | Minecraft → LWJGL → `libVXGL` → Mesa Zink → KosmicKrisp → Metal 4 | Apple Silicon, macOS 26+ | **Main target** |
| C | **VXGL / Zink-MVK** | … → Mesa Zink → MoltenVK → Metal | Intel and fallback | Intel route, comparison |
| D | **VXGL / ES** | … → our GL→GLES 3.0 translator → ANGLE (Metal) | All Macs | Comparison and research, as briefed |
| (V) | Minecraft's own Vulkan renderer (26.x) | LWJGL Vulkan → Mojang's bundled MoltenVK, or KosmicKrisp via `-Dorg.lwjgl.vulkan.libname` | 26.x | Vanilla 26.4 defaults to Vulkan. Iris is OpenGL-only; Vulkan pack mods (Vitrail) are a separate track. |

- **Backend D in detail:** it translates GLSL with glslang → SPIR-V → SPIRV-Cross (ESSL 3.00), and caches the result on disk.
  - It needs emulation for what ES 3.0 lacks: `GL_CLAMP`, `glGetTexImage` (read back through an FBO), texture swizzles, the multi-draw loops, and immediate mode.
  - Geometry and compute shaders can't be emulated there in any useful way.
  - It is kept for comparison, for old versions, and in case ANGLE's Metal backend gets ES 3.1.
- **Licence boundary:** MobileGlues (LGPL-2.1) is used as a reference only. Any code copied from it stays in a separate LGPL file or library.

## 5. VXGL layer design

1. **`libVXGL.dylib`** is what LWJGL loads (`-Dorg.lwjgl.opengl.libname=…/libVXGL.dylib`).
   - It exports every GL 4.6 core and compatibility entry point, plus `glXGetProcAddress`-style lookup, and dispatches through a table to the active backend.
   - On Zink, the table is Mesa's own dispatch. Voxelium needed this because Mesa ships no libGL on Apple platforms; its patch 0007 exports 2,324 entry points.
   - Our own code sits in front of it: workarounds, the shader cache and diagnostics.
2. **Context and window.** Minecraft creates its window and context through LWJGL: GLFW up to 26.2, and SDL3 from 26.3, per Voxelium's 26.3 findings.
   - We ship our own builds, loaded through `-Dorg.lwjgl.glfw.libname` and `-Dorg.lwjgl.sdl.libname`:
     - **GLFW 3.4**, patched so that an OpenGL context request on macOS goes to VXGL;
     - **SDL3**, patched the same way.
   - The window stays a normal `NSWindow`, and VXGL renders into its `CAMetalLayer`.
   - The game's Java code is not modified.
3. **Presentation.** First choice: Mesa's own Metal window system (`VK_EXT_metal_surface` + Zink's kopper) through Mesa EGL on macOS, if it can be made to accept a `CAMetalLayer`. Otherwise, the game draws into an IOSurface-backed image that VXGL presents with Metal, without a copy. On iOS Voxelium used a read-back, which is the slow version.
4. **Frame pacing: at most 2 frames in flight.** A first-hand finding: Zink on KosmicKrisp with nothing waiting queued 3.7 GB of GPU work by frame 3000 on this M4. Swap waits for the fence from two frames back. VSync and an uncapped mode are both offered.
5. **Shader cache.**
   - Mesa's disk cache, under `game/cache/vxgl/<backend>/<mesa-version>/`, with one directory per GL version mode. Voxelium found a Mesa crash when a 4.6 cache entry was reused by a 2.1 context.
   - Later (M5), Metal binary archives and asynchronous pipeline compile.
6. **GL version.** Zink reports what the Vulkan driver supports. KosmicKrisp has geometry shaders now but no transform feedback, which Mesa needs for GL 3.0. So by itself Zink still reports GL 2.1, and VXGL sets `MESA_GL_VERSION_OVERRIDE=4.6` / `MESA_GLSL_VERSION_OVERRIDE=460`. M0 measured this: with the override, 4.6 core and compatibility both pass every applicable conformance scene.
7. **Feature map** (the brief's list, and who provides each feature):

| Feature | Backend B (Zink-KK) | Backend D (ES 3.0) |
|---|---|---|
| Compute, SSBOs, image load/store | Native, verified on M4 | Not possible |
| Geometry shaders | Native: KosmicKrisp `geometryShader=1`, conformance scene passes (M0) | Not possible |
| Transform feedback | Version override for now (Minecraft and the target packs don't use it) | Not possible |
| Multi-draw indirect | Native | Loop of draws |
| `glGetTexImage`, `GL_CLAMP`, swizzles, immediate mode | Native (Mesa compatibility profile) | Emulated in VXGL-ES |
| GLSL 1.10–4.60 | Mesa's compiler | glslang → SPIR-V → SPIRV-Cross ESSL |

8. **Diagnostics.**
   - `VXGL_TRACE=1` logs calls, errors, shader compile/link logs and the translated source.
   - In debug builds GL errors are checked after each call. MobileGlues hid all errors, which cost Voxelium days.
   - A per-frame stats overlay.
9. **Pack fix-ups:** a small table of GLSL rewrites applied before compile, keyed by pack and shader hash. Each one is recorded in `docs/KNOWN_ISSUES.md`.

## 6. Milestones

| | Contents | Exit criteria |
|---|---|---|
| **M0** | Workspace (done); local toolchain in `tools/`; `build-mesa.sh` builds Mesa (pinned) Zink + KosmicKrisp + EGL for macOS arm64 with our patches; ANGLE build script (asks before the large checkout); `vxgl-conformance` skeleton | The conformance CLI gets a GL 4.6 context through Zink-KK on this M4 and passes the compute SSBO scene. Geometry-shader status measured. |
| **M1** | LauncherCore ported and tested; SwiftUI app with the Voxelium UI (§3b); Microsoft sign-in; install vanilla; Java runtime management; launch on **native GL** | Vanilla 1.21.11 and 26.3 reach a world with a real account. Logs and crash viewer work. `swift test` passes. UI screenshots match iOS. |
| **M2** | `libVXGL` + patched GLFW/SDL3 + Metal presenter; vanilla on backend B | Vanilla 1.21.11 (and 26.3 on OpenGL) plays for 30 min on Zink-KK, with flat memory and conformance scenes green |
| **M3** | Fabric/Quilt/NeoForge install; Sodium + Iris on backend B; backend C (MoltenVK) built | Sodium + Iris on 1.21.11 and 26.3 render with no shader pack, on B; C launches |
| **M4** | Shader packs; per-pack table | Complementary Reimagined, BSL, Sildur's Vibrant and MakeUp Ultra Fast recorded in COMPATIBILITY.md on A/B/(C/D); compute packs (Mellow, Noble, Photon) tried; fixes or honest "won't work" entries |
| **M5** | Performance pass (Metal frame capture, shader cache, async compile, frame pacing); Developer ID signing, hardened runtime, notarization, DMG | Signed, notarized DMG installs on a clean Mac. FPS table for each pack and backend. |
| Intel | After M3: x64 builds, backends A, C and D. **2026-12-06:** universal app and DMG; the x86_64 layer (Zink on MoltenVK) passes the conformance and window tests under Rosetta | Vanilla and Iris on an Intel Mac, if the user has one to test (a game under Rosetta first) |

## 7. Testing

- **Unit tests:** `swift test` for LauncherCore. The reused Voxelium tests come along: manifest, rules, downloads with a mock transport, the Microsoft sign-in with mocked responses, Modrinth/CurseForge parsing. Plus macOS rules, runtime selection and launch arguments.
- **`vxgl-conformance`:** a CLI and a small window app. It renders each scene through a chosen backend, reads the pixels back, and compares them with references made on native GL 4.1, with a tolerance. Where GL 4.1 can't render a scene, the reference is a known value. Scenes:
  - clear and triangle; textured quad with mipmaps and `GL_CLAMP`; sRGB;
  - FBO with multiple render targets (`RGBA16F`, `R11F_G11F_B10F`, `RGB10_A2`, `RGBA16`);
  - depth and shadow samplers; UBO; texture swizzle; `glGetTexImage`;
  - instancing and base vertex; multi-draw and multi-draw indirect;
  - geometry shader; compute + SSBO; image load/store; subgroup reduction;
  - a 3000-frame memory run.
  It runs from `scripts/test-layer.sh`, and every layer change has to keep it green.
- **In game:** a scripted run (launch, join a fixed test world, stand 60 s, quit) records FPS, memory and GL errors for the compatibility table.

## 8. Risks

| Risk | Likelihood | What we do |
|---|---|---|
| KosmicKrisp lacks transform feedback (geometry shaders: present since M0's Mesa `d6cc2dc2e495`) | Certain | GL version override. Anything using transform feedback fails; neither Minecraft nor the target packs use it. Watch upstream. |
| KosmicKrisp/Zink bugs in game: crashes, rendering errors | High | Patches in `patches/mesa/`, upstreamed where possible. MoltenVK backend as a cross-check. |
| Apple's 32 KB threadgroup limit (Photon) | Certain for some packs | Recorded as "won't work" with the reason. No layer can change hardware. |
| Context and window hooking across GLFW 3.4 and SDL3 versions | Medium | Ship our own builds per LWJGL series; version-checked at launch |
| Presentation latency or extra copies | Medium | IOSurface zero-copy; measured in M2 |
| Mesa build on macOS: LLVM/libclc host tools (about 1.2 GB on Voxelium) | Medium | Reuse Voxelium's recipe (micromamba, conda-forge) inside `tools/` |
| ANGLE checkout size (depot_tools/gclient, typically well over 2 GB) | High | **Ask before downloading.** Backend D is not on the critical path. |
| Intel Macs: no KosmicKrisp (Apple Silicon only) | Certain | Intel gets backends A, C and D |
| Microsoft client-ID approval by Mojang takes weeks | Medium | Live web sign-in meanwhile (user decision) |
| Notarization needs the user's Developer ID certificate | Certain | M5 asks the user; ad-hoc signing until then |
| Minecraft 26.4 defaults to Vulkan; Iris is OpenGL-only | Certain | Instances pick OpenGL for Iris. Vitrail-style Vulkan packs are a later track. |
| exFAT host drive: the image must be mounted before use | Low | Launcher checks it and offers to mount |

## 9. Current versions (checked online 2026-12-03)

| Component | Version | Licence | Source |
|---|---|---|---|
| Minecraft | release **26.3**, snapshot 26.4-pre-3 | Mojang EULA (never redistributed) | piston-meta version_manifest_v2 |
| Fabric Loader | 0.20.1 | Apache-2.0 | meta.fabricmc.net |
| NeoForge | 26.3.0.119 | LGPL-2.1 | maven.neoforged.net |
| Iris | 1.11.7+26.3 | LGPL-3.0 | Modrinth API |
| Sodium | 0.9.3 for 26.3 | PolyForm Shield (not redistributed) | Modrinth API |
| LWJGL | 3.4.3 | BSD-3-Clause | GitHub releases |
| Mesa (Zink, KosmicKrisp, EGL) | 26.3.1 stable (26.3.0 on 2026-11-09); `main` for KosmicKrisp work | MIT (+ permissive) | docs.mesa3d.org |
| MoltenVK | 1.4.2 | Apache-2.0 | GitHub releases |
| ANGLE | `main` (Metal: ES 3.0 max) | BSD-3-Clause | chromium.googlesource.com |
| glslang / SPIRV-Cross / SPIRV-Tools | latest tags pinned at M0 | BSD-3 & others / Apache-2.0 / Apache-2.0 | GitHub |
| GLFW / SDL3 | 3.4 / latest 3.x pinned at M0 | Zlib | GitHub |
| Temurin JRE | 25.0.5.1+2 (LTS 25; feature release 27) | GPL-2.0 + CE | api.adoptium.net |
| Zulu JRE 8 (arm64) | 8.0.514 (zulu8.98.0.201) | GPL-2.0 + CE | api.azul.com |

Exact commits and hashes are pinned in each `scripts/build-*.sh` when it is written. "Newest stable" is re-checked at each milestone.

## 10. Working rules

- Commit after each working step with a clear message, ending with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. **Never push.**
- Ask before deleting anything, or before any download over 2 GB.
- Never print or commit the CurseForge key or tokens. Never redistribute Mojang files: they are downloaded from Mojang and SHA-1 verified.
- Keep `docs/COMPATIBILITY.md` and `docs/KNOWN_ISSUES.md` current. When something isn't feasible, say so and give the alternative.
