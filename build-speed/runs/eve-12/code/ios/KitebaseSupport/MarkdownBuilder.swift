import SwiftUI
import Foundation

/// Converts support-prose Markdown (bold, italic, inline code, bullet/numbered lists,
/// links, emails, bare kitebase.example URLs) into a styled SwiftUI AttributedString
/// so the entire assistant reply renders in a single Text view with clean accessibility.
enum MarkdownBuilder {
    private static let inlinePattern =
        #"(`[^`\n]+`)|(\*\*[^*\n]+?\*\*)|(__[^_\n]+?__)|(\[[^\]]+\]\((?:https?://|mailto:)[^)\s]+\))|(\bhttps?://[^\s<>()]+[^\s<>().,;:!?'"])|(\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b)|(\bkitebase\.example(?:/[^\s<>().,;:!?'"]*)?)|(\*[^*\n]+?\*)"#

    private static let inlineRegex = try! NSRegularExpression(pattern: inlinePattern)
    private static let headingRegex = try! NSRegularExpression(pattern: #"^#{1,6}\s+(.+)$"#)
    private static let bulletRegex = try! NSRegularExpression(pattern: #"^\s*[-*•]\s+(.+)$"#)
    private static let orderedRegex = try! NSRegularExpression(pattern: #"^\s*(\d+)\.\s+(.+)$"#)

    static func build(_ markdown: String) -> AttributedString {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result = AttributedString()
        var i = 0
        var hasContent = false

        func appendSpacer(_ str: String) {
            if hasContent {
                var sp = AttributedString(str)
                sp.font = .system(size: 14)
                result.append(sp)
            }
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                i += 1
                continue
            }

            let trimmedNS = trimmed as NSString
            let fullRange = NSRange(location: 0, length: trimmedNS.length)

            // Heading
            if let m = headingRegex.firstMatch(in: trimmed, range: fullRange) {
                appendSpacer("\n\n")
                let text = trimmedNS.substring(with: m.range(at: 1))
                result.append(parseInline(text, baseWeight: .semibold))
                hasContent = true
                i += 1
                continue
            }

            // Bullet list block
            if bulletRegex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil {
                appendSpacer("\n\n")
                var firstItem = true
                while i < lines.count {
                    let cur = lines[i]
                    let curNS = cur as NSString
                    guard let m = bulletRegex.firstMatch(in: cur, range: NSRange(location: 0, length: curNS.length)) else {
                        break
                    }
                    if !firstItem {
                        result.append(AttributedString("\n"))
                    }
                    var bulletPrefix = AttributedString("•  ")
                    bulletPrefix.font = .system(size: 14, weight: .semibold)
                    bulletPrefix.foregroundColor = Theme.ink
                    result.append(bulletPrefix)
                    let itemText = curNS.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                    result.append(parseInline(itemText))
                    firstItem = false
                    hasContent = true
                    i += 1
                }
                continue
            }

            // Numbered list block
            if orderedRegex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil {
                appendSpacer("\n\n")
                var firstItem = true
                while i < lines.count {
                    let cur = lines[i]
                    let curNS = cur as NSString
                    guard let m = orderedRegex.firstMatch(in: cur, range: NSRange(location: 0, length: curNS.length)) else {
                        break
                    }
                    if !firstItem {
                        result.append(AttributedString("\n"))
                    }
                    let num = curNS.substring(with: m.range(at: 1))
                    var numPrefix = AttributedString("\(num).  ")
                    numPrefix.font = .system(size: 14, weight: .medium)
                    numPrefix.foregroundColor = Theme.ink
                    result.append(numPrefix)
                    let itemText = curNS.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                    result.append(parseInline(itemText))
                    firstItem = false
                    hasContent = true
                    i += 1
                }
                continue
            }

            // Paragraph
            var pLines: [String] = []
            while i < lines.count {
                let cur = lines[i]
                let curTrimmed = cur.trimmingCharacters(in: .whitespaces)
                if curTrimmed.isEmpty { break }
                let curTrimmedNS = curTrimmed as NSString
                let curNS = cur as NSString
                if headingRegex.firstMatch(in: curTrimmed, range: NSRange(location: 0, length: curTrimmedNS.length)) != nil { break }
                if bulletRegex.firstMatch(in: cur, range: NSRange(location: 0, length: curNS.length)) != nil { break }
                if orderedRegex.firstMatch(in: cur, range: NSRange(location: 0, length: curNS.length)) != nil { break }
                pLines.append(curTrimmed)
                i += 1
            }

            if !pLines.isEmpty {
                appendSpacer("\n\n")
                for (idx, pLine) in pLines.enumerated() {
                    if idx > 0 {
                        result.append(AttributedString("\n"))
                    }
                    result.append(parseInline(pLine))
                }
                hasContent = true
            }
        }

        return result
    }

    private static func parseInline(_ text: String, baseWeight: Font.Weight = .regular) -> AttributedString {
        var out = AttributedString()
        let ns = text as NSString
        let matches = inlineRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let plain = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                out.append(styledPlain(plain, weight: baseWeight))
            }

            let full = ns.substring(with: match.range)

            if match.range(at: 1).location != NSNotFound {
                // Inline code
                let inner = String(full.dropFirst().dropLast())
                var code = AttributedString(" \(inner) ")
                code.font = .system(size: 12.5, weight: .regular, design: .monospaced)
                code.foregroundColor = Theme.ink
                code.backgroundColor = Theme.subtle
                out.append(code)
            } else if match.range(at: 2).location != NSNotFound || match.range(at: 3).location != NSNotFound {
                // Bold
                let inner = String(full.dropFirst(2).dropLast(2))
                out.append(parseInline(inner, baseWeight: .semibold))
            } else if match.range(at: 4).location != NSNotFound {
                // Markdown link [label](url)
                if let openParen = full.range(of: "](") {
                    let label = String(full[full.index(after: full.startIndex)..<openParen.lowerBound])
                    let href = String(full[openParen.upperBound..<full.index(before: full.endIndex)])
                    out.append(styledLink(label: label, urlString: href, weight: baseWeight))
                } else {
                    out.append(styledPlain(full, weight: baseWeight))
                }
            } else if match.range(at: 5).location != NSNotFound {
                // Bare https:// URL
                out.append(styledLink(label: full, urlString: full, weight: baseWeight))
            } else if match.range(at: 6).location != NSNotFound {
                // Email address
                out.append(styledLink(label: full, urlString: "mailto:\(full)", weight: baseWeight))
            } else if match.range(at: 7).location != NSNotFound {
                // Bare kitebase.example/... URL
                out.append(styledLink(label: full, urlString: "https://\(full)", weight: baseWeight))
            } else if match.range(at: 8).location != NSNotFound {
                // Italic
                let inner = String(full.dropFirst().dropLast())
                var italic = AttributedString(inner)
                italic.font = .system(size: 14, weight: baseWeight).italic()
                italic.foregroundColor = Theme.ink
                out.append(italic)
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < ns.length {
            let tail = ns.substring(from: cursor)
            out.append(styledPlain(tail, weight: baseWeight))
        }

        return out
    }

    private static func styledPlain(_ text: String, weight: Font.Weight) -> AttributedString {
        var s = AttributedString(text)
        s.font = .system(size: 14, weight: weight)
        s.foregroundColor = Theme.ink
        return s
    }

    private static func styledLink(label: String, urlString: String, weight: Font.Weight) -> AttributedString {
        var s = AttributedString(label)
        s.font = .system(size: 14, weight: weight)
        s.foregroundColor = Theme.accent
        s.underlineStyle = .single
        if let url = URL(string: urlString) {
            s.link = url
        }
        return s
    }
}
