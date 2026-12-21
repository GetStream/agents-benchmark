import SwiftUI

/// Converts support-prose Markdown (paragraphs, bold, italic, bullet & numbered lists,
/// inline code, links, and emails) into a single styled SwiftUI AttributedString so that
/// assistant replies render richly while remaining a single accessible StaticText element.
enum MarkdownBuilder {
    static func attributedString(from raw: String) -> AttributedString {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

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

            // Headings (# / ## / ###) rendered as bold lines
            if let headingRange = trimmed.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                let headingBody = String(trimmed[headingRange.upperBound...])
                var styled = parseInline(headingBody, baseBold: true)
                styled.foregroundColor = KitebaseTheme.ink
                result.append(styled)
                continue
            }

            // Bullet list items (- or * or •)
            if let bulletRange = trimmed.range(of: #"^[-*•]\s+"#, options: .regularExpression) {
                var bulletPrefix = AttributedString("•  ")
                bulletPrefix.font = .system(size: 14.5, weight: .semibold)
                bulletPrefix.foregroundColor = KitebaseTheme.ink
                result.append(bulletPrefix)
                let itemBody = String(trimmed[bulletRange.upperBound...])
                result.append(parseInline(itemBody, baseBold: false))
                continue
            }

            // Numbered list items (1. , 2. , ...)
            if let numRange = trimmed.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
                let marker = String(trimmed[numRange]).trimmingCharacters(in: .whitespaces) + "  "
                var numPrefix = AttributedString(marker)
                numPrefix.font = .system(size: 14.5, weight: .semibold)
                numPrefix.foregroundColor = KitebaseTheme.ink
                result.append(numPrefix)
                let itemBody = String(trimmed[numRange.upperBound...])
                result.append(parseInline(itemBody, baseBold: false))
                continue
            }

            result.append(parseInline(trimmed, baseBold: false))
        }

        return result
    }

    private static func parseInline(_ text: String, baseBold: Bool) -> AttributedString {
        let prepared = autoLinkBareAddresses(text)
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: true,
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )

        var attr: AttributedString
        if let parsed = try? AttributedString(markdown: prepared, options: options) {
            attr = parsed
        } else {
            attr = AttributedString(text)
        }

        for run in attr.runs {
            let range = run.range
            let intent = run.inlinePresentationIntent ?? []

            if intent.contains(.code) {
                attr[range].font = .system(size: 12.5, weight: .regular, design: .monospaced)
                attr[range].backgroundColor = KitebaseTheme.subtle
                attr[range].foregroundColor = KitebaseTheme.ink
            } else if intent.contains(.stronglyEmphasized) || baseBold {
                attr[range].font = intent.contains(.emphasized)
                    ? .system(size: 14.5, weight: .semibold).italic()
                    : .system(size: 14.5, weight: .semibold)
                attr[range].foregroundColor = KitebaseTheme.ink
            } else if intent.contains(.emphasized) {
                attr[range].font = .system(size: 14.5, weight: .regular).italic()
                attr[range].foregroundColor = KitebaseTheme.ink
            } else {
                attr[range].font = .system(size: 14.5, weight: .regular)
                attr[range].foregroundColor = KitebaseTheme.ink
            }

            if run.link != nil {
                attr[range].foregroundColor = KitebaseTheme.accent
                attr[range].underlineStyle = .single
            }
        }

        return attr
    }

    /// Wraps bare emails and bare kitebase.example URLs outside inline code or existing markdown links.
    private static func autoLinkBareAddresses(_ input: String) -> String {
        let splitRegex = try? NSRegularExpression(pattern: #"`[^`]+`|\[[^\]]+\]\([^)]+\)"#)
        let nsInput = input as NSString
        let fullRange = NSRange(location: 0, length: nsInput.length)
        let matches = splitRegex?.matches(in: input, range: fullRange) ?? []

        var output = ""
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let plain = nsInput.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                output += linkifyPlainSegment(plain)
            }
            output += nsInput.substring(with: match.range)
            cursor = match.range.location + match.range.length
        }

        if cursor < nsInput.length {
            let tail = nsInput.substring(with: NSRange(location: cursor, length: nsInput.length - cursor))
            output += linkifyPlainSegment(tail)
        }

        return output
    }

    private static func linkifyPlainSegment(_ segment: String) -> String {
        var text = segment

        // Bare emails -> [email](mailto:email)
        if let emailRegex = try? NSRegularExpression(
            pattern: #"(?<![\w.-/])([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})(?![\w.-])"#
        ) {
            let range = NSRange(location: 0, length: (text as NSString).length)
            text = emailRegex.stringByReplacingMatches(
                in: text,
                range: range,
                withTemplate: "[$1](mailto:$1)"
            )
        }

        // Bare kitebase.example domains -> [url](https://url)
        if let urlRegex = try? NSRegularExpression(
            pattern: #"(?<![/@\w])((?:[a-z0-9-]+\.)?kitebase\.example(?:/[^\s.,;!?)]*)?)"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(location: 0, length: (text as NSString).length)
            text = urlRegex.stringByReplacingMatches(
                in: text,
                range: range,
                withTemplate: "[$1](https://$1)"
            )
        }

        return text
    }
}
