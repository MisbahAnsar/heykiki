// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Nudge",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Nudge", targets: ["Nudge"]),
        .executable(name: "NudgeSelfTest", targets: ["NudgeSelfTest"]),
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
            ]
        ),
        // Dependency-free test runner (the machine has Command Line Tools only, no Xcode/XCTest guarantee).
        .executableTarget(name: "NudgeSelfTest", dependencies: ["NudgeCore"], path: "Sources/NudgeSelfTest"),
    ]
)
