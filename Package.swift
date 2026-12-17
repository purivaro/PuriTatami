// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PuriTidy",
    platforms: [.macOS(.v14)],
    targets: [
        // คำนวณตำแหน่งล้วน ๆ ไม่แตะระบบ — ทดสอบได้ด้วย swift test
        .target(name: "TidyCore", path: "Sources/TidyCore"),
        .executableTarget(name: "PuriTidy", dependencies: ["TidyCore"], path: "Sources/PuriTidy"),
        .testTarget(name: "TidyCoreTests", dependencies: ["TidyCore"], path: "Tests/TidyCoreTests"),
        .testTarget(name: "PuriTidyTests", dependencies: ["PuriTidy"], path: "Tests/PuriTidyTests"),
    ]
)
