import Foundation

/// Versions before 0.2 used another bundle identifier, so their preferences live under another name.
enum EarlierSettings {
    /// Copies them once. Anything already set in this version wins, and the old preferences stay as they were.
    static func move(from earlier: String, to defaults: UserDefaults = .standard) {
        let marker = "daydeck.moved"
        guard !defaults.bool(forKey: marker) else { return }
        defaults.set(true, forKey: marker)
        for (key, value) in defaults.persistentDomain(forName: earlier) ?? [:] where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
    }
}
