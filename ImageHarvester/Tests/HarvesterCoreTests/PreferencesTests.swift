import Foundation
import Testing

@testable import HarvesterCore

@Test func preferencesDecodeLegacyValuesWithoutMigration() throws {
    let json = """
        {"appearance":"Dark","titleSelector":"#subject_tpc","useTitle":false,
         "filter":{"minimumWidth":200,"minimumHeight":300,"formats":["PNG","JPEG"]}}
        """
    let settings = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
    #expect(settings.appearance == .dark)
    #expect(settings.titleSelector == "#subject_tpc")
    #expect(!settings.useTitle)
    #expect(settings.filter.minimumWidth == 200 && settings.filter.minimumHeight == 300)
    #expect(settings.filter.formats == ["PNG", "JPEG"])
    let encoded = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(Preferences.self, from: encoded) == settings)
    #expect(String(decoding: encoded, as: UTF8.self).contains("Dark"))
}

@Test func preferencesMissingKeysUseDefaultsWithoutLosingExistingValues() throws {
    let empty = try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8))
    #expect(empty == Preferences())
    let partial = try JSONDecoder().decode(Preferences.self, from: Data("{\"useTitle\":false}".utf8))
    #expect(!partial.useTitle && partial.appearance == .system)
    #expect(partial.filter == ImageFilter())
    #expect(!partial.sync.enabled && partial.sync.scopes.isEmpty)
}

@Test func syncPreferencesRoundTripKeepsSelectedScopes() throws {
    var settings = Preferences()
    settings.sync.enabled = true
    settings.sync.scopes = [.archives, .library]
    let restored = try JSONDecoder().decode(
        Preferences.self, from: JSONEncoder().encode(settings))
    #expect(restored == settings)
}

@Test func preferencesUnknownAppearanceFallsBackButCorruptTypesStillFail() throws {
    let json = "{\"appearance\":\"Future\",\"titleSelector\":\"h1\"}"
    let settings = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
    #expect(settings.appearance == .system && settings.titleSelector == "h1")
    #expect(throws: (any Error).self) {
        try JSONDecoder().decode(Preferences.self, from: Data("{\"useTitle\":\"no\"}".utf8))
    }
}

@Test func titleSelectorValidationTrimsAndUsesCaptureParser() throws {
    #expect(try Preferences.validatedTitleSelector(" \n ") == "")
    let selector = try Preferences.validatedTitleSelector("  main > h1.title \n")
    #expect(selector == "main > h1.title")
    let page = try PageParser.parse(
        html: "<title>Fallback</title><main><h1 class='title'>Selected</h1></main>",
        url: URL(string: "https://example.invalid/")!, titleSelector: selector)
    #expect(page.title == "Selected")
    let fallback = try PageParser.parse(
        html: "<title>Fallback</title>", url: URL(string: "https://example.invalid/")!,
        titleSelector: selector)
    #expect(fallback.title == "Fallback")
}

@Test func invalidAndOversizedTitleSelectorsAreRejected() {
    #expect(throws: (any Error).self) { try Preferences.validatedTitleSelector("[") }
    #expect(throws: (any Error).self) {
        try Preferences.validatedTitleSelector(String(repeating: "a", count: 2_049))
    }
}

@Test func preferencesEditsDoNotMutateDownloadSnapshots() {
    var settings = Preferences()
    let filter = settings.filter
    let useTitle = settings.useTitle
    settings.filter.minimumWidth = 300
    settings.filter.formats.removeAll()
    settings.useTitle = false
    #expect(filter.minimumWidth == 0 && !filter.formats.isEmpty)
    #expect(useTitle)
}
