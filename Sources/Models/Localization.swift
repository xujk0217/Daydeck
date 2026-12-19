import Foundation

/// The interface is written in Traditional Chinese and translated through Resources/en.lproj.
/// Text, Button and similar views translate literals themselves. Everything that becomes a plain String goes through here.
func L(_ key: String.LocalizationValue) -> String { String(localized: key) }

/// For names that are stored or listed as data, such as cities.
func localizedName(_ name: String) -> String { Bundle.main.localizedString(forKey: name, value: name, table: nil) }

enum AppLanguage {
    static let isChinese = Bundle.main.preferredLocalizations.first?.hasPrefix("zh") ?? true
    static let comma = isChinese ? "，" : ", "
    static func list(_ items: [String]) -> String { items.joined(separator: isChinese ? "、" : ", ") }
    static func bracketed(_ text: String) -> String { isChinese ? "（\(text)）" : " (\(text))" }
    /// Dates follow the language of the interface, not the region of the Mac, so one sentence never mixes two languages.
    static let locale = Locale(identifier: isChinese ? "zh_TW" : "en_US")
}
