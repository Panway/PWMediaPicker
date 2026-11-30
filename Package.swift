// swift-tools-version:5.7
import PackageDescription

// 仓库根目录就是包根目录：Package.swift 放这里，源码在 Sources/ 下按 Model / Service / Support / UI 分组。
// 宿主工程可以直接在 Xcode 里 Add Local Package 引用根目录，
// 也可以把 Sources 整个目录拖进自己的工程，二选一都行。
let package = Package(
    name: "MediaPicker",
    platforms: [
        // 计划书要求最低 iOS 15；macCatalyst 15 对应 macOS 12
        .iOS(.v15),
        .macCatalyst(.v15)
    ],
    products: [
        .library(name: "MediaPicker", targets: ["MediaPicker"])
    ],
    targets: [
        // path 指到 Sources，省掉默认的 Sources/MediaPicker 那一层；
        // 子目录（Model/Service/Support/UI）SwiftPM 会自动递归扫描，不用逐个声明
        .target(
            name: "MediaPicker",
            path: "Sources"
        )
    ]
)
