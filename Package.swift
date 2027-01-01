// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "PanxoChatAds",
  // macOS is only for the tests: no ad is asked for there.
  platforms: [.iOS(.v15), .macOS(.v13)],
  products: [.library(name: "PanxoChatAds", targets: ["PanxoChatAds"])],
  targets: [
    .target(name: "PanxoChatAds", resources: [.copy("PrivacyInfo.xcprivacy")], swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]),
  ]
)
