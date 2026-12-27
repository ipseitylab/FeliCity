// swift-tools-version: 6.4
import PackageDescription

// Scope the export policy to the player executable. Applying it to every
// partial link would also hide the C ABI from the Swift game module.
let playerBuild = Context.environment["FELICITY_PLAYER_BUILD"] == "1"
let playerLink: [LinkerSetting] = playerBuild
    ? [.unsafeFlags(["-Xlinker", "-exported_symbol", "-Xlinker", "__mh_execute_header"])] : []
let playerCore: [CXXSetting] = playerBuild ? [.define("FELICITY_PLAYER")] : []
// Bare SwiftPM executables have no application Info.plist.
let gameResources: [Resource] = [.copy("Resources")] + (playerBuild ? [] : [.copy("../../Scripts/version.conf")])

let package = Package(
    name: "Felicity",
    platforms: [.macOS(.v27)],
    products: [
        .executable(name: "Felicity", targets: ["Felicity"]),
        .library(name: "FelicityContracts", targets: ["FelicityContracts"]),
        .executable(name: "felicity-check", targets: ["FelicityCheck"]),
    ],
    targets: [
        .target(name:"CivicCore",publicHeadersPath:"include",cxxSettings:[.unsafeFlags(["-O3", "-ffp-contract=off"])] + playerCore),
        .executableTarget(name: "Felicity", dependencies: ["FelicityContracts","CivicCore"], resources: gameResources, linkerSettings: playerLink),
        .testTarget(name: "FelicityTests", dependencies: ["Felicity"]),
        .target(name: "FelCodec", publicHeadersPath: "include", cSettings: [.unsafeFlags(["-O3","-fvisibility=hidden"])],
                linkerSettings: [.linkedLibrary("icucore")]),
        .target(name: "FelicityContracts", dependencies: ["FelCodec"], resources: [.copy("Specs")]),
        .executableTarget(name: "FelicityCheck", dependencies: ["FelicityContracts"]),
        .testTarget(name: "FelicityContractsTests", dependencies: ["FelicityContracts"]),
    ],
    cxxLanguageStandard: .cxx20)
