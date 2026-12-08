import Foundation
import SwiftUI

enum MarkdownFormatter {
    private static let bodyFont = Font.system(size: 14.25, weight: .regular)
    private static let boldFont = Font.system(size: 14.25, weight: .semibold)
    private static let italicFont = Font.system(size: 14.25, weight: .regular).italic()
    private static let codeFont = Font.system(size: 12.5, weight: .regular, design: .monospaced)

    static func attributedString(from markdown: String) -> AttributedString {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result = AttributedString()
        var pendingBlank = false
        var hasContent = false

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if hasContent {
                    pendingBlank = true
                }
                continue
            }

            if hasContent {
                result.append(AttributedString(pendingBlank ? "\n\n" : "\n"))
            }
            pendingBlank = false
            hasContent = true

            if let bulletContent = stripUnorderedBullet(from: rawLine) {
                var bullet = AttributedString("•  ")
                bullet.font = boldFont
                bullet.foregroundColor = Theme.ink
                result.append(bullet)
                result.append(renderInline(bulletContent))
            } else if let (prefix, itemContent) = stripOrderedBullet(from: rawLine) {
                var num = AttributedString("\(prefix)  ")
                num.font = boldFont
                num.foregroundColor = Theme.ink
                result.append(num)
                result.append(renderInline(itemContent))
            } else if let heading = stripHeading(from: trimmed) {
                var h = renderInline(heading)
                h.font = boldFont
                result.append(h)
            } else {
                result.append(renderInline(rawLine))
            }
        }

        return result
    }

    private static func stripUnorderedBullet(from line: String) -> String? {
        let pattern = #"^\s*[-*•]\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range(at: 1), in: line) else {
            return nil
        }
        return String(line[range])
    }

    private static func stripOrderedBullet(from line: String) -> (String, String)? {
        let pattern = #"^\s*(\d+[.)])\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let r1 = Range(match.range(at: 1), in: line),
              let r2 = Range(match.range(at: 2), in: line) else {
            return nil
        }
        return (String(line[r1]), String(line[r2]))
    }

    private static func stripHeading(from line: String) -> String? {
        let pattern = #"^#{1,3}\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range(at: 1), in: line) else {
            return nil
        }
        return String(line[range])
    }

    private static func renderInline(_ text: String) -> AttributedString {
        let pattern = #"(`[^`]+`|\[[^\]]+\]\((?:https?://|mailto:)[^)]+\)|\*\*[^*]+\*\*|\*[^*\n]+\*|https?://[^\s)<>]+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            var plain = AttributedString(text)
            plain.font = bodyFont
            plain.foregroundColor = Theme.ink
            return plain
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var out = AttributedString()
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let slice = nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                var plain = AttributedString(slice)
                plain.font = bodyFont
                plain.foregroundColor = Theme.ink
                out.append(plain)
            }

            let token = nsText.substring(with: match.range)
            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let inner = String(token.dropFirst().dropLast())
                var code = AttributedString(" \(inner) ")
                code.font = codeFont
                code.foregroundColor = Theme.ink
                code.backgroundColor = Theme.subtle
                out.append(code)
            } else if token.hasPrefix("["), let (label, _) = parseMarkdownLink(token) {
                var link = AttributedString(label)
                link.font = bodyFont
                link.foregroundColor = Theme.accent
                link.underlineStyle = .single
                out.append(link)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                var bold = AttributedString(inner)
                bold.font = boldFont
                bold.foregroundColor = Theme.ink
                out.append(bold)
            } else if token.hasPrefix("*") && token.hasSuffix("*") && token.count >= 2 {
                let inner = String(token.dropFirst().dropLast())
                var italic = AttributedString(inner)
                italic.font = italicFont
                italic.foregroundColor = Theme.ink
                out.append(italic)
            } else if token.hasPrefix("http://") || token.hasPrefix("https://") || token.contains("@") {
                let (cleaned, trailing) = splitTrailingPunctuation(token)
                var link = AttributedString(cleaned)
                link.font = bodyFont
                link.foregroundColor = Theme.accent
                link.underlineStyle = .single
                out.append(link)
                if !trailing.isEmpty {
                    var rest = AttributedString(trailing)
                    rest.font = bodyFont
                    rest.foregroundColor = Theme.ink
                    out.append(rest)
                }
            } else {
                var plain = AttributedString(token)
                plain.font = bodyFont
                plain.foregroundColor = Theme.ink
                out.append(plain)
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            var plain = AttributedString(tail)
            plain.font = bodyFont
            plain.foregroundColor = Theme.ink
            out.append(plain)
        }

        return out
    }

    private static func parseMarkdownLink(_ token: String) -> (String, String)? {
        let pattern = #"^\[([^\]]+)\]\(([^)]+)\)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: token, range: NSRange(token.startIndex..., in: token)),
              let r1 = Range(match.range(at: 1), in: token),
              let r2 = Range(match.range(at: 2), in: token) else {
            return nil
        }
        return (String(token[r1]), String(token[r2]))
    }

    private static func splitTrailingPunctuation(_ token: String) -> (String, String) {
        let punctuation = CharacterSet(charactersIn: ".,;:!?")
        var end = token.endIndex
        while end > token.startIndex {
            let prev = token.index(before: end)
            if token[prev].unicodeScalars.allSatisfy({ punctuation.contains($0) }) {
                end = prev
            } else {
                break
            }
        }
        return (String(token[..<end]), String(token[end...]))
    }
}
