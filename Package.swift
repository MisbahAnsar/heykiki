// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Nudge",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Nudge", targets: ["Nudge"]),
        .executable(name: "NudgeSelfTest", targets: ["NudgeSelfTest"]),
    ],
    dependencies: [
        // First third-party dependency: auto-updates for the website DMG (not the Mac App Store).
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
    ],
    targets: [
        // Pure, UI-free logic (models, layout math, bridge protocol, assistant scaffolding).
        .target(name: "NudgeCore", path: "Sources/NudgeCore"),
        // Our own few lines of Objective-C: AVFoundation raises exceptions, which Swift can't catch.
        .target(name: "NudgeSafeAudio", path: "Sources/NudgeSafeAudio"),
        // The macOS app: AppKit window management + SwiftUI Island.
        .executableTarget(
            name: "Nudge",
            dependencies: ["NudgeCore", "NudgeSafeAudio", "Sparkle"],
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
                .linkedFramework("UserNotifications"),
                // Apple's on-device model (macOS 26+). Weak so HeyKiki still launches on macOS 14/15.
                // Sparkle lives in Contents/Frameworks (copied by scripts/build-app.sh).
                .unsafeFlags([
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                    "-Xlinker", "-weak_framework", "-Xlinker", "FoundationModels",
                ]),
            ]
        ),
        // Dependency-free test runner (the machine has Command Line Tools only, no Xcode/XCTest guarantee).
        .executableTarget(name: "NudgeSelfTest", dependencies: ["NudgeCore"], path: "Sources/NudgeSelfTest"),
    ]
)
