import SwiftUI

enum MarkdownFormatter {
    static func attributedString(from raw: String) -> AttributedString {
        // Normalize markdown bullet prefixes (`- ` / `* `) into clean bullets while preserving line breaks
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                let s = String(line)
                if s.hasPrefix("- ") {
                    return "• " + s.dropFirst(2)
                }
                if s.hasPrefix("* ") {
                    return "• " + s.dropFirst(2)
                }
                if s.hasPrefix("### ") {
                    return "**" + s.dropFirst(4) + "**"
                }
                if s.hasPrefix("## ") {
                    return "**" + s.dropFirst(3) + "**"
                }
                if s.hasPrefix("# ") {
                    return "**" + s.dropFirst(2) + "**"
                }
                return s
            }
            .joined(separator: "\n")

        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )

        var attr: AttributedString
        do {
            attr = try AttributedString(markdown: normalized, options: options)
        } catch {
            return AttributedString(raw)
        }

        for run in attr.runs {
            let range = run.range
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                attr[range].font = .system(size: 12.5, design: .monospaced)
                attr[range].backgroundColor = KiteTheme.subtle
                attr[range].foregroundColor = KiteTheme.ink
            }
            if run.link != nil {
                attr[range].foregroundColor = KiteTheme.accent
                attr[range].underlineStyle = .single
            }
        }

        // Also highlight bare email addresses and kitebase.example links
        highlightPattern(
            in: &attr,
            pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|(?:[a-z0-9-]+\.)*kitebase\.example(?:/[^\s),.;:!?]*)?"#
        )

        return attr
    }

    private static func highlightPattern(in attr: inout AttributedString, pattern: String) {
        let plain = String(attr.characters)
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return }
        let nsRange = NSRange(plain.startIndex..., in: plain)
        let matches = regex.matches(in: plain, options: [], range: nsRange)

        for match in matches {
            guard let stringRange = Range(match.range, in: plain),
                  let lower = AttributedString.Index(stringRange.lowerBound, within: attr),
                  let upper = AttributedString.Index(stringRange.upperBound, within: attr)
            else {
                continue
            }
            attr[lower..<upper].foregroundColor = KiteTheme.accent
            attr[lower..<upper].underlineStyle = .single
        }
    }
}
