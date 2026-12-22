// Starts and stops recording from Control Center, the Lock Screen and the Action button.

import AppIntents
import SwiftUI
import WidgetKit

struct RecordJourneyControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: RecordingStatus.controlKind, provider: Provider()) { isRecording in
            ControlWidgetToggle("Journey", isOn: isRecording, action: SetRecordingIntent()) { isOn in
                Label(isOn ? "Recording" : "Start", systemImage: isOn ? "stop.circle.fill" : "play.circle.fill")
            }
            .tint(stopRed)
        }
        .displayName("Record Journey")
        .description("Start or stop recording a journey.")
    }

    private nonisolated struct Provider: ControlValueProvider {
        var previewValue: Bool { false }

        func currentValue() async throws -> Bool { RecordingStatus.startedAt != nil }
    }
}
