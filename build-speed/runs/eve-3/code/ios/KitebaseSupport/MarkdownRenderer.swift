import Foundation
import SwiftUI

enum MarkdownRenderer {
    static func render(_ raw: String) -> AttributedString {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result = AttributedString()
        var i = 0
        var needsBlockGap = false

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                i += 1
                continue
            }

            if needsBlockGap {
                result.append(AttributedString("\n\n"))
            }
            needsBlockGap = true

            // Bullet list block
            if isBulletLine(trimmed) {
                var firstItem = true
                while i < lines.count {
                    let line = lines[i].trimmingCharacters(in: .whitespaces)
                    guard isBulletLine(line) else { break }
                    if !firstItem {
                        result.append(AttributedString("\n"))
                    }
                    firstItem = false
                    let itemBody = stripBulletPrefix(line)
                    var bullet = AttributedString("•  ")
                    bullet.font = .system(size: 14.5, weight: .semibold)
                    bullet.foregroundColor = KBTheme.ink
                    result.append(bullet)
                    result.append(renderInline(itemBody))
                    i += 1
                }
                continue
            }

            // Numbered list block
            if isOrderedLine(trimmed) {
                var firstItem = true
                while i < lines.count {
                    let line = lines[i].trimmingCharacters(in: .whitespaces)
                    guard isOrderedLine(line) else { break }
                    if !firstItem {
                        result.append(AttributedString("\n"))
                    }
                    firstItem = false
                    result.append(renderInline(line))
                    i += 1
                }
                continue
            }

            // Heading line
            if trimmed.hasPrefix("#") {
                let heading = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                var attr = renderInline(heading)
                attr.font = .system(size: 14.5, weight: .semibold)
                result.append(attr)
                i += 1
                continue
            }

            // Regular paragraph
            var paraParts: [String] = []
            while i < lines.count {
                let line = lines[i].trimmingCharacters(in: .whitespaces)
                if line.isEmpty || isBulletLine(line) || isOrderedLine(line) || line.hasPrefix("#") {
                    break
                }
                paraParts.append(line)
                i += 1
            }
            result.append(renderInline(paraParts.joined(separator: " ")))
        }

        return result
    }

    private static func isBulletLine(_ line: String) -> Bool {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
            return true
        }
        return false
    }

    private static func stripBulletPrefix(_ line: String) -> String {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
            return String(line.dropFirst(2))
        }
        return line
    }

    private static func isOrderedLine(_ line: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: #"^\d+[.)]\s+"#) else { return false }
        let range = NSRange(location: 0, length: line.utf16.count)
        return regex.firstMatch(in: line, range: range) != nil
    }

    private static let inlineRegex: NSRegularExpression? = {
        let pattern = #"(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\([^)]+\)|https?://[^\s)<>]+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|(?:[a-z0-9-]+\.)*kitebase\.example(?:/[^\s.,;!?)]*)?)"#
        return try? NSRegularExpression(pattern: pattern)
    }()

    private static func renderInline(_ text: String, bold: Bool = false) -> AttributedString {
        guard let regex = inlineRegex else {
            return styledPlain(text, bold: bold)
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var output = AttributedString()
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let plain = nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                output.append(styledPlain(plain, bold: bold))
            }

            let token = nsText.substring(with: match.range)
            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let codeText = String(token.dropFirst().dropLast())
                var attr = AttributedString(" \(codeText) ")
                attr.font = .system(size: 12.5, weight: .regular, design: .monospaced)
                attr.foregroundColor = KBTheme.ink
                attr.backgroundColor = KBTheme.subtle
                output.append(attr)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                output.append(renderInline(inner, bold: true))
            } else if token.hasPrefix("["),
                      let midRange = token.range(of: "]("),
                      token.hasSuffix(")") {
                let label = String(token[token.index(after: token.startIndex)..<midRange.lowerBound])
                var attr = AttributedString(label)
                attr.font = .system(size: 14.5, weight: bold ? .semibold : .regular)
                attr.foregroundColor = KBTheme.accent
                attr.underlineStyle = .single
                output.append(attr)
            } else {
                var attr = AttributedString(token)
                attr.font = .system(size: 14.5, weight: bold ? .semibold : .regular)
                attr.foregroundColor = KBTheme.accent
                attr.underlineStyle = .single
                output.append(attr)
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            output.append(styledPlain(tail, bold: bold))
        }

        return output
    }

    private static func styledPlain(_ text: String, bold: Bool) -> AttributedString {
        var attr = AttributedString(text)
        attr.font = .system(size: 14.5, weight: bold ? .semibold : .regular)
        attr.foregroundColor = KBTheme.ink
        return attr
    }
}
