import Foundation

/// A Mac's disk as it was at one moment, kept beside it. On APFS a clone takes no room of its own at first: the two
/// share every block until one of them writes to it.
struct Snapshot: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var date = Date()
    var osName: String?
}

/// Snapshots of the Mac whose files are in `machine`. Foundation only, so the tests run anywhere (tests/test_core.swift).
struct SnapshotStore {
    let machine: URL
    /// Copies a file without taking its room twice, or throws. The app's is clonefile (Cloning.swift).
    let clone: (URL, URL) throws -> Void

    /// What makes up the state of a Mac: macOS's disk, and the storage that says how to start it. They only fit together.
    static let files = ["disk.img", "auxiliary.bin"]

    private var fm: FileManager { .default }
    var folder: URL { machine.appendingPathComponent("snapshots", isDirectory: true) }
    func directory(_ s: Snapshot) -> URL { folder.appendingPathComponent(s.id.uuidString, isDirectory: true) }
    func preview(_ s: Snapshot) -> URL { directory(s).appendingPathComponent("preview.jpg") }

    /// The whole ones, newest first. One without its description was cut short.
    func all() -> [Snapshot] {
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return items.compactMap { item -> Snapshot? in
            guard let data = try? Data(contentsOf: item.appendingPathComponent("snapshot.json")),
                  let s = try? JSONDecoder().decode(Snapshot.self, from: data), s.id.uuidString == item.lastPathComponent,
                  Self.files.allSatisfy({ fm.fileExists(atPath: item.appendingPathComponent($0).path) }) else { return nil }
            return s
        }.sorted { $0.date > $1.date }
    }

    @discardableResult
    func take(name: String, osName: String? = nil, date: Date = Date()) throws -> Snapshot {
        let s = Snapshot(name: name, date: date, osName: osName)
        let dir = directory(s)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            for file in Self.files { try clone(machine.appendingPathComponent(file), dir.appendingPathComponent(file)) }
            let shown = machine.appendingPathComponent("preview.jpg")
            if fm.fileExists(atPath: shown.path) { try? fm.copyItem(at: shown, to: dir.appendingPathComponent("preview.jpg")) }
            try JSONEncoder().encode(s).write(to: dir.appendingPathComponent("snapshot.json"), options: .atomic) // last: now it counts
        } catch {
            try? fm.removeItem(at: dir)
            throw error
        }
        return s
    }

    func retitle(_ s: Snapshot, as name: String) throws {
        var renamed = s
        renamed.name = name
        try JSONEncoder().encode(renamed).write(to: directory(s).appendingPathComponent("snapshot.json"), options: .atomic)
    }

    func delete(_ s: Snapshot) throws { try fm.removeItem(at: directory(s)) }

    private var commit: URL { machine.appendingPathComponent("restore.commit") }
    private func incoming(_ file: String) -> URL { machine.appendingPathComponent(file + ".restoring") }

    /// Puts a snapshot's files in the place of the Mac's. Whatever happens on the way, the Mac is left whole, as it was
    /// or as it was then: the copies are made first, and once the mark is there finishRestore() completes the move.
    func restore(_ s: Snapshot) throws {
        finishRestore()
        do {
            for file in Self.files { try clone(directory(s).appendingPathComponent(file), incoming(file)) }
            try Data(s.id.uuidString.utf8).write(to: commit, options: .atomic)
        } catch {
            finishRestore()
            throw error
        }
        finishRestore()
        let shown = machine.appendingPathComponent("preview.jpg")
        if fm.fileExists(atPath: preview(s).path) {
            try? fm.removeItem(at: shown)
            try? fm.copyItem(at: preview(s), to: shown)
        }
        guard !fm.fileExists(atPath: commit.path) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Completes a restore iOSMac was closed in the middle of, or clears away one that had not got to its mark.
    func finishRestore() {
        let committed = fm.fileExists(atPath: commit.path)
        var done = true
        for file in Self.files where fm.fileExists(atPath: incoming(file).path) {
            if committed {
                let target = machine.appendingPathComponent(file)
                done = rename(incoming(file).path, target.path) == 0 && done // replaces it in one step
            } else {
                try? fm.removeItem(at: incoming(file))
            }
        }
        if committed && done { try? fm.removeItem(at: commit) }
    }
}
