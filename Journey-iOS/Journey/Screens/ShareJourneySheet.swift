import SwiftUI

struct ShareJourneySheet: View {
    let detail: JourneyDetail

    private static let noExpiry = 0

    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetricUnits = false
    @Environment(\.dismiss) private var dismiss
    @State private var shares: [JourneyShare] = []
    @State private var hideMeters = 400
    @State private var days = 7
    @State private var includePhotos = true
    @State private var isBusy = false
    @State private var copiedID: String?
    @State private var errorMessage: String?

    private var hasMedia: Bool { !detail.viewableMedia.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                optionsSection
                createSection
                if !shares.isEmpty {
                    linksSection
                }
            }
            .font(.montserrat(size: 15))
            .navigationTitle("Share Journey")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(AppConstants.journeyGreen)
        .task { await loadShares() }
    }

    private var optionsSection: some View {
        Section {
            Picker("Hide start and end", selection: $hideMeters) {
                Text(useMetricUnits ? "At least 400 m" : "At least ¼ mile").tag(400)
                Text(useMetricUnits ? "At least 800 m" : "At least ½ mile").tag(800)
                Text(useMetricUnits ? "At least 1.6 km" : "At least 1 mile").tag(1600)
                Text("Show full route").tag(0)
            }
            Picker("Link works for", selection: $days) {
                Text("1 day").tag(1)
                Text("7 days").tag(7)
                Text("30 days").tag(30)
                Text("Until turned off").tag(Self.noExpiry)
            }
            if hasMedia {
                Toggle("Include photos and videos", isOn: $includePhotos)
            }
        } header: {
            Text("Anyone with the link can see this journey's name, date and times, route, stats and saved spots, without signing in.")
                .font(.montserrat(size: 13))
                .textCase(nil)
        } footer: {
            if hideMeters == 0 {
                Text("The link will show exactly where this journey began and ended.")
                    .font(.montserrat(size: 12))
                    .foregroundStyle(AppConstants.redAction)
            }
        }
    }

    private var createSection: some View {
        Section {
            Button {
                Task { await createShare() }
            } label: {
                HStack {
                    Text("Create Link")
                        .font(.montserrat(size: 15, weight: .semibold))
                    Spacer()
                    if isBusy { ProgressView() }
                }
            }
            .disabled(isBusy)
        } footer: {
            if let errorMessage {
                Text(errorMessage)
                    .font(.montserrat(size: 12))
                    .foregroundStyle(AppConstants.redAction)
            }
        }
    }

    private var linksSection: some View {
        Section("Links") {
            ForEach(shares) { share in
                linkRow(share)
            }
        }
    }

    private func linkRow(_ share: JourneyShare) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(share.url.absoluteString)
                .font(.montserrat(size: 13, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            Text(share.summary)
                .font(.montserrat(size: 12))
                .foregroundStyle(AppConstants.secondaryText)
            HStack(spacing: 20) {
                ShareLink(item: share.url, subject: Text(detail.name ?? "Journey")) {
                    Text("Send")
                }
                Button(copiedID == share.id ? "Copied" : "Copy") {
                    UIPasteboard.general.string = share.url.absoluteString
                    copiedID = share.id
                }
                Spacer()
                Button("Turn Off", role: .destructive) {
                    Task { await turnOff(share) }
                }
                .tint(AppConstants.redAction)
                .disabled(isBusy)
            }
            .font(.montserrat(size: 14, weight: .semibold))
            // Without this a Form row fires every button in it at once.
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    private func loadShares() async {
        do {
            let loaded = try await APIService.shared.fetchShares(journeyID: detail.id)
            let created = shares.filter { share in !loaded.contains { $0.id == share.id } }
            shares = created + loaded
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func createShare() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let share = try await APIService.shared.createShare(JourneyShareOptions(
                routeId: detail.id,
                expiresInDays: days == Self.noExpiry ? nil : days,
                hideMeters: hideMeters,
                includePhotos: hasMedia && includePhotos
            ))
            withAnimation { shares.insert(share, at: 0) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func turnOff(_ share: JourneyShare) async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            try await APIService.shared.deleteShare(id: share.id)
            withAnimation { shares.removeAll { $0.id == share.id } }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
