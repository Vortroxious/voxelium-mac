import Foundation

/// Where Voxelium's GL layer lives: the patched GLFW (`scripts/build-glfw.sh`) and
/// Mesa's Zink, EGL, libGL and KosmicKrisp (`scripts/build-mesa.sh`), side by side.
/// In the app that is `Contents/Frameworks/vxgl`; while developing, `VXGL_LAYER_DIR`
/// (set by `scripts/vxl.sh` and `scripts/run-app.sh` to `build/vxgl`).
public struct GLLayer: Sendable, Equatable {
    public let directory: URL

    public static let files = ["libglfw.dylib", "libEGL_mesa.dylib", "libGL_mesa.dylib", "libvulkan_kosmickrisp.dylib"]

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
}

/// How the game draws (PLAN.md §4).
public enum GLBackend: String, Sendable, CaseIterable, Codable {
    /// Apple's own OpenGL 4.1 on Metal, through Mojang's LWJGL natives (backend A).
    case appleGL = "apple-gl"
    /// VXGL: OpenGL 4.6 from Mesa Zink on KosmicKrisp (Vulkan on Metal), in a window
    /// of the patched GLFW (backend B).
    case zinkKosmicKrisp = "zink-kosmickrisp"

    public var displayName: String {
        switch self {
        case .appleGL: "Apple OpenGL 4.1"
        case .zinkKosmicKrisp: "Voxelium GL layer: OpenGL 4.6 (Zink on Metal)"
        }
    }

    public var shortName: String {
        switch self {
        case .appleGL: "Apple OpenGL 4.1"
        case .zinkKosmicKrisp: "OpenGL 4.6 (Zink)"
        }
    }

    public var needsLayer: Bool { self != .appleGL }

    /// The JVM arguments and environment that select this backend.
    /// `shaderCache` is Mesa's shader cache folder for this backend.
    public func configuration(layer: GLLayer?, shaderCache: URL) throws -> (jvm: [String], environment: [String: String]) {
        switch self {
        case .appleGL:
            return ([], [:])
        case .zinkKosmicKrisp:
            guard let layer else { throw GameLauncherError.layerMissing }
            return ([
                // LWJGL loads these instead of Mojang's GLFW and Apple's OpenGL.
                "-Dorg.lwjgl.glfw.libname=\(layer.path("libglfw.dylib"))",
                "-Dorg.lwjgl.opengl.libname=\(layer.path("libGL_mesa.dylib"))",
            ], [
                // The patched GLFW makes its contexts with Mesa's surfaceless EGL…
                "VXGL_EGL_LIBRARY": layer.path("libEGL_mesa.dylib"),
                // …which runs Zink on KosmicKrisp.
                "MESA_LOADER_DRIVER_OVERRIDE": "zink",
                "GALLIUM_DRIVER": "zink",
                "ZINK_VULKAN_LIBRARY": layer.path("libvulkan_kosmickrisp.dylib"),
                // KosmicKrisp has no transform feedback, without which Zink stops at
                // GL 2.1 (docs/ENGINEERING_LOG.md, M0).
                "MESA_GL_VERSION_OVERRIDE": "4.6",
                "MESA_GLSL_VERSION_OVERRIDE": "460",
                // One cache folder per backend (a shared one crashed Mesa on iOS).
                "MESA_SHADER_CACHE_DIR": shaderCache.path,
                "LIBGL_ALWAYS_SOFTWARE": "0",
            ])
        }
    }
}
