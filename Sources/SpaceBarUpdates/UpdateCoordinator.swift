import AppKit
import SpacersCore
#if SPACEBAR_SPARKLE_UPDATES
import Sparkle
#endif

@MainActor
public protocol UpdateHost: AnyObject {
    var isManagementVisible: Bool { get }
    var updateBlockingReason: String? { get }
    var updateInstallBlockingReason: String? { get }
    func showManagement()
    func showError(_ title: String, detail: String)
    func stopForUpdate()
    func updateStateDidChange()
}

@MainActor
public final class UpdateCoordinator: NSObject {
    private weak var owner: (any UpdateHost)?
    public let availability: UpdatePolicy.Availability
    public private(set) var installing = false
    public private(set) var waitingMessage: String?
    public private(set) var showingAutomaticAlert = false
    #if SPACEBAR_SPARKLE_UPDATES
    private var controller: SPUStandardUpdaterController?
    private var checkObservation: NSKeyValueObservation?
    private var pendingInstall: (() -> Void)?
    private var resumeTimer: Timer?
    #endif

    public init(owner: any UpdateHost) {
        self.owner = owner
        let info = Bundle.main.infoDictionary ?? [:]
        #if SPACEBAR_SPARKLE_UPDATES
        let compiled = true
        #else
        let compiled = false
        #endif
        availability = UpdatePolicy.availability(channel: info["SpaceBarUpdateChannel"] as? String,
            compiledWithUpdater: compiled, bundleIdentifier: Bundle.main.bundleIdentifier,
            localTest: info["SpaceBarLocalUpdaterTest"] as? Bool == true,
            feed: info["SUFeedURL"] as? String, publicKey: info["SUPublicEDKey"] as? String)
        super.init()
    }

    public var canCheck: Bool {
        guard owner != nil, owner?.updateBlockingReason == nil, !installing else { return false }
        if showingAutomaticAlert { return true }
        #if SPACEBAR_SPARKLE_UPDATES
        return controller?.updater.canCheckForUpdates ?? true
        #else
        return true
        #endif
    }

    public var updateDescription: String {
        availability == .development
            ? "Development build: public updates are off so they cannot replace ongoing work."
            : "Review release notes and choose when to download and install. Automatic alerts can be changed in General."
    }

    public var canAutomaticallyCheck: Bool { availability == .ready && !installing }

    public var automaticallyChecksForUpdates: Bool {
        #if SPACEBAR_SPARKLE_UPDATES
        return controller?.updater.automaticallyChecksForUpdates ?? false
        #else
        return false
        #endif
    }

    public func start() {
        guard availability == .ready, owner != nil else { return }
        #if SPACEBAR_SPARKLE_UPDATES
        guard controller == nil else { return }
        UpdateCheckPreferences(defaults: .standard).migrateLegacyChoice(availability: availability)
        let created = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        // The bundle enables checking; downloading, installing and profiling
        // remain off. Sparkle owns the saved automatic-check preference.
        created.updater.automaticallyDownloadsUpdates = false
        created.updater.sendsSystemProfile = false
        controller = created
        checkObservation = created.updater.observe(\.canCheckForUpdates) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.owner?.updateStateDidChange() }
        }
        created.startUpdater()
        #endif
    }

    public func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        guard canAutomaticallyCheck else { return }
        start()
        #if SPACEBAR_SPARKLE_UPDATES
        controller?.updater.automaticallyChecksForUpdates = enabled
        #endif
        owner?.updateStateDidChange()
    }

    public func check() {
        guard let owner else { return }
        owner.showManagement()
        if let reason = owner.updateBlockingReason {
            owner.showError("Finish the current change first.", detail: reason)
            return
        }
        guard canCheck else { return }
        switch availability {
        case .development:
            owner.showError("This is your development build.", detail:
                "Public updates are off to protect ongoing development. This copy is updated from the project. The public release will let users check, install and relaunch here.")
        case .unconfigured:
            owner.showError("Updates aren’t available yet.", detail:
                "This build has no valid signed-update configuration. Please use a configured public release of SpaceBar.")
        case .ready:
            #if SPACEBAR_SPARKLE_UPDATES
            start()
            controller?.checkForUpdates(nil)
            #endif
        }
    }
}

#if SPACEBAR_SPARKLE_UPDATES
extension UpdateCoordinator: SPUUpdaterDelegate {
    public func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool { false }

    public func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard availability == .ready, updateCheck == .updates || updateCheck == .updatesInBackground else {
            throw NSError(domain: "SpaceBar.Updates", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "This update check is not available."])
        }
        if let reason = owner?.updateBlockingReason {
            throw NSError(domain: "SpaceBar.Updates", code: 2, userInfo: [NSLocalizedDescriptionKey: reason])
        }
    }

    public func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                        untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        installing = true
        guard let reason = owner?.updateInstallBlockingReason else { return false }
        pendingInstall = installHandler
        waitingMessage = "Update waiting: \(reason)"
        owner?.updateStateDidChange()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.resumeWhenReady() }
        }
        resumeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        return true
    }

    private func resumeWhenReady() {
        guard owner != nil, owner?.updateInstallBlockingReason == nil, let pendingInstall else { return }
        self.pendingInstall = nil
        resumeTimer?.invalidate(); resumeTimer = nil
        waitingMessage = nil
        pendingInstall()
    }

    public func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        installing = true
        owner?.stopForUpdate()
    }

    public func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        installing = false
        pendingInstall = nil
        waitingMessage = nil
        resumeTimer?.invalidate(); resumeTimer = nil
        owner?.updateStateDidChange()
    }
}

// Sparkle 2.10 invokes its UI delegate on the main thread but predates
// Swift actor annotations on this Objective-C protocol.
extension UpdateCoordinator: @preconcurrency SPUStandardUserDriverDelegate {
    public var supportsGentleScheduledUpdateReminders: Bool { true }

    public func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard !state.userInitiated else { return }
        showingAutomaticAlert = true
        NSApp.setActivationPolicy(.regular)
        NSApp.dockTile.badgeLabel = "Update"
        owner?.updateStateDidChange()
    }

    public func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        NSApp.dockTile.badgeLabel = nil
    }

    public func standardUserDriverWillFinishUpdateSession() {
        let hadAutomaticAlert = showingAutomaticAlert
        showingAutomaticAlert = false
        NSApp.dockTile.badgeLabel = nil
        if hadAutomaticAlert, owner?.isManagementVisible != true { NSApp.setActivationPolicy(.accessory) }
        owner?.updateStateDidChange()
    }
}
#endif
