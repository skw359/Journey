// Confirms combining the picked journeys and names the result.

import SwiftUI

struct CombineJourneysSheet: View {
    let plan: CombinePlan
    /// Gets the combined journey's ID.
    let onCombined: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var isCombining = false
    @State private var errorMessage: String?

    init(plan: CombinePlan, onCombined: @escaping (String) -> Void) {
        self.plan = plan
        self.onCombined = onCombined
        _name = State(initialValue: plan.suggestedName)
    }

    private var nameIsValid: Bool { (try? JourneyName.validated(name)) != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $name)
                        .submitLabel(.done)
                }

                Section {
                    ForEach(Array(plan.journeys.enumerated()), id: \.element.id) { index, journey in
                        row(journey, gap: plan.gap(after: index))
                    }
                } header: {
                    Text("\(plan.journeys.count) Journeys")
                } footer: {
                    if plan.hasLargeGap {
                        Text("There's a long break between some of these. The combined journey will include that time, and a straight line across any distance between them.")
                            .font(.montserrat(size: 12))
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    Button {
                        Task { await combine() }
                    } label: {
                        HStack {
                            Text("Combine Journeys")
                                .font(.montserrat(size: 15, weight: .semibold))
                            Spacer()
                            if isCombining { ProgressView() }
                        }
                    }
                    .disabled(isCombining || !nameIsValid)
                } footer: {
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.montserrat(size: 12))
                            .foregroundStyle(AppConstants.redAction)
                    } else {
                        Text("Any share links to these journeys will stop working. You can undo this later from the combined journey's menu.")
                            .font(.montserrat(size: 12))
                    }
                }
            }
            .font(.montserrat(size: 15))
            .navigationTitle("Combine Journeys")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isCombining)
                }
            }
        }
        .tint(AppConstants.journeyGreen)
        .interactiveDismissDisabled(isCombining)
    }

    private func row(_ journey: JourneySummary, gap: TimeInterval?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(journey.displayName)
                .font(.montserrat(size: 15, weight: .semibold))
                .lineLimit(2)
            if let start = journey.startDate {
                Text(start.formatted(date: .abbreviated, time: .shortened))
                    .font(.montserrat(size: 12))
                    .foregroundStyle(AppConstants.secondaryText)
            }
            JourneyMetadataRow(summary: journey, fontSize: 12)
            if let later = gap.flatMap(CombinePlan.describe) {
                Label(later, systemImage: "arrow.down")
                    .font(.montserrat(size: 12, weight: .medium))
                    .foregroundStyle(AppConstants.secondaryText)
                    .padding(.top, 4)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func combine() async {
        isCombining = true
        errorMessage = nil
        defer { isCombining = false }
        do {
            let id = try await JourneyCatalog.shared.combine(plan.journeys.map(\.id), name: name)
            onCombined(id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
