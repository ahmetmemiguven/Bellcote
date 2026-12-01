import Foundation
import Testing

/// User-facing strings are written in English in code; Turkish lives in the string catalog.
/// This test fails on any line of a source file whose code (comments removed) holds
/// Turkish letters. WhatsApp Web's own text that the bridge matches is not ours to translate:
/// such lines end with `// l10n:dom`. Triple-quoted blocks (the injected JavaScript) are skipped.
struct SourceLanguageTests {
    static let domMarker = "// l10n:dom"

    private static let sourcesURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("../../Sources/Bellcote")
        .standardizedFileURL

    private static let turkishLetters = Set("çğışöüÇĞİŞÖÜ")

    /// `line` without its `//` comment. Quotes are tracked (with `\"` escapes) so `//` inside a
    /// string literal, such as a URL, is kept.
    static func code(of line: String) -> String {
        var inString = false
        var escaped = false
        var previous: Character?
        var index = line.startIndex
        while index < line.endIndex {
            let c = line[index]
            if inString {
                if escaped { escaped = false }
                else if c == "\\" { escaped = true }
                else if c == "\"" { inString = false }
            } else if c == "\"" {
                inString = true
            } else if c == "/" && previous == "/" {
                return String(line[..<line.index(before: index)])
            }
            previous = inString ? nil : c
            index = line.index(after: index)
        }
        return line
    }

    /// `file:line` for every offending line in `text`.
    static func offenders(in text: String, file: String) -> [String] {
        var result: [String] = []
        var inBlock = false
        for (offset, line) in text.components(separatedBy: "\n").enumerated() {
            let quotes = line.components(separatedBy: "\"\"\"").count - 1
            if inBlock || quotes > 0 {
                if quotes % 2 == 1 { inBlock.toggle() }
                continue
            }
            if line.trimmingCharacters(in: .whitespaces).hasSuffix(domMarker) { continue }
            if code(of: line).contains(where: turkishLetters.contains) {
                result.append("\(file):\(offset + 1)")
            }
        }
        return result
    }

    @Test func commentsAreStrippedOutsideStrings() {
        #expect(Self.code(of: #"let a = 1 // açıklama"#) == "let a = 1 ")
        #expect(Self.code(of: #"let u = "https://x" // ç"#) == #"let u = "https://x" "#)
        #expect(Self.code(of: #"let q = "a \"//\" b""#) == #"let q = "a \"//\" b""#)
        #expect(Self.code(of: "/// \"Ayşe\"") == "")
    }

    @Test func offendersSkipMarkedLinesAndScriptBlocks() {
        let text = """
        let a = "Ayşe"
        let b = "okunmamış" // l10n:dom
        // "Gönder"
        let js = #\"\"\"
        var x = 'Gönder';
        \"\"\"#
        let c = "Ara"
        """
        #expect(Self.offenders(in: text, file: "F.swift") == ["F.swift:1"])
    }

    @Test func noTurkishStringLiterals() throws {
        let fm = FileManager.default
        let enumerator = try #require(fm.enumerator(at: Self.sourcesURL, includingPropertiesForKeys: nil))
        var offenders: [String] = []
        var checked = 0
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let relative = String(url.standardizedFileURL.path.dropFirst(Self.sourcesURL.path.count + 1))
            checked += 1
            offenders += Self.offenders(in: try String(contentsOf: url, encoding: .utf8), file: relative)
        }
        #expect(checked > 0, "No source files found under \(Self.sourcesURL.path)")
        #expect(offenders.isEmpty, "Turkish text in code (move it to the catalog or mark it \(Self.domMarker)):\n\(offenders.sorted().joined(separator: "\n"))")
    }
}
