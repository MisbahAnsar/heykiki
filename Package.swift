// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Nudge",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Nudge", targets: ["Nudge"]),
        .executable(name: "NudgeSelfTest", targets: ["NudgeSelfTest"]),
        .executable(name: "NudgeHook", targets: ["NudgeHook"]),
    ],
    targets: [
        // Pure, UI-free logic (models, layout math, bridge protocol, assistant scaffolding).
        .target(name: "NudgeCore", path: "Sources/NudgeCore"),
        // The macOS app: AppKit window management + SwiftUI Island.
        .executableTarget(
            name: "Nudge",
            dependencies: ["NudgeCore"],
            path: "Sources/Nudge",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Network"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                // Kiki Actions: on-device speech, mic level, Keychain, Accessibility (selected text).
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech"),
                .linkedFramework("Security"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreAudio"),
                // Activities: calendar, Bluetooth connect/disconnect (permission-gated, see BluetoothWatcher).
                .linkedFramework("EventKit"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreBluetooth"),
                // Apple's on-device model (macOS 26+). Weak so HeyKiki still launches on macOS 14/15.
                .unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "FoundationModels"]),
            ]
        ),
        // The small command Claude Code runs for its hooks (bundled as HeyKiki.app/Contents/Helpers/heykiki-hook).
        .executableTarget(name: "NudgeHook", dependencies: ["NudgeCore"], path: "Sources/NudgeHook"),
        // Dependency-free test runner (the machine has Command Line Tools only, no Xcode/XCTest guarantee).
        .executableTarget(name: "NudgeSelfTest", dependencies: ["NudgeCore"], path: "Sources/NudgeSelfTest"),
    ]
)
