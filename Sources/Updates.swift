import SwiftUI
import Sparkle

@MainActor final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = Updates()
    @Published private(set) var status = ""
    private var started = false
    private var manual = false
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
        startIfNeeded()
    }
    private func startIfNeeded() {
        guard !started else { return }
        do {
            try updater.start()
            started = true
        } catch {
            status = "No se pudo iniciar el actualizador. " + error.localizedDescription
        }
    }
    func check() {
        startIfNeeded()
        guard started else { return }
        manual = true
        status = "Buscando actualizaciones…"
        controller.checkForUpdates(nil)
    }
    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        let reason = (error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
        if reason?.int32Value == SPUNoUpdateFoundReason.onLatestVersion.rawValue {
            status = "Nautilus " + version + " es la última versión. No necesitas actualizar."
        } else {
            status = "No hay una actualización compatible disponible."
        }
        manual = false
    }
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        status = "Nautilus " + item.displayVersionString + " está disponible."
        manual = false
    }
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        guard manual else { return }
        manual = false
        status = "No se pudo comprobar la versión. " + error.localizedDescription
    }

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
