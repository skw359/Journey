import WidgetKit
import SwiftUI

@main
struct JourneyLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        JourneyLiveActivityWidget()
        LastJourneyWidget()
        MemoriesWidget()
        HeatmapWidget()
        ThisWeekWidget()
        StartJourneyWidget()
        RecordJourneyControl()
    }
}
