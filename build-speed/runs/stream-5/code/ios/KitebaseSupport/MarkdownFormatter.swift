import Foundation
import SwiftUI
import UIKit

enum MarkdownFormatter {
    static func attributedString(from markdown: String) -> AttributedString {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var result = AttributedString()
        var pendingBlank = false
        var hasContent = false

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if hasContent {
                    pendingBlank = true
                }
                continue
            }

            if hasContent {
                result.append(AttributedString(pendingBlank ? "\n\n" : "\n"))
                pendingBlank = false
            }
            hasContent = true

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                let body = String(trimmed.dropFirst(2))
                var bullet = AttributedString("•  ")
                bullet.font = .system(size: 14, weight: .semibold)
                bullet.foregroundColor = Theme.ink
                result.append(bullet)
                result.append(parseInline(body))
            } else if let headingMatch = stripHeading(trimmed) {
                var heading = parseInline(headingMatch)
                heading.font = .system(size: 14.5, weight: .semibold)
                result.append(heading)
            } else {
                result.append(parseInline(trimmed))
            }
        }

        return result
    }

    private static func stripHeading(_ line: String) -> String? {
        var idx = line.startIndex
        var count = 0
        while idx < line.endIndex && line[idx] == "#" && count < 6 {
            idx = line.index(after: idx)
            count += 1
        }
        guard count > 0, idx < line.endIndex, line[idx] == " " else { return nil }
        return String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
    }

    private static func parseInline(_ text: String) -> AttributedString {
        let pattern = #"(`[^`]+`|\*\*[^*]+\*\*|\[[^\]]+\]\([^)]+\)|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|https?:\/\/[^\s)>,]+|kitebase\.example(?:\/[^\s),.;!?]*)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return plainRun(text)
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var result = AttributedString()
        var currentLocation = 0

        for match in matches {
            if match.range.location > currentLocation {
                let plain = nsText.substring(with: NSRange(location: currentLocation, length: match.range.location - currentLocation))
                result.append(plainRun(plain))
            }

            let token = nsText.substring(with: match.range)
            if token.hasPrefix("`") && token.hasSuffix("`") && token.count >= 2 {
                let codeText = String(token.dropFirst().dropLast())
                var run = AttributedString(" \(codeText) ")
                run.font = .system(size: 12.5, weight: .regular, design: .monospaced)
                run.foregroundColor = Theme.ink
                run.backgroundColor = Theme.subtle
                result.append(run)
            } else if token.hasPrefix("**") && token.hasSuffix("**") && token.count >= 4 {
                let boldText = String(token.dropFirst(2).dropLast(2))
                var run = AttributedString(boldText)
                run.font = .system(size: 14.25, weight: .semibold)
                run.foregroundColor = Theme.ink
                result.append(run)
            } else if token.hasPrefix("["),
                      let closeBracket = token.firstIndex(of: "]"),
                      let openParen = token[closeBracket...].firstIndex(of: "("),
                      token.hasSuffix(")") {
                let label = String(token[token.index(after: token.startIndex)..<closeBracket])
                let rawURL = String(token[token.index(after: openParen)..<token.index(before: token.endIndex)])
                result.append(linkRun(label: label, urlString: rawURL))
            } else if token.contains("@") {
                result.append(linkRun(label: token, urlString: "mailto:\(token)"))
            } else if token.hasPrefix("http://") || token.hasPrefix("https://") {
                result.append(linkRun(label: token, urlString: token))
            } else {
                result.append(linkRun(label: token, urlString: "https://\(token)"))
            }

            currentLocation = match.range.location + match.range.length
        }

        if currentLocation < nsText.length {
            let tail = nsText.substring(from: currentLocation)
            result.append(plainRun(tail))
        }

        return result
    }

    private static func plainRun(_ text: String) -> AttributedString {
        var run = AttributedString(text)
        run.font = .system(size: 14.25, weight: .regular)
        run.foregroundColor = Theme.ink
        return run
    }

    private static func linkRun(label: String, urlString: String) -> AttributedString {
        var run = AttributedString(label)
        run.font = .system(size: 14.25, weight: .regular)
        run.foregroundColor = Theme.accent
        run.underlineStyle = .single
        if let url = URL(string: urlString) {
            run.link = url
        }
        return run
    }
}
