// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IconHider",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "IconHider", targets: ["IconHider"])
    ],
    targets: [
        // Einzige Stelle, die das private macOS-27-Framework anfasst. Objective-C,
        // damit Exceptions einer geänderten privaten API abgefangen werden können.
        .target(
            name: "MenuBarPrivate",
            path: "Sources/MenuBarPrivate",
            publicHeadersPath: "include"
        ),
        // Reine Logik ohne AppKit: Zuordnung, Erlaubt-Liste, Zustandssteuerung.
        // Alles hier ist mit Tests abgedeckt.
        .target(
            name: "IconHiderCore",
            path: "Sources/IconHiderCore"
        ),
        // Die App: Menüleisten-Knopf, Einstellungen, Bedienungshilfen, Kurzbefehl.
        .executableTarget(
            name: "IconHider",
            dependencies: ["IconHiderCore", "MenuBarPrivate"],
            path: "Sources/IconHider"
        ),
        .testTarget(
            name: "IconHiderCoreTests",
            dependencies: ["IconHiderCore"],
            path: "Tests/IconHiderCoreTests"
        )
    ]
)
