import Foundation
import XCTest
@testable import MagpieKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// A share exactly as the service sends it (server/src/service.ts, publicShare).
let doneShare = """
{"id":"shr_ac76ae8a7663df86","project":"reizo","url":"https://www.tiktok.com/@scout2015/video/6718335390845095173?is_from_webapp=1","canonicalUrl":"https://www.tiktok.com/@scout2015/video/6718335390845095173","platform":"tiktok","owner":"user_1","ref":"idea_abc","note":"look at this dog","status":"done","stage":null,"error":null,"media":{"kind":"video","title":null,"caption":"Scramble up ur name #petsoftiktok","author":{"name":"Scout, Suki & Stella","handle":"scout2015","url":"https://www.tiktok.com/@scout2015"},"durationSeconds":10,"width":720,"height":1280,"hashtags":["petsoftiktok"],"publishedAt":"2019-07-27T13:32:38.000Z","embedUrl":"https://www.tiktok.com/player/v1/6718335390845095173?description=0&music_info=0&rel=0","thumbnailUrl":"https://magpie.example/media/shr_ac76ae8a7663df86/thumbnail.jpg"},"transcript":{"text":"La la, oh, oh","language":null},"screenText":["3 things to do in Bled"],"title":"Sunrise at Lake Bled","summary":"A morning around Lake Bled.","data":{"kind":"do","place":"Lake Bled, Slovenia","countries":["SI"],"places":[{"name":"Ojstrica viewpoint","where":"Bled","note":null}],"tips":[],"months":[5,6,9]},"createdAt":"2026-12-10T12:09:22.535Z","updatedAt":"2026-12-10T12:09:35.544Z","completedAt":"2026-12-10T12:09:35.544Z"}
"""

let queuedShare = """
{"id":"shr_0000000000000001","project":"reizo","url":"https://vm.tiktok.com/ZM1/","canonicalUrl":"https://vm.tiktok.com/ZM1/","platform":"tiktok","owner":"user_1","ref":null,"note":null,"status":"queued","stage":null,"error":null,"media":null,"transcript":null,"screenText":[],"title":null,"summary":null,"data":null,"createdAt":"2026-12-10T12:09:22.535Z","updatedAt":"2026-12-10T12:09:22.535Z","completedAt":null}
"""

struct TravelIdea: Decodable, Equatable {
    struct Place: Decodable, Equatable {
        var name: String
        var `where`: String?
        var note: String?
    }
    var kind: String?
    var place: String?
    var countries: [String]
    var places: [Place]
    var months: [Int]
}

/// Answers requests from a script, and keeps what was asked.
final class Server: @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [Result<(Int, String), Error>]
    private(set) var requests: [URLRequest] = []

    init(_ answers: [Result<(Int, String), Error>]) { self.answers = answers }

    var transport: MagpieClient.Transport {
        { request in
            let next: Result<(Int, String), Error> = self.lock.withLock {
                self.requests.append(request)
                return self.answers.isEmpty ? .failure(URLError(.badServerResponse)) : self.answers.removeFirst()
            }
            let (status, body) = try next.get()
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
    }

    func client(owner: String? = "user_1") -> MagpieClient {
        MagpieClient(baseURL: URL(string: "https://magpie.example")!, apiKey: "mgp_client_x", owner: owner, transport: transport)
    }

    func body(_ index: Int) -> [String: Any] {
        let data = lock.withLock { requests[index].httpBody ?? Data() }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
}

final class ModelTests: XCTestCase {
    func testAShareDecodesWithItsData() throws {
        let share = try MagpieCoding.decoder.decode(MagpieShare.self, from: Data(doneShare.utf8))
        XCTAssertEqual(share.status, .done)
        XCTAssertEqual(share.platform, .tiktok)
        XCTAssertEqual(share.media?.author?.handle, "scout2015")
        XCTAssertEqual(share.media?.thumbnailUrl?.absoluteString, "https://magpie.example/media/shr_ac76ae8a7663df86/thumbnail.jpg")
        XCTAssertEqual(share.media?.aspectRatio ?? 0, 0.5625, accuracy: 0.001)
        XCTAssertEqual(share.displayTitle, "Sunrise at Lake Bled")
        XCTAssertEqual(share.data?["places"]?[0]?["name"]?.string, "Ojstrica viewpoint")
        XCTAssertEqual(share.data?["months"]?[1]?.int, 6)
        XCTAssertNotNil(share.completedAt)

        let idea = try XCTUnwrap(share.decode(TravelIdea.self))
        XCTAssertEqual(idea.place, "Lake Bled, Slovenia")
        XCTAssertEqual(idea.places, [.init(name: "Ojstrica viewpoint", where: "Bled", note: nil)])
        XCTAssertEqual(idea.months, [5, 6, 9])
    }

    func testAQueuedShareHasNothingYet() throws {
        let share = try MagpieCoding.decoder.decode(MagpieShare.self, from: Data(queuedShare.utf8))
        XCTAssertEqual(share.status, .queued)
        XCTAssertFalse(share.status.isFinished)
        XCTAssertNil(try share.decode(TravelIdea.self))
        XCTAssertEqual(share.displayTitle, "vm.tiktok.com")
    }

    func testValuesTheAppDoesNotKnowStillDecode() throws {
        let odd = queuedShare
            .replacingOccurrences(of: "\"platform\":\"tiktok\"", with: "\"platform\":\"threads\"")
            .replacingOccurrences(of: "\"status\":\"queued\",\"stage\":null", with: "\"status\":\"paused\",\"stage\":\"dreaming\"")
        let share = try MagpieCoding.decoder.decode(MagpieShare.self, from: Data(odd.utf8))
        XCTAssertEqual(share.platform, .web)
        XCTAssertEqual(share.status, .processing)
        XCTAssertEqual(share.stage, .resolving)
    }

    func testAShareSurvivesBeingStored() throws {
        let share = try MagpieCoding.decoder.decode(MagpieShare.self, from: Data(doneShare.utf8))
        let again = try MagpieCoding.decoder.decode(MagpieShare.self, from: MagpieCoding.encoder.encode(share))
        XCTAssertEqual(share, again)
    }
}

final class LinkTests: XCTestCase {
    func testPlatforms() {
        XCTAssertEqual(MagpieLinks.platform(of: "https://vm.tiktok.com/ZM123/"), .tiktok)
        XCTAssertEqual(MagpieLinks.platform(of: "https://www.instagram.com/reel/C9xyz/"), .instagram)
        XCTAssertEqual(MagpieLinks.platform(of: "https://youtu.be/abc"), .youtube)
        XCTAssertEqual(MagpieLinks.platform(of: "https://notinstagram.com/x"), .web)
        XCTAssertTrue(MagpieLinks.isVideoLink("https://m.youtube.com/shorts/abc"))
        XCTAssertFalse(MagpieLinks.isVideoLink("https://example.com"))
        XCTAssertFalse(MagpieLinks.isVideoLink(nil))
    }

    func testTheLinkInsideWords() {
        let text = "Look at this place! https://vm.tiktok.com/ZM123/."
        let link = MagpieLinks.firstLink(in: text)
        XCTAssertEqual(link?.absoluteString, "https://vm.tiktok.com/ZM123/")
        XCTAssertEqual(MagpieLinks.note(in: text, without: link), "Look at this place! .")
        XCTAssertNil(MagpieLinks.firstLink(in: "no link"))
        XCTAssertNil(MagpieLinks.note(in: "https://a.example/x", without: URL(string: "https://a.example/x")))
    }
}

final class ClientTests: XCTestCase {
    func testSubmitSendsTheKeyTheOwnerAndTheLink() async throws {
        let server = Server([.success((202, "{\"share\":\(queuedShare)}"))])
        let share = try await server.client().submit(url: URL(string: "https://vm.tiktok.com/ZM1/")!, note: "for June", ref: "idea_1")
        XCTAssertEqual(share.id, "shr_0000000000000001")
        let request = server.requests[0]
        XCTAssertEqual(request.url?.absoluteString, "https://magpie.example/api/v1/shares")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer mgp_client_x")
        let body = server.body(0)
        XCTAssertEqual(body["url"] as? String, "https://vm.tiktok.com/ZM1/")
        XCTAssertEqual(body["owner"] as? String, "user_1")
        XCTAssertEqual(body["note"] as? String, "for June")
        XCTAssertEqual(body["ref"] as? String, "idea_1")
        XCTAssertNil(body["force"])
    }

    func testListingAsksForThisOwner() async throws {
        let server = Server([.success((200, "{\"shares\":[\(doneShare)]}"))])
        let shares = try await server.client().shares(status: .done, limit: 10)
        XCTAssertEqual(shares.count, 1)
        let query = URLComponents(url: server.requests[0].url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "owner" }?.value, "user_1")
        XCTAssertEqual(query.first { $0.name == "status" }?.value, "done")
        XCTAssertEqual(query.first { $0.name == "limit" }?.value, "10")
    }

    func testWhatTheServiceSaysIsTheError() async {
        let server = Server([
            .success((400, "{\"error\":\"A share needs a link.\"}")),
            .failure(URLError(.notConnectedToInternet)),
            .success((502, "<html>Bad gateway</html>")),
        ])
        let client = server.client()
        let link = URL(string: "https://a.example")!
        do {
            _ = try await client.submit(url: link)
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? MagpieError, .server(status: 400, message: "A share needs a link."))
            XCTAssertEqual((error as? MagpieError)?.isTemporary, false)
        }
        for _ in 0..<2 {
            do {
                _ = try await client.submit(url: link)
                XCTFail("should throw")
            } catch {
                XCTAssertEqual(error as? MagpieError, .unreachable)
            }
        }
    }

    func testUpdatesEndWhenTheShareIsRead() async throws {
        let processing = queuedShare.replacingOccurrences(of: "\"status\":\"queued\",\"stage\":null", with: "\"status\":\"processing\",\"stage\":\"transcribing\"")
        let server = Server([
            .success((200, "{\"share\":\(queuedShare)}")),
            .success((200, "{\"share\":\(queuedShare)}")),
            .success((200, "{\"share\":\(processing)}")),
            .success((200, "{\"share\":\(doneShare)}")),
        ])
        var seen: [MagpieStatus] = []
        for try await update in server.client().updates(of: "shr_0000000000000001", every: .milliseconds(5)) {
            seen.append(update.status)
        }
        XCTAssertEqual(seen, [.queued, .processing, .done])
        XCTAssertEqual(server.requests.count, 4)
    }
}

final class OutboxTests: XCTestCase {
    private func outbox() -> MagpieOutbox {
        MagpieOutbox(file: FileManager.default.temporaryDirectory.appendingPathComponent("magpie-outbox-\(UUID().uuidString).json"))
    }

    func testAShareWaitsWhileMagpieIsAsleepAndGoesOutLater() async throws {
        let box = outbox()
        let submission = MagpieSubmission(url: URL(string: "https://vm.tiktok.com/ZM1/")!, note: "for June")
        let asleep = Server([.failure(URLError(.timedOut)), .failure(URLError(.timedOut))])

        let waiting = try await box.send(submission, with: asleep.client())
        XCTAssertNil(waiting)
        _ = try await box.send(submission, with: asleep.client())
        let items = await box.items()
        XCTAssertEqual(items.map(\.submission), [submission])

        let stillAsleep = Server([.failure(URLError(.timedOut))])
        let none = await box.flush(with: stillAsleep.client())
        XCTAssertTrue(none.isEmpty)
        let kept = await box.items()
        XCTAssertEqual(kept.count, 1)

        let awake = Server([.success((202, "{\"share\":\(queuedShare)}"))])
        let sent = await box.flush(with: awake.client())
        XCTAssertEqual(sent.map(\.id), ["shr_0000000000000001"])
        XCTAssertEqual(awake.body(0)["note"] as? String, "for June")
        let left = await box.items()
        XCTAssertTrue(left.isEmpty)
    }

    func testWhatTheServiceRefusesIsNotKept() async throws {
        let box = outbox()
        let refusing = Server([.success((400, "{\"error\":\"That is not a link.\"}"))])
        do {
            _ = try await box.send(MagpieSubmission(text: "nothing"), with: refusing.client())
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? MagpieError, .server(status: 400, message: "That is not a link."))
        }
        let items = await box.items()
        XCTAssertTrue(items.isEmpty)

        await box.add(MagpieSubmission(url: URL(string: "https://a.example")!))
        let gone = Server([.success((401, "{\"error\":\"Send a Magpie API key.\"}"))])
        let sent = await box.flush(with: gone.client())
        XCTAssertTrue(sent.isEmpty)
        let after = await box.items()
        XCTAssertTrue(after.isEmpty)
    }
}
