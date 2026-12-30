import SwiftUI
import UniformTypeIdentifiers

/// Download macOS (or use a copy already on this device) and install it on a new Mac.
struct InstallView: View {
    @ObservedObject private var installer = Installer.shared
    @ObservedObject private var jit = JITCoordinator.shared
    @State private var jitReady = JITBootstrap.ready
    @StateObject private var display = DisplayRouter()
    @State private var release = MacOSRelease.all.first(where: Installer.haveImage) ?? MacOSRelease.recommended
    @State private var name = "Mac"
    @State private var ramGB = Device.suggestedRAMGB
    @State private var deleteAfter = false
    @State private var refresh = 0 // redraws the list when a download is deleted
    @State private var details = false
    @State private var stageStarted = Date()
    @State private var stageSeen = -1
    @State private var confirmDeleteDownload: MacOSRelease?
    @AppStorage("iosmac.cpus") private var cpus = 4
    @State private var diskGB = 64
    @State private var choosingImage = false
    @State private var own = MacOSRelease.own
    @State private var speed: Double = 0 // bytes a second, of the download
    @State private var confirmStop = false
    @State private var deleteStopped = false

    private var releases: [MacOSRelease] { MacOSRelease.all + own }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    switch installer.phase {
                    case .idle: chooser
                    case .checking:
                        ProgressView("Preparing to install macOS…")
                            .padding(20)
                    case .downloading, .preparing, .installing: progress
                    case .done(let text): finished(text)
                    case .failed(let text): failed(text)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .deskColumn()
            }
            .background(Desk.page)
            .fileImporter(isPresented: $choosingImage, allowedContentTypes: [UTType(filenameExtension: "ipsw") ?? .data]) { result in
                if case let .success(url) = result { installer.importImage(url) }
            }
            .onChange(of: installer.phase) { phase in
                if phase != .idle && phase != .downloading { deleteStopped = false } // it was whole before it could be stopped
                guard deleteStopped, phase == .idle else { return }
                deleteStopped = false
                Installer.deleteImage(release)
            }
            .onChange(of: installer.importingImage) { busy in
                guard !busy else { return }
                let before = Set(own.map(\.id))
                own = MacOSRelease.own
                if let new = own.first(where: { !before.contains($0.id) }) { release = new }
            }
            .navigationTitle(installer.busy ? "Installing" : "Install macOS")
            .task {
                while !Task.isCancelled { // the region may be claimed after a hand-off to StikDebug
                    jitReady = JITBootstrap.ready
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
    }

    // MARK: Choosing

    @ViewBuilder private var chooser: some View {
        DeskHeading("Version")
        VStack(spacing: 0) {
            ForEach(releases) { r in
                HStack(spacing: 0) {
                    Button { release = r } label: { versionRow(r) }
                        .buttonStyle(.plain)
                    if (Installer.haveImage(r) || Installer.partSize(r) != nil) && !installer.busy { // restore images are 15-25 GB: deleting one should be easy to find
                        Button { confirmDeleteDownload = r } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Desk.dim)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete the \(r.name) download")
                        .padding(.trailing, 6)
                    }
                }
                    .contextMenu {
                        if Installer.haveImage(r) || Installer.partSize(r) != nil {
                            Button("Delete Download", role: .destructive) { confirmDeleteDownload = r }
                        }
                    }
                if r.id != releases.last?.id { Rectangle().fill(Desk.hairline).frame(height: 0.5) }
            }
        }
        .deskCard()
        .id(refresh)
        .confirmationDialog("Delete this download?", isPresented: Binding(get: { confirmDeleteDownload != nil }, set: { if !$0 { confirmDeleteDownload = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Download", role: .destructive) {
                if let r = confirmDeleteDownload {
                    Installer.deleteImage(r)
                    own = MacOSRelease.own
                    if !releases.contains(release) { release = MacOSRelease.recommended }
                }
                refresh += 1
            }
        }

        Button { choosingImage = true } label: {
            HStack(spacing: 8) {
                if installer.importingImage { ProgressView().controlSize(.small) } else { Image(systemName: "folder") }
                Text(installer.importingImage ? "Copying the restore image…" : "Use a restore image from Files…")
            }
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Desk.accentLight)
        }
        .disabled(installer.importingImage)
        .padding(.top, 12)
        if let problem = installer.importProblem {
            Text(problem).font(.system(size: 13)).foregroundStyle(Desk.bad).multilineTextAlignment(.center).padding(.top, 6)
        }

        DeskHeading("New Mac")
        VStack(spacing: 0) {
            TextField("Name", text: $name)
                .font(.system(size: 16))
                .padding(.horizontal, 17)
                .padding(.vertical, 14)
            Rectangle().fill(Desk.hairline).frame(height: 0.5)
            Stepper(value: $ramGB, in: Device.memoryChoices) {
                HStack {
                    Text("Memory").font(.system(size: 16))
                    Spacer()
                    Text("\(ramGB) GB").font(.system(size: 16, weight: .semibold))
                }
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 10)
            if let note = Device.memoryNote(ramGB) {
                Text(note)
                    .font(.system(size: 13))
                    .foregroundStyle(Desk.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 17)
                    .padding(.bottom, 10)
            }
            Rectangle().fill(Desk.hairline).frame(height: 0.5)
            Stepper(value: $cpus, in: VirtualMac.cpuChoices) {
                HStack {
                    Text("Processors").font(.system(size: 16))
                    Spacer()
                    Text("\(cpus)").font(.system(size: 16, weight: .semibold))
                }
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 10)
            Rectangle().fill(Desk.hairline).frame(height: 0.5)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Disk").font(.system(size: 16))
                    Spacer()
                    Picker("Disk", selection: $diskGB) {
                        ForEach(Installer.diskChoicesGB, id: \.self) { Text("Up to \($0) GB").tag($0) }
                    }
                    .labelsHidden()
                }
                Text("It takes only the room macOS uses, and can't be made bigger later.")
                    .font(.system(size: 13)).foregroundStyle(Desk.dim)
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 8)
            Rectangle().fill(Desk.hairline).frame(height: 0.5)
            Toggle(release.id.hasPrefix(RestoreImageName.prefix) ? "Delete the restore image after" : "Delete the download after", isOn: $deleteAfter)
                .font(.system(size: 16))
                .padding(.horizontal, 17)
                .padding(.vertical, 10)
        }
        .deskCard()

        Button(Installer.haveImage(release) ? "Install" : "Download and Install") {
            installer.start(release, name: name.isEmpty ? "Mac" : name, ramMB: ramGB * 1024, cpus: cpus, diskGB: diskGB, keepImage: !deleteAfter)
        }
        .buttonStyle(DeskButtonStyle(enabled: jitReady && !Device.chipTooOld))
        .disabled(!jitReady || Device.chipTooOld)
        .padding(.top, 20)
        Text(Device.chipTooOld ? Device.chipTooOldText : jitReady ? "Keep iOSMac open and the \(Device.name) plugged in. Needs about \(ByteText.string(UInt64(Installer.spaceNeeded(release)))) free."
                                : JITBootstrap.lastFailure ?? "Turn on JIT first. \(jit.automaticDescription)")
            .font(.system(size: 13))
            .foregroundStyle(Desk.dim)
            .multilineTextAlignment(.center)
            .padding(.top, 10)
        if !jitReady && !Device.chipTooOld {
            // Before any Mac exists, this is the only place to ask for JIT (#23).
            Button("Turn On JIT") { jit.enable() }
                .buttonStyle(DeskButtonStyle())
                .padding(.top, 12)
        }
    }

    private func versionRow(_ r: MacOSRelease) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name).font(.system(size: 16, weight: .medium)).foregroundStyle(Desk.text)
                if let size = Installer.imageSize(r) {
                    Text("Downloaded, \(ByteText.string(UInt64(size)))").font(.system(size: 13)).foregroundStyle(Desk.good)
                } else if let part = Installer.partSize(r) {
                    Text("\(ByteText.string(UInt64(part))) of \(ByteText.string(UInt64(r.bytes))) downloaded: goes on from there")
                        .font(.system(size: 13)).foregroundStyle(Desk.dim)
                } else {
                    Text("\(ByteText.string(UInt64(r.bytes))) download").font(.system(size: 13)).foregroundStyle(Desk.dim)
                }
                Text(r.note).font(.system(size: 13)).foregroundStyle(Desk.dim)
            }
            Spacer()
            if release == r { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Desk.accentLight) }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    // MARK: Going

    private static let stages = ["Download", "Start installer", "Write macOS", "Check macOS", "Finish"]

    private var stage: Int {
        switch installer.phase {
        case .downloading: return 0
        case .preparing: return 1
        default:
            switch installer.step {
            case 0, 1: return 1
            case 2: return 2
            case 3: return 3
            default: return 4
            }
        }
    }

    private var fraction: Double {
        if case .downloading = installer.phase {
            return installer.expected > 0 ? Double(installer.received) / Double(installer.expected) : 0
        }
        return installer.stepProgress
    }

    /// From how this step has gone so far; nothing until there is enough to go on.
    private var timeLeft: String? {
        if case .downloading = installer.phase { // by its speed now: it may have started partway
            guard speed > 1000, installer.expected > installer.received else { return nil }
            let left = Int((Double(installer.expected - installer.received) / speed / 60).rounded(.up))
            let time = left <= 1 ? "about a minute" : left < 90 ? "about \(left) minutes" : "about \((left + 30) / 60) hours"
            return "\(ByteText.string(Int64(speed))) a second, \(time) left in this step"
        }
        let elapsed = Date().timeIntervalSince(stageStarted)
        guard stageSeen == stage, fraction > 0.03, fraction < 1, elapsed > 10 else { return nil }
        let minutes = Int((elapsed / fraction * (1 - fraction) / 60).rounded(.up))
        return minutes <= 1 ? "About a minute left in this step" : "About \(minutes) minutes left in this step"
    }

    /// Bytes a second, evened out over the last ones.
    private func measureSpeed() async {
        speed = 0
        guard case .downloading = installer.phase else { return }
        var last = installer.received
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let now = Double(installer.received - last) / 2
            last = installer.received
            speed = speed == 0 ? now : speed * 0.7 + now * 0.3
        }
    }

    @ViewBuilder private var progress: some View {
        Text("\(release.name) on this \(Device.name). Keep iOSMac open.")
            .font(.system(size: 16))
            .foregroundStyle(Desk.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.bottom, 16)

        TimelineView(.periodic(from: .now, by: 1)) { _ in
            VStack(alignment: .leading, spacing: 0) {
                Text("\(Int(fraction * 100))%")
                    .font(.system(size: 66, weight: .bold))
                    .monospacedDigit()
                Text(timeLeft ?? "Step \(stage + 1) of \(Self.stages.count)")
                    .font(.system(size: 15))
                    .foregroundStyle(Desk.dim)
                    .padding(.top, 2)
                    .padding(.bottom, 16)
                DeskBar(fraction: fraction, height: 11)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .deskCard(radius: 30)
        }
        .task(id: stage) { await measureSpeed() }
        .onChange(of: stage) { value in
            stageSeen = value
            stageStarted = Date()
        }
        .onAppear {
            stageSeen = stage
            stageStarted = Date()
        }

        if case .downloading = installer.phase {
            Button("Stop Download") { confirmStop = true }
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Desk.bad)
                .padding(.top, 14)
                .confirmationDialog("Stop the download?", isPresented: $confirmStop, titleVisibility: .visible) {
                    Button("Stop") { installer.stopDownload() }
                    Button("Stop and Delete It", role: .destructive) { installer.stopDownload(); deleteStopped = true }
                } message: { Text("What has been downloaded stays, unless you delete it, and the next download goes on from there.") }
        }

        DeskHeading("Steps")
        VStack(spacing: 0) {
            ForEach(Array(Self.stages.enumerated()), id: \.offset) { i, title in
                HStack {
                    Text(title)
                        .font(.system(size: 16, weight: i == stage ? .semibold : .regular))
                        .foregroundStyle(i > stage ? Desk.faint : Desk.text)
                    Spacer()
                    if i < stage {
                        Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Desk.good)
                    } else if i == stage {
                        ProgressView().controlSize(.small)
                    }
                }
                .padding(.horizontal, 17)
                .padding(.vertical, 13)
                if i < Self.stages.count - 1 { Rectangle().fill(Desk.hairline).frame(height: 0.5) }
            }
        }
        .deskCard()

        Button(details ? "Hide details" : "Show details") { withAnimation { details.toggle() } }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Desk.accentLight)
            .padding(.top, 14)
        if details {
            VStack(spacing: 12) {
                if case .installing = installer.phase {
                    BootDisplay(display: display, role: .device)
                        .aspectRatio(16.0 / 10.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                LogTail()
            }
            .padding(14)
            .deskCard()
            .padding(.top, 10)
        }
    }

    private func finished(_ text: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundStyle(Desk.good).padding(.top, 8)
            Text("Installed").font(.system(size: 24, weight: .bold))
            Text(text).font(.system(size: 15)).foregroundStyle(Desk.dim).multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .deskCard(radius: 30)
        .padding(.top, 8)
    }

    @ViewBuilder private func failed(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("It did not work").font(.system(size: 22, weight: .bold))
            Text(text).font(.system(size: 15))
            Text("Quit iOSMac (swipe it away) and open it again before trying again: only one Mac can start per launch.")
                .font(.system(size: 13)).foregroundStyle(Desk.dim)
            Button("Back") { installer.reset() }.buttonStyle(DeskButtonStyle()).padding(.top, 6)
        }
        .padding(18)
        .deskCard(radius: 30)
        .padding(.top, 8)
        DeskHeading("Log")
        LogTail().padding(14).frame(maxWidth: .infinity, alignment: .leading).deskCard()
    }
}

/// The last lines of iOSMac's log.
private struct LogTail: View {
    @State private var lines: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            while !Task.isCancelled {
                lines = Array(IOSMacLog.recentLines(14))
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }
}
