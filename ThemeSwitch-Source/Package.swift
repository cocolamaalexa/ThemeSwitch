// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ThemeSwitch",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "ThemeSwitch", targets: ["ThemeSwitch"])
    ],
    targets: [
        .executableTarget(name: "ThemeSwitch"),
        .testTarget(name: "ThemeSwitchTests", dependencies: ["ThemeSwitch"])
    ]
)
