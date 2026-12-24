// swift-tools-version: 5.9

// Le banc des fichiers que l'app et l'extension partagent. Voir test_ios_core.sh.

import PackageDescription

let package = Package(
  name: "PushCore",
  dependencies: [
    .package(url: "https://github.com/apple/swift-crypto.git", from: "4.0.0")
  ],
  targets: [
    .target(name: "PushCore", dependencies: [.product(name: "Crypto", package: "swift-crypto")]),
    .testTarget(name: "PushCoreTests", dependencies: ["PushCore"]),
  ]
)
