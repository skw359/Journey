// The car's start screen: the watch's record button in the middle of a black screen.

import SwiftUI

struct CarPlayStartView: View {
    var body: some View {
        CarPlayScaled { scale, size in
            CarPlayWideButton(title: "Record Journey", showsDot: true, scale: scale)
                .frame(width: min(size.width * 0.8, 420 * scale), height: 68 * scale)
        }
    }
}
