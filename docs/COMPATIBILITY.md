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
| 1.21.11 | Vanilla | A | OK | 2026-12-03 | Apple M4, macOS 27.0, Temurin 21.0.13.1, Mojang's LWJGL 3.3.3 natives. Launched from the app. Created a new single-player world, joined, saved and quit (exit 0). Opening the 26.3 world failed, as expected for a downgrade (see KNOWN_ISSUES). |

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
