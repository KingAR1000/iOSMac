import Foundation
import UIKit

/// Instant resume: when iOSMac leaves the foreground the running Mac is stopped where it is and written to storage,
/// so opening it again picks up there in a few seconds, even if iOS closed iOSMac in between. Coming straight back
/// just lets it run on. The engine keeps a saved Mac only for its disk exactly as it was (host/snapshot.c) and uses a
/// file once; this side decides when to save, and says which build and settings a file belongs to.
enum InstantResume {
    static let key = "iosmac.instantResume"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }

    /// Saving and running on take turns on one queue, never on the main thread: a save takes a few seconds.
    private static let queue = DispatchQueue(label: "iosmac.instant-resume", qos: .userInitiated)

    static func file(for mac: VirtualMac) -> URL { mac.directory.appendingPathComponent("resume.hsnap") }

    /// What a saved Mac is for: this build of iOSMac (a restored machine must meet the code that saved it), the Mac,
    /// and what it was started with. The engine adds the disk's own identity.
    static func ident(for mac: VirtualMac, ramMB: UInt64, cpus: Int) -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let commit = info["IOSMacBuildCommit"] as? String ?? "unstamped"
        let stamp = info["IOSMacBuildDate"] as? String ?? "?"
        return "iOSMac \(version) (\(build)) \(commit) \(stamp) mac \(mac.id.uuidString) ram \(ramMB) cpus \(cpus) "
            + "screen \(mac.screen.width)x\(mac.screen.height) retina \(mac.isRetina)"
    }

    /// A whole saved Mac for these settings, and when it was saved.
    static func saved(for mac: VirtualMac, ramMB: UInt64, cpus: Int) -> Date? {
        var at: Int64 = 0
        guard iosmac_vm_saved_ok(file(for: mac).path, ident(for: mac, ramMB: ramMB, cpus: cpus), nil, &at) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(at))
    }

    /// Whether a file is there at all (the Home screen's hint; the start checks it properly).
    static func hasSave(for mac: VirtualMac) -> Bool { FileManager.default.fileExists(atPath: file(for: mac).path) }

    /// The file, and a half-written one from a save iOS cut short (the engine writes beside it, then renames).
    static func discard(for mac: VirtualMac) {
        try? FileManager.default.removeItem(at: file(for: mac))
        try? FileManager.default.removeItem(at: mac.directory.appendingPathComponent("resume.hsnap.part"))
    }

    /// iOSMac stopped being active (the app switcher, a call, Control Center, going home): stop the Mac where it is
    /// while the GPU is still iOSMac's, so what only the GPU holds goes back into the Mac's memory.
    static func pause() {
        guard enabled, iosmac_vm_state() == 1 else { return }
        queue.async {
            var buffer = [CChar](repeating: 0, count: 256)
            if iosmac_vm_pause(&buffer, buffer.count) != 0 { IOSMacLog.log("resume", "not paused: \(String(cString: buffer))") }
        }
    }

    /// iOSMac is in the background: write the paused Mac out, in case iOS closes iOSMac. It stays paused.
    static func suspend(_ mac: VirtualMac, ramMB: UInt64, cpus: Int) {
        guard enabled, iosmac_vm_state() == 1 || iosmac_vm_state() == 4 else { return }
        let path = file(for: mac).path, id = ident(for: mac, ramMB: ramMB, cpus: cpus)
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "iOSMac save") {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        queue.async {
            let t0 = Date()
            var buffer = [CChar](repeating: 0, count: 256)
            /* Paused already, unless iOSMac went straight to the background. */
            var rc = iosmac_vm_state() == 4 ? 0 : iosmac_vm_pause(&buffer, buffer.count)
            if rc == 0 { rc = iosmac_vm_save(path, id, &buffer, buffer.count) }
            let took = String(format: "%.1f", Date().timeIntervalSince(t0))
            if rc == 0 {
                let bytes = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
                IOSMacLog.log("resume", "saved the Mac in \(took) s (\(ByteText.string(UInt64(max(bytes, 0)))))")
            } else {
                IOSMacLog.log("resume", "not saved after \(took) s: \(String(cString: buffer))")
            }
            DispatchQueue.main.async {
                if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
                task = .invalid
            }
        }
    }

    /// Back in the foreground before iOS closed iOSMac (or active again after a moment inactive): the saved file, if
    /// any, is out of date the moment the Mac runs on.
    static func cameBack(_ mac: VirtualMac) {
        queue.async {
            guard iosmac_vm_state() == 4 else { return }
            discard(for: mac)
            IOSMacLog.log("resume", iosmac_vm_continue() == 0 ? "back: the Mac runs on" : "back: the Mac could not run on")
        }
    }
}
