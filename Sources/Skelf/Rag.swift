// How text is set: where its lines end, and which dashes it has.
//
// The system fills every line as far as it goes, so the right edge comes out as it happens to and a
// text can end in one word on a line of its own. Here a text of a few lines gets lines of about the
// same length, and a longer one the width close to its full width that gives the calmest edge. The
// words are never changed for it: a paragraph is only set a little narrower than its column.

import AppKit
import SwiftUI

enum Rag {
    /// The width to set a paragraph in, at most `full`, with no more lines than it has at `full`.
    static func width(of text: NSAttributedString, in full: CGFloat) -> CGFloat {
        guard full > 60, text.length > 0 else { return full }
        let measure = Measure(text)
        let count = measure.lines(full).count
        guard count > 1 else { return full }
        // Two or three lines may go as narrow as they like. A longer paragraph stays near its column.
        let least = full * (count < 4 ? 0.5 : count < 6 ? 0.74 : 0.84)
        var best = full, lowest = CGFloat.infinity
        let steps = count < 6 ? 20 : 10
        for step in 0...steps {
            let width = full - (full - least) * CGFloat(step) / CGFloat(steps)
            let lines = measure.lines(width)
            guard lines.count == count, let last = lines.last, let longest = lines.max() else { break }
            let uneven = lines.dropLast().reduce(0) { $0 + pow((longest - $1) / full, 2) } / CGFloat(count - 1)
            let short = pow(max(0, (count < 4 ? 0.85 : count < 6 ? 0.7 : 0.4) - last / longest), 2)
            let narrow = pow((full - width) / full, 2) * 0.1
            let cost = uneven * 4 + short + narrow
            if cost < lowest { (best, lowest) = (width, cost) }
        }
        return best
    }

    /// The lines a paragraph gets in a column of `full`, for a text that's drawn word by word.
    static func lines(of text: NSAttributedString, in full: CGFloat) -> [String] {
        Measure(text).breaks(width(of: text, in: full)).map { text.attributedSubstring(from: $0).string.trimmingCharacters(in: .whitespaces) }
    }

    /// Sets every paragraph of a text in its own best width, in a column of `full`.
    static func set(_ text: NSMutableAttributedString, in full: CGFloat) {
        let all = text.string as NSString
        var at = 0
        text.beginEditing()
        while at < all.length {
            let range = all.paragraphRange(for: NSRange(location: at, length: 0))
            at = NSMaxRange(range)
            guard range.length > 24, text.attribute(.asWritten, at: range.location, effectiveRange: nil) == nil else { continue }
            let old = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle ?? .default
            guard let style = old.mutableCopy() as? NSMutableParagraphStyle else { continue }
            let column = full - style.headIndent
            var mark = NSRange(location: range.location, length: 0)     // stands outside of the column
            if text.attribute(.listMark, at: range.location, effectiveRange: &mark) == nil { mark.length = 0 }
            let words = NSRange(location: range.location + mark.length, length: range.length - mark.length)
            let best = width(of: text.attributedSubstring(from: words), in: column)
            style.tailIndent = best < column ? (style.headIndent + best + 1).rounded(.up) : 0
            if style.tailIndent != old.tailIndent { text.addAttribute(.paragraphStyle, value: style, range: range) }
        }
        text.endEditing()
    }

    /// A paragraph, ready to be broken into lines at any width.
    private struct Measure {
        let typesetter: CTTypesetter
        let line: CTLine
        let text: NSString

        init(_ paragraph: NSAttributedString) {
            typesetter = CTTypesetterCreateWithAttributedString(paragraph)
            line = CTLineCreateWithAttributedString(paragraph)
            text = paragraph.string as NSString
        }
        func breaks(_ width: CGFloat) -> [NSRange] {
            var lines: [NSRange] = [], start = 0
            while start < text.length {
                lines.append(NSRange(location: start, length: max(1, CTTypesetterSuggestLineBreak(typesetter, start, width))))
                start = NSMaxRange(lines[lines.count - 1])
            }
            return lines
        }
        /// How long each line comes out, without the space it ends in.
        func lines(_ width: CGFloat) -> [CGFloat] {
            breaks(width).map { range in
                var end = NSMaxRange(range)
                while end > range.location, CharacterSet.whitespacesAndNewlines.contains(Unicode.Scalar(text.character(at: end - 1)) ?? "x") { end -= 1 }
                return CTLineGetOffsetForStringIndex(line, end, nil) - CTLineGetOffsetForStringIndex(line, range.location, nil)
            }
        }
    }
}

extension NSAttributedString.Key {
    /// On text whose lines stay as they were written, such as code.
    static let asWritten = NSAttributedString.Key("SkelfAsWritten")
    /// On the dot or the number in front of a list's item.
    static let listMark = NSAttributedString.Key("SkelfListMark")
}

/// A page of text, each paragraph in its own best width.
final class RagTextView: NSTextView {
    private var fitted: CGFloat = 0
    func show(_ text: NSAttributedString) {
        textStorage?.setAttributedString(text)
        set()
    }
    override func setFrameSize(_ size: NSSize) {
        let wasAtTop = (enclosingScrollView?.contentView.bounds.minY ?? 0) <= 0
        super.setFrameSize(size)
        if size.width != fitted, !inLiveResize { set() }
        if wasAtTop { scroll(.zero) }                               // or it'd hold on to a line further down
    }
    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        if frame.width != fitted { set() }
    }
    private func set() {
        fitted = frame.width
        guard let textStorage, let textContainer else { return }
        Rag.set(textStorage, in: fitted - textContainerInset.width * 2 - textContainer.lineFragmentPadding * 2)
    }
}

extension NSMutableAttributedString {
    /// Straight quotes as the ones a typeface has for before and after, outside of code.
    func setQuotes() {
        for (at, one) in string.utf16.enumerated() where one == 0x22 || one == 0x27 {
            guard attribute(.backgroundColor, at: at, effectiveRange: nil) == nil else { continue }
            let before = at == 0 ? nil : Character((string as NSString).substring(with: NSRange(location: at - 1, length: 1)))
            let opens = before.map { $0.isWhitespace || "([{/\u{201c}\u{2018}".contains($0) } ?? true
            let quote = one == 0x22 ? (opens ? "\u{201c}" : "\u{201d}") : (opens ? "\u{2018}" : "\u{2019}")
            replaceCharacters(in: NSRange(location: at, length: 1), with: quote)
        }
    }
}

extension String {
    var withQuotes: String {
        let text = NSMutableAttributedString(string: self)
        text.setQuotes()
        return text.string
    }

    /// Skelf writes no em dashes, and shows other people's texts without them too: a dash becomes a
    /// colon, or a comma where a colon wouldn't read.
    var withoutDashes: String {
        guard contains("—") || contains(" – ") else { return self }
        var out = ""
        let text = replacingOccurrences(of: " – ", with: " — ")
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            let sentence = sentence ?? "", end = sentence.reversed().prefix { $0.isWhitespace }.reversed()
            out += Self.withoutDashes(in: String(sentence.dropLast(end.count))) + String(end)
        }
        return out
    }
    private static func withoutDashes(in sentence: String) -> String {
        let parts = sentence.split(separator: #/\s*—\s*/#, omittingEmptySubsequences: true)
        guard parts.count > 1 else { return sentence.replacingOccurrences(of: "—", with: "") }
        let first = parts[1].prefix { $0.isLetter }.lowercased()
        // A pair stands around an aside, or opens a list and closes it.
        let colon = (parts.count == 2 || parts[1].contains(",")) && !sentence.contains(":") && !joining.contains(first)
        return parts[0] + (colon ? ": " : ", ") + parts.dropFirst().joined(separator: ", ")
    }
    private static let joining: Set = ["and", "but", "or", "so", "not", "no", "then", "which", "who", "where", "when", "while", "with",
                                       "without", "for", "from", "to", "in", "on", "as", "at", "by", "if", "even", "plus", "including",
                                       "especially", "such", "like", "never", "always", "best", "only", "just", "than", "because", "rather"]

    /// Keeps the last two words of each sentence's line together, for text the system sets, such as an
    /// alert's. A command or a path on a line of its own stays as it is: it may be copied.
    var withoutOrphans: String {
        components(separatedBy: "\n").map { line in
            guard line.count > 40, let end = line.last, ".?!:".contains(end), let space = line.lastIndex(of: " ") else { return line }
            return line.replacingCharacters(in: space...space, with: "\u{a0}")
        }.joined(separator: "\n")
    }
}
