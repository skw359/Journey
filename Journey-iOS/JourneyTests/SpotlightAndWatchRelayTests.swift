import XCTest
@testable import Journey

/// What the Spotlight index adds and removes, and the watch's requests answered by the iPhone.
@MainActor
final class SpotlightAndWatchRelayTests: XCTestCase {
    // MARK: Spotlight

    func testAFirstRunOrAnotherAccountStartsTheIndexOver() {
        let journeys = [Fixture.journey("1"), Fixture.journey("2")]
        let fresh = JourneySpotlight.plan(for: journeys, account: "a", previous: nil)
        XCTAssertTrue(fresh.removeEverything)
        XCTAssertEqual(fresh.toIndex, ["1", "2"])

        let previous = JourneySpotlight.State(account: "b", fingerprints: ["9": "x"])
        let switched = JourneySpotlight.plan(for: journeys, account: "a", previous: previous)
        XCTAssertTrue(switched.removeEverything)
        XCTAssertEqual(switched.toIndex, ["1", "2"])
        XCTAssertEqual(switched.toRemove, [], "Everything of the other account is wiped, not deleted one by one")
    }

    func testOnlyChangedJourneysAreSentAgainAndDeletedOnesRemoved() {
        let kept = Fixture.journey("kept", name: "Same")
        let renamed = Fixture.journey("renamed", name: "Dallas Business Trip")
        let previous = JourneySpotlight.State(account: "a", fingerprints: [
            "kept": JourneySpotlight.fingerprint(kept),
            "renamed": JourneySpotlight.fingerprint(renamed),
            "deleted": "x"
        ])
        let plan = JourneySpotlight.plan(
            for: [kept, renamed.with(name: "Texas Business Trip")],
            account: "a",
            previous: previous
        )
        XCTAssertFalse(plan.removeEverything)
        XCTAssertEqual(plan.toIndex, ["renamed"])
        XCTAssertEqual(plan.toRemove, ["deleted"])

        let again = JourneySpotlight.plan(for: [kept], account: "a", previous: JourneySpotlight.State(account: "a", fingerprints: ["kept": JourneySpotlight.fingerprint(kept)]))
        XCTAssertEqual(again, JourneySpotlight.Plan(removeEverything: false, toIndex: [], toRemove: []))
    }

    func testSpotlightIdentifiersBelongToOneAccount() {
        let identifier = JourneySpotlight.uniqueIdentifier(journeyID: "42", account: "a")
        XCTAssertEqual(JourneySpotlight.journeyID(fromUniqueIdentifier: identifier, account: "a"), "42")
        XCTAssertNil(JourneySpotlight.journeyID(fromUniqueIdentifier: identifier, account: "b"))
        XCTAssertNil(JourneySpotlight.journeyID(fromUniqueIdentifier: "a/", account: "a"))
    }

    // MARK: Watch messages

    func testWatchRequestsSurviveTheTripThroughWatchConnectivity() {
        let requests: [WatchJourneyRequest] = [
            WatchJourneyRequest(.lastJourney),
            WatchJourneyRequest(.rename(journeyID: "7", name: "Weekend")),
            WatchJourneyRequest(.setTravelMode(journeyID: "7", mode: .train)),
            WatchJourneyRequest(.statistics(.past7Days))
        ]
        for request in requests {
            XCTAssertEqual(WatchJourneyRequest(message: request.message), request)
        }
        XCTAssertNil(WatchJourneyRequest(message: ["ping": "1"]), "Pings aren't journey requests")
        XCTAssertNil(WatchJourneyRequest(message: ["type": "journeyRequest", "action": "setTravelMode", "journeyID": "7", "mode": "boat"]))

        let reply = WatchJourneyReply.success("Done.", journeyID: "7", journeyName: "Weekend")
        XCTAssertEqual(WatchJourneyReply(message: reply.message), reply)
        XCTAssertNil(WatchJourneyReply(message: [:]), "An empty reply from an older iPhone app isn't a success")
    }

    func testTheIPhoneAnswersTheWatchAboutTheLastJourney() async {
        let server = FakeJourneyServer([
            Fixture.journey("old", name: "Old", end: "2026-12-01T15:00:00Z"),
            Fixture.journey("new", name: "Weekend", end: "2026-12-07T15:00:00Z", miles: "10.00", duration: "0h 30m", mode: "drive")
        ])
        var pending = false
        let handler = WatchJourneyRequestHandler(
            catalog: server.catalog(),
            hasPendingTrips: { pending },
            useMetric: { false },
            now: { Fixture.date("2026-12-08T17:00:00Z") },
            calendar: Fixture.calendar
        )

        let reply = await handler.reply(to: WatchJourneyRequest(.lastJourney))
        XCTAssertTrue(reply.succeeded)
        XCTAssertEqual(reply.journeyID, "new")
        XCTAssertEqual(reply.journeyName, "Weekend")
        XCTAssertEqual(reply.spoken, "Your last journey, \u{201C}Weekend\u{201D}, was yesterday. You drove 10.0 miles in 30 minutes.")

        pending = true
        let whileUploading = await handler.reply(to: WatchJourneyRequest(.lastJourney))
        XCTAssertTrue(whileUploading.spoken.hasPrefix("Your newest trip is still uploading"))
    }

    func testTheWatchOnlyHearsSuccessAfterTheServerAcceptsTheChange() async {
        let server = FakeJourneyServer([Fixture.journey("7", name: "Weekend")])
        let handler = WatchJourneyRequestHandler(catalog: server.catalog(), hasPendingTrips: { false })

        let renamed = await handler.reply(to: WatchJourneyRequest(.rename(journeyID: "7", name: " Road Trip ")))
        XCTAssertEqual(renamed, .success("Renamed it to \u{201C}Road Trip\u{201D}.", journeyID: "7", journeyName: "Road Trip"))

        server.failure = APIError.httpError(500)
        let failed = await handler.reply(to: WatchJourneyRequest(.setTravelMode(journeyID: "7", mode: .drive)))
        XCTAssertFalse(failed.succeeded)
        XCTAssertEqual(failed.spoken, JourneyIntentError.serverUnavailable.spoken)
        XCTAssertTrue(server.modeChanges.isEmpty)

        server.failure = nil
        let empty = await handler.reply(to: WatchJourneyRequest(.rename(journeyID: "7", name: "  ")))
        XCTAssertEqual(empty, .failure(JourneyIntentError.nameEmpty.spoken))
        XCTAssertEqual(server.renames.count, 1)
    }

    func testTheWatchCanAskForStatistics() async {
        let server = FakeJourneyServer([
            Fixture.journey("1", end: "2026-12-07T15:00:00Z", miles: "10.00", duration: "1h 0m", mode: "drive"),
            Fixture.journey("2", end: "2026-11-01T15:00:00Z", miles: "99.00", duration: "1h 0m", mode: "drive")
        ])
        let handler = WatchJourneyRequestHandler(
            catalog: server.catalog(),
            hasPendingTrips: { false },
            useMetric: { false },
            now: { Fixture.date("2026-12-08T17:00:00Z") },
            calendar: Fixture.calendar
        )
        let reply = await handler.reply(to: WatchJourneyRequest(.statistics(.thisWeek)))
        XCTAssertEqual(reply.spoken, "You took 1 journey this week, covering 10.0 miles in 1 hour.")
    }
}

/// The new actions, run as Siri would run them, on a phone that isn't paired.
@MainActor
final class SavedJourneyIntentsUnpairedTests: XCTestCase {
    override func setUp() async throws {
        // A paired simulator would send these to a real server.
        try XCTSkipIf(ServerPairing.stored != nil, "This simulator is paired")
    }

    func testEveryActionRefusesWithAReasonInsteadOfPretending() async throws {
        let journey = JourneyEntity(summary: Fixture.journey("1"))
        var rename = RenameJourneyIntent()
        rename.name = "New"
        var setMode = SetJourneyTravelModeIntent()
        setMode.mode = .drive
        var details = GetJourneyDetailsIntent()
        details.journey = journey
        var find = FindJourneysIntent()
        find.text = "Dallas"

        let actions: [(String, () async throws -> Void)] = [
            ("rename", { _ = try await rename.perform() }),
            ("set mode", { _ = try await setMode.perform() }),
            ("details", { _ = try await details.perform() }),
            ("find", { _ = try await find.perform() }),
            ("statistics", { _ = try await JourneyStatisticsIntent(period: .thisWeek).perform() }),
            ("entity query", { _ = try await JourneyEntityQuery().entities(matching: "Dallas") })
        ]
        for (name, run) in actions {
            do {
                try await run()
                XCTFail("\(name) reported success while unpaired")
            } catch {
                XCTAssertEqual(error as? JourneyIntentError, .notPaired, name)
            }
        }
    }
}
