import Foundation

/// The Performance settings that go together, by what is wanted from them. Custom: any other combination.
enum PerformanceProfile: String, CaseIterable, Identifiable {
    case battery, balanced, apps, smooth, custom

    struct Values: Equatable {
        var hz: Int
        var wfiSpin: Bool
        var fastFlush: Bool
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .battery: return "Battery"
        case .balanced: return "Balanced"
        case .apps: return "Fastest apps"
        case .smooth: return "Smoothest"
        case .custom: return "Custom"
        }
    }

    var detail: String {
        switch self {
        case .battery: return "30 Hz, and idle processors sleep at once. The coolest and longest running."
        case .balanced: return "60 Hz. What iOSMac starts with."
        case .apps: return "30 Hz leaves more of the processors to apps, and idle ones wake quicker."
        case .smooth: return "120 Hz where the screen has it. Animation is smoother, apps are slower and the device is warmer."
        case .custom: return "Your own choice of the settings below."
        }
    }

    var values: Values? {
        switch self {
        case .battery: return Values(hz: 30, wfiSpin: false, fastFlush: true)
        case .balanced: return Values(hz: 60, wfiSpin: false, fastFlush: true)
        case .apps: return Values(hz: 30, wfiSpin: true, fastFlush: true)
        case .smooth: return Values(hz: 120, wfiSpin: true, fastFlush: true)
        case .custom: return nil
        }
    }

    init(_ values: Values) { self = Self.allCases.first { $0.values == values } ?? .custom }
}
