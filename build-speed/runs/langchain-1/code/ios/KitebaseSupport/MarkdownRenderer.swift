import SwiftUI

enum MarkdownRenderer {
    private static let inlineRegex: NSRegularExpression = {
        let pattern = #"(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\([^)]+\)|https?://[^\s)>,]+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|(?:[A-Za-z0-9-]+\.)*kitebase\.example(?:/[^\s)>,.]*)?|\*[^*\n]+\*)"#
        return try! NSRegularExpression(pattern: pattern, options: [])
    }()

    static func render(_ raw: String) -> AttributedString {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var output = AttributedString()
        var index = 0
        var hasContent = false

        func appendSeparator(_ sep: String) {
            if hasContent {
                output.append(AttributedString(sep))
            }
            hasContent = true
        }

        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                index += 1
                continue
            }

            // Headings
            if let range = trimmed.range(of: #"^#{1,3}\s+"#, options: .regularExpression) {
                appendSeparator("\n\n")
                let headingText = String(trimmed[range.upperBound...])
                var attr = renderInline(headingText, boldDefault: true)
                attr.foregroundColor = Theme.ink
                output.append(attr)
                index += 1
                continue
            }

            // Unordered list
            if trimmed.range(of: #"^[-*•]\s+"#, options: .regularExpression) != nil {
                appendSeparator("\n\n")
                var firstItem = true
                while index < lines.count {
                    let itemLine = lines[index].trimmingCharacters(in: .whitespaces)
                    guard let range = itemLine.range(of: #"^[-*•]\s+"#, options: .regularExpression) else {
                        break
                    }
                    if !firstItem {
                        output.append(AttributedString("\n"))
                    }
                    firstItem = false
                    var bullet = AttributedString("•  ")
                    bullet.font = .system(size: 14, weight: .semibold)
                    bullet.foregroundColor = Theme.ink
                    output.append(bullet)
                    output.append(renderInline(String(itemLine[range.upperBound...])))
                    index += 1
                }
                continue
            }

            // Ordered list
            if trimmed.range(of: #"^\d+\.\s+"#, options: .regularExpression) != nil {
                appendSeparator("\n\n")
                var firstItem = true
                while index < lines.count {
                    let itemLine = lines[index].trimmingCharacters(in: .whitespaces)
                    guard let range = itemLine.range(of: #"^(\d+\.)\s+"#, options: .regularExpression) else {
                        break
                    }
                    if !firstItem {
                        output.append(AttributedString("\n"))
                    }
                    firstItem = false
                    let prefix = String(itemLine[range])
                    var numAttr = AttributedString(prefix)
                    numAttr.font = .system(size: 14, weight: .medium)
                    numAttr.foregroundColor = Theme.ink
                    output.append(numAttr)
                    output.append(renderInline(String(itemLine[range.upperBound...])))
                    index += 1
                }
                continue
            }

            // Paragraph
            var paraLines: [String] = []
            while index < lines.count {
                let l = lines[index].trimmingCharacters(in: .whitespaces)
                if l.isEmpty
                    || l.range(of: #"^[-*•]\s+"#, options: .regularExpression) != nil
                    || l.range(of: #"^\d+\.\s+"#, options: .regularExpression) != nil
                    || l.range(of: #"^#{1,3}\s+"#, options: .regularExpression) != nil
                {
                    break
                }
                paraLines.append(l)
                index += 1
            }

            appendSeparator("\n\n")
            output.append(renderInline(paraLines.joined(separator: " ")))
        }

        return output
    }

    private static func renderInline(_ text: String, boldDefault: Bool = false) -> AttributedString {
        var result = AttributedString()
        let nsText = text as NSString
        let matches = inlineRegex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        var cursor = 0

        func plainSegment(_ s: String) -> AttributedString {
            var a = AttributedString(s)
            a.font = .system(size: 14, weight: boldDefault ? .semibold : .regular)
            a.foregroundColor = Theme.ink
            return a
        }

        for match in matches {
            if match.range.location > cursor {
                let prefix = nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                result.append(plainSegment(prefix))
            }

            let token = nsText.substring(with: match.range)
            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let code = String(token.dropFirst().dropLast())
                var a = AttributedString(" \(code) ")
                a.font = .system(size: 12.5, weight: .regular, design: .monospaced)
                a.foregroundColor = Theme.ink
                a.backgroundColor = Theme.subtle
                result.append(a)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                result.append(renderInline(inner, boldDefault: true))
            } else if token.hasPrefix("*") && token.hasSuffix("*") && token.count >= 2 {
                let inner = String(token.dropFirst().dropLast())
                var a = AttributedString(inner)
                a.font = .system(size: 14).italic()
                a.foregroundColor = Theme.ink
                result.append(a)
            } else if token.hasPrefix("["), let closeBracket = token.firstIndex(of: "]"),
                      let openParen = token.index(closeBracket, offsetBy: 1, limitedBy: token.endIndex),
                      openParen < token.endIndex, token[openParen] == "(" {
                let label = String(token[token.index(after: token.startIndex)..<closeBracket])
                var a = AttributedString(label)
                a.font = .system(size: 14, weight: boldDefault ? .semibold : .regular)
                a.foregroundColor = Theme.accent
                a.underlineStyle = .single
                result.append(a)
            } else {
                var a = AttributedString(token)
                a.font = .system(size: 14, weight: boldDefault ? .semibold : .regular)
                a.foregroundColor = Theme.accent
                a.underlineStyle = .single
                result.append(a)
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < nsText.length {
            let suffix = nsText.substring(from: cursor)
            result.append(plainSegment(suffix))
        }

        return result
    }
}
