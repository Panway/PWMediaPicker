import Foundation
import Photos

/// 数据层：负责从相册拉数据、转成轻量模型、维护文件大小缓存。
/// 约定：除了 fetchItems 内部，其他方法都只在主线程调用，ViewController 用起来不需要考虑并发。
public final class PWMediaRepository {
    /// 当前筛选（类型 + 时间段）命中的全部资源，按数据库返回顺序。
    public private(set) var items: [PWMediaItem] = []

    private var indexByID: [String: Int] = [:]
    private let workQueue = DispatchQueue(label: "com.mediapicker.repository", qos: .userInitiated)
    private let fileSizes: PWFileSizeProvider

    /// 每次重新 fetch 就 +1，旧请求回来时发现代号变了就直接丢弃。
    private var fetchGeneration = 0

    public init(fileSizes: PWFileSizeProvider = .shared) {
        self.fileSizes = fileSizes
    }

    // MARK: - 读取

    public func item(withID id: String) -> PWMediaItem? {
        guard let index = indexByID[id], index < items.count else { return nil }
        return items[index]
    }

    /// 还需要统计大小的资源。已经缓存过的不会重复下载/读取。
    public func assetsMissingSize() -> [PHAsset] {
        items.compactMap { item in
            item.fileSize == nil ? item.asset : nil
        }
    }

    /// 内存里的最后一道流水线：先按大小过滤，再排序。
    /// 类型和时间段在 fetchItems 阶段已经由数据库过滤掉了，这里不再重复判断。
    public func visibleItems(filter: PWMediaFilter, sort: PWMediaSort) -> [PWMediaItem] {
        let filtered = items.filter { filter.matchesSize($0.fileSize) }
        return sort.sorted(filtered)
    }

    // MARK: - 写入

    /// 在后台读取相册，回到主线程交付结果。
    /// - Parameter album: 只读这个相册；传 nil 表示「全部」，读整个照片库。
    public func fetchItems(filter: PWMediaFilter,
                           album: PWAlbum? = nil,
                           completion: @escaping ([PWMediaItem]) -> Void) {
        fetchGeneration += 1
        let generation = fetchGeneration
        let normalizedFilter = filter.normalized()

        workQueue.async { [weak self] in
            guard let self else { return }

            let options = Self.makeFetchOptions(for: normalizedFilter)
            // 「全部」走全库查询，指定相册时只在这个 collection 里查；筛选条件两边都生效
            let result: PHFetchResult<PHAsset>
            if let collection = album?.collection {
                result = PHAsset.fetchAssets(in: collection, options: options)
            } else {
                result = PHAsset.fetchAssets(with: options)
            }

            // 提前 reserveCapacity，1 万张照片能少几次数组扩容
            var newItems: [PWMediaItem] = []
            newItems.reserveCapacity(result.count)
            result.enumerateObjects { asset, _, _ in
                let cachedSize = self.fileSizes.cachedSize(for: asset.localIdentifier)
                newItems.append(PWMediaItem(asset: asset, fileSize: cachedSize))
            }

            DispatchQueue.main.async {
                guard generation == self.fetchGeneration else { return }
                self.items = newItems
                self.rebuildIndex()
                completion(newItems)
            }
        }
    }

    /// 合并批量统计出来的大小。主线程调用。
    public func applySizes(_ sizes: [String: Int64]) {
        guard !sizes.isEmpty else { return }
        for (id, size) in sizes {
            guard let index = indexByID[id], index < items.count else { continue }
            items[index].fileSize = size
        }
    }

    // MARK: - 查询条件

    /// 把筛选条件翻译成 PHFetchOptions。
    /// 类型和时间段能在数据库层过滤就在数据库层做，比拉回内存再筛快一个数量级。
    public static func makeFetchOptions(for filter: PWMediaFilter) -> PHFetchOptions {
        let normalized = filter.normalized()
        var predicates: [NSPredicate] = []

        switch normalized.type {
        case .all:
            // 注意 .all 也要显式限定图片和视频，否则会把音频等类型混进来
            predicates.append(NSPredicate(format: "mediaType == %d OR mediaType == %d",
                                          PHAssetMediaType.image.rawValue,
                                          PHAssetMediaType.video.rawValue))
        case .image:
            predicates.append(NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue))
        case .video:
            predicates.append(NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue))
        }

        if let startDate = normalized.startDate {
            predicates.append(NSPredicate(format: "creationDate >= %@", startDate as NSDate))
        }
        if let endDate = normalized.endDate {
            predicates.append(NSPredicate(format: "creationDate <= %@", endDate as NSDate))
        }

        let options = PHFetchOptions()
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        // 数据层先按时间倒序，进内存后还能重排；这个顺序也让"日期倒序"这条路径零成本
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return options
    }

    private func rebuildIndex() {
        indexByID.removeAll(keepingCapacity: true)
        indexByID.reserveCapacity(items.count)
        for (index, item) in items.enumerated() {
            indexByID[item.id] = index
        }
    }
}
