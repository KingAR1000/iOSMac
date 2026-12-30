import Foundation

/// Links into iOSMac: iosmac://start opens the Mac used last, iosmac://start?name=Work the one called Work.
/// A bare iosmac:// only brings iOSMac to the front (LocalDevVPN and StikDebug come back that way).
enum DeepLink: Equatable {
    case start(name: String?)

    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "iosmac", url.host?.lowercased() == "start" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let name = items.first { $0.name == "name" }?.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self = .start(name: name.isEmpty ? nil : name)
    }

    /// The link that starts a Mac.
    static func url(startingMacNamed name: String) -> URL? {
        var c = URLComponents()
        c.scheme = "iosmac"
        c.host = "start"
        c.queryItems = [URLQueryItem(name: "name", value: name)]
        return c.url
    }
}
