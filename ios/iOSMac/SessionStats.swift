import SwiftUI

/// What the running Mac is doing, read once a second. Its own object, watched only by what shows it: as state of the
/// session, every number redrew the whole screen, trackpad and all, each second.
@MainActor
final class SessionStats: ObservableObject {
    @Published private(set) var cpusOn: Int32 = 0
    @Published private(set) var blocksPerSecond: Double = 0
    @Published private(set) var framesPerSecond: Double = 0
    @Published private(set) var framesOut: UInt64 = 0
    @Published private(set) var framesIn: UInt64 = 0
    @Published private(set) var freeMemory: UInt64 = 0
    @Published private(set) var thermal = ProcessInfo.processInfo.thermalState
    @Published private(set) var log: [String] = []
    @Published private(set) var started = Date()

    /// Whether anything shows the log: it is not copied out otherwise.
    var wantsLog = false
    private var lastBlocks: UInt64 = 0, lastGPUFrames: UInt64 = 0
    private var lastTime = Date()

    func start() {
        started = Date()
        lastTime = started
        lastBlocks = iosmac_vm_blocks()
        lastGPUFrames = iosmac_vm_gpu_frames()
        cpusOn = 0
        blocksPerSecond = 0
        framesPerSecond = 0
    }

    func read() {
        let now = Date(), blocks = iosmac_vm_blocks(), frames = iosmac_vm_gpu_frames()
        let seconds = max(now.timeIntervalSince(lastTime), 0.001)
        // A Mac that was started again counts from 0.
        blocksPerSecond = blocks >= lastBlocks ? Double(blocks - lastBlocks) / seconds : 0
        framesPerSecond = frames >= lastGPUFrames ? Double(frames - lastGPUFrames) / seconds : 0
        lastBlocks = blocks
        lastGPUFrames = frames
        lastTime = now
        cpusOn = iosmac_vm_cpus_on()
        framesOut = iosmac_vm_net_frames(1)
        framesIn = iosmac_vm_net_frames(0)
        freeMemory = UInt64(iosmac_available_memory())
        let heat = ProcessInfo.processInfo.thermalState
        if heat.rawValue != thermal.rawValue {
            thermal = heat
            IOSMacLog.log("session", "thermal state: \(Self.label(heat))")
        }
        if wantsLog { log = Array(IOSMacLog.recentLines(30)) }
    }

    static func label(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "Normal"
        case .fair: return "Warm"
        case .serious: return "Hot — performance reduced"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
}

/// The numbers over the Mac's screen, for whoever wants to watch them (Details, Show performance).
struct PerformanceHUD: View {
    static let key = "iosmac.hud"
    @ObservedObject var stats: SessionStats

    private var heat: (String, Color) {
        switch stats.thermal {
        case .nominal: return ("thermometer.low", Desk.good)
        case .fair: return ("thermometer.medium", Desk.warn)
        default: return ("thermometer.high", Desk.bad)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Text("\(Int(stats.framesPerSecond.rounded())) fps").fontWeight(.semibold)
            Text(String(format: "%.0f M/s", stats.blocksPerSecond / 1e6)).foregroundStyle(.white.opacity(0.75))
            Text("\(stats.freeMemory >> 20) MB").foregroundStyle(stats.freeMemory >> 20 < 300 ? Desk.warn : .white.opacity(0.75))
            Image(systemName: heat.0).foregroundStyle(heat.1)
        }
        .font(.system(size: 12, design: .monospaced))
        .foregroundStyle(.white)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(.black.opacity(0.55), in: Capsule())
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Int(stats.framesPerSecond.rounded())) frames a second, \(stats.freeMemory >> 20) megabytes free, temperature \(SessionStats.label(stats.thermal))")
    }
}

/// Details of the running Mac, and what can be done to it from here.
struct SessionDetails: View {
    let mac: VirtualMac
    let phase: String
    @ObservedObject var stats: SessionStats
    /// Closes this and types a command at the Mac's cursor.
    let type: (String) -> Void

    @AppStorage("iosmac.matchScreenColors") private var matchScreenColors = true
    @AppStorage("iosmac.display.brightness") private var screenBrightness = 1.0
    @AppStorage("iosmac.cursor.scale") private var cursorScale = Device.isPad ? 1 : 3
    @AppStorage("iosmac.cursor.sharp") private var sharpCursor = true
    @AppStorage(HardwareMouse.scrollSpeedKey) private var scrollSpeed = 0.3
    @AppStorage(PerformanceHUD.key) private var hud = false
    @AppStorage(GamepadMode.key) private var gamepad = GamepadMode.pointer
    @State private var helperRunning = Sharing.helperRunning

    var body: some View {
        NavigationStack {
            List {
                Section(phase) {
                    LabeledContent("CPUs on", value: "\(stats.cpusOn) of \(mac.cpuCount)")
                    LabeledContent("Temperature", value: SessionStats.label(stats.thermal))
                    LabeledContent("Frames", value: String(format: "%.0f a second", stats.framesPerSecond))
                    LabeledContent("Translated blocks", value: String(format: "%.1f M/s", stats.blocksPerSecond / 1e6))
                    LabeledContent("Free for iOSMac", value: ByteText.string(stats.freeMemory))
                    LabeledContent("Network frames", value: "\(stats.framesOut) out, \(stats.framesIn) in")
                    LabeledContent("Up") { Text(stats.started, style: .timer).monospacedDigit() }
                    Toggle("Show performance over the Mac", isOn: $hud)
                }
                Section("Display") {
                    Toggle("Color matching", isOn: $matchScreenColors)
                    LabeledContent("Brightness", value: "\(Int(screenBrightness * 100))%")
                    Slider(value: $screenBrightness, in: 0.4...1)
                    Text("Brightness dims only the Mac's screen.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Pointer") {
                    Picker("Size", selection: $cursorScale) {
                        Text("1×").tag(1)
                        Text("2×").tag(2)
                        Text("3×").tag(3)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Sharp edges", isOn: $sharpCursor)
                    LabeledContent("Scroll speed", value: String(format: "%.1f×", scrollSpeed))
                    Slider(value: $scrollSpeed, in: 0.1...1.5)
                    Text("The Mac supplies a small pointer image. Enlarging it can look blurry; 1× is the sharpest on an iPad. Scroll speed changes apply immediately.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Game Controller") {
                    Picker("Controller", selection: $gamepad) {
                        ForEach(GamepadMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(gamepad == .game
                         ? "Left stick: W A S D. Right stick: look. A jumps (space), B is Control, X is R, Y is F, the triggers click."
                         : "Left stick: the pointer. Right stick: scroll. A or the right trigger clicks, B or the left one right-clicks, the D-pad is the arrow keys.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let forwards = mac.forwards, !forwards.isEmpty {
                    Section("Ports") {
                        ForEach(forwards) { f in
                            LabeledContent(PortForward.name(ofMacPort: f.macPort) ?? "Port \(String(f.macPort))",
                                           value: "\(f.lan ? "network" : "localhost"):\(String(f.devicePort))")
                        }
                    }
                }
                Section("Sharing") {
                    LabeledContent("Clipboard and folder", value: helperRunning ? "On" : "Not set up")
                    if !helperRunning {
                        Button("Type the Set Up Command") { type(Sharing.setUpCommand) }
                    }
                    Text(helperRunning
                         ? "Put files in Files, iOSMac, Shared to see them in the iOSMac folder in this Mac's home folder. What you copy on the Mac is copied here too, and the paste button pastes from here into the Mac."
                         : "Once for each Mac: open Terminal on the Mac, tap this, then press Return. When macOS asks about iosmac-agent and local networks, choose Allow. It types \(Sharing.setUpCommand) and needs the Mac's keyboard layout to be U.S.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Lighter macOS") {
                    Button("Type the Lighter macOS Command") { type(Sharing.lightenCommand) }
                    Button("Type the Undo Command") { type(Sharing.unlightenCommand) }
                    Text("Less drawing for the emulated CPUs: window and Dock animations, desktop widgets, the screen saver and a moving wallpaper go. Open Terminal on the Mac, tap the button and press Return, then log out and back in. Also turn on Reduce Motion and Reduce Transparency in the Mac's System Settings, Accessibility. Undo puts it back, apart from the wallpaper. Needs the Mac's keyboard layout to be U.S.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Storage") {
                    Button("Type the Give Space Back Command") { type(Sharing.reclaimCommand) }
                    Text("What you delete inside the Mac goes on taking room on this \(Device.name) until this is run. Empty the Mac's Trash, open Terminal, tap the button and press Return. It takes some minutes, and tries a small piece first to see that it works on this Mac. Room a snapshot still holds on to comes back when the snapshot is deleted. Needs the Mac's keyboard layout to be U.S.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Log") {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(stats.log.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        }
                    }
                    NavigationLink("All of It") { LogView() }
                }
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { stats.wantsLog = true }
        .onDisappear { stats.wantsLog = false }
        .onChange(of: stats.framesOut) { _ in helperRunning = Sharing.helperRunning }
    }
}
