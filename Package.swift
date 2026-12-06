// swift-tools-version:6.0
// GitAgent: the repository a project lives in on GitHub or GitLab, as a Granite agent package. It says where a folder
// stands (its remote, owner, visibility, branch, how far ahead or behind, the head commit's checks), works out the
// route a plan needs (which owner and why, whether the name is free, how the repository tags and releases), and does
// the work a step asks for: create, push, tag, release, pull request, workflow, settings, mirror. Everything goes
// through the host's own CLI (`gh`, `glab`) with the login the CLI already has, and everything it does is read back
// before it is said to be done. The machinery is a library of its own, GitCore (no Granite), with every process
// behind one protocol, so its tests run on recorded answers. An app that links the package finds the `git` agent
// through Granite's roster, with nothing listed by hand.

import PackageDescription

let package = Package(
    name: "GitAgent",
    // As the family's other agents: macOS 26.
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "GitAgent", targets: ["GitAgent"]),
        .library(name: "GitCore", targets: ["GitCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/riteshpakala/Granite.git", revision: "37777b76273e3d859389f639f18f9d8716f211ae"),
    ],
    targets: [
        // The machinery, extractable on its own: owner routing, the commands, what they answer, the actions. No
        // Granite, no UI.
        .target(
            name: "GitCore",
            swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(
            name: "GitAgent",
            dependencies: ["GitCore", .product(name: "GraniteAgents", package: "Granite")],
            swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(
            name: "GitCoreTests",
            dependencies: ["GitCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(
            name: "GitAgentTests",
            dependencies: ["GitAgent", "GitCore", .product(name: "GraniteAgents", package: "Granite")],
            swiftSettings: [.swiftLanguageMode(.v6)]),
    ]
)
