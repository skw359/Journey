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
        // Siri can launch the app straight into the Start and Stop Journey intents, so they must
        // find this same recorder.
        AppDependencyManager.shared.add(dependency: recorder)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(recorder: recorder)
        }
    }
}
