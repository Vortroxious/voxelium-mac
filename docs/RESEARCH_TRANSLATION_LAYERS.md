# Research: OpenGL translation layers for Minecraft on macOS

Written 2026-12-03. It covers what exists, what each layer gives, what we can reuse, and the licences.

"First-hand" means measured by Voxelium for iOS, the user's own launcher in `/Users/raffasya/zalithios`, on this Apple M4 (macOS 27) or an iPhone 15 Pro Max (iOS 27). Those results are in its `docs/COMPUTE_SHADERS_RESEARCH.md`, `docs/ENGINEERING_LOG.md`, `docs/PORTING_FEASIBILITY.md` and `docs/DEPENDENCY_INVENTORY.md`. Everything else is from the sources listed at the end.

## Summary

| Layer | Gives Minecraft | Compute / SSBO / images | Geometry shaders | Licence | Maintained | Verdict for us |
|---|---|---|---|---|---|---|
| Apple OpenGL | GL 4.1 core | No | Yes | Apple OS | Frozen, deprecated | **Baseline (backend A)** |
| ANGLE, Metal backend | GLES **3.0** | No | No | BSD-3 | Yes (Google) | Only under a GL→GLES front end; **less than Apple GL 4.1**. Backend D (comparison). |
| gl4es | GL 2.1 (+ some extensions) on GLES 2/3 | No | No | MIT | Slow | Old versions (≤1.16) only; reference |
| Krypton Wrapper (NG-GL4ES) | GL ~3.x/4.x subset on GLES 3.x | No | No | MIT | **Archived** 2026-08-05 | Reference only |
| MobileGlues | GL 4.x subset on GLES 3.x | Only if GLES has it (3.1+) | Only if GLES 3.2 | **LGPL-2.1** | Yes (V2.0.0); team moving to "MobileGL" | Reference; on ANGLE Metal it is capped by ES 3.0 |
| **Mesa Zink + KosmicKrisp** | GL **4.6** core/compat (with override) | **Yes** (first-hand) | **Yes** (measured at M0) | MIT | Yes (Mesa, LunarG) | **Main layer (backend B)** |
| Mesa Zink + MoltenVK (+ kopper) | GL 4.x | Yes | No (MoltenVK has none) | MIT + Apache-2.0 | Yes | Intel and fallback (backend C) |
| Vulkan-native pack mods (Vitrail, iris-vulkan forks) | Packs on Minecraft 26.x's Vulkan renderer | Depends | Depends | Various | Experimental | Watch; separate track |

## 1. Apple OpenGL 4.1 (native)

- **What it gives:** macOS has had GL 4.1 core since 10.9 and has not changed since. Since macOS 10.14 it has been deprecated, and on Apple Silicon it runs as a layer on Metal. It has geometry shaders, GLSL 4.10, float and integer textures, and instancing.
- **What it lacks:** GL 4.2+ features. That means compute shaders, SSBOs, image load/store, multi-draw indirect, DSA and `ARB_texture_storage`. Iris asks for compute shaders and turns compute packs off ("This PC does not support compute shaders"). Iris logs DSA as an optional speed-up.
- **Evidence:** the user reports that Photon doesn't run on their MacBook. Popular packs such as BSL, Complementary (coloured lighting off), MakeUp and Sildur's are widely played on Macs.
- **Reuse:** it is what Mojang's own macOS LWJGL natives use. Backend A uses it unchanged, which makes it our reference renderer.

## 2. ANGLE (Metal backend)

- **What it gives:** OpenGL ES on Metal. On `main` today, `src/libANGLE/renderer/metal/mtl_common.h` has `kMaxSupportedGLVersion = gl::Version(3, 0)`. The README's support table marks Metal "complete" for ES 3.0 and leaves ES 3.1 and 3.2 blank. In the Voxelium-era checkout, `ContextMtl::dispatchCompute` was `UNIMPLEMENTED()`.
- **First-hand:**
  - Voxelium built ANGLE from source (`33f8caf`, Metal). It renders ES 3.0 at 59 fps on the A17 Pro and runs the game through MobileGlues.
  - Minecraft 26.2 failed on it. Every draw hit ANGLE's "`glDrawElementsInstancedBaseVertex`: Command requires OpenGL ES 3.2".
- **Why it can't be the main layer:** a GL→GLES front end can't give more than ES 3.0 provides, and ES 3.0 is less than Apple's GL 4.1. There are no compute or geometry shaders and no SSBOs. Making it the main layer would mean adding ES 3.1/3.2 to ANGLE's Metal backend ourselves, which is many months of work in Google's codebase. Upstream has not done it in years.
- **Build:** gclient/depot_tools with a large Chromium-style checkout. We ask before downloading.
- **Licence:** BSD-3-Clause, compatible with GPL-3.0.
- **Reuse:** backend D (comparison), and as the ES target for our GLSL→ESSL path.

## 3. gl4es

- **What it gives:** GL 1.x/2.1 (plus some extensions) on GLES 2/3. It handles immediate mode, fixed function and `GL_CLAMP`.
- **First-hand:** Voxelium uses gl4es on ANGLE for Java-8-era Minecraft (1.13–1.16.5). It needed a lookup fix for ANGLE's libGLESv2 via `LIBGL_GLES`.
- **Licence:** MIT (`ptitSeb/gl4es`).
- **Reuse:** a reference for immediate-mode and fixed-function emulation in backend D. On backend B, Mesa's compatibility profile does this itself.

## 4. Krypton Wrapper (NG-GL4ES)

- **What it gives:** a gl4es fork (from gl4es-114-extra) aimed at more GL functions for newer Minecraft on Android. It uses glslang, SPIRV-Cross and some MobileGlues code.
- **Status:** **archived on 2026-08-05** (read-only). The last release is 0.4.5.
- **Licence:** MIT for its own code. The parts taken from MobileGlues may carry LGPL-2.1.
- **Reuse:** reading only. Nothing is copied because of the mixed provenance.

## 5. MobileGlues

- **What it gives:** desktop GL 4.x on GLES 3.x, with GLSL translated by glslang → SPIR-V → SPIRV-Cross. Features that need ES 3.1/3.2 (compute, geometry) work only if the driver has them.
- **First-hand (Voxelium on ANGLE Metal ES 3.0):**
  - BSL and MakeUp rendered correctly only after **12 patches**. Among the fixes:
    - copy-texture calls used an ES 3.1-only query;
    - `glTexBuffer` emulation handled only R8I;
    - `glShaderSource` read past its array when given several strings;
    - a failed translation silently passed desktop GLSL to ANGLE;
    - the release build hides every GL error (`ignoreError = 1`).
  - Compute packs (Photon, Noble, Mellow, Visual Vibrance) all fail: "This PC does not support compute shaders".
- **Status:** V2.0.0 is the latest release. The team says its focus is a new project, MobileGL.
- **Licence:** **LGPL-2.1.** It may be bundled as a separate dynamic library with our GPL-3.0 app. Its code copied into our files would make those files LGPL. A dependency it used, FastSTL, declared no licence, and Voxelium removed it.
- **Reuse:** the design and the bug list as a reference for backend D. No direct code.

## 6. Mesa Zink + KosmicKrisp (the main layer)

- **What it gives:** Zink is Mesa's OpenGL (up to 4.6) on Vulkan. KosmicKrisp (LunarG, in Mesa since 26.0) is a conformant Vulkan 1.4 on Metal 4. It needs macOS 26+ and Apple Silicon, and it now reaches MoltenVK feature parity.
- **First-hand on this M4** (Mesa `main` 9b32095, Voxelium's `scripts/build-zink.sh mac`):
  - Without overrides: **GL 2.1**, because KosmicKrisp had no geometry shaders or transform feedback, and Mesa needs those for GL 3.0/3.2.
  - Even the 2.1 context lists `ARB_compute_shader`, `ARB_shader_storage_buffer_object`, `ARB_shader_image_load_store`, `ARB_tessellation_shader`, `ARB_multi_draw_indirect` and `ARB_gpu_shader5`.
  - With `MESA_GL_VERSION_OVERRIDE=4.6`: **GL 4.6 core, GLSL 4.60, 217 extensions**.
  - A `#version 430` compute shader wrote an SSBO and **read back exactly** (`VOXELIUM_ZINK_COMPUTE_OK`).
  - Frames: 1.2–2.1 ms for a full-screen 1290×2796 pass.
  - **Memory:** flat over 3000 frames when frames wait for the GPU. **Unbounded (3.7 GB) when nothing waits.** So the layer must keep at most 2 frames in flight.
  - **Mesa shader-cache bug:** a 4.6-mode cache entry reused by a 2.1 context crashed `glLinkProgram`. The fix is a separate cache directory per mode.
  - Patch 0008 exposes subgroups on KosmicKrisp (no fp64); the subgroup check passes on the Mac.
- **First-hand in game** (iPhone, same stack), Minecraft 1.21.11 + Fabric + Sodium 0.8.14 + Iris 1.10.8:
  - GL 4.6 core; Iris enabled DSA.
  - **Mellow 3.4.1a** (a compute pack) played about 3 minutes without a crash.
  - **Photon** failed: "Too much shared memory used (36860/32768)", Apple's 32 KB threadgroup limit, which also stops it on a MacBook.
  - **Camellia** failed: it needs geometry shaders.
- **Geometry shaders now? Yes (measured at M0, 2026-12-03).**
  - Mesa `main` `d6cc2dc2e495` reports `geometryShader=1` on the M4 (`vxgl-conformance --vulkan-info`), and the geometry-shader scene passes through Zink.
  - This matches downstream reports of MR !44786.
  - Transform feedback is still missing (no `VK_EXT_transform_feedback`), so Zink alone stays at GL 2.1, and the 4.6 override is still needed.
- **Porting to macOS is easier than iOS was:**
  - KosmicKrisp and Mesa's Metal window system are upstream on macOS.
  - Of Voxelium's iOS patches, the ones still relevant are:
    - 0001 (Vulkan library from an env var / bare ICD; on macOS a real loader or our shim may replace it);
    - 0006 (surfaceless EGL reaching Zink without DRM);
    - 0007 (a libGL for LWJGL that exports all 2,324 entry points);
    - 0008 (subgroups).
- **Licence:** MIT, with some files under other permissive SPDX tags. Build-time only: LLVM/Clang, libclc, SPIRV-LLVM-Translator and SPIRV-Tools (Apache-2.0 with LLVM exception / NCSA). Compatible with GPL-3.0.
- **Reuse:** Voxelium's Mesa build recipe (micromamba + conda-forge host tools, about 1.2 GB), its patches, `zink-probe.c`, and the frame-throttling and presenter lessons.

## 7. Mesa Zink + MoltenVK (+ kopper)

- **What it gives:** the same Zink, running on MoltenVK. MoltenVK 1.4.2 (July 2026) is Apache-2.0 and is what Mojang bundles for 26.x's Vulkan renderer on macOS. It has no geometry shaders.
- **kopper** is Zink's window-system path: Vulkan swapchains instead of DRI. On macOS that means `VK_EXT_metal_surface`.
- **Prior art:** Amethyst-iOS offers a Zink-on-MoltenVK renderer. ZalithLauncher ships a "Kopper-Zink" renderer for Android.
- **Role:** the only way to give **Intel Macs** GL 4.3+ (KosmicKrisp is Apple Silicon only), and a cross-check against KosmicKrisp bugs.

## 8. Vulkan-native shader-pack mods (for Minecraft 26.x)

Minecraft 26.x has a Vulkan renderer, and 26.4 snapshots make it the default. **Official Iris runs only on OpenGL.**

Several mods run OptiFine-format packs on the Vulkan renderer. All are experimental:
- **Vitrail** (Fabric/NeoForge, 26.2–26.3, betas 0.12–0.13);
- the archived `laurensanp/iris-vulkan`, which reported Complementary and Photon working and now points to Vitrail;
- other forks.

On a Mac this path goes through Mojang's MoltenVK or KosmicKrisp. It is not GL translation. We keep it in mind for 26.4+ and may offer KosmicKrisp as the Vulkan driver (`-Dorg.lwjgl.vulkan.libname`). It is not part of milestones M1–M4.

## 9. How PojavLauncher and Amethyst inject renderers

- **The GL library:** LWJGL loads GL from the library named by `-Dorg.lwjgl.opengl.libname`. Voxelium uses the same mechanism for MobileGlues, gl4es and Mesa.
  - Mesa and gl4es are then steered by environment variables (`MESA_LOADER_DRIVER_OVERRIDE=zink`, `ZINK_VULKAN_LIBRARY`, `LIBGL_GLES`, `LIBGL_ES`).
  - Pojav selects the renderer with its own variables (`POJAV_RENDERER`, from our reading of its source; not re-checked today).
- **Windows and contexts:** Pojav replaces GLFW with a **stub** (`jre_lwjgl3glfw`), a Java GLFW whose window and context calls go to the host app.
  - Voxelium does the same idea natively: its own GLFW 3.4 implementation (117/117 functions) over a `CAMetalLayer`.
  - For 26.3 it used SDL3.
- **On macOS** we don't need a Java stub, because real windows exist. We ship a patched native GLFW/SDL3 through `-Dorg.lwjgl.glfw.libname` / `-Dorg.lwjgl.sdl.libname` whose context comes from VXGL.
- **Licences:** PojavLauncher is **LGPL-3.0** (archived on 2025-09-23; succeeded by Amethyst-Android). Amethyst-iOS is **GPL-3.0**. Both are compatible with our GPL-3.0. Voxelium's sign-in already credits Amethyst's `MicrosoftAuthenticator.m`.

## 10. Shader-pack requirements (first-hand static scan)

Voxelium scanned the 15 most-downloaded Iris packs for 1.21.11 on Modrinth (2026-10-18) for compute, geometry, tessellation, image and SSBO use:

| Group | Packs |
|---|---|
| No compute at all | MakeUp Ultra Fast (`#version 120`), Miniature Shader, AstraLex |
| Compute only for **optional** coloured lighting (works with it off) | BSL (`MULTICOLORED_BLOCKLIGHT`), Complementary Reimagined/Unbound, Spooklementary (`COLORED_LIGHTING`), Solas, I Like Vanilla, Bliss, Bloop |
| Compute in required passes | Photon, Noble, Mellow, Visual Vibrance |
| Geometry or tessellation shaders | **None of the 15** (Camellia, outside the 15, uses geometry shaders) |

What this means:
- On native GL 4.1, most popular packs already work with coloured lighting off. On backend B they should also work with it **on**, and the compute-only packs become possible.
- Sildur's Vibrant wasn't in the scan. It is in the M4 matrix.

## Conclusion

1. **Main layer:** our own VXGL front end over Mesa Zink + KosmicKrisp. It is the only path with first-hand GL 4.6 + compute on this Mac.
2. **Comparison backends:** Apple GL 4.1 (baseline), Zink on MoltenVK (Intel), and the GL→GLES 3.0 path on ANGLE Metal, as briefed.
3. **Nothing is copied from LGPL projects** into GPL files. ANGLE, Mesa, MoltenVK, glslang, SPIRV-Cross, gl4es, GLFW and SDL3 are all permissive.
4. **Hard limits we can't fix:**
   - Apple's 32 KB threadgroup memory (Photon);
   - transform feedback, which KosmicKrisp lacks (geometry shaders now work);
   - Intel, which has no KosmicKrisp.

## Sources

**First-hand:**
- Voxelium for iOS `docs/COMPUTE_SHADERS_RESEARCH.md`, `docs/ENGINEERING_LOG.md` (2026-10-17 to 2026-11-07), `docs/PORTING_FEASIBILITY.md`, `docs/DEPENDENCY_INVENTORY.md`, `docs/SOURCE_AUDIT.md`, `docs/MICROSOFT_SIGN_IN.md` (at `218ba52`).

**Online, read 2026-12-03:**
- [ANGLE mtl_common.h (main)](https://chromium.googlesource.com/angle/angle/+/refs/heads/main/src/libANGLE/renderer/metal/mtl_common.h)
- [ANGLE README support table](https://chromium.googlesource.com/angle/angle/+/refs/heads/main/README.md)
- [Mesa KosmicKrisp docs](https://docs.mesa3d.org/drivers/kosmickrisp.html)
- [Mesa 26.3.0 release notes](https://docs.mesa3d.org/relnotes/26.3.0.html)
- [Mesa release index](https://docs.mesa3d.org/relnotes.html)
- [Phoronix: KosmicKrisp reaches MoltenVK parity](https://phoronix.com/news/kosmickrisp-parity)
- [Phoronix: KosmicKrisp the go-to Vulkan on Macs](https://phoronix.com/news/Vulkan-Macs-Go-KosmicKrisp)
- [shadPS4 KosmicKrisp update (geometry shaders upstreamed)](https://github.com/shadps4-emu/shadPS4/pull/5604)
- [liminavm/mesa rebase note (MR 44786)](https://github.com/liminavm/mesa/pull/4)
- [Mesa MR 44786](https://gitlab.freedesktop.org/mesa/mesa/-/merge_requests/44786) (blocked to automated reading)
- [MoltenVK releases](https://github.com/KhronosGroup/MoltenVK/releases)
- [gl4es](https://github.com/ptitSeb/gl4es)
- [NG-GL4ES / Krypton Wrapper](https://github.com/BZLZHH/NG-GL4ES)
- [MobileGlues](https://github.com/MobileGL-Dev/MobileGlues)
- [MobileGlues releases](https://github.com/MobileGL-Dev/MobileGlues-release/releases)
- [PojavLauncher](https://github.com/PojavLauncherTeam/PojavLauncher)
- [Amethyst-iOS licence](https://github.com/AngelAuraMC/Amethyst-iOS/blob/main/LICENSE)
- [Vitrail Shaders](https://github.com/avpbynf/Vitrail-Shaders)
- [laurensanp/iris-vulkan (archived)](https://github.com/laurensanp/iris-vulkan)
- [Iris Vulkan issue #1722](https://github.com/IrisShaders/Iris/issues/1722)
- [Minecraft 26.4 Vulkan default](https://doortogaming.com/blog/minecraft-26-4-vulkan-default-what-breaks)
- Version APIs: [Mojang manifest](https://piston-meta.mojang.com/mc/game/version_manifest_v2.json), [Modrinth Iris](https://api.modrinth.com/v2/project/iris/version), [Fabric meta](https://meta.fabricmc.net/v2/versions/loader), [NeoForge maven](https://maven.neoforged.net/api/maven/latest/version/releases/net/neoforged/neoforge), [LWJGL releases](https://github.com/LWJGL/lwjgl3/releases), [Adoptium API](https://api.adoptium.net/v3/info/available_releases), [Azul metadata API](https://api.azul.com/metadata/v1/zulu/packages/?java_version=8&os=macos&arch=aarch64&java_package_type=jre&latest=true)
