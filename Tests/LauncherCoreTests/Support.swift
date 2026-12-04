// From Voxelium for iOS (zalithios 218ba52, Tests/VoxeliumCoreTests/Support.swift), GPL-3.0.
import Foundation
import Testing
@testable import LauncherCore

enum Fixture {
    static func data(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }
}


/// A fresh temp directory per test, removed on deinit.
final class TempDir {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("zl-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    var paths: AppPaths { AppPaths(root: url) }
}

/// Scripted transport: each URL gets a queue of responses, consumed in order.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    enum Response {
        case ok(Data)
        case status(Int, Data = Data())
        case fail(URLError.Code)
    }

    private let lock = NSLock()
    private var queues: [URL: [Response]] = [:]
    private(set) var requests: [URL] = []

    func enqueue(_ url: URL, _ responses: Response...) {
        lock.withLock { queues[url, default: []].append(contentsOf: responses) }
    }

    func requestCount(_ url: URL) -> Int { lock.withLock { requests.filter { $0 == url }.count } }

    func download(from url: URL) async throws -> (file: URL, statusCode: Int) {
        let response: Response = lock.withLock {
            requests.append(url)
            guard var q = queues[url], !q.isEmpty else { return .status(404) }
            let r = q.removeFirst()
            // Keep the last response sticky so retries past the script repeat it.
            queues[url] = q.isEmpty ? [r] : q
            return r
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("zl-mock-\(UUID().uuidString)")
        switch response {
        case .ok(let d):
            try d.write(to: tmp)
            return (tmp, 200)
        case .status(let code, let d):
            try d.write(to: tmp)
            return (tmp, code)
        case .fail(let code):
            throw URLError(code)
        }
    }
}

/// A stored (uncompressed) zip with arbitrary entry names, for paths `zip` won't write.
func storedZip(_ entries: [(String, Data)], to out: URL) throws -> URL {
    var body = Data(), central = Data()
    func put(_ d: inout Data, _ values: [(Int, Int)]) {
        for (v, size) in values { for i in 0 ..< size { d.append(UInt8((v >> (8 * i)) & 0xFF)) } }
    }
    for (name, data) in entries {
        let n = Data(name.utf8), offset = body.count
        put(&body, [(0x04034b50, 4), (20, 2), (0, 2), (0, 2), (0, 2), (0, 2), (0, 4), (data.count, 4), (data.count, 4), (n.count, 2), (0, 2)])
        body.append(n)
        body.append(data)
        put(&central, [(0x02014b50, 4), (20, 2), (20, 2), (0, 2), (0, 2), (0, 2), (0, 2), (0, 4), (data.count, 4), (data.count, 4),
                       (n.count, 2), (0, 2), (0, 2), (0, 2), (0, 2), (0, 4), (offset, 4)])
        central.append(n)
    }
    var eocd = Data()
    put(&eocd, [(0x06054b50, 4), (0, 2), (0, 2), (entries.count, 2), (entries.count, 2), (central.count, 4), (body.count, 4), (0, 2)])
    try (body + central + eocd).write(to: out)
    return out
}
