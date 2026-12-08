import Foundation
import SwiftUI

enum MarkdownFormatter {
    static func format(_ raw: String) -> AttributedString {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var result = AttributedString()
        var isFirstBlock = true

        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            if !isFirstBlock {
                result.append(AttributedString("\n\n"))
            }
            isFirstBlock = false

            // Headings
            if let heading = stripHeadingPrefix(trimmed) {
                var attr = parseInline(heading, boldBase: true)
                attr.foregroundColor = Theme.ink
                result.append(attr)
                i += 1
                continue
            }

            // Bullet list
            if isBulletLine(line) {
                var firstItem = true
                while i < lines.count && isBulletLine(lines[i]) {
                    if !firstItem {
                        result.append(AttributedString("\n"))
                    }
                    firstItem = false
                    let itemText = stripBulletPrefix(lines[i])
                    var bullet = AttributedString("• ")
                    bullet.font = .system(size: 14.5, weight: .semibold)
                    bullet.foregroundColor = Theme.ink
                    result.append(bullet)
                    result.append(parseInline(itemText, boldBase: false))
                    i += 1
                }
                continue
            }

            // Numbered list
            if isOrderedLine(line) {
                var firstItem = true
                while i < lines.count && isOrderedLine(lines[i]) {
                    if !firstItem {
                        result.append(AttributedString("\n"))
                    }
                    firstItem = false
                    let (prefix, body) = splitOrderedLine(lines[i])
                    var num = AttributedString("\(prefix) ")
                    num.font = .system(size: 14.5, weight: .medium)
                    num.foregroundColor = Theme.ink
                    result.append(num)
                    result.append(parseInline(body, boldBase: false))
                    i += 1
                }
                continue
            }

            // Regular paragraph
            var paraLines: [String] = []
            while i < lines.count {
                let current = lines[i]
                let currentTrimmed = current.trimmingCharacters(in: .whitespaces)
                if currentTrimmed.isEmpty || isBulletLine(current) || isOrderedLine(current) || stripHeadingPrefix(currentTrimmed) != nil {
                    break
                }
                // Skip markdown table divider rows like | --- | --- |
                if isTableDivider(currentTrimmed) {
                    i += 1
                    continue
                }
                if currentTrimmed.hasPrefix("|") && currentTrimmed.hasSuffix("|") {
                    let cells = currentTrimmed
                        .trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                        .split(separator: "|")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                    paraLines.append(cells.joined(separator: " · "))
                } else {
                    paraLines.append(current)
                }
                i += 1
            }

            for (idx, paraLine) in paraLines.enumerated() {
                if idx > 0 {
                    result.append(AttributedString("\n"))
                }
                result.append(parseInline(paraLine, boldBase: false))
            }
        }

        if result.characters.isEmpty {
            var fallback = AttributedString(raw)
            fallback.font = .system(size: 14.5)
            fallback.foregroundColor = Theme.ink
            return fallback
        }

        return result
    }

    private static func isTableDivider(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: "|", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: " ", with: "")
        return stripped.isEmpty && line.contains("-") && line.contains("|")
    }

    private static func stripHeadingPrefix(_ line: String) -> String? {
        guard line.hasPrefix("#") else { return nil }
        let rest = line.drop(while: { $0 == "#" })
        guard rest.first == " " else { return nil }
        return String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
    }

    private static func isBulletLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ")
    }

    private static func stripBulletPrefix(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return String(trimmed.dropFirst(2))
    }

    private static func isOrderedLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let dotIdx = trimmed.firstIndex(where: { $0 == "." || $0 == ")" }) else { return false }
        let digits = trimmed[..<dotIdx]
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return false }
        let after = trimmed.index(after: dotIdx)
        return after < trimmed.endIndex && trimmed[after] == " "
    }

    private static func splitOrderedLine(_ line: String) -> (String, String) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let dotIdx = trimmed.firstIndex(where: { $0 == "." || $0 == ")" }) else {
            return ("", trimmed)
        }
        let nextIdx = trimmed.index(after: dotIdx)
        let prefix = String(trimmed[...dotIdx])
        let body = String(trimmed[nextIdx...]).trimmingCharacters(in: .whitespaces)
        return (prefix, body)
    }

    private static let inlineRegex: NSRegularExpression = {
        let pattern = #"(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\([^)]+\)|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|https?://[^\s)]+)"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static func parseInline(_ text: String, boldBase: Bool) -> AttributedString {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let matches = inlineRegex.matches(in: text, range: fullRange)

        var output = AttributedString()
        var currentLoc = 0

        let baseFont: Font = boldBase ? .system(size: 14.5, weight: .semibold) : .system(size: 14.5)

        for match in matches {
            if match.range.location > currentLoc {
                let plainStr = nsText.substring(with: NSRange(location: currentLoc, length: match.range.location - currentLoc))
                var plain = AttributedString(plainStr)
                plain.font = baseFont
                plain.foregroundColor = Theme.ink
                output.append(plain)
            }

            let token = nsText.substring(with: match.range)

            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let inner = String(token.dropFirst().dropLast())
                var code = AttributedString(" \(inner) ")
                code.font = .system(size: 12.5, design: .monospaced)
                code.foregroundColor = Theme.ink
                code.backgroundColor = Theme.subtle
                output.append(code)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                output.append(parseInline(inner, boldBase: true))
            } else if token.hasPrefix("[") && token.hasSuffix(")") {
                if let sep = token.range(of: "](") {
                    let label = String(token[token.index(after: token.startIndex)..<sep.lowerBound])
                    var link = AttributedString(label)
                    link.font = baseFont
                    link.foregroundColor = Theme.accent
                    link.underlineStyle = .single
                    output.append(link)
                } else {
                    var plain = AttributedString(token)
                    plain.font = baseFont
                    plain.foregroundColor = Theme.ink
                    output.append(plain)
                }
            } else if token.contains("@") || token.hasPrefix("http://") || token.hasPrefix("https://") {
                var link = AttributedString(token)
                link.font = baseFont
                link.foregroundColor = Theme.accent
                link.underlineStyle = .single
                output.append(link)
            } else {
                var plain = AttributedString(token)
                plain.font = baseFont
                plain.foregroundColor = Theme.ink
                output.append(plain)
            }

            currentLoc = match.range.location + match.range.length
        }

        if currentLoc < nsText.length {
            let tail = nsText.substring(from: currentLoc)
            var plain = AttributedString(tail)
            plain.font = baseFont
            plain.foregroundColor = Theme.ink
            output.append(plain)
        }

        return output
    }
}
