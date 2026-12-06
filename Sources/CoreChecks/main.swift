import Foundation

/// Acumulador simple de aserciones para `CoreChecks`.
@MainActor
enum CheckRunner {
    private(set) static var total = 0
    private(set) static var passed = 0

    static func check(_ condition: Bool, _ message: String) {
        total += 1
        if condition {
            passed += 1
        } else {
            fputs("FALLO: \(message)\n", stderr)
        }
    }
}

@MainActor
func check(_ condition: Bool, _ message: String) {
    CheckRunner.check(condition, message)
}

runSearchChecks()
runWindowsChecks()
runClipboardChecks()
runUpdatesChecks()
runMenuBarChecks()

print("\(CheckRunner.passed)/\(CheckRunner.total) OK")
if CheckRunner.passed != CheckRunner.total {
    exit(1)
}
