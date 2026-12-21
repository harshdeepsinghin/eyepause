import Foundation

public enum AlertSoundGroup: String, CaseIterable, Sendable {
    case system
    case custom
}

/// Alert sounds selectable in Settings and the menu. System tones are read from
/// `/System/Library/Sounds`; custom tones are bundled WAV files in `Support/Sounds`.
/// Raw values are persisted in preferences and file names, so keep them stable.
public enum AlertSound: String, CaseIterable, Identifiable, Sendable {
    // Built-in macOS system sounds.
    case tink = "Tink"
    case glass = "Glass"
    case ping = "Ping"
    case pop = "Pop"
    case purr = "Purr"
    case hero = "Hero"
    case submarine = "Submarine"
    case bottle = "Bottle"
    case blow = "Blow"
    case funk = "Funk"
    case basso = "Basso"
    case sosumi = "Sosumi"
    case frog = "Frog"
    case morse = "Morse"

    // Original tones bundled with the app (no downloads).
    case aurora = "Aurora"
    case softBell = "SoftBell"
    case harp = "Harp"
    case kalimba = "Kalimba"
    case marimba = "Marimba"
    case musicBox = "MusicBox"
    case daybreak = "Daybreak"
    case sunrise = "Sunrise"
    case singingBowl = "SingingBowl"
    case windChimes = "WindChimes"
    case triangle = "Triangle"
    case dewdrop = "Dewdrop"
    case bubble = "Bubble"
    case rise = "Rise"
    case settle = "Settle"
    case woodblock = "Woodblock"

    public var id: String { rawValue }

    public var group: AlertSoundGroup {
        switch self {
        case .tink, .glass, .ping, .pop, .purr, .hero, .submarine,
             .bottle, .blow, .funk, .basso, .sosumi, .frog, .morse:
            return .system
        default:
            return .custom
        }
    }

    public var displayName: String {
        switch self {
        case .softBell: return "Soft Bell"
        case .musicBox: return "Music Box"
        case .singingBowl: return "Singing Bowl"
        case .windChimes: return "Wind Chimes"
        default: return rawValue
        }
    }

    /// Short tone description shown beneath the sound name in Settings.
    public var tone: String {
        switch self {
        case .tink: return "Soft, subtle tick"
        case .glass: return "Bright, clear chime — default"
        case .ping: return "Clean single ping"
        case .pop: return "Quick, light pop"
        case .purr: return "Gentle, low trill"
        case .hero: return "Bright, confident rise"
        case .submarine: return "Deep sonar swell"
        case .bottle: return "Hollow, woody tap"
        case .blow: return "Airy whoosh"
        case .funk: return "Playful, funky phrase"
        case .basso: return "Low, warm bass note"
        case .sosumi: return "Classic alert tone"
        case .frog: return "Short, quirky croak"
        case .morse: return "Ticking code signal"
        case .aurora: return "Shimmering glass arpeggio"
        case .softBell: return "Warm, slowly ringing bell"
        case .harp: return "Gentle plucked harp arpeggio"
        case .kalimba: return "Two warm thumb-piano notes"
        case .marimba: return "Rounded wooden mallet trio"
        case .musicBox: return "Twinkling music-box sparkle"
        case .daybreak: return "Soft ascending morning motif"
        case .sunrise: return "Bright four-note rise"
        case .singingBowl: return "Long resonant singing bowl"
        case .windChimes: return "Airy cluster of wind chimes"
        case .triangle: return "Pure metallic shimmer"
        case .dewdrop: return "Delicate water-drop plink"
        case .bubble: return "Playful rising bubbles"
        case .rise: return "Smooth positive two-tone"
        case .settle: return "Calm descending two-note"
        case .woodblock: return "Dry double wood tap"
        }
    }

    /// Absolute path for a macOS system sound; nil for bundled custom tones.
    public var systemPath: String? {
        guard group == .system else { return nil }
        return "/System/Library/Sounds/\(rawValue).aiff"
    }

    /// File name of a bundled custom tone inside the `Sounds` resource directory.
    public var resourceFileName: String? {
        guard group == .custom else { return nil }
        return "\(rawValue).wav"
    }

    public static let fallback: AlertSound = .glass

    /// All macOS system tones in curated order.
    public static var systemSounds: [AlertSound] {
        allCases.filter { $0.group == .system }
    }

    /// All bundled original tones in curated order.
    public static var customSounds: [AlertSound] {
        allCases.filter { $0.group == .custom }
    }

    /// System tones whose files actually exist on this Mac.
    public static var systemAvailable: [AlertSound] {
        systemSounds.filter { sound in
            guard let path = sound.systemPath else { return false }
            return FileManager.default.fileExists(atPath: path)
        }
    }
}
