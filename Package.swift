// swift-tools-version: 6.1
import PackageDescription

// Pins: newer javascript, python, yaml and css releases add scanner.c only when
// `fileExists("src/scanner.c")` holds, which is false when evaluated as a
// dependency, so the scanner never links. Bump only to a release whose
// manifest lists the scanner unconditionally.
let grammars: [(url: String, version: Version, package: String, product: String)] = [
    ("https://github.com/alex-pinkus/tree-sitter-swift", "0.7.4-with-generated-files", "tree-sitter-swift", "TreeSitterSwift"),
    ("https://github.com/tree-sitter/tree-sitter-php", "0.26.0", "tree-sitter-php", "TreeSitterPHP"),
    ("https://github.com/tree-sitter/tree-sitter-typescript", "0.23.2", "tree-sitter-typescript", "TreeSitterTypeScript"),
    ("https://github.com/tree-sitter/tree-sitter-javascript", "0.23.1", "tree-sitter-javascript", "TreeSitterJavaScript"),
    ("https://github.com/tree-sitter/tree-sitter-python", "0.23.6", "tree-sitter-python", "TreeSitterPython"),
    ("https://github.com/tree-sitter/tree-sitter-go", "0.25.0", "tree-sitter-go", "TreeSitterGo"),
    ("https://github.com/tree-sitter/tree-sitter-rust", "0.24.2", "tree-sitter-rust", "TreeSitterRust"),
    ("https://github.com/tree-sitter/tree-sitter-ruby", "0.23.1", "tree-sitter-ruby", "TreeSitterRuby"),
    ("https://github.com/tree-sitter/tree-sitter-bash", "0.25.1", "tree-sitter-bash", "TreeSitterBash"),
    ("https://github.com/tree-sitter/tree-sitter-json", "0.24.8", "tree-sitter-json", "TreeSitterJSON"),
    ("https://github.com/tree-sitter-grammars/tree-sitter-yaml", "0.7.0", "tree-sitter-yaml", "TreeSitterYAML"),
    ("https://github.com/tree-sitter/tree-sitter-css", "0.23.2", "tree-sitter-css", "TreeSitterCSS"),
    ("https://github.com/tree-sitter/tree-sitter-html", "0.23.2", "tree-sitter-html", "TreeSitterHTML"),
    ("https://github.com/tree-sitter-grammars/tree-sitter-markdown", "0.5.4", "tree-sitter-markdown", "TreeSitterMarkdown"),
    ("https://github.com/tree-sitter/tree-sitter-cpp", "0.23.4", "tree-sitter-cpp", "TreeSitterCPP"),
    ("https://github.com/tree-sitter/tree-sitter-java", "0.23.5", "tree-sitter-java", "TreeSitterJava"),
    ("https://github.com/tree-sitter-grammars/tree-sitter-toml", "0.7.0", "tree-sitter-toml", "TreeSitterTOML"),
]

let package = Package(
    name: "pr-review",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "PRReviewKit", targets: ["PRReviewKit"]),
        .library(name: "PRReviewDesktop", targets: ["PRReviewDesktop"]),
        .executable(name: "pr-review", targets: ["pr-review"]),
        .executable(name: "PRReviewApp", targets: ["PRReviewApp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/aaurelions/SwiftFlow.git", exact: "0.1.1"),
        .package(url: "https://github.com/tree-sitter/swift-tree-sitter", exact: "0.10.0"),
    ] + grammars.map { .package(url: $0.url, exact: $0.version) },
    targets: [
        .target(
            name: "PRReviewKit",
            path: "Sources/PRReviewKit"
        ),
        .target(
            name: "PRReviewSyntax",
            dependencies: [
                "PRReviewKit",
                .product(name: "SwiftTreeSitter", package: "swift-tree-sitter"),
            ] + grammars.map { .product(name: $0.product, package: $0.package) },
            path: "Sources/PRReviewSyntax",
            resources: [.copy("Queries")]
        ),
        .executableTarget(
            name: "pr-review",
            dependencies: ["PRReviewKit"],
            path: "Sources/pr-review"
        ),
        .executableTarget(
            name: "PRReviewApp",
            dependencies: ["PRReviewKit", "PRReviewDesktop"],
            path: "PRReviewApp",
            exclude: ["Resources"],
            sources: ["App"]
        ),
        .target(
            name: "PRReviewBenchmarkSupport",
            dependencies: ["PRReviewKit"],
            path: "Sources/PRReviewBenchmarkSupport"
        ),
        .target(
            name: "PRReviewDesktop",
            dependencies: [
                "PRReviewKit",
                "PRReviewSyntax",
                .product(name: "SwiftFlow", package: "SwiftFlow"),
            ],
            path: "Sources/PRReviewDesktop"
        ),
        .executableTarget(
            name: "PRReviewBench",
            dependencies: ["PRReviewBenchmarkSupport", "PRReviewKit", "PRReviewDesktop", "PRReviewSyntax"],
            path: "Sources/PRReviewBench"
        ),
        .executableTarget(
            name: "PRReviewSpike",
            dependencies: ["PRReviewBenchmarkSupport", "PRReviewKit"],
            path: "Sources/PRReviewSpike"
        ),
        .testTarget(
            name: "PRReviewKitTests",
            dependencies: ["PRReviewKit", "PRReviewBenchmarkSupport"],
            path: "Tests/PRReviewKitTests"
        ),
        .testTarget(
            name: "PRReviewSyntaxTests",
            dependencies: ["PRReviewKit", "PRReviewSyntax"],
            path: "Tests/PRReviewSyntaxTests"
        ),
        .testTarget(
            name: "PRReviewDesktopTests",
            dependencies: ["PRReviewKit", "PRReviewDesktop", "PRReviewSyntax"],
            path: "Tests/PRReviewDesktopTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
