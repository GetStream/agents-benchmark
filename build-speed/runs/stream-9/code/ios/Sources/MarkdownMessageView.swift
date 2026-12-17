import SwiftUI

struct MarkdownMessageView: View {
    let text: String

    private enum Block {
        case paragraph(String)
        case heading(String)
        case bulletList([String])
        case numberedList([(Int, String)])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(parseBlocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let content):
                    Text(renderInline(content, forceBold: true))
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(KBTheme.ink)
                        .lineSpacing(3.5)
                        .fixedSize(horizontal: false, vertical: true)
                case .paragraph(let content):
                    Text(renderInline(content))
                        .font(.system(size: 14.25))
                        .foregroundStyle(KBTheme.ink)
                        .lineSpacing(3.5)
                        .fixedSize(horizontal: false, vertical: true)
                case .bulletList(let items):
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .top, spacing: 7) {
                                Text("•")
                                    .font(.system(size: 14.25, weight: .semibold))
                                    .foregroundStyle(KBTheme.ink)
                                Text(renderInline(item))
                                    .font(.system(size: 14.25))
                                    .foregroundStyle(KBTheme.ink)
                                    .lineSpacing(3.5)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                case .numberedList(let items):
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .top, spacing: 7) {
                                Text("\(item.0).")
                                    .font(.system(size: 14.25, weight: .medium))
                                    .foregroundStyle(KBTheme.ink)
                                Text(renderInline(item.1))
                                    .font(.system(size: 14.25))
                                    .foregroundStyle(KBTheme.ink)
                                    .lineSpacing(3.5)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
        .tint(KBTheme.accent)
    }

    private func parseBlocks(_ raw: String) -> [Block] {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
        var blocks: [Block] = []
        var i = 0

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                i += 1
                continue
            }

            if isBulletLine(trimmed) {
                var items: [String] = []
                while i < lines.count {
                    let cur = lines[i].trimmingCharacters(in: .whitespaces)
                    if let stripped = stripBullet(cur) {
                        items.append(stripped)
                        i += 1
                    } else {
                        break
                    }
                }
                blocks.append(.bulletList(items))
                continue
            }

            if let _ = parseNumberedLine(trimmed) {
                var items: [(Int, String)] = []
                while i < lines.count {
                    let cur = lines[i].trimmingCharacters(in: .whitespaces)
                    if let parsed = parseNumberedLine(cur) {
                        items.append(parsed)
                        i += 1
                    } else {
                        break
                    }
                }
                blocks.append(.numberedList(items))
                continue
            }

            if let heading = stripHeading(trimmed) {
                blocks.append(.heading(heading))
                i += 1
                continue
            }

            var paraLines: [String] = []
            while i < lines.count {
                let cur = lines[i].trimmingCharacters(in: .whitespaces)
                if cur.isEmpty || isBulletLine(cur) || parseNumberedLine(cur) != nil || stripHeading(cur) != nil {
                    break
                }
                paraLines.append(cur)
                i += 1
            }
            blocks.append(.paragraph(paraLines.joined(separator: "\n")))
        }

        return blocks
    }

    private func isBulletLine(_ line: String) -> Bool {
        stripBullet(line) != nil
    }

    private func stripBullet(_ line: String) -> String? {
        for prefix in ["- ", "* ", "• "] {
            if line.hasPrefix(prefix) {
                return String(line.dropFirst(prefix.count))
            }
        }
        return nil
    }

    private func parseNumberedLine(_ line: String) -> (Int, String)? {
        guard let dotIdx = line.firstIndex(of: ".") else { return nil }
        let numStr = String(line[..<dotIdx])
        guard let num = Int(numStr) else { return nil }
        let afterDot = line.index(after: dotIdx)
        guard afterDot < line.endIndex, line[afterDot] == " " else { return nil }
        let rest = String(line[line.index(after: afterDot)...])
        return (num, rest)
    }

    private func stripHeading(_ line: String) -> String? {
        for prefix in ["### ", "## ", "# "] {
            if line.hasPrefix(prefix) {
                return String(line.dropFirst(prefix.count))
            }
        }
        return nil
    }

    private func renderInline(_ source: String, forceBold: Bool = false) -> AttributedString {
        var result = AttributedString()
        let pattern = #"(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\([^)]+\)|https?://[^\s)<>]+|[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}|kitebase\.example(?:/[^\s.,;!?)]*)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return AttributedString(source)
        }

        let nsSource = source as NSString
        let matches = regex.matches(in: source, range: NSRange(location: 0, length: nsSource.length))
        var cursor = 0

        for match in matches {
            let range = match.range
            if range.location > cursor {
                let plain = nsSource.substring(with: NSRange(location: cursor, length: range.location - cursor))
                var seg = AttributedString(plain)
                if forceBold {
                    seg.font = .system(size: 14.25, weight: .semibold)
                }
                result.append(seg)
            }

            let token = nsSource.substring(with: range)
            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let codeText = String(token.dropFirst().dropLast())
                var seg = AttributedString(" \(codeText) ")
                seg.font = .system(size: 12.5, design: .monospaced)
                seg.backgroundColor = KBTheme.subtle
                seg.foregroundColor = KBTheme.ink
                result.append(seg)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                var seg = AttributedString(inner)
                seg.font = .system(size: 14.25, weight: .semibold)
                result.append(seg)
            } else if token.hasPrefix("["),
                      let splitRange = token.range(of: "]("),
                      token.hasSuffix(")") {
                let label = String(token[token.index(after: token.startIndex)..<splitRange.lowerBound])
                let rawHref = String(token[splitRange.upperBound..<token.index(before: token.endIndex)])
                var seg = AttributedString(label)
                seg.foregroundColor = KBTheme.accent
                seg.underlineStyle = .single
                if let url = URL(string: rawHref.contains("://") || rawHref.hasPrefix("mailto:") ? rawHref : "https://\(rawHref)") {
                    seg.link = url
                }
                result.append(seg)
            } else if token.contains("@") && !token.hasPrefix("http") {
                var seg = AttributedString(token)
                seg.foregroundColor = KBTheme.accent
                seg.underlineStyle = .single
                if let url = URL(string: "mailto:\(token)") {
                    seg.link = url
                }
                result.append(seg)
            } else {
                var seg = AttributedString(token)
                seg.foregroundColor = KBTheme.accent
                seg.underlineStyle = .single
                let href = token.hasPrefix("http") ? token : "https://\(token)"
                if let url = URL(string: href) {
                    seg.link = url
                }
                result.append(seg)
            }

            cursor = range.location + range.length
        }

        if cursor < nsSource.length {
            let tail = nsSource.substring(from: cursor)
            var seg = AttributedString(tail)
            if forceBold {
                seg.font = .system(size: 14.25, weight: .semibold)
            }
            result.append(seg)
        }

        return result
    }
}
