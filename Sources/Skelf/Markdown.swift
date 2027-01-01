// Fonts, SKILL.md frontmatter parsing, GitHub-style markdown rendering, and the sidebar meta card.

import AppKit
import SwiftUI
import Observation
import QuartzCore
import CoreServices
import ServiceManagement
import Carbon.HIToolbox

func skelfFont(_ style: NSFont.TextStyle, _ weight: NSFont.Weight = .medium) -> NSFont {
    .skelf(NSFont.preferredFont(forTextStyle: style).pointSize, weight)
}
func skelfMono(_ style: NSFont.TextStyle, _ weight: NSFont.Weight = .medium) -> NSFont {
    NSFont.monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: style).pointSize, weight: weight)
}

// MARK: - Detail screen

// Strip a SKILL.md's YAML-ish frontmatter, returning just the markdown body.
func splitFrontmatter(_ text: String) -> String {
    let lines = text.components(separatedBy: "\n")
    guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return text }
    var i = 1
    while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces) != "---" {
        i += 1
    }
    return i + 1 < lines.count ? lines[(i + 1)...].joined(separator: "\n") : ""
}

/// A SKILL.md without the heading it opens with: the page has the skill's name already.
func withoutTitle(_ body: String) -> String {
    guard body.hasPrefix("# ") else { return body }
    return body.drop { !$0.isNewline }.trimmingCharacters(in: .whitespacesAndNewlines)
}

// --- a small GitHub-flavoured markdown → NSAttributedString renderer (inline:
// bold/italic/code/links; block: headings, lists, code fences, blockquotes) ---


private func mdInline(_ s: String, base: NSFont, color: NSColor) -> NSAttributedString {
    let out = NSMutableAttributedString()
    let chars = Array(s)
    var i = 0
    func emit(_ str: String, _ font: NSFont, _ col: NSColor, link: String? = nil, code: Bool = false, slanted: Bool = false) {
        var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: col]
        if let link = link, let u = URL(string: link) {
            a[.link] = u; a[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        if code { a[.backgroundColor] = Theme.raised }
        if slanted { a[.obliqueness] = 0.18 }             // the typeface has no italic
        out.append(NSAttributedString(string: str, attributes: a))
    }
    while i < chars.count {
        let c = chars[i]
        if c == "`" {
            var j = i + 1, buf = ""
            while j < chars.count, chars[j] != "`" { buf.append(chars[j]); j += 1 }
            if j < chars.count {
                emit(buf, .monospacedSystemFont(ofSize: base.pointSize - 0.5, weight: .regular), color, code: true)
                i = j + 1; continue
            }
        }
        if c == "*" || c == "_" {
            let isDouble = (i + 1 < chars.count && chars[i + 1] == c)
            let marker = isDouble ? String([c, c]) : String(c)
            let rest = String(chars[(i + marker.count)...])
            if let r = rest.range(of: marker) {
                let inner = String(rest[..<r.lowerBound])
                if !inner.isEmpty {
                    emit(inner, isDouble ? .skelf(base.pointSize, .bold) : base, color, slanted: !isDouble)
                    i += marker.count + inner.count + marker.count; continue
                }
            }
        }
        if c == "[" {
            let rest = String(chars[i...])
            if let m = rest.range(of: #"^\[([^\]]+)\]\(([^)\s]+)[^)]*\)"#, options: .regularExpression) {
                let matched = String(rest[m])
                if let tr = matched.range(of: #"\[([^\]]+)\]"#, options: .regularExpression),
                   let ur = matched.range(of: #"\(([^)\s]+)"#, options: .regularExpression) {
                    let text = matched[tr].dropFirst().dropLast()
                    let url = matched[ur].dropFirst()
                    let isCode = text.hasPrefix("`") && text.hasSuffix("`") && text.count > 2
                    let font = isCode ? NSFont.monospacedSystemFont(ofSize: base.pointSize - 0.5, weight: .regular) : base
                    emit(isCode ? String(text.dropFirst().dropLast()) : String(text), font, .linkColor, link: String(url), code: isCode)
                    i += matched.count; continue
                }
            }
        }
        emit(String(c), base, color)
        i += 1
    }
    out.setQuotes()
    return out
}

func renderGitHubMarkdown(_ md: String) -> NSAttributedString {
    let out = NSMutableAttributedString()
    let body = Theme.ink
    let size: CGFloat = 13.5
    func para(_ spacing: CGFloat, before: CGFloat = 0, lead: CGFloat = 0, ls: CGFloat = 4) -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.paragraphSpacing = spacing; p.paragraphSpacingBefore = before
        p.firstLineHeadIndent = lead; p.headIndent = lead; p.lineSpacing = ls
        return p
    }
    func line(_ attr: NSAttributedString, _ style: NSParagraphStyle) {
        let m = NSMutableAttributedString(attributedString: attr)
        m.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: m.length))
        out.append(m); out.append(NSAttributedString(string: "\n"))
    }
    /// A list's item: its lines start where its words do, under each other.
    func item(_ mark: String, _ font: NSFont, _ words: NSAttributedString, lead: CGFloat) {
        let row = NSMutableAttributedString(string: mark, attributes: [.font: font, .foregroundColor: Theme.quiet, .listMark: true])
        let style = para(4, lead: lead)
        style.headIndent = lead + row.size().width
        row.append(words)
        line(row, style)
    }
    let lines = md.components(separatedBy: "\n")
    var i = 0
    while i < lines.count {
        let t = lines[i].trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("```") {
            var code = ""; i += 1
            while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") { code += lines[i] + "\n"; i += 1 }
            i += 1
            let style = para(0)
            style.textBlocks = [CodePane()]
            let m = NSMutableAttributedString(string: code.hasSuffix("\n") ? code : code + "\n",
                attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                             .foregroundColor: Theme.ink, .asWritten: true, .paragraphStyle: style])
            out.append(m); continue
        }
        if t.isEmpty { out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.skelf(5)])); i += 1; continue }
        if t == "---" || t == "***" || t == "___" {
            line(NSAttributedString(string: " ", attributes: [.font: NSFont.skelf(4)]), para(8, before: 6)); i += 1; continue
        }
        if t.hasPrefix("#### ") { line(mdInline(String(t.dropFirst(5)), base: .skelf(13.5, .semibold), color: body), para(6, before: 12)); i += 1; continue }
        if t.hasPrefix("### ") { line(mdInline(String(t.dropFirst(4)), base: .skelf(15, .semibold), color: body), para(6, before: 14)); i += 1; continue }
        if t.hasPrefix("## ") { line(mdInline(String(t.dropFirst(3)), base: .skelf(18, .bold), color: body), para(8, before: 18)); i += 1; continue }
        if t.hasPrefix("# ") { line(mdInline(String(t.dropFirst(2)), base: .skelf(22, .bold), color: body), para(8, before: 18)); i += 1; continue }
        if t.hasPrefix("> ") || t == ">" {
            line(mdInline(String(t.dropFirst(t.hasPrefix("> ") ? 2 : 1)), base: .skelf(size), color: Theme.quiet), para(6, lead: 14)); i += 1; continue
        }
        if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("+ ") {
            item("•  ", .skelf(size), mdInline(String(t.dropFirst(2)), base: .skelf(size), color: body), lead: 16); i += 1; continue
        }
        if let m = t.range(of: #"^\d+\.\s"#, options: .regularExpression) {
            item(String(t[m]), .skelf(size, .medium), mdInline(String(t[m.upperBound...]), base: .skelf(size), color: body), lead: 18); i += 1; continue
        }
        line(mdInline(t, base: .skelf(size), color: body), para(9, ls: 4.5)); i += 1
    }
    return out
}

// MARK: - Detail screen (two-column: GitHub-style SKILL.md + sticky sidebar, avatar header)

/// The pane behind a block of code: one shape for all of its lines.
private final class CodePane: NSTextBlock {
    override init() {
        super.init()
        setValue(100, type: .percentageValueType, for: .width)
        setWidth(14, type: .absoluteValueType, for: .padding)
        setWidth(6, type: .absoluteValueType, for: .margin, edge: .minY)
        setWidth(14, type: .absoluteValueType, for: .margin, edge: .maxY)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func drawBackground(withFrame frame: NSRect, in view: NSView?, characterRange: NSRange, layoutManager: NSLayoutManager) {
        Theme.card.setFill()
        NSBezierPath(roundedRect: frame, xRadius: 10, yRadius: 10).fill()
    }
}

/// Puts the ground of code in a line of text in a rounded shape as high as its letters, without the
/// space that is there between the lines.
final class CodeLayout: NSLayoutManager {
    override func fillBackgroundRectArray(_ rects: UnsafePointer<NSRect>, count: Int, forCharacterRange range: NSRange, color: NSColor) {
        let style = textStorage?.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
        let between = style?.lineSpacing ?? 0
        let origin = firstTextView?.textContainerOrigin ?? .zero
        color.setFill()
        for rect in UnsafeBufferPointer(start: rects, count: count) {
            // Where a line breaks inside of it, AppKit means the whole line, its empty end included.
            let inside = NSPoint(x: rect.midX - origin.x, y: rect.midY - origin.y)
            let line = textContainers.first.map { lineFragmentUsedRect(forGlyphAt: glyphIndex(for: inside, in: $0), effectiveRange: nil) } ?? rect
            let pad = textContainers.first?.lineFragmentPadding ?? 0
            let left = max(rect.minX, line.minX + origin.x + pad), right = min(rect.maxX, line.maxX + origin.x - pad)
            guard right > left else { continue }
            let box = NSRect(x: left - 1, y: rect.minY - 1, width: right - left + 2, height: rect.height - between + 2)
            NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        }
    }
}
