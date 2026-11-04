// swift-tools-version: 6.0
import PackageDescription

// No dependencies on purpose: everything Flipix does is in these sources and Apple's frameworks.
let package = Package(
    name: "Flipix",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Flipix", targets: ["Flipix"])],
    targets: [.executableTarget(name: "Flipix")],
    swiftLanguageModes: [.v5]
)
