#if os(iOS) || os(macOS) || os(visionOS)
import Foundation
import UniformTypeIdentifiers

/// Reads what the share sheet handed to a share extension: the link, and the
/// words that came with it.
///
///     // In the extension's view controller:
///     if let submission = await MagpieSharedContent.submission(from: extensionContext) {
///         try await outbox.send(submission, with: magpie)
///     }
public enum MagpieSharedContent {
    /// Nil when what was shared has no link in it (a photo, plain words).
    public static func submission(from context: NSExtensionContext?) async -> MagpieSubmission? {
        let items = (context?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        var link: URL?
        var words: [String] = []

        for item in items {
            if let said = item.attributedContentText?.string.trimmingCharacters(in: .whitespacesAndNewlines), !said.isEmpty {
                words.append(said)
            }
            for provider in item.attachments ?? [] {
                if link == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let url = await url(from: provider), url.scheme?.hasPrefix("http") == true {
                    link = url
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let text = await text(from: provider) {
                    words.append(text)
                }
            }
        }

        let text = words.joined(separator: "\n")
        // TikTok and others share "caption https://…" as one piece of text.
        let found = link ?? MagpieLinks.firstLink(in: text)
        guard let found else { return nil }
        return MagpieSubmission(url: found, note: MagpieLinks.note(in: text, without: found))
    }

    private static func url(from provider: NSItemProvider) async -> URL? {
        let item = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil)
        if let url = item as? URL { return url }
        if let text = item as? String { return URL(string: text) }
        if let data = item as? Data { return URL(dataRepresentation: data, relativeTo: nil) }
        return nil
    }

    private static func text(from provider: NSItemProvider) async -> String? {
        let item = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil)
        let text = (item as? String) ?? (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}
#endif
