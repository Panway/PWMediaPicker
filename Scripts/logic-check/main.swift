import Foundation

// 逻辑层自检脚本。
//
// 为什么不用 XCTest：排序、筛选、格式化这三个模块只依赖 Foundation 和 Photos，
// 用 swiftc 直接编译再加断言，比起一个测试宿主快得多，也不需要 Xcode 工程和签名。
// 需要跑完整 XCTest 时用 MediaPickerDemo 里的测试 target。
//
// 跑法：sh Scripts/logic-check/run.sh

var failures = 0
var checks = 0

/// 记一条断言结果，失败不中断，最后统一汇总。
func check(_ condition: Bool, _ name: String) {
    checks += 1
    if condition {
        print("  ok   \(name)")
    } else {
        failures += 1
        print("  FAIL \(name)")
    }
}

/// 造排序用的轻量 key，day 是天数偏移，方便写测试数据。
func key(_ id: String,
         day: TimeInterval,
         isVideo: Bool = false,
         duration: TimeInterval = 0,
         size: Int64? = nil) -> PWMediaSortKey {
    PWMediaSortKey(id: id,
                 creationDate: Date(timeIntervalSince1970: day * 86_400),
                 isVideo: isVideo,
                 duration: duration,
                 fileSize: size)
}

print("== A5 排序：日期 ==")
let dateKeys = [key("a", day: 1), key("c", day: 3), key("b", day: 2)]
check(PWMediaSort().sortedKeys(dateKeys).map(\.id) == ["c", "b", "a"], "默认日期倒序（最新在前）")
check(PWMediaSort(field: .date, ascending: true).sortedKeys(dateKeys).map(\.id) == ["a", "b", "c"], "日期正序")

print("== A5 排序：大小（未知永远最后） ==")
let sizeKeys = [key("small", day: 1, size: 100),
                key("unknown", day: 2, size: nil),
                key("large", day: 3, size: 900)]
check(PWMediaSort(field: .size, ascending: false).sortedKeys(sizeKeys).map(\.id) == ["large", "small", "unknown"], "大小倒序，未知在最后")
check(PWMediaSort(field: .size, ascending: true).sortedKeys(sizeKeys).map(\.id) == ["small", "large", "unknown"], "大小正序，未知仍在最后")

print("== A5 排序：时长（图片永远最后） ==")
let durationKeys = [key("image", day: 4, isVideo: false, size: 200),
                    key("shortVideo", day: 2, isVideo: true, duration: 15, size: 300),
                    key("longVideo", day: 3, isVideo: true, duration: 90, size: 400)]
check(PWMediaSort(field: .duration, ascending: false).sortedKeys(durationKeys).map(\.id) == ["longVideo", "shortVideo", "image"], "时长倒序，图片在最后")
check(PWMediaSort(field: .duration, ascending: true).sortedKeys(durationKeys).map(\.id) == ["shortVideo", "longVideo", "image"], "时长正序，图片仍在最后")

print("== 排序稳定性（同一天用 id 兜底） ==")
let sameDayKeys = [key("b", day: 10), key("a", day: 10), key("c", day: 10)]
check(PWMediaSort(field: .date, ascending: false).sortedKeys(sameDayKeys).map(\.id) == ["a", "b", "c"], "同日期按 id 升序兜底，结果稳定")

print("== A3 时间段规范化 ==")
let calendar = Calendar(identifier: .gregorian)
let start = calendar.date(from: DateComponents(year: 2024, month: 5, day: 1, hour: 14))!
let end = calendar.date(from: DateComponents(year: 2024, month: 5, day: 3, hour: 9))!
let once = PWMediaFilter(startDate: start, endDate: end).normalized(calendar: calendar)
let twice = once.normalized(calendar: calendar)
check(once == twice, "normalized 幂等")
check(calendar.component(.hour, from: once.startDate!) == 0, "开始日期归零到 00:00")
check(calendar.component(.hour, from: once.endDate!) == 23, "结束日期落到 23 点")
check(calendar.component(.minute, from: once.endDate!) == 59, "结束日期落到 59 分")
check(calendar.component(.second, from: once.endDate!) == 59, "结束日期落到 59 秒")

print("== 边界 4：起止时间 / 大小填反自动交换 ==")
let early = calendar.date(from: DateComponents(year: 2024, month: 1, day: 1))!
let late = calendar.date(from: DateComponents(year: 2024, month: 2, day: 1))!
let swapped = PWMediaFilter(startDate: late, endDate: early, minSize: 500, maxSize: 100).normalized(calendar: calendar)
check(swapped.startDate! < swapped.endDate!, "日期交换后开始早于结束")
check(swapped.minSize == 100 && swapped.maxSize == 500, "大小交换后最小值小于最大值")

print("== A4 大小筛选边界（含等号，十进制） ==")
let tenMB: Int64 = 10_000_000
let hundredMB: Int64 = 100_000_000
let sizeFilter = PWMediaFilter(minSize: tenMB, maxSize: hundredMB)
check(sizeFilter.matchesSize(tenMB), "正好 10 MB 命中")
check(sizeFilter.matchesSize(hundredMB), "正好 100 MB 命中")
check(sizeFilter.matchesSize(50_000_000), "50 MB 命中")
check(!sizeFilter.matchesSize(tenMB - 1), "9.99 MB 被排除")
check(!sizeFilter.matchesSize(hundredMB + 1), "100 MB 多一点被排除")
check(!sizeFilter.matchesSize(nil), "开了大小筛选时未知大小先隐藏")

print("== 无条件时接受未知大小 ==")
check(PWMediaFilter().matchesSize(nil), "无大小条件时未知大小也显示")
check(!PWMediaFilter().isActive, "默认条件不激活筛选按钮")
check(PWMediaFilter(type: .video).isActive, "只选视频也算有筛选")
check(PWMediaFilter(minSize: 1).hasSizeCondition, "minSize 触发大小条件")

print("== A6 多条件叠加摘要 ==")
let combo = PWMediaFilter(type: .video,
                        startDate: calendar.date(byAdding: .day, value: -30, to: Date()),
                        endDate: Date(),
                        minSize: hundredMB)
let summary = combo.summaryText
check(summary.contains("视频"), "摘要含类型")
check(summary.contains(">"), "摘要含大小下限")

print("== 格式化 ==")
check(PWMediaFormatters.durationText(0) == "00:00", "0 秒显示 00:00")
check(PWMediaFormatters.durationText(83) == "01:23", "83 秒显示 01:23")
check(PWMediaFormatters.durationText(3_723) == "1:02:03", "3723 秒显示 1:02:03")
check(PWMediaFormatters.byteText(nil) == "--", "大小未知显示 --")
check(PWMediaFormatters.byteText(0) == "--", "大小 0 显示 --")
let mbText = PWMediaFormatters.byteText(12_300_000)
check(mbText.contains("MB"), "12.3 MB 带上 MB 单位（实际输出 \(mbText)）")
check(PWMediaFormatters.sizeRangeText(min: nil, max: nil) == "不限大小", "无大小条件文案")
check(PWMediaFormatters.sizeRangeText(min: tenMB, max: hundredMB).contains("–"), "区间用短横线连接")

let dateComponents = DateComponents(year: 2024, month: 5, day: 1, hour: 14, minute: 30)
let sampleDate = Calendar.current.date(from: dateComponents)!
check(PWMediaFormatters.dateText(for: sampleDate) == "2024-05-01 14:30", "日期格式 yyyy-MM-dd HH:mm")
check(PWMediaFormatters.compactDateText(for: sampleDate) == "05-01 14:30", "窄格子日期省掉年份")
check(PWMediaFormatters.monthDayText(for: sampleDate) == "05-01", "最窄格子只留月日")

print("== 快捷时间段 ==")
check(PWMediaDateQuickRange.today.range() != nil, "今天有区间")
check(PWMediaDateQuickRange.all.range() == nil, "不限返回 nil")
let last7 = PWMediaDateQuickRange.last7Days.range()!
let spanDays = calendar.dateComponents([.day], from: last7.start, to: last7.end).day ?? 0
check(spanDays == 6, "近 7 天跨度 6 天（含今天共 7 天），实际 \(spanDays)")

print("== 大小快捷区间 ==")
let quick10to100 = PWMediaSizeQuickRange.from10To100MB.bounds()
check(quick10to100.min == tenMB && quick10to100.max == hundredMB, "10–100 MB 快捷项字节数正确")
check(PWMediaSizeQuickRange.under10MB.bounds().min == nil, "< 10 MB 无下限")
check(PWMediaSizeQuickRange.over100MB.bounds().max == nil, "> 100 MB 无上限")

// MARK: - PWSelectionStore

/// 记录回调参数，用来验证通知发得对不对。
final class StoreSpy: PWSelectionStoreObserver {
    var calls: [(changed: Set<String>, orderChanged: Bool)] = []
    func selectionDidChange(changedIDs: Set<String>, orderChanged: Bool) {
        calls.append((changedIDs, orderChanged))
    }
}

print("== PWSelectionStore：选中与取消 ==")
let store = PWSelectionStore()
let spy = StoreSpy()
store.addObserver(spy)

check(store.count == 0 && store.isEmpty, "初始为空")
check(store.toggle("a") == .selected, "toggle 未选项返回 selected")
check(store.isSelected("a") && store.count == 1, "选中后状态正确")
check(store.order(of: "a") == 1, "第一项序号为 1")
check(spy.calls.count == 1 && spy.calls[0].changed == ["a"] && spy.calls[0].orderChanged == false,
      "追加选中：通知参数正确且 orderChanged 为 false")

check(store.toggle("a") == .deselected, "再 toggle 返回 deselected")
check(!store.isSelected("a") && store.count == 0, "取消后状态正确")
check(spy.calls.count == 2 && spy.calls[1].orderChanged == true, "取消选中：orderChanged 为 true")

print("== PWSelectionStore：顺序 ==")
let ordered = PWSelectionStore()
_ = ordered.toggle("x")
_ = ordered.toggle("y")
_ = ordered.toggle("z")
check(ordered.selectedIDs == ["x", "y", "z"], "按选择顺序保存")
check(ordered.order(of: "y") == 2, "中间项序号为 2")
_ = ordered.set("y", selected: false)
check(ordered.selectedIDs == ["x", "z"], "取消中间项后列表正确")
check(ordered.order(of: "z") == 2, "后面的项序号前移")

print("== PWSelectionStore：上限 ==")
let limited = PWSelectionStore()
limited.maxSelectionCount = 2
check(limited.toggle("a") == .selected, "第 1 项可以选")
check(limited.toggle("b") == .selected, "第 2 项可以选")
check(limited.toggle("c") == .rejectedLimit, "第 3 项被上限拦下")
check(limited.count == 2 && !limited.isSelected("c"), "超限后状态没变")
check(limited.toggle("a") == .deselected, "已选中的仍可取消")
check(limited.toggle("c") == .selected, "取消一个后又能选了")

print("== PWSelectionStore：批量移除 ==")
let removable = PWSelectionStore()
for id in ["a", "b", "c", "d"] { _ = removable.toggle(id) }
removable.remove(ids: ["b", "d"])
check(removable.selectedIDs == ["a", "c"], "移除后剩下正确的项")
check(removable.order(of: "c") == 2, "移除后序号重排")
removable.remove(ids: ["not-exist"])
check(removable.count == 2, "移除不存在的 id 不影响结果")
removable.removeAll()
check(removable.isEmpty, "removeAll 清空")

print("== PWSelectionStore：重复设置幂等 ==")
let idempotent = PWSelectionStore()
_ = idempotent.set("a", selected: true)
let callsBefore = spy.calls.count
let anotherSpy = StoreSpy()
idempotent.addObserver(anotherSpy)
_ = idempotent.set("a", selected: true)
check(anotherSpy.calls.isEmpty, "重复选中同一项不发通知")
check(idempotent.count == 1, "重复选中不改变数量")
_ = callsBefore

// MARK: - PWPreviewMath

print("== 预览：页码计算 ==")
check(PWPreviewMath.pageIndex(contentOffsetX: 0, pageWidth: 400, itemCount: 10) == 0, "偏移 0 是第 1 页")
check(PWPreviewMath.pageIndex(contentOffsetX: 400, pageWidth: 400, itemCount: 10) == 1, "整页偏移是第 2 页")
check(PWPreviewMath.pageIndex(contentOffsetX: 190, pageWidth: 400, itemCount: 10) == 0, "不到半页算原页")
check(PWPreviewMath.pageIndex(contentOffsetX: 210, pageWidth: 400, itemCount: 10) == 1, "超过半页算下一页")
check(PWPreviewMath.pageIndex(contentOffsetX: 9999, pageWidth: 400, itemCount: 10) == 9, "超出范围钳到最后一项")
check(PWPreviewMath.pageIndex(contentOffsetX: -50, pageWidth: 400, itemCount: 10) == 0, "负偏移钳到第一项")
check(PWPreviewMath.pageIndex(contentOffsetX: 0, pageWidth: 0, itemCount: 10) == 0, "宽度为 0 时不崩")
check(PWPreviewMath.pageIndex(contentOffsetX: 0, pageWidth: 400, itemCount: 0) == 0, "没有数据时不崩")

print("== 预览：旋转后索引钳制 ==")
check(PWPreviewMath.clampedIndex(3, itemCount: 10) == 3, "正常索引不变")
check(PWPreviewMath.clampedIndex(99, itemCount: 10) == 9, "超界钳到最后")
check(PWPreviewMath.clampedIndex(-5, itemCount: 10) == 0, "负数钳到第一")
check(PWPreviewMath.clampedIndex(0, itemCount: 0) == 0, "空数据返回 0")

print("== 预览：数据更新后停在哪一项 ==")
check(PWPreviewMath.indexAfterUpdate(previousID: "b", previousIndex: 1, newIDs: ["a", "b", "c"]) == 1,
      "当前项还在，保持不动")
check(PWPreviewMath.indexAfterUpdate(previousID: "b", previousIndex: 1, newIDs: ["a", "c", "d"]) == 1,
      "当前项被删，后一项顶上来")
check(PWPreviewMath.indexAfterUpdate(previousID: "d", previousIndex: 3, newIDs: ["a", "b"]) == 1,
      "原位置超界，退到最后一项")
check(PWPreviewMath.indexAfterUpdate(previousID: "a", previousIndex: 0, newIDs: []) == nil,
      "数据空了返回 nil 表示关闭")
check(PWPreviewMath.indexAfterUpdate(previousID: nil, previousIndex: 2, newIDs: ["a", "b", "c"]) == 2,
      "没有旧 id 时按原索引")

print("== 预览：aspect-fit 尺寸 ==")
let wideFit = PWPreviewMath.aspectFitSize(imageSize: CGSize(width: 400, height: 200), in: CGSize(width: 300, height: 300))
check(abs(wideFit.width - 300) < 0.01 && abs(wideFit.height - 150) < 0.01, "宽图按宽度撑满")
let tallFit = PWPreviewMath.aspectFitSize(imageSize: CGSize(width: 200, height: 400), in: CGSize(width: 300, height: 300))
check(abs(tallFit.width - 150) < 0.01 && abs(tallFit.height - 300) < 0.01, "高图按高度撑满")
check(PWPreviewMath.aspectFitSize(imageSize: .zero, in: CGSize(width: 300, height: 300)) == .zero, "空尺寸返回 zero 不崩")

print("== 预览：双击缩放倍率 ==")
let squareFill = PWPreviewMath.fillScale(imageSize: CGSize(width: 400, height: 200), in: CGSize(width: 300, height: 300))
check(abs(squareFill - 1.5) < 0.01, "fillScale 取长短边比例中的较大者")
let target = PWPreviewMath.doubleTapZoomScale(imageSize: CGSize(width: 400, height: 200), in: CGSize(width: 300, height: 300), maximumZoomScale: 4)
check(abs(target - 2.5) < 0.01, "fillScale 小于 2.5 时取 2.5")
let capped = PWPreviewMath.doubleTapZoomScale(imageSize: CGSize(width: 100, height: 50), in: CGSize(width: 300, height: 300), maximumZoomScale: 4)
check(capped <= 4, "不超过最大缩放")

print("== 预览：双击缩放矩形不越界 ==")
let zoomRect = PWPreviewMath.doubleTapZoomRect(tapPoint: CGPoint(x: 0, y: 0),
                                             zoomScale: 2,
                                             bounds: CGSize(width: 300, height: 300),
                                             contentSize: CGSize(width: 300, height: 300))
check(zoomRect.minX >= 0 && zoomRect.minY >= 0, "点击左上角不会滚出边界")
check(zoomRect.maxX <= 300.01 && zoomRect.maxY <= 300.01, "矩形不超出内容")

print("== 预览：高清目标尺寸 ==")
let smallTarget = PWPreviewMath.highQualityTargetSize(pixelWidth: 1000, pixelHeight: 500)
check(smallTarget == CGSize(width: 1000, height: 500), "小图不放大")
let bigTarget = PWPreviewMath.highQualityTargetSize(pixelWidth: 8000, pixelHeight: 4000)
check(abs(bigTarget.width - 4096) < 0.5 && abs(bigTarget.height - 2048) < 0.5, "大图最长边限制在 4096")
let zeroTarget = PWPreviewMath.highQualityTargetSize(pixelWidth: 0, pixelHeight: 0)
check(zeroTarget.width >= 1 && zeroTarget.height >= 1, "尺寸为 0 时兜底成 1，避免除零")

print("== 网格：列数 ==")
check(PWGridMath.columns(configured: 4, width: 390, spacing: 2) == 4, "iPhone 390pt 默认 4 列")
check(PWGridMath.columns(configured: 5, width: 390, spacing: 2) == 5, "显式配置 5 列就出 5 列")
check(PWGridMath.columns(configured: 8, width: 390, spacing: 2) == 8, "窄屏配 8 列也照做（每格 46pt 仍能点）")
check(PWGridMath.columns(configured: 5, width: 1024, spacing: 2) == 10, "iPad 1024pt 自动补到 10 列，格子不被拉大")
check(PWGridMath.columns(configured: 8, width: 1024, spacing: 2) == 10, "宽屏时配置值小于自动值，取自动值")
check(PWGridMath.columns(configured: 12, width: 1600, spacing: 2) == 15, "Catalyst 1600pt 按 100pt 目标算出 15 列")
check(PWGridMath.columns(configured: 0, width: 200, spacing: 2) == 2, "配置 0 钳到 2 列")
check(PWGridMath.columns(configured: 99, width: 390, spacing: 2) == 8, "配置 99 先钳到上限，再被 44pt 最小宽挡住")
check(PWGridMath.columns(configured: 99, width: 390, spacing: 2) <= PWGridMath.maxColumns, "列数不超过上限")
check(PWGridMath.columns(configured: 4, width: 320, spacing: 2) == 4, "SE 320pt 默认 4 列")
check(PWGridMath.columns(configured: 4, width: 0, spacing: 2) == 4, "宽度未知时先按配置值走")

print("== 网格：单元格边长 ==")
let width5 = PWGridMath.itemWidth(width: 390, columns: 5, spacing: 2)
check(width5 == 76, "390pt 5 列每格 76pt（76.4 向下取整）")
check(width5 * 5 + 4 * 2 <= 390, "5 列总宽不超出容器")
let width10 = PWGridMath.itemWidth(width: 1024, columns: 10, spacing: 2)
check(width10 == 100, "1024pt 10 列每格 100pt，正好是目标边长")
check(PWGridMath.itemWidth(width: 390, columns: 0, spacing: 2) == 0, "列数为 0 时返回 0，避免除零")
let floorWidth = PWGridMath.itemWidth(width: 100, columns: 3, spacing: 2)
check(floorWidth == 32, "边长向下取整，零头留在右边")

print("")
if failures == 0 {
    print("全部通过：\(checks) 项")
    exit(0)
} else {
    print("有失败：\(failures) / \(checks) 项")
    exit(1)
}
