// The CarPlay tabs: Record, Trip and Recent.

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
        var hasLocation: Bool
        var uploadState: FinishedJourney.UploadState?
        var catalogRevision: Int
    }

    private let interfaceController: CPInterfaceController
    private let services: AppServices
    /// The Record tab before and after a journey. `liveTab` takes its place while one records.
    private var recordTab = makeRecordTab()
    private let tripTab = CPInformationTemplate(title: "Trip", layout: .twoColumn, items: [], actions: [])
    private let recentTab = CPListTemplate(title: "Recent Drives", sections: [])

    private let tabBar: CPTabBarTemplate
    private var liveTab: CPListTemplate?
    private var liveCards: CarPlayLiveCards?
    private var stopItem: CPListItem?
    private var recordPage: CarPlayPage?
    private var tripPage: CarPlayPage?
    private var drives: [CarPlayDrive]?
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
        tabBar = CPTabBarTemplate(templates: [recordTab, tripTab, recentTab])

        Self.setTab(tripTab, title: "Trip", symbol: "location.north.line")
        Self.setTab(recentTab, title: "Recent", symbol: "list.bullet")
        refresh()
        interfaceController.setRootTemplate(tabBar, animated: false, completion: nil)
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
                hasLocation: services.locationService.latestLocation != nil,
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
        refresh()
        // Stopped somewhere else while the car was asking.
        if !new.isRecording, interfaceController.presentedTemplate is CPActionSheetTemplate { dismissPresented() }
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
        } else {
            refreshRecordTab()
        }
        let trip = CarPlayPage.trip(
            location: locationService.latestLocation,
            averageMph: locationService.isRecording ? locationService.averageSpeedMph : nil,
            useMetric: useMetric
        )
        if trip != tripPage {
            show(trip, in: tripTab, replacing: tripPage)
            tripPage = trip
        }
    }

    private static func makeRecordTab() -> CPInformationTemplate {
        let template = CPInformationTemplate(title: "Journey", layout: .twoColumn, items: [], actions: [])
        setTab(template, title: "Record", symbol: "record.circle")
        return template
    }

    private func refreshRecordTab() {
        // A new template each time, because the car can miss changes to one that's being swapped in.
        if liveTab != nil {
            recordTab = Self.makeRecordTab()
            recordPage = nil
        }
        let page = makeRecordPage()
        if page != recordPage {
            show(page, in: recordTab, replacing: recordPage)
            recordPage = page
        }
        if let liveTab {
            replaceFirstTab(liveTab, with: recordTab)
            self.liveTab = nil
            liveCards = nil
            stopItem = nil
        }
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
        replaceFirstTab(recordTab, with: live)
    }

    private func replaceFirstTab(_ old: CPTemplate, with new: CPTemplate) {
        let wasSelected = tabBar.selectedTemplate === old
        tabBar.updateTemplates([new, tripTab, recentTab])
        if wasSelected { tabBar.select(new) }
    }

    private func makeRecordPage() -> CarPlayPage {
        let place = GeocodingService.shared.placeLabel
        if let finished = services.journeyFinisher.finishedJourney {
            return .finished(
                miles: finished.metrics.distanceMiles,
                seconds: finished.metrics.totalSeconds,
                averageMph: finished.metrics.averageSpeedMph,
                uploadState: finished.uploadState,
                useMetric: useMetric
            )
        }
        return .ready(hasLocation: locationService.latestLocation != nil, place: place)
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
                recentTab.emptyViewTitleVariants = ["Couldn't Load Drives"]
            }
        }
    }

    private func showDrives(_ new: [CarPlayDrive]) {
        recentTab.emptyViewTitleVariants = ["No Drives Yet"]
        guard new != drives else { return }
        drives = new
        let items = new.map { CPListItem(text: $0.name, detailText: $0.detail) }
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
        showAlert(["Journey stopped but couldn't be saved yet. It will be recovered later.", "Not Saved Yet"])
    }

    private func showAlert(_ titles: [String]) {
        let alert = CPAlertTemplate(titleVariants: titles, actions: [
            CPAlertAction(title: "OK", style: .default) { [weak self] _ in self?.dismissPresented() }
        ])
        interfaceController.presentTemplate(alert, animated: true, completion: nil)
    }

    private func dismissPresented(then action: (() -> Void)? = nil) {
        guard interfaceController.presentedTemplate != nil else {
            action?()
            return
        }
        interfaceController.dismissTemplate(animated: true) { _, _ in action?() }
    }
}
