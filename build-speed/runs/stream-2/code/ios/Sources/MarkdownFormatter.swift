import Foundation
import SwiftUI

enum MarkdownFormatter {
    private static let inlineRegex: NSRegularExpression? = {
        let pattern = #"(`[^`\n]+`|\*\*[^*\n]+\*\*|\[[^\]]+\]\([^)]+\)|https?://[^\s)<>]+|[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}|(?:[a-z0-9-]+\.)?kitebase\.example(?:/[^\s),.;!?]*)?|\*[^*\n]+\*)"#
        return try? NSRegularExpression(pattern: pattern, options: [])
    }()

    static func attributed(_ raw: String) -> AttributedString {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var result = AttributedString()
        var previousWasBlank = true

        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !previousWasBlank && index < lines.count - 1 {
                    result.append(AttributedString("\n"))
                }
                previousWasBlank = true
                continue
            }

            if !result.characters.isEmpty {
                result.append(AttributedString("\n"))
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                var bullet = AttributedString("•  ")
                bullet.font = .system(size: 14.5, weight: .semibold)
                bullet.foregroundColor = KitebaseTheme.ink
                result.append(bullet)
                let content = String(trimmed.dropFirst(2))
                result.append(parseInline(content))
            } else if trimmed.hasPrefix("### ") || trimmed.hasPrefix("## ") || trimmed.hasPrefix("# ") {
                let heading = trimmed.drop(while: { $0 == "#" || $0 == " " })
                var part = parseInline(String(heading))
                part.font = .system(size: 14.5, weight: .semibold)
                result.append(part)
            } else {
                result.append(parseInline(trimmed))
            }
            previousWasBlank = false
        }

        return result
    }

    private static func parseInline(_ text: String) -> AttributedString {
        guard let regex = inlineRegex else {
            return plain(text)
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        var out = AttributedString()
        var cursor = 0

        for match in matches {
            let range = match.range
            if range.location > cursor {
                let slice = nsText.substring(with: NSRange(location: cursor, length: range.location - cursor))
                out.append(plain(slice))
            }

            let token = nsText.substring(with: range)
            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let code = String(token.dropFirst().dropLast())
                var part = AttributedString(" \(code) ")
                part.font = .system(size: 12.5, design: .monospaced)
                part.foregroundColor = KitebaseTheme.ink
                part.backgroundColor = KitebaseTheme.subtle
                out.append(part)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                var part = parseInline(inner)
                part.font = .system(size: 14.5, weight: .semibold)
                out.append(part)
            } else if token.hasPrefix("*") && token.hasSuffix("*") && token.count >= 2 {
                let inner = String(token.dropFirst().dropLast())
                var part = AttributedString(inner)
                part.font = .system(size: 14.5).italic()
                part.foregroundColor = KitebaseTheme.ink
                out.append(part)
            } else if token.hasPrefix("["),
                      let midRange = token.range(of: "]("),
                      token.hasSuffix(")") {
                let label = String(token[token.index(after: token.startIndex)..<midRange.lowerBound])
                let href = String(token[midRange.upperBound..<token.index(before: token.endIndex)])
                var part = AttributedString(label)
                part.font = .system(size: 14.5)
                part.foregroundColor = KitebaseTheme.accent
                part.underlineStyle = .single
                if let url = URL(string: href.hasPrefix("http") || href.hasPrefix("mailto:") ? href : "https://\(href)") {
                    part.link = url
                }
                out.append(part)
            } else if token.contains("@") && !token.hasPrefix("http") {
                var part = AttributedString(token)
                part.font = .system(size: 14.5)
                part.foregroundColor = KitebaseTheme.accent
                part.underlineStyle = .single
                if let url = URL(string: "mailto:\(token)") {
                    part.link = url
                }
                out.append(part)
            } else {
                let trimmedToken = token.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
                let trailing = String(token.dropFirst(trimmedToken.count))
                var part = AttributedString(trimmedToken)
                part.font = .system(size: 14.5)
                part.foregroundColor = KitebaseTheme.accent
                part.underlineStyle = .single
                let href = trimmedToken.hasPrefix("http") ? trimmedToken : "https://\(trimmedToken)"
                if let url = URL(string: href) {
                    part.link = url
                }
                out.append(part)
                if !trailing.isEmpty {
                    out.append(plain(trailing))
                }
            }

            cursor = range.location + range.length
        }

        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            out.append(plain(tail))
        }

        return out
    }

    private static func plain(_ text: String) -> AttributedString {
        var part = AttributedString(text)
        part.font = .system(size: 14.5)
        part.foregroundColor = KitebaseTheme.ink
        return part
    }
}
