# Compatibility

Living table: one row per test run. The shader-pack matrix gets filled in at M2–M4.

Backends (see PLAN.md §4):
- **A**: native Apple GL 4.1
- **B**: VXGL on Zink + KosmicKrisp
- **C**: VXGL on Zink + MoltenVK
- **D**: VXGL GL→GLES 3.0 on ANGLE Metal

Results:
- **OK**: plays correctly
- **Partial**: runs, with visual problems listed in Notes
- **Off**: the pack runs with a feature turned off
- **Fail**: does not run, with the reason in Notes
- **n/a**: can't apply to this backend

## Iris shader packs (main matrix)

| Pack | Version | MC | Loader + mods | Backend | Result | FPS (scene) | Memory | Date | Notes |
|---|---|---|---|---|---|---|---|---|---|
| Complementary Reimagined | | 1.21.11 / 26.3 | Fabric + Sodium + Iris | A/B/C/D | | | | | |
| BSL | | | | | | | | | |
| Sildur's Vibrant | | | | | | | | | |
| MakeUp Ultra Fast | | | | | | | | | |
| Mellow (compute, stretch) | | | | | | | | | |
| Noble (compute, stretch) | | | | | | | | | |
| Photon (compute, stretch) | | | | | | | | | Expected Fail on every backend: needs 36 KB of threadgroup memory, Apple GPUs have 32 KB (first-hand, Voxelium) |

## Vanilla and loaders

| MC | Loader | Backend | Result | Date | Notes |
|---|---|---|---|---|---|
| 26.3 | Vanilla | A | OK | 2026-12-03 | Apple M4, macOS 27.0, Temurin 25.0.5.1. Launched from the app with a Microsoft account. Created a single-player world, played, saved and quit (exit 0). The game picks OpenGL itself (`4.1 Metal - 91.7`), although it found a Vulkan device. |
| 1.21.11 | Vanilla | A | OK | 2026-12-03 | Apple M4, macOS 27.0, Temurin 21.0.13.1, Mojang's LWJGL 3.3.3 natives. Launched from the app. Created a new single-player world, joined, saved and quit (exit 0). Opening the 26.3 world failed, as expected for a downgrade (see KNOWN_ISSUES). A second short run on A (same world) also exited 0. |
| 1.21.11 | Vanilla | B | OK (short run) | 2026-12-03 | Apple M4, macOS 27.0, Temurin 21.0.13.1, LWJGL 3.3.3 with our GLFW 3.5.1 (patches/glfw) and Mesa's libGL. Launched from the app with Settings → Renderer on the GL layer. The log shows `[VXGL] Presenting Mesa EGL 1.5 (surfaceless) through Metal on Apple M4` at 1708×960. Title screen at 5 s, existing world joined at 14 s, saved and quit at 38 s (exit 0); 69 log events, all INFO. Only a short run: the 30-minute memory run in M2's exit check is still to do. |
| 26.3 | Vanilla | B | OK (short run) | 2026-12-03 | Apple M4, macOS 27.0, Temurin 25.0.5.1, LWJGL 3.4.3 with our SDL 3.4.22 (patches/sdl3) and Mesa's libGL. Launched from the app with the user's account; `--graphicsBackend opengl` from the launcher. The log shows `Using graphics backend OpenGL, using drivers: 4.6 (Core Profile) Mesa` on `zink Vulkan 1.4(Apple M4 (MESA_KOSMICKRISP))` with MDI, buffer storage and DSA, an SDL cocoa window and `[VXGL] SDL: presenting 1708x960`. Window at 4 s, world joined at 25 s, saved and quit at 49 s (exit 0); 86 log events. The 3 warnings are the forced-backend note and two that Apple GL shows too (macOS 27 codename, missing `end_of_frame` post effect). Only a short run. |

## Conformance scenes (vxgl-conformance)

Apple M4, macOS 27.0, 2026-12-03. B = Mesa `d6cc2dc2e495` + patches/mesa. Logs are in `build/logs/conformance/`.

| Scene | A | B | C | D | Notes |
|---|---|---|---|---|---|
| info | GL 4.1 Metal - 91.7 (core), 2.1 (legacy) | GL 4.6 core/compat with override (2.1 without) | | | Zink needs MESA_GL_VERSION_OVERRIDE=4.6 (no transform feedback in KosmicKrisp) |
| clear | PASS | PASS | | |  |
| triangle | PASS | PASS | | |  |
| texture_swizzle | PASS | PASS | | |  |
| mrt_formats | PASS | PASS | | |  |
| ubo | PASS | PASS | | |  |
| get_tex_image | PASS | PASS | | |  |
| gl_clamp | PASS (legacy 2.1 context) | PASS (compat) | | |  |
| instanced_basevertex | PASS | PASS | | |  |
| geometry_shader | PASS | PASS | | |  |
| compute_ssbo | SKIP (needs 4.3) | PASS | | |  |
| image_load_store | SKIP (needs 4.3) | PASS | | |  |
| multi_draw_indirect | SKIP (needs 4.3) | PASS | | |  |
| subgroup | SKIP (needs 4.3) | PASS (8 subgroups) | | |  |
| shared_memory | SKIP (needs 4.3) | PASS (32 KB max; 36 KB rejected) | | |  |
| frames | PASS: 600 at 1080p, 0.84 ms, 104.2 → 104.2 MB | PASS: 600 at 1080p, 1.18 ms, 291.5 → 291.8 MB | | |  |

## Window and LWJGL tests (M2)

Apple M4, macOS 27.0, 2026-12-03. Logs are in `build/logs/glfw/`, `build/logs/sdl/` and `build/logs/lwjgl/`.

| Test | A (stock GLFW / Apple GL) | B (patched GLFW, Zink-KK, Metal presenter) | Notes |
|---|---|---|---|
| `scripts/test-glfw.sh`: GL 3.2 core forward-compatible window, triangle, resize 854×480 → 1280×720 points, pixel checks | ok, 0 GL errors | ok, 0 GL errors; GL 4.6 core; the pbuffer follows the resize (1708×960 → 2560×1440 pixels) | Screenshot: `build/screenshots/glfw-vxgl.png` |
| Uncapped frame time at 2560×1440 (clear + triangle) | 1.2–2.7 ms | 16.1–16.4 ms | B is at about 16 ms at 1280×720 too (SDL row), so this is a wait, not the copy (KNOWN_ISSUES) |
| `scripts/test-lwjgl.sh`: 1.21.11's LWJGL 3.3.3 on Temurin 21, `GL.createCapabilities()` | ok, Apple M4 | ok: GL 4.6 core, `OpenGL43` and `OpenGL46` true, 0 GL errors | No game code, no account |
| `scripts/test-sdl.sh`: SDL3 the way 26.3's `GlBackend` does it (`SDL_GL_LoadLibrary(<GL path>)`, `glGetError` address check, GL 3.3 core forward-compatible window), triangle, resize 854×480 → 1280×720, pixel checks | ok (SDL 3.4.22, NSGL), same `glGetError` | ok, same `glGetError`; GL 4.6 core; the pbuffer follows the resize | Screenshot: `build/screenshots/sdl-vxgl.png`. The window has no high pixel density flag (as in 26.3), so pixels = points |
| Uncapped frame time at 1280×720 (SDL test) | 0.9 ms | 16.2–16.4 ms | |
| `scripts/test-lwjgl.sh`, SDL part: 26.3's LWJGL 3.4.3 with SDL3 on Temurin 25, as `GlBackend` | ok (Mojang's SDL 3.4.14 natives) | ok: same `glGetError`, GL 4.6 core, `OpenGL43` and `OpenGL46` true, resize followed, 0 GL errors | No game code, no account |
