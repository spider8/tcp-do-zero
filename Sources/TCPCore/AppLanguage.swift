import Foundation

/// App display language. Follows the first macOS preferred language unless the user picked one
/// in the Language menu; `-lang en|pt` forces one for a single run.
public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case en
    case pt

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .en: "English"
        case .pt: "Português (Brasil)"
        }
    }

    public var locale: Locale {
        switch self {
        case .en: Locale(identifier: "en_US")
        case .pt: Locale(identifier: "pt_BR")
        }
    }

    public static let storageKey = "appLanguage"

    /// The language for this launch: `-lang en|pt`, then the saved choice, then the system.
    public static var current: AppLanguage {
        let defaults = UserDefaults.standard
        return resolve(
            argument: defaults.string(forKey: "lang"),
            saved: defaults.string(forKey: storageKey),
            preferred: Locale.preferredLanguages
        )
    }

    /// Portuguese in any region as the first preferred language means Portuguese; anything else, English.
    public static func resolve(argument: String?, saved: String?, preferred: [String]) -> AppLanguage {
        if let argument, let forced = AppLanguage(rawValue: argument.lowercased()) { return forced }
        if let saved, let chosen = AppLanguage(rawValue: saved.lowercased()) { return chosen }
        let first = preferred.first?.lowercased() ?? ""
        return first == "pt" || first.hasPrefix("pt-") || first.hasPrefix("pt_") ? .pt : .en
    }

    public func t(_ en: String, _ pt: String) -> String {
        self == .pt ? pt : en
    }

    /// Directory containing localized resources (`checkpoints/`, `readings/`) for this language.
    public func resourceDirectory(base: URL = StackSources.resourceDirectory) -> URL {
        base.appendingPathComponent(rawValue)
    }
}
