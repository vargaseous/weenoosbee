// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Weenoosbee",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "Weenoosbee", targets: ["Weenoosbee"])],
    targets: [.executableTarget(name: "Weenoosbee")]
)
