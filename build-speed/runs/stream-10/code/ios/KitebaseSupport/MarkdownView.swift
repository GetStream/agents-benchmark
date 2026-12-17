import Foundation
import SwiftUI

struct MarkdownReplyText: View {
    let markdown: String
    let isFinalized: Bool

    var body: some View {
        let rendered = Self.buildAttributedString(from: markdown)
        let textView = Text(rendered)
            .font(.system(size: 14, weight: .regular))
            .foregroundColor(KitebaseTheme.ink)
            .lineSpacing(4)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)

        if isFinalized {
            textView.accessibilityIdentifier("assistantMessage")
        } else {
            textView
        }
    }

    static func buildAttributedString(from raw: String) -> AttributedString {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let lines = normalized.components(separatedBy: "\n")
        var result = AttributedString()
        var needsSeparator = false
        var previousWasBlank = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                previousWasBlank = true
                continue
            }

            if needsSeparator {
                result.append(AttributedString(previousWasBlank ? "\n\n" : "\n"))
            }
            previousWasBlank = false
            needsSeparator = true

            // Heading (# .. ###)
            if let headingRange = trimmed.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                let headingText = String(trimmed[headingRange.upperBound...])
                var attr = parseInline(headingText)
                attr.font = .system(size: 14.5, weight: .semibold)
                result.append(attr)
                continue
            }

            // Bullet list item (- or * or •)
            if let bulletRange = trimmed.range(of: #"^[-*•]\s+"#, options: .regularExpression) {
                let itemText = String(trimmed[bulletRange.upperBound...])
                var prefix = AttributedString("•  ")
                prefix.font = .system(size: 14, weight: .semibold)
                prefix.foregroundColor = KitebaseTheme.ink
                result.append(prefix)
                result.append(parseInline(itemText))
                continue
            }

            // Numbered list item (1. )
            if let numRange = trimmed.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
                let numPrefix = String(trimmed[numRange])
                let itemText = String(trimmed[numRange.upperBound...])
                var prefix = AttributedString(numPrefix)
                prefix.font = .system(size: 14, weight: .semibold)
                prefix.foregroundColor = KitebaseTheme.ink
                result.append(prefix)
                result.append(parseInline(itemText))
                continue
            }

            result.append(parseInline(trimmed))
        }

        return result
    }

    private static func parseInline(_ text: String) -> AttributedString {
        // Parse inline markdown via Foundation's AttributedString(markdown:) and apply Kitebase design styling.
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        var attr: AttributedString
        if let parsed = try? AttributedString(markdown: text, options: options) {
            attr = parsed
        } else {
            attr = AttributedString(text)
        }

        // Style inline presentation intents (bold, italic, inline code) and markdown links.
        for run in attr.runs {
            let range = run.range
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) {
                    attr[range].font = .system(size: 12.5, design: .monospaced)
                    attr[range].backgroundColor = KitebaseTheme.subtle
                    attr[range].foregroundColor = KitebaseTheme.ink
                } else if intent.contains(.stronglyEmphasized) && intent.contains(.emphasized) {
                    attr[range].font = .system(size: 14, weight: .semibold).italic()
                } else if intent.contains(.stronglyEmphasized) {
                    attr[range].font = .system(size: 14, weight: .semibold)
                } else if intent.contains(.emphasized) {
                    attr[range].font = .system(size: 14).italic()
                }
            }
            if run.link != nil {
                attr[range].foregroundColor = KitebaseTheme.accent
                attr[range].underlineStyle = .single
            }
        }

        // Auto-style bare email addresses and kitebase.example URLs that weren't explicit Markdown links.
        let plain = String(attr.characters)
        let pattern = #"(?:https?://[^\s\)\],;]+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|(?:[a-z0-9-]+\.)?kitebase\.example(?:/[^\s\)\],;.]*)?)"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            let nsRange = NSRange(plain.startIndex..., in: plain)
            for match in regex.matches(in: plain, range: nsRange) {
                guard let strRange = Range(match.range, in: plain) else { continue }
                let matched = String(plain[strRange])
                guard let lower = AttributedString.Index(strRange.lowerBound, within: attr),
                      let upper = AttributedString.Index(strRange.upperBound, within: attr)
                else { continue }
                let attrRange = lower..<upper
                // Don't restyle inline code spans.
                if attr[attrRange].inlinePresentationIntent?.contains(.code) == true {
                    continue
                }
                attr[attrRange].foregroundColor = KitebaseTheme.accent
                attr[attrRange].underlineStyle = .single
                if attr[attrRange].link == nil {
                    if matched.contains("@"), let url = URL(string: "mailto:\(matched)") {
                        attr[attrRange].link = url
                    } else if matched.hasPrefix("http"), let url = URL(string: matched) {
                        attr[attrRange].link = url
                    } else if let url = URL(string: "https://\(matched)") {
                        attr[attrRange].link = url
                    }
                }
            }
        }

        return attr
    }
}
