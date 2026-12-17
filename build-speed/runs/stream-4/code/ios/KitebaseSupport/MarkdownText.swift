import Foundation
import SwiftUI

enum MarkdownFormatter {
    static func attributedString(from markdown: String) -> AttributedString {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let lines = normalized.components(separatedBy: "\n")
        var result = AttributedString()
        var needsSpacing = false

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !result.characters.isEmpty {
                    needsSpacing = true
                }
                continue
            }

            if !result.characters.isEmpty {
                result.append(AttributedString(needsSpacing ? "\n\n" : "\n"))
                needsSpacing = false
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let itemText = String(trimmed.dropFirst(2))
                var bullet = AttributedString("•  ")
                bullet.font = .system(size: 14, weight: .semibold)
                bullet.foregroundColor = DesignTokens.ink
                result.append(bullet)
                result.append(parseInline(itemText))
            } else if trimmed.hasPrefix("### ") || trimmed.hasPrefix("## ") || trimmed.hasPrefix("# ") {
                let heading = trimmed.replacingOccurrences(of: "^#{1,3}\\s+", with: "", options: .regularExpression)
                var styled = parseInline(heading)
                styled.font = .system(size: 14.5, weight: .semibold)
                result.append(styled)
            } else {
                result.append(parseInline(trimmed))
            }
        }

        return result
    }

    private static func parseInline(_ text: String) -> AttributedString {
        // Use system inline markdown parsing first, then style inline code and links.
        if var parsed = try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            parsed.foregroundColor = DesignTokens.ink
            for run in parsed.runs {
                let range = run.range
                if let presentation = run.inlinePresentationIntent {
                    if presentation.contains(.code) {
                        parsed[range].font = .system(size: 12.5, design: .monospaced)
                        parsed[range].backgroundColor = DesignTokens.subtle
                        parsed[range].foregroundColor = DesignTokens.ink
                    } else if presentation.contains(.stronglyEmphasized) {
                        parsed[range].font = .system(size: 14, weight: .semibold)
                    } else if presentation.contains(.emphasized) {
                        parsed[range].font = .system(size: 14).italic()
                    }
                }
                if run.link != nil {
                    parsed[range].foregroundColor = DesignTokens.accent
                    parsed[range].underlineStyle = .single
                }
            }
            styleBareEmailsAndLinks(in: &parsed)
            return parsed
        }

        var fallback = AttributedString(text)
        fallback.font = .system(size: 14)
        fallback.foregroundColor = DesignTokens.ink
        styleBareEmailsAndLinks(in: &fallback)
        return fallback
    }

    private static func styleBareEmailsAndLinks(in attributed: inout AttributedString) {
        let plain = String(attributed.characters)
        let pattern = #"([a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}|(?<![a-zA-Z0-9@/])(?:[a-z0-9-]+\.)*kitebase\.example(?:/[^\s.,);]*)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }

        let nsRange = NSRange(plain.startIndex..<plain.endIndex, in: plain)
        let matches = regex.matches(in: plain, range: nsRange)
        for match in matches {
            guard let stringRange = Range(match.range, in: plain),
                  let attrRange = Range(stringRange, in: attributed) else {
                continue
            }
            if attributed[attrRange].link == nil {
                let matched = String(plain[stringRange])
                if matched.contains("@"), let url = URL(string: "mailto:\(matched)") {
                    attributed[attrRange].link = url
                } else if let url = URL(string: "https://\(matched)") {
                    attributed[attrRange].link = url
                }
            }
            attributed[attrRange].foregroundColor = DesignTokens.accent
            attributed[attrRange].underlineStyle = .single
        }
    }
}
