// LWJGL smoke test for the GL layer: opens a window through LWJGL's GLFW
// binding and makes GL capabilities the way Minecraft 1.21.x does, using the
// libraries named by -Dorg.lwjgl.glfw.libname and -Dorg.lwjgl.opengl.libname.
// Run by scripts/test-lwjgl.sh. Last line: VXGL_LWJGL_TEST ok|FAILED ...
import org.lwjgl.glfw.GLFW;
import org.lwjgl.glfw.GLFWErrorCallback;
import org.lwjgl.opengl.GL;
import org.lwjgl.opengl.GL11;
import org.lwjgl.opengl.GLCapabilities;

public final class LwjglSmoke {
    public static void main(String[] args) {
        int frames = args.length > 0 ? Integer.parseInt(args[0]) : 180;
        GLFWErrorCallback.createPrint(System.err).set();
        if (!GLFW.glfwInit()) { System.out.println("VXGL_LWJGL_TEST FAILED glfwInit"); System.exit(1); }
        System.out.println("GLFW " + GLFW.glfwGetVersionString());
        GLFW.glfwDefaultWindowHints();
        GLFW.glfwWindowHint(GLFW.GLFW_CLIENT_API, GLFW.GLFW_OPENGL_API);
        GLFW.glfwWindowHint(GLFW.GLFW_CONTEXT_CREATION_API, GLFW.GLFW_NATIVE_CONTEXT_API);
        GLFW.glfwWindowHint(GLFW.GLFW_CONTEXT_VERSION_MAJOR, 3);
        GLFW.glfwWindowHint(GLFW.GLFW_CONTEXT_VERSION_MINOR, 2);
        GLFW.glfwWindowHint(GLFW.GLFW_OPENGL_PROFILE, GLFW.GLFW_OPENGL_CORE_PROFILE);
        GLFW.glfwWindowHint(GLFW.GLFW_OPENGL_FORWARD_COMPAT, GLFW.GLFW_TRUE);
        long window = GLFW.glfwCreateWindow(854, 480, "vxgl-lwjgl-test", 0, 0);
        if (window == 0) { System.out.println("VXGL_LWJGL_TEST FAILED glfwCreateWindow"); System.exit(1); }
        GLFW.glfwMakeContextCurrent(window);
        GLFW.glfwSwapInterval(1);
        GLCapabilities caps = GL.createCapabilities();
        System.out.println("GL_VERSION: " + GL11.glGetString(GL11.GL_VERSION));
        System.out.println("GL_RENDERER: " + GL11.glGetString(GL11.GL_RENDERER));
        System.out.println("OpenGL 4.3 (compute, SSBO): " + caps.OpenGL43 + ", 4.6: " + caps.OpenGL46);
        int errors = 0;
        long t0 = System.nanoTime();
        for (int f = 0; f < frames && !GLFW.glfwWindowShouldClose(window); f++) {
            GL11.glClearColor(0.2f, 0.5f + 0.5f * f / frames, 0.3f, 1f);
            GL11.glClear(GL11.GL_COLOR_BUFFER_BIT);
            while (GL11.glGetError() != GL11.GL_NO_ERROR) errors++;
            GLFW.glfwSwapBuffers(window);
            GLFW.glfwPollEvents();
        }
        double ms = (System.nanoTime() - t0) / 1e6 / frames;
        System.out.printf("%d frames, %.2f ms a frame (vsync on), %d GL errors%n", frames, ms, errors);
        GLFW.glfwDestroyWindow(window);
        GLFW.glfwTerminate();
        System.out.println("VXGL_LWJGL_TEST " + (errors == 0 ? "ok" : "FAILED"));
        System.exit(errors == 0 ? 0 : 1);
    }
}
