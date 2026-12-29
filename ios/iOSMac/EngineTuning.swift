import Foundation

/// Engine settings, without a rebuild. Defaults below, then the Performance settings,
/// then Documents/iosmac-env.txt (KEY=VALUE per line, # comments; {Documents} in a value is that folder) overrides them all.
/// Applied at launch and again before each Mac starts, so changes need no relaunch.
enum EngineTuning {
    static let refreshKey = "iosmac.perf.hz"
    static let superblocksKey = "iosmac.perf.superblocks"
    static let wfiSpinKey = "iosmac.perf.wfiSpin"
    static let fastFlushKey = "iosmac.perf.fastFlush"

    static let defaults: [String: String] = [
        // 60, not 120: every frame macOS draws is emulated and replayed, so 120 Hz
        // halves the CPU left for apps for animation few will notice.
        "HV_HZ": "60",         // the refresh rate macOS is told its display has
        "HV_WFI_SPIN": "0",    // microseconds an idle CPU watches for work before sleeping
        "HV_FLUSH": "2",       // disk flush: F_BARRIERFSYNC, ordered but without a full fsync
        "HV_STATS": "10",      // seconds between engine stats lines in the log; 0 = off
    ]

    /// The performance settings as they are, and as a profile sets them.
    static var profile: PerformanceProfile {
        get {
            let d = UserDefaults.standard, hz = d.integer(forKey: refreshKey)
            return PerformanceProfile(.init(hz: hz == 0 ? 60 : hz, wfiSpin: d.bool(forKey: wfiSpinKey),
                                            fastFlush: d.object(forKey: fastFlushKey) as? Bool ?? true))
        }
        set {
            guard let v = newValue.values else { return }
            let d = UserDefaults.standard
            d.set(v.hz, forKey: refreshKey)
            d.set(v.wfiSpin, forKey: wfiSpinKey)
            d.set(v.fastFlush, forKey: fastFlushKey)
        }
    }

    static func apply() {
        var env = defaults
        let d = UserDefaults.standard
        if [30, 120].contains(d.integer(forKey: refreshKey)) { env["HV_HZ"] = String(d.integer(forKey: refreshKey)) }
        if d.bool(forKey: superblocksKey) { env["HV_SUPERBLOCKS"] = "1" } else { unsetenv("HV_SUPERBLOCKS") }
        if d.bool(forKey: wfiSpinKey) { env["HV_WFI_SPIN"] = "50" }
        if d.object(forKey: fastFlushKey) as? Bool == false { env["HV_FLUSH"] = "0" }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        // GPU command trace: on while Documents/trace-on exists (it is checked every frame, so it can be toggled live).
        env["HV_PVG_TRACE_FILE"] = docs.appendingPathComponent("trace-on").path
        let url = docs.appendingPathComponent("iosmac-env.txt")
        if let text = try? String(contentsOf: url, encoding: .utf8) {
            for raw in text.split(whereSeparator: \.isNewline) {
                let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init)?
                    .trimmingCharacters(in: .whitespaces) ?? ""
                guard let eq = line.firstIndex(of: "="), eq != line.startIndex else { continue }
                // {Documents} stands for this folder: its absolute path changes when iOSMac is reinstalled.
                env[String(line[..<eq]).trimmingCharacters(in: .whitespaces)] = String(line[line.index(after: eq)...])
                    .trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "{Documents}", with: docs.path)
            }
        }
        for (k, v) in env.sorted(by: { $0.key < $1.key }) {
            setenv(k, v, 1)
            IOSMacLog.log("tuning", "\(k)=\(v)")
        }
    }
}
