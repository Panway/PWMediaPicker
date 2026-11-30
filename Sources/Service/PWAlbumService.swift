import Foundation
import Photos

/// 读取相册列表（智能相册 + 用户自建相册）。
///
/// 只负责「有哪些相册、各有多少张图/视频」，不关心当前筛选条件：数量是按
/// 「图片 + 视频」统计的，和筛选里的类型无关，避免切筛选时菜单数字乱跳。
public enum PWAlbumService {

    /// 读取相册列表，后台线程查询，主线程回调。返回数组第一个一定是「全部」。
    public static func fetchAlbums(completion: @escaping ([PWAlbum]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let albums = loadAlbums()
            DispatchQueue.main.async {
                completion(albums)
            }
        }
    }

    /// 统计用的查询条件：只要图片和视频，和列表页 `.all` 的口径一致。
    static func makeCountOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
                                        PHAssetMediaType.image.rawValue,
                                        PHAssetMediaType.video.rawValue)
        return options
    }

    private static func loadAlbums() -> [PWAlbum] {
        let options = makeCountOptions()

        // 总数直接查一次，比把各相册数量加起来准（有些资源不属于任何相册）
        let total = PHAsset.fetchAssets(with: options).count
        var albums: [PWAlbum] = [.all(count: total)]

        albums.append(contentsOf: fetchCollections(type: .smartAlbum, options: options))
        albums.append(contentsOf: fetchCollections(type: .album, options: options)
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
        return albums
    }

    private static func fetchCollections(type: PHAssetCollectionType,
                                         options: PHFetchOptions) -> [PWAlbum] {
        let result = PHAssetCollection.fetchAssetCollections(with: type, subtype: .any, options: nil)
        var albums: [PWAlbum] = []
        albums.reserveCapacity(result.count)

        result.enumerateObjects { collection, _, _ in
            guard let album = makeAlbum(from: collection, options: options) else { return }
            albums.append(album)
        }
        return albums
    }

    /// 智能相册的中文名兜底表。
    ///
    /// 系统智能相册名来自 `PHAssetCollection.localizedTitle`，它跟的是**宿主 App 声明
    /// 支持的语言**，不是系统语言：宿主工程只声明英文时，中文系统拿到的也是
    /// "Favorites" / "Videos"。本库其余文案都是中文，所以中文环境下用这张表统一，
    /// 避免菜单里出现「全部 / Recents / Favorites」这种中英混排。
    private static let smartAlbumChineseTitles: [PHAssetCollectionSubtype: String] = {
        var titles: [PHAssetCollectionSubtype: String] = [
            .smartAlbumUserLibrary: "最近项目",
            .smartAlbumFavorites: "个人收藏",
            .smartAlbumVideos: "视频",
            .smartAlbumSelfPortraits: "自拍",
            .smartAlbumScreenshots: "截屏",
            .smartAlbumLivePhotos: "实况照片",
            .smartAlbumPanoramas: "全景照片",
            .smartAlbumSlomoVideos: "慢动作",
            .smartAlbumTimelapses: "延时摄影",
            .smartAlbumBursts: "连拍快照",
            .smartAlbumDepthEffect: "景深效果",
            .smartAlbumAnimated: "动图",
            .smartAlbumLongExposures: "长曝光",
            .smartAlbumRecentlyAdded: "最近添加"
        ]
        // 这两个 subtype 是 iOS 16 才有的，最低版本还是 iOS 15，所以要判可用性
        if #available(iOS 16.0, *) {
            titles[.smartAlbumCinematic] = "电影效果"
            titles[.smartAlbumScreenRecordings] = "录屏"
        }
        return titles
    }()

    /// 相册显示名：中文环境下的智能相册走内置表，其余（含用户自建相册）用系统标题。
    /// 用户自建相册名是用户自己输入的（「微信」「抖音」），不受语言影响，直接透传。
    private static func displayTitle(for collection: PHAssetCollection) -> String {
        let systemTitle = collection.localizedTitle ?? "未命名相册"
        guard collection.assetCollectionType == .smartAlbum,
              Locale.preferredLanguages.first?.hasPrefix("zh") == true,
              let chineseTitle = smartAlbumChineseTitles[collection.assetCollectionSubtype] else {
            return systemTitle
        }
        return chineseTitle
    }

    /// 单个相册转成选择项；不可选（隐藏相册、最近删除）或里面没有图片视频的返回 nil。
    private static func makeAlbum(from collection: PHAssetCollection,
                                  options: PHFetchOptions) -> PWAlbum? {
        switch collection.assetCollectionSubtype {
        case .smartAlbumAllHidden, .smartAlbumGeneric:
            // 隐藏相册要单独授权才能读，选择器里不展示
            return nil
        default:
            break
        }

        let assets = PHAsset.fetchAssets(in: collection, options: options)
        guard assets.count > 0 else { return nil }

        return PWAlbum(id: collection.localIdentifier,
                       title: displayTitle(for: collection),
                       count: assets.count,
                       collection: collection)
    }
}
