// Siri phrases for Journey's actions. Listing them here also puts the actions in the Shortcuts
// app with no setup.

import AppIntents

struct JourneyShortcuts: AppShortcutsProvider {
    // Apple requires the app's name in every phrase. Because the app is called Journey,
    // "Start a \(.applicationName)" is spoken as "Start a journey".
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartJourneyIntent(),
            phrases: [
                "Start \(.applicationName)",
                "Start a \(.applicationName)",
                "Start a journey in \(.applicationName)",
                "Start a journey with \(.applicationName)",
                "Start a new \(.applicationName)",
                "Start recording in \(.applicationName)",
                "Record a \(.applicationName)"
            ],
            shortTitle: "Start Journey",
            systemImageName: "record.circle.fill"
        )
        AppShortcut(
            intent: StopJourneyIntent(),
            phrases: [
                "Stop \(.applicationName)",
                "Stop my \(.applicationName)",
                "Stop the \(.applicationName)",
                "Stop the journey in \(.applicationName)",
                "End my \(.applicationName)",
                "End the \(.applicationName)",
                "Stop recording in \(.applicationName)",
                "Finish my \(.applicationName)"
            ],
            shortTitle: "Stop Journey",
            systemImageName: "stop.circle.fill"
        )
        AppShortcut(
            intent: JourneyStatusIntent(),
            phrases: [
                "How far have I gone in \(.applicationName)",
                "How far have I gone on my \(.applicationName)",
                "How's my \(.applicationName) going",
                "How's my \(.applicationName)",
                "Check my \(.applicationName)",
                "\(.applicationName) status",
                "How long have I been on my \(.applicationName)"
            ],
            shortTitle: "Journey Status",
            systemImageName: "gauge.with.needle"
        )
    }

    static let shortcutTileColor: ShortcutTileColor = .lime
}
