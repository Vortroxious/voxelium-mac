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
