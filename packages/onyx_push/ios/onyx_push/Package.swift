// swift-tools-version: 5.9

// Les notifications instantanées d'Onyx sur iPhone : l'abonnement auprès
// d'Apple et du relais. L'affichage est dans app/ios/NotificationService, qui
// compile aussi des fichiers d'ici, comme NoticeContent (l'appui long) et
// OnyxLive (l'écran verrouillé et la Dynamic Island).

import PackageDescription

let package = Package(
  name: "onyx_push",
  platforms: [
    // Le plancher de l'app ; les activités en direct demandent iOS 16.2.
    .iOS("18.0")
  ],
  products: [
    .library(name: "onyx-push", targets: ["onyx_push"])
  ],
  dependencies: [
    .package(name: "FlutterFramework", path: "../FlutterFramework")
  ],
  targets: [
    .target(
      name: "onyx_push",
      dependencies: [
        .product(name: "FlutterFramework", package: "FlutterFramework")
      ]
    )
  ]
)
