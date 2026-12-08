import SwiftUI

enum MarkdownRenderer {
    static func render(_ raw: String) -> AttributedString {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result = AttributedString()
        var i = 0
        var hasWrittenBlock = false

        func appendBreak(_ text: String) {
            result.append(AttributedString(text))
        }

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                i += 1
                continue
            }

            if hasWrittenBlock {
                appendBreak("\n\n")
            }

            // Bullet list
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                var firstItem = true
                while i < lines.count {
                    let itemLine = lines[i].trimmingCharacters(in: .whitespaces)
                    let stripped: String?
                    if itemLine.hasPrefix("- ") {
                        stripped = String(itemLine.dropFirst(2))
                    } else if itemLine.hasPrefix("* ") {
                        stripped = String(itemLine.dropFirst(2))
                    } else if itemLine.hasPrefix("• ") {
                        stripped = String(itemLine.dropFirst(2))
                    } else {
                        stripped = nil
                    }
                    guard let content = stripped else { break }
                    if !firstItem {
                        appendBreak("\n")
                    }
                    var bullet = AttributedString("• ")
                    bullet.foregroundColor = Theme.ink
                    bullet.font = .system(size: 14.5, weight: .semibold)
                    result.append(bullet)
                    result.append(renderInline(content))
                    firstItem = false
                    i += 1
                }
                hasWrittenBlock = true
                continue
            }

            // Numbered list
            if let numRange = trimmed.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
                var firstItem = true
                while i < lines.count {
                    let itemLine = lines[i].trimmingCharacters(in: .whitespaces)
                    guard let match = itemLine.range(of: #"^\d+\.\s+"#, options: .regularExpression) else {
                        break
                    }
                    if !firstItem {
                        appendBreak("\n")
                    }
                    let prefixStr = String(itemLine[match])
                    let content = String(itemLine[match.upperBound...])
                    var prefixAttr = AttributedString(prefixStr)
                    prefixAttr.font = .system(size: 14.5, weight: .medium)
                    prefixAttr.foregroundColor = Theme.ink
                    result.append(prefixAttr)
                    result.append(renderInline(content))
                    firstItem = false
                    i += 1
                }
                _ = numRange
                hasWrittenBlock = true
                continue
            }

            // Heading -> bold line
            if let hRange = trimmed.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                let headingText = String(trimmed[hRange.upperBound...])
                var heading = renderInline(headingText)
                heading.font = .system(size: 14.5, weight: .semibold)
                result.append(heading)
                hasWrittenBlock = true
                i += 1
                continue
            }

            // Paragraph
            var paraLines: [String] = []
            while i < lines.count {
                let current = lines[i].trimmingCharacters(in: .whitespaces)
                if current.isEmpty
                    || current.hasPrefix("- ")
                    || current.hasPrefix("* ")
                    || current.hasPrefix("• ")
                    || current.range(of: #"^\d+\.\s+"#, options: .regularExpression) != nil
                    || current.range(of: #"^#{1,6}\s+"#, options: .regularExpression) != nil
                {
                    break
                }
                paraLines.append(current)
                i += 1
            }
            result.append(renderInline(paraLines.joined(separator: " ")))
            hasWrittenBlock = true
        }

        return result
    }

    private static let tokenRegex: NSRegularExpression = {
        let pattern =
            #"(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\([^)]+\)|https?://[^\s)>,]+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|(?:[a-z0-9-]+\.)?kitebase\.example(?:/[^\s)>,.]*)?)"#
        return try! NSRegularExpression(pattern: pattern, options: [])
    }()

    private static func renderInline(_ text: String, baseBold: Bool = false) -> AttributedString {
        let nsText = text as NSString
        let matches = tokenRegex.matches(
            in: text,
            options: [],
            range: NSRange(location: 0, length: nsText.length)
        )

        var out = AttributedString()
        var cursor = 0

        func plainSegment(_ str: String) -> AttributedString {
            var a = AttributedString(str)
            a.font = .system(size: 14.5, weight: baseBold ? .semibold : .regular)
            a.foregroundColor = Theme.ink
            return a
        }

        for match in matches {
            let range = match.range
            if range.location > cursor {
                let before = nsText.substring(with: NSRange(location: cursor, length: range.location - cursor))
                out.append(plainSegment(before))
            }

            let token = nsText.substring(with: range)
            if token.hasPrefix("`"), token.hasSuffix("`"), token.count >= 2 {
                let inner = String(token.dropFirst().dropLast())
                var code = AttributedString(" \(inner) ")
                code.font = .system(size: 12.5, weight: .regular, design: .monospaced)
                code.foregroundColor = Theme.ink
                code.backgroundColor = Theme.subtle
                out.append(code)
            } else if token.hasPrefix("**"), token.hasSuffix("**"), token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                out.append(renderInline(inner, baseBold: true))
            } else if token.hasPrefix("["),
                      let split = token.range(of: "]("),
                      token.hasSuffix(")")
            {
                let label = String(token[token.index(after: token.startIndex)..<split.lowerBound])
                let rawHref = String(token[split.upperBound..<token.index(before: token.endIndex)])
                let urlStr = (rawHref.hasPrefix("http://") || rawHref.hasPrefix("https://") || rawHref.hasPrefix("mailto:"))
                    ? rawHref
                    : "https://\(rawHref)"
                var linkAttr = AttributedString(label)
                linkAttr.font = .system(size: 14.5, weight: baseBold ? .semibold : .regular)
                linkAttr.foregroundColor = Theme.accent
                linkAttr.underlineStyle = .single
                if let url = URL(string: urlStr) {
                    linkAttr.link = url
                }
                out.append(linkAttr)
            } else if token.contains("@") {
                var emailAttr = AttributedString(token)
                emailAttr.font = .system(size: 14.5, weight: baseBold ? .semibold : .regular)
                emailAttr.foregroundColor = Theme.accent
                emailAttr.underlineStyle = .single
                if let url = URL(string: "mailto:\(token)") {
                    emailAttr.link = url
                }
                out.append(emailAttr)
            } else {
                let urlStr = (token.hasPrefix("http://") || token.hasPrefix("https://"))
                    ? token
                    : "https://\(token)"
                var linkAttr = AttributedString(token)
                linkAttr.font = .system(size: 14.5, weight: baseBold ? .semibold : .regular)
                linkAttr.foregroundColor = Theme.accent
                linkAttr.underlineStyle = .single
                if let url = URL(string: urlStr) {
                    linkAttr.link = url
                }
                out.append(linkAttr)
            }

            cursor = range.location + range.length
        }

        if cursor < nsText.length {
            out.append(plainSegment(nsText.substring(from: cursor)))
        }

        return out
    }
}
