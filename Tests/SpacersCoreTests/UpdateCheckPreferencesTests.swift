import Foundation
import Testing
@testable import SpacersCore

@Test func legacyForcedManualChoiceMigratesWithoutChangingOtherPreferences() {
    let name = "SpaceBar.UpdatePreferencesTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(false, forKey: UpdateCheckPreferences.automaticChecksKey)
    defaults.set(false, forKey: "SUAutomaticallyUpdate")
    defaults.set("retained", forKey: "unrelated")
    let preferences = UpdateCheckPreferences(defaults: defaults)
    #expect(preferences.migrateLegacyChoice(availability: .ready))
    #expect(defaults.object(forKey: UpdateCheckPreferences.automaticChecksKey) == nil)
    #expect(defaults.bool(forKey: UpdateCheckPreferences.migrationKey))
    #expect(defaults.object(forKey: "SUAutomaticallyUpdate") as? Bool == false)
    #expect(defaults.string(forKey: "unrelated") == "retained")
}

@Test func anOptOutAfterMigrationSurvivesTheNextLaunch() {
    let name = "SpaceBar.UpdatePreferencesTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(UpdateCheckPreferences(defaults: defaults).migrateLegacyChoice(availability: .ready))
    defaults.set(false, forKey: UpdateCheckPreferences.automaticChecksKey)
    let reopened = UserDefaults(suiteName: name)!
    #expect(!UpdateCheckPreferences(defaults: reopened).migrateLegacyChoice(availability: .ready))
    #expect(reopened.object(forKey: UpdateCheckPreferences.automaticChecksKey) as? Bool == false)
}

@Test(arguments: [UpdatePolicy.Availability.development, .unconfigured])
func unavailableUpdatesLeaveAllPreferencesUntouched(_ availability: UpdatePolicy.Availability) {
    let name = "SpaceBar.UpdatePreferencesTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(false, forKey: UpdateCheckPreferences.automaticChecksKey)
    #expect(!UpdateCheckPreferences(defaults: defaults).migrateLegacyChoice(availability: availability))
    #expect(defaults.object(forKey: UpdateCheckPreferences.automaticChecksKey) as? Bool == false)
    #expect(defaults.object(forKey: UpdateCheckPreferences.migrationKey) == nil)
}

@Test func freshPublicPreferencesUseTheBundleDefaultOnlyOnce() {
    let name = "SpaceBar.UpdatePreferencesTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let preferences = UpdateCheckPreferences(defaults: defaults)
    #expect(preferences.migrateLegacyChoice(availability: .ready))
    #expect(defaults.object(forKey: UpdateCheckPreferences.automaticChecksKey) == nil)
    #expect(!preferences.migrateLegacyChoice(availability: .ready))
}
