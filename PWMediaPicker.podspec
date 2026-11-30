Pod::Spec.new do |s|
  s.name             = 'PWMediaPicker'
  s.version          = '0.1.0'

  # 一句话简介，CocoaPods 要求不超过 140 字符
  s.summary          = 'A UIKit photo and video picker with filtering, sorting and swipe multi-select.'
  # 详细描述必须和 summary 不同，否则 lint 直接报错
  s.description      = <<-DESC
    A UIKit based media picker for iOS and Mac Catalyst.
    Provides permission handling, an adaptive photo grid with type/date/size filters,
    multiple sort modes, tap and horizontal swipe multi-select, and a fallback to the
    system PHPickerViewController when photo access is denied.
  DESC

  s.homepage         = 'https://github.com/Panway/PWMediaPicker'
  s.license          = { :type => 'MIT', :file => 'LICENSE' }
  s.author           = { 'Panway' => 'wooodypan@foxmail.com' }
  s.source           = { :git => 'https://github.com/Panway/PWMediaPicker.git', :tag => s.version.to_s }

  # 源码里用了 iOS 15 的 API（如 PHPickerConfiguration 的新用法），最低版本不能低于 15
  s.ios.deployment_target = '15.0'

  # 代码大量使用 Swift 5.7 的简写可选绑定（if let x { ... }），
  # 写低了会在旧工具链上编译失败，这里按实际下限声明
  s.swift_version = '5.7'

  # 仓库是 SwiftPM 布局，源码都在 Sources 下按 Model/Service/Support/Preview/UI 分组，一次全收
  s.source_files = 'Sources/**/*.swift'

  # 导入 PhotosUI 只用到 PHPicker，UIKit 提供全部界面能力；
  # 显式声明便于使用者看清系统依赖，虽然 Swift autolink 通常也能补上
  s.frameworks = 'UIKit', 'Photos', 'PhotosUI'

  # 模块名固定为 MediaPicker，这样 CocoaPods 和 SwiftPM 两种接入方式下 import 语句完全一致
  s.module_name = 'MediaPicker'

  # 纯 Swift 无资源文件，所以不用 resource_bundles；工程里也没有 Objective-C 混编
  s.requires_arc = true
end
