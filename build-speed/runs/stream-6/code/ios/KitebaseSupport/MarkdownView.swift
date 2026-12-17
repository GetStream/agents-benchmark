import Foundation
import SwiftUI

enum MarkdownBlock: Identifiable {
    case heading(id: Int, text: String)
    case paragraph(id: Int, text: String)
    case bulletList(id: Int, items: [String])
    case numberedList(id: Int, items: [String])

    var id: Int {
        switch self {
        case .heading(let id, _),
             .paragraph(let id, _),
             .bulletList(let id, _),
             .numberedList(let id, _):
            return id
        }
    }
}

func parseMarkdownBlocks(_ input: String) -> [MarkdownBlock] {
    let normalized = input.replacingOccurrences(of: "\r\n", with: "\n")
    let lines = normalized.components(separatedBy: "\n")
    var blocks: [MarkdownBlock] = []
    var index = 0
    var nextID = 0

    let bulletPattern = try? NSRegularExpression(pattern: #"^[-*•]\s+"#)
    let numberPattern = try? NSRegularExpression(pattern: #"^\d+[.)]\s+"#)
    let headingPattern = try? NSRegularExpression(pattern: #"^#{1,6}\s+(.+)$"#)

    func stripPrefix(_ line: String, regex: NSRegularExpression?) -> String? {
        guard let regex else { return nil }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let swiftRange = Range(match.range, in: line) else { return nil }
        return String(line[swiftRange.upperBound...])
    }

    while index < lines.count {
        let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            index += 1
            continue
        }

        if let headingPattern {
            let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            if let match = headingPattern.firstMatch(in: trimmed, range: range),
               let contentRange = Range(match.range(at: 1), in: trimmed) {
                blocks.append(.heading(id: nextID, text: String(trimmed[contentRange])))
                nextID += 1
                index += 1
                continue
            }
        }

        if stripPrefix(trimmed, regex: bulletPattern) != nil {
            var items: [String] = []
            while index < lines.count {
                let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                if let stripped = stripPrefix(candidate, regex: bulletPattern) {
                    items.append(stripped)
                    index += 1
                } else {
                    break
                }
            }
            blocks.append(.bulletList(id: nextID, items: items))
            nextID += 1
            continue
        }

        if stripPrefix(trimmed, regex: numberPattern) != nil {
            var items: [String] = []
            while index < lines.count {
                let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                if let stripped = stripPrefix(candidate, regex: numberPattern) {
                    items.append(stripped)
                    index += 1
                } else {
                    break
                }
            }
            blocks.append(.numberedList(id: nextID, items: items))
            nextID += 1
            continue
        }

        var paraLines: [String] = []
        while index < lines.count {
            let candidate = lines[index].trimmingCharacters(in: .whitespaces)
            if candidate.isEmpty { break }
            if stripPrefix(candidate, regex: bulletPattern) != nil { break }
            if stripPrefix(candidate, regex: numberPattern) != nil { break }
            if let headingPattern {
                let range = NSRange(candidate.startIndex..<candidate.endIndex, in: candidate)
                if headingPattern.firstMatch(in: candidate, range: range) != nil { break }
            }
            paraLines.append(candidate)
            index += 1
        }
        blocks.append(.paragraph(id: nextID, text: paraLines.joined(separator: "\n")))
        nextID += 1
    }

    return blocks
}

func attributedInlineMarkdown(_ text: String, boldDefault: Bool = false) -> AttributedString {
    var result = AttributedString()
    let pattern = #"`([^`]+)`|\[([^\]]+)\]\((https?:\/\/[^\s)]+|mailto:[^\s)]+)\)|\*\*([^*]+)\*\*|\*([^*]+)\*|(https?:\/\/[^\s<>()]+)|([a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})|\b([a-zA-Z0-9-]+\.kitebase\.example(?:\/[^\s.,;:!?)]*)?|kitebase\.example(?:\/[^\s.,;:!?)]*)?)"#

    guard let regex = try? NSRegularExpression(pattern: pattern) else {
        var fallback = AttributedString(text)
        fallback.font = .system(size: 14, weight: boldDefault ? .semibold : .regular)
        fallback.foregroundColor = KiteTheme.ink
        return fallback
    }

    let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
    let matches = regex.matches(in: text, range: nsRange)
    var cursor = text.startIndex

    func appendPlain(_ slice: Substring) {
        guard !slice.isEmpty else { return }
        var piece = AttributedString(String(slice))
        piece.font = .system(size: 14, weight: boldDefault ? .semibold : .regular)
        piece.foregroundColor = KiteTheme.ink
        result.append(piece)
    }

    for match in matches {
        guard let fullRange = Range(match.range, in: text) else { continue }
        if fullRange.lowerBound > cursor {
            appendPlain(text[cursor..<fullRange.lowerBound])
        }

        if let codeRange = Range(match.range(at: 1), in: text) {
            var code = AttributedString(" \(text[codeRange]) ")
            code.font = .system(size: 12.5, weight: .regular, design: .monospaced)
            code.foregroundColor = KiteTheme.ink
            code.backgroundColor = KiteTheme.subtle
            result.append(code)
        } else if let labelRange = Range(match.range(at: 2), in: text),
                  let urlRange = Range(match.range(at: 3), in: text) {
            var link = AttributedString(String(text[labelRange]))
            link.font = .system(size: 14, weight: boldDefault ? .semibold : .regular)
            link.foregroundColor = KiteTheme.accent
            link.underlineStyle = .single
            if let url = URL(string: String(text[urlRange])) {
                link.link = url
            }
            result.append(link)
        } else if let boldRange = Range(match.range(at: 4), in: text) {
            result.append(attributedInlineMarkdown(String(text[boldRange]), boldDefault: true))
        } else if let italicRange = Range(match.range(at: 5), in: text) {
            var piece = AttributedString(String(text[italicRange]))
            piece.font = .system(size: 14, weight: boldDefault ? .semibold : .regular).italic()
            piece.foregroundColor = KiteTheme.ink
            result.append(piece)
        } else if let httpRange = Range(match.range(at: 6), in: text) {
            let raw = String(text[httpRange])
            let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)"))
            let suffix = String(raw.dropFirst(trimmed.count))
            var link = AttributedString(trimmed)
            link.font = .system(size: 14, weight: boldDefault ? .semibold : .regular)
            link.foregroundColor = KiteTheme.accent
            link.underlineStyle = .single
            if let url = URL(string: trimmed) {
                link.link = url
            }
            result.append(link)
            if !suffix.isEmpty {
                appendPlain(suffix[...])
            }
        } else if let emailRange = Range(match.range(at: 7), in: text) {
            let email = String(text[emailRange])
            var link = AttributedString(email)
            link.font = .system(size: 14, weight: boldDefault ? .semibold : .regular)
            link.foregroundColor = KiteTheme.accent
            link.underlineStyle = .single
            if let url = URL(string: "mailto:\(email)") {
                link.link = url
            }
            result.append(link)
        } else if let domainRange = Range(match.range(at: 8), in: text) {
            let domain = String(text[domainRange])
            var link = AttributedString(domain)
            link.font = .system(size: 14, weight: boldDefault ? .semibold : .regular)
            link.foregroundColor = KiteTheme.accent
            link.underlineStyle = .single
            if let url = URL(string: "https://\(domain)") {
                link.link = url
            }
            result.append(link)
        }

        cursor = fullRange.upperBound
    }

    if cursor < text.endIndex {
        appendPlain(text[cursor..<text.endIndex])
    }

    return result
}

func plainTextFromMarkdown(_ markdown: String) -> String {
    var s = markdown.replacingOccurrences(of: "\r\n", with: "\n")
    // Convert markdown links [label](url) to label
    if let linkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\(([^)]+)\)"#) {
        let range = NSRange(s.startIndex..<s.endIndex, in: s)
        s = linkRegex.stringByReplacingMatches(in: s, range: range, withTemplate: "$1")
    }
    // Strip markdown bold/code markers
    s = s.replacingOccurrences(of: "**", with: "")
    s = s.replacingOccurrences(of: "`", with: "")
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
}

struct MarkdownMessageView: View {
    let content: String

    var body: some View {
        let blocks = parseMarkdownBlocks(content)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let text):
                    Text(attributedInlineMarkdown(text, boldDefault: true))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                case .paragraph(_, let text):
                    Text(attributedInlineMarkdown(text))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                case .bulletList(_, let items):
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .top, spacing: 8) {
                                Text("•")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(KiteTheme.ink)
                                Text(attributedInlineMarkdown(item))
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                case .numberedList(_, let items):
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(idx + 1).")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(KiteTheme.ink)
                                Text(attributedInlineMarkdown(item))
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }
}
