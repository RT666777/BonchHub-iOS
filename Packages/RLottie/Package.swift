// swift-tools-version: 6.0
//
// rlottie — растеризатор Lottie из Samsung/rlottie (MIT), тот же движок,
// которым рисует стикеры Telegram. Исходники лежат здесь целиком, с
// локальными правками — какими и зачем, см. README.md.

import PackageDescription

let package = Package(
    name: "RLottie",
    platforms: [.iOS(.v18), .macCatalyst(.v18), .macOS(.v14)],
    products: [
        .library(name: "RLottie", targets: ["RLottie"]),
    ],
    targets: [
        .target(
            name: "RLottie",
            path: "Sources/RLottie",
            cxxSettings: [
                .headerSearchPath("config"),
                .headerSearchPath("inc"),
                .headerSearchPath("src/lottie"),
                .headerSearchPath("src/lottie/zip"),
                .headerSearchPath("src/vector"),
                .headerSearchPath("src/vector/freetype"),
                .headerSearchPath("src/vector/stb"),
                .define("NDEBUG"),
                // Чужой код: его предупреждения в сборке приложения не нужны.
                .unsafeFlags(["-w"]),
            ]
        ),
    ],
    cxxLanguageStandard: .cxx17
)
