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
         size: Int64? = nil) -> MediaSortKey {
    MediaSortKey(id: id,
                 creationDate: Date(timeIntervalSince1970: day * 86_400),
                 isVideo: isVideo,
                 duration: duration,
                 fileSize: size)
}

print("== A5 排序：日期 ==")
let dateKeys = [key("a", day: 1), key("c", day: 3), key("b", day: 2)]
check(MediaSort().sortedKeys(dateKeys).map(\.id) == ["c", "b", "a"], "默认日期倒序（最新在前）")
check(MediaSort(field: .date, ascending: true).sortedKeys(dateKeys).map(\.id) == ["a", "b", "c"], "日期正序")

print("== A5 排序：大小（未知永远最后） ==")
let sizeKeys = [key("small", day: 1, size: 100),
                key("unknown", day: 2, size: nil),
                key("large", day: 3, size: 900)]
check(MediaSort(field: .size, ascending: false).sortedKeys(sizeKeys).map(\.id) == ["large", "small", "unknown"], "大小倒序，未知在最后")
check(MediaSort(field: .size, ascending: true).sortedKeys(sizeKeys).map(\.id) == ["small", "large", "unknown"], "大小正序，未知仍在最后")

print("== A5 排序：时长（图片永远最后） ==")
let durationKeys = [key("image", day: 4, isVideo: false, size: 200),
                    key("shortVideo", day: 2, isVideo: true, duration: 15, size: 300),
                    key("longVideo", day: 3, isVideo: true, duration: 90, size: 400)]
check(MediaSort(field: .duration, ascending: false).sortedKeys(durationKeys).map(\.id) == ["longVideo", "shortVideo", "image"], "时长倒序，图片在最后")
check(MediaSort(field: .duration, ascending: true).sortedKeys(durationKeys).map(\.id) == ["shortVideo", "longVideo", "image"], "时长正序，图片仍在最后")

print("== 排序稳定性（同一天用 id 兜底） ==")
let sameDayKeys = [key("b", day: 10), key("a", day: 10), key("c", day: 10)]
check(MediaSort(field: .date, ascending: false).sortedKeys(sameDayKeys).map(\.id) == ["a", "b", "c"], "同日期按 id 升序兜底，结果稳定")

print("== A3 时间段规范化 ==")
let calendar = Calendar(identifier: .gregorian)
let start = calendar.date(from: DateComponents(year: 2024, month: 5, day: 1, hour: 14))!
let end = calendar.date(from: DateComponents(year: 2024, month: 5, day: 3, hour: 9))!
let once = MediaFilter(startDate: start, endDate: end).normalized(calendar: calendar)
let twice = once.normalized(calendar: calendar)
check(once == twice, "normalized 幂等")
check(calendar.component(.hour, from: once.startDate!) == 0, "开始日期归零到 00:00")
check(calendar.component(.hour, from: once.endDate!) == 23, "结束日期落到 23 点")
check(calendar.component(.minute, from: once.endDate!) == 59, "结束日期落到 59 分")
check(calendar.component(.second, from: once.endDate!) == 59, "结束日期落到 59 秒")

print("== 边界 4：起止时间 / 大小填反自动交换 ==")
let early = calendar.date(from: DateComponents(year: 2024, month: 1, day: 1))!
let late = calendar.date(from: DateComponents(year: 2024, month: 2, day: 1))!
let swapped = MediaFilter(startDate: late, endDate: early, minSize: 500, maxSize: 100).normalized(calendar: calendar)
check(swapped.startDate! < swapped.endDate!, "日期交换后开始早于结束")
check(swapped.minSize == 100 && swapped.maxSize == 500, "大小交换后最小值小于最大值")

print("== A4 大小筛选边界（含等号，十进制） ==")
let tenMB: Int64 = 10_000_000
let hundredMB: Int64 = 100_000_000
let sizeFilter = MediaFilter(minSize: tenMB, maxSize: hundredMB)
check(sizeFilter.matchesSize(tenMB), "正好 10 MB 命中")
check(sizeFilter.matchesSize(hundredMB), "正好 100 MB 命中")
check(sizeFilter.matchesSize(50_000_000), "50 MB 命中")
check(!sizeFilter.matchesSize(tenMB - 1), "9.99 MB 被排除")
check(!sizeFilter.matchesSize(hundredMB + 1), "100 MB 多一点被排除")
check(!sizeFilter.matchesSize(nil), "开了大小筛选时未知大小先隐藏")

print("== 无条件时接受未知大小 ==")
check(MediaFilter().matchesSize(nil), "无大小条件时未知大小也显示")
check(!MediaFilter().isActive, "默认条件不激活筛选按钮")
check(MediaFilter(type: .video).isActive, "只选视频也算有筛选")
check(MediaFilter(minSize: 1).hasSizeCondition, "minSize 触发大小条件")

print("== A6 多条件叠加摘要 ==")
let combo = MediaFilter(type: .video,
                        startDate: calendar.date(byAdding: .day, value: -30, to: Date()),
                        endDate: Date(),
                        minSize: hundredMB)
let summary = combo.summaryText
check(summary.contains("视频"), "摘要含类型")
check(summary.contains(">"), "摘要含大小下限")

print("== 格式化 ==")
check(MediaFormatters.durationText(0) == "00:00", "0 秒显示 00:00")
check(MediaFormatters.durationText(83) == "01:23", "83 秒显示 01:23")
check(MediaFormatters.durationText(3_723) == "1:02:03", "3723 秒显示 1:02:03")
check(MediaFormatters.byteText(nil) == "--", "大小未知显示 --")
check(MediaFormatters.byteText(0) == "--", "大小 0 显示 --")
let mbText = MediaFormatters.byteText(12_300_000)
check(mbText.contains("MB"), "12.3 MB 带上 MB 单位（实际输出 \(mbText)）")
check(MediaFormatters.sizeRangeText(min: nil, max: nil) == "不限大小", "无大小条件文案")
check(MediaFormatters.sizeRangeText(min: tenMB, max: hundredMB).contains("–"), "区间用短横线连接")

let dateComponents = DateComponents(year: 2024, month: 5, day: 1, hour: 14, minute: 30)
let sampleDate = Calendar.current.date(from: dateComponents)!
check(MediaFormatters.dateText(for: sampleDate) == "2024-05-01 14:30", "日期格式 yyyy-MM-dd HH:mm")

print("== 快捷时间段 ==")
check(MediaDateQuickRange.today.range() != nil, "今天有区间")
check(MediaDateQuickRange.all.range() == nil, "不限返回 nil")
let last7 = MediaDateQuickRange.last7Days.range()!
let spanDays = calendar.dateComponents([.day], from: last7.start, to: last7.end).day ?? 0
check(spanDays == 6, "近 7 天跨度 6 天（含今天共 7 天），实际 \(spanDays)")

print("== 大小快捷区间 ==")
let quick10to100 = MediaSizeQuickRange.from10To100MB.bounds()
check(quick10to100.min == tenMB && quick10to100.max == hundredMB, "10–100 MB 快捷项字节数正确")
check(MediaSizeQuickRange.under10MB.bounds().min == nil, "< 10 MB 无下限")
check(MediaSizeQuickRange.over100MB.bounds().max == nil, "> 100 MB 无上限")

print("")
if failures == 0 {
    print("全部通过：\(checks) 项")
    exit(0)
} else {
    print("有失败：\(failures) / \(checks) 项")
    exit(1)
}
