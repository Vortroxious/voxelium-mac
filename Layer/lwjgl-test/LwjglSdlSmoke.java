// LWJGL 3.4 + SDL3 smoke test for the GL layer: opens an OpenGL window the way
// Minecraft 26.3 does (com.mojang.renderpearl.backend.opengl.GlBackend):
// SDL_GL_LoadLibrary(<LWJGL's GL library path>), the glGetError check, GL 3.3
// core forward-compatible attributes, SDL_CreateWindow(SDL_WINDOW_OPENGL),
// then GL capabilities. Uses the libraries named by -Dorg.lwjgl.sdl.libname and
// -Dorg.lwjgl.opengl.libname. Run by scripts/test-lwjgl.sh.
// Last line: VXGL_LWJGL_SDL_TEST ok|FAILED ...
import java.nio.IntBuffer;

import org.lwjgl.opengl.GL;
import org.lwjgl.opengl.GL11;
import org.lwjgl.opengl.GLCapabilities;
import org.lwjgl.sdl.SDLError;
import org.lwjgl.sdl.SDLEvents;
import org.lwjgl.sdl.SDLInit;
import org.lwjgl.sdl.SDLVersion;
import org.lwjgl.sdl.SDLVideo;
import org.lwjgl.sdl.SDL_Event;
import org.lwjgl.system.MemoryStack;

public final class LwjglSdlSmoke {
    private static void fail(String what) {
        System.out.println("VXGL_LWJGL_SDL_TEST FAILED " + what + ": " + SDLError.SDL_GetError());
        System.exit(1);
    }

    public static void main(String[] args) {
        int frames = args.length > 0 ? Integer.parseInt(args[0]) : 180;
        // 26.x looks for Vulkan devices before it opens its OpenGL window, which loads
        // LWJGL's Vulkan library (MoltenVK on macOS) into the process.
        if (Boolean.getBoolean("vxgl.test.vulkanProbe")) {
            // VK loads the library in its static initialiser (org.lwjgl.vulkan.libname).
            String vkPath = org.lwjgl.vulkan.VK.getFunctionProvider() instanceof org.lwjgl.system.SharedLibrary lib ? lib.getPath() : null;
            System.out.println("LWJGL's Vulkan library: " + vkPath);
        }
        if (!SDLInit.SDL_Init(SDLInit.SDL_INIT_VIDEO)) fail("SDL_Init");
        int v = SDLVersion.SDL_GetVersion();
        System.out.println("SDL " + (v / 1000000) + "." + (v / 1000 % 1000) + "." + (v % 1000)
                + " (" + SDLVersion.SDL_GetRevision() + "), video driver " + SDLVideo.SDL_GetCurrentVideoDriver());

        // GlBackend.loadLibrary()
        String glPath = GL.getFunctionProvider() instanceof org.lwjgl.system.SharedLibrary lib ? lib.getPath() : null;
        System.out.println("LWJGL's GL library: " + glPath);
        if (!SDLVideo.SDL_GL_LoadLibrary(glPath)) fail("SDL_GL_LoadLibrary");
        long mine = GL.getFunctionProvider().getFunctionAddress("glGetError");
        long sdls = SDLVideo.SDL_GL_GetProcAddress("glGetError");
        System.out.println("glGetError: LWJGL 0x" + Long.toHexString(mine) + ", SDL 0x" + Long.toHexString(sdls)
                + (mine == sdls ? " (same)" : " (MISMATCH: Minecraft refuses this)"));
        int failures = mine == sdls ? 0 : 1;

        // GlBackend.createWindow()
        SDLVideo.SDL_GL_SetAttribute(SDLVideo.SDL_GL_CONTEXT_MAJOR_VERSION, 3);
        SDLVideo.SDL_GL_SetAttribute(SDLVideo.SDL_GL_CONTEXT_MINOR_VERSION, 3);
        SDLVideo.SDL_GL_SetAttribute(SDLVideo.SDL_GL_CONTEXT_PROFILE_MASK, SDLVideo.SDL_GL_CONTEXT_PROFILE_CORE);
        SDLVideo.SDL_GL_SetAttribute(SDLVideo.SDL_GL_CONTEXT_FLAGS, SDLVideo.SDL_GL_CONTEXT_FORWARD_COMPATIBLE_FLAG);
        SDLVideo.SDL_GL_SetAttribute(SDLVideo.SDL_GL_FRAMEBUFFER_SRGB_CAPABLE, 1);
        long window = SDLVideo.SDL_CreateWindow("vxgl-lwjgl-sdl-test", 854, 480, SDLVideo.SDL_WINDOW_OPENGL);
        if (window == 0) fail("SDL_CreateWindow");
        long context = SDLVideo.SDL_GL_CreateContext(window);
        if (context == 0) fail("SDL_GL_CreateContext");
        SDLVideo.SDL_GL_MakeCurrent(window, context);
        SDLVideo.SDL_GL_SetSwapInterval(1);
        GLCapabilities caps = GL.createCapabilities();
        System.out.println("GL_VERSION: " + GL11.glGetString(GL11.GL_VERSION));
        System.out.println("GL_RENDERER: " + GL11.glGetString(GL11.GL_RENDERER));
        System.out.println("OpenGL 4.3 (compute, SSBO): " + caps.OpenGL43 + ", 4.6: " + caps.OpenGL46);

        int errors = 0;
        long t0 = System.nanoTime();
        try (MemoryStack stack = MemoryStack.stackPush()) {
            SDL_Event event = SDL_Event.malloc(stack);
            IntBuffer w = stack.mallocInt(1), h = stack.mallocInt(1);
            for (int f = 0; f < frames; f++) {
                if (f == frames / 2) SDLVideo.SDL_SetWindowSize(window, 1280, 720);
                SDLVideo.SDL_GetWindowSizeInPixels(window, w, h);
                GL11.glViewport(0, 0, w.get(0), h.get(0));
                GL11.glClearColor(0.2f, 0.5f + 0.5f * f / frames, 0.3f, 1f);
                GL11.glClear(GL11.GL_COLOR_BUFFER_BIT);
                while (GL11.glGetError() != GL11.GL_NO_ERROR) errors++;
                if (!SDLVideo.SDL_GL_SwapWindow(window)) fail("SDL_GL_SwapWindow");
                SDLEvents.SDL_PumpEvents();
                while (SDLEvents.SDL_PollEvent(event)) { }
            }
            System.out.println("window in pixels: " + w.get(0) + "x" + h.get(0));
        }
        double ms = (System.nanoTime() - t0) / 1e6 / frames;
        System.out.printf("%d frames: %.2f ms a frame (vsync on)%n", frames, ms);

        SDLVideo.SDL_GL_DestroyContext(context);
        SDLVideo.SDL_DestroyWindow(window);
        SDLVideo.SDL_GL_UnloadLibrary();
        SDLInit.SDL_Quit();
        if (errors > 0) failures++;
        if (!caps.OpenGL32) failures++;
        System.out.println("VXGL_LWJGL_SDL_TEST " + (failures == 0 ? "ok" : "FAILED") + " (" + errors + " GL errors)");
        System.exit(failures == 0 ? 0 : 1);
    }
}
