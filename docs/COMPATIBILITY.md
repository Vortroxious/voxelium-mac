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

How these are measured (M4, from 2026-12-04): packs installed with `vxl pack-add` (newest Modrinth release for the version, checked 2026-12-04). One game session per backend, the same world and spot, render distance 8, each pack chosen in Iris's Shader Packs screen and left for about 60 s. `scripts/pack-report.py` splits the game log by pack: FPS from the VXGL presenter's 10-second lines (B and C; the presenter's 16 ms floor caps it near 60 until M5), memory from those lines or `scripts/watch-game.sh`, and the errors Iris logs. Backend A has no presenter, so no FPS from the log; A's memory comes from `watch-game.sh`. A's warnings (`GL_EXT_gpu_shader4` / `GL_ARB_shader_texture_lod` not supported, `at_tangent` not found) are Apple's compiler being talkative; none stopped a pack. Static scan of all 8 packs (with Singularity): none has geometry or tessellation programs, so MoltenVK's lack of geometry shaders rules none out.

| Pack | Version | MC | Loader + mods | Backend | Result | FPS (scene) | Memory | Date | Notes |
|---|---|---|---|---|---|---|---|---|---|
| Complementary Reimagined | r5.10.1 | 1.21.11 / 26.3 | Fabric + Sodium + Iris | A/B/C | **Loads and draws** on C and B (1.21.11, user); A: **loads**, no errors (5 s run) | C: 20.4 (one 10 s window); B: none (10 s run) | C: 2628 MB; B: 2820 MB | 2026-12-04 | 3 compute programs (`#version 430`), no geometry. Logs `Unknown variable: BIOME_SULFUR_CAVES` / `BIOME_ICE_CAVES` on both (the pack asks Iris 1.10.8 for biomes it doesn't know; not the layer). Short runs: 20 s on C, 10 s on B |
| BSL | 10.1.8 | 1.21.11 / 26.3 | Fabric + Sodium + Iris | A/B/C | **Loads and draws** on C and B (1.21.11, user); A: **loads**, no errors (11 s run) | C: 38.7 (one 10 s window); B: none (15 s run) | C: 2607 MB; B: 2598 MB | 2026-12-04 | 3 compute programs (`#version 430`), no geometry. 0 errors on B. Short runs: 19 s on C, 15 s on B |
| Sildur's Vibrant (Extreme) | 2.02 | 1.21.11 / 26.3 | Fabric + Sodium + Iris | A/B/C | B (1.21.11): **loads and draws** (user); A: **loads**, no errors (39 s run); C not played | B: none (12 s run) | B: 3147 MB | 2026-12-04 | No compute, no geometry (`#version 120`). Mesa warns `extension GL_EXT_gpu_shader4 unsupported` for 8 programs (core profile has no such extension; the pack only asks for it) and Iris can't find 5 option-menu entries (pack); no errors |
| MakeUp Ultra Fast | 9.6b | 1.21.11 / 26.3 | Fabric + Sodium + Iris | A/B/C | C (1.21.11): **OK with patch 0008**, 0 errors in 190 s (user); before it the world was blank, only clouds. B (1.21.11): **loads and draws**, 0 errors (user). A: **loads**, no errors (16 s run) | C: 39.3 over 180 s; B: none (6 s run) | C: 2296 MB; B: 2872 MB | 2026-12-04 | No compute, no geometry (`#version 120`). Before 0008, Metal refused 37 pipelines on C: `Vertex attribute blockEntityId(4) of type int4 cannot be read using MTLAttributeFormatFloat` (KNOWN_ISSUES). KosmicKrisp never had this problem |
| Mellow (compute, stretch) | 3.5 | 1.21.11 / 26.3 | Fabric + Sodium + Iris | A/B/C | **Loads and draws** on C (6 s) and B (5 s) (1.21.11, user); A: **loads**, no errors (18 s run; Apple GL has no compute, so its compute passes can't run there) | no full 10 s window on either | B: 3026 MB | 2026-12-04 | 10 compute programs; ran on Zink-KK on Voxelium iOS. Iris's usual "compatibility-patched" in/out warnings only |
| Noble (compute, stretch) | 1.9.9 | 1.21.11 / 26.3 | Fabric + Sodium + Iris | A/B/C | C (1.21.11): **loads and draws** (user), 13 s. B (1.21.11): **OK with patch 0009** (user: "Noble draws"; 0 Metal or pipeline errors in the replay). Before it the screen was white: KosmicKrisp wrote invalid Metal for one pipeline (`t5 = (null)(UNTYPED!), …`), `vkCreateGraphicsPipelines failed`. A: **refused** by Iris (see Notes) | B: 24.6 over 10 s (19 s run) | C: 2659 MB; B: 3111 MB | 2026-12-04 | 8 compute programs; `iris.features.required = SSBO COMPUTE_SHADERS`, so Iris refuses it on A. On 2026-12-04 Iris's "feature missing" screen first crashed the game (`Can only blur once per frame`, an open Iris bug, IrisShaders/Iris#2968; KNOWN_ISSUES); with menu blur at 0 it is refused cleanly. KNOWN_ISSUES: "KosmicKrisp: untyped values" |
| Photon (compute, stretch) | v1.4 | 1.21.11 / 26.3 | Fabric + Sodium + Iris | A/B/C | **Fail on C and B** (won't fix: hardware limits). C: `deferred4: error: Too many fragment shader texture samplers`. B: `deferred4_a: error: Too much shared memory used (36860/32768)`. Iris turns shaders off on both. A: **Fail**, as expected: `deferred4: … Implementation limit of 16 active fragment shader samplers … exceeded, fragment shader uses 17 samplers` | | | 2026-12-04 | MoltenVK allows 16 samplers per stage (Metal's directly bound sampler limit; `MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS` doesn't change it), so Zink offers 16 texture units; Apple GL also has 16. KosmicKrisp gives 32 samplers, so on B Photon gets further and stops at Apple GPUs' 32 KB of threadgroup memory: its `deferred4_a` compute program asks for 36 KB, the same limit Voxelium iOS hit. Only a smaller pack could run |
| Singularity (the user's own pack, not public; requires `CUSTOM_IMAGES SSBO COMPUTE_SHADERS PER_BUFFER_BLENDING`, `#version 460`, 7 compute programs, image atomics, shared memory) | 2026-12-02 build | 1.21.11, 26.3 | Fabric 0.20.1 + Sodium 0.8.14 + Iris 1.10.8 (1.21.11); Sodium 0.9.2 + Iris 1.11.6 (26.3) | B; C on 26.3 | **Works** on B on both (user: "it works"); loads and runs on C on 26.3 | not measured | not measured | 2026-12-04 | First pack that cannot run on Apple GL 4.1 at all (it needs GL 4.3+ features) and runs on the layer. Pack loaded on `zink Vulkan 1.4(Apple M4 (MESA_KOSMICKRISP))`, GL 4.6 core, Mesa 27.0.0-devel; world joined 17 s after selecting it; 0 errors in the log. On 26.3 (a pack written for 1.21.11) it loaded in game and ran about 45 s with no errors. On C (26.3) it ran about 77 s in a world with no errors; the pack has no geometry programs, so MoltenVK's lack of them doesn't matter. On A Iris refuses it (required features missing) and its "feature missing" screen crashed the game, as for Noble (IrisShaders/Iris#2968) |

## Vanilla and loaders

| MC | Loader | Backend | Result | Date | Notes |
|---|---|---|---|---|---|
| 26.3 | Vanilla | A | OK | 2026-12-03 | Apple M4, macOS 27.0, Temurin 25.0.5.1. Launched from the app with a Microsoft account. Created a single-player world, played, saved and quit (exit 0). The game picks OpenGL itself (`4.1 Metal - 91.7`), although it found a Vulkan device. |
| 1.21.11 | Vanilla | A | OK | 2026-12-03 | Apple M4, macOS 27.0, Temurin 21.0.13.1, Mojang's LWJGL 3.3.3 natives. Launched from the app. Created a new single-player world, joined, saved and quit (exit 0). Opening the 26.3 world failed, as expected for a downgrade (see KNOWN_ISSUES). A second short run on A (same world) also exited 0. |
| 1.21.11 | Vanilla | B | OK (short run) | 2026-12-03 | Apple M4, macOS 27.0, Temurin 21.0.13.1, LWJGL 3.3.3 with our GLFW 3.5.1 (patches/glfw) and Mesa's libGL. Launched from the app with Settings → Renderer on the GL layer. The log shows `[VXGL] Presenting Mesa EGL 1.5 (surfaceless) through Metal on Apple M4` at 1708×960. Title screen at 5 s, existing world joined at 14 s, saved and quit at 38 s (exit 0); 69 log events, all INFO. Only a short run: the 30-minute memory run in M2's exit check is still to do. |
| 26.3 | Vanilla | B | OK (short run) | 2026-12-03 | Apple M4, macOS 27.0, Temurin 25.0.5.1, LWJGL 3.4.3 with our SDL 3.4.22 (patches/sdl3) and Mesa's libGL. Launched from the app with the user's account; `--graphicsBackend opengl` from the launcher. The log shows `Using graphics backend OpenGL, using drivers: 4.6 (Core Profile) Mesa` on `zink Vulkan 1.4(Apple M4 (MESA_KOSMICKRISP))` with MDI, buffer storage and DSA, an SDL cocoa window and `[VXGL] SDL: presenting 1708x960`. Window at 4 s, world joined at 25 s, saved and quit at 49 s (exit 0); 86 log events. The 3 warnings are the forced-backend note and two that Apple GL shows too (macOS 27 codename, missing `end_of_frame` post effect). Only a short run. |

## Conformance scenes (vxgl-conformance)

Apple M4, macOS 27.0, 2026-12-03. B = Mesa `d6cc2dc2e495` + patches/mesa, on KosmicKrisp. C = the same Mesa on MoltenVK 1.4.2 (patches 0006 and 0007 let Zink run there). Logs are in `build/logs/conformance/`.

| Scene | A | B | C | D | Notes |
|---|---|---|---|---|---|
| texture units (fragment / combined) | 16 / 80 | 32 / 160 | 16 / 64 | | MoltenVK: `maxPerStageDescriptorSamplers` = 16 |
| info | GL 4.1 Metal - 91.7 (core), 2.1 (legacy) | GL 4.6 core/compat with override (2.1 without) | GL 4.6 core/compat with override (no 3.3 core context without) | | Zink needs MESA_GL_VERSION_OVERRIDE=4.6 (no transform feedback in KosmicKrisp) |
| clear | PASS | PASS | PASS | |  |
| triangle | PASS | PASS | PASS | |  |
| texture_swizzle | PASS | PASS | PASS | |  |
| mrt_formats | PASS | PASS | PASS | |  |
| ubo | PASS | PASS | PASS | |  |
| get_tex_image | PASS | PASS | PASS | |  |
| gl_clamp | PASS (legacy 2.1 context) | PASS (compat) | PASS (compat) | |  |
| instanced_basevertex | PASS | PASS | PASS | |  |
| int_attrib_float_source | PASS | PASS | PASS (FAIL before patch 0008: Metal refuses the pipeline) | |  |
| geometry_shader | PASS | PASS | **FAIL**: MoltenVK has no geometry shaders (`geometryShader=0`) | |  |
| compute_ssbo | SKIP (needs 4.3) | PASS | PASS | |  |
| image_load_store | SKIP (needs 4.3) | PASS | PASS | |  |
| multi_draw_indirect | SKIP (needs 4.3) | PASS | PASS | |  |
| subgroup | SKIP (needs 4.3) | PASS (8 subgroups) | PASS (8 subgroups) | |  |
| shared_memory | SKIP (needs 4.3) | PASS (32 KB max; 36 KB rejected) | PASS (32 KB max; 36 KB rejected) | |  |
| shared_float_atomic (2026-12-05) | SKIP (needs 4.3) | PASS (falls back to MSL 4.1, patch 0011) | PASS with patch 0012 (2026-12-06; before it −2 where 32 is expected) | |  |
| buffer_float_atomic (2026-12-06) | SKIP (needs 4.3) | PASS | PASS (with patch 0012) | |  |
| frames | PASS: 600 at 1080p, 0.84 ms, 104.2 → 104.2 MB | PASS: 600 at 1080p, 1.18 ms, 291.5 → 291.8 MB | PASS: 300 at 1080p, 0.72 ms, 141.8 → 144.1 MB | |  |

## Window and LWJGL tests (M2)

Apple M4, macOS 27.0, 2026-12-03. Logs are in `build/logs/glfw/`, `build/logs/sdl/` and `build/logs/lwjgl/`.

| Test | A (stock GLFW / Apple GL) | B (patched GLFW, Zink-KK, Metal presenter) | Notes |
|---|---|---|---|
| `scripts/test-glfw.sh`: GL 3.2 core forward-compatible window, triangle, resize 854×480 → 1280×720 points, pixel checks | ok, 0 GL errors | ok, 0 GL errors; GL 4.6 core; the pbuffer follows the resize (1708×960 → 2560×1440 pixels) | Screenshot: `build/screenshots/glfw-vxgl.png` |
| Uncapped frame time at 2560×1440 (clear + triangle) | 0.9–1.2 ms | 1.2 ms (2026-12-04, M5; 16.1–16.4 ms before) | The 16 ms was two waits: `nextDrawable` on the game thread and Mesa's CPU read-back for BGRA (KNOWN_ISSUES) |
| `scripts/test-lwjgl.sh`: 1.21.11's LWJGL 3.3.3 on Temurin 21, `GL.createCapabilities()` | ok, Apple M4 | ok: GL 4.6 core, `OpenGL43` and `OpenGL46` true, 0 GL errors | No game code, no account |
| `scripts/test-sdl.sh`: SDL3 the way 26.3's `GlBackend` does it (`SDL_GL_LoadLibrary(<GL path>)`, `glGetError` address check, GL 3.3 core forward-compatible window), triangle, resize 854×480 → 1280×720, pixel checks | ok (SDL 3.4.22, NSGL), same `glGetError` | ok, same `glGetError`; GL 4.6 core; the pbuffer follows the resize | Screenshot: `build/screenshots/sdl-vxgl.png`. The window has no high pixel density flag (as in 26.3), so pixels = points |
| Uncapped frame time at 1280×720 (SDL test) | 0.7–1.0 ms | 0.85 ms (M5; 16.2–16.4 ms before) | |
| Shader compile, 60 pack-sized programs (`bench-shaders.sh`, 2026-12-05): first / second / third load | 19 / 2.0 / 1.8 ms a program | B: 74 / 2.9 / 2.9 ms (145 before Mesa 0011); C: 74 / 70 / 2.4 ms | Mostly Metal compiling the generated MSL (KNOWN_ISSUES) |
| BSL's first load in the game after Mesa 0011 (1.21.11 + Sodium + Iris, 2026-12-05, the user) | not measured | 40 pipelines compiled in 3.5 s (89 ms each, 97% in Metal); two frames of 1.4 and 1.6 s in the first 20 s, then 51–53 fps with the slowest frame 56–161 ms | `pack-report.py` "shader compiles" line |
| BSL loaded again, the next session (2026-12-05, the user) | not measured | turned on in the world: 8 pipelines compiled in 0.1 s and 36 taken from the pipeline cache; one 480 ms frame at the switch (Iris rebuilding the pack), then 58 fps with the slowest frame 35 ms | The first load's 1.4–1.6 s frames are gone |
| Vsync on, visible window, 60 Hz screen (2026-12-05) | not held: 5–12 ms a frame | held: 15.8–16.9 ms (B and C, GLFW and SDL) | A covered window isn't paced by macOS (about 8.3 ms), so the tests skip the check then |
| In the game, 1.21.11 + Sodium + Iris, VSync off, max FPS 120 (2026-12-05) | not measured | no pack: 111.6 and 105.8 fps (10 s windows); BSL: 56.7 fps over 30 s (mean 17.6 ms, slowest 19.7 ms), 32.3 fps in a later 10 s window | Before M5 the layer couldn't pass about 60 fps. Short session (about 2 minutes), one spot; quit normally, 0 errors |
| `scripts/test-lwjgl.sh`, SDL part: 26.3's LWJGL 3.4.3 with SDL3 on Temurin 25, as `GlBackend` | ok (Mojang's SDL 3.4.14 natives) | ok: same `glGetError`, GL 4.6 core, `OpenGL43` and `OpenGL46` true, resize followed, 0 GL errors | No game code, no account |

### Backend C in the window tests (M3)

Apple M4, macOS 27.0, 2026-12-03, MoltenVK 1.4.2. Each test script has a `*-mvk` run when `scripts/fetch-moltenvk.sh` has fetched MoltenVK.

| Test | C (Zink on MoltenVK, same presenter) | Notes |
|---|---|---|
| `scripts/test-glfw.sh` (`vxgl-mvk`) | ok, 0 GL errors, GL 4.6 core on `zink Vulkan 1.4(Apple M4 (MOLTENVK))`; uncapped 1.05 ms at 2560×1440 since M5 (16.5 ms before) | Before patch 0007 every window depth buffer failed (`GL_OUT_OF_MEMORY`, "Resizing framebuffer"): see ENGINEERING_LOG, M3 |
| `scripts/test-sdl.sh` (`vxgl-mvk`) | ok, 0 GL errors, same `glGetError`; uncapped 0.7 ms at 1280×720 since M5 (16.4 ms before) | |
| `scripts/test-lwjgl.sh` (`vxgl-mvk`, `sdl-vxgl-mvk`) | ok: LWJGL 3.3.3 + GLFW on Temurin 21, and LWJGL 3.4.3 + SDL3 on Temurin 25; GL 4.6 core, 0 GL errors | No game code, no account |

## Mod loaders on the Mac (M3)

Apple M4, macOS 27.0, 2026-12-03. Installed with `vxl install` and `vxl mod-add`; the mods come from Modrinth.

| MC | Loader | Mods | Set-up | Backend | Result | Date | Notes |
|---|---|---|---|---|---|---|---|
| 1.21.11 | Fabric Loader 0.20.1 | Sodium 0.8.14, Iris 1.10.8 | nothing to run | B | OK | 2026-12-04 | Played by the user from the app. Iris on `zink Vulkan 1.4(Apple M4 (MESA_KOSMICKRISP))`, GL 4.6 core, DSA on. Menus with no pack ("Shaders are disabled") for 4 min, then the user's compute pack Singularity was selected and a new world joined with it (see the shader-pack table). 0 errors in the log; the only Zink warning is the known custom_border_color one. Sodium with no pack was seen in menus only, not in a world |
| 26.3 | Fabric Loader 0.20.1 | Sodium 0.9.2, Iris 1.11.6 | nothing to run | B | OK | 2026-12-04 | Played by the user from the app (Temurin 25.0.5.1, LWJGL 3.4.3 with our SDL 3.4.22). `Using graphics backend OpenGL, using drivers: 4.6 (Core Profile) Mesa` on `zink Vulkan 1.4(Apple M4 (MESA_KOSMICKRISP))`. World joined with no pack, then Singularity selected in game; quit normally (exit 0). 11 warnings, all known (Iris refmaps, Sodium's `sun.misc.Unsafe` on Java 25, macOS 27 codename, `end_of_frame`, the forced backend). The first pair, Sodium 0.9.3 + Iris 1.11.7 (newest of each), does not load: three launches exited 1 (KNOWN_ISSUES) |
| 26.3 | Fabric Loader 0.20.1 | Sodium 0.9.2, Iris 1.11.6 | nothing to run | C | OK | 2026-12-04 | Played by the user from the app on "OpenGL 4.6 (Zink, MoltenVK)": `zink Vulkan 1.4(Apple M4 (MOLTENVK))`, GL 4.6 core, through SDL3. Singularity on: world joined 18 s after start and played about 77 s, rejoined, then shaders turned off in game for about 10 s; exit 0. Extra Zink warnings on C: no `nullDescriptor`, no `depth_clip_enable`, no `logicOp`. Two copies of MoltenVK in the process (KNOWN_ISSUES) |
| 26.3 | NeoForge 26.3.0.119 | — | 1 processor step, 2 s | B | Pending | 2026-12-03 | NeoForge's early window is turned off on the layer (`earlyWindowControl=false`) |
| 1.21.11 | NeoForge 21.11.48 | — | 2 processor steps, 6 s | B | Pending | 2026-12-03 | As above |
