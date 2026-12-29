import Foundation

/// Takes out of a log what says whose Mac or device it is, before it goes into a report other people read.
enum LogRedaction {
    private static let rules: [(pattern: String, with: String)] = [
        (#"(?i)\becid[ :=]+(0x[0-9a-f]+|\d+)"#, "ECID [removed]"),
        (#"(?i)\b(serial(?: number)?|mlb|udid)[ :="]+[A-Za-z0-9-]{8,}"#, "$1 [removed]"),
        (#"(?i)\b[0-9a-f]{2}(?::[0-9a-f]{2}){5}\b"#, "[MAC address removed]"),
        (#"(?i)\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b"#, "[id]"),
        (#"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}"#, "[email removed]"),
        (#"/Users/[^/\s]+"#, "/Users/[name]"),
    ]
    private static let compiled = rules.map { (try! NSRegularExpression(pattern: $0.pattern), $0.with) }

    /// names: the Macs' own, which people give their own names to.
    static func clean(_ text: String, names: [String] = []) -> String {
        var out = text
        for (i, name) in names.enumerated() where name.count > 2 && !["Mac", "macOS"].contains(name) {
            out = out.replacingOccurrences(of: name, with: "Mac \(i + 1)")
        }
        for (regex, with) in compiled {
            out = regex.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: with)
        }
        return out
    }
}
