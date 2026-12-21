import SwiftUI

private enum MarkdownBlock: Identifiable {
    case paragraph(id: Int, text: String)
    case heading(id: Int, text: String)
    case bulletItem(id: Int, text: String)
    case numberedItem(id: Int, number: String, text: String)

    var id: Int {
        switch self {
        case .paragraph(let id, _),
             .heading(let id, _),
             .bulletItem(let id, _),
             .numberedItem(let id, _, _):
            return id
        }
    }
}

struct MarkdownMessageView: View {
    let markdown: String

    private var blocks: [MarkdownBlock] {
        Self.parseBlocks(markdown)
    }

    private var plainAccessibilityText: String {
        Self.stripMarkdown(markdown)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let text):
                    Text(Self.renderInline(text, baseWeight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineSpacing(3.5)
                        .fixedSize(horizontal: false, vertical: true)

                case .paragraph(_, let text):
                    Text(Self.renderInline(text))
                        .foregroundStyle(Theme.ink)
                        .lineSpacing(3.5)
                        .fixedSize(horizontal: false, vertical: true)

                case .bulletItem(_, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text("•")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Text(Self.renderInline(text))
                            .foregroundStyle(Theme.ink)
                            .lineSpacing(3.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 2)

                case .numberedItem(_, let number, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(number).")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(Theme.ink)
                        Text(Self.renderInline(text))
                            .foregroundStyle(Theme.ink)
                            .lineSpacing(3.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 2)
                }
            }
        }
        .tint(Theme.accent)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(plainAccessibilityText)
    }

    private static func parseBlocks(_ raw: String) -> [MarkdownBlock] {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var result: [MarkdownBlock] = []
        var paragraphBuffer: [String] = []
        var nextId = 0

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !joined.isEmpty {
                result.append(.paragraph(id: nextId, text: joined))
                nextId += 1
            }
            paragraphBuffer.removeAll()
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            // Heading (#, ##, ###)
            if let headingRange = trimmed.range(of: #"^#{1,3}\s+"#, options: .regularExpression) {
                flushParagraph()
                let text = String(trimmed[headingRange.upperBound...])
                result.append(.heading(id: nextId, text: text))
                nextId += 1
                continue
            }

            // Bullet list item (- , * , • )
            if let bulletRange = trimmed.range(of: #"^[-*•]\s+"#, options: .regularExpression) {
                flushParagraph()
                let text = String(trimmed[bulletRange.upperBound...])
                result.append(.bulletItem(id: nextId, text: text))
                nextId += 1
                continue
            }

            // Numbered list item (1. , 2. , ...)
            if let match = trimmed.firstMatch(of: /^(\d+)\.\s+(.+)$/) {
                flushParagraph()
                result.append(
                    .numberedItem(
                        id: nextId,
                        number: String(match.1),
                        text: String(match.2)
                    )
                )
                nextId += 1
                continue
            }

            // Markdown table separator row — skip cleanly
            if trimmed.range(of: #"^\|?[\s:-]+\|[\s|:-]*$"#, options: .regularExpression) != nil {
                continue
            }

            // Markdown table row — render cleanly as readable line
            if trimmed.hasPrefix("|") && trimmed.hasSuffix("|") {
                flushParagraph()
                let cells = trimmed
                    .trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                    .components(separatedBy: "|")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                if !cells.isEmpty {
                    result.append(.paragraph(id: nextId, text: cells.joined(separator: " · ")))
                    nextId += 1
                }
                continue
            }

            paragraphBuffer.append(trimmed)
        }
        flushParagraph()
        return result
    }

    private static func preprocessLinks(_ input: String) -> String {
        // Split inline code spans and existing markdown links so we don't double-link them.
        let pattern = #"(`[^`]+`|\[[^\]]+\]\([^)]+\))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))

        var output = ""
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                let plain = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                output += linkifyPlainText(plain)
            }
            output += ns.substring(with: match.range)
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            output += linkifyPlainText(ns.substring(from: cursor))
        }
        return output
    }

    private static func linkifyPlainText(_ text: String) -> String {
        var out = text
        // Bare email addresses
        if let emailRegex = try? NSRegularExpression(pattern: #"\b([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})\b"#) {
            out = emailRegex.stringByReplacingMatches(
                in: out,
                range: NSRange(location: 0, length: (out as NSString).length),
                withTemplate: "[$1](mailto:$1)"
            )
        }
        // Bare kitebase.example URLs (without scheme or @ before them)
        if let domainRegex = try? NSRegularExpression(
            pattern: #"(?<![/@\w])((?:[a-z0-9-]+\.)?kitebase\.example(?:/[^\s.,);:]*)?)"#,
            options: [.caseInsensitive]
        ) {
            out = domainRegex.stringByReplacingMatches(
                in: out,
                range: NSRange(location: 0, length: (out as NSString).length),
                withTemplate: "[$1](https://$1)"
            )
        }
        return out
    }

    private static func renderInline(_ raw: String, baseWeight: Font.Weight = .regular) -> AttributedString {
        let prepared = preprocessLinks(raw)
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        guard var parsed = try? AttributedString(markdown: prepared, options: options) else {
            var fallback = AttributedString(raw)
            fallback.font = .system(size: 14.5, weight: baseWeight)
            return fallback
        }

        // Rebuild into a fresh AttributedString so inline code gets subtle horizontal padding.
        var styled = AttributedString()
        for run in parsed.runs {
            let slice = String(parsed[run.range].characters)
            let presentation = run.inlinePresentationIntent ?? []

            if presentation.contains(.code) {
                var codeAttr = AttributedString("\u{2009}\(slice)\u{2009}")
                codeAttr.font = .system(size: 12.5, weight: .regular, design: .monospaced)
                codeAttr.backgroundColor = Theme.subtle
                codeAttr.foregroundColor = Theme.ink
                styled += codeAttr
            } else {
                var attr = AttributedString(slice)
                let isBold = presentation.contains(.stronglyEmphasized) || baseWeight == .semibold
                let isItalic = presentation.contains(.emphasized)

                if isBold && isItalic {
                    attr.font = .system(size: 14.5, weight: .semibold).italic()
                } else if isBold {
                    attr.font = .system(size: 14.5, weight: .semibold)
                } else if isItalic {
                    attr.font = .system(size: 14.5, weight: baseWeight).italic()
                } else {
                    attr.font = .system(size: 14.5, weight: baseWeight)
                }

                if let link = run.link {
                    attr.link = link
                    attr.foregroundColor = Theme.accent
                    attr.underlineStyle = .single
                } else {
                    attr.foregroundColor = Theme.ink
                }
                styled += attr
            }
        }
        return styled
    }

    private static func stripMarkdown(_ input: String) -> String {
        var text = input
        // Replace markdown links [label](url) with label
        if let linkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^)]+\)"#) {
            text = linkRegex.stringByReplacingMatches(
                in: text,
                range: NSRange(location: 0, length: (text as NSString).length),
                withTemplate: "$1"
            )
        }
        // Remove bold/italic/code markers
        text = text.replacingOccurrences(of: "**", with: "")
        text = text.replacingOccurrences(of: "`", with: "")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
