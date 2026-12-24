import Foundation

/// Compiles glob and regex URL patterns into cached `NSRegularExpression`s.
public enum PatternCompiler {
    public enum PatternError: Error, Equatable, Sendable, CustomStringConvertible {
        case empty
        case invalidRegex(String)

        public var description: String {
            switch self {
            case .empty: "Pattern is empty."
            case .invalidRegex(let reason): reason
            }
        }
    }

    /// Converts a glob (`*` = any run of characters, `?` = one character) to an anchored,
    /// case-insensitive regular expression.
    public static func glob(_ pattern: String) throws(PatternError) -> NSRegularExpression {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .empty }
        var source = "^"
        for character in trimmed {
            switch character {
            case "*": source += ".*"
            case "?": source += "."
            default: source += NSRegularExpression.escapedPattern(for: String(character))
            }
        }
        source += "$"
        do {
            return try NSRegularExpression(pattern: source, options: [.caseInsensitive])
        } catch {
            throw .invalidRegex(error.localizedDescription)
        }
    }

    /// Compiles a user-supplied regular expression (unanchored, case-insensitive).
    public static func regex(_ pattern: String) throws(PatternError) -> NSRegularExpression {
        guard !pattern.isEmpty else { throw .empty }
        do {
            return try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        } catch {
            let reason = (error as NSError).userInfo["NSInvalidValue"].map { "Invalid pattern near \($0)" }
            throw .invalidRegex(reason ?? "Invalid regular expression.")
        }
    }

    /// Live validation for the rule editor. Returns nil when the condition is valid.
    public static func validate(_ condition: RuleCondition) -> String? {
        switch condition.kind {
        case .domain:
            return HostNormalizer.DomainPattern(condition.value, includeRoot: condition.includeRoot ?? true) == nil
                ? "Enter a domain like example.com or *.example.com." : nil
        case .urlGlob:
            return condition.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? PatternError.empty.description : nil
        case .urlRegex:
            do { _ = try regex(condition.value); return nil } catch { return error.description }
        case .sourceApp:
            return condition.value.isEmpty ? "Choose an app." : nil
        case .scheme:
            let scheme = condition.value.lowercased()
            return scheme == "http" || scheme == "https" ? nil : "Scheme must be http or https."
        case .port:
            guard let port = Int(condition.value), (1...65_535).contains(port) else { return "Port must be 1–65535." }
            return nil
        case .pathPrefix, .queryContains:
            return condition.value.isEmpty ? "Enter some text to match." : nil
        case .timeWindow:
            guard let window = condition.timeWindow else { return "Choose a time window." }
            if window.weekdays.isEmpty { return "Pick at least one day." }
            if window.startMinute == window.endMinute { return "Start and end times must differ." }
            return nil
        }
    }
}

/// A compiled `*`/`?` pattern. Matching never backtracks further than the last `*`, so its cost is at most
/// pattern length × link length, whatever link another app sends. (As a regular expression, a pattern with
/// several stars could freeze the app on a long link.)
struct GlobMatcher: Sendable {
    /// Links are percent-encoded ASCII, so bytes are characters here.
    private let pattern: [UInt8]

    init(_ pattern: String) {
        self.pattern = Array(pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf8)
    }

    func matches(_ string: String) -> Bool {
        let star = UInt8(ascii: "*"), any = UInt8(ascii: "?")
        let text = Array(string.lowercased().utf8)
        var textIndex = 0, patternIndex = 0
        var lastStar: Int?, resume = 0
        while textIndex < text.count {
            if patternIndex < pattern.count, pattern[patternIndex] == star {
                lastStar = patternIndex
                resume = textIndex
                patternIndex += 1
            } else if patternIndex < pattern.count, pattern[patternIndex] == any || pattern[patternIndex] == text[textIndex] {
                patternIndex += 1
                textIndex += 1
            } else if let lastStar {
                patternIndex = lastStar + 1
                resume += 1
                textIndex = resume
            } else {
                return false
            }
        }
        return pattern[patternIndex...].allSatisfy { $0 == star }
    }
}

extension NSRegularExpression {
    /// How long one user-written expression may run on one link before BrowserPick gives up on it.
    static let timeLimit: Duration = .milliseconds(100)

    /// False when nothing matches, and also when the search runs out of time.
    func hasMatch(in string: String) -> Bool {
        var found = false
        let deadline = ContinuousClock.now + Self.timeLimit
        enumerateMatches(in: string, options: .reportProgress, range: NSRange(string.startIndex..., in: string)) { match, _, stop in
            if match != nil { found = true }
            if found || ContinuousClock.now >= deadline { stop.pointee = true }
        }
        return found
    }

    /// Replaces every match, or returns nil when the search runs out of time.
    func replacingMatches(in string: String, with template: String) -> String? {
        var timedOut = false
        var matches: [NSTextCheckingResult] = []
        let deadline = ContinuousClock.now + Self.timeLimit
        enumerateMatches(in: string, options: .reportProgress, range: NSRange(string.startIndex..., in: string)) { match, _, stop in
            if let match { matches.append(match) }
            if ContinuousClock.now >= deadline {
                timedOut = true
                stop.pointee = true
            }
        }
        guard !timedOut else { return nil }
        let result = NSMutableString(string: string)
        for match in matches.reversed() {
            result.replaceCharacters(in: match.range, with: replacementString(for: match, in: string, offset: 0, template: template))
        }
        return result as String
    }
}
