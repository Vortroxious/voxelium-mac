# Voxelium for Mac (working name)

A Minecraft: Java Edition launcher for macOS (Apple Silicon first, Intel second). It has its own OpenGL layer, VXGL, so Iris and OptiFine shader packs can use OpenGL 4.3+ features (compute shaders, SSBOs) that Apple's OpenGL 4.1 lacks.

**Status:** planning. Read [PLAN.md](PLAN.md) and [docs/RESEARCH_TRANSLATION_LAYERS.md](docs/RESEARCH_TRANSLATION_LAYERS.md). The living docs are [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) and [docs/KNOWN_ISSUES.md](docs/KNOWN_ISSUES.md).

This folder is an APFS disk image on the SanDisk drive. To mount it:

```bash
diskutil image attach --mountPoint /Volumes/SanDisk/MinecraftLauncher /Volumes/SanDisk/MinecraftLauncher.sparsebundle
```

Not affiliated with Mojang or Microsoft. Game files are downloaded from Mojang and never redistributed.
