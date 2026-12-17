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

enum MarkdownTextHelper {
    /// Produces clean readable text for accessibility/UI testing without raw markdown syntax.
    static func plainText(from markdown: String) -> String {
        var result = markdown
        // Replace markdown links [label](url) with label
        if let linkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^)]+\)"#) {
            let range = NSRange(result.startIndex..., in: result)
            result = linkRegex.stringByReplacingMatches(in: result, range: range, withTemplate: "$1")
        }
        // Remove bold/italic/code/heading markers while keeping the text intact
        result = result.replacingOccurrences(of: "**", with: "")
        result = result.replacingOccurrences(of: "__", with: "")
        result = result.replacingOccurrences(of: "`", with: "")
        // Clean leading markdown heading hashes
        let lines = result.components(separatedBy: .newlines).map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("### ") { return String(trimmed.dropFirst(4)) }
            if trimmed.hasPrefix("## ") { return String(trimmed.dropFirst(3)) }
            if trimmed.hasPrefix("# ") { return String(trimmed.dropFirst(2)) }
            return line
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Parses inline markdown (bold, italic, inline code, links, bare emails/URLs) into AttributedString.
    static func inlineAttributedString(from text: String, baseWeight: Font.Weight = .regular) -> AttributedString {
        let prepared = autolink(text)
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        var attributed: AttributedString
        if let parsed = try? AttributedString(markdown: prepared, options: options) {
            attributed = parsed
        } else {
            attributed = AttributedString(text)
        }

        // Apply base typography & styling overrides for code spans and links
        for run in attributed.runs {
            let range = run.range
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                attributed[range].font = .system(size: 12.5, weight: .regular, design: .monospaced)
                attributed[range].backgroundColor = Theme.subtle
                attributed[range].foregroundColor = Theme.ink
            } else if run.link != nil {
                attributed[range].foregroundColor = Theme.accent
                attributed[range].underlineStyle = .single
                attributed[range].font = .system(size: 14.5, weight: baseWeight)
            } else if let intent = run.inlinePresentationIntent, intent.contains(.stronglyEmphasized) {
                attributed[range].font = .system(size: 14.5, weight: .semibold)
                attributed[range].foregroundColor = Theme.ink
            } else if let intent = run.inlinePresentationIntent, intent.contains(.emphasized) {
                attributed[range].font = .system(size: 14.5, weight: baseWeight).italic()
                attributed[range].foregroundColor = Theme.ink
            } else {
                attributed[range].font = .system(size: 14.5, weight: baseWeight)
                attributed[range].foregroundColor = Theme.ink
            }
        }

        // Add subtle padding around inline code tokens for pill aesthetics
        var result = AttributedString()
        for run in attributed.runs {
            let slice = attributed[run.range]
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                var pad = AttributedString("\u{00A0}")
                pad.font = .system(size: 12.5, design: .monospaced)
                pad.backgroundColor = Theme.subtle
                result.append(pad)
                result.append(AttributedString(slice))
                result.append(pad)
            } else {
                result.append(AttributedString(slice))
            }
        }
        return result
    }

    private static func autolink(_ raw: String) -> String {
        // Protect inline code spans (`...`) and existing markdown links ([...](...))
        let pattern = #"(`[^`]+`|\[[^\]]+\]\([^)]+\))"#
        guard let splitRegex = try? NSRegularExpression(pattern: pattern) else { return raw }

        let nsRaw = raw as NSString
        let matches = splitRegex.matches(in: raw, range: NSRange(location: 0, length: nsRaw.length))

        var output = ""
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                let plain = nsRaw.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                output += linkifyPlainSegment(plain)
            }
            output += nsRaw.substring(with: match.range)
            cursor = match.range.location + match.range.length
        }
        if cursor < nsRaw.length {
            output += linkifyPlainSegment(nsRaw.substring(from: cursor))
        }
        return output
    }

    private static func linkifyPlainSegment(_ segment: String) -> String {
        var out = segment
        // Bare email addresses
        if let emailRegex = try? NSRegularExpression(
            pattern: #"(?<![:/\w.-])([a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})"#
        ) {
            let range = NSRange(out.startIndex..., in: out)
            out = emailRegex.stringByReplacingMatches(in: out, range: range, withTemplate: "[$1](mailto:$1)")
        }
        // Bare kitebase.example paths
        if let urlRegex = try? NSRegularExpression(
            pattern: #"(?<![/@\w.-])(kitebase\.example(?:/[a-zA-Z0-9._~:/?#\[\]@!$&'()*+,;=-]*)?)"#
        ) {
            let nsOut = out as NSString
            let matches = urlRegex.matches(in: out, range: NSRange(location: 0, length: nsOut.length))
            var rebuilt = ""
            var cursor = 0
            for m in matches {
                if m.range.location > cursor {
                    rebuilt += nsOut.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
                }
                let matched = nsOut.substring(with: m.range)
                var clean = matched
                var trailing = ""
                while let last = clean.last, ".,;:!?)".contains(last) {
                    trailing.insert(last, at: trailing.startIndex)
                    clean.removeLast()
                }
                rebuilt += "[\(clean)](https://\(clean))\(trailing)"
                cursor = m.range.location + m.range.length
            }
            if cursor < nsOut.length {
                rebuilt += nsOut.substring(from: cursor)
            }
            out = rebuilt
        }
        return out
    }
}

struct MarkdownMessageView: View {
    let markdown: String

    private var blocks: [MarkdownBlock] {
        parseBlocks(markdown)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let text):
                    Text(MarkdownTextHelper.inlineAttributedString(from: text, baseWeight: .semibold))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)

                case .paragraph(_, let text):
                    Text(MarkdownTextHelper.inlineAttributedString(from: text))
                        .lineSpacing(3.5)
                        .fixedSize(horizontal: false, vertical: true)

                case .bulletItem(_, let text):
                    HStack(alignment: .top, spacing: 7) {
                        Text("•")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(Theme.ink)
                            .padding(.top, 0.5)
                        Text(MarkdownTextHelper.inlineAttributedString(from: text))
                            .lineSpacing(3.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 4)

                case .numberedItem(_, let number, let text):
                    HStack(alignment: .top, spacing: 6) {
                        Text("\(number).")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Theme.ink)
                            .frame(minWidth: 18, alignment: .trailing)
                        Text(MarkdownTextHelper.inlineAttributedString(from: text))
                            .lineSpacing(3.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 2)
                }
            }
        }
        .tint(Theme.accent)
    }

    private func parseBlocks(_ raw: String) -> [MarkdownBlock] {
        let lines = raw.components(separatedBy: .newlines)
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

        let numberedRegex = try? NSRegularExpression(pattern: #"^(\d+)\.\s+(.*)$"#)

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            if trimmed.hasPrefix("### ") || trimmed.hasPrefix("## ") || trimmed.hasPrefix("# ") {
                flushParagraph()
                let headingText = trimmed.drop(while: { $0 == "#" || $0 == " " })
                result.append(.heading(id: nextId, text: String(headingText)))
                nextId += 1
                continue
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                flushParagraph()
                let itemText = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                result.append(.bulletItem(id: nextId, text: itemText))
                nextId += 1
                continue
            }

            if let regex = numberedRegex {
                let nsLine = trimmed as NSString
                if let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: nsLine.length)),
                   match.numberOfRanges >= 3 {
                    flushParagraph()
                    let num = nsLine.substring(with: match.range(at: 1))
                    let itemText = nsLine.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                    result.append(.numberedItem(id: nextId, number: num, text: itemText))
                    nextId += 1
                    continue
                }
            }

            paragraphBuffer.append(trimmed)
        }
        flushParagraph()

        return result
    }
}
