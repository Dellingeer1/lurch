import Foundation

public struct RateLimitInfo: Equatable, Sendable {
    public let resetDate: Date?

    public init(resetDate: Date?) {
        self.resetDate = resetDate
    }
}

public enum RateLimit {
    public static func detect(
        statusCode: Int,
        remaining: String?,
        reset: String?,
        retryAfter: String?,
        now: Date = Date()
    ) -> RateLimitInfo? {
        let remainingIsZero = remaining?.trimmingCharacters(in: .whitespacesAndNewlines) == "0"
        let retryAfterSeconds = parseNonNegativeSeconds(retryAfter)

        let isRateLimited: Bool
        switch statusCode {
        case 429:
            isRateLimited = true
        case 403:
            isRateLimited = remainingIsZero || retryAfterSeconds != nil
        default:
            isRateLimited = false
        }

        guard isRateLimited else {
            return nil
        }

        let resetDate: Date?
        if let resetEpoch = parseNonNegativeSeconds(reset) {
            resetDate = Date(timeIntervalSince1970: resetEpoch)
        } else if let retryAfterSeconds {
            resetDate = now.addingTimeInterval(retryAfterSeconds)
        } else {
            resetDate = nil
        }

        return RateLimitInfo(resetDate: resetDate)
    }

    private static func parseNonNegativeSeconds(_ raw: String?) -> TimeInterval? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.allSatisfy({ $0.isASCII && $0.isNumber }),
              let seconds = Int(trimmed),
              seconds >= 0 else {
            return nil
        }
        return TimeInterval(seconds)
    }
}
