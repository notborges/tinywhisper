import Foundation

/// Find-and-replace rules applied to every transcript, ignoring case. A rule that starts or ends with a letter or
/// digit matches only whole words there, so "ai" does not touch "said".
enum Replacements {
    static func apply(_ rules: [Replacement], to text: String) -> String {
        var out = text
        for r in rules where !r.from.trimmingCharacters(in: .whitespaces).isEmpty {
            let from = r.from.trimmingCharacters(in: .whitespaces)
            var pattern = NSRegularExpression.escapedPattern(for: from)
            if from.first.map(isWordChar) == true { pattern = "(?<![\\p{L}\\p{N}])" + pattern }
            if from.last.map(isWordChar) == true { pattern += "(?![\\p{L}\\p{N}])" }
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out),
                                              withTemplate: NSRegularExpression.escapedTemplate(for: r.to))
        }
        return out
    }

    private static func isWordChar(_ c: Character) -> Bool { c.isLetter || c.isNumber }
}
