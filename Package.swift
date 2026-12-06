// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "lurch",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(
            name: "Lurch",
            targets: ["Lurch"]
        ),
    ],
    targets: [
        .target(
            name: "SharedKit",
            path: "Sources/Shared"
        ),
        .target(
            name: "SearchCore",
            path: "Sources/Tools/Search/SearchCore"
        ),
        .target(
            name: "SearchTool",
            dependencies: ["SearchCore", "SharedKit"],
            path: "Sources/Tools/Search/SearchTool"
        ),
        .target(
            name: "WindowsCore",
            path: "Sources/Tools/Windows/WindowsCore"
        ),
        .target(
            name: "WindowsTool",
            dependencies: ["WindowsCore", "SharedKit"],
            path: "Sources/Tools/Windows/WindowsTool"
        ),
        .target(
            name: "ClipboardCore",
            path: "Sources/Tools/Clipboard/ClipboardCore"
        ),
        .target(
            name: "ClipboardTool",
            dependencies: ["ClipboardCore", "SharedKit"],
            path: "Sources/Tools/Clipboard/ClipboardTool"
        ),
        .target(
            name: "UpdatesCore",
            path: "Sources/Tools/Updates/UpdatesCore"
        ),
        .target(
            name: "UpdatesTool",
            dependencies: ["UpdatesCore", "SharedKit"],
            path: "Sources/Tools/Updates/UpdatesTool"
        ),
        .target(
            name: "MenuBarCore",
            path: "Sources/Tools/MenuBar/MenuBarCore"
        ),
        .target(
            name: "MenuBarTool",
            dependencies: ["MenuBarCore", "SharedKit"],
            path: "Sources/Tools/MenuBar/MenuBarTool"
        ),
        .executableTarget(
            name: "Lurch",
            dependencies: ["SearchTool", "WindowsTool", "ClipboardTool", "UpdatesTool", "MenuBarTool", "SharedKit"],
            path: "Sources/App"
        ),
        .executableTarget(
            name: "CoreChecks",
            dependencies: ["SearchCore", "WindowsCore", "ClipboardCore", "UpdatesCore", "MenuBarCore"],
            path: "Sources/CoreChecks"
        ),
    ],
    swiftLanguageModes: [.v6]
)
