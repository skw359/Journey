import XCTest
@testable import Journey

/// Share links through the real APIService, against a stub that answers like server/routes/shares.js.
@MainActor
final class ShareLinkTests: XCTestCase {
    override func setUp() async throws {
        try XCTSkipIf(ServerPairing.stored != nil, "This simulator is paired")
        SharesStub.reset()
        URLProtocol.registerClass(SharesStub.self)
        ServerPairing(serverURL: "https://shares.test/", bearerToken: "test-token").save()
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(SharesStub.self)
        if ServerPairing.stored?.serverURL == "https://shares.test/" {
            ServerPairing.clear()
        }
    }

    func testNoExpiryIsSentAsNullRatherThanLeftOut() async throws {
        SharesStub.answer = (201, SharesStub.share)
        let share = try await APIService.shared.createShare(
            JourneyShareOptions(routeId: "101", expiresInDays: nil, hideMeters: 800, includePhotos: true)
        )
        XCTAssertEqual(share.url.absoluteString, "https://shares.test/shared/abc")

        let sent = try XCTUnwrap(SharesStub.requests.first)
        XCTAssertEqual(sent.method, "POST")
        XCTAssertEqual(sent.path, "/api/shares")
        XCTAssertEqual(sent.authorization, "Bearer test-token")
        let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: sent.body) as? [String: Any])
        XCTAssertTrue(body["expiresInDays"] is NSNull)
        XCTAssertEqual(body["routeId"] as? String, "101")
        XCTAssertEqual(body["hideMeters"] as? Int, 800)
        XCTAssertEqual(body["includePhotos"] as? Bool, true)
    }

    func testListsLinksForOneJourney() async throws {
        SharesStub.answer = (200, "[\(SharesStub.share)]")
        let shares = try await APIService.shared.fetchShares(journeyID: "101")
        XCTAssertEqual(shares.map(\.id), ["share-1"])
        XCTAssertEqual(shares.first?.summary, "No expiry · start and end hidden · no photos")
        XCTAssertEqual(SharesStub.requests.first?.query, "routeId=101")
    }

    func testTheServersReasonIsShown() async {
        SharesStub.answer = (409, #"{"error":"Hide a smaller area."}"#)
        do {
            _ = try await APIService.shared.createShare(
                JourneyShareOptions(routeId: "101", expiresInDays: 7, hideMeters: 1600, includePhotos: false)
            )
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Hide a smaller area.")
        }
    }

    func testTurningOffDeletesThatLink() async throws {
        SharesStub.answer = (200, #"{"success":true}"#)
        try await APIService.shared.deleteShare(id: "share-1")
        XCTAssertEqual(SharesStub.requests.first?.method, "DELETE")
        XCTAssertEqual(SharesStub.requests.first?.path, "/api/shares/share-1")
    }
}

final class SharesStub: URLProtocol {
    struct Request {
        let method: String
        let path: String
        let query: String?
        let body: Data
        let authorization: String?
    }

    static let share = """
    {"id":"share-1","routeId":"101","routeName":"Long Drive","url":"https://shares.test/shared/abc",
     "hideMeters":400,"includePhotos":false,"createdAt":"2026-12-21T10:00:00.000Z","expiresAt":null}
    """

    nonisolated(unsafe) static var requests: [Request] = []
    nonisolated(unsafe) static var answer = (200, "[]")

    static func reset() {
        requests = []
        answer = (200, "[]")
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "shares.test"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let path = request.url?.path ?? ""
        // The app hosting the tests may reload its journey list at any time.
        if path.hasPrefix("/api/shares") {
            Self.requests.append(Request(
                method: request.httpMethod ?? "GET",
                path: path,
                query: request.url?.query,
                body: request.httpBody ?? request.httpBodyStream.map(Self.read) ?? Data(),
                authorization: request.value(forHTTPHeaderField: "Authorization")
            ))
        }
        let (status, json) = Self.answer
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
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
