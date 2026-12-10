import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Something Magpie's API said no to, or that never reached it.
public enum MagpieError: Error, Equatable, LocalizedError, Sendable {
    /// The service answered with an error, in words.
    case server(status: Int, message: String)
    /// The service couldn't be reached: the Mac is asleep or offline, or
    /// this device is. Worth trying again later (`MagpieOutbox`).
    case unreachable
    /// An answer that isn't Magpie's.
    case badResponse

    public var errorDescription: String? {
        switch self {
        case .server(_, let message): message
        case .unreachable: "Magpie can't be reached right now."
        case .badResponse: "Magpie answered with something unexpected."
        }
    }

    /// Whether sending the same thing again later could work.
    public var isTemporary: Bool {
        switch self {
        case .unreachable: true
        case .server(let status, _): status == 429 || status >= 500
        case .badResponse: false
        }
    }
}

/// A link on its way into Magpie.
public struct MagpieSubmission: Codable, Equatable, Sendable {
    public var url: URL?
    /// What the share sheet handed over, when the link is inside words.
    public var text: String?
    /// What the person wrote about it.
    public var note: String?
    /// Your own reference, handed back on the share and in webhooks.
    public var ref: String?
    /// Read it again even when this link was shared before.
    public var force: Bool

    public init(url: URL? = nil, text: String? = nil, note: String? = nil, ref: String? = nil, force: Bool = false) {
        self.url = url
        self.text = text
        self.note = note
        self.ref = ref
        self.force = force
    }
}

/// Talks to a Magpie service for one project.
///
///     let magpie = MagpieClient(baseURL: URL(string: "https://magpie.example.ts.net")!,
///                               apiKey: "mgp_client_…",
///                               owner: MagpieOwner.deviceID())
///     let share = try await magpie.submit(url: link)
///     for try await update in magpie.updates(of: share.id) { … }
///
/// The key is a `client` key: it can send shares in and read the ones whose
/// id or owner it knows. `owner` is whose shares these are: a user id from
/// your own backend, or `MagpieOwner.deviceID()` when there is none.
public struct MagpieClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public let baseURL: URL
    public let owner: String?
    private let apiKey: String
    private let transport: Transport

    public init(baseURL: URL, apiKey: String, owner: String?, session: URLSession = .shared) {
        self.init(baseURL: baseURL, apiKey: apiKey, owner: owner) { request in
            try await session.data(for: request)
        }
    }

    /// With your own transport: for tests, or to add headers.
    public init(baseURL: URL, apiKey: String, owner: String?, transport: @escaping Transport) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.owner = owner
        self.transport = transport
    }

    // MARK: Sharing

    /// Sends a link in. It comes back at once, `queued`; reading it takes a
    /// minute or so. The same link again gives the share already there.
    @discardableResult
    public func submit(url: URL, note: String? = nil, ref: String? = nil) async throws -> MagpieShare {
        try await submit(MagpieSubmission(url: url, note: note, ref: ref))
    }

    @discardableResult
    public func submit(_ submission: MagpieSubmission) async throws -> MagpieShare {
        struct Body: Encodable {
            let url: String?
            let text: String?
            let note: String?
            let ref: String?
            let owner: String?
            let force: Bool?
        }
        let body = Body(
            url: submission.url?.absoluteString,
            text: submission.text,
            note: submission.note,
            ref: submission.ref,
            owner: owner,
            force: submission.force ? true : nil
        )
        let envelope: ShareEnvelope = try await send("POST", "shares", body: body)
        return envelope.share
    }

    // MARK: Reading

    public func share(_ id: String) async throws -> MagpieShare {
        let envelope: ShareEnvelope = try await send("GET", "shares/\(id)")
        return envelope.share
    }

    /// This owner's shares, newest first. `since` gives only the ones that
    /// changed after that moment: what a pull to refresh needs.
    public func shares(status: MagpieStatus? = nil, since: Date? = nil, limit: Int? = nil) async throws -> [MagpieShare] {
        var query: [URLQueryItem] = []
        if let owner { query.append(.init(name: "owner", value: owner)) }
        if let status { query.append(.init(name: "status", value: status.rawValue)) }
        if let since { query.append(.init(name: "since", value: MagpieCoding.formatDate(since))) }
        if let limit { query.append(.init(name: "limit", value: String(limit))) }
        let envelope: SharesEnvelope = try await send("GET", "shares", query: query)
        return envelope.shares
    }

    /// Asks again every few seconds until the share is read or has failed.
    /// Every change comes through; the stream ends with the finished share.
    public func updates(of id: String, every interval: Duration = .seconds(3)) -> AsyncThrowingStream<MagpieShare, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var last: MagpieShare?
                do {
                    while !Task.isCancelled {
                        let now = try await share(id)
                        if now != last {
                            continuation.yield(now)
                            last = now
                        }
                        if now.status.isFinished { break }
                        try await Task.sleep(for: interval)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Waits until the share is read, and gives it back.
    public func finished(_ id: String, every interval: Duration = .seconds(3)) async throws -> MagpieShare {
        var last: MagpieShare?
        for try await update in updates(of: id, every: interval) { last = update }
        guard let last else { throw CancellationError() }
        return last
    }

    // MARK: Changing

    /// Reads a share again, after it failed.
    @discardableResult
    public func retry(_ id: String) async throws -> MagpieShare {
        let envelope: ShareEnvelope = try await send("POST", "shares/\(id)/retry")
        return envelope.share
    }

    public func delete(_ id: String) async throws {
        let _: OKEnvelope = try await send("DELETE", "shares/\(id)")
    }

    // MARK: Requests

    private struct NoBody: Encodable {}

    private func send<T: Decodable>(_ method: String, _ path: String, query: [URLQueryItem] = []) async throws -> T {
        try await send(method, path, query: query, body: NoBody?.none)
    }

    private func send<T: Decodable, B: Encodable>(
        _ method: String, _ path: String, query: [URLQueryItem] = [], body: B?
    ) async throws -> T {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/v1").appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        )
        if !query.isEmpty { components?.queryItems = query }
        guard let url = components?.url else { throw MagpieError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = try MagpieCoding.encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw MagpieError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw MagpieError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            if let said = try? MagpieCoding.decoder.decode(ErrorEnvelope.self, from: data) {
                throw MagpieError.server(status: http.statusCode, message: said.error)
            }
            // A tunnel answering for a Mac that's asleep.
            if http.statusCode >= 500 { throw MagpieError.unreachable }
            throw MagpieError.badResponse
        }
        do {
            return try MagpieCoding.decoder.decode(T.self, from: data)
        } catch {
            throw MagpieError.badResponse
        }
    }
}

/// Whose shares these are, when your app has no accounts of its own: an id
/// made once per install and kept in the app group, so the app and its share
/// extension are the same owner.
public enum MagpieOwner {
    public static func deviceID(appGroup: String? = nil, key: String = "magpie.owner") -> String {
        let defaults = appGroup.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        if let existing = defaults.string(forKey: key) { return existing }
        let made = "dev_" + UUID().uuidString.lowercased()
        defaults.set(made, forKey: key)
        return made
    }
}
