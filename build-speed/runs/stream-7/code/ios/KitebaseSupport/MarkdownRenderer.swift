import SwiftUI
import UIKit

enum KBMarkdownRenderer {
    /// Converts Markdown (paragraphs, bold, bullet/numbered lists, inline code, links/emails)
    /// into a single AttributedString so SwiftUI renders rich formatting inside a single Text
    /// element that XCUITest reads cleanly under one accessibilityIdentifier.
    static func render(_ raw: String) -> AttributedString {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let lines = normalized.components(separatedBy: "\n")
        var formattedLines: [String] = []
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let content = String(trimmed.dropFirst(2))
                formattedLines.append("• \(content)")
            } else if trimmed.hasPrefix("### ") {
                formattedLines.append("**\(trimmed.dropFirst(4))**")
            } else if trimmed.hasPrefix("## ") {
                formattedLines.append("**\(trimmed.dropFirst(3))**")
            } else if trimmed.hasPrefix("# ") {
                formattedLines.append("**\(trimmed.dropFirst(2))**")
            } else {
                formattedLines.append(line)
            }
            i += 1
        }

        let joined = formattedLines.joined(separator: "\n")

        var result = AttributedString()
        let outputLines = joined.components(separatedBy: "\n")
        for (idx, line) in outputLines.enumerated() {
            if idx > 0 {
                result.append(AttributedString("\n"))
            }
            if line.isEmpty {
                continue
            }
            result.append(renderInline(line))
        }

        return result
    }

    private static func renderInline(_ line: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        var attributed: AttributedString
        if let parsed = try? AttributedString(markdown: line, options: options) {
            attributed = parsed
        } else {
            attributed = AttributedString(line)
        }

        let baseFont = Font.system(size: 14, weight: .regular)
        let boldFont = Font.system(size: 14, weight: .semibold)
        let monoFont = Font.system(size: 12.5, weight: .regular, design: .monospaced)

        for run in attributed.runs {
            let range = run.range
            if let inlineIntent = run.inlinePresentationIntent {
                if inlineIntent.contains(.code) {
                    attributed[range].font = monoFont
                    attributed[range].backgroundColor = KBColor.subtle
                    attributed[range].foregroundColor = KBColor.ink
                    continue
                }
                if inlineIntent.contains(.stronglyEmphasized) {
                    attributed[range].font = boldFont
                    attributed[range].foregroundColor = KBColor.ink
                } else {
                    attributed[range].font = baseFont
                    attributed[range].foregroundColor = KBColor.ink
                }
            } else {
                attributed[range].font = baseFont
                attributed[range].foregroundColor = KBColor.ink
            }

            if run.link != nil {
                attributed[range].foregroundColor = KBColor.accent
                attributed[range].underlineStyle = .single
            }
        }

        // Highlight bare emails and kitebase.example links as accented underlined text
        let fullText = String(attributed.characters)
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let nsRange = NSRange(fullText.startIndex..<fullText.endIndex, in: fullText)
            for match in detector.matches(in: fullText, options: [], range: nsRange) {
                guard let stringRange = Range(match.range, in: fullText),
                      let lower = AttributedString.Index(stringRange.lowerBound, within: attributed),
                      let upper = AttributedString.Index(stringRange.upperBound, within: attributed) else {
                    continue
                }
                let attrRange = lower..<upper
                attributed[attrRange].foregroundColor = KBColor.accent
                attributed[attrRange].underlineStyle = .single
                if let url = match.url {
                    attributed[attrRange].link = url
                }
            }
        }

        return attributed
    }
}
