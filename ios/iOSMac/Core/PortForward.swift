import Foundation

/// A port of this device that leads to one of the Mac's (host/net_slirp.h).
struct PortForward: Codable, Hashable, Identifiable {
    var id = UUID()
    var devicePort: Int
    var macPort: Int
    /// Reachable from other devices on the network. Off: only from apps on this device.
    var lan = false

    /// What the usual ones are for. iOS keeps ports below 1024 to itself, so these start above.
    struct Suggestion: Identifiable {
        let name: String, devicePort: Int, macPort: Int
        var id: String { name }
    }
    static let suggestions = [
        Suggestion(name: "SSH", devicePort: 2222, macPort: 22), Suggestion(name: "Screen Sharing", devicePort: 5901, macPort: 5900),
        Suggestion(name: "Web server", devicePort: 8080, macPort: 80), Suggestion(name: "File Sharing", devicePort: 4450, macPort: 445),
    ]

    static func name(ofMacPort port: Int) -> String? { suggestions.first { $0.macPort == port }?.name }

    /// The most a Mac can have (HV_NET_FORWARDS).
    static let limit = 16

    /// What is wrong with it, among the others of its Mac.
    func problem(among all: [PortForward]) -> String? {
        guard (1...65535).contains(macPort) else { return "The Mac's port goes from 1 to 65535." }
        guard (1024...65535).contains(devicePort) else { return "This device's port goes from 1024 to 65535: iOS keeps the lower ones." }
        if all.contains(where: { $0.id != id && $0.devicePort == devicePort }) { return "Port \(devicePort) is already used by another rule." }
        return nil
    }

    /// As the engine takes them: "2222:22,*8080:80". Rules with a problem are left out.
    static func spec(_ all: [PortForward]) -> String {
        var seen = Set<Int>()
        return all.filter { $0.problem(among: [$0]) == nil && seen.insert($0.devicePort).inserted }
            .prefix(limit).map { "\($0.lan ? "*" : "")\($0.devicePort):\($0.macPort)" }.joined(separator: ",")
    }
}
