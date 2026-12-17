import Foundation
import SwiftUI

enum MarkdownRenderer {
    /// Converts support-prose Markdown (bold, italic, bullet/numbered lists, inline code, links/emails)
    /// into a single styled AttributedString suitable for rendering in a SwiftUI Text view.
    static func render(_ raw: String) -> AttributedString {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let lines = normalized.components(separatedBy: "\n")
        var result = AttributedString()
        var pendingBlankLine = false
        var hasWrittenContent = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if hasWrittenContent {
                    pendingBlankLine = true
                }
                continue
            }

            if hasWrittenContent {
                let separator = pendingBlankLine ? "\n\n" : "\n"
                result.append(AttributedString(separator))
            }
            pendingBlankLine = false
            hasWrittenContent = true

            // Strip markdown heading markers like "### Heading" -> bold line
            if let headingMatch = matchHeading(trimmed) {
                var headingAttr = parseInline(headingMatch)
                headingAttr.font = .system(size: 14.5, weight: .semibold)
                result.append(headingAttr)
                continue
            }

            // Bullet list items (- item or * item)
            if let bulletBody = matchBullet(trimmed) {
                var bullet = AttributedString("•  ")
                bullet.font = .system(size: 14, weight: .semibold)
                bullet.foregroundColor = KiteTheme.ink
                result.append(bullet)
                result.append(parseInline(bulletBody))
                continue
            }

            // Numbered list items (1. item)
            if let (numberPrefix, itemBody) = matchNumbered(trimmed) {
                var num = AttributedString("\(numberPrefix) ")
                num.font = .system(size: 14, weight: .semibold)
                num.foregroundColor = KiteTheme.ink
                result.append(num)
                result.append(parseInline(itemBody))
                continue
            }

            // Markdown table separator rows (| --- | --- |) -> skip
            if isTableSeparator(trimmed) {
                continue
            }

            // Markdown table data rows -> clean readable row
            if trimmed.hasPrefix("|") && trimmed.hasSuffix("|") {
                let cells = trimmed
                    .trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                    .components(separatedBy: "|")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                result.append(parseInline(cells.joined(separator: " · ")))
                continue
            }

            result.append(parseInline(trimmed))
        }

        return result
    }

    private static func matchHeading(_ line: String) -> String? {
        guard line.hasPrefix("#") else { return nil }
        var idx = line.startIndex
        while idx < line.endIndex && line[idx] == "#" {
            idx = line.index(after: idx)
        }
        guard idx < line.endIndex && line[idx] == " " else { return nil }
        return String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
    }

    private static func matchBullet(_ line: String) -> String? {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
            return String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private static func matchNumbered(_ line: String) -> (String, String)? {
        guard let dotIdx = line.firstIndex(of: ".") else { return nil }
        let prefix = line[..<dotIdx]
        guard !prefix.isEmpty, prefix.allSatisfy({ $0.isNumber }) else { return nil }
        let afterDot = line.index(after: dotIdx)
        guard afterDot < line.endIndex, line[afterDot] == " " else { return nil }
        let body = String(line[line.index(after: afterDot)...]).trimmingCharacters(in: .whitespaces)
        return ("\(prefix).", body)
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        guard line.contains("-") && line.contains("|") else { return false }
        let allowed = CharacterSet(charactersIn: "|-: ")
        return line.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func parseInline(_ input: String) -> AttributedString {
        let linked = linkifyBareEntities(input)
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace

        var attr: AttributedString
        if let parsed = try? AttributedString(markdown: linked, options: options) {
            attr = parsed
        } else {
            attr = AttributedString(input)
        }

        // Apply base typography and style inline code, bold, italic, and links
        var styled = AttributedString()
        for run in attr.runs {
            let range = run.range
            let rawText = String(attr[range].characters)
            let intent = run.inlinePresentationIntent ?? []

            if intent.contains(.code) {
                var codeAttr = AttributedString("\u{00A0}\(rawText)\u{00A0}")
                codeAttr.font = .system(size: 12.5, design: .monospaced)
                codeAttr.foregroundColor = KiteTheme.ink
                codeAttr.backgroundColor = KiteTheme.subtle
                styled.append(codeAttr)
                continue
            }

            var part = AttributedString(rawText)
            if intent.contains(.stronglyEmphasized) && intent.contains(.emphasized) {
                part.font = .system(size: 14, weight: .semibold).italic()
            } else if intent.contains(.stronglyEmphasized) {
                part.font = .system(size: 14, weight: .semibold)
            } else if intent.contains(.emphasized) {
                part.font = .system(size: 14).italic()
            } else {
                part.font = .system(size: 14, weight: .regular)
            }

            if let link = run.link {
                part.link = link
                part.foregroundColor = KiteTheme.accent
                part.underlineStyle = .single
            } else {
                part.foregroundColor = KiteTheme.ink
            }

            styled.append(part)
        }

        return styled
    }

    private static func linkifyBareEntities(_ text: String) -> String {
        // Split around inline code and existing markdown links so we don't double-wrap them
        let tokenPattern = #"(`[^`]*`|\[[^\]]*\]\([^)]*\))"#
        guard let splitRegex = try? NSRegularExpression(pattern: tokenPattern) else {
            return text
        }
        let nsText = text as NSString
        let matches = splitRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))

        var output = ""
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                let plain = nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                output += linkifyPlainSegment(plain)
            }
            output += nsText.substring(with: match.range)
            cursor = match.range.location + match.range.length
        }
        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            output += linkifyPlainSegment(tail)
        }
        return output
    }

    private static func linkifyPlainSegment(_ segment: String) -> String {
        var s = segment
        // Autolink emails
        if let emailRegex = try? NSRegularExpression(
            pattern: #"(?<![\w/.-])([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})"#
        ) {
            s = emailRegex.stringByReplacingMatches(
                in: s,
                range: NSRange(location: 0, length: (s as NSString).length),
                withTemplate: "[$1](mailto:$1)"
            )
        }
        // Autolink https:// URLs
        if let urlRegex = try? NSRegularExpression(
            pattern: #"(?<!\()(https?://[^\s),;!?]+)"#
        ) {
            s = urlRegex.stringByReplacingMatches(
                in: s,
                range: NSRange(location: 0, length: (s as NSString).length),
                withTemplate: "[$1]($1)"
            )
        }
        // Autolink bare kitebase.example domains
        if let bareRegex = try? NSRegularExpression(
            pattern: #"(?<![@/\w(\[])((?:[a-z0-9-]+\.)*kitebase\.example(?:/[^\s),.;:!?]*)?)"#,
            options: [.caseInsensitive]
        ) {
            s = bareRegex.stringByReplacingMatches(
                in: s,
                range: NSRange(location: 0, length: (s as NSString).length),
                withTemplate: "[$1](https://$1)"
            )
        }
        return s
    }
}
