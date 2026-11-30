import Foundation
import Photos

/// 相册里一条资源在列表中的轻量表示。
/// 这里刻意不持有缩略图数据，只保留展示和排序需要的字段，避免几万张照片时内存爆掉。
public struct PWMediaItem: Identifiable {
    /// 用 PHAsset.localIdentifier 做唯一标识，筛选排序后 indexPath 会变，身份不会变。
    public let id: String
    public let asset: PHAsset
    /// 拍摄/创建时间。部分历史资源没有创建时间，统一兜底成很早的时间，保证排序结果稳定。
    public let creationDate: Date
    /// 视频时长（秒）；图片恒为 0。
    public let duration: TimeInterval
    public let isVideo: Bool
    /// Live Photo 按图片处理，只多显示一个角标。
    public let isLivePhoto: Bool
    /// 磁盘占用字节数；读不到时为 nil，界面显示 "--"，绝不为此崩溃。
    public var fileSize: Int64?

    public init(asset: PHAsset, fileSize: Int64? = nil) {
        self.id = asset.localIdentifier
        self.asset = asset
        self.creationDate = asset.creationDate ?? .distantPast
        self.isVideo = asset.mediaType == .video
        self.duration = asset.mediaType == .video ? asset.duration : 0
        self.isLivePhoto = asset.mediaType == .image && asset.mediaSubtypes.contains(.photoLive)
        self.fileSize = fileSize
    }

    /// 排序只需要这几个值，抽出来给 PWMediaSort 用，也方便单元测试。
    public var sortKey: PWMediaSortKey {
        PWMediaSortKey(id: id,
                     creationDate: creationDate,
                     isVideo: isVideo,
                     duration: duration,
                     fileSize: fileSize)
    }
}

// 相等和哈希只认 id，cell 刷新时才不会因为内部字段变化被 diffable 当成新条目。
extension PWMediaItem: Hashable {
    public static func == (lhs: PWMediaItem, rhs: PWMediaItem) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
