import WidgetKit
import SwiftUI

@main
struct JourneyLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        JourneyLiveActivityWidget()
        ThisWeekWidget()
        OnThisDayWidget()
        StartJourneyWidget()
    }
}
