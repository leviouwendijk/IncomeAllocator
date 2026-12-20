// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "IncomeTests",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(
            name: "t_income",
            targets: ["IncomeTestFlows"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/swift-tooling/TestFlows.git", branch: "master"),
        .package(url: "https://github.com/lco-langs/Frame.git", branch: "master"),
        .package(path: ".."),
    ],
    targets: [
        .executableTarget(
            name: "IncomeTestFlows",
            dependencies: [
                .product(name: "Income", package: "IncomeAllocator"),
                .product(name: "Roots", package: "Frame"),
                .product(name: "TestFlows", package: "TestFlows"),
            ]
        ),
    ]
)
