import Foundation

/// 排序用到的字段集合。
/// 单独抽出来是为了能写单元测试：测试环境造不出真实的 PHAsset，但排序逻辑本身只依赖这些值。
public struct PWMediaSortKey: Equatable {
    public let id: String
    public let creationDate: Date
    public let isVideo: Bool
    public let duration: TimeInterval
    public let fileSize: Int64?

    public init(id: String,
                creationDate: Date,
                isVideo: Bool = false,
                duration: TimeInterval = 0,
                fileSize: Int64? = nil) {
        self.id = id
        self.creationDate = creationDate
        self.isVideo = isVideo
        self.duration = duration
        self.fileSize = fileSize
    }
}

/// 排序依据。
public enum PWSortField: Int, CaseIterable {
    case date
    case size
    case duration

    public var title: String {
        switch self {
        case .date: return "拍摄日期"
        case .size: return "文件大小"
        case .duration: return "视频时长"
        }
    }

    /// 正序（从小到大）的菜单文案。
    public var ascendingTitle: String {
        switch self {
        case .date: return "最早优先"
        case .size: return "最小优先"
        case .duration: return "最短优先"
        }
    }

    /// 倒序（从大到小）的菜单文案。
    public var descendingTitle: String {
        switch self {
        case .date: return "最新优先"
        case .size: return "最大优先"
        case .duration: return "最长优先"
        }
    }
}

/// 排序条件：一个依据 + 一个方向。
public struct PWMediaSort: Equatable {
    public var field: PWSortField
    /// true 为正序，false 为倒序。默认日期倒序，最新拍的排最前。
    public var ascending: Bool

    public init(field: PWSortField = .date, ascending: Bool = false) {
        self.field = field
        self.ascending = ascending
    }

    /// 给界面用的一句话摘要。
    public var summaryText: String {
        "\(field.title) · \(ascending ? field.ascendingTitle : field.descendingTitle)"
    }

    /// 纯函数排序，方便单元测试。
    /// 几个容易写错的规则都在这里集中处理：
    /// 1. 大小未知的项永远排最后，不参与正序/倒序比较；
    /// 2. 图片没有时长，按时长排序时不论方向都排在视频后面；
    /// 3. 主字段相等时按创建时间倒序、再用 id 兜底，保证顺序稳定不闪动。
    public func sorted(_ items: [PWMediaItem]) -> [PWMediaItem] {
        items
            .map { ($0, $0.sortKey) }
            .sorted { isOrderedBefore($0.1, $1.1) }
            .map { $0.0 }
    }

    /// 只排 key 的版本，单元测试直接用它。
    public func sortedKeys(_ keys: [PWMediaSortKey]) -> [PWMediaSortKey] {
        keys.sorted(by: isOrderedBefore)
    }

    public func isOrderedBefore(_ lhs: PWMediaSortKey, _ rhs: PWMediaSortKey) -> Bool {
        switch field {
        case .date:
            if lhs.creationDate != rhs.creationDate {
                return ascending
                    ? lhs.creationDate < rhs.creationDate
                    : lhs.creationDate > rhs.creationDate
            }

        case .size:
            switch (lhs.fileSize, rhs.fileSize) {
            case let (left?, right?):
                if left != right {
                    return ascending ? left < right : left > right
                }
            case (nil, _?):
                return false
            case (_?, nil):
                return true
            case (nil, nil):
                break
            }

        case .duration:
            // 图片的 duration 恒为 0，这里用 isVideo 判断，避免图片混进时长排序
            if lhs.isVideo != rhs.isVideo {
                return lhs.isVideo
            }
            if lhs.duration != rhs.duration {
                return ascending ? lhs.duration < rhs.duration : lhs.duration > rhs.duration
            }
        }

        // 次级排序：创建时间倒序，再用 id 兜底
        if lhs.creationDate != rhs.creationDate {
            return lhs.creationDate > rhs.creationDate
        }
        return lhs.id < rhs.id
    }
}
