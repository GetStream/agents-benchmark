import SwiftUI

struct MarkdownTextView: View {
    let markdown: String

    private enum Block: Identifiable {
        case paragraph(id: Int, text: String)
        case bullet(id: Int, text: String)
        case numbered(id: Int, index: String, text: String)

        var id: Int {
            switch self {
            case .paragraph(let id, _), .bullet(let id, _), .numbered(let id, _, _):
                return id
            }
        }
    }

    var body: some View {
        let blocks = Self.parseBlocks(markdown)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                switch block {
                case .paragraph(_, let text):
                    Text(Self.inlineAttributedString(from: text))
                        .font(.system(size: 14.5))
                        .foregroundStyle(KBTheme.ink)
                        .lineSpacing(3.5)
                        .tint(KBTheme.accent)
                        .fixedSize(horizontal: false, vertical: true)

                case .bullet(_, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(KBTheme.ink)
                        Text(Self.inlineAttributedString(from: text))
                            .font(.system(size: 14.5))
                            .foregroundStyle(KBTheme.ink)
                            .lineSpacing(3.5)
                            .tint(KBTheme.accent)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 4)

                case .numbered(_, let index, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(index).")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(KBTheme.inkSecondary)
                        Text(Self.inlineAttributedString(from: text))
                            .font(.system(size: 14.5))
                            .foregroundStyle(KBTheme.ink)
                            .lineSpacing(3.5)
                            .tint(KBTheme.accent)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 4)
                }
            }
        }
    }

    static func plainText(from markdown: String) -> String {
        let blocks = parseBlocks(markdown)
        return blocks.map { block in
            switch block {
            case .paragraph(_, let text):
                return String(inlineAttributedString(from: text).characters)
            case .bullet(_, let text):
                return "• " + String(inlineAttributedString(from: text).characters)
            case .numbered(_, let idx, let text):
                return "\(idx). " + String(inlineAttributedString(from: text).characters)
            }
        }.joined(separator: "\n")
    }

    private static func parseBlocks(_ raw: String) -> [Block] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [Block] = []
        var paragraphBuffer: [String] = []
        var nextID = 0

        func flushParagraph() {
            let joined = paragraphBuffer.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(id: nextID, text: joined))
                nextID += 1
            }
            paragraphBuffer.removeAll()
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                flushParagraph()
                let content = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                blocks.append(.bullet(id: nextID, text: content))
                nextID += 1
                continue
            }

            if let match = matchNumberedItem(trimmed) {
                flushParagraph()
                blocks.append(.numbered(id: nextID, index: match.number, text: match.content))
                nextID += 1
                continue
            }

            // Strip markdown heading prefixes cleanly
            if trimmed.hasPrefix("#") {
                flushParagraph()
                let heading = trimmed.drop(while: { $0 == "#" || $0 == " " })
                if !heading.isEmpty {
                    blocks.append(.paragraph(id: nextID, text: "**\(heading)**"))
                    nextID += 1
                }
                continue
            }

            paragraphBuffer.append(trimmed)
        }
        flushParagraph()

        if blocks.isEmpty && !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            blocks.append(.paragraph(id: 0, text: raw))
        }
        return blocks
    }

    private static func matchNumberedItem(_ line: String) -> (number: String, content: String)? {
        guard let dotIndex = line.firstIndex(of: ".") else { return nil }
        let prefix = line[..<dotIndex]
        guard !prefix.isEmpty, prefix.allSatisfy(\.isNumber) else { return nil }
        let afterDot = line.index(after: dotIndex)
        guard afterDot < line.endIndex, line[afterDot] == " " else { return nil }
        let content = line[line.index(after: afterDot)...].trimmingCharacters(in: .whitespaces)
        return (String(prefix), content)
    }

    private static func enrichAutoLinks(_ text: String) -> String {
        // Avoid mutating text inside backticks
        let segments = text.components(separatedBy: "`")
        var result: [String] = []
        for (i, seg) in segments.enumerated() {
            if i % 2 == 1 {
                result.append(seg)
                continue
            }
            var updated = seg
            // Linkify bare emails not already inside markdown link syntax
            if let emailRegex = try? NSRegularExpression(
                pattern: "(?<![\\(\\[\\w.:/-])([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,})",
                options: []
            ) {
                let range = NSRange(updated.startIndex..., in: updated)
                updated = emailRegex.stringByReplacingMatches(
                    in: updated,
                    options: [],
                    range: range,
                    withTemplate: "[$1](mailto:$1)"
                )
            }
            // Linkify bare kitebase.example paths
            if let domainRegex = try? NSRegularExpression(
                pattern: "(?<![@/(\\[\\w])((?:[a-z0-9-]+\\.)?kitebase\\.example(?:/[^\\s.,;:!?)]*)?)",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(updated.startIndex..., in: updated)
                updated = domainRegex.stringByReplacingMatches(
                    in: updated,
                    options: [],
                    range: range,
                    withTemplate: "[$1](https://$1)"
                )
            }
            result.append(updated)
        }
        return result.joined(separator: "`")
    }

    private static func inlineAttributedString(from text: String) -> AttributedString {
        let prepared = enrichAutoLinks(text)
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        guard var attributed = try? AttributedString(markdown: prepared, options: options) else {
            return AttributedString(text)
        }

        for run in attributed.runs {
            let range = run.range
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) {
                    attributed[range].font = .system(size: 12.5, design: .monospaced)
                    attributed[range].backgroundColor = KBTheme.subtle
                    attributed[range].foregroundColor = KBTheme.ink
                } else if intent.contains(.stronglyEmphasized) {
                    attributed[range].font = .system(size: 14.5, weight: .semibold)
                } else if intent.contains(.emphasized) {
                    attributed[range].font = .system(size: 14.5).italic()
                }
            }
            if run.link != nil {
                attributed[range].foregroundColor = KBTheme.accent
                attributed[range].underlineStyle = .single
            }
        }
        return attributed
    }
}
