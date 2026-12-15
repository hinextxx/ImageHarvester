import Foundation
import SwiftSoup

public enum AppAppearance: String, CaseIterable, Codable, Sendable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .system
    }
}

public enum SyncScope: String, CaseIterable, Codable, Sendable, Identifiable {
    case archives
    case library
    case downloads
    case preferences

    public var id: Self { self }
    public var title: String {
        switch self {
        case .archives: "ZIP / CBZ archives"
        case .library: "Library metadata"
        case .downloads: "Download history"
        case .preferences: "App settings"
        }
    }
    public var detail: String {
        switch self {
        case .archives: "Sync saved archive files between devices."
        case .library: "Sync titles, favorites, reading positions and bookmarks."
        case .downloads: "Sync capture history and retry state."
        case .preferences: "Sync appearance, filters and capture rules."
        }
    }
}

public struct SyncPreferences: Codable, Equatable, Sendable {
    public var enabled = false
    public var scopes: Set<SyncScope> = []

    public init() {}
}

public struct Preferences: Codable, Equatable, Sendable {
    public var appearance = AppAppearance.system
    public var titleSelector = ""
    public var useTitle = true
    public var filter = ImageFilter()
    public var sync = SyncPreferences()

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case appearance, titleSelector, useTitle, filter, sync
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        appearance = try values.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? .system
        titleSelector = try values.decodeIfPresent(String.self, forKey: .titleSelector) ?? ""
        useTitle = try values.decodeIfPresent(Bool.self, forKey: .useTitle) ?? true
        filter = try values.decodeIfPresent(ImageFilter.self, forKey: .filter) ?? ImageFilter()
        sync = try values.decodeIfPresent(SyncPreferences.self, forKey: .sync) ?? SyncPreferences()
    }

    /// Validate syntax with the same parser used by page capture; no network request is made.
    public static func validatedTitleSelector(_ input: String) throws -> String {
        let selector = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard selector.count <= 2_048 else {
            throw HarvesterError.message("Use a CSS selector of at most 2,048 characters.")
        }
        if !selector.isEmpty { _ = try QueryParser.parse(selector) }
        return selector
    }
}
