import Foundation

/// A Java runtime archive to download: newest GA JRE for this Mac from Adoptium
/// (Temurin 11+) or, for Java 8 on Apple Silicon (no Temurin 8 for macOS
/// aarch64), Azul Zulu. Both APIs are queried at install time, so the launcher
/// always gets the current release; nothing is pinned in code.
public struct JavaPackage: Sendable, Equatable {
    public enum Vendor: String, Sendable { case temurin = "Temurin", zulu = "Zulu" }
    public let vendor: Vendor
    public let major: Int
    /// e.g. "jdk-25.0.5.1+2", "zulu8.98.0.201-ca-jre8.0.514"
    public let release: String
    public let url: URL
    public let sha256: String
    public let size: Int64?

    /// Folder name under `runtimes/`, e.g. "temurin-25-jre".
    public var directoryName: String { "\(vendor.rawValue.lowercased())-\(major)-jre" }
}

public enum JavaArch: String, Sendable {
    case arm64, x86_64
    public static var current: JavaArch {
        #if arch(arm64)
        .arm64
        #else
        .x86_64
        #endif
    }
    var adoptium: String { self == .arm64 ? "aarch64" : "x64" }
    var azul: String { self == .arm64 ? "arm64" : "x64" }
}

public enum JavaDownloadError: Error, Equatable, CustomStringConvertible {
    case notFound(major: Int)
    case badResponse(String)
    case checksum(expected: String, actual: String)
    case extract(String)

    public var description: String {
        switch self {
        case .notFound(let m): "No Java \(m) runtime is published for this Mac."
        case .badResponse(let m): "Unexpected response from \(m)."
        case .checksum(let e, let a): "The Java download is damaged (SHA-256 \(a.prefix(12))…, expected \(e.prefix(12))…)."
        case .extract(let m): "The Java archive could not be unpacked: \(m)"
        }
    }
}

public struct JavaDownloads: Sendable {
    let http: HTTPClient
    public init(http: HTTPClient = URLSessionHTTPClient()) { self.http = http }

    /// The Java feature versions the launcher installs (GameRuntime.bundledJava).
    public static let majors = [8, 17, 21, 25]

    public func latest(major: Int, arch: JavaArch = .current) async throws -> JavaPackage {
        major == 8 && arch == .arm64 ? try await zulu(major: major, arch: arch) : try await temurin(major: major, arch: arch)
    }

    func temurin(major: Int, arch: JavaArch) async throws -> JavaPackage {
        let url = URL(string: "https://api.adoptium.net/v3/assets/latest/\(major)/hotspot?architecture=\(arch.adoptium)&image_type=jre&os=mac&vendor=eclipse")!
        let r = try await http.send(Self.request(url))
        if r.status == 404 { throw JavaDownloadError.notFound(major: major) }
        guard r.status == 200, let list = try? JSONSerialization.jsonObject(with: r.data) as? [[String: Any]] else {
            throw JavaDownloadError.badResponse("Adoptium (HTTP \(r.status))")
        }
        // Prefer the .tar.gz package (the API also lists .pkg installers separately).
        for entry in list {
            guard let binary = entry["binary"] as? [String: Any],
                  let pkg = binary["package"] as? [String: Any],
                  let link = (pkg["link"] as? String).flatMap(URL.init(string:)),
                  link.lastPathComponent.hasSuffix(".tar.gz"),
                  let sum = pkg["checksum"] as? String,
                  let release = entry["release_name"] as? String
            else { continue }
            return JavaPackage(vendor: .temurin, major: major, release: release, url: link, sha256: sum.lowercased(),
                               size: (pkg["size"] as? NSNumber)?.int64Value)
        }
        throw JavaDownloadError.notFound(major: major)
    }

    func zulu(major: Int, arch: JavaArch) async throws -> JavaPackage {
        let q = "java_version=\(major)&os=macos&arch=\(arch.azul)&archive_type=tar.gz&java_package_type=jre&latest=true&release_status=ga&availability_types=CA&javafx_bundled=false&crac_supported=false"
        let list = URL(string: "https://api.azul.com/metadata/v1/zulu/packages/?\(q)")!
        let r = try await http.send(Self.request(list))
        guard r.status == 200, let items = try? JSONSerialization.jsonObject(with: r.data) as? [[String: Any]] else {
            throw JavaDownloadError.badResponse("Azul (HTTP \(r.status))")
        }
        // Several entries can carry `latest`; take the highest Java, then distro, version.
        func key(_ e: [String: Any], _ k: String) -> [Int] { (e[k] as? [NSNumber])?.map(\.intValue) ?? [] }
        guard let best = items.max(by: { a, b in
            (key(a, "java_version") + [-1] + key(a, "distro_version")).lexicographicallyPrecedes(key(b, "java_version") + [-1] + key(b, "distro_version"))
        }), let id = best["package_uuid"] as? String else { throw JavaDownloadError.notFound(major: major) }
        let detail = try await http.send(Self.request(URL(string: "https://api.azul.com/metadata/v1/zulu/packages/\(id)")!))
        guard detail.status == 200,
              let d = try? JSONSerialization.jsonObject(with: detail.data) as? [String: Any],
              let link = (d["download_url"] as? String).flatMap(URL.init(string:)),
              let sum = d["sha256_hash"] as? String
        else { throw JavaDownloadError.badResponse("Azul package \(id)") }
        let name = (d["name"] as? String ?? link.lastPathComponent).replacingOccurrences(of: "-macosx_\(arch.adoptium == "x64" ? "x64" : "aarch64").tar.gz", with: "")
        return JavaPackage(vendor: .zulu, major: major, release: name, url: link, sha256: sum.lowercased(),
                           size: (d["size"] as? NSNumber)?.int64Value)
    }

    static func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }
}

/// Downloads, verifies and unpacks a `JavaPackage` into `runtimes/<name>/`,
/// laid out so `RuntimeCatalog` finds it (`release`, `bin/java` at the top: the
/// archive's `Contents/Home` is moved up).
public struct JavaInstaller: Sendable {
    public let runtimesDir: URL
    let transport: HTTPTransport
    let log: Logger

    public init(runtimesDir: URL, transport: HTTPTransport = URLSessionTransport(), log: Logger = .shared) {
        self.runtimesDir = runtimesDir
        self.transport = transport
        self.log = log
    }

    @discardableResult
    public func install(_ pkg: JavaPackage, fileManager fm: FileManager = .default) async throws -> URL {
        let dest = runtimesDir.appendingPathComponent(pkg.directoryName, isDirectory: true)
        log.info("java", "Downloading \(pkg.vendor.rawValue) \(pkg.release) from \(pkg.url.host ?? "")")
        let (archive, status) = try await transport.download(from: pkg.url)
        defer { try? fm.removeItem(at: archive) }
        guard (200..<300).contains(status) else { throw DownloadError.httpStatus(status, pkg.url) }
        let actual = try FileHash.sha256(of: archive)
        guard actual == pkg.sha256 else { throw JavaDownloadError.checksum(expected: pkg.sha256, actual: actual) }

        try fm.createDirectory(at: runtimesDir, withIntermediateDirectories: true)
        let staging = runtimesDir.appendingPathComponent(".unpack-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        try Self.untar(archive, into: staging)
        guard let home = Self.findHome(in: staging, fileManager: fm) else {
            throw JavaDownloadError.extract("no `release` file with `bin/java` inside")
        }
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: home, to: dest)
        // Which package this came from, for updates and the About screen.
        try "\(pkg.vendor.rawValue) \(pkg.release)\n\(pkg.url.absoluteString)\nsha256 \(pkg.sha256)\n"
            .write(to: dest.appendingPathComponent("VOXELIUM-SOURCE.txt"), atomically: true, encoding: .utf8)
        log.info("java", "Installed Java \(pkg.major) at \(dest.path)")
        return dest
    }

    static func untar(_ archive: URL, into dir: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        p.arguments = ["-xzf", archive.path, "-C", dir.path]
        let err = Pipe()
        p.standardError = err
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw JavaDownloadError.extract(msg.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// The Java home inside an unpacked archive: the shallowest folder holding a
    /// `release` file and `bin/java` (`jdk-…-jre/Contents/Home`, or `zulu…/` whose
    /// top level links into `zulu-8.jre/Contents/Home`, so links are resolved).
    static func findHome(in dir: URL, fileManager fm: FileManager) -> URL? {
        guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: nil) else { return nil }
        var found: [URL] = []
        for case let url as URL in e where url.lastPathComponent == "release" {
            let home = url.deletingLastPathComponent().resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            let resolved = (try? fm.destinationOfSymbolicLink(atPath: url.path)) == nil
            if resolved, fm.isExecutableFile(atPath: home.appendingPathComponent("bin/java").path),
               fm.fileExists(atPath: home.path, isDirectory: &isDir), isDir.boolValue {
                found.append(home)
            }
        }
        return found.min { $0.pathComponents.count < $1.pathComponents.count }
    }
}
