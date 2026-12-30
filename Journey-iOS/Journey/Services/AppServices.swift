// The objects the iPhone screens, CarPlay, Siri and the watch share, so all of them control the
// same recording.

import AppIntents
import Foundation

final class AppServices {
    static let shared = AppServices()

    let pairingManager: PairingManager
    let locationService: LocationService
    let uploadManager: UploadManager
    let journeyFinisher: JourneyFinisher
    let navigator: JourneyNavigator
    private let connectivityManager: PhoneConnectivityManager
    private var hasStartedUp = false

    private init() {
        KeychainHelper.upgradeAccessibility(key: AppConstants.keychainTokenKey)
        // Nothing is recording at launch; a trip cut short would otherwise leave the widget on Stop.
        JourneyWidgets.recordingChanged(startedAt: nil)
        pairingManager = PairingManager()
        locationService = LocationService()
        uploadManager = UploadManager()
        journeyFinisher = JourneyFinisher(locationService: locationService, uploadManager: uploadManager)
        navigator = JourneyNavigator()
        connectivityManager = PhoneConnectivityManager(uploadManager: uploadManager)
        // Siri can launch the app straight into its intents, so they must find these same
        // instances.
        AppDependencyManager.shared.add(dependency: self.locationService)
        AppDependencyManager.shared.add(dependency: self.journeyFinisher)
        AppDependencyManager.shared.add(dependency: self.uploadManager)
        AppDependencyManager.shared.add(dependency: self.navigator)
    }

    /// Recovers and uploads what the last launch left behind. The app can open on the iPhone or
    /// only in the car, so whichever screen appears first calls this.
    func startUp() {
        guard !hasStartedUp else { return }
        hasStartedUp = true
        VideoUploadQueue.shared.removeOrphans()
        // Nothing is recording at launch, so leftover CSVs are interrupted trips; header-only ones are discarded.
        uploadManager.recoverLeftoverRecordings(active: locationService.activeRecordingFile)
        uploadManager.attachments.removeOrphans(keeping: RecordingFiles.tripIDsOnDisk())
        uploadManager.startRetryingWhenOnline()
        Task {
            await pairingManager.checkServerReachability()
            await uploadManager.retryPending()
        }
    }
}
