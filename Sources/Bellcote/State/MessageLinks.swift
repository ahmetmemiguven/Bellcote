import Foundation
import SwiftUI

/// Finds web and mail links in message text so the bubbles can make them clickable.
enum MessageLinks {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// The links in `text`, in order, with the range each one covers.
    static func links(in text: String) -> [(range: Range<String.Index>, url: URL)] {
        guard let detector, !text.isEmpty else { return [] }
        let whole = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: whole).compactMap { match in
            // Same rule as links clicked inside the page: only schemes that can't start a local app.
            guard let url = match.url, LinkPolicy.canOpenExternally(url),
                  let range = Range(match.range, in: text) else { return nil }
            return (range, url)
        }
    }

    /// The first link in `text`, if any.
    static func firstURL(in text: String) -> URL? {
        links(in: text).first?.url
    }

    /// `text` with each link marked so SwiftUI's `Text` opens it on click.
    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        for link in links(in: text) {
            guard let lower = AttributedString.Index(link.range.lowerBound, within: result),
                  let upper = AttributedString.Index(link.range.upperBound, within: result) else { continue }
            result[lower..<upper].link = link.url
            result[lower..<upper].swiftUI.underlineStyle = Text.LineStyle(pattern: .solid)
        }
        return result
    }
}
