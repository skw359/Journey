import XCTest
@testable import Journey

/// The Siri actions end to end through the real APIService, against a stubbed server that
/// answers like server/routes/journeys.js. Only runs on an unpaired simulator, since it pairs.
@MainActor
final class SavedJourneyServerTests: XCTestCase {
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

    func testRenamingTheLastJourneyPatchesThatJourneyOnTheServer() async throws {
        var intent = RenameJourneyIntent()
        intent.name = "  Weekend in New York "
        _ = try await intent.perform()

        let patch = try XCTUnwrap(JourneyRoutesStub.requests.first { $0.method == "PATCH" })
        XCTAssertEqual(patch.path, "/api/routes/101/name", "The journey that finished last, not the one that started last")
        XCTAssertEqual(patch.body, ["newName": "Weekend in New York"])
        XCTAssertEqual(patch.authorization, "Bearer test-token")
        let cached = try await JourneyCatalog.shared.journeys()
        XCTAssertEqual(cached.first { $0.id == "101" }?.name, "Weekend in New York")
    }

    func testAJourneyDeletedOnTheServerIsReportedNotChanged() async throws {
        JourneyRoutesStub.patchStatus = 404
        var intent = SetJourneyTravelModeIntent()
        intent.mode = .flight
        do {
            _ = try await intent.perform()
            XCTFail("Expected the change to fail")
        } catch {
            XCTAssertEqual(error as? JourneyIntentError, .journeyNotFound)
        }
        let cached = try await JourneyCatalog.shared.journeys()
        XCTAssertEqual(cached.first { $0.id == "101" }?.travelMode, "drive")
    }

    func testAnUnreachableServerIsSaidAsSuch() async {
        JourneyRoutesStub.networkError = URLError(.notConnectedToInternet)
        do {
            _ = try await GetLastJourneyIntent().perform()
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? JourneyIntentError, .offline)
        }
    }

    func testSearchingAndOpeningResolveRealServerData() async throws {
        let matches = try await JourneyEntityQuery().entities(matching: "new york")
        XCTAssertEqual(matches.map(\.id), ["202"])
        let resolved = try await JourneyEntityQuery().entities(for: ["101", "missing", "202"])
        XCTAssertEqual(resolved.map(\.id), ["101", "202"], "Unknown IDs resolve to nothing")
        XCTAssertEqual(resolved.first?.distance?.value ?? 0, 412.3, accuracy: 0.001)
        XCTAssertEqual(resolved.first?.origin, "Dallas")
    }
}

/// Answers GET /api/routes and the PATCH routes as the Journey server does.
final class JourneyRoutesStub: URLProtocol {
    struct Request {
        let method: String
        let path: String
        let body: [String: String]?
        let bodyData: Data?
        let query: String?
        let authorization: String?
    }

    nonisolated(unsafe) static var requests: [Request] = []
    nonisolated(unsafe) static var patchStatus = 200
    nonisolated(unsafe) static var networkError: URLError?
    /// Answers by "METHOD /path", ahead of the built-in ones.
    nonisolated(unsafe) static var answers: [String: (Int, String)] = [:]

    static func reset() {
        requests = []
        patchStatus = 200
        networkError = nil
        answers = [:]
    }

    /// As toApiSummary in server/db.js sends them, newest start first (ORDER BY start_time DESC).
    static let routes = """
    [
      {"id":"202","name":"Evening Walk","date":"2026-12-07","startTime":"2026-12-07T21:00:00.000Z","endTime":"2026-12-07T21:40:00.000Z",
       "distance":"2.10","duration":"0h 40m","watchRecorded":true,"waypointCount":1,"photoCount":0,"coverPhoto":null,
       "travelMode":"foot","avgSpeed":"3.15","citiesPassed":["New York"],"placesPassed":["Central Park"]},
      {"id":"101","name":"Long Drive","date":"2026-12-07","startTime":"2026-12-07T08:00:00.000Z","endTime":"2026-12-07T23:00:00.000Z",
       "distance":"412.30","duration":"15h 0m","watchRecorded":false,"waypointCount":0,"photoCount":2,"coverPhoto":null,
       "travelMode":"drive","avgSpeed":"27.49","citiesPassed":["Dallas","Austin"],"placesPassed":[]}
    ]
    """

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "journey.test"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path ?? ""
        let bodyData = request.httpBody ?? request.httpBodyStream.map(Self.read)
        let body = bodyData.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
        Self.requests.append(Request(method: method, path: path, body: body, bodyData: bodyData, query: request.url?.query(), authorization: request.value(forHTTPHeaderField: "Authorization")))

        if let error = Self.networkError {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let answer = Self.answers["\(method) \(path)"]
        let (status, data): (Int, Data) = switch (method, path) {
        case _ where answer != nil: (answer!.0, Data(answer!.1.utf8))
        case ("GET", "/api/routes"): (200, Data(Self.routes.utf8))
        case ("PATCH", _): (Self.patchStatus, Data(#"{"message":"ok"}"#.utf8))
        default: (404, Data(#"{"error":"Not found"}"#.utf8))
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
