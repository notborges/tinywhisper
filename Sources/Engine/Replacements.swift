import Foundation

/// Find-and-replace rules applied to every transcript, ignoring case. A rule that starts or ends with a letter or
/// digit matches only whole words there, so "ai" does not touch "said".
enum Replacements {
    private static let expressions: NSCache<NSString, NSRegularExpression> = {
        let c = NSCache<NSString, NSRegularExpression>()
        c.countLimit = 256
        return c
    }()

    static func apply(_ rules: [Replacement], to text: String) -> String {
        var out = text
        for r in rules {
            let from = r.from.trimmingCharacters(in: .whitespaces)
            guard !from.isEmpty, let re = expression(from) else { continue }
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out),
                                              withTemplate: NSRegularExpression.escapedTemplate(for: r.to))
        }
        return out
    }

    private static func expression(_ from: String) -> NSRegularExpression? {
        if let re = expressions.object(forKey: from as NSString) { return re }
        var pattern = NSRegularExpression.escapedPattern(for: from)
        if from.first.map(isWordChar) == true { pattern = "(?<![\\p{L}\\p{N}])" + pattern }
        if from.last.map(isWordChar) == true { pattern += "(?![\\p{L}\\p{N}])" }
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        expressions.setObject(re, forKey: from as NSString)
        return re
    }

    private static func isWordChar(_ c: Character) -> Bool { c.isLetter || c.isNumber }
}
