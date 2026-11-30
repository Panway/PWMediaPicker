# MediaPicker

一个用 UIKit 写的图片 / 视频选择器，支持 iOS 15+ 和 Mac Catalyst（macOS 12+）。

设计文档见仓库根目录的 `MediaPickerPlan.md`，实现按那份任务书落地，功能与验收项一一对应。

## 功能

| 模块 | 说明 |
| --- | --- |
| 相册权限 | 完整授权、有限授权、拒绝、受限四种状态都有对应界面 |
| 网格 | 每行默认 4 列（`Configuration.columnsPerRow` 可改），iPhone 竖屏就是设定值；iPad / Mac 宽窗口自动补列，保证单元格不小于 100pt |
| 单元格 | 创建时间、磁盘占用；视频显示时长，Live Photo 有 LIVE 角标。格子越窄信息越精简：3 列带年份，4–5 列省年份，6 列以上只留月日并隐藏时长角标 |
| 相册 | 点顶部标题弹出相册菜单：「全部」+ 系统智能相册 + 用户自建相册，带各自数量，默认「全部」；选中后立即切换数据源 |
| 筛选 | 类型（全部 / 图片 / 视频）+ 时间段 + 文件大小区间，可叠加 |
| 排序 | 日期 / 大小 / 视频时长，各支持正序倒序 |
| 多选 | 点选 + 横向滑动连选，滑到列表边缘自动滚动，反向滑回可取消 |
| 底部栏 | 预览按钮、已选数量、总大小、未知大小提示、完成按钮 |
| 预览 | 点单元格进全屏预览，翻页范围是当前筛选排序后的完整列表，定位到被点项 |
| 预览交互 | 左右翻页、双指 1–4 倍缩放、双击放大还原、单击隐藏工具栏 |
| 视频预览 | 翻到即自动播放，拖动进度、播放结束复位，全程只有一个播放器；控制条浮在底部信息条上方，不压安全区 |
| 预览内选择 | 顶栏圆圈选中/取消，与列表实时同步；已选缩略图条可点击跳转 |
| 刷新 | 监听相册变化，0.3 秒防抖后自动刷新，预览页同步更新 |
| 兜底 | 无相册权限时可退回系统 `PHPickerViewController` |
| 接入方式 | 包导航栏 present、直接 present、push 到已有导航栈三种都支持，见「三种接入方式」 |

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

部分 Xcode 版本下，Catalyst 的测试宿主会卡在 `The test runner hung before establishing connection`；真机上则可能报 `The test runner exited with code 74 before establishing connection`。两种都跟组件代码无关，排查过程见 `SELF_TEST.md`。

真遇到时，换一台 XCTest 环境正常的机器再跑。只想确认逻辑的话，用下面的逻辑自检更快。

### 逻辑自检（最快）

排序、筛选、格式化三个模块不依赖 UI，可以直接编成命令行程序跑断言，几秒钟出结果：

```bash
sh Scripts/logic-check/run.sh
```

不需要 Xcode 工程、不需要签名、不经过 XCTest。111 项断言覆盖排序的六种组合、大小筛选边界、时间段规范化、条件填反自动交换、格式化文案（含三档日期）、网格列数与单元格边长、选中状态的顺序与上限、预览页码换算、缩放倍率与矩形计算。

## 集成到自己的工程

### 方式一：Swift Package（推荐）

Xcode 菜单 `File > Add Package Dependencies... > Add Local...`，选中仓库根目录（有 `Package.swift` 的那一层），把 `MediaPicker` 库加到 App target。

### 方式二：直接拖源码

把 `Sources` 整个目录拖进工程，勾选 `Copy items if needed` 和 App target。

### 方式三：CocoaPods

仓库里有 `PWMediaPicker.podspec`，模块名固定为 `MediaPicker`，所以 `import MediaPicker` 在两种接入方式下写法一致：

```ruby
pod 'PWMediaPicker', :git => 'https://github.com/Panway/PWMediaPicker.git'
```

注意：改动 `Sources` 目录结构时，podspec 里的 `source_files = 'Sources/**/*.swift'` 是递归匹配，不用跟着改。

无论哪种方式，都要在 Info.plist 里加一条相册用途说明，否则一访问相册就闪退：

```xml
<key>NSPhotoLibraryUsageDescription</key>
<string>需要访问相册，用于浏览并选择照片和视频。</string>
```

还有一个跟本地化有关的坑：`PHAssetCollection.localizedTitle` 跟随的是**宿主 App 声明支持的语言**，不是系统语言。宿主工程只声明英文时（Xcode 新建工程的默认状态），中文系统上拿到的仍然是 `Favorites` / `Videos`。本库在中文环境下对系统智能相册内置了中文名（`PWAlbumService.smartAlbumChineseTitles`），不会出现中英混排；如果希望用户自建相册的排序也按中文习惯走，在宿主 Info.plist 补一条：

```xml
<key>CFBundleLocalizations</key>
<array>
    <string>zh-Hans</string>
    <string>en</string>
</array>
```

## 用法

```swift
import MediaPicker

var configuration = PWMediaPickerViewController.Configuration()
configuration.maxSelectionCount = 9                 // 0 表示不限
configuration.columnsPerRow = 4                     // 每行几列，默认 4，可填 2...16
configuration.initialSort = PWMediaSort(field: .date, ascending: false)

let picker = PWMediaPickerViewController(configuration: configuration)
picker.onFinish = { assets in
    // 按用户选择顺序返回 PHAsset，后续下载原图由业务方自己决定
    print("选了 \(assets.count) 个")
}
picker.onCancel = {
    print("取消")
}

// 选择器三种接法都支持，任选一种 ↓
```

### 三种接入方式

| 接法 | 代码 | 顶部的取消 / 标题 / 排序 / 筛选 |
| --- | --- | --- |
| 包导航栏再 present（推荐） | `present(UINavigationController(rootViewController: picker), animated: true)` | 用系统导航栏 |
| 直接 present | `present(picker, animated: true)` | 选择器自带一条顶部工具条，样式和导航栏一致 |
| push 到已有导航栈 | `navigationController?.pushViewController(picker, animated: true)` | 用宿主导航栏 |

三种方式都不用额外处理关闭：点「取消」或「完成」时，页面会自己判断该 `pop` 还是 `dismiss`。判断规则是「我不在栈底就 pop，在栈底（或根本没有导航栈）就 dismiss」。

三个细节：

- `init` 里把 `modalPresentationStyle` 设成了 `.fullScreen`，避免直接 present 时在 iOS 13+ 退化成带圆角的卡片；宿主想改成 `.pageSheet` 可以在 present 前覆盖。
- 设了 `hidesBottomBarWhenPushed = true`，push 进带 tab bar 的容器时底部 tab bar 不会压住已选栏。
- 宿主如果自己把导航栏 `setNavigationBarHidden(true)` 藏了，选择器也会自动切到自带工具条，不会出现「没有按钮可以点」的情况。

### 相册切换

点顶部标题（系统导航栏的标题，或直接 present 时自带工具条的标题）会弹出相册菜单：

- 第一项「全部」= 整个照片库，默认选中；
- 后面依次是系统智能相册（最近项目、收藏、视频、自拍……）和用户自建相册，按名称排序，每项右侧带该相册的图片 + 视频数量；
- 隐藏相册、空相册不会出现在列表里；
- 选中后立即按新范围重新拉数据、回到列表顶部，标题变成「相册名 (数量)」；切回「全部」就是全库；
- 相册内容变化会跟着系统相册变化通知自动刷新数量。

相册和类型 / 时间段 / 大小筛选是**叠加**关系：先限定相册，再在相册内筛选，标题会显示成「最近项目 · 视频 (12)」。

系统智能相册名在中文环境下走库内置的中文表（最近项目 / 个人收藏 / 视频 / 自拍 / 截屏 / 实况照片 / 景深效果 / 延时摄影 / 慢动作 / 连拍快照 / 动图 / 长曝光 / 电影效果 / 录屏……），不依赖宿主是否配置了中文本地化；用户自建相册仍用用户输入的原始名称。

`columnsPerRow` 的规则：

| 场景 | 实际列数 |
| --- | --- |
| iPhone 竖屏 390pt，配置 4（默认） | 4 列，每格 96pt |
| iPhone 竖屏 390pt，配置 5 | 5 列，每格 76pt |
| iPhone 竖屏 390pt，配置 8 | 8 列，每格 46pt（会被 44pt 最小可点边长兜住，不会更窄） |
| iPad 1024pt，配置 4 | 10 列，每格 100pt —— 宽屏自动补列，否则格子会被拉成大方块 |
| 配置 0 或 99 | 钳到 2 或上限，不会真的按这个值排 |

单元格内容会跟着宽度分三档：3 列（≥108pt）显示带年份的完整时间，4–5 列（72–108pt）省掉年份，6 列以上（<72pt）只留「月-日」并把视频时长角标收起来，避免和右上角圆圈挤在一起。

自定义初始筛选条件：

```swift
let filter = PWMediaFilter(
    type: .video,
    startDate: Calendar.current.date(byAdding: .day, value: -30, to: Date()),
    endDate: Date(),
    minSize: 10_000_000,      // 10 MB，十进制
    maxSize: 100_000_000      // 100 MB
)
configuration.initialFilter = filter
```

预览不需要额外配置，行为固定如下：

| 操作 | 结果 |
| --- | --- |
| 点单元格右上角圆圈 | 只切换选中，不进预览 |
| 点单元格其余区域 | 进预览，定位到这一项，翻页范围是当前筛选排序后的完整列表 |
| 点底部「预览」 | 只显示已选项，按选择顺序排列，已选为 0 时按钮置灰 |
| 预览里点顶栏圆圈 | 选中/取消，与列表实时同步 |
| 预览里点「完成」 | 结束整个选择流程，回调 `onFinish`；已选为 0 时置灰，必须先点顶栏圆圈选中 |

## 目录

仓库根目录就是包根目录。`Sources/` 下按职责分五组，不再套 `Sources/MediaPicker/` 这一层。

```
.
├── Package.swift                         包定义，target 的 path 指向 Sources
├── Sources/
│   ├── Model/
│   │   ├── PWMediaItem.swift               轻量模型，不持有原图
│   │   ├── PWMediaFilter.swift             筛选条件 + 规范化 + 大小匹配
│   │   ├── PWMediaSort.swift               排序条件 + 纯函数排序
│   │   ├── PWAlbum.swift                   相册选项（「全部」+ 真实相册）
│   │   └── PWSelectionStore.swift          选中状态，列表页与预览页共用
│   ├── Service/
│   │   ├── PWPhotoAuthorizationManager.swift   相册权限四态
│   │   ├── PWMediaRepository.swift             fetch + 内存过滤排序
│   │   ├── PWAlbumService.swift                读相册列表与各自数量
│   │   └── PWFileSizeProvider.swift            大小读取、缓存、后台批量统计
│   ├── Support/
│   │   ├── PWMediaFormatters.swift         时间 / 大小 / 时长格式化
│   │   └── PWGridMath.swift                列数与单元格边长的纯函数（可单测）
│   ├── Preview/
│   │   ├── PWMediaPreviewViewController.swift  预览容器：分页 + 顶底栏 + 播放协调
│   │   ├── PWPreviewContext.swift              预览上下文与 PWMediaPreviewDelegate 协议
│   │   ├── PWPreviewMath.swift                 页码、缩放、更新规则的纯函数（可单测）
│   │   ├── PWPreviewImageCell.swift            图片页
│   │   ├── PWPreviewVideoCell.swift            视频页
│   │   ├── PWPreviewPlayerCoordinator.swift    全局唯一 AVPlayer
│   │   ├── PWZoomScrollView.swift              缩放、居中、双击
│   │   ├── PWPreviewImageLoader.swift          大图请求、取消、高清升级
│   │   ├── PWPreviewTopBar.swift               返回、页码、选中圆圈
│   │   ├── PWPreviewBottomBar.swift            信息条 + 缩略图条 + 已选栏
│   │   └── PWSelectedThumbStrip.swift          已选缩略图条
│   └── UI/
│       ├── PWMediaPickerViewController.swift   主页面，串起整条流水线
│       ├── PWMediaPickerCell.swift             网格单元格
│       ├── PWMediaPickerTopBar.swift           没有导航栏时的自带顶部工具条
│       ├── PWAlbumTitleButton.swift            顶部相册标题按钮（点开相册菜单）
│       ├── PWFilterViewController.swift        底部筛选面板
│       ├── PWSelectionBarView.swift            底部已选栏
│       ├── PWStatusOverlayView.swift           空状态 / 权限提示页
│       └── PWSwipeSelectionHandler.swift       横向滑动多选
├── MediaPickerDemo/                      Demo 工程，用本地包引用根目录
├── Scripts/logic-check/                  逻辑层自检脚本，不用 XCTest
├── MediaPickerPlan.md                    首版任务书
├── MediaPickerPlanv2.md                  加了预览功能的任务书
└── SELF_TEST.md                          自测记录
```

Demo 在 `MediaPickerDemo/`，只依赖公开 API，可以当接入示例看。

### 命名约定

`Sources/` 里的每个类型都带 `PW` 前缀（`PWMediaItem`、`PWSelectionStore`、`PWGridMath`……），文件名与主类型同名。原因是这个库通常被直接拖进宿主工程源码里编译，类名前缀能避免和宿主自己的 `MediaItem`、`FilterViewController` 这类通用名撞车。

**新增类型同样要加 `PW` 前缀**，私有小类也不例外（如 `PWThumbCell`、`PWGradientView`）。模块名 `MediaPicker` 不带前缀，`import MediaPicker` 保持不变。

## 自测情况

完整记录见 `SELF_TEST.md`，结论摘要：

- 排序、筛选、格式化、网格布局、选中状态、预览分页与缩放共 111 项逻辑断言全部通过。
- 在 Mac Catalyst 上编译零错误、零警告，App 可正常启动。
- 预览页底部信息条在真机 iPhone 13 上装包截图确认：「已选 2 项 / 共 3.8 MB」两行都在，0 项时显示「点右上角圆圈选择」且「完成」置灰。
- 网格列数在真机 iPhone 13 上分别按 3 / 4 / 5 / 8 列装包截图确认：3 列显示带年份的完整时间、4 列（现默认）与 5 列省年份、8 列只留月日且收起时长角标，文字无截断、角标不压圆圈。
- 权限场景、滑动多选、选中态保持、相册变化刷新、兜底选择器、预览交互经代码审查确认，需要人工点一遍的项在 `SELF_TEST.md` 里列了清单。
- 万张照片规模的流畅度、预览内存、视频播放的实际手感未实测，需要真机或足够大的相册。

## 几个实现上的取舍

1. 文件大小没有公开 API。`PHAsset` 不暴露大小，这里用 `PHAssetResource` 的 KVC key `fileSize` 读取，收敛在 `PWFileSizeProvider` 里，读不到就显示 `--`。这是业内常见做法，但属于非公开 key，上架审核和未来系统版本都有风险，商用前请自行评估。
2. 大小统一按十进制：1 MB = 1,000,000 字节，和系统「照片」App、`ByteCountFormatter.file` 一致。筛选 10–100 MB 与界面显示的数字能对上。
3. 类型和时间段在数据库层过滤（`PHFetchOptions.predicate`）；大小和时长排序只能在内存里做，所以列表用轻量模型 `PWMediaItem`，不持有图片数据。
4. 排序规则写在一个纯函数里：大小未知永远排最后；图片没有时长，按时长排序时无论正序倒序都排在视频后面；主字段相等时按创建时间倒序、再用 id 兜底，保证列表稳定不闪动。
5. 滑动多选只在横向起手时接管手势，纵向仍然交给列表滚动。手指靠近上下边缘 60pt 时用 `CADisplayLink` 持续滚动，滚动过程中按手指位置重新计算区间。
6. 筛选和排序不会清空已选项。被条件过滤掉的已选项仍然保留在 `PWSelectionStore` 里，底部栏显示的是总选中数量。取回 asset 时用 `PHAsset.fetchAssets(withLocalIdentifiers:)` 而不是查筛选结果，否则会漏返回。
7. 选中状态只有一个来源 `PWSelectionStore`，列表页和预览页订阅同一份通知，所以预览里选中、返回列表后序号和总大小自动一致，不需要额外的同步代码。
8. 预览的页码、aspect-fit 尺寸、双击倍率、删除后跳转规则都抽成 `PWPreviewMath` 里的纯函数，能直接跑断言，不用起界面。
9. 视频音频用 `.ambient` 会话：跟随系统静音开关，且不打断用户正在听的音乐。翻页、切后台、关闭预览都会停掉播放器。
10. 网格列数只认 `columnsPerRow`，宽屏再按 100pt 目标自动补列——iPad 上死守 4 列会把格子拉成 250pt 的大方块。反过来的极端情况（配 16 列）由 44pt 最小可点边长兜住。列数和边长的计算在 `PWGridMath` 里，是纯函数，能离线跑断言。

## 已知限制

- 只回调 `[PHAsset]`，不做裁剪、编辑、导出、相册切换，这些不在任务书范围内。
- iCloud 照片没下载到本地时，缩略图可能先出现低清版本，大小也可能读不到，显示 `--`，不会卡住列表。
- 系统选择器兜底模式没有筛选、排序和大小信息，界面上已注明。
- 有限授权（`.limited`）下只能看到用户授权的部分照片，点顶部「管理」可以补选。
- 预览的缩放转场、下滑关闭手势、长按 peek 属于 P1/P2，本版未实现：预览用系统默认的 present 动画。
- Live Photo 和 GIF 在预览里只显示静态图。

## License

MIT，见 `LICENSE`。

## 原始提示词

给初级开发工程师写一个实施方案（提示词），越详细越好，让他使用PHPickerViewController开发一个图片和视频选择器，顶部有个筛选按钮和排序按钮，筛选按钮支持选择图片、视频或全部（图片+视频），支持滑动多选，略缩图单元格显示创建时间、磁盘占用空间、如果是视频类型还要显示时长。筛选还支持指定时间段的筛选、支持指定文件大小的筛选（比如10-100MB）,顶部排序按钮支持日期、大小、视频长度的倒序或正序排列。

在你发给我的这个的基础上补充预览界面及功能设计。
