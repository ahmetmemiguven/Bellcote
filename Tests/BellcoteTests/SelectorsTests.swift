import Foundation
import JavaScriptCore
import Testing
@testable import Bellcote

/// These checks don't load WhatsApp Web, so they can't catch changes in the live DOM.
struct SelectorsTests {
    private func matches(_ pattern: String, in text: String) -> Set<String> {
        let re = try! NSRegularExpression(pattern: pattern)
        let range = NSRange(text.startIndex..., in: text)
        return Set(re.matches(in: text, range: range).compactMap { m in
            Range(m.range(at: 1), in: text).map { String(text[$0]) }
        })
    }

    @Test func keysAreUniqueAndEntriesAreFilledIn() {
        let keys = Selectors.all.map(\.key)
        #expect(Set(keys).count == keys.count)
        for entry in Selectors.all {
            #expect(!entry.purpose.isEmpty, "\(entry.key) açıklamasız")
            #expect(!entry.candidates.isEmpty, "\(entry.key) seçicisiz")
            for s in entry.candidates {
                #expect(!s.trimmingCharacters(in: .whitespaces).isEmpty, "\(entry.key) boş seçici")
            }
        }
    }

    @Test func selectorsHaveBalancedBracketsAndQuotes() {
        for entry in Selectors.all {
            for s in entry.candidates {
                var depth = 0, paren = 0, inQuote = false
                for ch in s {
                    if ch == "\"" { inQuote.toggle(); continue }
                    if inQuote { continue }
                    switch ch {
                    case "[": depth += 1
                    case "]": depth -= 1
                    case "(": paren += 1
                    case ")": paren -= 1
                    default: break
                    }
                    #expect(depth >= 0 && paren >= 0, "\(entry.key): \(s)")
                }
                #expect(depth == 0 && paren == 0 && !inQuote, "\(entry.key): \(s)")
            }
        }
    }

    @Test func scriptUsesExactlyTheTableKeys() {
        let script = Bridge.script
        let used = matches(#"\bqa?k\('([A-Za-z]+)'"#, in: script)
            .union(matches(#"within\([^,()]+, '([A-Za-z]+)'\)"#, in: script))
        let keys = Set(Selectors.all.map(\.key))
        #expect(used.subtracting(keys).isEmpty, "tabloda olmayan: \(used.subtracting(keys).sorted())")
        #expect(keys.subtracting(used).isEmpty, "kullanılmayan: \(keys.subtracting(used).sorted())")
    }

    @Test func essentialPartsHaveEntries() {
        for key in ["sidePanel", "mainPanel", "chatPane", "chatRow", "rowTitle", "messageRow", "composer"] {
            #expect(Selectors.entry(key) != nil, "\(key) eksik")
        }
    }

    @Test func jsonRoundTripsToTheTable() throws {
        let data = try #require(Selectors.json.data(using: .utf8))
        let decoded = try #require(try JSONSerialization.jsonObject(with: data) as? [String: [String]])
        #expect(decoded.count == Selectors.all.count)
        for entry in Selectors.all {
            #expect(decoded[entry.key] == entry.candidates)
        }
    }

    @Test func tableIsEmbeddedInTheScript() {
        #expect(Bridge.script.contains("const SEL = \(Selectors.json);"))
        #expect(!Bridge.script.contains(##"\#(Selectors"##))
    }

    @Test func scriptIsValidJavaScript() {
        let ctx = JSGlobalContextCreate(nil)
        defer { JSGlobalContextRelease(ctx) }
        let source = JSStringCreateWithUTF8CString(Bridge.script)
        defer { JSStringRelease(source) }
        var exception: JSValueRef?
        #expect(JSCheckScriptSyntax(ctx, source, nil, 0, &exception))
        #expect(exception == nil)
    }

    @Test func tableEvaluatesInJavaScript() throws {
        let ctx = try #require(JSContext())
        let value = ctx.evaluateScript("(\(Selectors.json))")
        let object = try #require(value?.toDictionary() as? [String: [String]])
        #expect(object["composer"] == Selectors.entry("composer")?.candidates)
        #expect(object["searchBox"] == Selectors.entry("searchBox")?.candidates)
    }
}
