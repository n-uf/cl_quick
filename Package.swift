// swift-tools-version: 6.0
// cl_quick's parts that stand on their own, as a SwiftPM package: for an editor (SourceKit-LSP) and for a quick typecheck after an edit
// (`swift build`, or `scripts/package.sh`, which checks this file too). It ships nothing: build.sh is what builds cl_quick.app, by
// scripts/modules.sh with its own flags (-Osize -wmo, the import lint, the stamps), and the app itself (Sources/, still the Swift 5 mode)
// isn't here.
//
//   cl_speech    Modules/cl_speech/: the voice engines, over Apple's frameworks alone
//   quick_ui     Modules/quick_ui/: every view of the app's
//
// cl_kit and cl_ui are the vendored tags (Vendor/CL_KIT and CL_UI name them), or the checkouts CL_KIT_LOCAL and CL_UI_LOCAL name, as in
// scripts/modules.sh. No target here holds agent-usage's library, so AGENT_USAGE_LOCAL is cl_kit's own manifest's to read and changes nothing
// that is built. No target has `unsafeFlags`.
import Foundation
import PackageDescription

/// Where a library is: the checkout `local` names, else the vendored tag Vendor/`pin` names.
func library(_ name: String, _ pin: String, local: String) -> Package.Dependency {
    if let path = Context.environment[local], !path.isEmpty { return .package(name: name, path: path) }
    guard let line = try? String(contentsOfFile: Context.packageDirectory + "/Vendor/" + pin, encoding: .utf8), let tag = line.split(separator: " ").first else {
        fatalError("no Vendor/\(pin): run scripts/vendor.sh")
    }
    return .package(name: name, path: "Vendor/\(name)-\(tag)")
}

func kit(_ names: String...) -> [Target.Dependency] { names.map { .product(name: $0, package: "cl_kit") } }
func ui(_ names: String...) -> [Target.Dependency] { names.map { .product(name: $0, package: "cl_ui") } }

let strict: [SwiftSetting] = [.swiftLanguageMode(.v6)]

let package = Package(
    name: "cl_quick",
    platforms: [.macOS(.v13)],
    products: [.library(name: "cl_speech", targets: ["cl_speech"]), .library(name: "quick_ui", targets: ["quick_ui"])],
    dependencies: [library("cl_kit", "CL_KIT", local: "CL_KIT_LOCAL"), library("cl_ui", "CL_UI", local: "CL_UI_LOCAL")],
    targets: [
        .target(name: "cl_speech", path: "Modules/cl_speech", exclude: ["README.md"], swiftSettings: strict),
        .target(name: "quick_ui", dependencies: ["cl_speech"] + ui("cl_ui") + kit("ProfileCore", "AddressPrivacy", "MenuRows"), path: "Modules/quick_ui",
                swiftSettings: strict),
    ],
    swiftLanguageModes: [.v6]
)
