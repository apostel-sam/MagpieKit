#if canImport(Observation)
import Foundation
import Observation

/// One share on screen: sends it, then follows it until it's read. For a
/// share extension's card or a detail page.
///
///     @State private var model = MagpieShareModel(client: magpie)
///     …
///     .task { await model.send(submission, outbox: outbox) }
///     switch model.phase { … }
@MainActor
@Observable
public final class MagpieShareModel {
    public enum Phase: Equatable, Sendable {
        case idle
        case sending
        /// Magpie couldn't be reached; the share waits in the outbox.
        case waiting
        /// Sent; `share` follows it as it's read.
        case following
        case failed(String)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var share: MagpieShare?
    private let client: MagpieClient

    public init(client: MagpieClient, share: MagpieShare? = nil) {
        self.client = client
        self.share = share
    }

    /// Sends a share and follows it. With an outbox, a share that can't be
    /// sent now waits there instead of failing.
    public func send(_ submission: MagpieSubmission, outbox: MagpieOutbox? = nil, follow: Bool = true) async {
        phase = .sending
        do {
            let sent: MagpieShare?
            if let outbox {
                sent = try await outbox.send(submission, with: client)
            } else {
                sent = try await client.submit(submission)
            }
            guard let sent else {
                phase = .waiting
                return
            }
            share = sent
            phase = .following
            if follow { await self.follow() }
        } catch is CancellationError {
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Keeps `share` up to date until it's read. Call from `.task`: it stops
    /// when the view goes away.
    public func follow() async {
        guard let id = share?.id else { return }
        do {
            for try await update in client.updates(of: id) { share = update }
        } catch {
            // The last state stays on screen; the next `follow` picks it up.
        }
    }

    public func retry() async {
        guard let id = share?.id else { return }
        do {
            share = try await client.retry(id)
            phase = .following
            await follow()
        } catch is CancellationError {
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}
#endif
