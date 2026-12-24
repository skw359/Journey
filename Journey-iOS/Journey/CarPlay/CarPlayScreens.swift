// What the car shows: the start screen, then the Record, Trip and Recent tabs once a journey starts.

import CarPlay
import SwiftUI

final class CarPlayScreens {
    /// Apple's CarPlay guidelines ask driving task apps to refresh at most every 10 seconds. iOS
    /// doesn't enforce it, and Journey isn't on the App Store; raise this before submitting it.
    private static let refreshInterval: Duration = .seconds(1)

    /// What the pages show right away instead of at the next refresh.
    private struct Phase: Equatable, Sendable {
        var isRecording: Bool
        var isWaitingForGPS: Bool
        var uploadState: FinishedJourney.UploadState?
        var catalogRevision: Int
    }

    private let interfaceController: CPInterfaceController
    private let services: AppServices
    /// The start screen is an alert, because only alerts have one long, centered button and hide the
    /// wallpaper. This empty page sits under it.
    private var startPage: CPListTemplate?
    private var startAlert: CPAlertTemplate?
    /// CarPlay shows one alert at a time and refuses a second, so nothing else may open one meanwhile.
    private var isChangingAlert = false

    /// The tabs are made again each time they replace the start screen, because the car can miss
    /// changes to a template that isn't showing.
    private var tabBar: CPTabBarTemplate?
    private var tripTab = makeInformationTab(title: "Trip", symbol: "location.north.line")
    private var recentTab = CPListTemplate(title: "Recent Drives", sections: [])
    private var liveTab: CPListTemplate?
    private var finishedTab: CPInformationTemplate?
    private var liveCards: CarPlayLiveCards?
    private var stopItem: CPListItem?
    private var finishedPage: CarPlayPage?
    private var tripPage: CarPlayPage?
    private var drives: [CarPlayDrive]?
    private var couldNotLoadDrives = false
    private var phase: Phase?
    private var phaseTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var drivesTask: Task<Void, Never>?

    private var locationService: LocationService { services.locationService }
    private var useMetric: Bool { UserDefaults.standard.bool(forKey: AppConstants.useMetricUnitsKey) }
    private var confirmsStop: Bool {
        UserDefaults.standard.object(forKey: AppConstants.confirmBeforeStoppingKey) as? Bool ?? true
    }

    init(interfaceController: CPInterfaceController, services: AppServices) {
        self.interfaceController = interfaceController
        self.services = services
        refresh()
        followPhase()
    }

    func disconnect() {
        phaseTask?.cancel()
        refreshTask?.cancel()
        drivesTask?.cancel()
    }

    func startRefreshing() {
        loadDrives()
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.updatePlace()
                self?.refresh()
                try? await Task.sleep(for: Self.refreshInterval)
            }
        }
    }

    func stopRefreshing() {
        refreshTask?.cancel()
    }

    // MARK: - Following the recording

    /// The iPhone, Siri and the widget can start or stop the same recording.
    private func followPhase() {
        let services = services
        let phases = Observations {
            Phase(
                isRecording: services.locationService.isRecording,
                isWaitingForGPS: services.locationService.routeCoordinates.isEmpty,
                uploadState: services.journeyFinisher.finishedJourney?.uploadState,
                catalogRevision: JourneyCatalog.shared.revision
            )
        }
        phaseTask = Task { [weak self] in
            for await phase in phases {
                self?.phaseChanged(to: phase)
            }
        }
    }

    private func phaseChanged(to new: Phase) {
        guard new != phase else { return }
        let old = phase
        phase = new
        if !new.isRecording, interfaceController.presentedTemplate is CPActionSheetTemplate {
            // Stopped somewhere else while the car was asking.
            dismissPresented { [weak self] in self?.refresh() }
        } else {
            refresh()
        }
        if new.uploadState == .saved || new.catalogRevision != old?.catalogRevision { loadDrives() }
    }

    private func updatePlace() {
        guard let location = locationService.latestLocation else { return }
        GeocodingService.shared.updateLocation(location, speedMph: locationService.currentSpeedMph)
    }

    // MARK: - Pages

    private func refresh() {
        if locationService.isRecording {
            refreshLiveTab()
        } else if let finished = services.journeyFinisher.finishedJourney {
            refreshFinishedTab(finished)
        } else {
            showStartPage()
        }
        if tabBar == nil {
            showStartAlert()
        } else {
            refreshTripTab()
            hideStartAlert()
        }
    }

    private func showStartPage() {
        guard startPage == nil else { return }
        let page = CPListTemplate(title: nil, sections: [])
        startPage = page
        tabBar = nil
        clearLiveTab()
        clearFinishedTab()
        interfaceController.setRootTemplate(page, animated: false, completion: nil)
    }

    private func showStartAlert() {
        guard interfaceController.presentedTemplate == nil, !isChangingAlert else { return }
        let alert = Self.makeStartAlert { [weak self] in self?.start() }
        startAlert = alert
        isChangingAlert = true
        interfaceController.presentTemplate(alert, animated: false) { [weak self] _, _ in self?.isChangingAlert = false }
    }

    /// The watch's button as closely as CarPlay allows. iOS 26 ignores `CPAlertAction` colors, so the
    /// fill is the gray `cancel` style and the green dot is part of the title.
    static func makeStartAlert(record: @escaping () -> Void) -> CPAlertTemplate {
        CPAlertTemplate(titleVariants: [""], actions: [
            CPAlertAction(title: "🟢 Record Journey", style: .cancel) { _ in record() }
        ])
    }

    /// Tapping the button starts from here, but the iPhone, Siri and the widget can start one too.
    private func hideStartAlert() {
        guard let startAlert, interfaceController.presentedTemplate === startAlert, !isChangingAlert else { return }
        isChangingAlert = true
        interfaceController.dismissTemplate(animated: false) { [weak self] _, _ in
            self?.isChangingAlert = false
            self?.startAlert = nil
        }
    }

    private func refreshTripTab() {
        let trip = CarPlayPage.trip(
            location: locationService.latestLocation,
            averageMph: locationService.isRecording ? locationService.averageSpeedMph : nil,
            useMetric: useMetric
        )
        guard trip != tripPage else { return }
        show(trip, in: tripTab, replacing: tripPage)
        tripPage = trip
    }

    private func refreshFinishedTab(_ finished: FinishedJourney) {
        let page = CarPlayPage.finished(
            miles: finished.metrics.distanceMiles,
            seconds: finished.metrics.totalSeconds,
            averageMph: finished.metrics.averageSpeedMph,
            uploadState: finished.uploadState,
            useMetric: useMetric
        )
        let tab = finishedTab ?? Self.makeInformationTab(title: "Record", symbol: "record.circle")
        if page != finishedPage {
            show(page, in: tab, replacing: finishedPage)
            finishedPage = page
        }
        guard finishedTab == nil else { return }
        finishedTab = tab
        showFirstTab(tab, replacing: liveTab)
        clearLiveTab()
    }

    private func clearLiveTab() {
        liveTab = nil
        liveCards = nil
        stopItem = nil
    }

    private func clearFinishedTab() {
        finishedTab = nil
        finishedPage = nil
    }

    private func refreshLiveTab() {
        let stats = CarPlayLiveStats(
            miles: locationService.distanceMiles,
            mph: locationService.currentSpeedMph,
            seconds: locationService.elapsedSeconds,
            location: locationService.latestLocation,
            place: GeocodingService.shared.placeLabel,
            isWaitingForGPS: locationService.routeCoordinates.isEmpty,
            useMetric: useMetric
        )
        if let liveCards {
            liveCards.update(stats)
            if stopItem?.detailText != stats.caption { stopItem?.setDetailText(stats.caption) }
            return
        }
        let cards = CarPlayLiveCards(stats, scale: interfaceController.carTraitCollection.displayScale)
        let stop = CPListItem(text: "Stop Journey", detailText: stats.caption, image: CarPlayLiveCards.stopIcon)
        stop.handler = { [weak self] _, completion in
            self?.confirmStop()
            completion()
        }
        let live = CPListTemplate(title: nil, sections: [CPListSection(items: [cards.row, stop])])
        Self.setTab(live, title: "Record", symbol: "record.circle.fill")
        liveCards = cards
        stopItem = stop
        liveTab = live
        showFirstTab(live, replacing: finishedTab)
        clearFinishedTab()
    }

    private func showFirstTab(_ new: CPTemplate, replacing old: CPTemplate?) {
        if let tabBar {
            let wasSelected = tabBar.selectedTemplate === old
            tabBar.updateTemplates([new, tripTab, recentTab])
            if wasSelected { tabBar.select(new) }
            return
        }
        tripTab = Self.makeInformationTab(title: "Trip", symbol: "location.north.line")
        tripPage = nil
        refreshTripTab()
        recentTab = CPListTemplate(title: "Recent Drives", sections: [])
        Self.setTab(recentTab, title: "Recent", symbol: "list.bullet")
        fillRecentTab()
        let tabBar = CPTabBarTemplate(templates: [new, tripTab, recentTab])
        self.tabBar = tabBar
        startPage = nil
        interfaceController.setRootTemplate(tabBar, animated: false, completion: nil)
    }

    private static func makeInformationTab(title: String, symbol: String) -> CPInformationTemplate {
        let template = CPInformationTemplate(title: title, layout: .twoColumn, items: [], actions: [])
        setTab(template, title: title, symbol: symbol)
        return template
    }

    private func show(_ page: CarPlayPage, in template: CPInformationTemplate, replacing old: CarPlayPage?) {
        if page.title != old?.title { template.title = page.title }
        if page.rows != old?.rows {
            template.items = page.rows.map { CPInformationItem(title: $0.title, detail: $0.detail) }
        }
        // Replacing the buttons moves the focus of cars with a knob, so only when they change.
        if page.buttons != old?.buttons { template.actions = page.buttons.map(makeButton) }
    }

    private func makeButton(_ button: CarPlayPage.Button) -> CPTextButton {
        switch button {
        case .start: CPTextButton(title: "Start Journey", textStyle: .confirm) { [weak self] _ in self?.start() }
        case .done: CPTextButton(title: "Done", textStyle: .normal) { [weak self] _ in
            self?.services.journeyFinisher.dismiss()
        }
        }
    }

    private static func setTab(_ template: CPTemplate, title: String, symbol: String) {
        template.tabTitle = title
        template.tabImage = UIImage(systemName: symbol)
    }

    // MARK: - Recent drives

    private func loadDrives() {
        drivesTask?.cancel()
        drivesTask = Task { [weak self] in
            let journeys = try? await JourneyCatalog.shared.journeys()
            guard let self, !Task.isCancelled else { return }
            if let journeys {
                showDrives(CarPlayDrive.recent(in: journeys, useMetric: useMetric))
            } else if ServerPairing.stored == nil {
                showDrives([])
            } else if drives == nil {
                couldNotLoadDrives = true
                fillRecentTab()
            }
        }
    }

    private func showDrives(_ new: [CarPlayDrive]) {
        guard new != drives else { return }
        drives = new
        couldNotLoadDrives = false
        fillRecentTab()
    }

    private func fillRecentTab() {
        recentTab.emptyViewTitleVariants = [couldNotLoadDrives ? "Couldn't Load Drives" : "No Drives Yet"]
        let items = (drives ?? []).map { CPListItem(text: $0.name, detailText: $0.detail) }
        recentTab.updateSections(items.isEmpty ? [] : [CPListSection(items: items)])
    }

    // MARK: - Starting and stopping

    private func start() {
        // Tapping the car's screen means the app is open there, so While Using is enough.
        let readiness = StartJourneyReadiness(
            isPaired: ServerPairing.stored != nil,
            isRecording: locationService.isRecording,
            locationAuthorization: locationService.locationAuthorization,
            isInForeground: true
        )
        switch readiness {
        case .alreadyRecording:
            return
        case .notPaired:
            // CarPlay apps may not tell the driver to pick up the iPhone.
            showAlert(["Journey isn't connected to a server yet.", "No Server Connected"])
        case .locationDenied, .needsForeground:
            showAlert(["Journey doesn't have access to your location.", "No Location Access"])
        case .ready where locationService.locationAuthorization == .notDetermined:
            showAlert(["Journey doesn't have access to your location.", "No Location Access"])
        case .ready:
            services.journeyFinisher.dismiss()
            locationService.startRecording()
            refresh()
        }
    }

    private func confirmStop() {
        guard confirmsStop else { return stop() }
        let sheet = CPActionSheetTemplate(title: "Stop this journey?", message: nil, actions: [
            CPAlertAction(title: "Stop Journey", style: .destructive) { [weak self] _ in
                self?.dismissPresented { self?.stop() }
            },
            CPAlertAction(title: "Keep Recording", style: .cancel) { [weak self] _ in self?.dismissPresented() }
        ])
        interfaceController.presentTemplate(sheet, animated: true, completion: nil)
    }

    private func stop() {
        guard locationService.isRecording, services.journeyFinisher.stop() == nil else { return }
        // Go back to the start page, but leave its button until this alert is dismissed.
        isChangingAlert = true
        refresh()
        showAlert(["Journey stopped but couldn't be saved yet. It will be recovered later.", "Not Saved Yet"])
    }

    private func showAlert(_ titles: [String]) {
        let alert = CPAlertTemplate(titleVariants: titles, actions: [
            CPAlertAction(title: "OK", style: .default) { [weak self] _ in
                self?.dismissPresented { self?.refresh() }
            }
        ])
        isChangingAlert = true
        // The start screen's button is an alert too, so it has to go first.
        dismissPresented { [weak self] in
            self?.interfaceController.presentTemplate(alert, animated: true) { _, _ in self?.isChangingAlert = false }
        }
    }

    private func dismissPresented(then action: (() -> Void)? = nil) {
        guard interfaceController.presentedTemplate != nil else {
            action?()
            return
        }
        interfaceController.dismissTemplate(animated: true) { _, _ in action?() }
    }
}
