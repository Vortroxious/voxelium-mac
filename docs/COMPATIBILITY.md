# Compatibility

Living table: one row per test run. Fill it in at M2–M4. Nothing has been tested in this project yet.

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

## Conformance scenes (vxgl-conformance)

| Scene | A | B | C | D | Notes |
|---|---|---|---|---|---|
