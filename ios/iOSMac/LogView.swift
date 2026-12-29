import SwiftUI

/// iOSMac's log, here on the device: find the line that says what went wrong, without sending the file anywhere.
struct LogView: View {
    @State private var lines: [Line] = []
    @State private var search = ""
    @State private var onlyProblems = false
    @State private var following = true

    struct Line: Identifiable {
        let id: Int
        let text: String
    }

    /// The words problems come with, in the engine's lines and the app's.
    private static let problems = ["error", "fail", "could not", "couldn't", "cannot", "warning", "fatal", "refused", "panic", "unanswered", "critical", "timed out"]

    private var shown: [Line] {
        var out = lines
        if onlyProblems { out = out.filter { line in Self.problems.contains { line.text.localizedCaseInsensitiveContains($0) } } }
        if !search.isEmpty { out = out.filter { $0.text.localizedCaseInsensitiveContains(search) } }
        return out
    }

    var body: some View {
        let shown = shown
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(shown) { line in
                        Text(line.text)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Desk.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .id(line.id)
                    }
                }
                .padding(12)
            }
            .overlay {
                if shown.isEmpty { Text(lines.isEmpty ? "Nothing yet" : "No lines like that").foregroundStyle(Desk.dim) }
            }
            .onChange(of: shown.last?.id) { last in
                if following, let last { proxy.scrollTo(last, anchor: .bottom) }
            }
            .onChange(of: following) { on in
                if on, let last = shown.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
        .background(Desk.page)
        .searchable(text: $search, prompt: "Find in the log")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle("Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Toggle("Only problems", isOn: $onlyProblems)
                    Toggle("Follow new lines", isOn: $following)
                    ShareLink("Share the Whole Log", item: IOSMacLog.logFileURL)
                } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                    .accessibilityLabel("Options")
            }
        }
        .task {
            while !Task.isCancelled {
                let (first, texts) = IOSMacLog.numberedLines()
                if first + texts.count != (lines.last.map { $0.id + 1 } ?? 0) || lines.first?.id != first {
                    lines = texts.enumerated().map { Line(id: first + $0.offset, text: $0.element) }
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }
}

/// Everything a bug report needs in one file, without what says whose device it is.
enum DiagnosticsReport {
    @MainActor static func write() throws -> URL {
        let info = Bundle.main.infoDictionary ?? [:], d = UserDefaults.standard
        let version = "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
        let macs = Machines.shared.all
        let free = (try? Machines.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0
        var out = """
        iOSMac \(version), \(info["IOSMacBuildCommit"] as? String ?? "no commit stamped")
        \(IOSMacLog.deviceModel), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)
        \(ProcessInfo.processInfo.physicalMemory >> 20) MB of memory, limit \(Entitlements.memoryLimitAtLaunch >> 20) MB, increased \(Entitlements.increasedMemory)
        \(ByteText.string(free)) of storage free
        JIT: \(JITBootstrap.ready ? "on" : "off"), \(JITCoordinator.shared.resolvedMethod.title), TXM \(JITCoordinator.shared.txmPresent.map(String.init) ?? "not checked")\(JITBootstrap.lastFailure.map { ", last failure: \($0)" } ?? "")
        Performance: \(EngineTuning.profile.title), superblocks \(d.bool(forKey: EngineTuning.superblocksKey)), code cache \(d.object(forKey: JITBootstrap.codeCacheKey) ?? "default") MB
        Instant Resume \(InstantResume.enabled)

        """
        for (i, mac) in macs.enumerated() {
            out += "Mac \(i + 1): \(mac.osName ?? "unknown macOS"), \(mac.ramMB) MB, \(mac.cpuCount) CPUs, \(mac.screen.width)x\(mac.screen.height)"
                + "\(mac.isRetina ? " Retina" : ""), disk \(ByteText.string(mac.bytesUsed)) of \(ByteText.string(mac.diskBytes)), "
                + "\(Machines.shared.snapshots(of: mac).all().count) snapshots, ports \(PortForward.spec(mac.forwards ?? []).isEmpty ? "none" : PortForward.spec(mac.forwards ?? []))\n"
        }
        out += "\n---- this run ----\n" + IOSMacLog.recentLines(2000).joined(separator: "\n")
        let previous = IOSMacLog.logFileURL.deletingLastPathComponent().appendingPathComponent("iosmac-prev.log")
        if let data = try? Data(contentsOf: previous) {
            out += "\n\n---- the end of the run before ----\n" + String(decoding: data.suffix(64 * 1024), as: UTF8.self)
        }
        let clean = LogRedaction.clean(out, names: macs.map(\.name))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("iOSMac report.txt")
        try clean.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
