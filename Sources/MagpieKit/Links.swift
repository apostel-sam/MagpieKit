import Foundation

// What a link is, without asking the service: enough to decide in a share
// extension whether it's something to send to Magpie. Pure.

public enum MagpieLinks {
    /// The platform a link is from; `.web` for anything else.
    public static func platform(of link: String) -> MagpiePlatform {
        guard let host = URL(string: link)?.host?.lowercased() else { return .web }
        func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if on("tiktok.com") { return .tiktok }
        if on("instagram.com") || on("instagr.am") { return .instagram }
        if on("youtube.com") || on("youtu.be") { return .youtube }
        return .web
    }

    /// A reel, a TikTok or a YouTube video.
    public static func isVideoLink(_ link: String?) -> Bool {
        guard let link else { return false }
        return platform(of: link) != .web
    }

    /// The first link in a piece of text: the share sheet often hands over
    /// "Look at this https://…" as one string.
    public static func firstLink(in text: String) -> URL? {
        guard let range = text.range(of: #"https?://[^\s<>"')\]]+"#, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        var link = String(text[range])
        while let last = link.last, ".,;:!?".contains(last) { link.removeLast() }
        return URL(string: link)
    }

    /// The words around the link, without it.
    public static func note(in text: String, without link: URL?) -> String? {
        var rest = text
        if let link { rest = rest.replacingOccurrences(of: link.absoluteString, with: "") }
        rest = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.isEmpty ? nil : rest
    }
}
