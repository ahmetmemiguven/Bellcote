import Testing
@testable import Bellcote

struct ModelsTests {
    private func chat(_ title: String) -> ChatSummary {
        ChatSummary(title: title, avatar: "", pinned: false, unread: 0)
    }

    @Test func initialsUseFirstTwoWords() {
        #expect(chat("ali veli can").initials == "AV")
        #expect(chat("").initials == "?")
    }

    @Test func shortNameIsFirstWord() {
        #expect(chat("Mervan Kaya").shortName == "Mervan")
    }

    @Test func searchResultIdIsTitle() {
        let r = SearchResult(title: "Ayşe", avatar: "", subtitle: "merhaba", kind: .contact)
        #expect(r.id == "Ayşe")
        #expect(SearchResult.Kind(rawValue: "chat") == .chat)
    }

    @Test func enumsRoundTripRawValues() {
        #expect(AnimationCharacter(rawValue: "b") == .b)
        #expect(NotificationMode.allCases.count == 4)
        #expect(ThemeMode(rawValue: "dark") == .dark)
        #expect(SearchStatus.idle != .loading)
    }

    @Test func initialsHandleSingleWordAndExtraSpaces() {
        #expect(chat("ayşe").initials == "A")
        #expect(chat("  Ali   Veli  ").initials == "AV")
        #expect(chat("   ").initials == "?")
    }

    @Test func shortNameOfSingleWordIsTitle() {
        #expect(chat("Mervan").shortName == "Mervan")
    }

    @Test func placeholderLabels() {
        #expect(MediaPlaceholder(rawValue: "photo")?.label == "📷 Photo")
        #expect(MediaPlaceholder(rawValue: "document")?.label == "📄 Document")
        #expect(MediaPlaceholder(rawValue: "audio")?.label == "🎤 Voice message")
        #expect(MediaPlaceholder(rawValue: "video")?.label == "🎬 Video")
        #expect(MediaPlaceholder(rawValue: "sticker")?.label == "🏷️ Sticker")
        #expect(MediaPlaceholder(rawValue: "message")?.label == "💬 Message")
        #expect(MediaPlaceholder(rawValue: "gif") == nil)
    }

    @Test func messageTextUsesPlaceholderForMedia() {
        #expect(ChatMessage.messageText(text: "", media: true, placeholder: "audio") == "🎤 Voice message")
        #expect(ChatMessage.messageText(text: "", media: true, placeholder: "gif") == "💬 Message")
        #expect(ChatMessage.messageText(text: "", media: true, placeholder: "") == "💬 Message")
        #expect(ChatMessage.messageText(text: "selam", media: false, placeholder: "") == "selam")
        #expect(ChatMessage.messageText(text: "", media: false, placeholder: "") == "")
    }
}
