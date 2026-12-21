// Year in Review banner for the Journeys list.

import SwiftUI

struct YearReviewBanner: View {
    let year: Int
    let action: () -> Void

    var body: some View {
        let current = year == Calendar.current.component(.year, from: Date())
        Button(action: action) {
            HStack(spacing: 16) {
                Text(verbatim: String(year))
                    .font(.montserrat(size: 34, weight: .heavy))
                    .tracking(-1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "Your \(year) in review")
                        .font(.montserrat(size: 16, weight: .bold))
                    Text(current ? "Your year so far, told as a story you can share." : "Relive the year and share the highlights.")
                        .font(.montserrat(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    Color(red: 0.03, green: 0.07, blue: 0.05)
                    RadialGradient(colors: [AppConstants.journeyGreen.opacity(0.55), .clear], center: .topLeading, startRadius: 0, endRadius: 260)
                    RadialGradient(colors: [AppConstants.electricBlue.opacity(0.35), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 220)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(JourneyCardButtonStyle())
        .accessibilityLabel(Text(verbatim: "Your \(year) in review"))
        .accessibilityHint("Opens your year as a story")
    }

    // Same rule as the server: December reviews this year, other months the last one.
    static func year(for journeys: [JourneySummary], now: Date = Date()) -> Int? {
        let calendar = Calendar.current
        let years = Set(journeys.compactMap { $0.startDate.map { calendar.component(.year, from: $0) } })
        guard let newest = years.max() else { return nil }
        let thisYear = calendar.component(.year, from: now)
        if calendar.component(.month, from: now) == 12 && years.contains(thisYear) { return thisYear }
        if years.contains(thisYear - 1) { return thisYear - 1 }
        return newest
    }
}
