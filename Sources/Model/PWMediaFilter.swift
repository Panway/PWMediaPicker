import Foundation
import Photos

/// 顶部筛选的媒体类型。
public enum PWMediaTypeFilter: Int, CaseIterable {
    case all
    case image
    case video

    public var title: String {
        switch self {
        case .all: return "全部"
        case .image: return "图片"
        case .video: return "视频"
        }
    }

    /// 导航栏标题用，例如"全部 (128)"。
    public var navigationTitle: String { title }

    /// 数据库层过滤需要的 mediaType 列表。注意 .all 也必须显式限定图片和视频，否则会混入音频。
    var mediaTypes: [PHAssetMediaType] {
        switch self {
        case .all: return [.image, .video]
        case .image: return [.image]
        case .video: return [.video]
        }
    }
}

/// 时间段快捷选项。
public enum PWMediaDateQuickRange: Int, CaseIterable {
    case all
    case today
    case last7Days
    case last30Days
    case thisYear

    public var title: String {
        switch self {
        case .all: return "不限"
        case .today: return "今天"
        case .last7Days: return "近 7 天"
        case .last30Days: return "近 30 天"
        case .thisYear: return "今年"
        }
    }

    /// 返回起止日期；.all 返回 nil。
    /// 结束时间会落在当天 23:59:59，这样"今天"能包含今天拍的所有照片。
    public func range(reference: Date = Date(), calendar: Calendar = .current) -> (start: Date, end: Date)? {
        guard self != .all else { return nil }
        let today = calendar.startOfDay(for: reference)
        let endOfToday = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: today) ?? reference

        switch self {
        case .all:
            return nil
        case .today:
            return (today, endOfToday)
        case .last7Days:
            let start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
            return (start, endOfToday)
        case .last30Days:
            let start = calendar.date(byAdding: .day, value: -29, to: today) ?? today
            return (start, endOfToday)
        case .thisYear:
            let start = calendar.date(from: calendar.dateComponents([.year], from: reference)) ?? today
            return (start, endOfToday)
        }
    }
}

/// 文件大小单位。统一使用十进制：1 MB = 1,000,000 字节，和系统"照片"App、ByteCountFormatter 的 .file 风格一致。
public enum PWMediaSizeUnit: Int, CaseIterable {
    case megabyte
    case gigabyte

    public var title: String {
        switch self {
        case .megabyte: return "MB"
        case .gigabyte: return "GB"
        }
    }

    public var bytesPerUnit: Double {
        switch self {
        case .megabyte: return 1_000_000
        case .gigabyte: return 1_000_000_000
        }
    }
}

/// 文件大小快捷选项，10–100 MB 就是验收标准里那条。
public enum PWMediaSizeQuickRange: Int, CaseIterable {
    case all
    case under10MB
    case from10To100MB
    case over100MB

    public var title: String {
        switch self {
        case .all: return "不限"
        case .under10MB: return "< 10 MB"
        case .from10To100MB: return "10 – 100 MB"
        case .over100MB: return "> 100 MB"
        }
    }

    /// 返回字节区间，nil 表示该端不限。
    public func bounds() -> (min: Int64?, max: Int64?) {
        let mb: Int64 = 1_000_000
        switch self {
        case .all: return (nil, nil)
        case .under10MB: return (nil, 10 * mb)
        case .from10To100MB: return (10 * mb, 100 * mb)
        case .over100MB: return (100 * mb, nil)
        }
    }
}

/// 一组筛选条件。类型和时间段交给 Photos 在数据库层过滤，大小条件在内存里过滤。
public struct PWMediaFilter: Equatable {
    public var type: PWMediaTypeFilter
    /// 开始时间，nil 表示不限。
    public var startDate: Date?
    /// 结束时间，nil 表示不限。规范化后会落在当天 23:59:59。
    public var endDate: Date?
    /// 最小字节数，nil 表示不限。
    public var minSize: Int64?
    /// 最大字节数，nil 表示不限。
    public var maxSize: Int64?

    public init(type: PWMediaTypeFilter = .all,
                startDate: Date? = nil,
                endDate: Date? = nil,
                minSize: Int64? = nil,
                maxSize: Int64? = nil) {
        self.type = type
        self.startDate = startDate
        self.endDate = endDate
        self.minSize = minSize
        self.maxSize = maxSize
    }

    /// 是否有任何条件生效，用来决定筛选按钮是否高亮。
    public var isActive: Bool {
        type != .all || startDate != nil || endDate != nil || minSize != nil || maxSize != nil
    }

    public var hasSizeCondition: Bool {
        minSize != nil || maxSize != nil
    }

    /// 把日期对齐到整天、修正起止颠倒、修正最小值大于最大值。
    /// 这个方法必须幂等：重复规范化不能改坏已经处理过的日期。
    public func normalized(calendar: Calendar = .current) -> PWMediaFilter {
        var result = self

        if let start = result.startDate {
            result.startDate = calendar.startOfDay(for: start)
        }
        if let end = result.endDate {
            let startOfEndDay = calendar.startOfDay(for: end)
            result.endDate = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: startOfEndDay) ?? end
        }
        if let start = result.startDate, let end = result.endDate, start > end {
            // 用户把开始和结束选反了，直接交换，比弹错误框更省事
            swap(&result.startDate, &result.endDate)
        }
        if let minSize = result.minSize, let maxSize = result.maxSize, minSize > maxSize {
            swap(&result.minSize, &result.maxSize)
        }
        return result
    }

    /// 大小过滤。大小未知时，只要开了大小条件就先隐藏，等后台统计出来再补进列表。
    public func matchesSize(_ size: Int64?) -> Bool {
        guard hasSizeCondition else { return true }
        guard let size else { return false }
        if let minSize, size < minSize { return false }
        if let maxSize, size > maxSize { return false }
        return true
    }

    /// 给界面用的一句话摘要，例如"视频 · 近 7 天 · 10 – 100 MB"。
    public var summaryText: String {
        var parts: [String] = []
        if type != .all { parts.append(type.title) }
        if let startDate, let endDate {
            parts.append("\(PWMediaFormatters.shortDateText(startDate)) – \(PWMediaFormatters.shortDateText(endDate))")
        } else if let startDate {
            parts.append("\(PWMediaFormatters.shortDateText(startDate)) 之后")
        } else if let endDate {
            parts.append("\(PWMediaFormatters.shortDateText(endDate)) 之前")
        }
        if hasSizeCondition {
            parts.append(PWMediaFormatters.sizeRangeText(min: minSize, max: maxSize))
        }
        return parts.isEmpty ? "无筛选" : parts.joined(separator: " · ")
    }
}
