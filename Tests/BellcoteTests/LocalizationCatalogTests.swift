import Foundation
import Testing

/// Checks `Resources/Localization/Localizable.xcstrings`, the app's string catalog.
/// English is the source language; every string the app shows needs a finished Turkish value.
struct LocalizationCatalogTests {
    private static let catalogURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("../../Resources/Localization/Localizable.xcstrings")
        .standardizedFileURL

    private func loadCatalog() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.catalogURL)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func strings(in catalog: [String: Any]) throws -> [String: [String: Any]] {
        try #require(catalog["strings"] as? [String: [String: Any]])
    }

    /// Every `stringUnit` under `node`, keyed by its path (e.g. `variations.plural.one`),
    /// so a Turkish plural form can be compared with the English form at the same path.
    private func stringUnits(in node: Any, path: String = "") -> [String: [String: Any]] {
        guard let dict = node as? [String: Any] else { return [:] }
        var units: [String: [String: Any]] = [:]
        for (key, value) in dict {
            if key == "stringUnit", let unit = value as? [String: Any] {
                units[path] = unit
            } else {
                let childPath = path.isEmpty ? key : "\(path).\(key)"
                units.merge(stringUnits(in: value, path: childPath)) { first, _ in first }
            }
        }
        return units
    }

    /// The format specifiers in `text`, reduced to their argument type and sorted,
    /// so `%1$@`, `%@` and `%2$lld` vs `%d` compare by what they consume.
    static func specifiers(in text: String) -> [String] {
        let pattern = #"%(?:(\d+)\$)?[-+ #0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(hh|h|ll|l|q|z|t|j|L)?([@dDiuUxXoOfFeEgGaAcCsSp%])"#
        let regex = try! NSRegularExpression(pattern: pattern)
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match -> String? in
            let conversion = String(text[Range(match.range(at: 3), in: text)!])
            switch conversion {
            case "%": return nil
            case "@": return "object"
            case "d", "D", "i", "u", "U", "x", "X", "o", "O", "c", "C": return "integer"
            case "f", "F", "e", "E", "g", "G", "a", "A": return "double"
            case "s", "S": return "cstring"
            default: return "pointer"
            }
        }.sorted()
    }

    @Test func sourceLanguageIsEnglish() throws {
        let catalog = try loadCatalog()
        #expect(catalog["sourceLanguage"] as? String == "en")
    }

    @Test func everyKeyHasTurkish() throws {
        for (key, entry) in try strings(in: loadCatalog()) {
            if entry["shouldTranslate"] as? Bool == false { continue }
            let localizations = entry["localizations"] as? [String: Any]
            guard let turkish = localizations?["tr"] else {
                Issue.record("No Turkish translation for \"\(key)\"")
                continue
            }
            let units = stringUnits(in: turkish)
            #expect(!units.isEmpty, "Turkish entry for \"\(key)\" has no string units")
            for (path, unit) in units {
                #expect(unit["state"] as? String == "translated",
                        "Turkish \"\(key)\" [\(path)] is not marked translated")
                let value = unit["value"] as? String ?? ""
                #expect(!value.isEmpty, "Turkish \"\(key)\" [\(path)] is empty")
            }
        }
    }

    /// Every translation (each non-source language in the catalog) consumes the same arguments as English.
    @Test func formatSpecifiersMatch() throws {
        let catalog = try loadCatalog()
        let sourceLanguage = catalog["sourceLanguage"] as? String ?? "en"
        for (key, entry) in try strings(in: catalog) {
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            let english = localizations[sourceLanguage].map { stringUnits(in: $0) } ?? [:]
            for (language, localization) in localizations where language != sourceLanguage {
                for (path, unit) in stringUnits(in: localization) {
                    let source = english[path]?["value"] as? String ?? key
                    let value = unit["value"] as? String ?? ""
                    #expect(Self.specifiers(in: value) == Self.specifiers(in: source),
                            "Format specifiers differ for \"\(key)\" [\(language) \(path)]: \"\(value)\" vs \"\(source)\"")
                }
            }
        }
    }

    /// Whether each format specifier in `text` (except `%%`) names its argument, as in `%1$@`.
    static func positionalFlags(in text: String) -> [Bool] {
        let pattern = #"%(?:(\d+)\$)?[-+ #0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(hh|h|ll|l|q|z|t|j|L)?([@dDiuUxXoOfFeEgGaAcCsSp%])"#
        let regex = try! NSRegularExpression(pattern: pattern)
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match -> Bool? in
            if text[Range(match.range(at: 3), in: text)!] == "%" { return nil }
            return match.range(at: 1).location != NSNotFound
        }
    }

    /// A value with two or more arguments must number them, so a translation can reorder them.
    @Test func multiArgumentStringsArePositional() throws {
        for (key, entry) in try strings(in: loadCatalog()) {
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            for (language, localization) in localizations {
                for (path, unit) in stringUnits(in: localization) {
                    let value = unit["value"] as? String ?? ""
                    let flags = Self.positionalFlags(in: value)
                    guard flags.count >= 2 else { continue }
                    #expect(flags.allSatisfy { $0 },
                            "\"\(key)\" [\(language) \(path)] has unnumbered specifiers: \"\(value)\"")
                }
            }
        }
    }

    /// A plural key needs English `one` and `other`; otherwise English shows "1 photos".
    @Test func pluralKeysHaveEnglishOneAndOther() throws {
        for (key, entry) in try strings(in: loadCatalog()) {
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            let isPlural = localizations.values.contains { units in
                stringUnits(in: units).keys.contains { $0.hasPrefix("variations.plural.") }
            }
            guard isPlural else { continue }
            let english = localizations["en"].map { stringUnits(in: $0) } ?? [:]
            #expect(english["variations.plural.one"] != nil, "English \"\(key)\" has no plural \"one\"")
            #expect(english["variations.plural.other"] != nil, "English \"\(key)\" has no plural \"other\"")
        }
    }

    /// `swift test` has no compiled catalog, so "1 files" is all it sees; the singular lives here.
    @Test func fileCountHasEnglishSingular() throws {
        let entry = try #require(try strings(in: loadCatalog())["%lld files"])
        let english = try #require((entry["localizations"] as? [String: Any])?["en"])
        #expect(stringUnits(in: english)["variations.plural.one"]?["value"] as? String == "%lld file")
    }

    @Test func specifierNormalization() {
        #expect(Self.specifiers(in: "%1$@ sent %2$lld files") == ["integer", "object"])
        #expect(Self.specifiers(in: "%lld dosya, %@") == Self.specifiers(in: "%@: %d files"))
        #expect(Self.specifiers(in: "100%% done") == [])
        #expect(Self.specifiers(in: "%.1f MB") == ["double"])
        #expect(Self.positionalFlags(in: "%1$@ sent %2$lld files, 100%%") == [true, true])
        #expect(Self.positionalFlags(in: "%@: %lld") == [false, false])
    }
}
