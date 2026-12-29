import Foundation
import UIKit

/// How much RAM a Mac gets. The engine first asks the kernel to leave it out of iOSMac's footprint,
/// which is allowed once a debugger has attached (how JIT is turned on). If that is refused it uses
/// a file beside the disk: iOS's memory limit does not count a mapped file's pages either.
enum GuestMemory {
    /// Points the engine at the file (it is unlinked as soon as it is open) and returns the size that fits.
    static func prepare(_ mac: VirtualMac) -> UInt64 {
        let file = mac.directory.appendingPathComponent("ram.tmp")
        setenv("HV_RAM_FILE", file.path, 1)
        let free = (try? mac.directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? 0
        let room = free > 0 ? UInt64(max(free - (2 << 30), 0)) >> 20 : UInt64.max
        // The address space held for Mac apps since JIT came on would otherwise leave only ~2.5 GB in one piece.
        iosmac_ios_release_high_hold()
        let reach = iosmac_largest_mapping_mb()
        let ram = min(UInt64(mac.ramMB), room, reach > 512 ? reach - 512 : 0) / 512 * 512
        IOSMacLog.log("session", "guest RAM \(ram) MB (asked \(mac.ramMB), disk room \(room), largest mapping \(reach))")
        return ram
    }
}

/// machine.json in an exported folder (tools/export_ios.sh writes it).
private struct MachineFile: Codable {
    var name: String?
    var ecid: UInt64
    var seed: UInt64?
    var ramMB: Int?
    /// Everything else iOSMac keeps about it (an iOSMac export; Henge and tools/export_ios.sh leave it out).
    var settings: VirtualMac?
}

@MainActor
final class Machines: ObservableObject {
    static let shared = Machines()

    @Published private(set) var all: [VirtualMac] = []
    @Published private(set) var importing: String?
    @Published var lastError: String?

    /// The files an exported machine folder holds; its disk is disk.img, or disk.img.hvsparse (tools/export_ios.sh packs it).
    static let required = ["AVPBooter.vmapple2.bin", "auxiliary.bin", "machine.json"]
    static let packedDisk = "disk.img.hvsparse"

    nonisolated static func hasDisk(_ folder: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: folder.appendingPathComponent("disk.img").path)
            || fm.fileExists(atPath: folder.appendingPathComponent(packedDisk).path)
    }

    @Published private(set) var unpacked: Double = 0
    /// While a Mac is being exported: its name and how far along.
    @Published private(set) var exporting: String?
    @Published private(set) var exported: Double = 0
    /// The last finished export, ready to be moved out of iOSMac.
    @Published var lastExport: URL?
    /// What is being done to a Mac's disk (a snapshot, a copy), while it is.
    @Published private(set) var working: String?

    private init() {
        load()
        removeLeftovers()
        for mac in all { snapshots(of: mac).finishRestore() } // one iOSMac was closed in the middle of
    }

    /// The file the installer puts in a machine's folder once macOS is on its disk (it holds the release's name).
    nonisolated static let installedMarker = "installed"

    /// Downloads by builds before 0.3 kept a stopped download in the system's temporary files, where nothing could resume
    /// or delete it (#58): those go. Downloads now stay in Restore images as .part files and go on from there.
    private func removeOldTemporaryDownloads() {
        // And a restore image iOSMac was closed in the middle of copying in: up to 25 GB.
        for item in (try? FileManager.default.contentsOfDirectory(at: Installer.imageDirectory, includingPropertiesForKeys: nil)) ?? []
        where item.pathExtension == "incoming" { try? FileManager.default.removeItem(at: item) }
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: tmp.path) else { return }
        for name in names where name.hasPrefix("CFNetworkDownload_") && name.hasSuffix(".tmp") {
            try? FileManager.default.removeItem(at: tmp.appendingPathComponent(name))
        }
    }

    /// Machine folders nothing refers to (an install cut short by a crash or by quitting): their disks take real space.
    /// A folder whose install finished (iOSMac stopped before it was listed) is listed again instead, and nothing is
    /// removed when the list itself could not be read: every Mac would look unreferenced.
    private func removeLeftovers() {
        removeOldTemporaryDownloads()
        if listUnreadable { return }
        let known = Set(all.map(\.id))
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: Self.root, includingPropertiesForKeys: nil)) ?? []
        for item in items {
            guard let id = UUID(uuidString: item.lastPathComponent), !known.contains(id) else { continue }
            if fm.fileExists(atPath: item.appendingPathComponent(Self.installedMarker).path), let mac = Self.fromFolder(item, id: id) {
                all.append(mac)
                save()
                try? fm.removeItem(at: item.appendingPathComponent("restore"))
                IOSMacLog.log("machines", "\(mac.name) finished installing but was not listed: listed again")
                continue
            }
            IOSMacLog.log("machines", "removing the unfinished machine \(id)")
            try? fm.removeItem(at: item)
        }
    }

    /// A Mac as its own folder tells of it, if that has a Mac in it.
    private static func fromFolder(_ folder: URL, id: UUID) -> VirtualMac? {
        let fm = FileManager.default, disk = folder.appendingPathComponent("disk.img")
        guard fm.fileExists(atPath: disk.path), let data = try? Data(contentsOf: folder.appendingPathComponent("machine.json")),
              let info = try? JSONDecoder().decode(MachineFile.self, from: data) else { return nil }
        var mac = info.settings ?? VirtualMac(name: "Mac", ecid: info.ecid, seed: 0, ramMB: Device.suggestedRAMGB * 1024, diskBytes: 0)
        mac.id = id
        mac.name = info.name ?? mac.name
        mac.ecid = info.ecid
        mac.seed = info.seed ?? 0
        mac.ramMB = info.ramMB ?? mac.ramMB
        mac.diskBytes = (try? fm.attributesOfItem(atPath: disk.path)[.size] as? Int64) ?? 64 << 30
        if mac.osName == nil {
            let os = (try? String(contentsOf: folder.appendingPathComponent(installedMarker), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            mac.osName = os.isEmpty ? nil : os
        }
        if mac.screenWidth == nil { (mac.screenWidth, mac.screenHeight) = Device.fittingScreen }
        return mac
    }

    nonisolated static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Machines", isDirectory: true)
    }
    nonisolated static func directory(for id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    /// Where Finder file sharing puts what the user drops on iOSMac.
    nonisolated static var inbox: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    /// Folders dropped into iOSMac's Documents over Finder (or the Files app) that look like
    /// an exported machine are moved in. A move, not a copy: a disk image is tens of gigabytes.
    func collectImports() {
        Task { await collect() }
    }

    private func collect() async {
        guard importing == nil, let items = try? FileManager.default.contentsOfDirectory(at: Self.inbox, includingPropertiesForKeys: nil) else { return }
        for folder in items where Self.hasDisk(folder) && Self.required.allSatisfy({ FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }) {
            await adopt(folder, move: true)
        }
    }

    /// A folder chosen in the Files picker: copied (it may be on another volume).
    func importFolder(_ folder: URL) {
        Task {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            await adopt(folder, move: false)
        }
    }

    private func adopt(_ folder: URL, move: Bool) async {
        do {
            let data = try Data(contentsOf: folder.appendingPathComponent("machine.json"))
            let info = try JSONDecoder().decode(MachineFile.self, from: data)
            let missing = Self.required.filter { !FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
            guard missing.isEmpty, Self.hasDisk(folder) else { throw message("The folder is missing \((missing + (Self.hasDisk(folder) ? [] : ["disk.img"])).joined(separator: ", ")).") }
            var mac = info.settings ?? VirtualMac(name: folder.lastPathComponent, ecid: info.ecid, seed: 0, ramMB: 2048, diskBytes: 0)
            mac.id = UUID()
            mac.name = info.name ?? mac.name
            mac.ecid = info.ecid
            mac.seed = info.seed ?? 0
            mac.ramMB = info.ramMB ?? mac.ramMB
            mac.added = Date()
            mac.lastUsed = nil
            importing = mac.name
            unpacked = 0
            let dest = mac.directory
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: dest, withIntermediateDirectories: true)
                excludeFromBackup()
                // Copies of the small files even when moving: until the disk is across, the folder has to stay a whole Mac.
                for name in ["AVPBooter.vmapple2.bin", "auxiliary.bin", "machine.json"] {
                    try fm.copyItem(at: folder.appendingPathComponent(name), to: dest.appendingPathComponent(name))
                }
                let disk = folder.appendingPathComponent("disk.img"), packed = folder.appendingPathComponent(Self.packedDisk)
                let target = mac.disk
                if fm.fileExists(atPath: disk.path) {
                    // Off the main thread: from another volume it is a copy of tens of gigabytes.
                    try await Task.detached {
                        if move { try FileManager.default.moveItem(at: disk, to: target) } else { try FileManager.default.copyItem(at: disk, to: target) }
                    }.value
                } else {
                    let ok = await Task.detached { () -> Bool in
                        hv_sparse_unpack(packed.path, target.path, { done, total, _ in
                            let fraction = Double(done) / Double(max(total, 1))
                            Task { @MainActor in Machines.shared.unpacked = fraction }
                        }, nil) == 0
                    }.value
                    guard ok else { throw message("The packed disk could not be unpacked (not enough space?). \(folder.lastPathComponent) is as it was.") }
                }
            } catch {
                try? fm.removeItem(at: dest) // the disk is the last to come, so nothing of the folder's is lost with it
                throw error
            }
            if move { try? fm.removeItem(at: folder) }
            mac.diskBytes = (try? fm.attributesOfItem(atPath: mac.disk.path)[.size] as? Int64) ?? 0
            all.append(mac)
            save()
            IOSMacLog.log("machines", "imported \(mac.name) (ECID \(mac.ecid), \(mac.diskBytes >> 30) GB disk)")
        } catch {
            lastError = error.localizedDescription
            IOSMacLog.log("machines", "import of \(folder.lastPathComponent) failed: \(error.localizedDescription)")
        }
        importing = nil
    }

    /// Makes a folder "Bring in a Mac" can read back (the same files tools/export_ios.sh writes),
    /// in Documents/Exports, which the Files app can reach. Deleting iOSMac deletes that folder too,
    /// so it has to be moved out of iOSMac before a reinstall that replaces the app's data.
    func export(_ mac: VirtualMac) {
        guard exporting == nil, importing == nil else { return }
        exporting = mac.name
        exported = 0
        lastExport = nil
        lastError = nil
        UIApplication.shared.isIdleTimerDisabled = true // a locked screen would suspend the app mid-way
        Task {
            defer {
                exporting = nil
                UIApplication.shared.isIdleTimerDisabled = false
            }
            do { lastExport = try await writeExport(mac) } catch {
                lastError = error.localizedDescription
                IOSMacLog.log("machines", "export of \(mac.name) failed: \(error.localizedDescription)")
            }
        }
    }

    private func writeExport(_ mac: VirtualMac) async throws -> URL {
        let fm = FileManager.default
        let exports = Self.inbox.appendingPathComponent("Exports", isDirectory: true)
        let safeName = mac.name.replacingOccurrences(of: "/", with: "-")
        let final = exports.appendingPathComponent(safeName, isDirectory: true)
        // Not under its final name until it is whole, so a cut-short export can't be mistaken for a Mac.
        let partial = exports.appendingPathComponent(safeName + ".partial", isDirectory: true)
        try? fm.removeItem(at: partial)
        let used = (try? mac.disk.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0
        let free = (try? Self.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0
        let needed = Int64(used) + (256 << 20)
        if free > 0 && free < needed {
            throw message("Exporting \(mac.name) needs about \(ByteText.string(UInt64(needed))) free; this \(Device.name) has \(ByteText.string(UInt64(free))). Deleting a downloaded macOS installer (Install macOS, swipe it) frees about 16 GB.")
        }
        try? fm.removeItem(at: final) // only now: until there is room for the new one, the last export stays
        try fm.createDirectory(at: partial, withIntermediateDirectories: true)
        do {
            try fm.copyItem(at: mac.rom, to: partial.appendingPathComponent("AVPBooter.vmapple2.bin"))
            try fm.copyItem(at: mac.aux, to: partial.appendingPathComponent("auxiliary.bin"))
            let info = MachineFile(name: mac.name, ecid: mac.ecid, seed: mac.seed, ramMB: mac.ramMB, settings: mac)
            try JSONEncoder().encode(info).write(to: partial.appendingPathComponent("machine.json"))
            let source = mac.disk.path, target = partial.appendingPathComponent(Self.packedDisk).path
            let ok = await Task.detached { () -> Bool in
                hv_sparse_pack_progress(source, target, { done, total, _ in
                    let fraction = Double(done) / Double(max(total, 1))
                    Task { @MainActor in Machines.shared.exported = fraction }
                }, nil) == 0
            }.value
            guard ok else { throw message("The disk could not be written (not enough space?).") }
            try fm.moveItem(at: partial, to: final)
        } catch {
            try? fm.removeItem(at: partial)
            throw error
        }
        IOSMacLog.log("machines", "exported \(mac.name) to \(final.path)")
        return final
    }

    /// A machine made here (the installer), already in its directory.
    func add(_ mac: VirtualMac) {
        all.removeAll { $0.id == mac.id }
        all.append(mac)
        save()
    }

    func update(_ mac: VirtualMac) {
        guard let i = all.firstIndex(where: { $0.id == mac.id }) else { return }
        all[i] = mac
        save()
    }

    // MARK: Snapshots and copies

    nonisolated func snapshots(of mac: VirtualMac) -> SnapshotStore { SnapshotStore(machine: mac.directory, clone: Cloning.clone) }

    /// Whether a Mac may have its files open: nothing may touch any disk then. (One Mac runs at a time.)
    var engineBusy: Bool { [1, 3, 4].contains(iosmac_vm_state()) }

    /// Does something to a Mac's disk, off the main thread, with nothing else going on; says in lastError if it fails.
    private func work(_ what: String, _ body: @escaping () throws -> Void) async -> Bool {
        guard working == nil, exporting == nil, importing == nil else { lastError = "iOSMac is still busy with a Mac's disk."; return false }
        guard !engineBusy else { lastError = "Shut the running Mac down first."; return false }
        working = what
        lastError = nil
        defer { working = nil }
        do {
            try await Task.detached(priority: .userInitiated) { try body() }.value
            IOSMacLog.log("machines", "\(what): done")
            return true
        } catch {
            lastError = error.localizedDescription
            IOSMacLog.log("machines", "\(what): \(error.localizedDescription)")
            return false
        }
    }

    func takeSnapshot(of mac: VirtualMac, name: String) async {
        let store = snapshots(of: mac)
        _ = await work("Taking a snapshot") { try store.take(name: name, osName: mac.osName) }
    }

    func restore(_ snapshot: Snapshot, to mac: VirtualMac) async {
        let store = snapshots(of: mac)
        guard await work("Going back to \(snapshot.name)", {
            InstantResume.discard(for: mac) // it is for the disk that goes away
            try store.restore(snapshot)
        }) else { return }
        if let os = snapshot.osName, var now = all.first(where: { $0.id == mac.id }) {
            now.osName = os
            update(now)
        }
    }

    func deleteSnapshot(_ snapshot: Snapshot, of mac: VirtualMac) async {
        let store = snapshots(of: mac)
        _ = await work("Deleting a snapshot") { try store.delete(snapshot) }
    }

    /// Another Mac that starts out the same, sharing the disk's blocks until either changes them.
    func duplicate(_ mac: VirtualMac) async {
        var copy = mac
        copy.id = UUID()
        copy.added = Date()
        copy.lastUsed = nil
        let names = Set(all.map(\.name))
        copy.name = "\(mac.name) copy"
        var n = 2
        while names.contains(copy.name) { copy.name = "\(mac.name) copy \(n)"; n += 1 }
        let made = copy
        let ok = await work("Copying \(mac.name)") {
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: made.directory, withIntermediateDirectories: true)
                try Cloning.clone(mac.rom, made.rom)
                try Cloning.clone(mac.aux, made.aux)
                try Cloning.clone(mac.disk, made.disk)
                try? fm.copyItem(at: MacPreview.file(for: mac), to: MacPreview.file(for: made))
                let info = MachineFile(name: made.name, ecid: made.ecid, seed: made.seed, ramMB: made.ramMB, settings: made)
                try JSONEncoder().encode(info).write(to: made.directory.appendingPathComponent("machine.json"))
            } catch {
                try? fm.removeItem(at: made.directory)
                throw error
            }
        }
        if ok { add(made) }
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: Self.directory(for: id))
        all.removeAll { $0.id == id }
        save()
    }

    private var listURL: URL { Self.root.appendingPathComponent("machines.json") }

    /// Disk images are tens of gigabytes: keep them out of iCloud and computer backups.
    private func excludeFromBackup() { Self.excludeFromBackup(Self.root) }

    nonisolated static func excludeFromBackup(_ dir: URL) {
        var url = dir
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    /// machines.json is there but did not decode (damaged, or written by a newer iOSMac).
    private var listUnreadable = false
    private var listRebuilt = false

    private func load() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: listURL.path) else { return }
        guard let data = try? Data(contentsOf: listURL) else {
            // There, but not readable now (the device has not been unlocked since it started): nothing is touched.
            listUnreadable = true
            IOSMacLog.log("machines", "machines.json could not be opened: no machine folder is removed")
            return
        }
        if let list = try? JSONDecoder().decode([VirtualMac].self, from: data) {
            all = list.filter { fm.fileExists(atPath: $0.disk.path) }
            return
        }
        // Damaged, or written by a newer iOSMac. The next save would replace it with a list of nothing, and every Mac
        // would then be taken for a leftover: it is put aside, and the Macs are listed from their own folders.
        listUnreadable = true
        let aside = Self.root.appendingPathComponent("machines-unreadable.json")
        try? fm.removeItem(at: aside)
        try? fm.moveItem(at: listURL, to: aside)
        for item in (try? fm.contentsOfDirectory(at: Self.root, includingPropertiesForKeys: nil)) ?? [] {
            if let id = UUID(uuidString: item.lastPathComponent), let mac = Self.fromFolder(item, id: id) { all.append(mac) }
        }
        IOSMacLog.log("machines", "machines.json (\(data.count) bytes) could not be read: \(all.count) Macs listed from their folders")
        if !all.isEmpty { save() }
    }

    private func save() {
        // Not over a list that could not be opened a moment ago: what is in it is not known here.
        if listUnreadable && FileManager.default.fileExists(atPath: listURL.path) && !listRebuilt { return }
        listRebuilt = true
        try? FileManager.default.createDirectory(at: Self.root, withIntermediateDirectories: true)
        excludeFromBackup()
        if let data = try? JSONEncoder().encode(all) { try? data.write(to: listURL, options: .atomic) }
    }

    private func message(_ text: String) -> NSError {
        NSError(domain: "iOSMac", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
    }
}
