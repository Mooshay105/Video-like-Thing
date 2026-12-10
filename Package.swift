// swift-tools-version: 5.10

import PackageDescription

let package: Package = Package(
    name: "Video-like Thing",
    products: [
        .library(name: "MovieAtoms", targets: ["MovieAtoms"]),
        .executable(name: "Video-like Thing", targets: ["Video-like Thing"]),
    ],
    targets: [
        .target(name: "MovieAtoms"),
        .executableTarget(
            name: "Video-like Thing",
            dependencies: ["MovieAtoms"],
            path: "Sources/CLI"
        ),
        .testTarget(
            name: "MovieAtomsTests",
            dependencies: ["MovieAtoms"]
        ),
    ]
)
