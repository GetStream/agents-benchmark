import Foundation
import SwiftUI
import UIKit

enum MarkdownFormatter {
    static func render(_ raw: String) -> AttributedString {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result = AttributedString()
        var previousWasEmpty = false
        var hasContent = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                previousWasEmpty = true
                continue
            }

            if hasContent {
                let separator = previousWasEmpty ? "\n\n" : "\n"
                result.append(AttributedString(separator))
            }
            previousWasEmpty = false
            hasContent = true

            var contentLine = trimmed
            if contentLine.hasPrefix("- ") || contentLine.hasPrefix("* ") {
                contentLine = "•  " + String(contentLine.dropFirst(2))
            } else if contentLine.hasPrefix("### ") {
                contentLine = "**" + String(contentLine.dropFirst(4)) + "**"
            } else if contentLine.hasPrefix("## ") {
                contentLine = "**" + String(contentLine.dropFirst(3)) + "**"
            } else if contentLine.hasPrefix("# ") {
                contentLine = "**" + String(contentLine.dropFirst(2)) + "**"
            }

            result.append(renderInline(contentLine))
        }

        return result
    }

    private static let tokenPattern =
        #"(`[^`]+`|\*\*[^*\n]+\*\*|\[[^\]]+\]\([^)]+\)|https?://[^\s)>,]+|[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}|\b(?:app|status|developers)?\.?kitebase\.example(?:/[^\s.,)?:;!]*)?|\*[^*\n]+\*)"#

    private static let tokenRegex: NSRegularExpression = {
        try! NSRegularExpression(pattern: tokenPattern, options: [])
    }()

    private static func renderInline(_ line: String) -> AttributedString {
        var out = AttributedString()
        let nsLine = line as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)
        let matches = tokenRegex.matches(in: line, options: [], range: fullRange)

        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                let plain = nsLine.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                out.append(styledPlain(plain))
            }

            let token = nsLine.substring(with: match.range)
            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let code = String(token.dropFirst().dropLast())
                var attr = AttributedString(" \(code) ")
                attr.font = .system(size: 12.5, design: .monospaced)
                attr.foregroundColor = Theme.ink
                attr.backgroundColor = Theme.subtle
                out.append(attr)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                var attr = renderInline(inner)
                attr.font = .system(size: 14.5, weight: .semibold)
                out.append(attr)
            } else if token.hasPrefix("*") && token.hasSuffix("*") && token.count >= 3 {
                let inner = String(token.dropFirst().dropLast())
                var attr = AttributedString(inner)
                attr.font = .system(size: 14.5).italic()
                attr.foregroundColor = Theme.ink
                out.append(attr)
            } else if token.hasPrefix("["),
                      let closeBracket = token.firstIndex(of: "]"),
                      let openParen = token.firstIndex(of: "("),
                      token.hasSuffix(")") {
                let label = String(token[token.index(after: token.startIndex)..<closeBracket])
                let href = String(token[token.index(after: openParen)..<token.index(before: token.endIndex)])
                out.append(styledLink(label: label, urlString: normalizedURL(href)))
            } else if token.contains("@") && !token.hasPrefix("http") {
                out.append(styledLink(label: token, urlString: "mailto:\(token)"))
            } else if token.hasPrefix("http://") || token.hasPrefix("https://") {
                out.append(styledLink(label: token, urlString: token))
            } else if token.contains("kitebase.example") {
                out.append(styledLink(label: token, urlString: "https://\(token)"))
            } else {
                out.append(styledPlain(token))
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < nsLine.length {
            let tail = nsLine.substring(from: cursor)
            out.append(styledPlain(tail))
        }

        return out
    }

    private static func styledPlain(_ text: String) -> AttributedString {
        var attr = AttributedString(text)
        attr.font = .system(size: 14.5)
        attr.foregroundColor = Theme.ink
        return attr
    }

    private static func styledLink(label: String, urlString: String) -> AttributedString {
        var attr = AttributedString(label)
        attr.font = .system(size: 14.5)
        attr.foregroundColor = Theme.accent
        attr.underlineStyle = .single
        if let url = URL(string: urlString) {
            attr.link = url
        }
        return attr
    }

    private static func normalizedURL(_ raw: String) -> String {
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") || raw.hasPrefix("mailto:") {
            return raw
        }
        return "https://\(raw)"
    }
}
