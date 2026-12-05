// vxgl-conformance: renders small test scenes through one GL backend and checks
// the pixels (or buffers) against known values. See PLAN.md §7.
#pragma once
#include <stdbool.h>

// A GL backend: makes an offscreen context current and resolves GL functions.
typedef struct {
    const char *name;
    // Create a context and make it current. major/minor: the highest core version
    // to try (it steps down to 3.2). Returns false with a message on failure.
    bool (*create)(int major, int minor, bool compat, char *err, int errlen);
    void *(*get_proc)(const char *name);
    void (*destroy)(void);
} vx_backend;

extern const vx_backend vx_backend_egl;     // Mesa EGL (surfaceless) + Zink: backends B/C
extern const vx_backend vx_backend_cgl;     // Apple OpenGL via CGL: backend A

// Options for the EGL backend, set from the command line before create().
extern const char *vx_egl_dir;              // folder with libEGL_mesa.dylib and the Vulkan driver
extern const char *vx_egl_vulkan;           // Vulkan driver file name in that folder

// Prints the Vulkan driver's device and the features Zink needs for GL 3.2+.
int vx_vulkan_info(const char *driver_path);

// Runs the scenes matching `only` (NULL = all). Returns the number that failed.
// compile: programs for the "compile" scene (0 = skip it); seed: where their numbering starts.
int vx_run_scenes(const vx_backend *b, const char *only, const char *dump_dir, int frames, int compile, int seed);

double vx_now_ms(void);
double vx_footprint_mb(void);
