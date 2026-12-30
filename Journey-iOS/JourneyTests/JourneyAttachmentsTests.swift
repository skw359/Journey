import XCTest
@testable import Journey

@MainActor
final class JourneyAttachmentsTests: XCTestCase {
    private var files: TestFiles!
    private var directory: URL!
    private var uploads: URL!
    private var temporary: URL!

    override func setUp() async throws {
        files = try TestFiles()
        directory = files.directory.appending(path: "JourneyAttachments")
        uploads = files.directory.appending(path: "MediaUploads")
        temporary = files.directory.appending(path: "tmp")
        for url in [uploads!, temporary!] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    private func queue(_ server: FakeUploadServer = FakeUploadServer(), account: String? = "account") -> VideoUploadQueue {
        VideoUploadQueue(
            directory: uploads,
            temporaryDirectory: temporary,
            transport: server,
            makeRequest: { path, method in
                var request = URLRequest(url: URL(string: "http://server\(path)")!)
                request.httpMethod = method
                return request
            },
            currentAccount: { account },
            background: nil,
            sleep: { _ in }
        )
    }

    private func attachments(_ queue: VideoUploadQueue) -> JourneyAttachments {
        JourneyAttachments(directory: directory, queue: queue)
    }

    private func photo(size: Int = 500) throws -> JourneyAttachments.Pick {
        let url = try files.random(size, name: "\(UUID().uuidString).jpg")
        return .init(isVideo: false) { PickedMedia(url: url, filename: "IMG.jpg", mimeType: "image/jpeg") }
    }

    private func video(size: Int = 900) throws -> JourneyAttachments.Pick {
        let url = try files.random(size, name: "\(UUID().uuidString).mov")
        return .init(isVideo: true) { PickedMedia(url: url, filename: "VID.mov", mimeType: "video/quicktime") }
    }

    private func media(in url: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter { $0 != "journal.json" }
    }

    func testMediaWaitsUntilItsTripIsSaved() async throws {
        let queue = queue()
        let attachments = attachments(queue)
        await attachments.add([try photo(), try photo(), try video()], to: "1")
        XCTAssertEqual(attachments.label(for: "1"), "2 photos and 1 video")
        XCTAssertEqual(queue.claimInterrupted(), [], "nothing goes before the journey")

        attachments.tripSaved("1", as: "journey-a")
        await attachments.handOff()

        let jobs = queue.claimInterrupted()
        XCTAssertEqual(jobs.map(\.journeyID), Array(repeating: "journey-a", count: 3))
        XCTAssertEqual(jobs.map(\.isVideo), [false, false, true])
        XCTAssertEqual(media(in: directory), [])
        XCTAssertEqual(attachments.count(for: "1"), 0)
    }

    func testSavingATripStartsItsUploadsOnceAllAreQueued() async throws {
        let queue = queue()
        let attachments = attachments(queue)
        await attachments.add([try photo(), try photo()], to: "1")
        var started: [Int] = []
        queue.onWaiting = { started.append(queue.claimInterrupted().count) }
        attachments.tripSaved("1", as: "journey-a")
        await attachments.handOff()
        await attachments.handOff()
        XCTAssertEqual(started, [2])
    }

    func testOnlyTheSavedTripsMediaGoes() async throws {
        let queue = queue()
        let attachments = attachments(queue)
        await attachments.add([try photo()], to: "1")
        await attachments.add([try photo()], to: "2")
        attachments.tripSaved("2", as: "journey-b")
        await attachments.handOff()
        XCTAssertEqual(queue.claimInterrupted().map(\.journeyID), ["journey-b"])
        XCTAssertEqual(attachments.count(for: "1"), 1)
    }

    func testMediaSurvivesTheAppBeingKilledWhileRecording() async throws {
        await attachments(queue()).add([try photo()], to: "1")

        let queue = queue()
        let relaunched = attachments(queue)
        relaunched.removeOrphans(keeping: ["1"])
        XCTAssertEqual(relaunched.count(for: "1"), 1)
        relaunched.tripSaved("1", as: "journey-a")
        await relaunched.handOff()
        XCTAssertEqual(queue.claimInterrupted().map(\.journeyID), ["journey-a"])
    }

    func testMediaSurvivesTheAppBeingKilledBetweenTheJourneyAndItsMedia() async throws {
        let first = attachments(queue())
        await first.add([try photo()], to: "1")
        first.tripSaved("1", as: "journey-a")

        let queue = queue()
        let relaunched = attachments(queue)
        relaunched.removeOrphans(keeping: [])
        await relaunched.handOff()
        XCTAssertEqual(queue.claimInterrupted().map(\.journeyID), ["journey-a"])
    }

    func testAKillAfterQueueingDoesNotSendTwice() async throws {
        let first = attachments(queue())
        await first.add([try photo()], to: "1")
        first.tripSaved("1", as: "journey-a")
        let journal = directory.appending(path: "journal.json")
        let before = try Data(contentsOf: journal)
        let name = try XCTUnwrap(media(in: directory).first)
        let bytes = try Data(contentsOf: directory.appending(path: name))
        await first.handOff()
        try before.write(to: journal)
        try bytes.write(to: directory.appending(path: name))

        let queue = queue()
        let relaunched = attachments(queue)
        await relaunched.handOff()
        XCTAssertEqual(queue.claimInterrupted().count, 1)
        XCTAssertEqual(media(in: directory), [])
    }

    func testMediaStillImportingWhenItsTripIsSavedFollowsIt() async throws {
        let queue = queue()
        let attachments = attachments(queue)
        let ready = try video()
        let gate = AsyncStream<Void>.makeStream()
        let slow = JourneyAttachments.Pick(isVideo: true) {
            for await _ in gate.stream { break }
            return try await ready.load()
        }
        let adding = Task { await attachments.add([slow], to: "1") }
        while attachments.count(for: "1") == 0 { await Task.yield() }

        attachments.tripSaved("1", as: "journey-a")
        await attachments.handOff()
        XCTAssertEqual(queue.claimInterrupted(), [])
        gate.continuation.yield()
        await adding.value
        XCTAssertEqual(queue.claimInterrupted().map(\.journeyID), ["journey-a"])
    }

    func testATripTheServerTurnsDownDropsItsMediaIncludingLateImports() async throws {
        let queue = queue()
        let attachments = attachments(queue)
        await attachments.add([try photo()], to: "1")
        attachments.tripNotSaved("1")
        await attachments.add([try photo()], to: "1")
        XCTAssertEqual(attachments.count(for: "1"), 0)
        XCTAssertEqual(media(in: directory), [])
        XCTAssertEqual(queue.claimInterrupted(), [])
    }

    func testRemoveAllDropsWhatWasAdded() async throws {
        let attachments = attachments(queue())
        await attachments.add([try photo(), try video()], to: "1")
        attachments.removeAll(from: "1")
        XCTAssertNil(attachments.label(for: "1"))
        XCTAssertEqual(media(in: directory), [])
    }

    func testOnePickThatFailsDoesNotStopTheOthers() async throws {
        let attachments = attachments(queue())
        let broken = JourneyAttachments.Pick(isVideo: false) { throw MediaUploadEncoder.EncodingError.unreadable }
        await attachments.add([broken, try photo()], to: "1")
        XCTAssertEqual(attachments.count(for: "1"), 1)
        XCTAssertEqual(attachments.importProblem, "1 of 2 items couldn't be added. The photo or video couldn't be read.")
    }

    func testMediaWaitsWhenThePairingCantBeReadYet() async throws {
        let unpaired = attachments(queue(account: nil))
        await unpaired.add([try photo()], to: "1")
        unpaired.tripSaved("1", as: "journey-a")
        await unpaired.handOff()
        XCTAssertEqual(media(in: directory).count, 1)
        XCTAssertEqual(media(in: uploads), [])

        let queue = queue()
        await attachments(queue).handOff()
        XCTAssertEqual(queue.claimInterrupted().count, 1)
    }

    func testOrphansAreMediaWhoseTripIsGone() async throws {
        let attachments = attachments(queue())
        await attachments.add([try photo()], to: "kept")
        await attachments.add([try photo()], to: "gone")
        attachments.removeOrphans(keeping: ["kept"])
        XCTAssertEqual(attachments.count(for: "kept"), 1)
        XCTAssertEqual(attachments.count(for: "gone"), 0)
        XCTAssertEqual(media(in: directory).count, 1)
    }

    func testAttachedMediaOutlastsAnUnreachableServer() async throws {
        let server = FakeUploadServer()
        let queue = queue(server)
        let attachments = attachments(queue)
        await attachments.add([try photo()], to: "1")
        attachments.tripSaved("1", as: "journey-a")
        await attachments.handOff()
        let job = try XCTUnwrap(queue.claimInterrupted().first)

        // More failures than one attempt allows, which would drop a video picked by hand.
        for _ in 0..<12 { server.inject(.urlError(.cannotConnectToHost), on: "POST") }
        let result = try await queue.upload(job) { _ in }
        XCTAssertEqual(result.photos.count, 1)
        XCTAssertEqual(media(in: uploads), [])
    }
}
