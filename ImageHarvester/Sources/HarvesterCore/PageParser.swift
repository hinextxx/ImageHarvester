import Foundation
import SwiftSoup

public enum PageParser {
    public static func normalizedURLs(_ input: String) throws -> [URL] {
        try pageInputs(input).map(normalizedURL)
    }

    static func pageInputs(_ input: String) throws -> [String] {
        let prepared =
            input
            .replacingOccurrences(of: ",https://", with: "\nhttps://")
            .replacingOccurrences(of: ",http://", with: "\nhttp://")
        let parts = prepared.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !parts.isEmpty else {
            throw HarvesterError.message("Enter at least one HTTP or HTTPS page URL.")
        }
        return parts
    }

    public static func normalizedURL(_ input: String) throws -> URL {
        let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = input.contains("://") ? input : "https://" + input
        guard let url = URL(string: candidate), ["https", "http"].contains(url.scheme?.lowercased()),
            let host = url.host, !host.isEmpty, !host.contains(" "), url.user == nil,
            url.password == nil
        else { throw HarvesterError.message("Enter a valid HTTP or HTTPS page URL.") }
        return url
    }

    public static func parse(html: String, url: URL, titleSelector: String = "") throws -> CaptureResult {
        let document = try SwiftSoup.parse(html, url.absoluteString)
        let custom = titleSelector.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = try custom.isEmpty ? "" : document.select(custom).first()?.text() ?? ""
        let socialTitle =
            try document.select("meta[property=og:title], meta[name=twitter:title]")
            .first()?.attr("content") ?? ""
        let fallback = try document.title()
        let title =
            selected.isEmpty
            ? (socialTitle.isEmpty ? (fallback.isEmpty ? url.host ?? "Untitled" : fallback) : socialTitle)
            : selected
        let base = try document.select("base[href]").first()?.attr("href")
        let baseURL = base.flatMap { URL(string: $0, relativeTo: url)?.absoluteURL } ?? url
        var seen = Set<URL>()
        var images: [CaptureImage] = []
        for element in try document.select("img, picture source, [style]") {
            var candidates: [String] = []
            for attribute in [
                "data-original", "data-original-src", "data-src", "data-lazy-src", "data-lazy",
                "data-image", "data-image-url", "data-fallback-src", "src",
            ] {
                let value = try element.attr(attribute)
                if !value.isEmpty { candidates.append(value) }
            }
            let srcset = try element.attr("srcset")
            if let largest = largestSrcsetURL(in: srcset) {
                candidates.insert(largest, at: 0)
            }
            if candidates.isEmpty, let styled = backgroundImageURL(from: try element.attr("style")) {
                candidates.append(styled)
            }
            for candidate in candidates {
                guard let imageURL = URL(string: candidate, relativeTo: baseURL)?.absoluteURL,
                    ["http", "https"].contains(imageURL.scheme?.lowercased())
                else { continue }
                if seen.insert(imageURL).inserted { images.append(CaptureImage(url: imageURL)) }
                break
            }
        }
        for script in try document.select("script[type=application/ld+json]") {
            guard let data = script.data().data(using: .utf8),
                let object = try? JSONSerialization.jsonObject(with: data)
            else { continue }
            for candidate in structuredImageURLs(in: object) {
                guard let imageURL = URL(string: candidate, relativeTo: baseURL)?.absoluteURL,
                    ["http", "https"].contains(imageURL.scheme?.lowercased()),
                    seen.insert(imageURL).inserted
                else { continue }
                images.append(CaptureImage(url: imageURL))
            }
        }
        return CaptureResult(url: url, title: title, images: images)
    }

    public static func decodeHTML(_ data: Data, contentType: String? = nil) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return String(data: data.dropFirst(3), encoding: .utf8) }
        if data.starts(with: [0xFF, 0xFE]) {
            return String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        }
        if data.starts(with: [0xFE, 0xFF]) {
            return String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        }
        let prefix = String(decoding: data.prefix(16_384), as: UTF8.self)
        let declared = charset(in: contentType) ?? charset(in: prefix)
        if let encoding = encoding(named: declared), let text = String(data: data, encoding: encoding) {
            return text
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1)
    }

    private static func largestSrcsetURL(in value: String) -> String? {
        let candidates = value.split(separator: ",", omittingEmptySubsequences: true).compactMap {
            part -> (String, Double)? in
            let pieces = part.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(whereSeparator: \.isWhitespace).map(String.init)
            guard let url = pieces.first, !url.isEmpty else { return nil }
            guard let descriptor = pieces.dropFirst().first else { return (url, 1) }
            let number = Double(descriptor.dropLast()) ?? 1
            let score = descriptor.hasSuffix("w") ? number * 1_000 : number
            return (url, score)
        }
        return candidates.max(by: { $0.1 < $1.1 })?.0
    }

    private static func backgroundImageURL(from style: String) -> String? {
        guard let range = style.range(of: "url(", options: [.caseInsensitive]) else { return nil }
        let suffix = style[range.upperBound...]
        guard let end = suffix.firstIndex(of: ")") else { return nil }
        let value = suffix[..<end]
        return value.trimmingCharacters(
            in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'")))
    }

    private static func structuredImageURLs(in value: Any, imageContext: Bool = false) -> [String] {
        switch value {
        case let string as String:
            return [string]
        case let dictionary as [String: Any]:
            return dictionary.flatMap { key, value in
                if ["image", "contentUrl", "thumbnailUrl"].contains(key) {
                    return structuredImageURLs(in: value, imageContext: true)
                }
                if imageContext, key == "url" {
                    return structuredImageURLs(in: value, imageContext: true)
                }
                return []
            }
        case let array as [Any]:
            return array.flatMap { structuredImageURLs(in: $0, imageContext: imageContext) }
        default:
            return []
        }
    }

    private static func charset(in value: String?) -> String? {
        guard let value else { return nil }
        let pattern = "charset\\s*=\\s*[\\\"']?([A-Za-z0-9._-]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
            let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
            let range = Range(match.range(at: 1), in: value)
        else { return nil }
        return String(value[range])
    }

    private static func encoding(named name: String?) -> String.Encoding? {
        guard let name else { return nil }
        switch name.lowercased().replacingOccurrences(of: "_", with: "-") {
        case "utf-8", "utf8": return .utf8
        case "utf-16", "utf16": return .utf16
        case "utf-16le": return .utf16LittleEndian
        case "utf-16be": return .utf16BigEndian
        case "utf-32", "utf32": return .utf32
        case "utf-32le": return .utf32LittleEndian
        case "utf-32be": return .utf32BigEndian
        case "windows-1252", "cp1252": return .windowsCP1252
        case "iso-8859-1", "latin1": return .isoLatin1
        default: return nil
        }
    }
}
