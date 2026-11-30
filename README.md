# MediaPicker

一个用 UIKit 写的图片 / 视频选择器，支持 iOS 15+ 和 Mac Catalyst（macOS 12+）。

设计文档见仓库根目录的 `MediaPickerPlan.md`，实现按那份任务书落地，功能与验收项一一对应。

## 功能

| 模块 | 说明 |
| --- | --- |
| 相册权限 | 完整授权、有限授权、拒绝、受限四种状态都有对应界面 |
| 网格 | 自动列数（最小单元格约 100pt），iPhone 竖屏 3 列，iPad / Mac 更多列 |
| 单元格 | 创建时间、磁盘占用；视频显示时长，Live Photo 有 LIVE 角标 |
| 筛选 | 类型（全部 / 图片 / 视频）+ 时间段 + 文件大小区间，可叠加 |
| 排序 | 日期 / 大小 / 视频时长，各支持正序倒序 |
| 多选 | 点选 + 横向滑动连选，滑到列表边缘自动滚动，反向滑回可取消 |
| 底部栏 | 已选数量、总大小、未知大小提示、完成按钮 |
| 刷新 | 监听相册变化，0.3 秒防抖后自动刷新 |
| 兜底 | 无相册权限时可退回系统 `PHPickerViewController` |

## 运行 Demo

1. 用 Xcode 打开 `MediaPickerDemo/MediaPickerDemo.xcodeproj`。
2. 顶部运行目标选 `My Mac (Mac Catalyst)`，直接 Run。
3. 第一次运行会弹相册权限，允许后即可看到本机照片。
4. 点「打开媒体选择器」，试试筛选、排序和横向滑动多选。

如果本机「照片」App 是空的，先往里面拖几张图片或视频，再重新打开选择器。

命令行编译与单测：

```bash
cd MediaPickerDemo

# 编译（Mac Catalyst）
xcodebuild -project MediaPickerDemo.xcodeproj -scheme MediaPickerDemo \
  -destination 'platform=macOS,variant=Mac Catalyst' \
  -derivedDataPath ./build_catalyst build

# 单元测试（排序、筛选、格式化，不依赖真实相册）
xcodebuild test -project MediaPickerDemo.xcodeproj -scheme MediaPickerDemo \
  -destination 'platform=macOS,variant=Mac Catalyst' \
  -derivedDataPath ./build_catalyst \
  -parallel-testing-enabled NO -only-testing:MediaPickerDemoTests \
  CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates
```

如果报签名错误，补上 `DEVELOPMENT_TEAM=<你的 Team ID>`。

部分 Xcode 版本下，Catalyst 的测试宿主会卡在 `The test runner hung before establishing connection`，和组件代码无关，排查过程见 `SELF_TEST.md`。

真遇到时，把 destination 换成 iOS 模拟器或真机再用。这条路本次没有实测，只能说它绕开了出问题的 Catalyst 宿主。只想确认逻辑的话，用下面的逻辑自检更快。

### 逻辑自检（最快）

排序、筛选、格式化三个模块不依赖 UI，可以直接编成命令行程序跑断言，几秒钟出结果：

```bash
sh Scripts/logic-check/run.sh
```

不需要 Xcode 工程、不需要签名、不经过 XCTest。41 项断言覆盖排序的六种组合、大小筛选边界、时间段规范化、条件填反自动交换、格式化文案。

## 集成到自己的工程

### 方式一：Swift Package（推荐）

Xcode 菜单 `File > Add Package Dependencies... > Add Local...`，选中仓库根目录（有 `Package.swift` 的那一层），把 `MediaPicker` 库加到 App target。

### 方式二：直接拖源码

把 `Sources` 整个目录拖进工程，勾选 `Copy items if needed` 和 App target。

无论哪种方式，都要在 Info.plist 里加一条相册用途说明，否则一访问相册就闪退：

```xml
<key>NSPhotoLibraryUsageDescription</key>
<string>需要访问相册，用于浏览并选择照片和视频。</string>
```

## 用法

```swift
import MediaPicker

var configuration = MediaPickerViewController.Configuration()
configuration.maxSelectionCount = 9                 // 0 表示不限
configuration.initialSort = MediaSort(field: .date, ascending: false)

let picker = MediaPickerViewController(configuration: configuration)
picker.onFinish = { assets in
    // 按用户选择顺序返回 PHAsset，后续下载原图由业务方自己决定
    print("选了 \(assets.count) 个")
}
picker.onCancel = {
    print("取消")
}

// 选择器用 navigationItem 放取消 / 筛选 / 排序按钮，所以外面包一层导航控制器
let navigationController = UINavigationController(rootViewController: picker)
navigationController.modalPresentationStyle = .fullScreen
present(navigationController, animated: true)
```

自定义初始筛选条件：

```swift
let filter = MediaFilter(
    type: .video,
    startDate: Calendar.current.date(byAdding: .day, value: -30, to: Date()),
    endDate: Date(),
    minSize: 10_000_000,      // 10 MB，十进制
    maxSize: 100_000_000      // 100 MB
)
configuration.initialFilter = filter
```

## 目录

仓库根目录就是包根目录。`Sources/` 下按职责分四组，不再套 `Sources/MediaPicker/` 这一层。

```
.
├── Package.swift                         包定义，target 的 path 指向 Sources
├── Sources/
│   ├── Model/
│   │   ├── MediaItem.swift               轻量模型，不持有原图
│   │   ├── MediaFilter.swift             筛选条件 + 规范化 + 大小匹配
│   │   └── MediaSort.swift               排序条件 + 纯函数排序
│   ├── Service/
│   │   ├── PhotoAuthorizationManager.swift   相册权限四态
│   │   ├── MediaRepository.swift             fetch + 内存过滤排序
│   │   └── FileSizeProvider.swift            大小读取、缓存、后台批量统计
│   ├── Support/
│   │   ├── MediaFormatters.swift         时间 / 大小 / 时长格式化
│   │   └── MediaSelectionStore.swift     选中顺序与总大小
│   └── UI/
│       ├── MediaPickerViewController.swift   主页面，串起整条流水线
│       ├── MediaPickerCell.swift             网格单元格
│       ├── FilterViewController.swift        底部筛选面板
│       ├── SelectionBarView.swift            底部已选栏
│       ├── StatusOverlayView.swift           空状态 / 权限提示页
│       └── SwipeSelectionHandler.swift       横向滑动多选
├── MediaPickerDemo/                      Demo 工程，用本地包引用根目录
├── Scripts/logic-check/                  逻辑层自检脚本，不用 XCTest
├── MediaPickerPlan.md                    原始任务书
└── SELF_TEST.md                          自测记录
```

Demo 在 `MediaPickerDemo/`，只依赖公开 API，可以当接入示例看。

## 自测情况

完整记录见 `SELF_TEST.md`，结论摘要：

- 排序、筛选、格式化 41 项逻辑断言全部通过。
- 在 Mac Catalyst 上编译零错误、零警告，App 可正常启动。
- 权限场景、滑动多选、选中态保持、相册变化刷新、兜底选择器经代码审查确认，需要人工点一遍的项在 `SELF_TEST.md` 里列了清单。
- 万张照片规模的流畅度未实测，本机没有该规模的相册。

## 几个实现上的取舍

1. 文件大小没有公开 API。`PHAsset` 不暴露大小，这里用 `PHAssetResource` 的 KVC key `fileSize` 读取，收敛在 `FileSizeProvider` 里，读不到就显示 `--`。这是业内常见做法，但属于非公开 key，上架审核和未来系统版本都有风险，商用前请自行评估。
2. 大小统一按十进制：1 MB = 1,000,000 字节，和系统「照片」App、`ByteCountFormatter.file` 一致。筛选 10–100 MB 与界面显示的数字能对上。
3. 类型和时间段在数据库层过滤（`PHFetchOptions.predicate`）；大小和时长排序只能在内存里做，所以列表用轻量模型 `MediaItem`，不持有图片数据。
4. 排序规则写在一个纯函数里：大小未知永远排最后；图片没有时长，按时长排序时无论正序倒序都排在视频后面；主字段相等时按创建时间倒序、再用 id 兜底，保证列表稳定不闪动。
5. 滑动多选只在横向起手时接管手势，纵向仍然交给列表滚动。手指靠近上下边缘 60pt 时用 `CADisplayLink` 持续滚动，滚动过程中按手指位置重新计算区间。
6. 筛选和排序不会清空已选项。被条件过滤掉的已选项仍然保留在 `MediaSelectionStore` 里，底部栏显示的是总选中数量。

## 已知限制

- 只回调 `[PHAsset]`，不做裁剪、编辑、导出、大图预览、相册切换，这些不在任务书范围内。
- iCloud 照片没下载到本地时，缩略图可能先出现低清版本，大小也可能读不到，显示 `--`，不会卡住列表。
- 系统选择器兜底模式没有筛选、排序和大小信息，界面上已注明。
- 有限授权（`.limited`）下只能看到用户授权的部分照片，点顶部「管理」可以补选。

## License

MIT，见 `LICENSE`。
