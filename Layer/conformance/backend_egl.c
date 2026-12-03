// Backend B/C: Mesa's EGL on its surfaceless platform with the Zink driver, which
// runs on a Vulkan driver (KosmicKrisp or MoltenVK) named by ZINK_VULKAN_LIBRARY
// (patches/mesa/0001). Scenes render into FBOs, so a 1x1 pbuffer is enough.
#include "conformance.h"
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef void *EGLDisplay, *EGLConfig, *EGLContext, *EGLSurface;
typedef int32_t EGLint;
typedef unsigned EGLBoolean, EGLenum;
#define EGL_PLATFORM_SURFACELESS_MESA 0x31DD
#define EGL_NONE 0x3038
#define EGL_OPENGL_API 0x30A2
#define EGL_RENDERABLE_TYPE 0x3040
#define EGL_OPENGL_BIT 0x0008
#define EGL_SURFACE_TYPE 0x3033
#define EGL_PBUFFER_BIT 0x0001
#define EGL_WIDTH 0x3057
#define EGL_HEIGHT 0x3056
#define EGL_CONTEXT_MAJOR_VERSION 0x3098
#define EGL_CONTEXT_MINOR_VERSION 0x30FB
#define EGL_CONTEXT_OPENGL_PROFILE_MASK 0x30FD
#define EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT 0x0001
#define EGL_CONTEXT_OPENGL_COMPATIBILITY_PROFILE_BIT 0x0002
#define EGL_VERSION 0x3054

const char *vx_egl_dir = NULL;
const char *vx_egl_vulkan = "libvulkan_kosmickrisp.dylib";

static void *egl;
static void *(*gpa)(const char *);
static EGLDisplay dpy;
static EGLContext ctx;
static EGLSurface surf;

static void *eglsym(const char *n) {
    void *p = dlsym(egl, n);
    return p ? p : gpa(n);
}

static bool egl_create(int major, int minor, bool compat, char *err, int errlen) {
    char path[4096];
    snprintf(path, sizeof path, "%s/%s", vx_egl_dir, vx_egl_vulkan);
    setenv("ZINK_VULKAN_LIBRARY", path, 0);
    setenv("MESA_LOADER_DRIVER_OVERRIDE", "zink", 0);
    setenv("GALLIUM_DRIVER", "zink", 0);
    snprintf(path, sizeof path, "%s/libEGL_mesa.dylib", vx_egl_dir);
    egl = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!egl) { snprintf(err, errlen, "dlopen %s: %s", path, dlerror()); return false; }
    gpa = (void *(*)(const char *))dlsym(egl, "eglGetProcAddress");
    if (!gpa) { snprintf(err, errlen, "no eglGetProcAddress"); return false; }

    EGLDisplay (*GetPlatformDisplay)(EGLenum, void *, const intptr_t *) = eglsym("eglGetPlatformDisplay");
    EGLBoolean (*Initialize)(EGLDisplay, EGLint *, EGLint *) = eglsym("eglInitialize");
    const char *(*QueryString)(EGLDisplay, EGLint) = eglsym("eglQueryString");
    EGLBoolean (*BindAPI)(EGLenum) = eglsym("eglBindAPI");
    EGLBoolean (*ChooseConfig)(EGLDisplay, const EGLint *, EGLConfig *, EGLint, EGLint *) = eglsym("eglChooseConfig");
    EGLSurface (*CreatePbufferSurface)(EGLDisplay, EGLConfig, const EGLint *) = eglsym("eglCreatePbufferSurface");
    EGLContext (*CreateContext)(EGLDisplay, EGLConfig, EGLContext, const EGLint *) = eglsym("eglCreateContext");
    EGLBoolean (*MakeCurrent)(EGLDisplay, EGLSurface, EGLSurface, EGLContext) = eglsym("eglMakeCurrent");
    EGLint (*GetError)(void) = eglsym("eglGetError");

    dpy = GetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, NULL, NULL);
    EGLint emaj = 0, emin = 0;
    if (!dpy || !Initialize(dpy, &emaj, &emin)) { snprintf(err, errlen, "eglInitialize 0x%x", GetError()); return false; }
    printf("EGL %d.%d (%s)\n", emaj, emin, QueryString(dpy, EGL_VERSION));
    BindAPI(EGL_OPENGL_API);
    const EGLint cfg_attrs[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_NONE};
    EGLConfig cfg = NULL;
    EGLint ncfg = 0;
    if (!ChooseConfig(dpy, cfg_attrs, &cfg, 1, &ncfg) || ncfg < 1) { snprintf(err, errlen, "eglChooseConfig 0x%x", GetError()); return false; }
    const EGLint pb[] = {EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE};
    surf = CreatePbufferSurface(dpy, cfg, pb);

    static const int versions[][2] = {{4, 6}, {4, 5}, {4, 4}, {4, 3}, {4, 2}, {4, 1}, {4, 0}, {3, 3}, {3, 2}};
    for (unsigned i = 0; i < sizeof versions / sizeof versions[0] && !ctx; i++) {
        if (versions[i][0] * 10 + versions[i][1] > major * 10 + minor) continue;
        const EGLint ca[] = {EGL_CONTEXT_MAJOR_VERSION, versions[i][0], EGL_CONTEXT_MINOR_VERSION, versions[i][1],
                             EGL_CONTEXT_OPENGL_PROFILE_MASK,
                             compat ? EGL_CONTEXT_OPENGL_COMPATIBILITY_PROFILE_BIT : EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,
                             EGL_NONE};
        ctx = CreateContext(dpy, cfg, NULL, ca);
        if (ctx) printf("context: %d.%d %s\n", versions[i][0], versions[i][1], compat ? "compatibility" : "core");
    }
    if (!ctx) {
        printf("no %s context from %d.%d down to 3.2 (0x%x); using the default context\n",
               compat ? "compatibility" : "core", major, minor, GetError());
        const EGLint none[] = {EGL_NONE};
        ctx = CreateContext(dpy, cfg, NULL, none);
    }
    if (!ctx) { snprintf(err, errlen, "eglCreateContext 0x%x", GetError()); return false; }
    if (!MakeCurrent(dpy, surf, surf, ctx)) { snprintf(err, errlen, "eglMakeCurrent 0x%x", GetError()); return false; }
    return true;
}

static void *egl_get_proc(const char *name) { return gpa(name); }

static void egl_destroy(void) {
    if (!dpy) return;
    EGLBoolean (*MakeCurrent)(EGLDisplay, EGLSurface, EGLSurface, EGLContext) = eglsym("eglMakeCurrent");
    EGLBoolean (*DestroyContext)(EGLDisplay, EGLContext) = eglsym("eglDestroyContext");
    EGLBoolean (*Terminate)(EGLDisplay) = eglsym("eglTerminate");
    MakeCurrent(dpy, NULL, NULL, NULL);
    if (ctx) DestroyContext(dpy, ctx);
    Terminate(dpy);
    dpy = ctx = surf = NULL;
}

const vx_backend vx_backend_egl = {"zink", egl_create, egl_get_proc, egl_destroy};
