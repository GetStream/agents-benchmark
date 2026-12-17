import Foundation
import SwiftUI

enum MarkdownRenderer {
    static func render(_ source: String) -> AttributedString {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let rawLines = normalized.components(separatedBy: "\n")
        var formattedLines: [String] = []

        for line in rawLines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if let last = formattedLines.last, !last.isEmpty {
                    formattedLines.append("")
                }
                continue
            }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let body = String(trimmed.dropFirst(2))
                formattedLines.append("• \(body)")
            } else if let headingRange = trimmed.range(of: #"^#{1,4}\s+"#, options: .regularExpression) {
                let body = String(trimmed[headingRange.upperBound...])
                formattedLines.append("**\(body)**")
            } else {
                formattedLines.append(trimmed)
            }
        }

        let joined = formattedLines.joined(separator: "\n")
        return parseInline(joined)
    }

    private static func parseInline(_ text: String) -> AttributedString {
        var result = AttributedString()
        let pattern = #"(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\([^)]+\)|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|https?://[^\s)<>]+|(?:app|status|developers)?\.?kitebase\.example(?:/[^\s.,;)<>]*)?)"#

        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            var plain = AttributedString(text)
            plain.foregroundColor = KBColor.ink
            plain.font = .system(size: 14.5)
            return plain
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let plainChunk = nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                result.append(makePlain(plainChunk))
            }

            let token = nsText.substring(with: match.range)
            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let inner = String(token.dropFirst().dropLast())
                var codeAttr = AttributedString(" \(inner) ")
                codeAttr.font = .system(size: 12.5, design: .monospaced)
                codeAttr.foregroundColor = KBColor.ink
                codeAttr.backgroundColor = KBColor.subtle
                result.append(codeAttr)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                var boldAttr = AttributedString(inner)
                boldAttr.font = .system(size: 14.5, weight: .semibold)
                boldAttr.foregroundColor = KBColor.ink
                result.append(boldAttr)
            } else if token.hasPrefix("["),
                      let mid = token.range(of: "]("),
                      token.hasSuffix(")") {
                let label = String(token[token.index(after: token.startIndex)..<mid.lowerBound])
                let urlStr = String(token[mid.upperBound..<token.index(before: token.endIndex)])
                result.append(makeLink(label: label, urlString: urlStr))
            } else if token.contains("@") && !token.hasPrefix("http") {
                result.append(makeLink(label: token, urlString: "mailto:\(token)"))
            } else {
                let urlStr = token.hasPrefix("http") ? token : "https://\(token)"
                result.append(makeLink(label: token, urlString: urlStr))
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            result.append(makePlain(tail))
        }

        return result
    }

    private static func makePlain(_ text: String) -> AttributedString {
        var attr = AttributedString(text)
        attr.font = .system(size: 14.5)
        attr.foregroundColor = KBColor.ink
        return attr
    }

    private static func makeLink(label: String, urlString: String) -> AttributedString {
        var attr = AttributedString(label)
        attr.font = .system(size: 14.5)
        attr.foregroundColor = KBColor.accent
        attr.underlineStyle = .single
        if let url = URL(string: urlString) {
            attr.link = url
        }
        return attr
    }
}
