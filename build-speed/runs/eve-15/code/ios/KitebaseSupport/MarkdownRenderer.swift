import Foundation
import SwiftUI

enum MarkdownRenderer {
    static func render(_ raw: String) -> AttributedString {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result = AttributedString()
        var previousWasEmpty = true

        for (index, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !previousWasEmpty && index < lines.count - 1 {
                    result.append(AttributedString("\n\n"))
                    previousWasEmpty = true
                }
                continue
            }

            if !previousWasEmpty {
                result.append(AttributedString("\n"))
            }
            previousWasEmpty = false

            if let heading = matchHeading(trimmed) {
                var attr = renderInline(heading)
                attr.font = .system(size: 14.5, weight: .semibold)
                result.append(attr)
            } else if let bullet = matchBullet(trimmed) {
                var bulletPrefix = AttributedString("•  ")
                bulletPrefix.font = .system(size: 14.5, weight: .semibold)
                bulletPrefix.foregroundColor = Theme.ink
                result.append(bulletPrefix)
                result.append(renderInline(bullet))
            } else if let (num, item) = matchOrdered(trimmed) {
                var numPrefix = AttributedString("\(num). ")
                numPrefix.font = .system(size: 14.5, weight: .medium)
                numPrefix.foregroundColor = Theme.ink
                result.append(numPrefix)
                result.append(renderInline(item))
            } else {
                result.append(renderInline(trimmed))
            }
        }

        return result
    }

    private static func matchHeading(_ line: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "^#{1,4}\\s+(.+)$") else { return nil }
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let contentRange = Range(match.range(at: 1), in: line) else { return nil }
        return String(line[contentRange]).trimmingCharacters(in: .whitespaces)
    }

    private static func matchBullet(_ line: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "^[-*•]\\s+(.+)$") else { return nil }
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let contentRange = Range(match.range(at: 1), in: line) else { return nil }
        return String(line[contentRange])
    }

    private static func matchOrdered(_ line: String) -> (String, String)? {
        guard let regex = try? NSRegularExpression(pattern: "^(\\d+)\\.\\s+(.+)$") else { return nil }
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let numRange = Range(match.range(at: 1), in: line),
              let itemRange = Range(match.range(at: 2), in: line) else { return nil }
        return (String(line[numRange]), String(line[itemRange]))
    }

    private static func renderInline(_ text: String, bold: Bool = false, italic: Bool = false) -> AttributedString {
        let pattern = "`([^`]+)`|\\[([^\\]]+)\\]\\(([^)\\s]+)\\)|\\*\\*([^*]+)\\*\\*|\\*([^*]+)\\*|(https?://[^\\s<>()]+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}|kitebase\\.example(?:/[^\\s<>().,;:!?]*)?)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return plainChunk(text, bold: bold, italic: italic)
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var output = AttributedString()
        var currentLoc = 0

        for match in matches {
            if match.range.location > currentLoc {
                let prefix = nsText.substring(with: NSRange(location: currentLoc, length: match.range.location - currentLoc))
                output.append(plainChunk(prefix, bold: bold, italic: italic))
            }

            if match.range(at: 1).location != NSNotFound {
                let codeText = nsText.substring(with: match.range(at: 1))
                var codeAttr = AttributedString(" \(codeText) ")
                codeAttr.font = .system(size: 12.5, weight: .regular, design: .monospaced)
                codeAttr.foregroundColor = Theme.ink
                codeAttr.backgroundColor = Theme.subtle
                output.append(codeAttr)
            } else if match.range(at: 2).location != NSNotFound && match.range(at: 3).location != NSNotFound {
                let label = nsText.substring(with: match.range(at: 2))
                let href = nsText.substring(with: match.range(at: 3))
                var linkAttr = renderInline(label, bold: bold, italic: italic)
                linkAttr.foregroundColor = Theme.accent
                linkAttr.underlineStyle = .single
                if let url = normalizeURL(href) {
                    linkAttr.link = url
                }
                output.append(linkAttr)
            } else if match.range(at: 4).location != NSNotFound {
                let inner = nsText.substring(with: match.range(at: 4))
                output.append(renderInline(inner, bold: true, italic: italic))
            } else if match.range(at: 5).location != NSNotFound {
                let inner = nsText.substring(with: match.range(at: 5))
                output.append(renderInline(inner, bold: bold, italic: true))
            } else if match.range(at: 6).location != NSNotFound {
                var rawLink = nsText.substring(with: match.range(at: 6))
                var trailing = ""
                while let last = rawLink.last, ".,;:!?".contains(last) {
                    trailing = String(last) + trailing
                    rawLink.removeLast()
                }
                var linkAttr = plainChunk(rawLink, bold: bold, italic: italic)
                linkAttr.foregroundColor = Theme.accent
                linkAttr.underlineStyle = .single
                if let url = normalizeURL(rawLink) {
                    linkAttr.link = url
                }
                output.append(linkAttr)
                if !trailing.isEmpty {
                    output.append(plainChunk(trailing, bold: bold, italic: italic))
                }
            }

            currentLoc = match.range.location + match.range.length
        }

        if currentLoc < nsText.length {
            let tail = nsText.substring(from: currentLoc)
            output.append(plainChunk(tail, bold: bold, italic: italic))
        }

        return output
    }

    private static func plainChunk(_ text: String, bold: Bool, italic: Bool) -> AttributedString {
        var attr = AttributedString(text)
        var font: Font = .system(size: 14.5, weight: bold ? .semibold : .regular)
        if italic {
            font = font.italic()
        }
        attr.font = font
        attr.foregroundColor = Theme.ink
        return attr
    }

    private static func normalizeURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") || trimmed.lowercased().hasPrefix("mailto:") {
            return URL(string: trimmed)
        }
        if trimmed.contains("@") && !trimmed.contains("/") {
            return URL(string: "mailto:\(trimmed)")
        }
        return URL(string: "https://\(trimmed)")
    }
}
