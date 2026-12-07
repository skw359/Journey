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
    }

    static let shortcutTileColor: ShortcutTileColor = .lime
}
