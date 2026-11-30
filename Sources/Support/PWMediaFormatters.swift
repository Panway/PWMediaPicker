import Foundation

/// 列表里所有格式化文案的统一出口。
/// 两个性能要点：DateFormatter 创建非常贵，全局只建一次；单位统一按十进制，筛选和显示的数字才能对上。
public enum PWMediaFormatters {
    /// 单元格里显示到分钟就够了，秒没有意义还占宽度。
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// 每行 5 列以上时格子只有 70 多 pt，带年份的完整时间放不下，去掉年份。
    private static let compactDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    /// 6 列以上连时分都放不下，只留月日。
    private static let monthDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd"
        return formatter
    }()

    /// 大小用 ByteCountFormatter 的 .file 风格，和系统"照片"App 一致（1 MB = 1,000,000 字节）。
    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    public static func dateText(for date: Date) -> String {
        dateFormatter.string(from: date)
    }

    public static func shortDateText(_ date: Date) -> String {
        shortDateFormatter.string(from: date)
    }

    /// 窄格子里用的日期文本，省掉年份只留「月-日 时:分」。
    public static func compactDateText(for date: Date) -> String {
        compactDateFormatter.string(from: date)
    }

    /// 更窄的格子里连时分都放不下，只留「月-日」。
    public static func monthDayText(for date: Date) -> String {
        monthDayFormatter.string(from: date)
    }

    /// 大小文本，读不到时显示 "--"，不要显示 0。
    public static func byteText(_ bytes: Int64?) -> String {
        guard let bytes, bytes > 0 else { return "--" }
        return byteFormatter.string(fromByteCount: bytes)
    }

    /// 时长文本：不足 1 小时显示 mm:ss，否则 h:mm:ss。
    public static func durationText(_ duration: TimeInterval) -> String {
        let totalSeconds = max(0, Int(duration.rounded()))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    /// 大小区间文案，给筛选摘要用。
    public static func sizeRangeText(min: Int64?, max: Int64?) -> String {
        switch (min, max) {
        case let (min?, max?):
            return "\(byteText(min)) – \(byteText(max))"
        case let (min?, nil):
            return "> \(byteText(min))"
        case let (nil, max?):
            return "< \(byteText(max))"
        case (nil, nil):
            return "不限大小"
        }
    }

    /// 无障碍朗读文案，例如"视频，时长 1 分 23 秒，2024 年 5 月 1 日，12.3 兆字节"。
    /// 选中状态由单元格的 accessibilityValue 单独提供，避免朗读时重复。
    public static func accessibilityText(for item: PWMediaItem) -> String {
        var parts: [String] = [item.isVideo ? "视频" : "图片"]

        if item.isLivePhoto {
            parts.append("实况照片")
        }
        if item.isVideo {
            let totalSeconds = max(0, Int(item.duration.rounded()))
            let hours = totalSeconds / 3600
            let minutes = (totalSeconds % 3600) / 60
            let seconds = totalSeconds % 60
            var durationParts: [String] = []
            if hours > 0 { durationParts.append("\(hours) 小时") }
            if minutes > 0 { durationParts.append("\(minutes) 分") }
            durationParts.append("\(seconds) 秒")
            parts.append("时长 \(durationParts.joined())")
        }
        parts.append(item.creationDate == .distantPast ? "时间未知" : dateText(for: item.creationDate))
        if let fileSize = item.fileSize {
            parts.append(byteText(fileSize))
        } else {
            parts.append("大小未知")
        }
        return parts.joined(separator: "，")
    }
}
