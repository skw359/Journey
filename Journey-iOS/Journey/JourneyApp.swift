import AppIntents
import SwiftUI

@main
struct JourneyApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetricUnits = false
    @State private var pairingManager = PairingManager()
    @State private var locationService: LocationService
    @State private var uploadManager: UploadManager
    @State private var journeyFinisher: JourneyFinisher
    @State private var navigator: JourneyNavigator
    private let connectivityManager: PhoneConnectivityManager

    init() {
        KeychainHelper.upgradeAccessibility(key: AppConstants.keychainTokenKey)
        // Nothing is recording at launch; a trip cut short would otherwise leave the widget on Stop.
        JourneyWidgets.recordingChanged(startedAt: nil)
        let locationService = LocationService()
        _locationService = State(initialValue: locationService)
        let uploadManager = UploadManager()
        _uploadManager = State(initialValue: uploadManager)
        let journeyFinisher = JourneyFinisher(locationService: locationService, uploadManager: uploadManager)
        _journeyFinisher = State(initialValue: journeyFinisher)
        // Siri can launch the app straight into its intents, so they must find these same
        // instances.
        AppDependencyManager.shared.add(dependency: locationService)
        AppDependencyManager.shared.add(dependency: journeyFinisher)
        AppDependencyManager.shared.add(dependency: uploadManager)
        let navigator = JourneyNavigator()
        _navigator = State(initialValue: navigator)
        AppDependencyManager.shared.add(dependency: navigator)
        connectivityManager = PhoneConnectivityManager(uploadManager: uploadManager)

        if let navFont = UIFont(name: "Montserrat-Regular", size: 17),
           let navLargeFont = UIFont(name: "Montserrat-Bold", size: 34) {
            UINavigationBar.appearance().titleTextAttributes = [.font: navFont]
            UINavigationBar.appearance().largeTitleTextAttributes = [.font: navLargeFont]
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .font(.custom("Montserrat-Regular", size: 17, relativeTo: .body))
                .environment(pairingManager)
                .environment(locationService)
                .environment(uploadManager)
                .environment(journeyFinisher)
                .environment(navigator)
                .onOpenURL { url in
                    if let id = JourneySnapshot.journeyID(from: url) { navigator.open(journeyID: id) }
                }
                .onChange(of: useMetricUnits) { JourneyWidgets.updateUnits() }
                .onAppear {
                    VideoUploadQueue.shared.removeOrphans()
                    // Nothing is recording at launch, so leftover CSVs are interrupted trips; header-only ones are discarded.
                    uploadManager.recoverLeftoverRecordings(active: locationService.activeRecordingFile)
                    uploadManager.startRetryingWhenOnline()
                    Task {
                        await pairingManager.checkServerReachability()
                        await uploadManager.retryPending()
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .background:
                        locationService.appDidEnterBackground()
                    case .active:
                        locationService.appDidBecomeActive()
                        UploadBackgroundTime.shared.appDidBecomeActive()
                        VideoUploadQueue.shared.appDidBecomeActive()
                        Task { await uploadManager.retryPending() }
                        // Picks up changes made on the web, for the widgets.
                        Task { _ = try? await JourneyCatalog.shared.journeys() }
                    default:
                        break
                    }
                }
        }
    }
}
