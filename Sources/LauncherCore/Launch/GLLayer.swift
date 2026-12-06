import Foundation

/// Where Voxelium's GL layer lives: the patched GLFW (`scripts/build-glfw.sh`) and SDL3
/// (`scripts/build-sdl3.sh`), and Mesa's Zink, EGL, libGL and KosmicKrisp
/// (`scripts/build-mesa.sh`), side by side.
/// In the app that is `Contents/Frameworks/vxgl`; while developing, `VXGL_LAYER_DIR`
/// (set by `scripts/vxl.sh` and `scripts/run-app.sh` to `build/vxgl`).
public struct GLLayer: Sendable, Equatable {
    public let directory: URL

    /// What every layer has. The Vulkan drivers are per backend (`supports`): an Intel build
    /// has MoltenVK only, since KosmicKrisp needs Apple silicon.
    public static let files = ["libglfw.dylib", "libSDL3.dylib", "libEGL_mesa.dylib", "libGL_mesa.dylib"]

    /// Whether this process runs as arm64. Under Rosetta, or on an Intel Mac, it doesn't,
    /// and the arm64-only KosmicKrisp can't load.
    public static var processIsAppleSilicon: Bool {
        #if arch(arm64)
        true
        #else
        false
        #endif
    }

    /// nil unless every library of the layer is in `directory`.
    public init?(directory: URL, fileManager: FileManager = .default) {
        guard Self.files.allSatisfy({ fileManager.fileExists(atPath: directory.appendingPathComponent($0).path) }) else { return nil }
        self.directory = directory
    }

    /// `VXGL_LAYER_DIR` when set, otherwise the app bundle's `Frameworks/vxgl`.
    public static func locate(environment: [String: String] = ProcessInfo.processInfo.environment,
                              bundle: Bundle = .main) -> GLLayer? {
        if let dir = environment["VXGL_LAYER_DIR"], !dir.isEmpty {
            return GLLayer(directory: URL(fileURLWithPath: dir, isDirectory: true))
        }
        if let frameworks = bundle.privateFrameworksURL {
            return GLLayer(directory: frameworks.appendingPathComponent("vxgl", isDirectory: true))
        }
        return nil
    }

    func path(_ file: String) -> String { directory.appendingPathComponent(file).path }

    /// Whether this layer can run `backend`: its Vulkan driver is there and, for KosmicKrisp
    /// (backend B), the process is arm64.
    public func supports(_ backend: GLBackend, fileManager: FileManager = .default,
                         appleSilicon: Bool = GLLayer.processIsAppleSilicon) -> Bool {
        guard let driver = backend.vulkanDriver else { return true }
        if backend == .zinkKosmicKrisp && !appleSilicon { return false }
        return fileManager.fileExists(atPath: path(driver))
    }
}

/// How the game draws (PLAN.md §4).
public enum GLBackend: String, Sendable, CaseIterable, Codable {
    /// Apple's own OpenGL 4.1 on Metal, through Mojang's LWJGL natives (backend A).
    case appleGL = "apple-gl"
    /// VXGL: OpenGL 4.6 from Mesa Zink on KosmicKrisp (Vulkan on Metal), in a window
    /// of the patched GLFW (up to 1.21.x) or SDL3 (26.x) (backend B).
    case zinkKosmicKrisp = "zink-kosmickrisp"
    /// VXGL on MoltenVK instead of KosmicKrisp (backend C): the layer's route on Intel Macs
    /// (and under Rosetta), and a cross-check. No geometry shaders (MoltenVK has none).
    case zinkMoltenVK = "zink-moltenvk"

    public var displayName: String {
        switch self {
        case .appleGL: "Apple OpenGL 4.1"
        case .zinkKosmicKrisp: "Voxelium GL layer: OpenGL 4.6 (Zink on Metal)"
        case .zinkMoltenVK: "Voxelium GL layer on MoltenVK: OpenGL 4.6 (Zink)"
        }
    }

    public var shortName: String {
        switch self {
        case .appleGL: "Apple OpenGL 4.1"
        case .zinkKosmicKrisp: "OpenGL 4.6 (Zink)"
        case .zinkMoltenVK: "OpenGL 4.6 (Zink, MoltenVK)"
        }
    }

    public var needsLayer: Bool { self != .appleGL }

    /// The Vulkan driver Zink runs on, a file of the layer.
    public var vulkanDriver: String? {
        switch self {
        case .appleGL: nil
        case .zinkKosmicKrisp: "libvulkan_kosmickrisp.dylib"
        case .zinkMoltenVK: "libMoltenVK.dylib"
        }
    }

    /// Game arguments this backend adds for `version`. Minecraft 26.x can draw with
    /// Vulkan or OpenGL; the layer is OpenGL, so it is asked for explicitly
    /// (`--graphicsBackend` overrides options.txt, read from client.jar e877b6a0).
    public func gameArguments(for version: VersionInfo) -> [String] {
        guard needsLayer, GameWindowLibrary(version) == .sdl3 else { return [] }
        return ["--graphicsBackend", "opengl"]
    }

    /// The JVM arguments and environment that select this backend.
    /// `shaderCache` is Mesa's shader cache folder for this backend.
    public func configuration(layer: GLLayer?, shaderCache: URL) throws -> (jvm: [String], environment: [String: String]) {
        switch self {
        case .appleGL:
            return ([], [:])
        case .zinkKosmicKrisp, .zinkMoltenVK:
            guard let layer, layer.supports(self) else { throw GameLauncherError.layerMissing }
            return ([
                // LWJGL loads these instead of Mojang's GLFW or SDL3 and Apple's OpenGL.
                "-Dorg.lwjgl.glfw.libname=\(layer.path("libglfw.dylib"))",
                "-Dorg.lwjgl.sdl.libname=\(layer.path("libSDL3.dylib"))",
                "-Dorg.lwjgl.opengl.libname=\(layer.path("libGL_mesa.dylib"))",
            ] + (self == .zinkMoltenVK ? [
                // 26.x looks for Vulkan devices at start-up with LWJGL's own MoltenVK;
                // Zink then loads ours, and two copies of MoltenVK's Objective-C classes
                // in one process "may cause spurious casting failures and mysterious
                // crashes". Same path, so dyld loads one copy (docs/KNOWN_ISSUES.md).
                "-Dorg.lwjgl.vulkan.libname=\(layer.path("libMoltenVK.dylib"))",
            ] : []), [
                // The patched GLFW and SDL3 make their contexts with Mesa's surfaceless EGL…
                "VXGL_EGL_LIBRARY": layer.path("libEGL_mesa.dylib"),
                // …which runs Zink on KosmicKrisp or MoltenVK.
                "MESA_LOADER_DRIVER_OVERRIDE": "zink",
                "GALLIUM_DRIVER": "zink",
                "ZINK_VULKAN_LIBRARY": layer.path(vulkanDriver ?? ""),
                // KosmicKrisp has no transform feedback, without which Zink stops at
                // GL 2.1 (docs/ENGINEERING_LOG.md, M0).
                "MESA_GL_VERSION_OVERRIDE": "4.6",
                "MESA_GLSL_VERSION_OVERRIDE": "460",
                // One cache folder per backend (a shared one crashed Mesa on iOS).
                "MESA_SHADER_CACHE_DIR": shaderCache.path,
                "LIBGL_ALWAYS_SOFTWARE": "0",
            ].merging(self == .zinkMoltenVK ? [
                // MoltenVK logs every device and pipeline at info level; errors only.
                "MVK_CONFIG_LOG_LEVEL": "1",
                // Zink's image-view swizzles (R8G8, alpha and luminance formats);
                // upstream Zink sets this through MoltenVK's private API.
                "MVK_CONFIG_FULL_IMAGE_VIEW_SWIZZLE": "1",
            ] : [:]) { a, _ in a })
        }
    }
}

/// The library a Minecraft version opens its window with, from its LWJGL modules.
public enum GameWindowLibrary: Sendable, Equatable {
    /// GLFW (LWJGL 3, Minecraft 1.13 to 1.21.x).
    case glfw
    /// SDL3 (LWJGL 3.4, Minecraft 26.x).
    case sdl3
    /// Neither: LWJGL 2 (Minecraft up to 1.12.2), which the layer does not reach.
    case other

    public init(_ version: VersionInfo) {
        let names = version.libraries.map(\.name)
        if names.contains(where: { $0.hasPrefix("org.lwjgl:lwjgl-sdl:") }) {
            self = .sdl3
        } else if names.contains(where: { $0.hasPrefix("org.lwjgl:lwjgl-glfw:") }) {
            self = .glfw
        } else {
            self = .other
        }
    }
}
