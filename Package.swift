// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MacBar",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "MacBar", targets: ["MacBar"]),
    ],
    targets: [
        .target(name: "MacBarCore"),
        .executableTarget(
            name: "MacBar",
            dependencies: ["MacBarCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("EventKit"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("IOKit"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(name: "MacBarCoreTests", dependencies: ["MacBarCore"]),
    ],
    swiftLanguageModes: [.v5]
)
