// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PuriTatami",
    platforms: [.macOS(.v14)],
    targets: [
        // คำนวณตำแหน่งล้วน ๆ ไม่แตะระบบ — ทดสอบได้ด้วย swift test
        .target(name: "TidyCore", path: "Sources/TidyCore"),
        .executableTarget(name: "PuriTatami", dependencies: ["TidyCore"], path: "Sources/PuriTatami"),
        .testTarget(name: "TidyCoreTests", dependencies: ["TidyCore"], path: "Tests/TidyCoreTests"),
        .testTarget(name: "PuriTatamiTests", dependencies: ["PuriTatami"], path: "Tests/PuriTatamiTests"),
    ]
)
