import Foundation

/// What a restore image's file name says: Apple's are UniversalMac_15.6.1_24G90_Restore.ipsw.
enum RestoreImageName {
    /// "macOS 15.6.1", or the file's own name.
    static func title(_ fileName: String) -> String {
        let base = (fileName as NSString).deletingPathExtension
        let parts = base.split(separator: "_").map(String.init)
        guard parts.count >= 3, parts[0] == "UniversalMac", let first = parts[1].first, first.isNumber else { return base }
        return "macOS \(parts[1])"
    }

    /// Why a file can't be installed on a Mac, by its name and first bytes (an IPSW is a zip archive). nil: worth trying.
    static func problem(_ fileName: String, head: Data) -> String? {
        let lower = fileName.lowercased()
        for device in ["iphone", "ipad", "ipod", "appletv", "watch", "audioaccessory", "ibridge"] where lower.hasPrefix(device) {
            return "\(fileName) is for another kind of device. A Mac's restore image is called UniversalMac_…_Restore.ipsw."
        }
        guard head.prefix(4) == Data([0x50, 0x4b, 0x03, 0x04]) else { return "\(fileName) is not a restore image." }
        return nil
    }

    /// A name safe to keep it under, with the prefix that tells it from Apple's downloads.
    static func id(_ fileName: String) -> String {
        let base = (fileName as NSString).deletingPathExtension
        let safe = String(base.map { $0.isLetter || $0.isNumber || "._- ".contains($0) ? $0 : "-" }.prefix(80))
        return prefix + (safe.isEmpty ? "image" : safe)
    }

    static let prefix = "own-"
}
