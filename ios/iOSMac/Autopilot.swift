import Foundation
import UIKit

/// Testing a build on a phone nobody is holding. iOSMac follows Documents/iosmac-autopilot.txt when it is
/// launched with IOSMAC_AUTOPILOT set, as in
///   xcrun devicectl device process launch -e '{"IOSMAC_AUTOPILOT":"1"}' --device ID BUNDLE
/// or, for a launch by hand (a locked phone driven through iPhone Mirroring), once: at launch
/// Documents/iosmac-autopilot-once.txt is renamed to iosmac-autopilot.txt and followed, so the next
/// launch runs nothing. Put the files there with devicectl device copy to. One command per line,
/// picking up lines added later while it runs:
///   mac [NAME]         start that Mac (the one used last without a name) once JIT is on
///   wait SECONDS
///   type TEXT          typed into the Mac (the log shows only how long it is)
///   key CODE           a Linux key code (28 is Return, 1 is Escape)
///   cmd KEY            KEY (a character, or space) with Command held
///   move X Y, click X Y  the pointer to a spot on the Mac's screen (its pixels), and a click there
///   pointer            where the pointer is now, into the log
///   knob NAME VALUE    a translation knob (core/machine.h)
///   cpus N             the CPUs (1-6) of the Macs started from here on, until iOSMac is closed
///   env NAME [VALUE]   set (or unset) an engine environment setting for the next Mac started
///   balloon MB         ask the Mac for that much of its memory back (HV_BALLOON set), log what it gave
///   snap [NAME]        the Mac's screen (1920x1080) into Documents/NAME.jpg (snap.jpg)
///   log TEXT           a marker in iosmac.log
///   stop               stop the Mac
///   exit               quit iOSMac
/// Each command is written to iosmac.log as it runs, so the log has the timeline.
enum Autopilot {
    private static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    /// "cpus N": what every Mac started gets, whatever its own setting is.
    nonisolated(unsafe) static var cpuOverride: Int?

    /// Launched for testing: by environment, or by a one-time file (used up here).
    static let enabled: Bool = {
        if ProcessInfo.processInfo.environment["IOSMAC_AUTOPILOT"] != nil { return true }
        let once = docs.appendingPathComponent("iosmac-autopilot-once.txt"), plan = docs.appendingPathComponent("iosmac-autopilot.txt")
        guard FileManager.default.fileExists(atPath: once.path) else { return false }
        try? FileManager.default.removeItem(at: plan)
        return (try? FileManager.default.moveItem(at: once, to: plan)) != nil
    }()

    @MainActor static func run(start: @escaping (VirtualMac) -> Void) async {
        guard enabled else { return }
        let url = docs.appendingPathComponent("iosmac-autopilot.txt")
        IOSMacLog.log("autopilot", "following \(url.lastPathComponent)")
        var done = 0 // lines already run
        while !Task.isCancelled {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            var lines = text.components(separatedBy: "\n")
            lines.removeLast() // only whole lines: the last piece has no newline yet
            if lines.count < done { done = 0 } // a new file
            while done < lines.count, !Task.isCancelled {
                let line = lines[done].trimmingCharacters(in: .whitespaces)
                done += 1
                if line.isEmpty || line.hasPrefix("#") { continue }
                /* What is typed may be a password: the log gets its length only. */
                IOSMacLog.log("autopilot", line.hasPrefix("type ") ? "type (\(line.count - 5) characters)" : line)
                await perform(line, start: start)
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    @MainActor private static func perform(_ line: String, start: (VirtualMac) -> Void) async {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        let arg = parts.count > 1 ? parts[1] : ""
        switch parts[0] {
        case "mac":
            for _ in 0..<240 where !JITBootstrap.ready { try? await Task.sleep(nanoseconds: 500_000_000) }
            guard JITBootstrap.ready else { IOSMacLog.log("autopilot", "JIT is not on; not starting a Mac"); return }
            let all: [VirtualMac] = Machines.shared.all
            var mac: VirtualMac?
            if arg.isEmpty {
                mac = all.max { a, b in (a.lastUsed ?? a.added) < (b.lastUsed ?? b.added) }
            } else {
                mac = all.first { $0.name.lowercased() == arg.lowercased() }
            }
            guard let mac else {
                IOSMacLog.log("autopilot", "no Mac called \(arg); there are \(all.map(\.name))")
                return
            }
            start(mac)
        case "wait":
            try? await Task.sleep(nanoseconds: UInt64((Double(arg) ?? 0) * 1e9))
        case "type":
            await Keys.typeSlowly(arg)
        case "key":
            if let code = UInt16(arg) { Keys.press(code) }
        case "move", "click": // guest display pixels: nudged there in small steps, as macOS accelerates big ones
            let xy = arg.split(separator: " ").compactMap { Int32($0) }
            guard xy.count == 2 else { IOSMacLog.log("autopilot", "\(parts[0]) wants X Y"); return }
            var px: Int32 = 0, py: Int32 = 0
            for _ in 0..<1500 {
                guard iosmac_vm_pointer(&px, &py) == 0 else { break }
                let dx = xy[0] - px, dy = xy[1] - py
                if abs(dx) < 3 && abs(dy) < 3 { break }
                iosmac_vm_mouse_move(max(-16, min(16, dx)), max(-16, min(16, dy)))
                try? await Task.sleep(nanoseconds: 30_000_000)
            }
            if parts[0] == "click" {
                iosmac_vm_mouse_button(0, 1)
                try? await Task.sleep(nanoseconds: 120_000_000)
                iosmac_vm_mouse_button(0, 0)
            }
        case "pointer":
            var px: Int32 = 0, py: Int32 = 0
            let rc = iosmac_vm_pointer(&px, &py)
            IOSMacLog.log("autopilot", "pointer \(rc == 0 ? "at \(px), \(py)" : "not known yet")")
        case "cmd": // "cmd space", "cmd q": the key with Command held
            if let c = arg == "space" ? " " : arg.first { Keys.chord(125, c) }
        case "knob":
            let kv = arg.split(separator: " ")
            if kv.count == 2, let value = Int32(kv[1]) {
                let found = iosmac_vm_knob(String(kv[0]), value)
                IOSMacLog.log("autopilot", found != 0 ? "knob \(kv[0]) = \(value)" : "no knob \(kv[0]) (or no Mac running)")
            }
        case "snap": // the Mac's screen, full size, into Documents/snap.jpg (or NAME.jpg): "snap", "snap safari"
            let name = arg.isEmpty ? "snap" : arg
            let url = docs.appendingPathComponent("\(name).jpg")
            if let image = MacPreview.capture(width: 1920, height: 1080),
               let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.9), (try? data.write(to: url, options: .atomic)) != nil {
                IOSMacLog.log("autopilot", "snap \(url.lastPathComponent), \(data.count / 1024) KB")
            } else {
                IOSMacLog.log("autopilot", "snap: no screen to read")
            }
        case "cpus": // "cpus 2": the CPU count the Macs started from here on get
            if let n = Int(arg), (1...6).contains(n) {
                cpuOverride = n
                IOSMacLog.log("autopilot", "cpus \(n) for the Macs started from here on")
            } else {
                IOSMacLog.log("autopilot", "cpus wants 1 to 6")
            }
        case "env": // "env HV_QOS ui": an engine setting read when the next Mac starts (one not in iosmac-env.txt, which wins)
            let kv = arg.split(separator: " ", maxSplits: 1).map(String.init)
            if kv.count == 2 {
                setenv(kv[0], kv[1], 1)
                IOSMacLog.log("autopilot", "env \(kv[0])=\(kv[1]) for the next start")
            } else if kv.count == 1 {
                unsetenv(kv[0])
                IOSMacLog.log("autopilot", "env \(kv[0]) unset")
            }
        case "balloon": // "balloon 2048": ask the Mac to hand 2 GB of its memory back (needs HV_BALLOON in iosmac-env.txt)
            let got = iosmac_vm_balloon(Int(arg) ?? -1)
            IOSMacLog.log("autopilot", got < 0 ? "no balloon (set HV_BALLOON in iosmac-env.txt)" : "balloon: the Mac has handed over \(got) MB")
        case "tlsamples": // the sample Mac programs into Documents/Mac Apps (Mac apps without macOS)
            guard let dmg = Bundle.main.url(forResource: "tl-samples", withExtension: "dmg") else { IOSMacLog.log("autopilot", "no samples in this build"); break }
            try? FileManager.default.createDirectory(at: MacAppsStore.folder, withIntermediateDirectories: true)
            var err = [CChar](repeating: 0, count: 512)
            let n = iosmac_tl_import_dmg(dmg.path, MacAppsStore.folder.path, &err, err.count)
            IOSMacLog.log("autopilot", "tlsamples: \(n) copied \(String(cString: err))")
        case "tl": // "tl Hello (C)": run a program from Documents/Mac Apps (or a path) through the translation layer; output to the log
            let url = arg.hasPrefix("/") ? URL(fileURLWithPath: arg) : MacAppsStore.folder.appendingPathComponent(arg)
            guard let app = MacApp(url: url) else { IOSMacLog.log("autopilot", "tl: \(url.path) is not a Mac app or program"); break }
            let out = MacAppsStore.output(for: app)
            let exe = app.executable
            let (rc, why) = await Task.detached { () -> (Int32, String) in
                var err = [CChar](repeating: 0, count: 512)
                let rc = iosmac_tl_run(exe, out.path, &err, err.count)
                return (rc, String(cString: err))
            }.value
            let text = (try? String(contentsOf: out, encoding: .utf8)) ?? ""
            IOSMacLog.log("autopilot", "tl: \(app.name) returned \(rc) \(why)")
            for line in text.prefix(4000).split(separator: "\n").prefix(40) { IOSMacLog.log("tl-out", String(line)) }
        case "log": // already in the log; the wall clock too, to line it up with things measured elsewhere
            IOSMacLog.log("autopilot", String(format: "at %.3f", Date().timeIntervalSince1970))
        case "stop":
            iosmac_vm_stop()
        case "exit":
            IOSMacLog.log("autopilot", "quitting")
            try? await Task.sleep(nanoseconds: 300_000_000)
            exit(0)
        default:
            IOSMacLog.log("autopilot", "unknown command")
        }
    }
}
