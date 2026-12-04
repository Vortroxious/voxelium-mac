# Known issues

Living list. Each entry says what fails, why, and what to do instead. Seeded on 2026-12-03 from research; updated at M0, M1, M2 and M3.

## Hardware and platform limits (no layer can fix these)
- **32 KB threadgroup memory on Apple GPUs.** Photon needs 36,860 bytes and fails on Macs and iPhones whatever the API. The conformance app confirms the 32 KB limit on backend B: a 36 KB program is rejected. Checked in the game on 2026-12-04: Photon v1.4 on B fails with `deferred4_a: error: Too much shared memory used (36860/32768)`, so the subgroup path doesn't save it; on A and C it stops earlier, at 16 texture samplers. *Instead:* use another pack.
- **Apple OpenGL stops at 4.1.** There are no compute shaders, SSBOs or image load/store on backend A. *Instead:* backend B.
- **ANGLE's Metal backend stops at OpenGL ES 3.0** (`kMaxSupportedGLVersion = 3.0` on `main`). Backend D therefore can't offer compute or geometry shaders. *Instead:* backend B.
- **KosmicKrisp needs Apple Silicon and macOS 26+** (Metal 4). Intel Macs get backends A, C and D.

## Backend C (Zink + MoltenVK 1.4.2), measured at M3 on 2026-12-03
- **No geometry shaders.** MoltenVK reports `geometryShader=0`, so Zink caps `GL_MAX_GEOMETRY_OUTPUT_VERTICES` and the geometry-shader scene fails to compile. Packs with geometry programs (Camellia on Voxelium) fail on C. Everything else in the conformance app passes, including compute, SSBOs, image load/store, MDI, subgroups and 32 KB shared memory. *Instead:* backend B.
- **No `nullDescriptor` (robustness2).** Upstream Zink refuses such a driver; patch 0006 lets it start with a warning. An unbound descriptor becomes a null handle, which MoltenVK may not accept: anything that draws with a binding left unset could misbehave. Nothing seen so far.
- **Missing features that Zink warns about:** `logicOp`, `VK_EXT_custom_border_color`, `VK_EXT_depth_clip_enable`, and "Metal does not support disabling primitive restart". Logic ops and depth clamping without clipping render wrong; Minecraft and the target packs aren't known to use them.
- **Zink needs the GL version override here too**: without `MESA_GL_VERSION_OVERRIDE=4.6` there is no 3.3 core context at all (no transform feedback in MoltenVK either).
- **Upstream's MoltenVK workarounds are compile-time only** (`MVK_VERSION`, Mesa built against MoltenVK's headers). VXGL builds one Zink for B and C, so patch 0007 turns them on by Vulkan driver ID. Without it, every window depth buffer failed with `GL_OUT_OF_MEMORY` ("Resizing framebuffer"). Dynamic vertex stride stays off on C, as upstream does when it can't ask MoltenVK.
- **Same 16 ms frame floor as B** in the window tests (same presenter), and a lower footprint than B in the `frames` scene (about 144 MB against 290 MB).
- **Runs in the game** (2026-12-04): 26.3 with Fabric + Sodium + Iris and the user's compute pack Singularity reached a world, exit 0. Zink adds two warnings on C that B doesn't print: no `nullDescriptor`, and `VK_EXT_depth_clip_enable` missing. Nothing visibly wrong was reported.
- **16 texture units.** MoltenVK reports `maxPerStageDescriptorSamplers` = 16 (Metal's limit for directly bound samplers; `MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS` 0, 1 or 2 gives the same), so Zink offers 16 texture units per stage, as Apple GL does. Photon v1.4's `deferred4` needs more and fails to link ("Too many fragment shader texture samplers"). KosmicKrisp gives 32. *Instead:* backend B.
- **Integer vertex inputs from float formats: fixed 2026-12-04 (patch 0008).** MakeUp Ultra Fast on C drew only its clouds: Metal refused 37 pipelines with `Vertex attribute blockEntityId(4) of type int4 cannot be read using MTLAttributeFormatFloat`. The shader declares an `ivec4` input, and the GL attribute behind it is float (left at its float current value, or set with `glVertexAttribPointer`). GL and Vulkan only call the values undefined, and KosmicKrisp draws; MoltenVK fails the whole pipeline. Zink now records a vertex shader's integer inputs and, on MoltenVK only, gives those attributes an integer format of the same size, so the bits are read as they are. The conformance scene `int_attrib_float_source` reproduces it (both draws missing before, PASS after). Replayed by the user on 2026-12-04: MakeUp drew normally, 0 errors in 190 s.
- **Two copies of MoltenVK in the game process on 26.3: fixed 2026-12-04.** 26.3's LWJGL 3.4.3 natives ship their own `libMoltenVK.dylib`, which the game loads when it looks for Vulkan devices at start-up, and Zink loaded ours from the app. The Objective-C runtime warned `Class MVKBlockObserver is implemented in both …` ("may cause spurious casting failures and mysterious crashes"). On backend C the launcher now passes `-Dorg.lwjgl.vulkan.libname=<layer>/libMoltenVK.dylib`, so LWJGL opens the same file and dyld loads it once. `scripts/test-lwjgl.sh` checks it: `sdl-mvk-probe2` (LWJGL's own copy) shows the warning, `sdl-mvk-probe1` (the launcher's flag) must not. Not yet seen in a game run.

## Backend B (Zink + KosmicKrisp), measured at M0 on 2026-12-03
- **Transform feedback is missing in KosmicKrisp** (no `VK_EXT_transform_feedback`), so Zink reports only GL 2.1 by itself. VXGL sets `MESA_GL_VERSION_OVERRIDE=4.6` / `MESA_GLSL_VERSION_OVERRIDE=460`. With that, all 15 applicable conformance scenes pass in both core and compatibility profiles. Anything that really uses transform feedback will fail; neither Minecraft nor the target packs use it.
- **Geometry shaders work.** KosmicKrisp now reports `geometryShader=1`, so the upstream work has landed in Mesa `main`. The geometry-shader scene passes.
- **No `VK_EXT_custom_border_color`.** Zink warns that "some incorrect rendering might occur". This affects `GL_CLAMP_TO_BORDER` with border colours other than transparent black, opaque black or opaque white. It is to be checked in game.
- **Higher base cost than Apple GL:**
  - 1.18 ms against 0.84 ms per 1080p frame in the `frames` scene;
  - about 290 MB against 104 MB footprint for the same scene.
  It is flat over 600 fenced frames, so this is not a leak.
- **The first context takes about 3.4 s** while Mesa's and Metal's shader caches are cold; later contexts take about 0.2 s.
- **Frames must be throttled.** With nothing waiting on the GPU, Zink queued 3.7 GB of work by frame 3000 (Voxelium, on this M4). VXGL will keep at most 2 frames in flight; the `frames` scene already does.
- **Mesa shader-cache crash** (Voxelium): a cache entry made in 4.6-override mode, then reused by a 2.1 context, crashed `glLinkProgram`. One cache directory per GL mode, as the conformance app already uses.

- **KosmicKrisp: untyped values: fixed 2026-12-04 (patch 0009), confirmed in the game.** Noble 1.9.9 on B drew a white screen. KosmicKrisp's NIR→MSL type inference only passes types from a value's uses back to its definition, so a `mov`/`vec` chain (here a constant `vec3` built from a `vec4` with an undefined fourth component) whose uses give no type stayed untyped. It was never declared and printed as `t5 = (null)(UNTYPED!), …`, Metal refused the library, and `vkCreateGraphicsPipelines` failed (`VK_ERROR_INVALID_SHADER_NV`). Upstream Mesa `main` has the same code. Patch 0009 gives what is left untyped the opaque `uint` type (the type registers are stored in) and lets typed uses refine it; conformance and window tests are unchanged. It also prints the generated Metal source of the first 3 failures to stderr (`[kk-msl]` lines in the game log), so the next such bug can be read from a log. MoltenVK (C) compiles the same SPIR-V and runs Noble. Replayed on B with 0009: Noble draws, and the log has no Metal or pipeline errors.

## Backend B in the game (M2, 2026-12-03)
- **Frames are copied on the CPU, and the layer tops out near 60 fps.** The patched GLFW and SDL read each frame back from Zink and copy it into a Metal buffer before drawing it into the window (`vxgl_present.m`, `SDL_cocoavxgl.m`). Uncapped frames take about 16 ms on the layer, against 1–3 ms on Apple GL for the same tests. That is so at 2560×1440 (GLFW test) and also at 1280×720 (SDL test), so the floor is a wait (most likely the fence wait on the previous frame), not the size of the copy. *Plan:* find the wait, then the IOSurface zero-copy presenter (M5).
- **Minecraft 26.x on the layer is always OpenGL.** The launcher passes `--graphicsBackend opengl`, so the in-game graphics backend setting is ignored there (the game logs a warning saying so). Only short runs so far (26.3: world joined, exit 0). Minecraft up to 1.12.2 (LWJGL 2) can't use the layer; Play says so.
- **The renderer is chosen for all versions at once** (Settings → Renderer). The Play card shows it. A per-version choice is planned with the per-version settings.
- **Not yet measured in a long session.** The first in-game run lasted 38 s (world joined, saved, exit 0). M2's exit check needs 30 minutes with flat memory. To measure it, run `bash scripts/watch-game.sh`, press Play on 1.21.11 with the GL layer, play for 30 minutes and quit; the script prints the trend.
- **Mesa's link warnings appear in the game log** (`Could not find vertex shader attribute…`, `Output of vertex shader … not read`). Minecraft logs every program's info log, and Mesa is more talkative than Apple. They are harmless.
- **The first start after a Mesa update is slower** while Zink fills its shader cache (`<data>/cache/mesa-shader-cache/zink-kosmickrisp`).

## Launcher (M1, 2026-12-03)
- **Development builds lose the Keychain sign-in after each rebuild.** `build-app.sh` signs ad hoc, so every build has a new code identity, and the Keychain item the previous build saved can't be read without a prompt. Seen on the second build: the app showed "signed out". *Instead:* sign in again, or allow access when macOS asks. M5's Developer ID signing gives builds a stable identity. `vxl` is another program and gets its own prompt.
- **Forge and NeoForge run their set-up once, before the first launch** (M3). Each installer processor (binary patcher, remapper…) runs as its own `java` process; the log is `logs/loader-setup-<version>.log`, and `<plan>.done` marks it finished. NeoForge 26.3.0.119 took 2 s, 21.11.48 took 6 s. Not yet played on the Mac.
- **NeoForge's early loading window is off on the GL layer.** It opens its own GLFW window before the game's, outside the layer's patched GLFW, so the launcher sets `earlyWindowControl = false` in `config/fml.toml` when the layer is on. The loading screen then appears in the game's window instead.
- **Minecraft 1.18 and older are untested and probably fail.** Their LWJGL natives come as a legacy `natives` map, which the planner still skips. Versions from 1.19 on list `natives-macos` jars, and LWJGL unpacks those itself.
- **No update check.** Voxelium for Mac has no release channel yet, so About says so and the app never contacts GitHub.
- **Vanilla versions share one game folder** (as on iOS), so a world saved in a newer version also appears in older ones. Opening it there fails with "Failed to load level data" (seen: a 26.3 world in 1.21.11). Minecraft does not convert worlds to older versions. *Instead:* open worlds in the version that made them, or newer. A per-version folder option is to be decided.
- **The game's own log is log4j XML.** The file in `logs/game-*.log` keeps it raw. The app and `vxl` show it as `[LEVEL] thread: message` lines.

## Minecraft and mods

- **Sodium 0.9.3 and Iris 1.11.7 for 26.3 do not load together** (2026-12-04). Sodium 0.9.3 declares it breaks Iris 1.12.0 or earlier, and 1.11.7 is the newest Iris for 26.3 on Modrinth today, so Fabric stops at start-up ("Some of your mods are incompatible", exit 1). Picking the newest release of each mod is not enough. Working pair: Sodium 0.9.2 + Iris 1.11.6. Sodium 0.9.2 also works with Iris 1.11.7. Since 2026-12-04 the launcher reads every Fabric/Quilt mod's `depends` and `breaks` (with nested jars) before launch and lists what the loader will refuse, with Play anyway and Cancel; `vxl mod-check <id>` does the same. Forge and NeoForge mods are not checked (their own error screen names the mod), and Quilt version objects (`any`/`all`), `unless` and Java versions are skipped.
- **Minecraft 26.4 defaults to the Vulkan renderer, and Iris is OpenGL-only.** Instances using Iris must choose OpenGL.
- **OptiFine can't be redistributed.** The user provides its jar.

## Workspace
- **The project lives on an APFS disk image** on the exFAT SanDisk. It must be mounted before use:
  ```
  diskutil image attach --mountPoint /Volumes/SanDisk/MinecraftLauncher /Volumes/SanDisk/MinecraftLauncher.sparsebundle
  ```
