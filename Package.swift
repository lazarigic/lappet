// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Lappet",
    platforms: [.macOS(.v14)],
    targets: [
        // Everything lives in LappetCore so the tests can import it.
        .target(name: "LappetCore", path: "Sources/LappetCore"),
        .executableTarget(name: "Lappet", dependencies: ["LappetCore"], path: "Sources/Lappet"),
        .testTarget(name: "LappetCoreTests", dependencies: ["LappetCore"], path: "Tests/LappetCoreTests"),
    ]
)
