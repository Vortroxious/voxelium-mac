import Foundation

/// Turns Minecraft's log4j XML output (the launcher layout in Mojang's
/// `client-*.xml` log config) into readable lines: "[WARN] Render thread: message".
/// Lines that are not part of an event (JVM output, crash dumps) pass through.
/// Feed it one line at a time; it returns the lines to show.
public struct Log4jLines: Sendable {
    private var level = ""
    private var thread = ""
    private var inEvent = false
    private var message: String?
    private var throwable: [String] = []
    private var inThrowable = false

    public init() {}

    public mutating func feed(_ raw: String) -> [String] {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("<log4j:Event") {
            inEvent = true
            level = Self.attribute("level", in: line) ?? ""
            thread = Self.attribute("thread", in: line) ?? ""
            message = nil
            throwable = []
            return []
        }
        guard inEvent else { return raw.isEmpty ? [] : [raw] }
        if line.hasPrefix("</log4j:Event>") {
            inEvent = false
            var out = ["[\(level)] \(thread.isEmpty ? "" : "\(thread): ")\(message ?? "")"]
            out += throwable
            return out
        }
        if line.hasPrefix("<log4j:Message>") {
            message = Self.cdata(line)
            return []
        }
        if line.hasPrefix("<log4j:Throwable>") {
            inThrowable = true
            if let c = Self.cdataStart(line) { throwable.append(c) }
            if line.hasSuffix("]]></log4j:Throwable>") { inThrowable = false }
            return []
        }
        if inThrowable {
            if line.hasSuffix("]]></log4j:Throwable>") {
                inThrowable = false
                throwable.append(String(raw.dropLast("]]></log4j:Throwable>".count)))
            } else {
                throwable.append(raw)
            }
        }
        return []
    }

    static func attribute(_ name: String, in line: String) -> String? {
        guard let r = line.range(of: "\(name)=\"") else { return nil }
        let rest = line[r.upperBound...]
        return rest.firstIndex(of: "\"").map { String(rest[..<$0]) }
    }

    static func cdata(_ line: String) -> String? {
        guard let a = line.range(of: "<![CDATA["), let b = line.range(of: "]]>", options: .backwards), a.upperBound <= b.lowerBound else { return nil }
        return String(line[a.upperBound..<b.lowerBound])
    }

    static func cdataStart(_ line: String) -> String? {
        guard let a = line.range(of: "<![CDATA[") else { return nil }
        var s = String(line[a.upperBound...])
        if s.hasSuffix("]]></log4j:Throwable>") { s.removeLast("]]></log4j:Throwable>".count) }
        return s
    }
}
