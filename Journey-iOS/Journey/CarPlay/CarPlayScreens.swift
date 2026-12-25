// What the car shows: the start screen, the recording pages, then the summary.

import CarPlay
import SwiftUI

final class CarPlayScreens {
    private static let updateInterval: Duration = .seconds(1)

    /// What changes which screen is up, or the list of drives.
    private struct Phase: Equatable, Sendable {
        var isRecording: Bool
        var finishedID: UUID?
        var uploadState: FinishedJourney.UploadState?
        var catalogRevision: Int
    }

    private enum Screen {
        case start(CarPlayCanvas)
        case recording(CarPlayRecordingScreen)
        case finished(CarPlayCanvas, id: UUID)

        var canvas: CarPlayCanvas {
            switch self {
            case .start(let canvas), .finished(let canvas, _): canvas
            case .recording(let screen): screen.canvas
            }
        }
    }

    private let interfaceController: CPInterfaceController
    private let window: CPWindow
    private let services: AppServices
    private var screen: Screen?
    private let drivesList = CPListTemplate(title: "Recent Drives", sections: [])
    private var drives: [CarPlayDrive]?
    private var couldNotLoadDrives = false
    private var phase: Phase?
    private var phaseTask: Task<Void, Never>?
    private var updateTask: Task<Void, Never>?
    private var drivesTask: Task<Void, Never>?

    private var locationService: LocationService { services.locationService }
    private var confirmsStop: Bool {
        UserDefaults.standard.object(forKey: AppConstants.confirmBeforeStoppingKey) as? Bool ?? true
    }

    init(interfaceController: CPInterfaceController, window: CPWindow, services: AppServices) {
        self.interfaceController = interfaceController
        self.window = window
        self.services = services
        fillDrivesList()
        refresh()
        followPhase()
    }

    func disconnect() {
        phaseTask?.cancel()
        updateTask?.cancel()
        drivesTask?.cancel()
    }

    func startRefreshing() {
        screen?.canvas.settle()
        loadDrives()
        updateTask?.cancel()
        updateTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.update()
                try? await Task.sleep(for: Self.updateInterval)
            }
        }
    }

    func stopRefreshing() {
        updateTask?.cancel()
    }

    // MARK: - Following the recording

    /// The iPhone, Siri and the widget can start or stop the same recording.
    private func followPhase() {
        let services = services
        let phases = Observations {
            Phase(
                isRecording: services.locationService.isRecording,
                finishedID: services.journeyFinisher.finishedJourney?.id,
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

    private func update() {
        if let location = locationService.latestLocation {
            GeocodingService.shared.updateLocation(location, speedMph: locationService.currentSpeedMph)
        }
        if case .recording(let recording) = screen { recording.update() }
    }

    // MARK: - Screens

    private func refresh() {
        if locationService.isRecording {
            if case .recording = screen { return }
            show(.recording(CarPlayRecordingScreen(
                window: window, locationService: locationService,
                stop: { [weak self] in self?.confirmStop() },
                showDrives: { [weak self] in self?.showDrivesList() }
            )))
        } else if let finished = services.journeyFinisher.finishedJourney {
            if case .finished(let canvas, finished.id) = screen {
                // The upload may have moved on.
                canvas.redraw()
                return
            }
            let page = CarPlayFinishedPage(finished: finished, finisher: services.journeyFinisher)
            show(.finished(CarPlayCanvas(window: window, content: page, backupTitle: "Done") { [weak self] in
                self?.done()
            }, id: finished.id))
        } else {
            if case .start = screen { return }
            show(.start(CarPlayCanvas(window: window, content: CarPlayStartView(), backupTitle: "Record") { [weak self] in
                self?.start()
            }))
        }
    }

    private func show(_ new: Screen) {
        screen = new
        new.canvas.show(on: interfaceController)
    }

    // MARK: - Recent drives

    private func showDrivesList() {
        guard interfaceController.topTemplate !== drivesList else { return }
        interfaceController.pushTemplate(drivesList, animated: true, completion: nil)
    }

    private func loadDrives() {
        drivesTask?.cancel()
        drivesTask = Task { [weak self] in
            let journeys = try? await JourneyCatalog.shared.journeys()
            guard let self, !Task.isCancelled else { return }
            if let journeys {
                let useMetric = UserDefaults.standard.bool(forKey: AppConstants.useMetricUnitsKey)
                setDrives(CarPlayDrive.recent(in: journeys, useMetric: useMetric))
            } else if ServerPairing.stored == nil {
                setDrives([])
            } else if drives == nil {
                couldNotLoadDrives = true
                fillDrivesList()
            }
        }
    }

    private func setDrives(_ new: [CarPlayDrive]) {
        guard new != drives else { return }
        drives = new
        couldNotLoadDrives = false
        fillDrivesList()
    }

    private func fillDrivesList() {
        drivesList.emptyViewTitleVariants = [couldNotLoadDrives ? "Couldn't Load Drives" : "No Drives Yet"]
        let items = (drives ?? []).map { CPListItem(text: $0.name, detailText: $0.detail) }
        drivesList.updateSections(items.isEmpty ? [] : [CPListSection(items: items)])
    }

    // MARK: - Starting and stopping

    private func start() {
        // An alert covers the start screen, but taps on it could still move the bar underneath.
        guard case .start = screen, interfaceController.presentedTemplate == nil else { return }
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

    private func done() {
        guard case .finished = screen, interfaceController.presentedTemplate == nil else { return }
        services.journeyFinisher.dismiss()
        refresh()
    }

    private func confirmStop() {
        guard confirmsStop else { return stop() }
        guard interfaceController.presentedTemplate == nil else { return }
        let sheet = CPActionSheetTemplate(title: "Stop this journey?", message: nil, actions: [
            CPAlertAction(title: "Stop Journey", style: .destructive) { [weak self] _ in
                self?.dismissPresented { self?.stop() }
            },
            CPAlertAction(title: "Keep Recording", style: .cancel) { [weak self] _ in self?.dismissPresented() }
        ])
        interfaceController.presentTemplate(sheet, animated: true, completion: nil)
    }

    private func stop() {
        guard locationService.isRecording else { return }
        let finished = services.journeyFinisher.stop()
        refresh()
        guard finished == nil else { return }
        showAlert(["Journey stopped but couldn't be saved yet. It will be recovered later.", "Not Saved Yet"])
    }

    private func showAlert(_ titles: [String]) {
        let alert = CPAlertTemplate(titleVariants: titles, actions: [
            CPAlertAction(title: "OK", style: .default) { [weak self] _ in
                self?.dismissPresented { self?.screen?.canvas.settle() }
            }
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
