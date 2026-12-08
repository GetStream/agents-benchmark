import SwiftUI

enum MarkdownFormatter {
    static func attributedString(from raw: String) -> AttributedString {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result = AttributedString()
        var i = 0
        var needsSpacing = false

        func appendBlock(_ block: AttributedString, isListLine: Bool = false) {
            if needsSpacing {
                result.append(AttributedString(isListLine ? "\n" : "\n\n"))
            }
            result.append(block)
            needsSpacing = true
        }

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Bullet list items
            if let bulletRange = trimmed.range(of: #"^[-*•]\s+"#, options: .regularExpression) {
                var firstInList = true
                while i < lines.count {
                    let current = lines[i].trimmingCharacters(in: .whitespaces)
                    guard let range = current.range(of: #"^[-*•]\s+"#, options: .regularExpression) else {
                        break
                    }
                    let itemText = String(current[range.upperBound...])
                    var lineAttr = AttributedString("•  ")
                    lineAttr.font = .system(size: 14.5, weight: .regular)
                    lineAttr.foregroundColor = Theme.ink
                    lineAttr.append(parseInline(itemText))
                    appendBlock(lineAttr, isListLine: !firstInList)
                    firstInList = false
                    i += 1
                }
                continue
            }

            // Numbered list items
            if trimmed.range(of: #"^\d+\.\s+"#, options: .regularExpression) != nil {
                var firstInList = true
                while i < lines.count {
                    let current = lines[i].trimmingCharacters(in: .whitespaces)
                    guard let match = current.range(of: #"^(\d+\.)\s+"#, options: .regularExpression) else {
                        break
                    }
                    let prefix = String(current[match]).trimmingCharacters(in: .whitespaces) + " "
                    let itemText = String(current[match.upperBound...])
                    var lineAttr = AttributedString(prefix)
                    lineAttr.font = .system(size: 14.5, weight: .semibold)
                    lineAttr.foregroundColor = Theme.ink
                    lineAttr.append(parseInline(itemText))
                    appendBlock(lineAttr, isListLine: !firstInList)
                    firstInList = false
                    i += 1
                }
                continue
            }

            // Heading
            if let headingRange = trimmed.range(of: #"^#{1,4}\s+"#, options: .regularExpression) {
                let headingText = String(trimmed[headingRange.upperBound...])
                var attr = parseInline(headingText, baseBold: true)
                attr.font = .system(size: 14.5, weight: .semibold)
                appendBlock(attr)
                i += 1
                continue
            }

            // Regular paragraph
            var paraLines: [String] = []
            while i < lines.count {
                let cur = lines[i].trimmingCharacters(in: .whitespaces)
                if cur.isEmpty ||
                    cur.range(of: #"^[-*•]\s+"#, options: .regularExpression) != nil ||
                    cur.range(of: #"^\d+\.\s+"#, options: .regularExpression) != nil ||
                    cur.range(of: #"^#{1,4}\s+"#, options: .regularExpression) != nil {
                    break
                }
                paraLines.append(cur)
                i += 1
            }

            var paraAttr = AttributedString()
            for (idx, pl) in paraLines.enumerated() {
                if idx > 0 {
                    paraAttr.append(AttributedString("\n"))
                }
                paraAttr.append(parseInline(pl))
            }
            appendBlock(paraAttr)
        }

        if result.characters.isEmpty {
            var fallback = AttributedString(raw)
            fallback.font = .system(size: 14.5)
            fallback.foregroundColor = Theme.ink
            return fallback
        }

        return result
    }

    private static let inlineRegex: NSRegularExpression = {
        let pattern = #"(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\([^)]+\)|https?://[^\s<)]+|[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}|(?<!\*)\*[^*\n]+\*(?!\*))"#
        return try! NSRegularExpression(pattern: pattern, options: [])
    }()

    private static func parseInline(_ text: String, baseBold: Bool = false) -> AttributedString {
        var result = AttributedString()
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let matches = inlineRegex.matches(in: text, options: [], range: fullRange)

        var lastLocation = 0
        for match in matches {
            let matchRange = match.range
            if matchRange.location > lastLocation {
                let plain = nsText.substring(with: NSRange(location: lastLocation, length: matchRange.location - lastLocation))
                var chunk = AttributedString(plain)
                chunk.font = .system(size: 14.5, weight: baseBold ? .semibold : .regular)
                chunk.foregroundColor = Theme.ink
                result.append(chunk)
            }

            let token = nsText.substring(with: matchRange)
            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let inner = String(token.dropFirst().dropLast())
                var codeAttr = AttributedString(" \(inner) ")
                codeAttr.font = .system(size: 12.5, design: .monospaced)
                codeAttr.foregroundColor = Theme.ink
                codeAttr.backgroundColor = Theme.subtle
                result.append(codeAttr)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                result.append(parseInline(inner, baseBold: true))
            } else if token.hasPrefix("*") && token.hasSuffix("*") && token.count >= 2 {
                let inner = String(token.dropFirst().dropLast())
                var italicAttr = AttributedString(inner)
                italicAttr.font = .system(size: 14.5).italic()
                italicAttr.foregroundColor = Theme.ink
                result.append(italicAttr)
            } else if token.hasPrefix("["),
                      let split = token.range(of: "]("),
                      token.hasSuffix(")") {
                let label = String(token[token.index(after: token.startIndex)..<split.lowerBound])
                let urlStr = String(token[split.upperBound..<token.index(before: token.endIndex)])
                var linkAttr = AttributedString(label)
                linkAttr.font = .system(size: 14.5, weight: baseBold ? .semibold : .regular)
                linkAttr.foregroundColor = Theme.accent
                linkAttr.underlineStyle = .single
                if let url = URL(string: urlStr) {
                    linkAttr.link = url
                }
                result.append(linkAttr)
            } else if token.hasPrefix("http://") || token.hasPrefix("https://") {
                var linkAttr = AttributedString(token)
                linkAttr.font = .system(size: 14.5, weight: baseBold ? .semibold : .regular)
                linkAttr.foregroundColor = Theme.accent
                linkAttr.underlineStyle = .single
                if let url = URL(string: token) {
                    linkAttr.link = url
                }
                result.append(linkAttr)
            } else if token.contains("@") {
                var emailAttr = AttributedString(token)
                emailAttr.font = .system(size: 14.5, weight: baseBold ? .semibold : .regular)
                emailAttr.foregroundColor = Theme.accent
                emailAttr.underlineStyle = .single
                if let url = URL(string: "mailto:\(token)") {
                    emailAttr.link = url
                }
                result.append(emailAttr)
            } else {
                var chunk = AttributedString(token)
                chunk.font = .system(size: 14.5, weight: baseBold ? .semibold : .regular)
                chunk.foregroundColor = Theme.ink
                result.append(chunk)
            }

            lastLocation = matchRange.location + matchRange.length
        }

        if lastLocation < nsText.length {
            let tail = nsText.substring(from: lastLocation)
            var chunk = AttributedString(tail)
            chunk.font = .system(size: 14.5, weight: baseBold ? .semibold : .regular)
            chunk.foregroundColor = Theme.ink
            result.append(chunk)
        }

        return result
    }
}
