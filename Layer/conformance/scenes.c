// The test scenes. Each one renders offscreen (into an FBO) or computes into a
// buffer, then checks the result against values known in advance, so every
// backend is held to the same answer. Native Apple GL 4.1 (backend A) passes
// what 4.1 can do and skips the rest; that is the comparison PLAN.md §7 wants.
#include "conformance.h"
#include <GL/glcorearb.h>
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define GL_CLAMP 0x2900   // compatibility profile only
#define W 64
#define H 64

// --- GL entry points, resolved through the backend ---------------------------
#define GL_FUNCS(X)                                                                                    \
    X(glGetString, PFNGLGETSTRINGPROC) X(glGetStringi, PFNGLGETSTRINGIPROC)                            \
    X(glGetIntegerv, PFNGLGETINTEGERVPROC) X(glGetIntegeri_v, PFNGLGETINTEGERI_VPROC)                  \
    X(glGetError, PFNGLGETERRORPROC) X(glFinish, PFNGLFINISHPROC) X(glFlush, PFNGLFLUSHPROC)           \
    X(glCreateShader, PFNGLCREATESHADERPROC) X(glShaderSource, PFNGLSHADERSOURCEPROC)                  \
    X(glCompileShader, PFNGLCOMPILESHADERPROC) X(glGetShaderiv, PFNGLGETSHADERIVPROC)                  \
    X(glGetShaderInfoLog, PFNGLGETSHADERINFOLOGPROC) X(glDeleteShader, PFNGLDELETESHADERPROC)          \
    X(glCreateProgram, PFNGLCREATEPROGRAMPROC) X(glAttachShader, PFNGLATTACHSHADERPROC)                \
    X(glLinkProgram, PFNGLLINKPROGRAMPROC) X(glGetProgramiv, PFNGLGETPROGRAMIVPROC)                    \
    X(glGetProgramInfoLog, PFNGLGETPROGRAMINFOLOGPROC) X(glUseProgram, PFNGLUSEPROGRAMPROC)            \
    X(glDeleteProgram, PFNGLDELETEPROGRAMPROC) X(glGetUniformLocation, PFNGLGETUNIFORMLOCATIONPROC)    \
    X(glUniform4f, PFNGLUNIFORM4FPROC) X(glUniform1i, PFNGLUNIFORM1IPROC)                              \
    X(glGetUniformBlockIndex, PFNGLGETUNIFORMBLOCKINDEXPROC)                                           \
    X(glUniformBlockBinding, PFNGLUNIFORMBLOCKBINDINGPROC)                                             \
    X(glGenBuffers, PFNGLGENBUFFERSPROC) X(glBindBuffer, PFNGLBINDBUFFERPROC)                          \
    X(glBufferData, PFNGLBUFFERDATAPROC) X(glBindBufferBase, PFNGLBINDBUFFERBASEPROC)                  \
    X(glDeleteBuffers, PFNGLDELETEBUFFERSPROC) X(glMapBufferRange, PFNGLMAPBUFFERRANGEPROC)            \
    X(glUnmapBuffer, PFNGLUNMAPBUFFERPROC)                                                             \
    X(glGenVertexArrays, PFNGLGENVERTEXARRAYSPROC) X(glBindVertexArray, PFNGLBINDVERTEXARRAYPROC)      \
    X(glEnableVertexAttribArray, PFNGLENABLEVERTEXATTRIBARRAYPROC)                                     \
    X(glDisableVertexAttribArray, PFNGLDISABLEVERTEXATTRIBARRAYPROC)                                   \
    X(glDeleteVertexArrays, PFNGLDELETEVERTEXARRAYSPROC)                                               \
    X(glVertexAttribPointer, PFNGLVERTEXATTRIBPOINTERPROC)                                             \
    X(glGenTextures, PFNGLGENTEXTURESPROC) X(glBindTexture, PFNGLBINDTEXTUREPROC)                      \
    X(glDeleteTextures, PFNGLDELETETEXTURESPROC) X(glTexImage2D, PFNGLTEXIMAGE2DPROC)                  \
    X(glTexParameteri, PFNGLTEXPARAMETERIPROC) X(glGetTexImage, PFNGLGETTEXIMAGEPROC)                  \
    X(glActiveTexture, PFNGLACTIVETEXTUREPROC) X(glBindImageTexture, PFNGLBINDIMAGETEXTUREPROC)        \
    X(glGenFramebuffers, PFNGLGENFRAMEBUFFERSPROC) X(glBindFramebuffer, PFNGLBINDFRAMEBUFFERPROC)      \
    X(glDeleteFramebuffers, PFNGLDELETEFRAMEBUFFERSPROC)                                               \
    X(glFramebufferTexture2D, PFNGLFRAMEBUFFERTEXTURE2DPROC)                                           \
    X(glCheckFramebufferStatus, PFNGLCHECKFRAMEBUFFERSTATUSPROC)                                       \
    X(glDrawBuffers, PFNGLDRAWBUFFERSPROC) X(glReadBuffer, PFNGLREADBUFFERPROC)                        \
    X(glViewport, PFNGLVIEWPORTPROC) X(glClearColor, PFNGLCLEARCOLORPROC) X(glClear, PFNGLCLEARPROC)   \
    X(glReadPixels, PFNGLREADPIXELSPROC) X(glDrawArrays, PFNGLDRAWARRAYSPROC)                          \
    X(glDrawElementsInstancedBaseVertex, PFNGLDRAWELEMENTSINSTANCEDBASEVERTEXPROC)                     \
    X(glMultiDrawArraysIndirect, PFNGLMULTIDRAWARRAYSINDIRECTPROC)                                     \
    X(glDispatchCompute, PFNGLDISPATCHCOMPUTEPROC) X(glMemoryBarrier, PFNGLMEMORYBARRIERPROC)          \
    X(glFenceSync, PFNGLFENCESYNCPROC) X(glClientWaitSync, PFNGLCLIENTWAITSYNCPROC)                    \
    X(glDeleteSync, PFNGLDELETESYNCPROC) X(glPixelStorei, PFNGLPIXELSTOREIPROC)

#define DECLARE(name, type) static type name;
GL_FUNCS(DECLARE)

static int ver;            // e.g. 46 for GL 4.6
static int compat;         // compatibility profile (or a pre-3.2 context)
static int num_ext;
static GLuint fbo, color_tex, vao;

// --- results -----------------------------------------------------------------
typedef enum { PASS, FAIL, SKIP } result;
static char msg[4096];
static result say(result r, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(msg, sizeof msg, fmt, ap);
    va_end(ap);
    return r;
}

static bool has_ext(const char *name) {
    if (num_ext) {
        for (int i = 0; i < num_ext; i++)
            if (!strcmp((const char *)glGetStringi(GL_EXTENSIONS, i), name)) return true;
        return false;
    }
    const char *all = (const char *)glGetString(GL_EXTENSIONS), *p = all;
    size_t n = strlen(name);
    while (all && (p = strstr(p, name))) {
        if ((p == all || p[-1] == ' ') && (p[n] == ' ' || !p[n])) return true;
        p += n;
    }
    return false;
}

// --- helpers -----------------------------------------------------------------
static GLuint compile(GLenum kind, const char *src) {
    GLuint s = glCreateShader(kind);
    glShaderSource(s, 1, &src, NULL);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[2048] = "";
        glGetShaderInfoLog(s, sizeof log, NULL, log);
        say(FAIL, "compile (0x%x): %s", kind, log);
        glDeleteShader(s);
        return 0;
    }
    return s;
}

// Links the given shaders (0 entries are ignored). Returns 0 and sets msg on failure.
static GLuint link_shaders(GLuint a, GLuint b, GLuint c) {
    GLuint p = glCreateProgram();
    GLuint list[3] = {a, b, c};
    for (int i = 0; i < 3; i++) if (list[i]) glAttachShader(p, list[i]);
    glLinkProgram(p);
    for (int i = 0; i < 3; i++) if (list[i]) glDeleteShader(list[i]);
    GLint ok = 0;
    glGetProgramiv(p, GL_LINK_STATUS, &ok);
    if (!ok) {
        char log[2048] = "";
        glGetProgramInfoLog(p, sizeof log, NULL, log);
        say(FAIL, "link: %s", log);
        glDeleteProgram(p);
        return 0;
    }
    return p;
}

static GLuint program(const char *vs, const char *gs, const char *fs) {
    GLuint v = compile(GL_VERTEX_SHADER, vs);
    if (!v) return 0;
    GLuint g = 0;
    if (gs && !(g = compile(GL_GEOMETRY_SHADER, gs))) { glDeleteShader(v); return 0; }
    GLuint f = compile(GL_FRAGMENT_SHADER, fs);
    if (!f) { glDeleteShader(v); if (g) glDeleteShader(g); return 0; }
    return link_shaders(v, g, f);
}

static GLuint compute_program(const char *cs) {
    GLuint c = compile(GL_COMPUTE_SHADER, cs);
    return c ? link_shaders(c, 0, 0) : 0;
}

// A full-screen triangle from gl_VertexID, no vertex buffer.
static const char *VS_FULLSCREEN =
    "#version 330 core\n"
    "out vec2 uv;\n"
    "void main() {\n"
    "  vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);\n"
    "  uv = p; gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);\n"
    "}\n";

static void bind_rgba8_target(void) {
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    GLenum db = GL_COLOR_ATTACHMENT0;
    glDrawBuffers(1, &db);
    glReadBuffer(GL_COLOR_ATTACHMENT0);
    glViewport(0, 0, W, H);
    glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
}

static const char *dump_dir;
static const char *scene_name;

static void dump_ppm(void) {
    if (!dump_dir) return;
    unsigned char px[W * H * 4];
    glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, px);
    char path[4096];
    snprintf(path, sizeof path, "%s/%s.ppm", dump_dir, scene_name);
    FILE *f = fopen(path, "wb");
    if (!f) return;
    fprintf(f, "P6\n%d %d\n255\n", W, H);
    for (int y = H - 1; y >= 0; y--)
        for (int x = 0; x < W; x++) fwrite(&px[(y * W + x) * 4], 1, 3, f);
    fclose(f);
}

// Checks an RGBA8 pixel of the current read framebuffer.
static bool pixel_is(int x, int y, int r, int g, int b, int a, int tol) {
    unsigned char px[4] = {0};
    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, px);
    if (abs(px[0] - r) > tol || abs(px[1] - g) > tol || abs(px[2] - b) > tol || abs(px[3] - a) > tol) {
        say(FAIL, "pixel (%d,%d) = %u,%u,%u,%u, expected %d,%d,%d,%d", x, y, px[0], px[1], px[2], px[3], r, g, b, a);
        return false;
    }
    return true;
}

#define NEED(v) do { if (ver < (v)) return say(SKIP, "needs GL %d.%d (context is %d.%d)", (v) / 10, (v) % 10, ver / 10, ver % 10); } while (0)
#define NEED_CORE33() do { if (ver < 33) return say(SKIP, "needs GLSL 3.30 (context is %d.%d)", ver / 10, ver % 10); } while (0)

// --- scenes ------------------------------------------------------------------
static result scene_info(void) {
    GLint v = 0;
    char extra[512] = "";
    if (ver >= 43) {
        glGetIntegerv(GL_MAX_COMPUTE_SHARED_MEMORY_SIZE, &v);
        snprintf(extra, sizeof extra, ", max compute shared memory %d bytes", v);
    }
    static const char *want[] = {"GL_ARB_compute_shader", "GL_ARB_shader_storage_buffer_object",
                                 "GL_ARB_shader_image_load_store", "GL_ARB_geometry_shader4",
                                 "GL_ARB_tessellation_shader", "GL_ARB_transform_feedback3",
                                 "GL_ARB_multi_draw_indirect", "GL_ARB_gpu_shader5", "GL_ARB_direct_state_access",
                                 "GL_KHR_shader_subgroup", "GL_ARB_shader_draw_parameters",
                                 "GL_ARB_texture_view", "GL_ARB_clip_control"};
    printf("  GL_VERSION=%s\n  GL_RENDERER=%s\n  GL_VENDOR=%s\n  GLSL=%s\n  profile=%s, %d extensions%s\n",
           glGetString(GL_VERSION), glGetString(GL_RENDERER), glGetString(GL_VENDOR),
           glGetString(GL_SHADING_LANGUAGE_VERSION), compat ? "compatibility" : "core", num_ext, extra);
    for (unsigned i = 0; i < sizeof want / sizeof want[0]; i++)
        printf("  %s: %s\n", want[i], has_ext(want[i]) ? "yes" : "no");
    GLint units = 0, combined = 0, vs_units = 0;
    glGetIntegerv(GL_MAX_TEXTURE_IMAGE_UNITS, &units);
    glGetIntegerv(GL_MAX_COMBINED_TEXTURE_IMAGE_UNITS, &combined);
    glGetIntegerv(GL_MAX_VERTEX_TEXTURE_IMAGE_UNITS, &vs_units);
    printf("  texture units: fragment %d, vertex %d, combined %d\n", units, vs_units, combined);
    return say(PASS, "GL %d.%d", ver / 10, ver % 10);
}

static result scene_clear(void) {
    bind_rgba8_target();
    glClearColor(0.25f, 0.5f, 0.75f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    dump_ppm();
    if (!pixel_is(W / 2, H / 2, 64, 128, 191, 255, 2)) return FAIL;
    return say(PASS, "");
}

static result scene_triangle(void) {
    NEED_CORE33();
    GLuint p = program(VS_FULLSCREEN, NULL,
                       "#version 330 core\nuniform vec4 color; out vec4 o; void main() { o = color; }\n");
    if (!p) return FAIL;
    bind_rgba8_target();
    glUseProgram(p);
    glUniform4f(glGetUniformLocation(p, "color"), 1.0f, 0.5f, 0.0f, 1.0f);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    dump_ppm();
    glDeleteProgram(p);
    if (!pixel_is(1, 1, 255, 128, 0, 255, 2) || !pixel_is(W - 2, H - 2, 255, 128, 0, 255, 2)) return FAIL;
    return say(PASS, "");
}

static result scene_texture_swizzle(void) {
    NEED_CORE33();
    GLuint p = program(VS_FULLSCREEN, NULL,
                       "#version 330 core\nin vec2 uv; uniform sampler2D t; out vec4 o;\n"
                       "void main() { o = texture(t, uv); }\n");
    if (!p) return FAIL;
    const unsigned char texel[4] = {255, 0, 64, 255};
    GLuint t;
    glGenTextures(1, &t);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, t);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, texel);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    // red <- green (0), green <- red (255), blue <- blue (64), alpha <- one
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_R, GL_GREEN);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_G, GL_RED);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_A, GL_ONE);
    bind_rgba8_target();
    glUseProgram(p);
    glUniform1i(glGetUniformLocation(p, "t"), 0);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    dump_ppm();
    glDeleteProgram(p);
    glDeleteTextures(1, &t);
    if (!pixel_is(W / 2, H / 2, 0, 255, 64, 255, 1)) return FAIL;
    return say(PASS, "");
}

// The render-target formats shader packs use (BSL and MakeUp, from Voxelium's logs).
static result scene_mrt_formats(void) {
    NEED_CORE33();
    static const GLenum fmts[4] = {GL_RGBA16F, GL_R11F_G11F_B10F, GL_RGB10_A2, GL_RGBA16};
    static const char *names[4] = {"RGBA16F", "R11F_G11F_B10F", "RGB10_A2", "RGBA16"};
    static const float want[4][4] = {{0.5f, 1.5f, -2.0f, 1.0f}, {0.5f, 1.5f, 2.0f, 1.0f},
                                     {0.25f, 0.5f, 0.75f, 1.0f}, {0.25f, 0.5f, 0.75f, 1.0f}};
    static const float tol[4] = {1e-3f, 0.02f, 0.002f, 1e-4f};
    GLuint p = program(VS_FULLSCREEN, NULL,
                       "#version 330 core\n"
                       "layout(location = 0) out vec4 o0; layout(location = 1) out vec4 o1;\n"
                       "layout(location = 2) out vec4 o2; layout(location = 3) out vec4 o3;\n"
                       "void main() { o0 = vec4(0.5, 1.5, -2.0, 1.0); o1 = vec4(0.5, 1.5, 2.0, 1.0);\n"
                       "  o2 = vec4(0.25, 0.5, 0.75, 1.0); o3 = vec4(0.25, 0.5, 0.75, 1.0); }\n");
    if (!p) return FAIL;
    GLuint f, t[4];
    glGenFramebuffers(1, &f);
    glBindFramebuffer(GL_FRAMEBUFFER, f);
    glGenTextures(4, t);
    for (int i = 0; i < 4; i++) {
        glBindTexture(GL_TEXTURE_2D, t[i]);
        glTexImage2D(GL_TEXTURE_2D, 0, fmts[i], W, H, 0, GL_RGBA, GL_FLOAT, NULL);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0 + i, GL_TEXTURE_2D, t[i], 0);
    }
    GLenum st = glCheckFramebufferStatus(GL_FRAMEBUFFER);
    result r = PASS;
    say(PASS, "");
    if (st != GL_FRAMEBUFFER_COMPLETE) {
        r = say(FAIL, "framebuffer incomplete 0x%x", st);
    } else {
        const GLenum dbs[4] = {GL_COLOR_ATTACHMENT0, GL_COLOR_ATTACHMENT1, GL_COLOR_ATTACHMENT2, GL_COLOR_ATTACHMENT3};
        glDrawBuffers(4, dbs);
        glViewport(0, 0, W, H);
        glUseProgram(p);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        for (int i = 0; i < 4 && r == PASS; i++) {
            float px[4] = {0};
            glReadBuffer(GL_COLOR_ATTACHMENT0 + i);
            glReadPixels(W / 2, H / 2, 1, 1, GL_RGBA, GL_FLOAT, px);
            int n = i == 1 ? 3 : 4;   // R11G11B10 has no alpha (reads back 1)
            for (int c = 0; c < n; c++)
                if (fabsf(px[c] - want[i][c]) > tol[i]) {
                    r = say(FAIL, "%s channel %d = %f, expected %f", names[i], c, px[c], want[i][c]);
                    break;
                }
        }
    }
    glDeleteProgram(p);
    glDeleteTextures(4, t);
    glDeleteFramebuffers(1, &f);
    return r;
}

static result scene_ubo(void) {
    NEED_CORE33();
    GLuint p = program(VS_FULLSCREEN, NULL,
                       "#version 330 core\nlayout(std140) uniform Colors { vec4 a; vec4 b; };\n"
                       "out vec4 o; void main() { o = a + b; }\n");
    if (!p) return FAIL;
    const float data[8] = {0.25f, 0.0f, 0.5f, 0.5f, 0.25f, 1.0f, 0.0f, 0.5f};
    GLuint b;
    glGenBuffers(1, &b);
    glBindBuffer(GL_UNIFORM_BUFFER, b);
    glBufferData(GL_UNIFORM_BUFFER, sizeof data, data, GL_STATIC_DRAW);
    glUniformBlockBinding(p, glGetUniformBlockIndex(p, "Colors"), 2);
    glBindBufferBase(GL_UNIFORM_BUFFER, 2, b);
    bind_rgba8_target();
    glUseProgram(p);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    dump_ppm();
    glDeleteProgram(p);
    glDeleteBuffers(1, &b);
    if (!pixel_is(W / 2, H / 2, 128, 255, 128, 255, 2)) return FAIL;
    return say(PASS, "");
}

static result scene_get_tex_image(void) {
    if (!glGetTexImage) return say(FAIL, "glGetTexImage not exported");
    unsigned char in[4 * 4 * 4], out[4 * 4 * 4];
    for (int i = 0; i < (int)sizeof in; i++) in[i] = (unsigned char)(i * 7 + 3);
    memset(out, 0, sizeof out);
    GLuint t;
    glGenTextures(1, &t);
    glBindTexture(GL_TEXTURE_2D, t);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glPixelStorei(GL_PACK_ALIGNMENT, 1);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 4, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, in);
    glGetTexImage(GL_TEXTURE_2D, 0, GL_RGBA, GL_UNSIGNED_BYTE, out);
    glDeleteTextures(1, &t);
    for (int i = 0; i < (int)sizeof in; i++)
        if (in[i] != out[i]) return say(FAIL, "byte %d = %u, expected %u", i, out[i], in[i]);
    return say(PASS, "");
}

// GL_CLAMP exists only in the compatibility profile (old Minecraft versions use it).
static result scene_gl_clamp(void) {
    if (!compat) return say(SKIP, "GL_CLAMP is compatibility-profile only");
    GLuint t;
    glGenTextures(1, &t);
    glBindTexture(GL_TEXTURE_2D, t);
    glGetError();
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP);
    GLenum e = glGetError();
    glDeleteTextures(1, &t);
    return e ? say(FAIL, "glTexParameteri(GL_CLAMP) error 0x%x", e) : say(PASS, "accepted");
}

static result scene_instanced_basevertex(void) {
    NEED_CORE33();
    // Vertices 0-2 are off screen; 3-5 cover it. With base vertex 3 the indices 0,1,2 draw 3-5.
    const float verts[12] = {5, 5, 6, 5, 5, 6, -1, -1, 3, -1, -1, 3};
    const unsigned short idx[3] = {0, 1, 2};
    GLuint p = program("#version 330 core\nlayout(location = 0) in vec2 pos;\n"
                       "flat out int inst; void main() { inst = gl_InstanceID; gl_Position = vec4(pos, 0.0, 1.0); }\n",
                       NULL,
                       "#version 330 core\nflat in int inst; out vec4 o;\n"
                       "void main() { o = vec4(0.0, 0.5 * float(inst + 1), 1.0, 1.0); }\n");
    if (!p) return FAIL;
    GLuint b[2], v;
    glGenVertexArrays(1, &v);
    glBindVertexArray(v);
    glGenBuffers(2, b);
    glBindBuffer(GL_ARRAY_BUFFER, b[0]);
    glBufferData(GL_ARRAY_BUFFER, sizeof verts, verts, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, NULL);
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, b[1]);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, sizeof idx, idx, GL_STATIC_DRAW);
    bind_rgba8_target();
    glUseProgram(p);
    glDrawElementsInstancedBaseVertex(GL_TRIANGLES, 3, GL_UNSIGNED_SHORT, NULL, 2, 3);
    dump_ppm();
    glBindVertexArray(vao);
    glDeleteBuffers(2, b);
    glDeleteProgram(p);
    // Two instances overlap; the last one drawn (instance 1) wins.
    if (!pixel_is(W / 2, H / 2, 0, 255, 255, 255, 2)) return FAIL;
    return say(PASS, "");
}

// An integer vertex input fed from a float source: first with the attribute array
// disabled (GL's float current value, as Iris leaves the block entity id for some
// draws), then from a glVertexAttribPointer float array. GL leaves the values
// undefined, but the draw must happen: Metal (MoltenVK) refuses the pipeline unless
// Zink reads the attribute with an integer format (patches/mesa/0008).
static result scene_int_attrib_float_source(void) {
    NEED_CORE33();
    const float left[12] = {-1, -1, 0, -1, -1, 1, 0, -1, 0, 1, -1, 1};
    const float right[12] = {0, -1, 1, -1, 0, 1, 1, -1, 1, 1, 0, 1};
    const float ids[24] = {1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 4};
    GLuint p = program("#version 330 core\nlayout(location = 0) in vec2 pos;\nlayout(location = 1) in ivec4 id;\n"
                       "flat out int v; void main() { v = id.x + id.w; gl_Position = vec4(pos, 0.0, 1.0); }\n",
                       NULL,
                       "#version 330 core\nflat in int v; out vec4 o;\n"
                       "void main() { o = vec4(0.0, 1.0, 0.0, 1.0); if (v == 0x7fffffff) o.r = 1.0; }\n");
    if (!p) return FAIL;
    GLuint b[3], v;
    glGenVertexArrays(1, &v);
    glBindVertexArray(v);
    glGenBuffers(3, b);
    bind_rgba8_target();
    glUseProgram(p);
    glBindBuffer(GL_ARRAY_BUFFER, b[0]);
    glBufferData(GL_ARRAY_BUFFER, sizeof left, left, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, NULL);
    glDisableVertexAttribArray(1);
    glDrawArrays(GL_TRIANGLES, 0, 6);
    glBindBuffer(GL_ARRAY_BUFFER, b[1]);
    glBufferData(GL_ARRAY_BUFFER, sizeof right, right, GL_STATIC_DRAW);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, NULL);
    glBindBuffer(GL_ARRAY_BUFFER, b[2]);
    glBufferData(GL_ARRAY_BUFFER, sizeof ids, ids, GL_STATIC_DRAW);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 4, GL_FLOAT, GL_FALSE, 0, NULL);
    glDrawArrays(GL_TRIANGLES, 0, 6);
    dump_ppm();
    glBindVertexArray(vao);
    glDeleteBuffers(3, b);
    glDeleteVertexArrays(1, &v);
    glDeleteProgram(p);
    glGetError(); // GL calls the mismatch undefined; only the pixels count
    const bool l = pixel_is(W / 4, H / 2, 0, 255, 0, 255, 2), r = pixel_is(3 * W / 4, H / 2, 0, 255, 0, 255, 2);
    if (!l || !r) return say(FAIL, l ? "float array draw missing" : r ? "current-value draw missing" : "both draws missing");
    return say(PASS, "");
}

static result scene_geometry_shader(void) {
    NEED(32);
    if (ver < 33) return say(SKIP, "scene written in GLSL 3.30");
    GLuint p = program("#version 330 core\nvoid main() { gl_Position = vec4(0.0); }\n",
                       "#version 330 core\n"
                       "layout(points) in; layout(triangle_strip, max_vertices = 4) out;\n"
                       "out vec4 c;\n"
                       "void main() {\n"
                       "  c = vec4(0.2, 0.4, 0.8, 1.0);\n"
                       "  gl_Position = vec4(-1, -1, 0, 1); EmitVertex();\n"
                       "  gl_Position = vec4( 1, -1, 0, 1); EmitVertex();\n"
                       "  gl_Position = vec4(-1,  1, 0, 1); EmitVertex();\n"
                       "  gl_Position = vec4( 1,  1, 0, 1); EmitVertex();\n"
                       "  EndPrimitive();\n"
                       "}\n",
                       "#version 330 core\nin vec4 c; out vec4 o; void main() { o = c; }\n");
    if (!p) return FAIL;
    bind_rgba8_target();
    glUseProgram(p);
    glDrawArrays(GL_POINTS, 0, 1);
    dump_ppm();
    glDeleteProgram(p);
    if (!pixel_is(1, 1, 51, 102, 204, 255, 2) || !pixel_is(W - 2, H - 2, 51, 102, 204, 255, 2)) return FAIL;
    return say(PASS, "");
}

static result scene_compute_ssbo(void) {
    NEED(43);
    enum { N = 1024 };
    GLuint p = compute_program("#version 430 core\nlayout(local_size_x = 64) in;\n"
                               "layout(std430, binding = 0) buffer Out { uint v[]; };\n"
                               "void main() { uint i = gl_GlobalInvocationID.x; v[i] = i * 3u + 1u; }\n");
    if (!p) return FAIL;
    GLuint b;
    glGenBuffers(1, &b);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, b);
    glBufferData(GL_SHADER_STORAGE_BUFFER, N * 4, NULL, GL_DYNAMIC_READ);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, b);
    glUseProgram(p);
    double t = vx_now_ms();
    glDispatchCompute(N / 64, 1, 1);
    glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT | GL_BUFFER_UPDATE_BARRIER_BIT);
    glFinish();
    double dt = vx_now_ms() - t;
    const unsigned *v = glMapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, N * 4, GL_MAP_READ_BIT);
    result r = say(PASS, "%d values, dispatch+finish %.2f ms", N, dt);
    if (!v) r = say(FAIL, "map failed 0x%x", glGetError());
    else {
        for (unsigned i = 0; i < N; i++)
            if (v[i] != i * 3u + 1u) { r = say(FAIL, "value %u = %u, expected %u", i, v[i], i * 3u + 1u); break; }
        glUnmapBuffer(GL_SHADER_STORAGE_BUFFER);
    }
    glDeleteBuffers(1, &b);
    glDeleteProgram(p);
    return r;
}

// Float atomic add on shared memory (GL_NV_shader_atomic_float). On macOS 27
// KosmicKrisp needs MSL 4.1 for it; Mesa patch 0011 compiles with 4.0 first
// and falls back to 4.1, so this checks the fallback.
static result scene_shared_float_atomic(void) {
    NEED(43);
    if (!has_ext("GL_NV_shader_atomic_float")) return say(SKIP, "no GL_NV_shader_atomic_float");
    GLuint p = compute_program("#version 430 core\n#extension GL_NV_shader_atomic_float : require\n"
                               "layout(local_size_x = 64) in;\n"
                               "layout(std430, binding = 0) buffer Out { float v[]; };\n"
                               "shared float sum;\n"
                               "void main() {\n"
                               "  if (gl_LocalInvocationIndex == 0u) sum = 0.0;\n"
                               "  barrier();\n"
                               "  atomicAdd(sum, 0.5);\n"
                               "  barrier();\n"
                               "  if (gl_LocalInvocationIndex == 0u) v[gl_WorkGroupID.x] = sum;\n"
                               "}\n");
    if (!p) return FAIL;
    enum { G = 4 };
    GLuint b;
    glGenBuffers(1, &b);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, b);
    glBufferData(GL_SHADER_STORAGE_BUFFER, G * 4, NULL, GL_DYNAMIC_READ);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, b);
    glUseProgram(p);
    glDispatchCompute(G, 1, 1);
    glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT | GL_BUFFER_UPDATE_BARRIER_BIT);
    glFinish();
    const float *v = glMapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, G * 4, GL_MAP_READ_BIT);
    result r = say(PASS, "%d groups of 64 x atomicAdd(shared, 0.5) = 32.0", G);
    if (!v) r = say(FAIL, "map failed 0x%x", glGetError());
    else {
        for (int i = 0; i < G; i++)
            if (v[i] != 32.0f) { r = say(FAIL, "group %d: %g, expected 32", i, v[i]); break; }
        glUnmapBuffer(GL_SHADER_STORAGE_BUFFER);
    }
    glDeleteBuffers(1, &b);
    glDeleteProgram(p);
    return r;
}

// Float atomic add on a storage buffer (GL_NV_shader_atomic_float). On
// MoltenVK these need Mesa patch 0012, like shared memory: Zink's buffers are uint
// arrays and SPIRV-Cross would add the float's bits as an integer.
static result scene_buffer_float_atomic(void) {
    NEED(43);
    if (!has_ext("GL_NV_shader_atomic_float")) return say(SKIP, "no GL_NV_shader_atomic_float");
    GLuint p = compute_program("#version 430 core\n#extension GL_NV_shader_atomic_float : require\n"
                               "layout(local_size_x = 64) in;\n"
                               "layout(std430, binding = 0) buffer Out { float sum; float other; };\n"
                               "void main() {\n"
                               "  atomicAdd(sum, 0.25);\n"
                               "}\n");
    if (!p) return FAIL;
    enum { G = 4 };
    const float init[2] = {1.0f, 7.0f};
    GLuint b;
    glGenBuffers(1, &b);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, b);
    glBufferData(GL_SHADER_STORAGE_BUFFER, sizeof init, init, GL_DYNAMIC_READ);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, b);
    glUseProgram(p);
    glDispatchCompute(G, 1, 1);
    glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT | GL_BUFFER_UPDATE_BARRIER_BIT);
    glFinish();
    const float *v = glMapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, sizeof init, GL_MAP_READ_BIT);
    const float sum = 1.0f + G * 64 * 0.25f;
    result r = say(PASS, "1 + %d x atomicAdd(buffer, 0.25) = %g", G * 64, sum);
    if (!v) r = say(FAIL, "map failed 0x%x", glGetError());
    else {
        if (v[0] != sum) r = say(FAIL, "sum %g, expected %g", v[0], sum);
        else if (v[1] != 7.0f) r = say(FAIL, "the next float changed to %g", v[1]);
        glUnmapBuffer(GL_SHADER_STORAGE_BUFFER);
    }
    glDeleteBuffers(1, &b);
    glDeleteProgram(p);
    return r;
}

static result scene_image_load_store(void) {
    NEED(43);
    GLuint p = compute_program("#version 430 core\nlayout(local_size_x = 8, local_size_y = 8) in;\n"
                               "layout(r32ui, binding = 0) uniform uimage2D img;\n"
                               "void main() { ivec2 c = ivec2(gl_GlobalInvocationID.xy);\n"
                               "  uint before = imageLoad(img, c).x;\n"
                               "  imageStore(img, c, uvec4(before + uint(c.x + c.y * 16), 0u, 0u, 0u)); }\n");
    if (!p) return FAIL;
    unsigned init[16 * 16], out[16 * 16];
    for (int i = 0; i < 256; i++) init[i] = 1000;
    GLuint t;
    glGenTextures(1, &t);
    glBindTexture(GL_TEXTURE_2D, t);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_R32UI, 16, 16, 0, GL_RED_INTEGER, GL_UNSIGNED_INT, init);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glBindImageTexture(0, t, 0, GL_FALSE, 0, GL_READ_WRITE, GL_R32UI);
    glUseProgram(p);
    glDispatchCompute(2, 2, 1);
    glMemoryBarrier(GL_TEXTURE_UPDATE_BARRIER_BIT);
    glPixelStorei(GL_PACK_ALIGNMENT, 4);
    glGetTexImage(GL_TEXTURE_2D, 0, GL_RED_INTEGER, GL_UNSIGNED_INT, out);
    glDeleteTextures(1, &t);
    glDeleteProgram(p);
    for (int i = 0; i < 256; i++)
        if (out[i] != 1000u + (unsigned)i) return say(FAIL, "texel %d = %u, expected %u", i, out[i], 1000u + i);
    return say(PASS, "");
}

static result scene_multi_draw_indirect(void) {
    NEED(43);
    // Left half and right half of the screen, as two indirect draws of 6 vertices.
    const float verts[24] = {-1, -1, 0, -1, -1, 1, 0, -1, 0, 1, -1, 1,
                             0, -1, 1, -1, 0, 1, 1, -1, 1, 1, 0, 1};
    const GLuint cmds[8] = {6, 1, 0, 0, 6, 1, 6, 0};   // count, instances, first, baseInstance
    GLuint p = program("#version 330 core\nlayout(location = 0) in vec2 pos;\n"
                       "void main() { gl_Position = vec4(pos, 0.0, 1.0); }\n", NULL,
                       "#version 330 core\nout vec4 o; void main() { o = vec4(1.0, 1.0, 0.0, 1.0); }\n");
    if (!p) return FAIL;
    GLuint b[2], v;
    glGenVertexArrays(1, &v);
    glBindVertexArray(v);
    glGenBuffers(2, b);
    glBindBuffer(GL_ARRAY_BUFFER, b[0]);
    glBufferData(GL_ARRAY_BUFFER, sizeof verts, verts, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, NULL);
    glBindBuffer(GL_DRAW_INDIRECT_BUFFER, b[1]);
    glBufferData(GL_DRAW_INDIRECT_BUFFER, sizeof cmds, cmds, GL_STATIC_DRAW);
    bind_rgba8_target();
    glUseProgram(p);
    glMultiDrawArraysIndirect(GL_TRIANGLES, NULL, 2, 0);
    dump_ppm();
    glBindBuffer(GL_DRAW_INDIRECT_BUFFER, 0);
    glBindVertexArray(vao);
    glDeleteBuffers(2, b);
    glDeleteProgram(p);
    if (!pixel_is(W / 4, H / 2, 255, 255, 0, 255, 1) || !pixel_is(3 * W / 4, H / 2, 255, 255, 0, 255, 1)) return FAIL;
    return say(PASS, "");
}

// Photon's sky pass pattern: subgroupAdd, then a reduction through shared memory.
static result scene_subgroup(void) {
    NEED(43);
    if (!has_ext("GL_KHR_shader_subgroup")) return say(SKIP, "no GL_KHR_shader_subgroup");
    GLuint p = compute_program(
        "#version 430 core\n#extension GL_KHR_shader_subgroup_arithmetic : require\n"
        "layout(local_size_x = 256) in;\nlayout(std430, binding = 0) buffer Out { vec4 v[]; };\n"
        "shared vec3 sm[32][9];\n"
        "void main() { uint i = gl_LocalInvocationIndex;\n"
        "  for (uint band = 0u; band < 9u; band++) {\n"
        "    vec3 sum = subgroupAdd(vec3(float(i), float(band), 1.0));\n"
        "    if (subgroupElect()) sm[gl_SubgroupID][band] = sum; }\n"
        "  barrier();\n"
        "  if (i < 9u) { vec3 total = vec3(0.0);\n"
        "    for (uint s = 0u; s < gl_NumSubgroups; s++) total += sm[s][i];\n"
        "    v[i] = vec4(total, float(gl_NumSubgroups)); } }\n");
    if (!p) return FAIL;
    GLuint b;
    glGenBuffers(1, &b);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, b);
    glBufferData(GL_SHADER_STORAGE_BUFFER, 9 * 16, NULL, GL_DYNAMIC_READ);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, b);
    glUseProgram(p);
    glDispatchCompute(1, 1, 1);
    glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT | GL_BUFFER_UPDATE_BARRIER_BIT);
    const float *r = glMapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, 9 * 16, GL_MAP_READ_BIT);
    result res = say(PASS, "%d subgroups", r ? (int)r[3] : -1);
    for (int band = 0; r && band < 9; band++)
        if (r[band * 4] != 32640.0f || r[band * 4 + 1] != 256.0f * band || r[band * 4 + 2] != 256.0f) {
            res = say(FAIL, "band %d = %.0f,%.0f,%.0f", band, r[band * 4], r[band * 4 + 1], r[band * 4 + 2]);
            break;
        }
    if (!r) res = say(FAIL, "map failed");
    else glUnmapBuffer(GL_SHADER_STORAGE_BUFFER);
    glDeleteBuffers(1, &b);
    glDeleteProgram(p);
    return res;
}

// 32 KB of shared memory works; 36 KB (what Photon asks for) is expected to fail on Apple GPUs.
static result scene_shared_memory(void) {
    NEED(43);
    GLint max = 0;
    glGetIntegerv(GL_MAX_COMPUTE_SHARED_MEMORY_SIZE, &max);
    GLuint p = compute_program("#version 430 core\nlayout(local_size_x = 256) in;\n"
                               "layout(std430, binding = 0) buffer Out { float v[]; };\n"
                               "shared float s[8192];\n"
                               "void main() { uint i = gl_LocalInvocationIndex;\n"
                               "  for (uint k = 0u; k < 32u; k++) s[i * 32u + k] = float(k);\n"
                               "  barrier();\n"
                               "  float t = 0.0; for (uint k = 0u; k < 32u; k++) t += s[((i + 1u) % 256u) * 32u + k];\n"
                               "  v[i] = t; }\n");
    if (!p) return FAIL;
    GLuint b;
    glGenBuffers(1, &b);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, b);
    glBufferData(GL_SHADER_STORAGE_BUFFER, 256 * 4, NULL, GL_DYNAMIC_READ);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, b);
    glUseProgram(p);
    glDispatchCompute(1, 1, 1);
    glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT | GL_BUFFER_UPDATE_BARRIER_BIT);
    const float *v = glMapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, 256 * 4, GL_MAP_READ_BIT);
    result r = PASS;
    for (int i = 0; v && i < 256; i++)
        if (v[i] != 496.0f) { r = say(FAIL, "value %d = %f, expected 496", i, v[i]); break; }
    if (v) glUnmapBuffer(GL_SHADER_STORAGE_BUFFER);
    else r = say(FAIL, "map failed");
    glDeleteBuffers(1, &b);
    glDeleteProgram(p);
    if (r != PASS) return r;
    // Over the limit: only reported.
    GLuint over = compute_program("#version 430 core\nlayout(local_size_x = 64) in;\n"
                                  "layout(std430, binding = 0) buffer Out { float v[]; };\n"
                                  "shared float s[9215];\n"
                                  "void main() { s[gl_LocalInvocationIndex] = 1.0; barrier(); v[0] = s[9214]; }\n");
    if (over) glDeleteProgram(over);
    return say(PASS, "32 KB works; max %d bytes; 36 KB program %s", max, over ? "linked" : "rejected");
}

// A few hundred fenced frames (2 in flight, like a swap): memory should be flat.
static int frames_to_run;
static result scene_frames(void) {
    if (!frames_to_run) return say(SKIP, "run with --frames N");
    NEED_CORE33();
    GLuint p = program(VS_FULLSCREEN, NULL,
                       "#version 330 core\nin vec2 uv; uniform vec4 color; out vec4 o;\n"
                       "void main() { float a = 0.0; for (int i = 0; i < 16; i++) a += sin(uv.x * float(i) + color.x) * cos(uv.y * float(i));\n"
                       "  o = vec4(uv, 0.5 + 0.03 * a, 1.0); }\n");
    if (!p) return FAIL;
    const int fw = 1920, fh = 1080;
    GLuint f, t;
    glGenFramebuffers(1, &f);
    glBindFramebuffer(GL_FRAMEBUFFER, f);
    glGenTextures(1, &t);
    glBindTexture(GL_TEXTURE_2D, t);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, fw, fh, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, t, 0);
    glViewport(0, 0, fw, fh);
    glUseProgram(p);
    GLint loc = glGetUniformLocation(p, "color");
    GLsync fences[2] = {0};
    double start_mb = 0, t0 = vx_now_ms(), warm = 0;
    for (int i = 0; i < frames_to_run; i++) {
        glUniform4f(loc, i * 0.01f, 0, 0, 0);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        GLsync *slot = &fences[i % 2];
        if (*slot) { glClientWaitSync(*slot, GL_SYNC_FLUSH_COMMANDS_BIT, 1000000000ull); glDeleteSync(*slot); }
        *slot = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
        glFlush();
        if (i == 59) { start_mb = vx_footprint_mb(); warm = vx_now_ms(); }
    }
    glFinish();
    double end_mb = vx_footprint_mb(), ms = (vx_now_ms() - warm) / (frames_to_run - 60);
    (void)t0;
    for (int i = 0; i < 2; i++) if (fences[i]) glDeleteSync(fences[i]);
    glDeleteProgram(p);
    glDeleteTextures(1, &t);
    glDeleteFramebuffers(1, &f);
    if (frames_to_run > 120 && end_mb - start_mb > 64)
        return say(FAIL, "footprint grew %.1f -> %.1f MB over %d frames", start_mb, end_mb, frames_to_run - 60);
    return say(PASS, "%d frames at %dx%d, %.2f ms/frame after warm-up, footprint %.1f -> %.1f MB",
               frames_to_run, fw, fh, ms, start_mb, end_mb);
}

// Shader-compile cost: N generated programs, each about the size of a shader
// pack's composite pass, compiled, linked and drawn once. Each program's text
// depends only on its number, so a second run with the same shader cache
// finds the same programs (cold vs warm, scripts/bench-shaders.sh).
static int compile_count;
static int compile_seed;
static result scene_compile(void) {
    if (!compile_count) return say(SKIP, "run with --compile N");
    NEED_CORE33();
    static char vs[2048], fs[8192];
    double compile_ms = 0, draw_ms = 0, worst = 0, t_all = vx_now_ms();
    int worst_i = 0;
    for (int i = 0; i < compile_count; i++) {
        const int k = compile_seed + i + 1;
        snprintf(vs, sizeof vs,
                 "#version 330 core\n"
                 "out vec2 uv; out vec3 view; flat out int mode;\n"
                 "uniform vec4 color;\n"
                 "const float K = %d.0;\n"
                 "void main() {\n"
                 "  vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);\n"
                 "  uv = p; mode = int(K) %% 4;\n"
                 "  view = normalize(vec3(p * 2.0 - 1.0, -1.0 - 0.01 * K) + color.xyz);\n"
                 "  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);\n"
                 "}\n", k);
        snprintf(fs, sizeof fs,
                 "#version 330 core\n"
                 "in vec2 uv; in vec3 view; flat in int mode;\n"
                 "uniform sampler2D colortex0, colortex1, normals, depthtex0, noisetex;\n"
                 "uniform vec4 color; uniform vec4 sun;\n"
                 "layout(location = 0) out vec4 o;\n"
                 "const float K = %d.0;\n"
                 "float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898 + K, 78.233))) * 43758.5453); }\n"
                 "float noise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);\n"
                 "  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y); }\n"
                 "float fbm(vec2 p) { float a = 0.0, w = 0.5; for (int i = 0; i < %d; i++) { a += w * noise(p); p = p * 2.03 + K; w *= 0.5; } return a; }\n"
                 "float ggx(vec3 n, vec3 h, float r) { float a = r * r, d = max(dot(n, h), 0.0); d = d * d * (a * a - 1.0) + 1.0; return a * a / (3.14159 * d * d); }\n"
                 "vec3 shade(vec3 n, vec3 l, vec3 v, vec3 albedo, float rough) {\n"
                 "  vec3 h = normalize(l + v); float nl = max(dot(n, l), 0.0);\n"
                 "  vec3 f0 = mix(vec3(0.04), albedo, 0.1 * mod(K, 7.0));\n"
                 "  vec3 f = f0 + (1.0 - f0) * pow(1.0 - max(dot(h, v), 0.0), 5.0);\n"
                 "  return albedo * nl * (1.0 - f) + f * ggx(n, h, rough) * nl; }\n"
                 "float shadow(vec3 p) { float s = 0.0; for (int i = 0; i < %d; i++) {\n"
                 "  vec2 o = vec2(cos(float(i) * 2.4 + K), sin(float(i) * 2.4)) * sqrt(float(i) + 0.5) * 0.002;\n"
                 "  s += step(p.z, texture(depthtex0, p.xy + o).r + 0.001); } return s / %d.0; }\n"
                 "vec3 tonemap(vec3 c) { c *= 1.0 + 0.01 * K; return clamp((c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14), 0.0, 1.0); }\n"
                 "void main() {\n"
                 "  vec3 albedo = texture(colortex0, uv).rgb;\n"
                 "  vec3 n = normalize(texture(normals, uv).xyz * 2.0 - 1.0 + vec3(fbm(uv * K) * 0.1));\n"
                 "  vec3 v = normalize(-view), l = normalize(sun.xyz + vec3(0.0, 1.0, 0.01 * K));\n"
                 "  vec3 c = shade(n, l, v, albedo, 0.2 + 0.05 * mod(K, 5.0)) * shadow(vec3(uv, texture(depthtex0, uv).r));\n"
                 "  vec3 bloom = vec3(0.0);\n"
                 "  for (int i = 0; i < %d; i++) { vec2 o = vec2(float(i) - K * 0.01, float(i * i)) * 0.003; bloom += texture(colortex1, uv + o).rgb * exp(-float(i) * 0.3); }\n"
                 "  if (mode == 0) c += bloom * 0.05;\n"
                 "  else if (mode == 1) c = mix(c, vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), 0.3) + bloom * 0.02;\n"
                 "  else if (mode == 2) { for (int i = 0; i < 4; i++) c += texture(noisetex, uv * float(i + 1) + K).rgb * 0.01; }\n"
                 "  else c *= 1.0 + fbm(uv * 4.0 + color.xy);\n"
                 "  o = vec4(tonemap(c + color.rgb * 0.001), 1.0);\n"
                 "}\n", k, 3 + k % 5, 8 + k % 9, 8 + k % 9, 6 + k % 7);
        double t0 = vx_now_ms();
        GLuint p = program(vs, NULL, fs);
        if (!p) return FAIL;
        double t1 = vx_now_ms();
        glUseProgram(p);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        glFinish();
        double t2 = vx_now_ms();
        compile_ms += t1 - t0;
        draw_ms += t2 - t1;
        if (t2 - t0 > worst) worst = t2 - t0, worst_i = i;
        glUseProgram(0);
        glDeleteProgram(p);
    }
    double all = vx_now_ms() - t_all;
    printf("COMPILE programs=%d total_ms=%.1f per_program_ms=%.2f compile_link_ms=%.1f first_draw_ms=%.1f worst_ms=%.1f\n",
           compile_count, all, all / compile_count, compile_ms, draw_ms, worst);
    return say(PASS, "%d programs in %.0f ms (%.1f ms each; compile+link %.0f ms, first draws %.0f ms; worst %.1f ms, #%d)",
               compile_count, all, all / compile_count, compile_ms, draw_ms, worst, worst_i);
}

typedef struct { const char *name; result (*run)(void); } scene;
static const scene scenes[] = {
    {"info", scene_info},
    {"clear", scene_clear},
    {"triangle", scene_triangle},
    {"texture_swizzle", scene_texture_swizzle},
    {"mrt_formats", scene_mrt_formats},
    {"ubo", scene_ubo},
    {"get_tex_image", scene_get_tex_image},
    {"gl_clamp", scene_gl_clamp},
    {"instanced_basevertex", scene_instanced_basevertex},
    {"int_attrib_float_source", scene_int_attrib_float_source},
    {"geometry_shader", scene_geometry_shader},
    {"compute_ssbo", scene_compute_ssbo},
    {"shared_float_atomic", scene_shared_float_atomic},
    {"buffer_float_atomic", scene_buffer_float_atomic},
    {"image_load_store", scene_image_load_store},
    {"multi_draw_indirect", scene_multi_draw_indirect},
    {"subgroup", scene_subgroup},
    {"shared_memory", scene_shared_memory},
    {"frames", scene_frames},
    {"compile", scene_compile},
};

int vx_run_scenes(const vx_backend *b, const char *only, const char *dump, int frames, int compile, int seed) {
    dump_dir = dump;
    frames_to_run = frames;
    compile_count = compile;
    compile_seed = seed;
#define LOAD(name, type) name = (type)b->get_proc(#name);
    GL_FUNCS(LOAD)
    if (!glGetString || !glGetIntegerv) { printf("VXGL_CONFORMANCE_FAIL no GL entry points\n"); return 1; }
    int maj = 0, min = 0;
    glGetIntegerv(GL_MAJOR_VERSION, &maj);
    glGetIntegerv(GL_MINOR_VERSION, &min);
    if (!maj) sscanf((const char *)glGetString(GL_VERSION), "%d.%d", &maj, &min);
    ver = maj * 10 + min;
    GLint mask = 0;
    if (ver >= 32) glGetIntegerv(GL_CONTEXT_PROFILE_MASK, &mask);
    compat = ver < 32 || (mask & GL_CONTEXT_COMPATIBILITY_PROFILE_BIT);
    if (ver >= 30) glGetIntegerv(GL_NUM_EXTENSIONS, &num_ext);
    glGetError();

    if (ver >= 30) {
        glGenVertexArrays(1, &vao);
        glBindVertexArray(vao);
        glGenFramebuffers(1, &fbo);
        glGenTextures(1, &color_tex);
        glBindTexture(GL_TEXTURE_2D, color_tex);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, W, H, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glBindFramebuffer(GL_FRAMEBUFFER, fbo);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, color_tex, 0);
    }

    int pass = 0, fail = 0, skip = 0;
    for (unsigned i = 0; i < sizeof scenes / sizeof scenes[0]; i++) {
        if (only && strcmp(only, scenes[i].name) && strcmp(scenes[i].name, "info")) continue;
        scene_name = scenes[i].name;
        msg[0] = 0;
        result r = (ver < 30 && strcmp(scenes[i].name, "info") && strcmp(scenes[i].name, "get_tex_image") &&
                    strcmp(scenes[i].name, "gl_clamp"))
                       ? say(SKIP, "needs GL 3.0+ (context is %d.%d)", ver / 10, ver % 10)
                       : scenes[i].run();
        GLenum e = glGetError();
        if (r == PASS && e) r = say(FAIL, "%s; GL error 0x%x", msg, e);
        while (glGetError()) {}
        if (ver >= 30) glBindVertexArray(vao);
        printf("SCENE %-22s %s%s%s\n", scenes[i].name, r == PASS ? "PASS" : r == FAIL ? "FAIL" : "SKIP",
               msg[0] ? "  " : "", msg);
        pass += r == PASS;
        fail += r == FAIL;
        skip += r == SKIP;
    }
    printf("VXGL_CONFORMANCE backend=%s gl=%d.%d%s pass=%d fail=%d skip=%d\n", b->name, ver / 10, ver % 10,
           compat ? "compat" : "core", pass, fail, skip);
    return fail;
}
