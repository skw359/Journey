// Entry point for the watch app.

import AppIntents
import SwiftUI

@main
struct JourneyWatchApp: App {
    @State private var recorder: JourneyRecorder

    init() {
        PhoneLink.shared.activate()
        let recorder = JourneyRecorder()
        _recorder = State(initialValue: recorder)
        // The Siri intents get JourneyRecorder through @Dependency, so the instance
        // added here must be the one the views use.
        AppDependencyManager.shared.add(dependency: recorder)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(recorder: recorder)
                .task { DriveMonitor.shared.scheduleRefresh() }
        }
        .backgroundTask(.appRefresh(DriveMonitor.refreshID)) { [recorder] in
            await DriveMonitor.shared.check(isRecording: recorder.isRecording)
        }
    }
}
