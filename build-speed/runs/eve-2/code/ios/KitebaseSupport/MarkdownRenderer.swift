import SwiftUI

enum MarkdownRenderer {
    private static let bodyFont = Font.system(size: 14, weight: .regular)
    private static let boldFont = Font.system(size: 14, weight: .semibold)
    private static let italicFont = Font.system(size: 14, weight: .regular).italic()
    private static let codeFont = Font.system(size: 12.5, weight: .regular, design: .monospaced)

    static func render(_ markdown: String) -> AttributedString {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result = AttributedString()
        var isFirstBlock = true
        var i = 0

        func appendSeparator(_ sep: String) {
            if !isFirstBlock {
                result.append(AttributedString(sep))
            }
            isFirstBlock = false
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Bullet list
            if let bulletContent = stripBulletPrefix(line) {
                appendSeparator("\n\n")
                var firstItem = true
                while i < lines.count, let item = stripBulletPrefix(lines[i]) {
                    if !firstItem {
                        result.append(AttributedString("\n"))
                    }
                    firstItem = false
                    var bullet = AttributedString("•  ")
                    bullet.font = boldFont
                    bullet.foregroundColor = Theme.ink
                    result.append(bullet)
                    result.append(renderInline(item))
                    i += 1
                }
                continue
            }

            // Numbered list
            if let (numPrefix, numContent) = stripNumberedPrefix(line) {
                appendSeparator("\n\n")
                var firstItem = true
                var currentPrefix = numPrefix
                var currentContent = numContent
                while true {
                    if !firstItem {
                        result.append(AttributedString("\n"))
                    }
                    firstItem = false
                    var prefixAttr = AttributedString("\(currentPrefix) ")
                    prefixAttr.font = boldFont
                    prefixAttr.foregroundColor = Theme.ink
                    result.append(prefixAttr)
                    result.append(renderInline(currentContent))
                    i += 1
                    if i < lines.count, let next = stripNumberedPrefix(lines[i]) {
                        currentPrefix = next.0
                        currentContent = next.1
                    } else {
                        break
                    }
                }
                continue
            }

            // Heading
            if let heading = stripHeadingPrefix(trimmed) {
                appendSeparator("\n\n")
                var attr = renderInline(heading)
                attr.font = boldFont
                result.append(attr)
                i += 1
                continue
            }

            // Paragraph
            appendSeparator("\n\n")
            var firstParaLine = true
            while i < lines.count {
                let current = lines[i]
                let currentTrimmed = current.trimmingCharacters(in: .whitespaces)
                if currentTrimmed.isEmpty ||
                    stripBulletPrefix(current) != nil ||
                    stripNumberedPrefix(current) != nil ||
                    stripHeadingPrefix(currentTrimmed) != nil {
                    break
                }
                if !firstParaLine {
                    result.append(AttributedString("\n"))
                }
                firstParaLine = false
                result.append(renderInline(current))
                i += 1
            }
        }

        return result
    }

    private static func stripBulletPrefix(_ line: String) -> String? {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        for marker in ["- ", "* ", "• "] {
            if trimmed.hasPrefix(marker) {
                return String(trimmed.dropFirst(marker.count))
            }
        }
        return nil
    }

    private static func stripNumberedPrefix(_ line: String) -> (String, String)? {
        let trimmed = String(line.drop(while: { $0 == " " || $0 == "\t" }))
        guard let dotIndex = trimmed.firstIndex(of: ".") else { return nil }
        let digits = trimmed[..<dotIndex]
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
        let afterDot = trimmed.index(after: dotIndex)
        guard afterDot < trimmed.endIndex, trimmed[afterDot] == " " else { return nil }
        let contentStart = trimmed.index(after: afterDot)
        return ("\(digits).", String(trimmed[contentStart...]))
    }

    private static func stripHeadingPrefix(_ trimmed: String) -> String? {
        guard trimmed.hasPrefix("#") else { return nil }
        let hashes = trimmed.prefix(while: { $0 == "#" })
        guard hashes.count <= 6 else { return nil }
        let rest = trimmed.dropFirst(hashes.count)
        guard rest.hasPrefix(" ") else { return nil }
        return String(rest.dropFirst())
    }

    private static func renderInline(_ text: String, baseFont: Font = bodyFont) -> AttributedString {
        let pattern = #"(`[^`]+`|\[([^\]]+)\]\((https?://[^\s)]+|mailto:[^\s)]+)\)|\*\*([^*]+)\*\*|\*([^*\n]+)\*|https?://[^\s<>()]+|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            var fallback = AttributedString(text)
            fallback.font = baseFont
            fallback.foregroundColor = Theme.ink
            return fallback
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var result = AttributedString()
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let plain = nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                var chunk = AttributedString(plain)
                chunk.font = baseFont
                chunk.foregroundColor = Theme.ink
                result.append(chunk)
            }

            let token = nsText.substring(with: match.range)

            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let inner = String(token.dropFirst().dropLast())
                var code = AttributedString(" \(inner) ")
                code.font = codeFont
                code.foregroundColor = Theme.ink
                code.backgroundColor = Theme.subtle
                result.append(code)
            } else if token.hasPrefix("[") && match.range(at: 2).location != NSNotFound && match.range(at: 3).location != NSNotFound {
                let label = nsText.substring(with: match.range(at: 2))
                let href = nsText.substring(with: match.range(at: 3))
                var linkAttr = AttributedString(label)
                linkAttr.font = baseFont
                linkAttr.foregroundColor = Theme.accent
                linkAttr.underlineStyle = .single
                if let url = URL(string: href) {
                    linkAttr.link = url
                }
                result.append(linkAttr)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && match.range(at: 4).location != NSNotFound {
                let inner = nsText.substring(with: match.range(at: 4))
                result.append(renderInline(inner, baseFont: boldFont))
            } else if token.hasPrefix("*") && token.hasSuffix("*") && match.range(at: 5).location != NSNotFound {
                let inner = nsText.substring(with: match.range(at: 5))
                var italicAttr = AttributedString(inner)
                italicAttr.font = italicFont
                italicAttr.foregroundColor = Theme.ink
                result.append(italicAttr)
            } else if token.hasPrefix("http://") || token.hasPrefix("https://") {
                let trimmedToken = token.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)"))
                let trailing = String(token.dropFirst(trimmedToken.count))
                var linkAttr = AttributedString(trimmedToken)
                linkAttr.font = baseFont
                linkAttr.foregroundColor = Theme.accent
                linkAttr.underlineStyle = .single
                if let url = URL(string: trimmedToken) {
                    linkAttr.link = url
                }
                result.append(linkAttr)
                if !trailing.isEmpty {
                    var tail = AttributedString(trailing)
                    tail.font = baseFont
                    tail.foregroundColor = Theme.ink
                    result.append(tail)
                }
            } else if token.contains("@") {
                var emailAttr = AttributedString(token)
                emailAttr.font = baseFont
                emailAttr.foregroundColor = Theme.accent
                emailAttr.underlineStyle = .single
                if let url = URL(string: "mailto:\(token)") {
                    emailAttr.link = url
                }
                result.append(emailAttr)
            } else {
                var chunk = AttributedString(token)
                chunk.font = baseFont
                chunk.foregroundColor = Theme.ink
                result.append(chunk)
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            var chunk = AttributedString(tail)
            chunk.font = baseFont
            chunk.foregroundColor = Theme.ink
            result.append(chunk)
        }

        return result
    }
}
