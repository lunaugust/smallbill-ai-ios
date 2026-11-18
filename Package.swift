// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "SmallBillAI",
    defaultLocalization: "es",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "SmallBillAI", targets: ["SmallBillAI"]),
        .library(name: "SmallBillShare", targets: ["SmallBillShare"])
    ],
    targets: [
        .target(name: "SmallBillCore"),
        .target(name: "SmallBillAI", dependencies: ["SmallBillCore"], resources: [.process("Resources")]),
        .target(
            name: "SmallBillShare",
            dependencies: ["SmallBillCore"],
            linkerSettings: [
                // iOS looks up this class by name, so the linker must pull it from the package archive.
                .unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_OBJC_CLASS_$_SmallBillShareViewController"], .when(platforms: [.iOS]))
            ]
        ),
        .testTarget(name: "SmallBillCoreTests", dependencies: ["SmallBillCore"], resources: [.copy("Fixtures")])
    ]
)
