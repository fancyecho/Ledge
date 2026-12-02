import AppKit
import Carbon.HIToolbox
import Observation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, chinese = "zh", english = "en"

    var id: String { rawValue }
}

enum HotKeyStatus: Equatable {
    case disabled, registered, unavailable
}

/// A global shortcut as Carbon understands it: a virtual key code plus Carbon modifier bits.
nonisolated struct HotKeyCombo: Codable, Hashable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32

    /// Opens and closes the notch island.
    static let islandStandard = HotKeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(optionKey))
}

/// Language and shortcut preferences. Views read these through observation,
/// so switching language re-renders everything immediately.
@Observable
final class AppSettings {
    static let shared = AppSettings()

    var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Keys.language)
            rebuild()
        }
    }

    /// Opens and closes the island; nil turns the shortcut off.
    var islandHotKey: HotKeyCombo? {
        didSet {
            let data = islandHotKey.flatMap { try? JSONEncoder().encode($0) }
            UserDefaults.standard.set(data ?? Data(), forKey: Keys.islandHotKey)
            applyIslandHotKey()
        }
    }

    var isRecordingIslandHotKey = false {
        didSet { applyIslandHotKey() }
    }

    private(set) var islandHotKeyStatus: HotKeyStatus = .disabled
    private(set) var isChinese: Bool = true

    var locale: Locale { Locale(identifier: isChinese ? "zh_CN" : "en_US") }

    /// Registers the shortcut with the system and reports whether that worked.
    @ObservationIgnored var islandHotKeyRegistrar: ((HotKeyCombo?) -> HotKeyStatus)? {
        didSet { applyIslandHotKey() }
    }

    private enum Keys {
        static let language = "language"
        static let islandHotKey = "islandHotKey"
    }

    private init() {
        let defaults = UserDefaults.standard
        language = defaults.string(forKey: Keys.language).flatMap(AppLanguage.init(rawValue:)) ?? .system
        if let data = defaults.data(forKey: Keys.islandHotKey) {
            islandHotKey = data.isEmpty ? nil : (try? JSONDecoder().decode(HotKeyCombo.self, from: data)) ?? .islandStandard
        } else {
            islandHotKey = .islandStandard
        }
        rebuild()
    }

    func weekdayLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = isChinese ? "EEE" : "EEE"
        return formatter.string(from: date)
    }

    func dayNumber(for date: Date) -> Int {
        Calendar.current.component(.day, from: date)
    }

    private func rebuild() {
        switch language {
        case .chinese: isChinese = true
        case .english: isChinese = false
        case .system: isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
        }
    }

    private func applyIslandHotKey() {
        guard let islandHotKeyRegistrar else { return }
        islandHotKeyStatus = islandHotKeyRegistrar(isRecordingIslandHotKey ? nil : islandHotKey)
    }
}

/// Picks the string for the current UI language.
func tr(_ chinese: String, _ english: String) -> String {
    AppSettings.shared.isChinese ? chinese : english
}
