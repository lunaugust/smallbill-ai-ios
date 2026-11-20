// swift-tools-version: 6.4
import PackageDescription

// The Linux Swift driver passes --sysroot to Clang. Darwin's linker driver
// also needs -isysroot to derive the linked SDK version for native Liquid Glass.
let sdkLinkSettings: [LinkerSetting] = Context.environment["SMALLBILL_IPHONEOS_SDK"].map { sdk in
    [.unsafeFlags(["-Xclang-linker", "-isysroot", "-Xclang-linker", sdk], .when(platforms: [.iOS]))]
} ?? []

let package = Package(
    name: "SmallBillAI",
    defaultLocalization: "es",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "SmallBillAI", targets: ["SmallBillAI"]),
        .library(name: "SmallBillShare", targets: ["SmallBillShare"]),
        .library(name: "SmallBillAction", targets: ["SmallBillAction"])
    ],
    targets: [
        .target(name: "SmallBillCore"),
        .target(
            name: "SmallBillAI",
            dependencies: ["SmallBillCore", "SmallBillImport"],
            linkerSettings: sdkLinkSettings
        ),
        .target(name: "SmallBillImport", dependencies: ["SmallBillCore"], resources: [.process("Resources")]),
        .target(
            name: "SmallBillShare",
            dependencies: ["SmallBillCore", "SmallBillImport"],
            linkerSettings: sdkLinkSettings + [
                // iOS looks up this class by name, so the linker must pull it from the package archive.
                .unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_OBJC_CLASS_$_SmallBillShareViewController"], .when(platforms: [.iOS]))
            ]
        ),
        .target(
            name: "SmallBillAction",
            dependencies: ["SmallBillCore", "SmallBillImport"],
            linkerSettings: sdkLinkSettings + [
                .unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_OBJC_CLASS_$_SmallBillActionViewController"], .when(platforms: [.iOS]))
            ]
        ),
        .testTarget(name: "SmallBillCoreTests", dependencies: ["SmallBillCore", "SmallBillImport"], resources: [.copy("Fixtures")])
    ]
)
