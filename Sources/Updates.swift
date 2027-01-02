import SwiftUI
import Sparkle

@MainActor final class Updates: NSObject, SPUUpdaterDelegate {
    static let shared = Updates()
    weak var library: Library?
    private lazy var controller = SPUStandardUpdaterController(startingUpdater:false, updaterDelegate:self, userDriverDelegate:nil)
    var updater: SPUUpdater { controller.updater }

    func start(_ library:Library) {
        self.library = library
        let defaults = UserDefaults.standard
        if defaults.object(forKey:"autoCheck") != nil && !defaults.bool(forKey:"autoCheck") && !defaults.bool(forKey:"migratedUpdates") {
            updater.automaticallyChecksForUpdates = false
        }
        defaults.set(true,forKey:"migratedUpdates")
        controller.startUpdater()
    }
    func check() { controller.checkForUpdates(nil) }

    private var playing:Bool {
        library?.devices.values.contains { $0.transfers > 0 } == true
    }
    private func whenIdle(_ action:@escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline:.now()+20) { [self] in
            if playing { whenIdle(action) } else { action() }
        }
    }
    func updater(_ updater:SPUUpdater, willInstallUpdateOnQuit item:SUAppcastItem, immediateInstallationBlock handler:@escaping () -> Void) -> Bool {
        whenIdle(handler)
        return true
    }
    func updater(_ updater:SPUUpdater, shouldPostponeRelaunchForUpdate item:SUAppcastItem, untilInvokingBlock handler:@escaping () -> Void) -> Bool {
        guard playing else { return false }
        whenIdle(handler)
        return true
    }
}
