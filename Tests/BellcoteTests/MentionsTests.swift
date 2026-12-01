import Testing
@testable import Bellcote

struct MentionsTests {
    @Test func onlyGroupsHaveMentions() {
        #expect(Mentions.isGroup("120363412235624780@g.us"))
        #expect(!Mentions.isGroup("905xx@c.us"))
        #expect(!Mentions.isGroup(nil))
    }

    @Test func activeQueryIsTheWordAfterTheLastAt() {
        #expect(Mentions.activeQuery(in: "selam @ha")?.query == "ha")
        #expect(Mentions.activeQuery(in: "@")?.query == "")
        #expect(Mentions.activeQuery(in: "selam @ha ") == nil)       // a space ends it
        #expect(Mentions.activeQuery(in: "mail@example") == nil)     // an address, not a mention
        #expect(Mentions.activeQuery(in: "no mention") == nil)
    }

    @Test func completeReplacesTheQueryWithTheName() {
        #expect(Mentions.complete("selam @ha", with: "Hasan Ali") == "selam @Hasan Ali ")
        #expect(Mentions.complete("@", with: "Onur") == "@Onur ")
        #expect(Mentions.complete("nothing", with: "Onur") == "nothing")
    }

    @Test func presentKeepsOnlyNamesStillWrittenLongestFirst() {
        let text = "@Ali Veli and @Ali, hi"
        #expect(Mentions.present(["Ali", "Ali Veli", "Zoe"], in: text) == ["Ali Veli", "Ali"])
        #expect(Mentions.present(["Ali Veli"], in: "@Ali Vel") == [])
        // A longer word that starts with the name is not a mention.
        #expect(Mentions.present(["Ali"], in: "x@Alibaba.com") == [])
        #expect(Mentions.present(["Ali"], in: "@Alice, @Ali!") == ["Ali"])
        // Decomposed text (pasted) still counts; a combining mark extends the word.
        #expect(Mentions.present(["Ay\u{015F}e"], in: "@Ays\u{0327}e hi") == ["Ay\u{015F}e"])
        #expect(Mentions.present(["Ali"], in: "@Ali\u{0301} x") == [])
    }

    @Test func matchingIgnoresCaseAccentsAndTurkishI() {
        #expect(Mentions.matches("Ayşe Yılmaz", query: "ayse"))
        #expect(Mentions.matches("Ayşe Yılmaz", query: "yil"))
        #expect(Mentions.matches("Işık", query: "isi"))
        #expect(!Mentions.matches("Onur", query: "ha"))
        #expect(Mentions.matches("Onur", query: ""))
    }
}
