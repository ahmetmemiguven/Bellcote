import AppKit
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import Bellcote

@MainActor
struct PastedContentTests {
    private func bitmap() -> NSBitmapImageRep {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 3, bitsPerSample: 8, samplesPerPixel: 4,
                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    }
    private var png: Data { bitmap().representation(using: .png, properties: [:])! }
    private var tiff: Data { bitmap().tiffRepresentation! }

    /// A private pasteboard, so the tests never touch what the user copied.
    private func read(_ fill: (NSPasteboard) -> Void) -> PastedContent? {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        fill(pasteboard)
        return PastedContent.read(pasteboard)
    }

    private func item(_ values: [NSPasteboard.PasteboardType: Data], text: String? = nil) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        for (type, data) in values { item.setData(data, forType: type) }
        if let text { item.setString(text, forType: .string) }
        return item
    }

    private func temporaryFiles() -> PastedImageFiles {
        PastedImageFiles(root: FileManager.default.temporaryDirectory
            .appendingPathComponent("paste-test-\(UUID().uuidString)", isDirectory: true))
    }

    @Test func plainTextIsLeftToTheTextField() {
        #expect(read { $0.setString("hello", forType: .string) } == nil)
        #expect(read { $0.setString("https://example.com", forType: .string) } == nil)
        #expect(read { _ in } == nil)
    }

    @Test func aScreenshotIsAnImageAndPNGWinsOverTIFF() {
        let content = read { $0.writeObjects([item([.tiff: tiff, .png: png])]) }
        #expect(content == .images([PastedImage(data: png, type: .png)]))
    }

    @Test func textWinsOverThePictureOfferedWithIt() {
        #expect(read { $0.writeObjects([item([.tiff: tiff], text: "A1\tB1")]) } == nil)
    }

    @Test(arguments: ["https://example.com/cat.png", "data:image/png;base64,AAAA", "\u{FFFC}", ""])
    func anImagesOwnAddressIsNotText(_ text: String) {
        let content = read { $0.writeObjects([item([.png: png], text: text)]) }
        #expect(content == .images([PastedImage(data: png, type: .png)]))
    }

    @Test func aCellHoldingOnlyALinkIsText() {
        let html = NSPasteboard.PasteboardType.html
        let cell = Data("<table><td>https://example.com/12</td></table>".utf8)
        #expect(read { $0.writeObjects([item([.tiff: tiff, html: cell], text: "https://example.com/12\r\n")]) } == nil)
        let copied = Data("<IMG src='https://example.com/cat.png'>".utf8)
        let image = read { $0.writeObjects([item([.png: png, html: copied], text: "https://example.com/cat.png")]) }
        #expect(image == .images([PastedImage(data: png, type: .png)]))
    }

    @Test func anUnreadableFormatDoesNotHideAReadableOne() {
        let svg = NSPasteboard.PasteboardType("public.svg-image")
        let copied = NSPasteboardItem()
        copied.setData(Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8), forType: svg)
        copied.setData(tiff, forType: .tiff)
        #expect(read { $0.writeObjects([copied]) } == .images([PastedImage(data: tiff, type: .tiff)]))
    }

    @Test func aSentenceWithALinkIsText() {
        #expect(!PastedContent.isPlaceholderOrAddress("https://example.com look"))
        #expect(!PastedContent.isPlaceholderOrAddress("look"))
    }

    @Test func copiedFilesWinOverTheirNames() {
        let urls = [URL(fileURLWithPath: "/tmp/a.pdf"), URL(fileURLWithPath: "/tmp/b.jpg")]
        #expect(read { $0.writeObjects(urls as [NSURL]) } == .files(urls))
    }

    @Test func aTIFFIsWrittenAsPNGAndGoesAsMedia() throws {
        let files = temporaryFiles()
        defer { files.clear() }
        let images = [PastedImage(data: tiff, type: .tiff), PastedImage(data: png, type: .png)]
        let urls = files.write(images, name: "Pasted image")
        #expect(urls.map(\.lastPathComponent) == ["Pasted image.png", "Pasted image.png"])
        #expect(try Data(contentsOf: urls[0]).starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(DropPlan.make(urls).media == urls)
    }

    @Test func brokenImageDataWritesNothing() {
        let files = temporaryFiles()
        defer { files.clear() }
        #expect(files.write([PastedImage(data: Data("no".utf8), type: .png)], name: "x").isEmpty)
    }

    @Test func discardDeletesOnlyPastedImages() throws {
        let files = temporaryFiles()
        let own = temporaryFiles() // stands for a folder of the user's
        defer { files.clear(); own.clear() }
        let pasted = files.write([PastedImage(data: png, type: .png)], name: "p")
        let users = own.write([PastedImage(data: png, type: .png)], name: "u")
        files.discard(pasted + users)
        #expect(!FileManager.default.fileExists(atPath: pasted[0].path))
        #expect(FileManager.default.fileExists(atPath: users[0].path))
    }

    @Test func cancellingTheCardDeletesThePastedImage() throws {
        let url = try #require(PastedImageFiles.shared.write([PastedImage(data: png, type: .png)], name: "p").first)
        let store = MediaStore()
        store.pendingSend = PendingSend(plan: DropPlan.make([url]), chat: "Alex", chatKey: nil)
        store.cancelPendingSend()
        #expect(store.pendingSend == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func aPageReloadDeletesThePastedImageWithItsCard() throws {
        let url = try #require(PastedImageFiles.shared.write([PastedImage(data: png, type: .png)], name: "p").first)
        let store = MediaStore()
        store.pendingSend = PendingSend(plan: DropPlan.make([url]), chat: "Alex", chatKey: nil)
        store.reset()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: ⌘V

    private func key(_ characters: String, _ modifiers: NSEvent.ModifierFlags, base: String? = nil) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
                         context: nil, characters: characters, charactersIgnoringModifiers: base ?? characters,
                         isARepeat: false, keyCode: 9)!
    }

    @Test func onlyCommandVIsAPaste() {
        #expect(PasteCatcher.CatcherView.isPaste(key("v", .command)))
        #expect(PasteCatcher.CatcherView.isPaste(key("v", [.command, .capsLock])))
        #expect(!PasteCatcher.CatcherView.isPaste(key("v", [.command, .shift])))
        #expect(!PasteCatcher.CatcherView.isPaste(key("v", [])))
        // Russian: the key's own letter is м, and ⌘ makes it v. Dvorak-QWERTY⌘: the other way round.
        #expect(PasteCatcher.CatcherView.isPaste(key("v", .command, base: "м")))
        #expect(!PasteCatcher.CatcherView.isPaste(key(".", .command, base: "v")))
        #expect(!PasteCatcher.CatcherView.isPaste(key("c", .command)))
    }

    /// The key has to reach the catcher through SwiftUI's hosting view, behind a text field.
    @Test func theKeyReachesTheCatcherInAWindow() {
        var pastes = 0
        let root = TextField("", text: .constant("")).background(PasteCatcher { _, _ in pastes += 1; return true })
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: .borderless,
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root)
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(window.performKeyEquivalent(with: key("v", .command)))
        #expect(pastes == 1)
        #expect(!window.performKeyEquivalent(with: key("c", .command)))
        #expect(pastes == 1)
    }
}
