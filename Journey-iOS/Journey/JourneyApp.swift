import SwiftUI

@main
struct JourneyApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetricUnits = false
    private let services = AppServices.shared

    init() {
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
                .environment(services.pairingManager)
                .environment(services.locationService)
                .environment(services.uploadManager)
                .environment(services.uploadManager.attachments)
                .environment(services.journeyFinisher)
                .environment(services.navigator)
                .onOpenURL { url in
                    if let id = JourneySnapshot.journeyID(from: url) { services.navigator.open(journeyID: id) }
                }
                .onChange(of: useMetricUnits) { JourneyWidgets.updateUnits() }
                .onAppear { services.startUp() }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .background:
                        services.locationService.appDidEnterBackground()
                    case .active:
                        services.locationService.appDidBecomeActive()
                        UploadBackgroundTime.shared.appDidBecomeActive()
                        VideoUploadQueue.shared.appDidBecomeActive()
                        Task { await services.uploadManager.retryPending() }
                        // Picks up changes made on the web, for the widgets.
                        Task { _ = try? await JourneyCatalog.shared.journeys() }
                    default:
                        break
                    }
                }
        }
    }
}
