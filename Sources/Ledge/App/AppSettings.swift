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

    /// Opens and closes the notch island. ⌃⌥ leaves typing alone: ⌥ on its own is how many
    /// layouts type characters (⌥C is "ç"), which a global shortcut would take from every app.
    static let islandStandard = HotKeyCombo(keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(controlKey | optionKey))
    /// What 1.0 shipped with; kept for anyone already used to it.
    static let islandLegacy = HotKeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(optionKey))

    /// Only ⌥ (perhaps with ⇧) on a key that types: the combination then belongs to typing in every
    /// app (⌥C is "ç", ⌥Space a non-breaking space, ⌥← jumps a word).
    var takesOverTyping: Bool {
        let held = modifiers & UInt32(cmdKey | controlKey | optionKey)
        guard held == UInt32(optionKey) else { return false }
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                            kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        return !functionKeys.contains(Int(keyCode))
    }
}

/// Language and shortcut preferences. Views read these through observation,
/// so switching language re-renders everything immediately.
@Observable
final class AppSettings {
    static let shared = AppSettings()

    var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Pref.language)
            rebuild()
        }
    }

    /// Opens and closes the island; nil turns the shortcut off.
    var islandHotKey: HotKeyCombo? {
        didSet {
            let data = islandHotKey.flatMap { try? JSONEncoder().encode($0) }
            UserDefaults.standard.set(data ?? Data(), forKey: Pref.islandHotKey)
            applyIslandHotKey()
        }
    }

    var isRecordingIslandHotKey = false {
        didSet { applyIslandHotKey() }
    }

    /// No preferences were saved before this launch: a new install, not an update.
    let isFirstLaunch: Bool

    private(set) var islandHotKeyStatus: HotKeyStatus = .disabled
    private(set) var isChinese: Bool = true

    var locale: Locale { Locale(identifier: isChinese ? "zh_CN" : "en_US") }

    /// Registers the shortcut with the system and reports whether that worked.
    @ObservationIgnored var islandHotKeyRegistrar: ((HotKeyCombo?) -> HotKeyStatus)? {
        didSet { applyIslandHotKey() }
    }

    private init() {
        let defaults = UserDefaults.standard
        isFirstLaunch = !Self.hasRunBefore
        language = defaults.string(forKey: Pref.language).flatMap(AppLanguage.init(rawValue:)) ?? .system
        if let data = defaults.data(forKey: Pref.islandHotKey) {
            islandHotKey = data.isEmpty ? nil : (try? JSONDecoder().decode(HotKeyCombo.self, from: data)) ?? .islandStandard
        } else if !isFirstLaunch {
            // Upgrading from 1.0, which never stored its default: keep the shortcut people learned.
            islandHotKey = .islandLegacy
            defaults.set(try? JSONEncoder().encode(HotKeyCombo.islandLegacy), forKey: Pref.islandHotKey)
        } else {
            islandHotKey = .islandStandard
        }
        rebuild()
    }

    /// Ledge has saved preferences from an earlier launch (anything at all, a menu bar position say).
    static var hasRunBefore: Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        return !(UserDefaults.standard.persistentDomain(forName: id) ?? [:]).isEmpty
    }

    func weekdayLabel(for date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).locale(locale))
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
