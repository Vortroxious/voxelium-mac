// vxgl-sdl-test: opens an OpenGL window through build/sdl3/libSDL3.dylib the
// way Minecraft 26.3 does (com.mojang.renderpearl.backend.opengl.GlBackend):
// SDL_GL_LoadLibrary(<the GL library LWJGL uses>), a check that
// SDL_GL_GetProcAddress("glGetError") is that library's glGetError, then a
// 3.3 core forward-compatible window. It draws, resizes and checks the default
// framebuffer. With VXGL_EGL_LIBRARY set this exercises the VXGL path (Mesa
// surfaceless EGL + Zink, presented through Metal); without it, stock SDL on
// Apple's GL.
//
// GL library: VXGL_GL_LIBRARY when set, else Apple's OpenGL framework.
// Usage: vxgl-sdl-test [--frames N] [--hold SECONDS]
// Last line: VXGL_SDL_TEST ok|FAILED ...

#include <SDL3/SDL.h>
#define GLAD_GL_IMPLEMENTATION
#include <glad/gl.h>

#import <Cocoa/Cocoa.h>

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static GLADapiproc loadProc(const char* name)
{
    return (GLADapiproc) SDL_GL_GetProcAddress(name);
}

static const char* kVS =
    "#version 150 core\n"
    "in vec2 pos;\n"
    "void main() { gl_Position = vec4(pos, 0.0, 1.0); }\n";
static const char* kFS =
    "#version 150 core\n"
    "out vec4 color;\n"
    "void main() { color = vec4(0.0, 1.0, 0.0, 1.0); }\n";

static GLuint compile(GLenum type, const char* src)
{
    GLuint s = glCreateShader(type);
    glShaderSource(s, 1, &src, NULL);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok)
    {
        char log[1024];
        glGetShaderInfoLog(s, sizeof(log), NULL, log);
        fprintf(stderr, "shader: %s\n", log);
    }
    return s;
}

static void readPixel(int x, int y, unsigned char out[4])
{
    glBindFramebuffer(GL_READ_FRAMEBUFFER, 0);
    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, out);
}

static int near(const unsigned char* p, int r, int g, int b)
{
    return abs(p[0] - r) < 8 && abs(p[1] - g) < 8 && abs(p[2] - b) < 8;
}

static void pump(void)
{
    SDL_Event e;
    while (SDL_PollEvent(&e)) { }
}

int main(int argc, char** argv)
{
    int frames = 240;
    double hold = 0;
    for (int i = 1;  i < argc;  i++)
    {
        if (!strcmp(argv[i], "--frames") && i + 1 < argc)
            frames = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--hold") && i + 1 < argc)
            hold = atof(argv[++i]);
    }

    const char* glPath = getenv("VXGL_GL_LIBRARY");
    if (!glPath || !*glPath)
        glPath = "/System/Library/Frameworks/OpenGL.framework/OpenGL";
    void* gl = dlopen(glPath, RTLD_NOW | RTLD_LOCAL);
    if (!gl)
    {
        printf("VXGL_SDL_TEST FAILED dlopen %s: %s\n", glPath, dlerror());
        return 1;
    }

    if (!SDL_Init(SDL_INIT_VIDEO))
    {
        printf("VXGL_SDL_TEST FAILED SDL_Init: %s\n", SDL_GetError());
        return 1;
    }
    printf("SDL %d.%d.%d (%s), video driver %s\n", SDL_VERSIONNUM_MAJOR(SDL_GetVersion()),
           SDL_VERSIONNUM_MINOR(SDL_GetVersion()), SDL_VERSIONNUM_MICRO(SDL_GetVersion()),
           SDL_GetRevision(), SDL_GetCurrentVideoDriver());

    // Minecraft 26.3's loadLibrary(): SDL must load the same GL library.
    int failures = 0;
    if (!SDL_GL_LoadLibrary(glPath))
    {
        printf("VXGL_SDL_TEST FAILED SDL_GL_LoadLibrary(%s): %s\n", glPath, SDL_GetError());
        return 1;
    }
    void* mine = dlsym(gl, "glGetError");
    void* sdls = (void*) SDL_GL_GetProcAddress("glGetError");
    printf("glGetError: dlsym %p, SDL %p (%s)\n", mine, sdls, mine == sdls ? "same" : "MISMATCH");
    if (mine != sdls)
        failures++;

    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 3);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_CORE);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_FLAGS, SDL_GL_CONTEXT_FORWARD_COMPATIBLE_FLAG);
    SDL_GL_SetAttribute(SDL_GL_FRAMEBUFFER_SRGB_CAPABLE, 1);
    SDL_Window* window = SDL_CreateWindow("vxgl-sdl-test", 854, 480, SDL_WINDOW_OPENGL);
    if (!window)
    {
        printf("VXGL_SDL_TEST FAILED SDL_CreateWindow: %s\n", SDL_GetError());
        return 1;
    }
    SDL_GLContext context = SDL_GL_CreateContext(window);
    if (!context)
    {
        printf("VXGL_SDL_TEST FAILED SDL_GL_CreateContext: %s\n", SDL_GetError());
        return 1;
    }
    SDL_GL_MakeCurrent(window, context);
    SDL_GL_SetSwapInterval(1);
    if (!gladLoadGL(loadProc))
    {
        printf("VXGL_SDL_TEST FAILED loading GL\n");
        return 1;
    }
    printf("GL_VERSION: %s\n", glGetString(GL_VERSION));
    printf("GL_RENDERER: %s\n", glGetString(GL_RENDERER));
    fflush(stdout);

    GLuint prog = glCreateProgram();
    glAttachShader(prog, compile(GL_VERTEX_SHADER, kVS));
    glAttachShader(prog, compile(GL_FRAGMENT_SHADER, kFS));
    glBindAttribLocation(prog, 0, "pos");
    glLinkProgram(prog);
    const float tri[] = { -0.5f, -0.5f, 0.5f, -0.5f, 0.0f, 0.5f };
    GLuint vao, vbo;
    glGenVertexArrays(1, &vao);
    glBindVertexArray(vao);
    glGenBuffers(1, &vbo);
    glBindBuffer(GL_ARRAY_BUFFER, vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(tri), tri, GL_STATIC_DRAW);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, NULL);
    glEnableVertexAttribArray(0);

    int glErrors = 0;
    int width0 = 0, height0 = 0, width1 = 0, height1 = 0;
    SDL_GetWindowSizeInPixels(window, &width0, &height0);
    const Uint64 start = SDL_GetTicksNS();

    for (int f = 0;  f < frames;  f++)
    {
        if (f == frames / 2)
            SDL_SetWindowSize(window, 1280, 720);

        int w, h;
        SDL_GetWindowSizeInPixels(window, &w, &h);
        glViewport(0, 0, w, h);
        const float t = (float) f / (float) frames;
        glClearColor(1.0f, 0.0f, 1.0f - t * 0.5f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
        glUseProgram(prog);
        glBindVertexArray(vao);
        glDrawArrays(GL_TRIANGLES, 0, 3);

        // Some frames after the resize the default framebuffer must have the
        // new size: its top-right pixel shows the clear colour.
        if (f == frames - 1)
        {
            unsigned char corner[4], centre[4];
            readPixel(w - 1, h - 1, corner);
            readPixel(w / 2, h / 2 - h / 8, centre);
            width1 = w;
            height1 = h;
            if (!near(corner, 255, 0, (int) ((1.0f - t * 0.5f) * 255.0f)))
            {
                printf("top-right pixel of %dx%d is %d,%d,%d (want the clear colour)\n",
                       w, h, corner[0], corner[1], corner[2]);
                failures++;
            }
            if (!near(centre, 0, 255, 0))
            {
                printf("centre pixel is %d,%d,%d (want the green triangle)\n",
                       centre[0], centre[1], centre[2]);
                failures++;
            }
        }

        GLenum err;
        while ((err = glGetError()) != GL_NO_ERROR)
        {
            if (glErrors++ < 5)
                printf("GL error 0x%X at frame %d\n", err, f);
        }

        if (!SDL_GL_SwapWindow(window))
        {
            printf("SDL_GL_SwapWindow: %s\n", SDL_GetError());
            failures++;
            break;
        }
        pump();
    }

    const double elapsed = (double) (SDL_GetTicksNS() - start) / 1e9;
    printf("%d frames in %.2f s: %.2f ms a frame (vsync on); framebuffer %dx%d -> %dx%d\n",
           frames, elapsed, elapsed * 1000.0 / frames, width0, height0, width1, height1);
    const SDL_DisplayMode* mode = SDL_GetCurrentDisplayMode(SDL_GetDisplayForWindow(window));
    const int hz = mode ? (int) (mode->refresh_rate + 0.5f) : 0;
    // Vsync on should hold the display's refresh. The layer is checked;
    // Apple GL is only reported, because it lets frames through faster.
    // macOS doesn't pace a window that is covered by others (frames go at
    // about 8 ms or faster), so a covered window is reported, not checked.
    const int visible = (([(__bridge NSWindow*) SDL_GetPointerProperty(SDL_GetWindowProperties(window),
                                                    SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, NULL) occlusionState]
          & NSWindowOcclusionStateVisible) != 0);
    if (hz > 0 && !visible)
        printf("vsync: display %d Hz: not checked, the window is covered\n", hz);
    else if (hz > 0)
    {
        const double period = 1000.0 / hz, ms = elapsed * 1000.0 / frames;
        const int held = ms > period * 0.85 && ms < period * 1.25;
        printf("vsync: display %d Hz (%.2f ms a refresh): %s\n", hz, period, held ? "held" : "not held");
        if (!held && strstr((const char*) glGetString(GL_RENDERER), "zink"))
            failures++;
    }

    // Uncapped: how fast frames go through without vsync, at the new size.
    SDL_GL_SetSwapInterval(0);
    const Uint64 t0 = SDL_GetTicksNS();
    const int uncapped = 120;
    for (int f = 0;  f < uncapped;  f++)
    {
        glClearColor(1.0f, 0.0f, 0.5f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        SDL_GL_SwapWindow(window);
        pump();
    }
    const double t1 = (double) (SDL_GetTicksNS() - t0) / 1e9;
    printf("uncapped: %d frames at %dx%d in %.2f s: %.2f ms a frame\n",
           uncapped, width1, height1, t1, t1 * 1000.0 / uncapped);
    fflush(stdout);

    // Hold a still frame (green triangle on orange, so a red/blue swap shows) for a screenshot.
    SDL_GL_SetSwapInterval(1);
    const char* shot = getenv("VXGL_TEST_SCREENSHOT");
    const Uint64 holdEnd = SDL_GetTicksNS() + (Uint64) (hold * 1e9);
    const Uint64 shotAt = SDL_GetTicksNS() + 1000000000ull;
    int shotTaken = 0;
    while (SDL_GetTicksNS() < holdEnd)
    {
        if (shot && *shot && !shotTaken && SDL_GetTicksNS() >= shotAt)
        {
            SDL_PropertiesID props = SDL_GetWindowProperties(window);
            NSWindow* nswindow = (__bridge NSWindow*) SDL_GetPointerProperty(
                props, SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, NULL);
            char cmd[2048];
            snprintf(cmd, sizeof(cmd), "/usr/sbin/screencapture -x -o -l%ld '%s'",
                     (long) [nswindow windowNumber], shot);
            printf("screenshot: %s (exit %d)\n", shot, system(cmd));
            shotTaken = 1;
        }
        glClearColor(1.0f, 0.5f, 0.0f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        SDL_GL_SwapWindow(window);
        pump();
    }

    if (width1 == width0 && height1 == height0)
    {
        printf("the framebuffer did not change size after SDL_SetWindowSize\n");
        failures++;
    }
    if (glErrors)
        failures++;

    SDL_GL_DestroyContext(context);
    SDL_DestroyWindow(window);
    SDL_GL_UnloadLibrary();
    SDL_Quit();
    printf("VXGL_SDL_TEST %s (%d failures, %d GL errors)\n",
           failures ? "FAILED" : "ok", failures, glErrors);
    return failures ? 1 : 0;
}
