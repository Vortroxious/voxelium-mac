// Backend A: Apple's own OpenGL (4.1 core at most) through CGL, offscreen.
// It is the reference the other backends are compared with.
#define GL_SILENCE_DEPRECATION 1
#include "conformance.h"
#include <OpenGL/OpenGL.h>
#include <dlfcn.h>
#include <stdio.h>

static CGLContextObj ctx;
static void *libgl;

static bool cgl_create(int major, int minor, bool compat, char *err, int errlen) {
    (void)major; (void)minor;
    CGLPixelFormatAttribute attrs[] = {
        kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)(compat ? kCGLOGLPVersion_Legacy : kCGLOGLPVersion_GL4_Core),
        kCGLPFAAccelerated, kCGLPFAColorSize, (CGLPixelFormatAttribute)24, kCGLPFAAlphaSize, (CGLPixelFormatAttribute)8,
        kCGLPFADepthSize, (CGLPixelFormatAttribute)24, (CGLPixelFormatAttribute)0};
    CGLPixelFormatObj pf = NULL;
    GLint npf = 0;
    CGLError e = CGLChoosePixelFormat(attrs, &pf, &npf);
    if (e != kCGLNoError || !pf) { snprintf(err, errlen, "CGLChoosePixelFormat: %s", CGLErrorString(e)); return false; }
    e = CGLCreateContext(pf, NULL, &ctx);
    CGLDestroyPixelFormat(pf);
    if (e != kCGLNoError) { snprintf(err, errlen, "CGLCreateContext: %s", CGLErrorString(e)); return false; }
    CGLSetCurrentContext(ctx);
    libgl = dlopen("/System/Library/Frameworks/OpenGL.framework/OpenGL", RTLD_NOW | RTLD_LOCAL);
    if (!libgl) { snprintf(err, errlen, "dlopen OpenGL.framework: %s", dlerror()); return false; }
    printf("context: Apple OpenGL, %s profile\n", compat ? "legacy (2.1)" : "4.1 core");
    return true;
}

static void *cgl_get_proc(const char *name) { return dlsym(libgl, name); }

static void cgl_destroy(void) {
    CGLSetCurrentContext(NULL);
    if (ctx) CGLDestroyContext(ctx);
    ctx = NULL;
}

const vx_backend vx_backend_cgl = {"native", cgl_create, cgl_get_proc, cgl_destroy};
