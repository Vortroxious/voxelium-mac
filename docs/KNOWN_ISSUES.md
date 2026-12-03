# Known issues

Living list. Each entry says what fails, why, and what to do instead. Seeded on 2026-12-03 from research; nothing has been built yet.

## Hardware and platform limits (no layer can fix these)
- **32 KB threadgroup memory on Apple GPUs.** Photon's sky pass needs 36,860 bytes and fails on Macs and iPhones whatever the API. Its smaller subgroup path still wasn't taken on the iPhone. *Instead:* use another pack.
- **Apple OpenGL stops at 4.1.** There are no compute shaders, SSBOs or image load/store on backend A. *Instead:* backend B.
- **ANGLE's Metal backend stops at OpenGL ES 3.0** (`kMaxSupportedGLVersion = 3.0` on `main`). Backend D therefore can't offer compute or geometry shaders. *Instead:* backend B.
- **KosmicKrisp needs Apple Silicon and macOS 26+** (Metal 4). Intel Macs get backends A, C and D.

## Expected on backend B (Zink + KosmicKrisp), to be confirmed at M0–M2
- **Geometry shaders.** Upstream support is reported but unconfirmed (Mesa MR !44786). Without it, Zink reports only GL 2.1 and needs `MESA_GL_VERSION_OVERRIDE=4.6`, and packs with `.gsh` programs (for example Camellia) fail.
- **Frames must be throttled.** With nothing waiting on the GPU, Zink queued 3.7 GB of work by frame 3000 on an M4. VXGL keeps at most 2 frames in flight.
- **Mesa shader-cache crash.** A cache entry made in 4.6-override mode, then reused by a 2.1 context, crashed `glLinkProgram`. VXGL keeps one cache directory per GL mode.

## Minecraft and mods
- **Minecraft 26.4 defaults to the Vulkan renderer, and Iris is OpenGL-only.** Instances using Iris must choose OpenGL.
- **OptiFine can't be redistributed.** The user provides its jar.

## Workspace
- **The project lives on an APFS disk image** on the exFAT SanDisk. It must be mounted before use:
  ```
  diskutil image attach --mountPoint /Volumes/SanDisk/MinecraftLauncher /Volumes/SanDisk/MinecraftLauncher.sparsebundle
  ```
