// Recently Deleted: restore journeys, or delete them for good before their 7 days are up.

import SwiftUI

@Observable
final class RecentlyDeletedList {
    private(set) var journeys: [TrashedJourney] = []
    private(set) var isLoading = true
    private(set) var loadError: String?
    var actionError: String?

    func load() async {
        do {
            journeys = try await APIService.shared.fetchTrash()
            loadError = nil
        } catch {
            guard !Task.isCancelled else { return }
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    func restore(_ journey: TrashedJourney) async -> Bool {
        await change { try await JourneyCatalog.shared.restore(trashID: journey.id) }
    }

    func deletePermanently(_ journey: TrashedJourney) async -> Bool {
        await change { try await APIService.shared.permanentlyDeleteTrashedJourney(id: journey.id) }
    }

    func empty() async {
        _ = await change { try await APIService.shared.emptyTrash() }
    }

    /// Reloads either way, since a failure can mean the list is out of date.
    private func change(_ action: () async throws -> Void) async -> Bool {
        var succeeded = true
        do {
            try await action()
        } catch {
            actionError = error.localizedDescription
            succeeded = false
        }
        await load()
        return succeeded
    }
}

struct RecentlyDeletedScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var list = RecentlyDeletedList()
    @State private var path: [TrashedJourney] = []
    @State private var journeyToDelete: TrashedJourney?
    @State private var confirmsEmpty = false
    @State private var isBusy = false

    var body: some View {
        NavigationStack(path: $path) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.ignoresSafeArea())
                .navigationTitle("Recently Deleted")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !list.journeys.isEmpty {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Empty", role: .destructive) { confirmsEmpty = true }
                                .tint(AppConstants.redAction)
                                .disabled(isBusy)
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                .navigationDestination(for: TrashedJourney.self) { journey in
                    TrashedJourneyScreen(
                        journey: journey,
                        isBusy: isBusy,
                        onRestore: { restore(journey) },
                        onDelete: { journeyToDelete = journey }
                    )
                }
        }
        .tint(AppConstants.journeyGreen)
        .task { await list.load() }
        .alert("Delete Permanently?", isPresented: isPresent($journeyToDelete), presenting: journeyToDelete) { journey in
            Button("Cancel", role: .cancel) {}
            Button("Delete Permanently", role: .destructive) { deletePermanently(journey) }
        } message: { journey in
            Text("\u{201C}\(journey.displayName)\u{201D} and its photos and videos will be deleted for good. This can't be undone.")
        }
        .alert("Empty Recently Deleted?", isPresented: $confirmsEmpty) {
            Button("Cancel", role: .cancel) {}
            Button("Delete All", role: .destructive) { empty() }
        } message: {
            Text("Everything in Recently Deleted, including photos and videos, will be deleted for good. This can't be undone.")
        }
        .alert("Something Went Wrong", isPresented: isPresent($list.actionError), presenting: list.actionError) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    @ViewBuilder
    private var content: some View {
        if list.isLoading {
            ProgressView()
                .tint(AppConstants.journeyGreen)
        } else if list.journeys.isEmpty, let error = list.loadError {
            ContentUnavailableView {
                Label("Couldn't Load", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again") { Task { await list.load() } }
            }
        } else if list.journeys.isEmpty {
            ContentUnavailableView(
                "Nothing Here",
                systemImage: "trash",
                description: Text("Journeys you delete stay here for 7 days.")
            )
        } else {
            List {
                Section {
                    ForEach(list.journeys) { journey in
                        NavigationLink(value: journey) {
                            TrashedJourneyRow(journey: journey)
                        }
                        .listRowBackground(AppConstants.darkCardBackground)
                        .swipeActions(edge: .leading) {
                            Button("Restore", systemImage: "arrow.uturn.backward") { restore(journey) }
                                .tint(AppConstants.electricBlue)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            // Not destructive: that role hides the row before the alert is answered.
                            Button("Delete", systemImage: "trash") { journeyToDelete = journey }
                                .tint(AppConstants.redAction)
                        }
                    }
                } footer: {
                    Text("Journeys are deleted for good after 7 days.")
                        .font(.montserrat(size: 12))
                }
            }
            .scrollContentBackground(.hidden)
            .disabled(isBusy)
            .refreshable { await list.load() }
        }
    }

    private func restore(_ journey: TrashedJourney) {
        run {
            if await list.restore(journey) { path = [] }
        }
    }

    private func deletePermanently(_ journey: TrashedJourney) {
        run {
            if await list.deletePermanently(journey) { path = [] }
        }
    }

    private func empty() {
        run { await list.empty() }
    }

    private func run(_ action: @escaping () async -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            await action()
            isBusy = false
        }
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}

private struct TrashedJourneyRow: View {
    let journey: TrashedJourney
    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetricUnits = false

    var body: some View {
        HStack(spacing: 12) {
            TravelModeIcon(mode: journey.travelMode)

            VStack(alignment: .leading, spacing: 4) {
                Text(journey.displayName)
                    .font(.montserrat(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(facts)
                    .font(.montserrat(size: 12))
                    .foregroundStyle(AppConstants.secondaryText)
                    .lineLimit(1)
                Text([journey.reason, journey.timeLeft()].compactMap { $0 }.joined(separator: " \u{2022} "))
                    .font(.montserrat(size: 12, weight: .medium))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var facts: String {
        let distance = "\(DistanceFormatter.format(journey.distanceMiles, useMetric: useMetricUnits)) \(DistanceFormatter.unit(useMetric: useMetricUnits))"
        return [journey.startDate?.formatted(date: .abbreviated, time: .omitted), distance]
            .compactMap { $0 }
            .joined(separator: " \u{2022} ")
    }
}
