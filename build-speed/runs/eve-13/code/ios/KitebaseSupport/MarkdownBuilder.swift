import SwiftUI

struct RenderedMarkdown {
    let attributed: AttributedString
    let plainText: String
}

enum MarkdownBuilder {
    static func render(_ raw: String) -> RenderedMarkdown {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result = AttributedString()
        var plainParts: [String] = []
        var i = 0

        func appendBlock(_ attr: AttributedString, _ plain: String, spacing: String = "\n\n") {
            if !result.characters.isEmpty {
                result.append(AttributedString(spacing))
                plainParts.append(spacing)
            }
            result.append(attr)
            plainParts.append(plain)
        }

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Markdown table -> render each data row neatly as a bulleted line
            if trimmed.contains("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                let headers = parseTableCells(trimmed)
                i += 2
                var rowAttrs: [AttributedString] = []
                var rowPlains: [String] = []
                while i < lines.count {
                    let rowTrim = lines[i].trimmingCharacters(in: .whitespaces)
                    if rowTrim.isEmpty || !rowTrim.contains("|") { break }
                    let cells = parseTableCells(rowTrim)
                    var parts: [String] = []
                    for (idx, cell) in cells.enumerated() {
                        if idx == 0 {
                            parts.append("**\(cell)**")
                        } else if idx < headers.count, !headers[idx].isEmpty {
                            parts.append("\(headers[idx]): \(cell)")
                        } else {
                            parts.append(cell)
                        }
                    }
                    let lineMd = "• " + parts.joined(separator: " · ")
                    let (a, p) = renderInline(lineMd)
                    rowAttrs.append(a)
                    rowPlains.append(p)
                    i += 1
                }
                if !rowAttrs.isEmpty {
                    let combined = joinAttributed(rowAttrs, separator: "\n")
                    appendBlock(combined, rowPlains.joined(separator: "\n"))
                }
                continue
            }

            // Heading
            if let headingText = stripHeadingPrefix(trimmed) {
                var (a, p) = renderInline(headingText)
                a.font = .system(size: 14.5, weight: .semibold)
                appendBlock(a, p)
                i += 1
                continue
            }

            // Unordered list
            if let firstItem = stripBulletPrefix(trimmed) {
                var itemAttrs: [AttributedString] = []
                var itemPlains: [String] = []
                let (a0, p0) = renderInline(firstItem)
                itemAttrs.append(prefixAttributed("•  ", to: a0))
                itemPlains.append("• " + p0)
                i += 1
                while i < lines.count {
                    let nextTrim = lines[i].trimmingCharacters(in: .whitespaces)
                    guard let item = stripBulletPrefix(nextTrim) else { break }
                    let (a, p) = renderInline(item)
                    itemAttrs.append(prefixAttributed("•  ", to: a))
                    itemPlains.append("• " + p)
                    i += 1
                }
                appendBlock(joinAttributed(itemAttrs, separator: "\n"), itemPlains.joined(separator: "\n"))
                continue
            }

            // Ordered list
            if let (num, firstItem) = stripOrderedPrefix(trimmed) {
                var itemAttrs: [AttributedString] = []
                var itemPlains: [String] = []
                let (a0, p0) = renderInline(firstItem)
                itemAttrs.append(prefixAttributed("\(num). ", to: a0))
                itemPlains.append("\(num). " + p0)
                i += 1
                while i < lines.count {
                    let nextTrim = lines[i].trimmingCharacters(in: .whitespaces)
                    guard let (n, item) = stripOrderedPrefix(nextTrim) else { break }
                    let (a, p) = renderInline(item)
                    itemAttrs.append(prefixAttributed("\(n). ", to: a))
                    itemPlains.append("\(n). " + p)
                    i += 1
                }
                appendBlock(joinAttributed(itemAttrs, separator: "\n"), itemPlains.joined(separator: "\n"))
                continue
            }

            // Paragraph
            var paraLines: [String] = []
            while i < lines.count {
                let t = lines[i].trimmingCharacters(in: .whitespaces)
                if t.isEmpty
                    || stripHeadingPrefix(t) != nil
                    || stripBulletPrefix(t) != nil
                    || stripOrderedPrefix(t) != nil
                    || (t.contains("|") && i + 1 < lines.count && isTableSeparator(lines[i + 1]))
                {
                    break
                }
                paraLines.append(t)
                i += 1
            }
            let joined = paraLines.joined(separator: " ")
            let (a, p) = renderInline(joined)
            appendBlock(a, p)
        }

        return RenderedMarkdown(attributed: result, plainText: plainParts.joined())
    }

    private static let inlineRegex: NSRegularExpression = {
        let pattern =
            "`[^`]+`|\\*\\*[^*]+\\*\\*|\\[[^\\]]+\\]\\([^)]+\\)|https?://[^\\s)<>]+|\\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}\\b|\\bkitebase\\.example(?:/[^\\s.,;)<>]*)?|\\*[^*\\n]+\\*"
        return try! NSRegularExpression(pattern: pattern, options: [])
    }()

    private static func renderInline(_ text: String, isBold: Bool = false, isItalic: Bool = false) -> (AttributedString, String) {
        let ns = text as NSString
        let matches = inlineRegex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))

        var out = AttributedString()
        var plain = ""
        var cursor = 0

        func styledBase(_ str: String) -> AttributedString {
            var a = AttributedString(str)
            if isBold && isItalic {
                a.font = .system(size: 14.5, weight: .semibold).italic()
            } else if isBold {
                a.font = .system(size: 14.5, weight: .semibold)
            } else if isItalic {
                a.font = .system(size: 14.5).italic()
            } else {
                a.font = .system(size: 14.5)
            }
            a.foregroundColor = KiteTheme.ink
            return a
        }

        for match in matches {
            if match.range.location > cursor {
                let slice = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                out.append(styledBase(slice))
                plain += slice
            }

            let token = ns.substring(with: match.range)
            if token.hasPrefix("`"), token.hasSuffix("`"), token.count >= 2 {
                let code = String(token.dropFirst().dropLast())
                var a = AttributedString("\u{2009}\(code)\u{2009}")
                a.font = .system(size: 12.5, design: .monospaced)
                a.foregroundColor = KiteTheme.ink
                a.backgroundColor = KiteTheme.subtle
                out.append(a)
                plain += code
            } else if token.hasPrefix("**"), token.hasSuffix("**"), token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                let (a, p) = renderInline(inner, isBold: true, isItalic: isItalic)
                out.append(a)
                plain += p
            } else if token.hasPrefix("*"), token.hasSuffix("*"), token.count >= 3 {
                let inner = String(token.dropFirst().dropLast())
                let (a, p) = renderInline(inner, isBold: isBold, isItalic: true)
                out.append(a)
                plain += p
            } else if token.hasPrefix("["), let splitRange = token.range(of: "]("), token.hasSuffix(")") {
                let label = String(token[token.index(after: token.startIndex)..<splitRange.lowerBound])
                let rawHref = String(token[splitRange.upperBound..<token.index(before: token.endIndex)]).trimmingCharacters(in: .whitespaces)
                let hrefString: String
                if rawHref.hasPrefix("http://") || rawHref.hasPrefix("https://") || rawHref.hasPrefix("mailto:") {
                    hrefString = rawHref
                } else if rawHref.contains("@") {
                    hrefString = "mailto:\(rawHref)"
                } else {
                    hrefString = "https://\(rawHref)"
                }
                var a = AttributedString(label)
                a.font = .system(size: 14.5, weight: isBold ? .semibold : .regular)
                a.foregroundColor = KiteTheme.accent
                a.underlineStyle = .single
                if let url = URL(string: hrefString) {
                    a.link = url
                }
                out.append(a)
                plain += label
            } else if token.contains("@"), !token.hasPrefix("http") {
                var a = AttributedString(token)
                a.font = .system(size: 14.5, weight: isBold ? .semibold : .regular)
                a.foregroundColor = KiteTheme.accent
                a.underlineStyle = .single
                if let url = URL(string: "mailto:\(token)") {
                    a.link = url
                }
                out.append(a)
                plain += token
            } else if token.hasPrefix("http://") || token.hasPrefix("https://") {
                var cleanUrl = token
                var trailing = ""
                while let last = cleanUrl.last, ".,;:!?".contains(last) {
                    trailing = String(last) + trailing
                    cleanUrl.removeLast()
                }
                var a = AttributedString(cleanUrl)
                a.font = .system(size: 14.5, weight: isBold ? .semibold : .regular)
                a.foregroundColor = KiteTheme.accent
                a.underlineStyle = .single
                if let url = URL(string: cleanUrl) {
                    a.link = url
                }
                out.append(a)
                plain += cleanUrl
                if !trailing.isEmpty {
                    out.append(styledBase(trailing))
                    plain += trailing
                }
            } else if token.hasPrefix("kitebase.example") {
                var a = AttributedString(token)
                a.font = .system(size: 14.5, weight: isBold ? .semibold : .regular)
                a.foregroundColor = KiteTheme.accent
                a.underlineStyle = .single
                if let url = URL(string: "https://\(token)") {
                    a.link = url
                }
                out.append(a)
                plain += token
            } else {
                out.append(styledBase(token))
                plain += token
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < ns.length {
            let tail = ns.substring(from: cursor)
            out.append(styledBase(tail))
            plain += tail
        }

        return (out, plain)
    }

    private static func prefixAttributed(_ prefix: String, to body: AttributedString) -> AttributedString {
        var pre = AttributedString(prefix)
        pre.font = .system(size: 14.5)
        pre.foregroundColor = KiteTheme.ink
        pre.append(body)
        return pre
    }

    private static func joinAttributed(_ items: [AttributedString], separator: String) -> AttributedString {
        var combined = AttributedString()
        for (idx, item) in items.enumerated() {
            if idx > 0 {
                combined.append(AttributedString(separator))
            }
            combined.append(item)
        }
        return combined
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return false }
        let allowed = CharacterSet(charactersIn: "|-: ")
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) } && trimmed.contains("-")
    }

    private static func parseTableCells(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func stripHeadingPrefix(_ line: String) -> String? {
        var idx = line.startIndex
        var count = 0
        while idx < line.endIndex, line[idx] == "#", count < 4 {
            idx = line.index(after: idx)
            count += 1
        }
        guard count > 0, idx < line.endIndex, line[idx] == " " else { return nil }
        return line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
    }

    private static func stripBulletPrefix(_ line: String) -> String? {
        for prefix in ["- ", "* ", "• "] {
            if line.hasPrefix(prefix) {
                return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private static func stripOrderedPrefix(_ line: String) -> (String, String)? {
        var idx = line.startIndex
        while idx < line.endIndex, line[idx].isNumber {
            idx = line.index(after: idx)
        }
        guard idx > line.startIndex, idx < line.endIndex, line[idx] == "." else { return nil }
        let afterDot = line.index(after: idx)
        guard afterDot < line.endIndex, line[afterDot] == " " else { return nil }
        let num = String(line[..<idx])
        let rest = String(line[line.index(after: afterDot)...]).trimmingCharacters(in: .whitespaces)
        return (num, rest)
    }
}
