import Foundation
import SwiftUI
import UIKit

enum MarkdownFormatter {
    private static let inkUIColor = UIColor(red: 0x1A / 255.0, green: 0x19 / 255.0, blue: 0x18 / 255.0, alpha: 1.0)
    private static let accentUIColor = UIColor(red: 0x1F / 255.0, green: 0x4E / 255.0, blue: 0x5F / 255.0, alpha: 1.0)
    private static let subtleUIColor = UIColor(red: 0xF2 / 255.0, green: 0xEF / 255.0, blue: 0xE9 / 255.0, alpha: 1.0)

    static func format(_ raw: String) -> AttributedString {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var result = AttributedString()
        var needsNewline = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if needsNewline {
                    result.append(AttributedString("\n"))
                }
                continue
            }

            if needsNewline {
                result.append(AttributedString("\n"))
            }
            needsNewline = true

            if trimmed.hasPrefix("### ") || trimmed.hasPrefix("## ") || trimmed.hasPrefix("# ") {
                let heading = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                var part = formatInline(heading, baseBold: true)
                part.foregroundColor = KitebaseTheme.ink
                result.append(part)
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let content = String(trimmed.dropFirst(2))
                var bullet = AttributedString("• ")
                bullet.font = .system(size: 14, weight: .semibold)
                bullet.foregroundColor = KitebaseTheme.ink
                result.append(bullet)
                result.append(formatInline(content))
            } else {
                result.append(formatInline(trimmed))
            }
        }

        return result
    }

    private static func formatInline(_ text: String, baseBold: Bool = false) -> AttributedString {
        let pattern = #"(`[^`]+`)|(\[[^\]]+\]\((https?://[^\s)]+|mailto:[^\s)]+)\))|(\*\*[^*]+\*\*)|([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})|(https?://[^\s<>()]+)|(\b(?:app\.|status\.|developers\.)?kitebase\.example(?:/[^\s.,;:!?)]*)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return plainAttributed(text, bold: baseBold)
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        var out = AttributedString()
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let prefix = nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                out.append(plainAttributed(prefix, bold: baseBold))
            }

            let full = nsText.substring(with: match.range)
            if match.range(at: 1).location != NSNotFound {
                let inner = String(full.dropFirst().dropLast())
                var code = AttributedString(" \(inner) ")
                code.font = .system(size: 12.5, weight: .regular, design: .monospaced)
                code.foregroundColor = Color(uiColor: inkUIColor)
                code.backgroundColor = Color(uiColor: subtleUIColor)
                out.append(code)
            } else if match.range(at: 2).location != NSNotFound,
                      match.range(at: 3).location != NSNotFound {
                let href = nsText.substring(with: match.range(at: 3))
                let labelEnd = full.range(of: "](")?.lowerBound ?? full.endIndex
                let label = String(full[full.index(after: full.startIndex)..<labelEnd])
                out.append(linkAttributed(label: label, urlString: href))
            } else if match.range(at: 4).location != NSNotFound {
                let inner = String(full.dropFirst(2).dropLast(2))
                out.append(formatInline(inner, baseBold: true))
            } else if match.range(at: 5).location != NSNotFound {
                out.append(linkAttributed(label: full, urlString: "mailto:\(full)"))
            } else if match.range(at: 6).location != NSNotFound {
                let trimmedUrl = full.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)"))
                let trailing = String(full.dropFirst(trimmedUrl.count))
                out.append(linkAttributed(label: trimmedUrl, urlString: trimmedUrl))
                if !trailing.isEmpty {
                    out.append(plainAttributed(trailing, bold: baseBold))
                }
            } else if match.range(at: 7).location != NSNotFound {
                out.append(linkAttributed(label: full, urlString: "https://\(full)"))
            } else {
                out.append(plainAttributed(full, bold: baseBold))
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            out.append(plainAttributed(tail, bold: baseBold))
        }

        return out
    }

    private static func plainAttributed(_ text: String, bold: Bool) -> AttributedString {
        var attr = AttributedString(text)
        attr.font = .system(size: 14, weight: bold ? .semibold : .regular)
        attr.foregroundColor = Color(uiColor: inkUIColor)
        return attr
    }

    private static func linkAttributed(label: String, urlString: String) -> AttributedString {
        var attr = AttributedString(label)
        attr.font = .system(size: 14, weight: .regular)
        attr.foregroundColor = Color(uiColor: accentUIColor)
        attr.underlineStyle = .single
        if let url = URL(string: urlString) {
            attr.link = url
        }
        return attr
    }
}
