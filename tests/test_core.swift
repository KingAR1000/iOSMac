import Foundation

/// The app's logic that needs no iOS (ios/iOSMac/Core), on any computer with Swift.
var checks = 0, failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAIL test_core.swift:\(line): \(what)") }
}

func ports() {
    let ssh = PortForward(devicePort: 2222, macPort: 22), web = PortForward(devicePort: 8080, macPort: 80, lan: true)
    check(PortForward.spec([ssh, web]) == "2222:22,*8080:80", "spec")
    check(PortForward.spec([]) == "", "none")
    check(ssh.problem(among: [ssh, web]) == nil, "a rule is no clash with itself")
    check(PortForward(devicePort: 2222, macPort: 80).problem(among: [ssh]) != nil, "a clash")
    check(PortForward(devicePort: 22, macPort: 22).problem(among: []) != nil, "iOS's own ports")
    check(PortForward(devicePort: 70000, macPort: 22).problem(among: []) != nil && PortForward(devicePort: 5000, macPort: 0).problem(among: []) != nil, "out of range")
    check(PortForward.spec([ssh, PortForward(devicePort: 2222, macPort: 80), PortForward(devicePort: 1, macPort: 1)]) == "2222:22", "bad ones are left out")
    let many = (0..<30).map { PortForward(devicePort: 3000 + $0, macPort: 22) }
    check(PortForward.spec(many).split(separator: ",").count == PortForward.limit, "no more than the engine takes")
    for s in PortForward.suggestions { check(PortForward(devicePort: s.devicePort, macPort: s.macPort).problem(among: []) == nil, s.name) }
}

func profiles() {
    for p in PerformanceProfile.allCases where p != .custom { check(PerformanceProfile(p.values!) == p, "\(p) is told from the others") }
    check(PerformanceProfile(.init(hz: 60, wfiSpin: true, fastFlush: false)) == .custom, "anything else is custom")
}

func keys() {
    let all = MacShortcut.groups.flatMap(\.shortcuts)
    check(Set(all.map(\.id)).count == all.count, "shortcuts have their own names")
    check(all.allSatisfy { !$0.keys.isEmpty && Set($0.keys).count == $0.keys.count && $0.keys.allSatisfy { $0 > 0 && $0 < 256 } }, "keys the engine knows")
    check(KeyRowPage.function(1) == 59 && KeyRowPage.function(10) == 68 && KeyRowPage.function(11) == 87 && KeyRowPage.function(12) == 88, "function keys")
    var page = KeyRowPage.modifiers
    for _ in KeyRowPage.allCases { page = page.next }
    check(page == .modifiers, "fn comes round")
}

func links() {
    check(DeepLink(URL(string: "iosmac://start")!) == .start(name: nil), "the last one")
    check(DeepLink(URL(string: "iosmac://start?name=My%20Mac")!) == .start(name: "My Mac"), "by name")
    check(DeepLink(URL(string: "iosmac://start?name=")!) == .start(name: nil), "an empty name")
    check(DeepLink(URL(string: "iosmac://")!) == nil && DeepLink(URL(string: "https://start")!) == nil && DeepLink(URL(string: "iosmac://erase")!) == nil, "nothing else")
    for name in ["Mac", "Kim's & Co. #1?", "仕事", "a+b=c"] {
        check(DeepLink.url(startingMacNamed: name).flatMap(DeepLink.init) == .start(name: name), "\(name) there and back")
    }
}

func images() {
    let zip = Data([0x50, 0x4b, 3, 4, 0, 0])
    check(RestoreImageName.title("UniversalMac_15.6.1_24G90_Restore.ipsw") == "macOS 15.6.1", "Apple's name")
    check(RestoreImageName.title("mine.ipsw") == "mine", "another")
    check(RestoreImageName.problem("UniversalMac_15.6.1_24G90_Restore.ipsw", head: zip) == nil, "good")
    check(RestoreImageName.problem("iPhone18,1_26.0_Restore.ipsw", head: zip) != nil, "an iPhone's")
    check(RestoreImageName.problem("UniversalMac.ipsw", head: Data("<html>".utf8)) != nil, "a web page")
    check(RestoreImageName.problem("x.ipsw", head: Data()) != nil, "empty")
    check(!RestoreImageName.id("../../etc/a:b.ipsw").contains("/"), "no way out of the folder")
}

func gamepad() {
    for mode in [GamepadMode.pointer, .game] {
        for c in GamepadMapping.Control.allCases { check(GamepadMapping.action(c, mode: mode) != nil, "\(c) in \(mode)") }
    }
    check(GamepadMapping.Control.allCases.allSatisfy { GamepadMapping.action($0, mode: .off) == nil }, "off is off")
    check(GamepadMapping.walkKeys(x: 0, y: 1) == [17] && GamepadMapping.walkKeys(x: -1, y: -1) == [31, 30] && GamepadMapping.walkKeys(x: 0.2, y: 0.1).isEmpty, "W A S D")
    let rest = GamepadMapping.speed(x: 0.05, y: 0.05, full: 100), right = GamepadMapping.speed(x: 1, y: 0, full: 100)
    check(rest == (0, 0), "a stick at rest is never quite centred")
    check(abs(right.x - 100) < 0.01 && right.y == 0, "all the way")
    let corner = GamepadMapping.speed(x: 1, y: 1, full: 100)
    check(abs((corner.x * corner.x + corner.y * corner.y).squareRoot() - 100) < 0.01, "a corner is no faster")
    check(GamepadMapping.speed(x: .nan, y: 0, full: 100) == (0, 0), "NaN")
    var steps = StepAccumulator(), sum: Int32 = 0
    for _ in 0..<100 { sum += steps.add(0.25, -0.25).x }
    check(sum == 25, "small moves add up: \(sum)")
    check(steps.add(.infinity, 0) == (0, 0), "infinity")
}

func redaction() {
    let raw = """
    imported Kim's Mac (ECID 12345678901, 64 GB disk) from /Users/kim/x
    0x01 mac address AA:bb:cc:01:02:03, serial C02ABCDEFG1, ECID: 0x00ABCDEF at 12:30:45
    folder 01234567-89AB-CDEF-0123-456789ABCDEF, kim@example.com, 60 blocks/s
    """
    let clean = LogRedaction.clean(raw, names: ["Kim's Mac"])
    for secret in ["Kim", "kim", "12345678901", "AA:bb", "C02ABCDEFG1", "ABCDEF", "01234567"] { check(!clean.contains(secret), "\(secret) is still in: \(clean)") }
    check(clean.contains("64 GB disk") && clean.contains("12:30:45") && clean.contains("60 blocks/s"), "the rest stays: \(clean)")
    check(LogRedaction.clean("the Mac runs on", names: ["Mac"]) == "the Mac runs on", "a plain name says nothing")
}

func snapshots() throws {
    let fm = FileManager.default
    let mac = fm.temporaryDirectory.appendingPathComponent("iosmac-core-\(UUID().uuidString)")
    try fm.createDirectory(at: mac, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: mac) }
    let disk = mac.appendingPathComponent("disk.img"), aux = mac.appendingPathComponent("auxiliary.bin")
    func write(_ text: String) throws { try Data("disk \(text)".utf8).write(to: disk); try Data("aux \(text)".utf8).write(to: aux) }
    func state() -> String { ((try? String(contentsOf: disk, encoding: .utf8)) ?? "-") + ", " + ((try? String(contentsOf: aux, encoding: .utf8)) ?? "-") }
    func leftovers() -> [String] { ((try? fm.contentsOfDirectory(atPath: mac.path)) ?? []).filter { !["disk.img", "auxiliary.bin", "snapshots", "preview.jpg"].contains($0) } }
    var failAt = -1, clones = 0
    let store = SnapshotStore(machine: mac) { from, to in
        clones += 1
        if clones == failAt { throw CocoaError(.fileWriteOutOfSpace) }
        try fm.copyItem(at: from, to: to)
    }
    check(store.all().isEmpty, "none yet")
    try write("one")
    let first = try store.take(name: "First", osName: "macOS 15", date: Date(timeIntervalSince1970: 1000))
    try write("two")
    let second = try store.take(name: "Second", date: Date(timeIntervalSince1970: 2000))
    check(store.all().map(\.name) == ["Second", "First"], "newest first")
    try write("three")
    try store.restore(first)
    check(state() == "disk one, aux one", "back to the first: \(state())")
    check(leftovers().isEmpty, "nothing left over: \(leftovers())")
    try store.restore(second)
    check(state() == "disk two, aux two", "and on to the second")
    check(store.all().count == 2, "a restore keeps the snapshots")

    // Out of space at each copy: the Mac is as it was.
    for n in 1...2 {
        clones = 0; failAt = n
        check((try? store.restore(first)) == nil, "a failed copy is reported")
        check(state() == "disk two, aux two" && leftovers().isEmpty, "untouched after failing at \(n): \(state()) \(leftovers())")
        clones = 0
        check((try? store.take(name: "Broken")) == nil && store.all().count == 2, "no half snapshot")
        check(((try? fm.contentsOfDirectory(atPath: store.folder.path)) ?? []).count == 2, "nor its files")
    }
    failAt = -1

    // Closed after the mark, with one file moved: the next launch moves the other.
    try Data("aux one".utf8).write(to: mac.appendingPathComponent("auxiliary.bin.restoring"))
    try Data("disk one".utf8).write(to: disk)
    try Data().write(to: mac.appendingPathComponent("restore.commit"))
    store.finishRestore()
    check(state() == "disk one, aux one" && leftovers().isEmpty, "completed: \(state())")
    // Closed before it: the copies go.
    try Data("disk x".utf8).write(to: mac.appendingPathComponent("disk.img.restoring"))
    store.finishRestore()
    check(state() == "disk one, aux one" && leftovers().isEmpty, "given up: \(state())")

    try store.retitle(first, as: "Clean")
    check(store.all().last?.name == "Clean", "renamed")
    try fm.removeItem(at: store.directory(second).appendingPathComponent("auxiliary.bin"))
    check(store.all().map(\.name) == ["Clean"], "one missing a file is no snapshot")
    try store.delete(first)
    check(store.all().isEmpty, "deleted")
}

@main struct CoreTests {
    static func main() throws {
        ports(); profiles(); keys(); links(); images(); gamepad(); redaction()
        try snapshots()
        print("\(failures == 0 ? "ok" : "FAIL"): \(checks) checks, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
