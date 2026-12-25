// Connects the car's screen to the app. Named in Journey-Info.plist.

import CarPlay

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var screens: CarPlayScreens?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController,
        to window: CPWindow
    ) {
        AppServices.shared.startUp()
        screens = CarPlayScreens(interfaceController: interfaceController, window: window, services: .shared)
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnect interfaceController: CPInterfaceController,
        from window: CPWindow
    ) {
        screens?.disconnect()
        screens = nil
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        AppServices.shared.locationService.appDidBecomeActive()
        screens?.startRefreshing()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        screens?.stopRefreshing()
        AppServices.shared.locationService.appDidEnterBackground()
    }
}
