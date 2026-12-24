// swift-tools-version: 6.2

import PackageDescription

let settings: [SwiftSetting] = [
  .swiftLanguageMode(.v6),
  .treatAllWarnings(as: .error),
]

let package = Package(
  name: "NetworkTrackerKit",
  platforms: [.macOS(.v26)],
  products: [
    .library(name: "TrackerCore", targets: ["TrackerCore"]),
    .library(name: "TrackerCollector", targets: ["TrackerCollector"]),
    .library(name: "TrackerStorage", targets: ["TrackerStorage"]),
    .library(name: "TrackerUI", targets: ["TrackerUI"]),
    .library(name: "TrackerTestSupport", targets: ["TrackerTestSupport"]),
  ],
  dependencies: [
    .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.1")
  ],
  targets: [
    .target(name: "TrackerCore", swiftSettings: settings),
    .target(name: "TrackerCollector", dependencies: ["TrackerCore"], swiftSettings: settings),
    .target(
      name: "TrackerStorage",
      dependencies: ["TrackerCore", .product(name: "GRDB", package: "GRDB.swift")],
      swiftSettings: settings
    ),
    .target(name: "TrackerUI", dependencies: ["TrackerCore"], swiftSettings: settings),
    .target(name: "TrackerTestSupport", dependencies: ["TrackerCore"], swiftSettings: settings),
    .testTarget(
      name: "TrackerCoreTests",
      dependencies: ["TrackerCore", "TrackerTestSupport"],
      swiftSettings: settings
    ),
    .testTarget(
      name: "TrackerCollectorTests",
      dependencies: ["TrackerCollector", "TrackerCore", "TrackerTestSupport"],
      swiftSettings: settings
    ),
    .testTarget(
      name: "TrackerStorageTests",
      dependencies: [
        "TrackerStorage", "TrackerCore", "TrackerTestSupport",
        // Lets tests inspect the schema directly.
        .product(name: "GRDB", package: "GRDB.swift"),
      ],
      swiftSettings: settings
    ),
    .testTarget(
      name: "TrackerUITests",
      dependencies: ["TrackerUI", "TrackerCore", "TrackerTestSupport"],
      swiftSettings: settings
    ),
  ]
)
