// Checks motion history on each background refresh and offers to record a drive or ride.

import CoreMotion
import UserNotifications
import WatchKit

/// The check log, newest first, in a form @AppStorage can watch.
nonisolated struct DriveLog: RawRepresentable {
    var lines: [String] = []

    init() {}
    init(rawValue: String) { lines = rawValue.split(separator: "\n").map(String.init) }
    var rawValue: String { lines.joined(separator: "\n") }
}

final class DriveMonitor {
    static let shared = DriveMonitor()

    static let enabledKey = "offerToRecordDrives"
    static let logKey = "driveCheckLog"
    static let refreshID = "driveCheck"
    static let categoryID = "driveOffer"
    nonisolated static let recordActionID = "record"

    private static let refreshInterval: TimeInterval = 15 * 60
    private static let history: TimeInterval = 30 * 60
    private static let lastHandledKey = "driveLastHandled"
    private static let logLimit = 20

    private let manager = CMMotionActivityManager()
    private let defaults = UserDefaults.standard

    var isEnabled: Bool { defaults.bool(forKey: Self.enabledKey) }
    var isDenied: Bool { CMMotionActivityManager.authorizationStatus() == .denied }

    static var category: UNNotificationCategory {
        UNNotificationCategory(identifier: categoryID, actions: [
            UNNotificationAction(identifier: recordActionID, title: "Record", options: .foreground),
            UNNotificationAction(identifier: "notNow", title: "Not now")
        ], intentIdentifiers: [])
    }

    /// Also asks for Motion access the first time, through the history query.
    func enable() {
        Task { _ = await samples(until: .now) }
        scheduleRefresh()
    }

    func scheduleRefresh() {
        guard isEnabled else { return }
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: .now + Self.refreshInterval,
            userInfo: Self.refreshID as NSString
        ) { _ in }
    }

    func check(isRecording: Bool) async {
        guard isEnabled else { return }
        scheduleRefresh()
        let now = Date.now
        if isRecording {
            defaults.set(now, forKey: Self.lastHandledKey)
            return
        }
        guard let trip = DriveDetector.currentTrip(in: await samples(until: now), at: now) else {
            log("no trip", at: now)
            return
        }
        let isNew = DriveDetector.isNew(trip, lastHandled: defaults.object(forKey: Self.lastHandledKey) as? Date)
        defaults.set(now, forKey: Self.lastHandledKey)
        let minutes = Int(now.timeIntervalSince(trip.start) / 60)
        log("\(trip.motion == .cycling ? "cycling" : "driving") \(minutes) min\(isNew ? ", offered" : "")", at: now)
        if isNew { await offer(trip.motion) }
    }

    private func offer(_ motion: DriveDetector.Motion) async {
        let content = UNMutableNotificationContent()
        content.title = motion == .cycling ? "Out for a ride?" : "On the road?"
        content.body = "Record this journey from here."
        content.sound = .default
        content.categoryIdentifier = Self.categoryID
        let request = UNNotificationRequest(identifier: Self.categoryID, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private func samples(until now: Date) async -> [DriveDetector.Sample] {
        guard CMMotionActivityManager.isActivityAvailable() else { return [] }
        return await withCheckedContinuation { continuation in
            manager.queryActivityStarting(from: now - Self.history, to: now, to: .main) { activities, _ in
                continuation.resume(returning: (activities ?? []).map { activity in
                    let motion: DriveDetector.Motion = activity.automotive ? .driving
                        : activity.cycling ? .cycling
                        : activity.walking || activity.running ? .onFoot
                        : activity.stationary ? .still : .unknown
                    return DriveDetector.Sample(start: activity.startDate, motion: motion,
                                                isConfident: activity.confidence != .low)
                })
            }
        }
    }

    // Shown in Settings, to judge how late and how often the checks really run.
    private func log(_ result: String, at date: Date) {
        let line = "\(date.formatted(date: .omitted, time: .shortened)) \(result)"
        var log = DriveLog(rawValue: defaults.string(forKey: Self.logKey) ?? "")
        log.lines = Array(([line] + log.lines).prefix(Self.logLimit))
        defaults.set(log.rawValue, forKey: Self.logKey)
    }
}
