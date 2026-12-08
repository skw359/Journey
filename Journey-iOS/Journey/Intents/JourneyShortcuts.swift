// Siri phrases for Journey's actions. Listing them here also puts the actions in the Shortcuts
// app with no setup. Apple allows ten App Shortcuts per app; this uses all ten. Every other
// action (Get Journey Details, the generated Find Journeys) is still in the Shortcuts app.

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
                "Start a trip in \(.applicationName)",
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
                "Stop my trip in \(.applicationName)",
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
                "Check my recording in \(.applicationName)",
                "\(.applicationName) status",
                "How long have I been on my \(.applicationName)"
            ],
            shortTitle: "Journey Status",
            systemImageName: "gauge.with.needle"
        )
        // Siri asks which journey when none is named; a name it hears is matched by
        // JourneyEntityQuery, and several matches get a list to choose from.
        AppShortcut(
            intent: OpenJourneyIntent(),
            phrases: [
                "Open a trip in \(.applicationName)",
                "Open a journey in \(.applicationName)",
                "Open \(\.$target) in \(.applicationName)",
                "Show \(\.$target) in \(.applicationName)"
            ],
            shortTitle: "Open Journey",
            systemImageName: "map"
        )
        AppShortcut(
            intent: ShowLastJourneyIntent(),
            phrases: [
                "Show my last trip in \(.applicationName)",
                "Show my last \(.applicationName)",
                "Open my last trip in \(.applicationName)",
                "Open my last \(.applicationName)"
            ],
            shortTitle: "Show Last Journey",
            systemImageName: "clock.arrow.circlepath"
        )
        AppShortcut(
            intent: GetLastJourneyIntent(),
            phrases: [
                "Summarize my last trip in \(.applicationName)",
                "Summarize my last \(.applicationName)",
                "Tell me about my last \(.applicationName)",
                "Tell me about my last trip in \(.applicationName)",
                "How was my last \(.applicationName)",
                "How far was my last \(.applicationName)",
                "How long was my last \(.applicationName)"
            ],
            shortTitle: "Last Journey",
            systemImageName: "text.bubble"
        )
        AppShortcut(
            intent: RenameJourneyIntent(),
            phrases: [
                "Rename my last trip in \(.applicationName)",
                "Rename my last \(.applicationName)",
                "Name my last trip in \(.applicationName)",
                "Name my last \(.applicationName)"
            ],
            shortTitle: "Rename Last Journey",
            systemImageName: "pencil"
        )
        AppShortcut(
            intent: SetJourneyTravelModeIntent(),
            phrases: [
                "Mark my last trip as \(\.$mode) in \(.applicationName)",
                "Mark my last \(.applicationName) as \(\.$mode)",
                "Set my last trip to \(\.$mode) in \(.applicationName)",
                "Change my last \(.applicationName) to \(\.$mode)",
                "Change the travel mode of my last \(.applicationName)",
                "Change the travel mode of my last trip in \(.applicationName)"
            ],
            shortTitle: "Set Travel Mode",
            systemImageName: "car.fill"
        )
        AppShortcut(
            intent: JourneyStatisticsIntent(),
            phrases: [
                "Show my travel stats in \(.applicationName)",
                "Get my \(.applicationName) stats",
                "How far have I traveled \(\.$period) in \(.applicationName)",
                "How many trips have I taken \(\.$period) in \(.applicationName)",
                "Show my \(.applicationName) stats for \(\.$period)",
                "Show my travel stats for \(\.$period) in \(.applicationName)"
            ],
            shortTitle: "Travel Statistics",
            systemImageName: "chart.bar.fill"
        )
        AppShortcut(
            intent: FindJourneysIntent(),
            phrases: [
                "Find trips in \(.applicationName)",
                "Search \(.applicationName)",
                "Find my \(\.$travelMode) in \(.applicationName)",
                "Find my \(\.$travelMode) trips in \(.applicationName)",
                "Show my most recent \(\.$travelMode) in \(.applicationName)",
                "Show my trips from \(\.$period) in \(.applicationName)",
                "Find my trips from \(\.$period) in \(.applicationName)",
                "Show my \(\.$sort) trip in \(.applicationName)",
                "Find my \(\.$sort) trip in \(.applicationName)"
            ],
            shortTitle: "Find Journeys",
            systemImageName: "magnifyingglass"
        )
    }

    static let shortcutTileColor: ShortcutTileColor = .lime
}
