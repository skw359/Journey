import XCTest
@testable import Journey

/// Which journey "last" means, caching per account, and changes that only count once the server
/// has accepted them.
@MainActor
final class JourneyCatalogTests: XCTestCase {
    func testLastMeansTheJourneyThatFinishedMostRecentlyNotTheOneThatStartedLast() async throws {
        let server = FakeJourneyServer([
            Fixture.journey("long", start: "2026-12-07T08:00:00Z", end: "2026-12-07T20:00:00Z"),
            Fixture.journey("short", start: "2026-12-07T09:00:00Z", end: "2026-12-07T09:30:00Z")
        ])
        let latest = try await server.catalog().latest()
        XCTAssertEqual(latest.id, "long")
    }

    func testTiesArePickedTheSameWayEveryTime() {
        let a = Fixture.journey("a", start: "2026-12-07T08:00:00Z", end: "2026-12-07T09:00:00Z")
        let b = Fixture.journey("b", start: "2026-12-07T08:00:00Z", end: "2026-12-07T09:00:00Z")
        XCTAssertEqual(JourneyCatalog.latestCompleted(in: [a, b])?.id, "b")
        XCTAssertEqual(JourneyCatalog.latestCompleted(in: [b, a])?.id, "b")
    }

    func testAJourneyWithoutAnEndTimeGoesByItsStart() {
        let ended = Fixture.journey("ended", start: "2026-12-01T08:00:00Z", end: "2026-12-01T09:00:00Z")
        let noEnd = Fixture.journey("noEnd", start: "2026-12-05T08:00:00Z")
        XCTAssertEqual(JourneyCatalog.latestCompleted(in: [ended, noEnd])?.id, "noEnd")
    }

    func testNoSavedJourneysIsSaidPlainly() async {
        let catalog = FakeJourneyServer([]).catalog()
        do {
            _ = try await catalog.latest()
            XCTFail("Expected no journeys")
        } catch {
            XCTAssertEqual(JourneyIntentError(error), .noJourneys)
        }
    }

    func testReadsReuseARecentListButChangesReadAFreshOne() async throws {
        let server = FakeJourneyServer([Fixture.journey("1", end: "2026-12-07T09:00:00Z")])
        let catalog = server.catalog()
        _ = try await catalog.journeys()
        _ = try await catalog.journeys()
        XCTAssertEqual(server.fetchCount, 1)
        _ = try await catalog.latest()
        XCTAssertEqual(server.fetchCount, 2, "Picking the last journey to change must not trust a cached list")
    }

    func testAnotherAccountNeverSeesTheCachedList() async throws {
        let server = FakeJourneyServer([Fixture.journey("mine")])
        let catalog = server.catalog()
        _ = try await catalog.journeys()
        server.account = "account-b"
        server.journeys = [Fixture.journey("theirs")]
        let seen = try await catalog.journeys()
        XCTAssertEqual(seen.map(\.id), ["theirs"])
        XCTAssertEqual(server.fetchCount, 2)
    }

    func testNothingIsReadWhenNotPaired() async {
        let server = FakeJourneyServer([Fixture.journey("1")])
        server.account = nil
        do {
            _ = try await server.catalog().journeys()
            XCTFail("Expected not paired")
        } catch {
            XCTAssertEqual(JourneyIntentError(error), .notPaired)
        }
        XCTAssertEqual(server.fetchCount, 0)
    }

    func testARenameUpdatesTheSameJourneyInPlace() async throws {
        let server = FakeJourneyServer([Fixture.journey("7", name: "Dallas Business Trip")])
        let catalog = server.catalog()
        _ = try await catalog.journeys()
        let revision = catalog.revision

        let saved = try await catalog.rename("7", to: "  Texas Business Trip \n")

        XCTAssertEqual(saved, "Texas Business Trip")
        XCTAssertEqual(server.renames.map(\.1), ["Texas Business Trip"])
        let cached = try await catalog.journeys()
        XCTAssertEqual(cached.map(\.id), ["7"], "The ID survives the rename")
        XCTAssertEqual(cached.first?.name, "Texas Business Trip")
        XCTAssertEqual(server.fetchCount, 1)
        XCTAssertEqual(catalog.revision, revision + 1)
    }

    func testAnInvalidNameNeverReachesTheServer() async {
        let server = FakeJourneyServer([Fixture.journey("7")])
        let catalog = server.catalog()
        for name in ["   ", String(repeating: "x", count: 201)] {
            do {
                try await catalog.rename("7", to: name)
                XCTFail("Expected \(name.count) characters to be refused")
            } catch {
                XCTAssertTrue([.nameEmpty, .nameTooLong].contains(JourneyIntentError(error)))
            }
        }
        XCTAssertTrue(server.renames.isEmpty)
        XCTAssertNoThrow(try JourneyName.validated(String(repeating: "x", count: 200)))
    }

    func testAFailedChangeLeavesTheJourneyAsItWas() async throws {
        let server = FakeJourneyServer([Fixture.journey("7", name: "Old", mode: "foot")])
        let catalog = server.catalog()
        _ = try await catalog.journeys()
        let revision = catalog.revision
        server.failure = URLError(.notConnectedToInternet)

        do {
            try await catalog.setTravelMode("7", to: .drive)
            XCTFail("Expected the change to fail")
        } catch {
            XCTAssertEqual(JourneyIntentError(error), .offline)
        }

        server.failure = nil
        let unchanged = try await catalog.journeys()
        XCTAssertEqual(unchanged.first?.travelMode, "foot")
        XCTAssertEqual(catalog.revision, revision)
    }

    func testTravelModesUseTheServersSpelling() async throws {
        let server = FakeJourneyServer([Fixture.journey("7")])
        try await server.catalog().setTravelMode("7", to: .flight)
        XCTAssertEqual(server.modeChanges.map(\.1), ["flight"])
        // server/routes/journeys.js accepts exactly these.
        XCTAssertEqual(JourneyTravelMode.allCases.map(\.rawValue), ["foot", "scooter", "drive", "train", "metro", "flight"])
    }

    func testServerAndNetworkErrorsBecomeSomethingSiriCanSay() {
        XCTAssertEqual(JourneyIntentError(APIError.httpError(401)), .pairingRejected)
        XCTAssertEqual(JourneyIntentError(APIError.httpError(404)), .journeyNotFound)
        XCTAssertEqual(JourneyIntentError(APIError.httpError(503)), .serverUnavailable)
        XCTAssertEqual(JourneyIntentError(URLError(.timedOut)), .offline)
        XCTAssertEqual(JourneyIntentError(APIError.notPaired), .notPaired)
    }

    func testTheAccountIdentifierDependsOnServerAndToken() {
        let a = JourneyAccount.identifier(baseURL: "https://a.example", token: "t1")
        XCTAssertEqual(a, JourneyAccount.identifier(baseURL: "https://a.example", token: "t1"))
        XCTAssertNotEqual(a, JourneyAccount.identifier(baseURL: "https://a.example", token: "t2"))
        XCTAssertNotEqual(a, JourneyAccount.identifier(baseURL: "https://b.example", token: "t1"))
        XCTAssertFalse(a.contains("t1"))
    }
}
