import Foundation
import Photos

/// 顶部相册选择里的一个选项。
///
/// `collection == nil` 表示「全部」，也就是整个照片库；其余选项都对应一个真实的
/// `PHAssetCollection`（智能相册或用户自建相册）。
public struct PWAlbum: Equatable, Identifiable {

    /// 「全部」用这个固定 id，真实相册用 `PHAssetCollection.localIdentifier`
    public static let allIdentifier = "PWAlbum.all"

    public let id: String
    /// 显示用名称，取系统本地化标题，例如「最近项目」「自拍」
    public let title: String
    /// 相册内图片 + 视频的数量，显示在菜单右侧
    public let count: Int
    /// nil 表示「全部」
    public let collection: PHAssetCollection?

    public init(id: String, title: String, count: Int, collection: PHAssetCollection?) {
        self.id = id
        self.title = title
        self.count = count
        self.collection = collection
    }

    /// 「全部」选项。数量是照片库里图片 + 视频的总数。
    public static func all(count: Int) -> PWAlbum {
        PWAlbum(id: allIdentifier, title: "全部", count: count, collection: nil)
    }

    public var isAll: Bool { collection == nil }
}
