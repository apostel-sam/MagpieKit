import Foundation

/// Shares that couldn't be sent yet. Magpie runs on a laptop: when it's
/// asleep, or the phone has no signal, a share waits here and goes out the
/// next time the app (or the extension) calls `flush`.
///
/// The file lives in the app group, so a share extension and its app see the
/// same outbox:
///
///     let outbox = MagpieOutbox(appGroup: "group.app.example")
///     let share = try await outbox.send(submission, with: magpie)  // nil: it waits
///     // later, when the app opens:
///     let sent = await outbox.flush(with: magpie)
public actor MagpieOutbox {
    public struct Item: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var submission: MagpieSubmission
        public var addedAt: Date
    }

    private let file: URL

    public init(file: URL) {
        self.file = file
    }

    /// In an app group's container, or in Application Support without one.
    public init(appGroup: String? = nil, name: String = "magpie-outbox.json") {
        let fm = FileManager.default
        var shared: URL?
        #if canImport(Darwin)
        shared = appGroup.flatMap { fm.containerURL(forSecurityApplicationGroupIdentifier: $0) }
        #endif
        let base =
            shared
            ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        self.file = base.appendingPathComponent(name)
    }

    /// What's waiting, oldest first.
    public func items() -> [Item] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? MagpieCoding.decoder.decode([Item].self, from: data)) ?? []
    }

    public func add(_ submission: MagpieSubmission) {
        var all = items()
        // The same link twice is one share.
        if all.contains(where: { $0.submission.url == submission.url && $0.submission.text == submission.text }) { return }
        all.append(Item(id: UUID(), submission: submission, addedAt: Date()))
        write(all)
    }

    public func remove(_ id: UUID) {
        write(items().filter { $0.id != id })
    }

    /// Sends a share now, or keeps it for later when Magpie can't be reached.
    /// Answers the share, or nil when it's waiting. An error the service gave
    /// in words (a bad link, a revoked key) is thrown: waiting wouldn't help.
    @discardableResult
    public func send(_ submission: MagpieSubmission, with client: MagpieClient) async throws -> MagpieShare? {
        do {
            return try await client.submit(submission)
        } catch let error as MagpieError where error.isTemporary {
            add(submission)
            return nil
        }
    }

    /// Sends what's waiting. Answers the shares that went out; what still
    /// can't be sent stays, and what the service refuses is dropped.
    @discardableResult
    public func flush(with client: MagpieClient) async -> [MagpieShare] {
        var sent: [MagpieShare] = []
        for item in items() {
            do {
                sent.append(try await client.submit(item.submission))
                remove(item.id)
            } catch let error as MagpieError where error.isTemporary {
                break
            } catch is CancellationError {
                break
            } catch {
                remove(item.id)
            }
        }
        return sent
    }

    private func write(_ all: [Item]) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if all.isEmpty {
            try? FileManager.default.removeItem(at: file)
        } else if let data = try? MagpieCoding.encoder.encode(all) {
            try? data.write(to: file, options: .atomic)
        }
    }
}
