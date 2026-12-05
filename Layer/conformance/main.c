// vxgl-conformance: command line.
//   vxgl-conformance --backend native|zink [--lib DIR] [--vulkan FILE] [--gl 4.6]
//                    [--compat] [--scene NAME] [--dump DIR] [--frames N] [--compile N [--seed S]]
//   vxgl-conformance --vulkan-info FILE
// For zink, --override sets MESA_GL_VERSION_OVERRIDE / MESA_GLSL_VERSION_OVERRIDE
// (e.g. --override 4.6), and each GL mode gets its own Mesa shader cache folder
// (Voxelium found a crash when a 4.6-mode cache entry was reused at GL 2.1).
#include "conformance.h"
#include <mach/mach.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

double vx_now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1e3 + ts.tv_nsec / 1e6;
}

double vx_footprint_mb(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return -1;
    return info.phys_footprint / 1048576.0;
}

static void usage(void) {
    fprintf(stderr,
            "usage: vxgl-conformance --backend native|zink [--lib DIR] [--vulkan FILE] [--gl MAJOR.MINOR]\n"
            "                        [--compat] [--override MAJOR.MINOR] [--scene NAME] [--dump DIR] [--frames N]\n"
            "                        [--compile N [--seed S]]\n"
            "       vxgl-conformance --vulkan-info DRIVER.dylib\n");
    exit(2);
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    const char *backend = NULL, *scene = NULL, *dump = NULL, *override = NULL;
    int major = 4, minor = 6, frames = 0, compile_n = 0, seed = 0;
    bool compat = false;
    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        const char *v = i + 1 < argc ? argv[i + 1] : NULL;
        if (!strcmp(a, "--vulkan-info") && v) return vx_vulkan_info(v);
        else if (!strcmp(a, "--backend") && v) backend = v, i++;
        else if (!strcmp(a, "--lib") && v) vx_egl_dir = v, i++;
        else if (!strcmp(a, "--vulkan") && v) vx_egl_vulkan = v, i++;
        else if (!strcmp(a, "--gl") && v && sscanf(v, "%d.%d", &major, &minor) == 2) i++;
        else if (!strcmp(a, "--override") && v) override = v, i++;
        else if (!strcmp(a, "--compat")) compat = true;
        else if (!strcmp(a, "--scene") && v) scene = v, i++;
        else if (!strcmp(a, "--dump") && v) dump = v, i++;
        else if (!strcmp(a, "--frames") && v) frames = atoi(v), i++;
        else if (!strcmp(a, "--compile") && v) compile_n = atoi(v), i++;
        else if (!strcmp(a, "--seed") && v) seed = atoi(v), i++;
        else usage();
    }
    if (!backend) usage();
    const vx_backend *b = !strcmp(backend, "native") ? &vx_backend_cgl : !strcmp(backend, "zink") ? &vx_backend_egl : NULL;
    if (!b) usage();
    if (b == &vx_backend_egl) {
        if (!vx_egl_dir) { fprintf(stderr, "--lib DIR is required for zink\n"); return 2; }
        if (override) {
            char glsl[16];
            int omaj = 0, omin = 0;
            sscanf(override, "%d.%d", &omaj, &omin);
            snprintf(glsl, sizeof glsl, "%d%d0", omaj, omin);
            setenv("MESA_GL_VERSION_OVERRIDE", override, 1);
            setenv("MESA_GLSL_VERSION_OVERRIDE", glsl, 1);
        }
        const char *base = getenv("MESA_SHADER_CACHE_DIR");
        if (base) {
            static char dir[4096];
            snprintf(dir, sizeof dir, "%s/conformance-%s%s", base, override ? override : "native", compat ? "-compat" : "");
            setenv("MESA_SHADER_CACHE_DIR", dir, 1);
        }
    }
    printf("vxgl-conformance: backend %s%s%s\n", b->name, override ? ", GL override " : "", override ? override : "");
    char err[1024] = "";
    double t = vx_now_ms();
    if (!b->create(major, minor, compat, err, sizeof err)) {
        printf("VXGL_CONFORMANCE_FAIL context: %s\n", err);
        return 1;
    }
    printf("context ready in %.1f ms, footprint %.1f MB\n", vx_now_ms() - t, vx_footprint_mb());
    int failed = vx_run_scenes(b, scene, dump, frames, compile_n, seed);
    b->destroy();
    return failed ? 1 : 0;
}
