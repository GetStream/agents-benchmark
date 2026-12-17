import Foundation
import SwiftUI

enum MarkdownRenderer {
    static func render(_ raw: String) -> AttributedString {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let lines = normalized.components(separatedBy: "\n")
        var result = AttributedString()
        var previousWasBlank = false
        var hasContent = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if hasContent {
                    previousWasBlank = true
                }
                continue
            }

            if hasContent {
                result.append(AttributedString(previousWasBlank ? "\n\n" : "\n"))
            }
            previousWasBlank = false
            hasContent = true

            if let bulletContent = stripBulletPrefix(trimmed) {
                var bullet = AttributedString("•  ")
                bullet.font = .system(size: 14, weight: .semibold)
                bullet.foregroundColor = KiteTheme.ink
                result.append(bullet)
                result.append(renderInline(bulletContent))
            } else if let (numPrefix, itemContent) = stripNumberedPrefix(trimmed) {
                var prefix = AttributedString(numPrefix + " ")
                prefix.font = .system(size: 14, weight: .medium)
                prefix.foregroundColor = KiteTheme.ink
                result.append(prefix)
                result.append(renderInline(itemContent))
            } else if let headingContent = stripHeadingPrefix(trimmed) {
                var heading = renderInline(headingContent)
                heading.font = .system(size: 14.5, weight: .semibold)
                result.append(heading)
            } else {
                result.append(renderInline(trimmed))
            }
        }

        return result
    }

    private static func stripBulletPrefix(_ line: String) -> String? {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
            return String(line.dropFirst(2))
        }
        return nil
    }

    private static func stripNumberedPrefix(_ line: String) -> (String, String)? {
        guard let dotIdx = line.firstIndex(of: ".") else { return nil }
        let numberPart = line[..<dotIdx]
        guard !numberPart.isEmpty, numberPart.allSatisfy(\.isNumber) else { return nil }
        let afterDot = line.index(after: dotIdx)
        guard afterDot < line.endIndex, line[afterDot] == " " else { return nil }
        let restStart = line.index(after: afterDot)
        return (String(line[...dotIdx]), String(line[restStart...]))
    }

    private static func stripHeadingPrefix(_ line: String) -> String? {
        let hashes = line.prefix { $0 == "#" }
        guard !hashes.isEmpty, hashes.count <= 6 else { return nil }
        let rest = line.dropFirst(hashes.count)
        guard rest.hasPrefix(" ") else { return nil }
        return String(rest.dropFirst())
    }

    private static func renderInline(_ text: String) -> AttributedString {
        let prepared = autoLinkBareURLsAndEmails(text)
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )

        var attr: AttributedString
        if let parsed = try? AttributedString(markdown: prepared, options: options) {
            attr = parsed
        } else {
            attr = AttributedString(text)
        }

        attr.foregroundColor = KiteTheme.ink

        for run in attr.runs {
            let range = run.range
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) {
                    attr[range].font = .system(size: 12.5, weight: .regular, design: .monospaced)
                    attr[range].backgroundColor = KiteTheme.subtle
                    attr[range].foregroundColor = KiteTheme.ink
                } else if intent.contains(.stronglyEmphasized) && intent.contains(.emphasized) {
                    attr[range].font = .system(size: 14, weight: .semibold).italic()
                } else if intent.contains(.stronglyEmphasized) {
                    attr[range].font = .system(size: 14, weight: .semibold)
                } else if intent.contains(.emphasized) {
                    attr[range].font = .system(size: 14, weight: .regular).italic()
                } else {
                    attr[range].font = .system(size: 14, weight: .regular)
                }
            } else {
                attr[range].font = .system(size: 14, weight: .regular)
            }

            if run.link != nil {
                attr[range].foregroundColor = KiteTheme.accent
                attr[range].underlineStyle = .single
            }
        }

        return attr
    }

    private static func autoLinkBareURLsAndEmails(_ input: String) -> String {
        // Split around inline code backticks so we never alter code spans
        let segments = input.components(separatedBy: "`")
        var rebuilt: [String] = []
        for (index, segment) in segments.enumerated() {
            if index % 2 == 1 {
                rebuilt.append(segment)
                continue
            }
            var s = segment
            // Bare email addresses (not already inside mailto: or [...](...))
            if let emailRegex = try? NSRegularExpression(
                pattern: #"(?<![\w:/(\[])([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})(?!\))"#
            ) {
                s = emailRegex.stringByReplacingMatches(
                    in: s,
                    range: NSRange(s.startIndex..., in: s),
                    withTemplate: "[$1](mailto:$1)"
                )
            }
            // Bare kitebase.example/... links
            if let domainRegex = try? NSRegularExpression(
                pattern: #"(?<![@/\w(\[])(kitebase\.example(?:/[\w\-./?%&=+]*)?)(?!\))"#
            ) {
                s = domainRegex.stringByReplacingMatches(
                    in: s,
                    range: NSRange(s.startIndex..., in: s),
                    withTemplate: "[$1](https://$1)"
                )
            }
            rebuilt.append(s)
        }
        return rebuilt.joined(separator: "`")
    }
}
