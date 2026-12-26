import CoreLocation
import XCTest
@testable import Journey

@MainActor
final class DeleteAndCombineCatalogTests: XCTestCase {
    private let a = Fixture.journey("a", name: "Out", start: "2026-12-01T08:00:00.000Z", end: "2026-12-01T09:00:00.000Z")
    private let b = Fixture.journey("b", name: "Back", start: "2026-12-01T17:00:00.000Z", end: "2026-12-01T18:00:00.000Z")

    func testDeletingTakesTheJourneyOffTheListWidgetsAndSpotlight() async throws {
        let server = FakeJourneyServer([a, b])
        let catalog = server.catalog()
        _ = try await catalog.journeys()
        try await catalog.delete("a")

        XCTAssertEqual(server.deleted, ["a"])
        XCTAssertEqual(server.published.last?.map(\.id), ["b"], "What the widgets and Spotlight are given")
        let left = try await catalog.journeys()
        XCTAssertEqual(left.map(\.id), ["b"])
        XCTAssertEqual(server.fetchCount, 1, "The list isn't downloaded again")
    }

    func testAJourneyThatsAlreadyGoneCountsAsDeleted() async throws {
        let server = FakeJourneyServer([a, b])
        let catalog = server.catalog()
        _ = try await catalog.journeys()
        server.failure = APIError.serverError(404, "Journey not found")
        try await catalog.delete("a")
        let left = try await catalog.journeys()
        XCTAssertEqual(left.map(\.id), ["b"])
    }

    func testAFailedDeleteChangesNothing() async throws {
        let server = FakeJourneyServer([a, b])
        let catalog = server.catalog()
        _ = try await catalog.journeys()
        server.failure = APIError.serverError(500, "Internal server error")
        do {
            try await catalog.delete("a")
            XCTFail("Expected an error")
        } catch {}
        let left = try await catalog.journeys()
        XCTAssertEqual(left.map(\.id), ["a", "b"])
    }

    func testCombiningAndUndoingDownloadTheListAgain() async throws {
        let server = FakeJourneyServer([a, b])
        let catalog = server.catalog()
        _ = try await catalog.journeys()

        let id = try await catalog.combine(["a", "b"], name: "  Day trip ")
        XCTAssertEqual(id, "a")
        XCTAssertEqual(server.combined.first?.0, ["a", "b"])
        XCTAssertEqual(server.combined.first?.1, "Day trip")
        _ = try await catalog.journeys()
        XCTAssertEqual(server.fetchCount, 2)

        try await catalog.undoCombine("a", force: true)
        XCTAssertEqual(server.undone.first?.1, true)
        _ = try await catalog.journeys()
        XCTAssertEqual(server.fetchCount, 3)
    }

    func testACombineThatSeemsToFailStillDownloadsTheListAgain() async throws {
        let server = FakeJourneyServer([a, b])
        let catalog = server.catalog()
        _ = try await catalog.journeys()
        server.failure = URLError(.timedOut)
        do {
            _ = try await catalog.combine(["a", "b"], name: "Day trip")
            XCTFail("Expected an error")
        } catch {}
        server.failure = nil
        _ = try await catalog.journeys()
        XCTAssertEqual(server.fetchCount, 2)
    }

    func testRestoringTellsOpenScreensToReload() async throws {
        let server = FakeJourneyServer([a])
        let catalog = server.catalog()
        let before = catalog.revision
        try await catalog.restore(trashID: "trash-1")
        XCTAssertEqual(server.restored, ["trash-1"])
        XCTAssertEqual(catalog.revision, before + 1)
    }
}

@MainActor
final class CombinePlanTests: XCTestCase {
    func testJourneysAreInTimeOrderAndTakeTheEarliestName() {
        let plan = CombinePlan([
            Fixture.journey("late", name: "Back", start: "2026-12-02T08:00:00.000Z"),
            Fixture.journey("undated", name: "Unknown"),
            Fixture.journey("early", name: "Out", start: "2026-12-01T08:00:00.000Z")
        ])
        XCTAssertEqual(plan.journeys.map(\.id), ["early", "late", "undated"])
        XCTAssertEqual(plan.suggestedName, "Out")
    }

    func testGapsAreMeasuredFromTheLatestEndSoFar() {
        let plan = CombinePlan([
            Fixture.journey("long", start: "2026-12-01T08:00:00.000Z", end: "2026-12-01T12:00:00.000Z"),
            Fixture.journey("inside", start: "2026-12-01T09:00:00.000Z", end: "2026-12-01T10:00:00.000Z"),
            Fixture.journey("next", start: "2026-12-01T12:30:00.000Z", end: "2026-12-01T13:00:00.000Z")
        ])
        XCTAssertNil(plan.gap(after: 0), "They overlap")
        XCTAssertEqual(plan.gap(after: 1), 30 * 60)
        XCTAssertNil(plan.gap(after: 2), "Nothing follows the last one")
        XCTAssertFalse(plan.hasLargeGap)
    }

    func testALongBreakIsPointedOut() {
        let plan = CombinePlan([
            Fixture.journey("a", start: "2026-12-01T08:00:00.000Z", end: "2026-12-01T09:00:00.000Z"),
            Fixture.journey("b", start: "2026-12-04T09:00:00.000Z", end: "2026-12-04T10:00:00.000Z")
        ])
        XCTAssertTrue(plan.hasLargeGap)
        XCTAssertEqual(plan.gap(after: 0).flatMap(CombinePlan.describe), "3 days later")
        XCTAssertNil(CombinePlan.describe(gap: 20))
    }
}

@MainActor
final class TrashedJourneyTests: XCTestCase {
    private func entry(origin: String = "user_deleted", expiresAt: String? = "2026-12-08T12:00:00.000Z") throws -> TrashedJourney {
        let expiry = expiresAt.map { "\"\($0)\"" } ?? "null"
        return try JSONDecoder().decode(TrashedJourney.self, from: Data("""
        {"id":"trash-1","routeId":"r1","name":null,"distance":"0.02","duration":"0h 0m","origin":"\(origin)","reason":null,
         "travelMode":null,"startTime":null,"citiesPassed":[],"deletedAt":"2026-12-01T12:00:00.000Z","expiresAt":\(expiry)}
        """.utf8))
    }

    func testDaysLeftRoundUp() throws {
        let entry = try entry()
        XCTAssertEqual(entry.timeLeft(now: Fixture.date("2026-12-01T12:00:00Z")), "7 days left")
        XCTAssertEqual(entry.timeLeft(now: Fixture.date("2026-12-07T13:00:00Z")), "1 day left")
        XCTAssertEqual(entry.timeLeft(now: Fixture.date("2026-12-08T13:00:00Z")), "Deletes soon")
        XCTAssertNil(try self.entry(expiresAt: nil).timeLeft())
    }

    func testReasonsAreInPlainWords() throws {
        XCTAssertEqual(try entry().reason, "Deleted")
        XCTAssertEqual(try entry(origin: "rejected_short").reason, "Too short to keep")
        XCTAssertEqual(try entry(origin: "rejected_insufficient").reason, "Not enough data")
    }
}

@MainActor
final class RouteSnapshotRequestTests: XCTestCase {
    func testANewRouteUnderTheSameIDIsADifferentImage() {
        let out = [CLLocationCoordinate2D(latitude: 40, longitude: -74), CLLocationCoordinate2D(latitude: 41, longitude: -74)]
        let both = out + [CLLocationCoordinate2D(latitude: 42, longitude: -74)]
        XCTAssertEqual(RouteSnapshotRequest.signature(of: out), RouteSnapshotRequest.signature(of: out))
        XCTAssertNotEqual(RouteSnapshotRequest.signature(of: out), RouteSnapshotRequest.signature(of: both))
    }
}

/// Through the real APIService, against the stubbed server. Only on an unpaired simulator.
@MainActor
final class DeleteAndCombineServerTests: XCTestCase {
    override func setUp() async throws {
        try XCTSkipIf(ServerPairing.stored != nil, "This simulator is paired")
        JourneyRoutesStub.reset()
        URLProtocol.registerClass(JourneyRoutesStub.self)
        ServerPairing(serverURL: "https://journey.test/", bearerToken: "test-token").save()
        JourneyCatalog.shared.reset()
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(JourneyRoutesStub.self)
        if ServerPairing.stored?.serverURL == "https://journey.test/" {
            ServerPairing.clear()
            JourneyCatalog.shared.reset()
        }
    }

    /// Without the lists the app hosting the tests may load at any time.
    private var changes: [JourneyRoutesStub.Request] {
        JourneyRoutesStub.requests.filter { $0.method != "GET" }
    }

    func testCombineSendsTheJourneysNameAndTimeZone() async throws {
        JourneyRoutesStub.answers["POST /api/routes/combine"] = (200, #"{"message":"ok","route":{"id":"101"},"backupId":"b"}"#)
        let id = try await APIService.shared.combineJourneys(ids: ["202", "101"], name: "Both")
        XCTAssertEqual(id, "101")
        let sent = try XCTUnwrap(changes.last?.bodyData)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: sent) as? [String: Any])
        XCTAssertEqual(body["journeyIds"] as? [String], ["202", "101"])
        XCTAssertEqual(body["name"] as? String, "Both")
        XCTAssertEqual(body["timeZone"] as? String, TimeZone.current.identifier)
    }

    func testUndoSaysWhenPointsWereDeletedSince() async throws {
        JourneyRoutesStub.answers["POST /api/routes/101/undo-combine"] = (409, #"{"error":"Points were deleted","code":"edited_since_combine"}"#)
        do {
            try await APIService.shared.undoCombine(id: "101", force: false)
            XCTFail("Expected an error")
        } catch APIError.editedSinceCombine {}
        XCTAssertEqual(changes.last?.bodyData.map { String(decoding: $0, as: UTF8.self) }, #"{"force":false}"#)
    }

    func testOtherConflictsKeepTheServersWords() async throws {
        JourneyRoutesStub.answers["POST /api/routes/trash/t1/restore"] = (409, #"{"error":"A journey with the same id already exists"}"#)
        do {
            try await APIService.shared.restoreTrashedJourney(id: "t1")
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "A journey with the same id already exists")
        }
    }

    func testAnOlderServerIsSaidToNeedUpdating() async throws {
        JourneyRoutesStub.answers["GET /api/routes/trash"] = (403, #"{"error":"Paired devices cannot do this; use the web app"}"#)
        do {
            _ = try await APIService.shared.fetchTrash()
            XCTFail("Expected an error")
        } catch APIError.serverOutdated {}
    }

    func testPermanentDeletesGoToRecentlyDeletedOnly() async throws {
        JourneyRoutesStub.answers["DELETE /api/routes/trash/t1"] = (200, "{}")
        JourneyRoutesStub.answers["DELETE /api/routes/trash"] = (200, "{}")
        try await APIService.shared.permanentlyDeleteTrashedJourney(id: "t1")
        try await APIService.shared.emptyTrash()
        XCTAssertEqual(changes.map { "\($0.method) \($0.path)" }, ["DELETE /api/routes/trash/t1", "DELETE /api/routes/trash"])
    }

    func testAFailedRestoreKeepsTheListAndSaysWhy() async throws {
        let entry = #"[{"id":"t1","routeId":"101","name":"Long Drive","distance":"412.30","duration":"15h 0m","origin":"user_deleted"}]"#
        JourneyRoutesStub.answers["GET /api/routes/trash"] = (200, entry)
        JourneyRoutesStub.answers["POST /api/routes/trash/t1/restore"] = (409, #"{"error":"Already there"}"#)
        let list = RecentlyDeletedList()
        await list.load()
        let journey = try XCTUnwrap(list.journeys.first)
        let restored = await list.restore(journey)
        XCTAssertFalse(restored)
        XCTAssertEqual(list.actionError, "Already there")
        XCTAssertEqual(list.journeys.map(\.id), ["t1"])
    }
}
