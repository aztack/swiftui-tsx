import AppKit
import Foundation
import SwiftUI

/// Inline formatting traits supported by the lightweight rich-text editor and clipboard pipeline.
public struct TSXRichTextStyle: Equatable, Sendable {
    public var bold: Bool
    public var italic: Bool
    public var underline: Bool
    public var strikethrough: Bool
    public var link: String?

    public init(
        bold: Bool = false,
        italic: Bool = false,
        underline: Bool = false,
        strikethrough: Bool = false,
        link: String? = nil
    ) {
        self.bold = bold
        self.italic = italic
        self.underline = underline
        self.strikethrough = strikethrough
        self.link = link
    }

    public var isPlain: Bool {
        !bold && !italic && !underline && !strikethrough && (link?.isEmpty ?? true)
    }
}

/// Coalesced text run paired with its inline formatting traits.
public struct TSXRichTextRun: Equatable, Sendable {
    public var text: String
    public var style: TSXRichTextStyle

    public init(text: String, style: TSXRichTextStyle = TSXRichTextStyle()) {
        self.text = text
        self.style = style
    }
}

/// Pure-Swift codec converting between NSAttributedString, clean semantic HTML, RTF, and SwiftUI AttributedString.
/// Avoids AppKit's WebCore-backed HTML importer/exporter so conversions stay sub-millisecond and emit clean,
/// theme-agnostic semantic tags (strong/em/u/s/a/br) for Feishu Docs, Notion, Google Docs, and Apple Notes.
public enum TSXRichTextCodec {

    // MARK: - Link Normalization

    public static func normalizedLinkURLString(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") {
            return URL(string: trimmed) != nil ? trimmed : nil
        }
        if lower.contains("://") {
            return nil
        }
        if trimmed.contains("@"), !trimmed.contains(" "), !trimmed.contains("/") {
            let mailto = "mailto:\(trimmed)"
            return URL(string: mailto) != nil ? mailto : nil
        }
        let candidate = "https://\(trimmed)"
        return URL(string: candidate) != nil ? candidate : nil
    }

    // MARK: - NSAttributedString -> Runs / Clean Semantic HTML

    public static func runs(from attributedString: NSAttributedString) -> [TSXRichTextRun] {
        let fullLength = attributedString.length
        guard fullLength > 0 else { return [] }
        let nsStr = attributedString.string as NSString
        var result: [TSXRichTextRun] = []

        attributedString.enumerateAttributes(
            in: NSRange(location: 0, length: fullLength),
            options: []
        ) { attrs, range, _ in
            guard range.length > 0 else { return }
            let slice = nsStr.substring(with: range)
            let style = styleFromAttributes(attrs)
            appendRun(text: slice, style: style, into: &result)
        }
        return result
    }

    public static func styleFromAttributes(_ attrs: [NSAttributedString.Key: Any]) -> TSXRichTextStyle {
        let traits = (attrs[.font] as? NSFont)?.fontDescriptor.symbolicTraits ?? []
        let underline = ((attrs[.underlineStyle] as? Int) ?? 0) != 0
        let strikethrough = ((attrs[.strikethroughStyle] as? Int) ?? 0) != 0
        let rawLink: String? = {
            if let url = attrs[.link] as? URL { return url.absoluteString }
            if let str = attrs[.link] as? String { return str }
            return nil
        }()
        return TSXRichTextStyle(
            bold: traits.contains(.bold),
            italic: traits.contains(.italic),
            underline: underline,
            strikethrough: strikethrough,
            link: normalizedLinkURLString(rawLink)
        )
    }

    /// Encodes an attributed string into plain text and optional semantic HTML (nil when no formatting is present).
    public static func encode(_ attributedString: NSAttributedString) -> (plainText: String, html: String?) {
        let plain = attributedString.string
        let extracted = runs(from: attributedString)
        guard extracted.contains(where: { !$0.style.isPlain }) else {
            return (plain, nil)
        }
        return (plain, renderHTML(from: extracted))
    }

    public static func renderHTML(from runs: [TSXRichTextRun]) -> String {
        var out = ""
        out.reserveCapacity(runs.reduce(0) { $0 + $1.text.count + 16 })
        for run in runs where !run.text.isEmpty {
            var segment = escapeHTML(run.text)
                .replacingOccurrences(of: "\r\n", with: "<br>")
                .replacingOccurrences(of: "\n", with: "<br>")
                .replacingOccurrences(of: "\r", with: "<br>")
            if run.style.strikethrough { segment = "<s>\(segment)</s>" }
            if run.style.underline { segment = "<u>\(segment)</u>" }
            if run.style.italic { segment = "<em>\(segment)</em>" }
            if run.style.bold { segment = "<strong>\(segment)</strong>" }
            if let href = normalizedLinkURLString(run.style.link) {
                segment = "<a href=\"\(escapeHTMLAttribute(href))\">\(segment)</a>"
            }
            out.append(segment)
        }
        return out
    }

    /// Wraps a semantic HTML fragment into a UTF-8 clipboard HTML document compatible with Chromium, Electron
    /// (Feishu Docs, Notion, Slack), WebKit, and native macOS apps.
    public static func clipboardHTMLDocument(fromFragment fragment: String) -> String {
        "<!DOCTYPE html><html><head><meta charset=\"utf-8\"></head><body><!--StartFragment-->\(fragment)<!--EndFragment--></body></html>"
    }

    // MARK: - HTML -> Runs

    public static func parseHTML(_ html: String) -> [TSXRichTextRun] {
        guard !html.isEmpty else { return [] }

        var runs: [TSXRichTextRun] = []
        var stack: [(tag: String, style: TSXRichTextStyle)] = [("", TSXRichTextStyle())]
        var skipUntilTag: String? = nil

        let chars = Array(html)
        let count = chars.count
        var i = 0

        func currentStyle() -> TSXRichTextStyle {
            stack.last?.style ?? TSXRichTextStyle()
        }

        func appendNewlineIfNeeded() {
            guard !runs.isEmpty else { return }
            if runs.last?.text.hasSuffix("\n") == true { return }
            appendRun(text: "\n", style: TSXRichTextStyle(), into: &runs)
        }

        while i < count {
            if chars[i] == "<" {
                // HTML comment <!-- ... -->
                if i + 3 < count, chars[i + 1] == "!", chars[i + 2] == "-", chars[i + 3] == "-" {
                    i += 4
                    while i + 2 < count {
                        if chars[i] == "-" && chars[i + 1] == "-" && chars[i + 2] == ">" {
                            i += 3
                            break
                        }
                        i += 1
                    }
                    continue
                }

                // Locate tag end '>' while respecting quoted attributes
                var j = i + 1
                var quote: Character? = nil
                while j < count {
                    let c = chars[j]
                    if let q = quote {
                        if c == q { quote = nil }
                    } else if c == "\"" || c == "'" {
                        quote = c
                    } else if c == ">" {
                        break
                    }
                    j += 1
                }

                if j >= count {
                    if skipUntilTag == nil {
                        appendRun(text: String(chars[i..<count]), style: currentStyle(), into: &runs)
                    }
                    break
                }

                let rawTag = String(chars[(i + 1)..<j]).trimmingCharacters(in: .whitespacesAndNewlines)
                i = j + 1
                if rawTag.isEmpty || rawTag.hasPrefix("!") || rawTag.hasPrefix("?") {
                    continue
                }

                let isClosing = rawTag.hasPrefix("/")
                let isSelfClosing = rawTag.hasSuffix("/")
                let body = rawTag
                    .dropFirst(isClosing ? 1 : 0)
                    .dropLast(isSelfClosing && !isClosing ? 1 : 0)
                let (tagName, attrText) = splitTagNameAndAttributes(String(body))

                if let skipping = skipUntilTag {
                    if isClosing && tagName == skipping {
                        skipUntilTag = nil
                    }
                    continue
                }

                if !isClosing && (tagName == "style" || tagName == "script" || tagName == "head" || tagName == "title") {
                    if !isSelfClosing {
                        skipUntilTag = tagName
                    }
                    continue
                }

                if tagName == "br" {
                    appendRun(text: "\n", style: currentStyle(), into: &runs)
                    continue
                }

                let isBlockTag = Self.blockTags.contains(tagName)

                if isClosing {
                    if isBlockTag {
                        appendNewlineIfNeeded()
                    }
                    if let idx = stack.lastIndex(where: { $0.tag == tagName }), idx > 0 {
                        stack.removeSubrange(idx...)
                    }
                } else {
                    if isBlockTag && !runs.isEmpty {
                        appendNewlineIfNeeded()
                    }
                    if !isSelfClosing {
                        var nextStyle = currentStyle()
                        applyTagStyle(tagName: tagName, attrText: attrText, to: &nextStyle)
                        stack.append((tag: tagName, style: nextStyle))
                    }
                }
            } else {
                var j = i
                while j < count && chars[j] != "<" {
                    j += 1
                }
                if skipUntilTag == nil {
                    let rawText = String(chars[i..<j])
                    let decoded = decodeHTMLEntities(rawText)
                    if !decoded.isEmpty {
                        appendRun(text: decoded, style: currentStyle(), into: &runs)
                    }
                }
                i = j
            }
        }

        // Trim trailing synthetic newline emitted by closing block tags
        let lowerHTML = html.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let endsWithExplicitBreak = lowerHTML.hasSuffix("<br>") || lowerHTML.hasSuffix("<br/>") || lowerHTML.hasSuffix("<br />")
        if !endsWithExplicitBreak {
            while let last = runs.last, last.text == "\n", last.style.isPlain {
                runs.removeLast()
            }
            if var last = runs.last, last.text.hasSuffix("\n"), last.style.isPlain {
                while last.text.hasSuffix("\n") {
                    last.text.removeLast()
                }
                if last.text.isEmpty {
                    runs.removeLast()
                } else {
                    runs[runs.count - 1] = last
                }
            }
        }
        return runs
    }

    // MARK: - Runs / HTML -> NSAttributedString / RTF / SwiftUI AttributedString

    public static func font(size: CGFloat, bold: Bool, italic: Bool) -> NSFont {
        var font = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        if italic {
            font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        }
        return font
    }

    public static func attributes(
        for style: TSXRichTextStyle,
        fontSize: CGFloat = 13.5,
        textColor: NSColor? = .labelColor
    ) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font(size: fontSize, bold: style.bold, italic: style.italic)
        ]
        if let textColor {
            attrs[.foregroundColor] = textColor
        }
        if style.underline {
            attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        if style.strikethrough {
            attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if let href = normalizedLinkURLString(style.link), let url = URL(string: href) {
            attrs[.link] = url
        }
        return attrs
    }

    public static func attributedString(
        fromRuns runs: [TSXRichTextRun],
        fontSize: CGFloat = 13.5,
        textColor: NSColor? = .labelColor
    ) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for run in runs where !run.text.isEmpty {
            out.append(NSAttributedString(
                string: run.text,
                attributes: attributes(for: run.style, fontSize: fontSize, textColor: textColor)
            ))
        }
        return out
    }

    public static func attributedString(
        fromHTML html: String,
        fontSize: CGFloat = 13.5,
        textColor: NSColor? = .labelColor
    ) -> NSAttributedString {
        attributedString(fromRuns: parseHTML(html), fontSize: fontSize, textColor: textColor)
    }

    /// Re-normalizes an arbitrary pasted NSAttributedString onto the editor's native font/color while
    /// preserving supported inline formatting (bold, italic, underline, strikethrough, link).
    public static func sanitizeAttributedString(
        _ source: NSAttributedString,
        fontSize: CGFloat = 13.5,
        textColor: NSColor? = .labelColor
    ) -> NSAttributedString {
        attributedString(fromRuns: runs(from: source), fontSize: fontSize, textColor: textColor)
    }

    public static func rtfData(fromHTML html: String, fontSize: CGFloat = 14) -> Data? {
        let attr = attributedString(fromHTML: html, fontSize: fontSize, textColor: nil)
        guard attr.length > 0 else { return nil }
        return try? attr.data(
            from: NSRange(location: 0, length: attr.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
    }

    public static func swiftUIAttributedString(fromHTML html: String, fontSize: CGFloat = 13.5) -> AttributedString {
        let parsed = parseHTML(html)
        var result = AttributedString()
        for run in parsed where !run.text.isEmpty {
            var part = AttributedString(run.text)
            var baseFont = Font.system(size: fontSize, weight: run.style.bold ? .bold : .regular)
            if run.style.italic {
                baseFont = baseFont.italic()
            }
            part.font = baseFont
            if run.style.underline {
                part.underlineStyle = .single
            }
            if run.style.strikethrough {
                part.strikethroughStyle = .single
            }
            if let href = normalizedLinkURLString(run.style.link), let url = URL(string: href) {
                part.link = url
            }
            result.append(part)
        }
        return result
    }

    // MARK: - Internal Helpers

    private static let blockTags: Set<String> = [
        "p", "div", "li", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "tr", "pre"
    ]

    private static func appendRun(text: String, style: TSXRichTextStyle, into runs: inout [TSXRichTextRun]) {
        guard !text.isEmpty else { return }
        if let lastIdx = runs.indices.last, runs[lastIdx].style == style {
            runs[lastIdx].text.append(text)
        } else {
            runs.append(TSXRichTextRun(text: text, style: style))
        }
    }

    private static func splitTagNameAndAttributes(_ body: String) -> (String, String) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let wsIdx = trimmed.firstIndex(where: { $0.isWhitespace }) else {
            return (trimmed.lowercased(), "")
        }
        let name = String(trimmed[..<wsIdx]).lowercased()
        let attrs = String(trimmed[wsIdx...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (name, attrs)
    }

    private static func applyTagStyle(tagName: String, attrText: String, to style: inout TSXRichTextStyle) {
        switch tagName {
        case "b", "strong":
            style.bold = true
        case "i", "em":
            style.italic = true
        case "u", "ins":
            style.underline = true
        case "s", "del", "strike":
            style.strikethrough = true
        case "a":
            if let href = extractAttribute("href", from: attrText),
               let normalized = normalizedLinkURLString(decodeHTMLEntities(href)) {
                style.link = normalized
            }
        default:
            break
        }

        if let css = extractAttribute("style", from: attrText), !css.isEmpty {
            applyInlineCSS(css, to: &style)
        }
    }

    private static func applyInlineCSS(_ css: String, to style: inout TSXRichTextStyle) {
        for decl in css.split(separator: ";") {
            let parts = decl.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let prop = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let val = parts[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch prop {
            case "font-weight":
                if val.contains("bold") {
                    style.bold = true
                } else if let num = Int(val), num >= 600 {
                    style.bold = true
                } else if val == "normal" || val == "400" {
                    style.bold = false
                }
            case "font-style":
                if val.contains("italic") || val.contains("oblique") {
                    style.italic = true
                } else if val == "normal" {
                    style.italic = false
                }
            case "text-decoration", "text-decoration-line":
                if val.contains("underline") { style.underline = true }
                if val.contains("line-through") { style.strikethrough = true }
                if val == "none" {
                    style.underline = false
                    style.strikethrough = false
                }
            default:
                break
            }
        }
    }

    private static func extractAttribute(_ name: String, from attrText: String) -> String? {
        guard !attrText.isEmpty else { return nil }
        let target = name.lowercased()
        let chars = Array(attrText)
        let n = chars.count
        var i = 0

        while i < n {
            while i < n && chars[i].isWhitespace { i += 1 }
            let nameStart = i
            while i < n && !chars[i].isWhitespace && chars[i] != "=" { i += 1 }
            let key = String(chars[nameStart..<i]).lowercased()
            while i < n && chars[i].isWhitespace { i += 1 }
            guard i < n, chars[i] == "=" else { continue }
            i += 1
            while i < n && chars[i].isWhitespace { i += 1 }
            guard i < n else { break }

            let value: String
            if chars[i] == "\"" || chars[i] == "'" {
                let q = chars[i]
                i += 1
                let valStart = i
                while i < n && chars[i] != q { i += 1 }
                value = String(chars[valStart..<i])
                if i < n { i += 1 }
            } else {
                let valStart = i
                while i < n && !chars[i].isWhitespace { i += 1 }
                value = String(chars[valStart..<i])
            }
            if key == target {
                return value
            }
        }
        return nil
    }

    private static func escapeHTML(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "&": out.append("&amp;")
            case "<": out.append("&lt;")
            case ">": out.append("&gt;")
            default: out.append(ch)
            }
        }
        return out
    }

    private static func escapeHTMLAttribute(_ text: String) -> String {
        escapeHTML(text).replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        out.reserveCapacity(text.count)
        var i = text.startIndex
        while i < text.endIndex {
            if text[i] == "&", let semi = text[i...].firstIndex(of: ";") {
                let entity = String(text[text.index(after: i)..<semi])
                if let decoded = decodeSingleEntity(entity) {
                    out.append(decoded)
                    i = text.index(after: semi)
                    continue
                }
            }
            out.append(text[i])
            i = text.index(after: i)
        }
        return out
    }

    private static func decodeSingleEntity(_ entity: String) -> String? {
        switch entity {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return " "
        default:
            if entity.hasPrefix("#x") || entity.hasPrefix("#X"),
               let cp = UInt32(entity.dropFirst(2), radix: 16),
               let scalar = UnicodeScalar(cp) {
                return String(scalar)
            }
            if entity.hasPrefix("#"),
               let cp = UInt32(entity.dropFirst(1), radix: 10),
               let scalar = UnicodeScalar(cp) {
                return String(scalar)
            }
            return nil
        }
    }
}
