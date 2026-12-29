// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "TanuIME",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/azooKey/AzooKeyKanaKanjiConverter.git", exact: "0.11.2", traits: [])
    ],
    targets: [
        .target(name: "CLua"),
        .executableTarget(name: "TanuIME", dependencies: [
            "CLua",
            .product(name: "KanaKanjiConverterModuleWithDefaultDictionary", package: "AzooKeyKanaKanjiConverter")
        ]),
        .testTarget(name: "TanuIMETests", dependencies: ["TanuIME"])
    ],
    swiftLanguageModes: [.v5]
)
