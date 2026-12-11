import Foundation

/// Releases before automatic alerts forced Sparkle's saved choice off. Remove
/// that legacy override once so the public bundle's new default takes effect.
/// Later choices remain Sparkle's own preference, including opting out.
public struct UpdateCheckPreferences {
    public static let automaticChecksKey = "SUEnableAutomaticChecks"
    public static let migrationKey = "SpaceBarAutomaticAlertsDefaultApplied"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    @discardableResult
    public func migrateLegacyChoice(availability: UpdatePolicy.Availability) -> Bool {
        guard availability == .ready, !defaults.bool(forKey: Self.migrationKey) else { return false }
        defaults.removeObject(forKey: Self.automaticChecksKey)
        defaults.set(true, forKey: Self.migrationKey)
        return true
    }
}
