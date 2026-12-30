import Foundation
import Sparkle

/// We discover releases without starting Sparkle. A click authorizes one specific
/// release, even if GitHub's latest redirect changes while the feed is in flight.
@MainActor
final class SparkleUpdate {
    private let driver: Driver
    private var updater: SPUUpdater?

    init(updates: UpdateChecker, canRestart: @escaping () -> Bool) {
        driver = Driver(updates: updates, canRestart: canRestart)
    }

    func start(_ release: UpdateChecker.Release) {
        guard let updates = driver.updates, !updates.cameraEnabled, release.hasArchive,
              !updates.installation.running, updater?.sessionInProgress != true else { return }
        guard driver.ready else {
            updates.installation = .busy
            return
        }
        driver.expected = release
        driver.targetBuild = nil
        updates.installation = .checking
        do {
            if updater == nil {
                let instance = SPUUpdater(hostBundle: .main, applicationBundle: .main,
                                          userDriver: driver, delegate: driver)
                try instance.start()
                updater = instance
            }
            updater?.checkForUpdates()
        } catch {
            driver.fail(error)
        }
    }
}

@MainActor
private final class Driver: NSObject, SPUUserDriver, SPUUpdaterDelegate {
    weak var updates: UpdateChecker?
    let canRestart: () -> Bool
    var expected: UpdateChecker.Release?
    var targetBuild: String?
    var ready: Bool { updates?.editingSettings == false && canRestart() }

    init(updates: UpdateChecker, canRestart: @escaping () -> Bool) {
        self.updates = updates
        self.canRestart = canRestart
    }

    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState,
                         reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard let expected, updates?.installation == .checking,
              !item.isInformationOnlyUpdate, item.fileURL == expected.download,
              item.displayVersionString == expected.version,
              let build = UInt(item.versionString),
              let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              let installed = UInt(current), build > installed else {
            updates?.installation = .failed
            reply(state.stage == .installing ? .skip : .dismiss)
            return
        }
        guard ready else {
            updates?.installation = .busy
            reply(state.stage == .installing ? .skip : .dismiss)
            return
        }
        targetBuild = item.versionString
        updates?.installation = .downloading
        reply(.install)
    }

    func showDownloadDidStartExtractingUpdate() { updates?.installation = .extracting }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        // At this stage .dismiss would still install on quit. .skip cancels
        // the pending installation and allows a future user-initiated retry.
        guard ready, targetBuild != nil else {
            updates?.installation = .busy
            reply(.skip)
            return
        }
        reply(.install)
    }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        guard ready, targetBuild != nil else {
            updates?.installation = .busy
            return false
        }
        return true
    }

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        guard let targetBuild else { return }
        updates?.installation = .restarting
        UpdateSession.prepareForRelaunch(targetBuild: targetBuild)
    }

    func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate updateItem: SUAppcastItem) -> Bool {
        false
    }

    func fail(_ error: Error) {
        NSLog("iPadCast update failed: %@", error as NSError)
        if updates?.installation != .busy { updates?.installation = .failed }
    }

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        fail(error)
        acknowledgement()
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        fail(error)
        acknowledgement()
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
                 error: Error?) {
        expected = nil
        targetBuild = nil
        if updates?.installation.running == true {
            if let error { fail(error) }
            else if updates?.installation != .restarting { updates?.installation = .idle }
        }
    }

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}
    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}
    func showDownloadInitiated(cancellation: @escaping () -> Void) {}
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}
    func showDownloadDidReceiveData(ofLength length: UInt64) {}
    func showExtractionReceivedProgress(_ progress: Double) {}
    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool,
                              retryTerminatingApplication: @escaping () -> Void) {}
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }
    func dismissUpdateInstallation() {}
}
