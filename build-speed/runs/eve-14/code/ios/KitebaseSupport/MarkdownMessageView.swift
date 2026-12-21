import SwiftUI

enum MarkdownRenderer {
    static func attributedString(from markdown: String) -> AttributedString {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let rawLines = normalized.components(separatedBy: "\n")
        var output = AttributedString()
        var pendingBlankLine = false
        var hasContent = false

        for rawLine in rawLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if hasContent {
                    pendingBlankLine = true
                }
                continue
            }

            if hasContent {
                output.append(AttributedString(pendingBlankLine ? "\n\n" : "\n"))
            }
            pendingBlankLine = false
            hasContent = true

            // Heading (# ... )
            if let headingRange = trimmed.range(of: #"^#{1,4}\s+"#, options: .regularExpression) {
                let text = String(trimmed[headingRange.upperBound...])
                var lineAttr = parseInline(text, bold: true, italic: false)
                lineAttr.foregroundColor = KiteTheme.ink
                output.append(lineAttr)
                continue
            }

            // Bullet list (- / * / •)
            if let bulletRange = trimmed.range(of: #"^[-*•]\s+"#, options: .regularExpression) {
                let text = String(trimmed[bulletRange.upperBound...])
                var bullet = AttributedString("•  ")
                bullet.font = .system(size: 14.5, weight: .semibold)
                bullet.foregroundColor = KiteTheme.ink
                output.append(bullet)
                output.append(parseInline(text, bold: false, italic: false))
                continue
            }

            // Numbered list (1. / 1) )
            if let numRange = trimmed.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) {
                let prefix = String(trimmed[numRange])
                let text = String(trimmed[numRange.upperBound...])
                var numAttr = AttributedString(prefix)
                numAttr.font = .system(size: 14.5, weight: .medium)
                numAttr.foregroundColor = KiteTheme.ink
                output.append(numAttr)
                output.append(parseInline(text, bold: false, italic: false))
                continue
            }

            output.append(parseInline(trimmed, bold: false, italic: false))
        }

        return output
    }

    private static let inlineRegex: NSRegularExpression = {
        let pattern =
            #"(``[^`\n]+``)"# +
            #"|(`[^`\n]+`)"# +
            #"|(\[([^\]]+)\]\((https?://[^\s)]+|mailto:[^\s)]+)\))"# +
            #"|(\*\*((?:(?!\*\*).)+)\*\*)"# +
            #"|(__((?:(?!__).)+)__)"# +
            #"|(\*([^*\n]+)\*)"# +
            #"|([a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})"# +
            #"|(https?://[^\s<>()]+[^\s<>().,;:!?'\"])"# +
            #"|(\b(?:[a-z0-9-]+\.)?kitebase\.example(?:/[^\s<>().,;:!?'"]*)?)"#
        return try! NSRegularExpression(pattern: pattern, options: [])
    }()

    private static func makeFont(bold: Bool, italic: Bool) -> Font {
        let base = Font.system(size: 14.5, weight: bold ? .semibold : .regular)
        return italic ? base.italic() : base
    }

    private static func parseInline(_ text: String, bold: Bool, italic: Bool) -> AttributedString {
        let nsText = text as NSString
        let matches = inlineRegex.matches(
            in: text,
            options: [],
            range: NSRange(location: 0, length: nsText.length)
        )

        var result = AttributedString()
        var cursor = 0

        func plainSegment(_ str: String) -> AttributedString {
            var attr = AttributedString(str)
            attr.font = makeFont(bold: bold, italic: italic)
            attr.foregroundColor = KiteTheme.ink
            return attr
        }

        func codeSegment(_ code: String) -> AttributedString {
            var attr = AttributedString(" \(code) ")
            attr.font = .system(size: 12.5, weight: bold ? .semibold : .regular, design: .monospaced)
            attr.foregroundColor = KiteTheme.ink
            attr.backgroundColor = KiteTheme.subtle
            return attr
        }

        for match in matches {
            let fullRange = match.range
            if fullRange.location > cursor {
                let prefix = nsText.substring(with: NSRange(location: cursor, length: fullRange.location - cursor))
                result.append(plainSegment(prefix))
            }

            if match.range(at: 1).location != NSNotFound {
                // Double-backtick inline code
                let raw = nsText.substring(with: match.range(at: 1))
                let code = String(raw.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                result.append(codeSegment(code))
            } else if match.range(at: 2).location != NSNotFound {
                // Single-backtick inline code
                let raw = nsText.substring(with: match.range(at: 2))
                let code = String(raw.dropFirst().dropLast())
                result.append(codeSegment(code))
            } else if match.range(at: 3).location != NSNotFound {
                // Markdown link [label](url)
                let label = nsText.substring(with: match.range(at: 4))
                let href = nsText.substring(with: match.range(at: 5))
                var attr = parseInline(label, bold: bold, italic: italic)
                attr.foregroundColor = KiteTheme.accent
                attr.underlineStyle = .single
                if let url = URL(string: href) {
                    attr.link = url
                }
                result.append(attr)
            } else if match.range(at: 6).location != NSNotFound {
                // **bold** — recurse so nested `code` or links render properly
                let inner = nsText.substring(with: match.range(at: 7))
                result.append(parseInline(inner, bold: true, italic: italic))
            } else if match.range(at: 8).location != NSNotFound {
                // __bold__ — recurse
                let inner = nsText.substring(with: match.range(at: 9))
                result.append(parseInline(inner, bold: true, italic: italic))
            } else if match.range(at: 10).location != NSNotFound {
                // *italic* — recurse
                let inner = nsText.substring(with: match.range(at: 11))
                result.append(parseInline(inner, bold: bold, italic: true))
            } else if match.range(at: 12).location != NSNotFound {
                // Email
                let email = nsText.substring(with: match.range(at: 12))
                var attr = AttributedString(email)
                attr.font = makeFont(bold: bold, italic: italic)
                attr.foregroundColor = KiteTheme.accent
                attr.underlineStyle = .single
                if let url = URL(string: "mailto:\(email)") {
                    attr.link = url
                }
                result.append(attr)
            } else if match.range(at: 13).location != NSNotFound {
                // Bare https/http URL
                let urlStr = nsText.substring(with: match.range(at: 13))
                var attr = AttributedString(urlStr)
                attr.font = makeFont(bold: bold, italic: italic)
                attr.foregroundColor = KiteTheme.accent
                attr.underlineStyle = .single
                if let url = URL(string: urlStr) {
                    attr.link = url
                }
                result.append(attr)
            } else if match.range(at: 14).location != NSNotFound {
                // Bare kitebase.example URL
                let bare = nsText.substring(with: match.range(at: 14))
                var attr = AttributedString(bare)
                attr.font = makeFont(bold: bold, italic: italic)
                attr.foregroundColor = KiteTheme.accent
                attr.underlineStyle = .single
                if let url = URL(string: "https://\(bare)") {
                    attr.link = url
                }
                result.append(attr)
            }

            cursor = fullRange.location + fullRange.length
        }

        if cursor < nsText.length {
            result.append(plainSegment(nsText.substring(from: cursor)))
        }

        return result
    }
}
