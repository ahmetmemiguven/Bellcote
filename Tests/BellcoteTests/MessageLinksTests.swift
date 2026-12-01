import Foundation
import Testing
@testable import Bellcote

struct MessageLinksTests {
    @Test func findsWebLinksIncludingBareDomains() {
        let text = "bak https://example.com/a?b=1 ve www.apple.com"
        let urls = MessageLinks.links(in: text).map(\.url.absoluteString)
        #expect(urls.count == 2)
        #expect(urls.first == "https://example.com/a?b=1")
        #expect(urls.last?.contains("www.apple.com") == true)
    }

    @Test func plainTextHasNoLinks() {
        #expect(MessageLinks.links(in: "merhaba, nasılsın?").isEmpty)
        #expect(MessageLinks.firstURL(in: "") == nil)
    }

    @Test func attributedMarksOnlyTheLinkRange() {
        let text = "see https://example.com now"
        let attributed = MessageLinks.attributed(text)
        #expect(String(attributed.characters) == text)
        let linked = attributed.runs.filter { $0.link != nil }
        #expect(linked.count == 1)
        #expect(linked.first.map { String(attributed[$0.range].characters) } == "https://example.com")
    }

    @Test func otherSchemesStayPlain() {
        #expect(MessageLinks.links(in: "ftp://example.com/file").isEmpty)
    }
}
