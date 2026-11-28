// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ModelAuditCore",
    platforms: [.iOS(.v17), .macOS(.v12)],
    products: [
        .library(name: "ModelAuditCore", targets: ["ModelAuditCore"])
    ],
    targets: [
        .target(
            name: "ModelAuditCore",
            path: "ModelAudit/Core"
        ),
        .testTarget(
            name: "ModelAuditCoreTests",
            dependencies: ["ModelAuditCore"],
            path: "ModelAuditCoreTests"
        )
    ]
)
