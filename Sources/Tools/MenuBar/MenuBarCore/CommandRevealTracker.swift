import Foundation

public struct CommandRevealTracker: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        case none
        case reveal
        case conceal
        case waitForMouseUp
    }

    public private(set) var isRevealing = false
    private var waitingForMouseUp = false

    public init() {}

    public mutating func update(
        commandOnly: Bool,
        cursorInMenuBar: Bool,
        leftButtonDown: Bool
    ) -> Action {
        if !isRevealing {
            if commandOnly && cursorInMenuBar {
                isRevealing = true
                waitingForMouseUp = false
                return .reveal
            }
            return .none
        }

        if commandOnly {
            waitingForMouseUp = false
            return .none
        }

        if leftButtonDown {
            waitingForMouseUp = true
            return .waitForMouseUp
        }

        isRevealing = false
        waitingForMouseUp = false
        return .conceal
    }

    public mutating func mouseUp(commandOnly: Bool) -> Action {
        guard waitingForMouseUp else {
            return .none
        }
        waitingForMouseUp = false
        if commandOnly {
            return .none
        }
        isRevealing = false
        return .conceal
    }

    public mutating func reset() {
        isRevealing = false
        waitingForMouseUp = false
    }
}
