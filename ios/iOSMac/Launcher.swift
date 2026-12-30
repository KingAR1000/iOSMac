import SwiftUI
import AppIntents

/// Starting a Mac from outside the Home screen: a link (iosmac://start?name=Work), Shortcuts, Siri or the Action button.
/// RootView does the starting, once JIT is on.
@MainActor
final class Launcher: ObservableObject {
    static let shared = Launcher()

    @Published private(set) var request: UUID?

    /// name nil: the Mac used last.
    func ask(for name: String?) {
        let all = Machines.shared.all
        let mac: VirtualMac?
        if let name {
            mac = all.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        } else {
            mac = all.max { ($0.lastUsed ?? $0.added) < ($1.lastUsed ?? $1.added) }
        }
        guard let mac else {
            Machines.shared.lastError = name.map { "There is no Mac called \($0)." } ?? "There is no Mac to start yet."
            return
        }
        ask(for: mac.id)
    }

    func askForLast() { ask(for: nil as String?) }

    func ask(for id: UUID) {
        IOSMacLog.log("app", "asked to start a Mac from outside")
        request = id
    }

    /// Waits for JIT, asking for it if it is off, and gives the Mac to start; nil if there is nothing to start after all.
    func ready() async -> VirtualMac? {
        guard let id = request else { return nil }
        defer { if request == id { request = nil } } // another may have been asked for meanwhile
        if !JITBootstrap.ready {
            for _ in 0..<20 where !JITBootstrap.ready { try? await Task.sleep(nanoseconds: 100_000_000) } // it may just be coming on
            if !JITBootstrap.ready { JITCoordinator.shared.enable() }
        }
        for _ in 0..<600 where !JITBootstrap.ready {
            if Task.isCancelled { return nil }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        guard JITBootstrap.ready else {
            Machines.shared.lastError = "JIT did not come on, so the Mac was not started."
            return nil
        }
        return Machines.shared.all.first { $0.id == id }
    }
}

// MARK: Shortcuts

struct MacEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Mac"
    static var defaultQuery = MacQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct MacQuery: EntityStringQuery {
    @MainActor private func all() -> [MacEntity] { Machines.shared.all.map { MacEntity(id: $0.id, name: $0.name) } }

    func entities(for identifiers: [UUID]) async throws -> [MacEntity] { await all().filter { identifiers.contains($0.id) } }
    func entities(matching string: String) async throws -> [MacEntity] { await all().filter { $0.name.localizedCaseInsensitiveContains(string) } }
    func suggestedEntities() async throws -> [MacEntity] { await all() }
}

struct StartMacIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Mac"
    static var description = IntentDescription("Opens iOSMac and starts a Mac, turning JIT on first if it can.")
    static var openAppWhenRun = true

    @Parameter(title: "Mac", description: "The Mac to start. Without one, the one used last.")
    var mac: MacEntity?

    @MainActor func perform() async throws -> some IntentResult {
        if let mac { Launcher.shared.ask(for: mac.id) } else { Launcher.shared.askForLast() }
        return .result()
    }
}

struct IOSMacShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartMacIntent(), phrases: ["Start my Mac in \(.applicationName)", "Start \(.applicationName)"],
                    shortTitle: "Start Mac", systemImageName: "play.fill")
    }
}
