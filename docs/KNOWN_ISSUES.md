# Known issues

Living list. Each entry says what fails, why, and what to do instead. Seeded on 2026-12-03 from research; updated at M0, M1 and M2.

## Hardware and platform limits (no layer can fix these)
- **32 KB threadgroup memory on Apple GPUs.** Photon's sky pass needs 36,860 bytes and fails on Macs and iPhones whatever the API. The conformance app confirms the 32 KB limit on backend B: a 36 KB program is rejected. Subgroups now work on backend B (8 subgroups), so Photon's smaller subgroup path may be taken on the Mac; that is to be checked at M4. *Instead:* use another pack.
- **Apple OpenGL stops at 4.1.** There are no compute shaders, SSBOs or image load/store on backend A. *Instead:* backend B.
- **ANGLE's Metal backend stops at OpenGL ES 3.0** (`kMaxSupportedGLVersion = 3.0` on `main`). Backend D therefore can't offer compute or geometry shaders. *Instead:* backend B.
- **KosmicKrisp needs Apple Silicon and macOS 26+** (Metal 4). Intel Macs get backends A, C and D.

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

## Backend B in the game (M2, 2026-12-03)
- **Frames are copied on the CPU, and the layer tops out near 60 fps.** The patched GLFW and SDL read each frame back from Zink and copy it into a Metal buffer before drawing it into the window (`vxgl_present.m`, `SDL_cocoavxgl.m`). Uncapped frames take about 16 ms on the layer, against 1–3 ms on Apple GL for the same tests. That is so at 2560×1440 (GLFW test) and also at 1280×720 (SDL test), so the floor is a wait (most likely the fence wait on the previous frame), not the size of the copy. *Plan:* find the wait, then the IOSurface zero-copy presenter (M5).
- **Minecraft 26.x on the layer is not tried in a game yet.** It makes its window with SDL3; the layer has a patched SDL 3.4.22 (Mojang bundles 3.4.14) that passes the window and LWJGL tests, and the launcher asks 26.x for OpenGL (`--graphicsBackend opengl`). A real game run is next. Minecraft up to 1.12.2 (LWJGL 2) can't use the layer; Play says so.
- **The renderer is chosen for all versions at once** (Settings → Renderer). The Play card shows it. A per-version choice is planned with the per-version settings.
- **Not yet measured in a long session.** The first in-game run lasted 38 s (world joined, saved, exit 0). M2's exit check needs 30 minutes with flat memory. To measure it, run `bash scripts/watch-game.sh`, press Play on 1.21.11 with the GL layer, play for 30 minutes and quit; the script prints the trend.
- **Mesa's link warnings appear in the game log** (`Could not find vertex shader attribute…`, `Output of vertex shader … not read`). Minecraft logs every program's info log, and Mesa is more talkative than Apple. They are harmless.
- **The first start after a Mesa update is slower** while Zink fills its shader cache (`<data>/cache/mesa-shader-cache/zink-kosmickrisp`).

## Launcher (M1, 2026-12-03)
- **Development builds lose the Keychain sign-in after each rebuild.** `build-app.sh` signs ad hoc, so every build has a new code identity, and the Keychain item the previous build saved can't be read without a prompt. Seen on the second build: the app showed "signed out". *Instead:* sign in again, or allow access when macOS asks. M5's Developer ID signing gives builds a stable identity. `vxl` is another program and gets its own prompt.
- **Forge and NeoForge don't launch on the Mac yet.** Their installer processors run in-process on iOS; the Mac path is still to be written. Play says so. Fabric and Quilt use the normal path, but no mod loader has been tested on the Mac yet.
- **Minecraft 1.18 and older are untested and probably fail.** Their LWJGL natives come as a legacy `natives` map, which the planner still skips. Versions from 1.19 on list `natives-macos` jars, and LWJGL unpacks those itself.
- **No update check.** Voxelium for Mac has no release channel yet, so About says so and the app never contacts GitHub.
- **Vanilla versions share one game folder** (as on iOS), so a world saved in a newer version also appears in older ones. Opening it there fails with "Failed to load level data" (seen: a 26.3 world in 1.21.11). Minecraft does not convert worlds to older versions. *Instead:* open worlds in the version that made them, or newer. A per-version folder option is to be decided.
- **The game's own log is log4j XML.** The file in `logs/game-*.log` keeps it raw. The app and `vxl` show it as `[LEVEL] thread: message` lines.

## Minecraft and mods
- **Minecraft 26.4 defaults to the Vulkan renderer, and Iris is OpenGL-only.** Instances using Iris must choose OpenGL.
- **OptiFine can't be redistributed.** The user provides its jar.

## Workspace
- **The project lives on an APFS disk image** on the exFAT SanDisk. It must be mounted before use:
  ```
  diskutil image attach --mountPoint /Volumes/SanDisk/MinecraftLauncher /Volumes/SanDisk/MinecraftLauncher.sparsebundle
  ```
