import Foundation
import Darwin

/// Copies of a Mac's disk that share its blocks until one of the two is written to (APFS clones).
enum Cloning {
    /// Never a full copy: a Mac's disk is tens of gigabytes, and one made by surprise would fill the device.
    static func clone(_ from: URL, _ to: URL) throws {
        guard clonefile(from.path, to.path, 0) == 0 else {
            let why = errno
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(why),
                          userInfo: [NSLocalizedDescriptionKey: "The disk could not be copied (\(String(cString: strerror(why))))."])
        }
    }
}
