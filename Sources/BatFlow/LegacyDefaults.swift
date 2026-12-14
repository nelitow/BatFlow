import Foundation

/// Up to v1.0.8 BatFlow shipped as `com.antigravity.BatFlow`. Its settings live in
/// that domain; this copies them over once to `com.nelitojr.BatFlow`. The old
/// domain is only read, never changed.
enum LegacyDefaults {
    static let legacyDomain = "com.antigravity.BatFlow"
    static let keys = ["tempUnit", "pollingInterval", "notchOpensOnHover", "notchHotKeyEnabled", "showsNotchPower"]
    private static let doneKey = "didMigrateLegacyDefaults"

    static func migrateIfNeeded(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: doneKey) else { return }
        defer { defaults.set(true, forKey: doneKey) }
        guard Bundle.main.bundleIdentifier != legacyDomain,
              let old = defaults.persistentDomain(forName: legacyDomain) else { return }
        for key in keys where defaults.object(forKey: key) == nil {
            if let value = old[key] { defaults.set(value, forKey: key) }
        }
    }
}
