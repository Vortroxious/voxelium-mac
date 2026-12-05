// vxgl-glfw-test: opens a window through build/glfw/libglfw.dylib the way
// Minecraft does (GL 3.2 core, forward compatible), draws, resizes, and checks
// the default framebuffer. With VXGL_EGL_LIBRARY set this exercises the VXGL
// path (Mesa surfaceless EGL + Zink, presented through Metal); without it,
// stock GLFW on Apple's GL.
//
// GL functions come from VXGL_GL_LIBRARY by dlsym when it is set (as LWJGL
// does with -Dorg.lwjgl.opengl.libname), otherwise from glfwGetProcAddress.
//
// Usage: vxgl-glfw-test [--frames N] [--hold SECONDS]
// Last line: VXGL_GLFW_TEST ok|FAILED ...

#define GLFW_INCLUDE_NONE
#define GLFW_EXPOSE_NATIVE_COCOA
#include <GLFW/glfw3.h>
#include <GLFW/glfw3native.h>
#define GLAD_GL_IMPLEMENTATION
#include <glad/gl.h>

#import <Cocoa/Cocoa.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void* glLibrary;
static GLADapiproc loadProc(const char* name)
{
    if (glLibrary)
        return (GLADapiproc) dlsym(glLibrary, name);
    return (GLADapiproc) glfwGetProcAddress(name);
}

static void onError(int code, const char* text)
{
    fprintf(stderr, "GLFW error 0x%X: %s\n", code, text);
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

// Reads one pixel of the default framebuffer.
static void readPixel(int x, int y, unsigned char out[4])
{
    glBindFramebuffer(GL_READ_FRAMEBUFFER, 0);
    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, out);
}

static int near(const unsigned char* p, int r, int g, int b)
{
    return abs(p[0] - r) < 8 && abs(p[1] - g) < 8 && abs(p[2] - b) < 8;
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
    if (glPath && *glPath)
    {
        glLibrary = dlopen(glPath, RTLD_NOW | RTLD_LOCAL);
        if (!glLibrary)
        {
            printf("VXGL_GLFW_TEST FAILED dlopen %s: %s\n", glPath, dlerror());
            return 1;
        }
    }

    glfwSetErrorCallback(onError);
    if (!glfwInit())
    {
        printf("VXGL_GLFW_TEST FAILED glfwInit\n");
        return 1;
    }

    glfwWindowHint(GLFW_CONTEXT_VERSION_MAJOR, 3);
    glfwWindowHint(GLFW_CONTEXT_VERSION_MINOR, 2);
    glfwWindowHint(GLFW_OPENGL_PROFILE, GLFW_OPENGL_CORE_PROFILE);
    glfwWindowHint(GLFW_OPENGL_FORWARD_COMPAT, GLFW_TRUE);
    GLFWwindow* window = glfwCreateWindow(854, 480, "vxgl-glfw-test", NULL, NULL);
    if (!window)
    {
        printf("VXGL_GLFW_TEST FAILED glfwCreateWindow\n");
        return 1;
    }
    glfwMakeContextCurrent(window);
    glfwSwapInterval(1);
    if (!gladLoadGL(loadProc))
    {
        printf("VXGL_GLFW_TEST FAILED loading GL\n");
        return 1;
    }

    int api = glfwGetWindowAttrib(window, GLFW_CONTEXT_CREATION_API);
    printf("GLFW %s\n", glfwGetVersionString());
    printf("context API: %s\n", api == GLFW_EGL_CONTEXT_API ? "EGL" :
                                api == GLFW_NATIVE_CONTEXT_API ? "native (NSGL)" : "other");
    printf("GL_VERSION: %s\n", glGetString(GL_VERSION));
    printf("GL_RENDERER: %s\n", glGetString(GL_RENDERER));
    printf("window number: %ld\n", (long) [glfwGetCocoaWindow(window) windowNumber]);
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

    int failures = 0, glErrors = 0;
    int width0 = 0, height0 = 0, width1 = 0, height1 = 0;
    glfwGetFramebufferSize(window, &width0, &height0);
    double start = glfwGetTime(), resizeAt = 0;

    for (int f = 0;  f < frames && !glfwWindowShouldClose(window);  f++)
    {
        if (f == frames / 2)
        {
            glfwSetWindowSize(window, 1280, 720);
            resizeAt = glfwGetTime();
        }

        int w, h;
        glfwGetFramebufferSize(window, &w, &h);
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

        glfwSwapBuffers(window);
        glfwPollEvents();
    }

    const double elapsed = glfwGetTime() - start;
    printf("%d frames in %.2f s: %.2f ms a frame (vsync on); framebuffer %dx%d -> %dx%d\n",
           frames, elapsed, elapsed * 1000.0 / frames, width0, height0, width1, height1);
    (void) resizeAt;
    const GLFWvidmode* mode = glfwGetVideoMode(glfwGetPrimaryMonitor());
    const int hz = mode ? mode->refreshRate : 0;
    // Vsync on should hold the display's refresh. The layer is checked;
    // Apple GL is only reported, because it lets frames through faster.
    // macOS doesn't pace a window that is covered by others (frames go at
    // about 8 ms or faster), so a covered window is reported, not checked.
    const int visible = (([(NSWindow*) glfwGetCocoaWindow(window) occlusionState] & NSWindowOcclusionStateVisible) != 0);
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
    glfwSwapInterval(0);
    const double t0 = glfwGetTime();
    const int uncapped = 120;
    for (int f = 0;  f < uncapped;  f++)
    {
        glClearColor(1.0f, 0.0f, 0.5f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        glfwSwapBuffers(window);
        glfwPollEvents();
    }
    const double t1 = glfwGetTime() - t0;
    printf("uncapped: %d frames at %dx%d in %.2f s: %.2f ms a frame\n",
           uncapped, width1, height1, t1, t1 * 1000.0 / uncapped);
    fflush(stdout);

    // Hold a still frame (green triangle on orange, so a red/blue swap shows) for a screenshot.
    glfwSwapInterval(1);
    // VXGL_TEST_SCREENSHOT=path: capture the window (screencapture -l) after a second.
    const char* shot = getenv("VXGL_TEST_SCREENSHOT");
    const double holdEnd = glfwGetTime() + hold, shotAt = glfwGetTime() + 1.0;
    int shotTaken = 0;
    while (glfwGetTime() < holdEnd && !glfwWindowShouldClose(window))
    {
        if (shot && *shot && !shotTaken && glfwGetTime() >= shotAt)
        {
            char cmd[2048];
            snprintf(cmd, sizeof(cmd), "/usr/sbin/screencapture -x -o -l%ld '%s'",
                     (long) [glfwGetCocoaWindow(window) windowNumber], shot);
            printf("screenshot: %s (exit %d)\n", shot, system(cmd));
            shotTaken = 1;
        }

        glClearColor(1.0f, 0.5f, 0.0f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        glfwSwapBuffers(window);
        glfwPollEvents();
    }

    if (width1 == width0 && height1 == height0)
    {
        printf("the framebuffer did not change size after glfwSetWindowSize\n");
        failures++;
    }
    if (glErrors)
        failures++;

    glfwDestroyWindow(window);
    glfwTerminate();
    printf("VXGL_GLFW_TEST %s (%d failures, %d GL errors)\n",
           failures ? "FAILED" : "ok", failures, glErrors);
    return failures ? 1 : 0;
}
