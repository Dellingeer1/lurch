import Foundation

public enum AutoHidePolicy: Sendable {
    public static let validSeconds: [Int] = [5, 10, 30, 60, 0]
    public static let defaultSeconds = 10
    public static let postponeSeconds = 2

    public enum Decision: Sendable, Equatable {
        case collapse
        case postpone
    }

    public static func normalizedSeconds(_ seconds: Int) -> Int {
        validSeconds.contains(seconds) ? seconds : defaultSeconds
    }

    public static func decide(
        cursorInMenuBar: Bool,
        revealing: Bool,
        leftButtonDown: Bool,
        menuOpen: Bool
    ) -> Decision {
        if cursorInMenuBar || revealing || leftButtonDown || menuOpen {
            return .postpone
        }
        return .collapse
    }
}
