import Foundation
import Testing
@testable import LauncherCore

@Suite struct GLBackendTests {
    private func fakeLayer(_ dir: TempDir, files: [String] = GLLayer.files) throws -> URL {
        let url = dir.url.appendingPathComponent("vxgl", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for f in files { try Data().write(to: url.appendingPathComponent(f)) }
        return url
    }

    @Test func layerNeedsEveryLibrary() throws {
        let dir = try TempDir()
        let full = try fakeLayer(dir)
        #expect(GLLayer(directory: full) != nil)
        let partial = try TempDir()
        #expect(GLLayer(directory: try fakeLayer(partial, files: ["libglfw.dylib", "libEGL_mesa.dylib"])) == nil)
    }

    @Test func layerFromEnvironmentFirst() throws {
        let dir = try TempDir()
        let url = try fakeLayer(dir)
        #expect(GLLayer.locate(environment: ["VXGL_LAYER_DIR": url.path])?.directory.path == url.path)
        #expect(GLLayer.locate(environment: ["VXGL_LAYER_DIR": dir.url.appendingPathComponent("missing").path]) == nil)
    }

    @Test func appleGLAddsNothing() throws {
        let c = try GLBackend.appleGL.configuration(layer: nil, shaderCache: URL(fileURLWithPath: "/tmp/c"))
        #expect(c.jvm.isEmpty && c.environment.isEmpty)
    }

    @Test func zinkPointsLWJGLAndMesaAtTheLayer() throws {
        let dir = try TempDir()
        let layer = try #require(GLLayer(directory: try fakeLayer(dir)))
        let cache = URL(fileURLWithPath: "/data/cache/mesa-shader-cache/zink-kosmickrisp")
        let c = try GLBackend.zinkKosmicKrisp.configuration(layer: layer, shaderCache: cache)
        let d = layer.directory.path
        #expect(c.jvm == ["-Dorg.lwjgl.glfw.libname=\(d)/libglfw.dylib", "-Dorg.lwjgl.sdl.libname=\(d)/libSDL3.dylib",
                          "-Dorg.lwjgl.opengl.libname=\(d)/libGL_mesa.dylib"])
        #expect(c.environment["VXGL_EGL_LIBRARY"] == "\(d)/libEGL_mesa.dylib")
        #expect(c.environment["ZINK_VULKAN_LIBRARY"] == "\(d)/libvulkan_kosmickrisp.dylib")
        #expect(c.environment["GALLIUM_DRIVER"] == "zink" && c.environment["MESA_LOADER_DRIVER_OVERRIDE"] == "zink")
        #expect(c.environment["MESA_GL_VERSION_OVERRIDE"] == "4.6" && c.environment["MESA_GLSL_VERSION_OVERRIDE"] == "460")
        #expect(c.environment["MESA_SHADER_CACHE_DIR"] == cache.path)
    }

    @Test func moltenVKIsAnOptionalPartOfTheLayer() throws {
        let dir = try TempDir()
        let layer = try #require(GLLayer(directory: try fakeLayer(dir)))
        #expect(layer.supports(.zinkKosmicKrisp) && layer.supports(.appleGL))
        #expect(!layer.supports(.zinkMoltenVK))
        #expect(throws: GameLauncherError.layerMissing) {
            try GLBackend.zinkMoltenVK.configuration(layer: layer, shaderCache: dir.url)
        }
        try Data().write(to: layer.directory.appendingPathComponent("libMoltenVK.dylib"))
        let c = try GLBackend.zinkMoltenVK.configuration(layer: layer, shaderCache: dir.url)
        #expect(c.environment["ZINK_VULKAN_LIBRARY"] == "\(layer.directory.path)/libMoltenVK.dylib")
        #expect(c.environment["MVK_CONFIG_LOG_LEVEL"] == "1")
        #expect(c.environment["MVK_CONFIG_FULL_IMAGE_VIEW_SWIZZLE"] == "1")
        // One MoltenVK in the process: LWJGL's Vulkan (26.x's device probe) loads ours too.
        #expect(c.jvm == (try GLBackend.zinkKosmicKrisp.configuration(layer: layer, shaderCache: dir.url)).jvm
                + ["-Dorg.lwjgl.vulkan.libname=\(layer.directory.path)/libMoltenVK.dylib"])
        #expect(try GLBackend.zinkKosmicKrisp.configuration(layer: layer, shaderCache: dir.url).environment["MVK_CONFIG_LOG_LEVEL"] == nil)
    }

    @Test func zinkWithoutLayerFails() {
        #expect(throws: GameLauncherError.layerMissing) {
            try GLBackend.zinkKosmicKrisp.configuration(layer: nil, shaderCache: URL(fileURLWithPath: "/tmp/c"))
        }
    }

    @Test func layerRunsGLFWAndSDL3Versions() throws {
        // 1.20.1 opens its window with GLFW; 26.3 with SDL3.
        let glfw = try VersionInfo.decode(Fixture.data("1.20.1"))
        let sdl = try VersionInfo.decode(Fixture.data("26.3"))
        #expect(GameWindowLibrary(glfw) == .glfw)
        #expect(GameWindowLibrary(sdl) == .sdl3)
        try GameLauncher.check(backend: .zinkKosmicKrisp, for: glfw)
        try GameLauncher.check(backend: .zinkKosmicKrisp, for: sdl)
        try GameLauncher.check(backend: .appleGL, for: sdl)
        // 26.x is asked for OpenGL on the layer; GLFW versions and Apple GL get nothing.
        #expect(GLBackend.zinkKosmicKrisp.gameArguments(for: sdl) == ["--graphicsBackend", "opengl"])
        #expect(GLBackend.zinkKosmicKrisp.gameArguments(for: glfw).isEmpty)
        #expect(GLBackend.appleGL.gameArguments(for: sdl).isEmpty)
    }

    @Test func layerRefusesLWJGL2Versions() throws {
        let old = try VersionInfo.decode(Fixture.data("1.12.2"))
        #expect(GameWindowLibrary(old) == .other)
        #expect(throws: GameLauncherError.backendNeedsLWJGL3(backend: .zinkKosmicKrisp, version: "1.12.2")) {
            try GameLauncher.check(backend: .zinkKosmicKrisp, for: old)
        }
    }

    @Test func commandCarriesTheBackend() throws {
        let dir = try TempDir()
        let layer = try #require(GLLayer(directory: try fakeLayer(dir)))
        let c = try GLBackend.zinkKosmicKrisp.configuration(layer: layer, shaderCache: dir.url)
        let plan = LaunchPlan(mainClass: "net.minecraft.client.main.Main", classpath: [], jvmArguments: ["-XstartOnFirstThread"],
                              gameArguments: [], requiredJavaMajor: 21, missingFiles: [])
        let java = JavaRuntime(name: "t", home: URL(fileURLWithPath: "/j"), javaVersion: "21", majorVersion: 21, osName: nil, osArch: nil, libjvm: nil)
        let cmd = try GameCommandBuilder.command(plan: plan, java: java, gameDirectory: dir.url, maxMemoryMB: 4096,
                                                 backendJVM: c.jvm, backendEnvironment: c.environment,
                                                 backendGameArguments: ["--graphicsBackend", "opengl"], baseEnvironment: [:])
        let mainIndex = try #require(cmd.arguments.firstIndex(of: plan.mainClass))
        let glfwIndex = try #require(cmd.arguments.firstIndex(of: c.jvm[0]))
        #expect(glfwIndex < mainIndex)
        #expect(Array(cmd.arguments.suffix(2)) == ["--graphicsBackend", "opengl"])
        #expect(cmd.environment["VXGL_EGL_LIBRARY"] == c.environment["VXGL_EGL_LIBRARY"])
    }

    @Test func settingsKeepTheBackendAndTolerateUnknownOnes() throws {
        var s = LauncherSettings()
        #expect(s.glBackend == .appleGL)
        s.glBackend = .zinkKosmicKrisp
        let back = try JSONDecoder().decode(LauncherSettings.self, from: JSONEncoder().encode(s))
        #expect(back.glBackend == .zinkKosmicKrisp)
        let future = Data(#"{"playerName":"P","glBackend":"something-new"}"#.utf8)
        #expect(try JSONDecoder().decode(LauncherSettings.self, from: future).glBackend == .appleGL)
    }
}
