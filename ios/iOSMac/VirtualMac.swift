import Foundation

// From JacobSalih/iDream (GPL-2.0), which aggregates the community forks of this repository.
// Trimmed to the identity alone: the portable/external-drive and memory parts of iDream's copy
// belong to later stages and are not here.

enum MacHardwareIdentity {
    struct Preset: Identifiable, Hashable {
        let id: String
        let title: String
        let productName: String
        let modelID: String
        let boardID: String
        let chipName: String
    }

    static let defaultProductName = "MacBook Pro 14-inch"
    static let defaultModelID = "Mac17,13"
    static let defaultBoardID = "J714AP"
    static let defaultChipName = "Apple M5 Pro"

    static let presets: [Preset] = [
        Preset(id: "pro14m5p", title: "Pro 14\" M5 Pro", productName: "MacBook Pro 14-inch", modelID: "Mac17,13", boardID: "J714AP", chipName: "Apple M5 Pro"),
        Preset(id: "studio", title: "Mac Studio", productName: "Mac Studio", modelID: "Mac13,1", boardID: "J375cAP", chipName: "Apple M1 Max"),
        Preset(id: "mini", title: "Mac mini", productName: "Mac mini", modelID: "Macmini9,1", boardID: "J274AP", chipName: "Apple M1"),
        Preset(id: "imac24", title: "iMac 24\"", productName: "iMac", modelID: "iMac21,1", boardID: "J456AP", chipName: "Apple M1")
    ]

    private static let appleChars = Array("0123456789ABCDEFGHJKLMNPQRSTUVWXYZ")
    private static let serialPrefixes = ["C02", "FVF", "G8W", "H0Y", "W80", "Y02"]
    private static let appleOUIs: [[UInt8]] = [
        [0x3C, 0x22, 0xFB],
        [0xA4, 0x83, 0xE7],
        [0xF0, 0x18, 0x98],
        [0x88, 0x66, 0x5A],
        [0x14, 0x7D, 0xDA],
        [0xAC, 0xBC, 0x32]
    ]

    static func generateSerial() -> String {
        let prefix = serialPrefixes.randomElement() ?? "C02"
        var result = prefix
        for _ in 0..<7 {
            result.append(appleChars.randomElement() ?? "X")
        }
        return result
    }

    private static func appleValue(_ character: Character) -> Int? {
        appleChars.firstIndex(of: character)
    }

    static func isValidMLB(_ value: String, serial: String? = nil) -> Bool {
        let mlb = value.uppercased()
        guard mlb.count == 17,
              mlb.allSatisfy({ appleValue($0) != nil }) else { return false }
        if let serial {
            let cleanSerial = serial.uppercased().filter { appleValue($0) != nil }
            if cleanSerial.count >= 5 && !mlb.hasPrefix(String(cleanSerial.prefix(5))) {
                return false
            }
        }
        var sum = 0
        for (index, character) in mlb.enumerated() {
            guard let value = appleValue(character) else { return false }
            sum += ((index & 1) == (mlb.count & 1) ? 3 : 1) * value
        }
        return sum % 34 == 0
    }

    private static func mlbCheckCharacter(_ prefix16: String) -> Character {
        var sum = 0
        for (index, character) in prefix16.enumerated() {
            sum += ((index & 1) == 1 ? 3 : 1) * (appleValue(character) ?? 0)
        }
        return appleChars[(34 - sum % 34) % 34]
    }

    static func generateMLB(serial: String = "", boardID: String = defaultBoardID) -> String {
        let cleanSerial = serial.uppercased().filter { appleValue($0) != nil }
        let head5 = cleanSerial.count >= 5
            ? String(cleanSerial.prefix(5))
            : ((serialPrefixes.randomElement() ?? "C02") + "FE")
        let cleanBoard = boardID.uppercased().filter { appleValue($0) != nil }
        let boardTag = String((cleanBoard + "J714").prefix(4))
        var mid = ""
        for _ in 0..<7 {
            mid.append(appleChars.randomElement() ?? "M")
        }
        let base16 = head5 + String(mid.prefix(2)) + boardTag + String(mid.suffix(5))
        return base16 + String(mlbCheckCharacter(base16))
    }

    static func generateMacAddress() -> String {
        let oui = appleOUIs.randomElement() ?? [0x3C, 0x22, 0xFB]
        let b3 = UInt8.random(in: 0x01...0xFE)
        let b4 = UInt8.random(in: 0x01...0xFE)
        let b5 = UInt8.random(in: 0x01...0xF8)
        return String(format: "%02X:%02X:%02X:%02X:%02X:%02X", oui[0], oui[1], oui[2], b3, b4, b5)
    }

    static func generateECID() -> UInt64 {
        UInt64.random(in: 0x0001_0000_0000_0001...0x001F_FFFF_FFFF_FFFE)
    }

    static func normalizeMacAddress(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let hex = raw.uppercased().filter { ("0"..."9").contains($0) || ("A"..."F").contains($0) }
        guard hex.count == 12 else { return nil }
        var pairs: [String] = []
        var idx = hex.startIndex
        for _ in 0..<6 {
            let next = hex.index(idx, offsetBy: 2)
            pairs.append(String(hex[idx..<next]))
            idx = next
        }
        return pairs.joined(separator: ":")
    }
}

/// A Mac made on the Mac (iOSMacVM or iOSMac) and brought over: its boot ROM,
/// disk and auxiliary storage, and the identity it was installed with.
///
/// The identity fields are the ones macOS, its Setup Assistant and Apple's servers read as
/// one machine: product name, model identifier, board id, chip, serial, board serial (MLB) and
/// the en0 MAC. Empty (every new Mac) means "let the engine derive it from the ECID", which keeps a Mac's
/// identity even for one installed before this was a choice.
struct VirtualMac: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var ecid: UInt64
    var seed: UInt64
    var ramMB: Int
    var diskBytes: Int64
    var added = Date()
    var osName: String?
    var lastUsed: Date?
    /// The size macOS is told its screen is. Macs made before this was a choice have none: 16:9.
    var screenWidth: Int?
    var screenHeight: Int?
    /// m4 fork: the iPad's own panel at Retina density. On by default on iPad, for Macs that never chose.
    var retina: Bool?
    /// About This Mac reports the device iOSMac runs on (its name and chip) instead of the
    /// virtual Mac. nil/false: the vmapple identity. Applied at the next boot.
    var reportHostIdentity: Bool?
    /// With reportHostIdentity: also report the device's model identifier (hw.model).
    /// Experimental — it may bring the device's icon, and may confuse macOS.
    var reportHostModelID: Bool?

    var hardwareProductName: String?
    var hardwareModelID: String?
    var hardwareBoardID: String?
    var hardwareChipName: String?
    var hardwareSerial: String?
    var hardwareMLB: String?
    var hardwareMacAddress: String?

    /// How many processors it gets. Macs made before this was each Mac's own have none: the app's setting.
    var cpus: Int?
    /// Ports of this device that lead to the Mac's.
    var forwards: [PortForward]?

    static let cpuChoices = 1...6
    var cpuCount: Int {
        let shared = UserDefaults.standard.integer(forKey: "iosmac.cpus")
        let n = Autopilot.cpuOverride ?? cpus ?? (shared > 0 ? shared : 4)
        return min(max(n, Self.cpuChoices.lowerBound), Self.cpuChoices.upperBound)
    }

    var isRetina: Bool { Device.isPad && (retina ?? false) }
    var screen: (width: Int, height: Int) { isRetina ? Device.retinaScreen : (screenWidth ?? 1920, screenHeight ?? 1080) }
    var aspect: CGFloat { CGFloat(screen.width) / CGFloat(screen.height) }

    var directory: URL { Machines.directory(for: id) }
    var rom: URL { directory.appendingPathComponent("AVPBooter.vmapple2.bin") }
    var disk: URL { directory.appendingPathComponent("disk.img") }
    var aux: URL { directory.appendingPathComponent("auxiliary.bin") }

    /// The board the board serial is made for.
    var resolvedBoardID: String { Self.chosen(hardwareBoardID, 16) ?? MacHardwareIdentity.defaultBoardID }

    /// Tells the engine what this Mac says it is, for its next boot. Only what was chosen: the engine derives the rest
    /// from the ECID, which never changes, so macOS meets the same machine at every start.
    func applyIdentity() {
        if reportHostIdentity == true {
            iosmac_vm_set_identity(Device.chipName, Device.marketingName,
                                  reportHostModelID == true ? Device.snappedModelIdentifier(forOS: osName) : nil)
        } else {
            iosmac_vm_set_hardware_identity(Self.chosen(hardwareChipName, 31), Self.chosen(hardwareProductName, 23),
                                           Self.chosen(hardwareModelID, 13), Self.chosen(hardwareBoardID, 16),
                                           Self.chosen(hardwareSerial, 20), MacHardwareIdentity.normalizeMacAddress(hardwareMacAddress),
                                           Self.chosen(hardwareMLB, 24))
        }
    }

    /// What was typed, or nil for nothing.
    private static func chosen(_ text: String?, _ length: Int) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : String(trimmed.prefix(length))
    }

    var hasChosenIdentity: Bool {
        [hardwareProductName, hardwareModelID, hardwareBoardID, hardwareChipName, hardwareSerial, hardwareMLB, hardwareMacAddress]
            .contains { Self.chosen($0, 1) != nil }
    }

    mutating func clearHardwareIdentity() {
        hardwareProductName = nil
        hardwareModelID = nil
        hardwareBoardID = nil
        hardwareChipName = nil
        hardwareSerial = nil
        hardwareMLB = nil
        hardwareMacAddress = nil
    }

    var formattedECID: String { String(format: "0x%016llX", ecid) }

    /// New serial numbers and network address for this Mac. The ECID stays unless asked: the disk was installed
    /// under it, and a new one would give the guest a Mac it has never booted.
    mutating func regenerateHardwareIdentity(resetECID: Bool = false) {
        let newSerial = MacHardwareIdentity.generateSerial()
        hardwareSerial = newSerial
        hardwareMLB = MacHardwareIdentity.generateMLB(serial: newSerial, boardID: resolvedBoardID)
        hardwareMacAddress = MacHardwareIdentity.generateMacAddress()
        if resetECID { ecid = MacHardwareIdentity.generateECID() }
    }
}
