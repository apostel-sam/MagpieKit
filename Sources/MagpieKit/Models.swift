import Foundation

// A share as Magpie's REST API gives it (docs/API.md). Unknown values of the
// enums decode instead of failing, so an app keeps working when the service
// learns a new platform or stage.

/// Where a shared link comes from.
public enum MagpiePlatform: String, Codable, Sendable, CaseIterable {
    case tiktok, instagram, youtube, web

    public init(from decoder: Decoder) throws {
        self = MagpiePlatform(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .web
    }

    /// "TikTok"
    public var name: String {
        switch self {
        case .tiktok: "TikTok"
        case .instagram: "Instagram"
        case .youtube: "YouTube"
        case .web: "Web"
        }
    }
}

public enum MagpieStatus: String, Codable, Sendable {
    /// In line to be read.
    case queued
    /// Being read: `stage` says where it is.
    case processing
    /// Read: `title`, `summary` and `data` are there.
    case done
    /// Couldn't be read: `error` says why, in words.
    case failed

    public init(from decoder: Decoder) throws {
        self = MagpieStatus(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .processing
    }

    /// Nothing more will change until it's read again.
    public var isFinished: Bool { self == .done || self == .failed }
}

public enum MagpieStage: String, Codable, Sendable {
    case resolving, downloading, transcribing, reading, extracting

    public init(from decoder: Decoder) throws {
        self = MagpieStage(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .resolving
    }
}

/// What the platform says about a share: who posted it, its caption, and
/// what to show for it.
public struct MagpieMedia: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case video, page

        public init(from decoder: Decoder) throws {
            self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .page
        }
    }

    public struct Author: Codable, Equatable, Sendable {
        public var name: String?
        public var handle: String?
        public var url: URL?
    }

    public var kind: Kind
    public var title: String?
    public var caption: String?
    public var author: Author?
    public var durationSeconds: Int?
    public var width: Int?
    public var height: Int?
    public var hashtags: [String]
    public var publishedAt: Date?
    /// The platform's own player, for a web view (`MagpieEmbedView`).
    public var embedUrl: URL?
    /// Magpie's own copy of the thumbnail: it doesn't expire like the platform's.
    public var thumbnailUrl: URL?

    /// Width over height; a reel is 9:16 when the platform doesn't say.
    public var aspectRatio: Double {
        guard let width, let height, width > 0, height > 0 else { return kind == .video ? 9.0 / 16.0 : 16.0 / 9.0 }
        return Double(width) / Double(height)
    }
}

public struct MagpieTranscript: Codable, Equatable, Sendable {
    public var text: String
    public var language: String?
}

/// One shared link and what Magpie read from it.
public struct MagpieShare: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var project: String
    /// The link as it was shared.
    public var url: String
    /// The link without tracking: the same for every share of one post.
    public var canonicalUrl: String
    public var platform: MagpiePlatform
    /// Whose share it is, in your app's terms.
    public var owner: String?
    /// Your own reference, handed back as you sent it.
    public var ref: String?
    /// What the person wrote when sharing it.
    public var note: String?
    public var status: MagpieStatus
    public var stage: MagpieStage?
    public var error: String?
    public var media: MagpieMedia?
    public var transcript: MagpieTranscript?
    /// Text that was written on the video.
    public var screenText: [String]
    public var title: String?
    public var summary: String?
    /// The project's fields, in the shape of its schema.
    public var data: JSONValue?
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?

    /// The best name there is for it so far.
    public var displayTitle: String {
        title ?? media?.title ?? media?.caption ?? note ?? URL(string: canonicalUrl)?.host ?? canonicalUrl
    }

    /// `data` as your own type: `try share.decode(Recipe.self)`. Nil until
    /// the share is read.
    public func decode<T: Decodable>(_ type: T.Type = T.self, decoder: JSONDecoder = JSONDecoder()) throws -> T? {
        guard let data, !data.isNull else { return nil }
        return try decoder.decode(T.self, from: JSONEncoder().encode(data))
    }
}

struct ShareEnvelope: Decodable { let share: MagpieShare }
struct SharesEnvelope: Decodable { let shares: [MagpieShare] }
struct ErrorEnvelope: Decodable { let error: String }
struct OKEnvelope: Decodable { let ok: Bool }

enum MagpieCoding {
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = parseDate(text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a date: \(text)"))
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(formatDate(date))
        }
        return e
    }()

    // ISO 8601 with or without fractional seconds. Formatters are made per
    // call: ISO8601DateFormatter isn't Sendable.
    static func parseDate(_ text: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = f.date(from: text) { return date }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: text)
    }

    static func formatDate(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }
}
