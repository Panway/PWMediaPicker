import Foundation
import Photos

/// 一次批量统计的进度。sizes 是这一批新算出来的结果，调用方合并进自己的模型即可。
public struct PWFileSizeBatchProgress {
    public let completed: Int
    public let total: Int
    public let sizes: [String: Int64]

    public init(completed: Int, total: Int, sizes: [String: Int64]) {
        self.completed = completed
        self.total = total
        self.sizes = sizes
    }
}

/// 读取并缓存 PHAsset 的磁盘占用。
/// PHAsset 没有公开的大小属性，只能通过 PHAssetResource 的私有 KVC key "fileSize" 读取，这是业内通用做法，但有审核和系统变更风险，所以整个实现收敛在这一个类里，读不到就返回 nil，界面显示 "--"，任何情况下都不能崩。
public final class PWFileSizeProvider {
    public static let shared = PWFileSizeProvider()

    /// key 是 localIdentifier，value 是字节数。读不到大小的不进缓存，下次还有机会重试。
    private var cache: [String: Int64] = [:]
    private let cacheLock = NSLock()

    /// 单元格顺手补大小用的串行队列，避免同时读几十个资源把磁盘打满。
    private let singleQueue = DispatchQueue(label: "com.mediapicker.filesize.single", qos: .userInitiated)

    /// 全量统计用的并发队列，4 条并发是计划书验证过的折中值。
    private let batchQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.mediapicker.filesize.batch"
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
        return queue
    }()

    /// 每次开始新任务就 +1，旧任务的回调看到代号不匹配就自己丢掉，避免过期结果覆盖新结果。
    private var generation = 0
    private let generationLock = NSLock()

    public init() {}

    public func cachedSize(for assetID: String) -> Int64? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cache[assetID]
    }

    /// 同步读取大小。会访问相册资源，只允许在后台线程调用。
    public func computeSize(of asset: PHAsset) -> Int64? {
        if let cached = cachedSize(for: asset.localIdentifier) {
            return cached
        }
        guard let size = Self.readFileSize(of: asset) else { return nil }
        cacheLock.lock()
        cache[asset.localIdentifier] = size
        cacheLock.unlock()
        return size
    }

    /// 给可见单元格补大小。返回结果一定在主线程。
    public func requestSize(for asset: PHAsset, completion: @escaping (String, Int64?) -> Void) {
        let id = asset.localIdentifier
        if let cached = cachedSize(for: id) {
            completion(id, cached)
            return
        }
        singleQueue.async { [weak self] in
            guard let self else { return }
            let size = self.computeSize(of: asset)
            DispatchQueue.main.async {
                completion(id, size)
            }
        }
    }

    /// 后台全量统计。启用大小筛选或大小排序时调用。
    /// - Parameters:
    ///   - assets: 需要统计的资源，调用方应只传还没有缓存结果的。
    ///   - chunkSize: 每批处理多少个，每批结束回调一次进度。
    ///   - onProgress: 主线程回调。
    ///   - onFinish: 主线程回调，任务被取消时也会回调，调用方据此收起进度条。
    public func startBatchStatistics(for assets: [PHAsset],
                                     chunkSize: Int = 100,
                                     onProgress: @escaping (PWFileSizeBatchProgress) -> Void,
                                     onFinish: (() -> Void)? = nil) {
        cancelBatchStatistics()
        let myGeneration = nextGeneration()
        let total = assets.count

        guard total > 0 else {
            DispatchQueue.main.async {
                onProgress(PWFileSizeBatchProgress(completed: 0, total: 0, sizes: [:]))
                onFinish?()
            }
            return
        }

        // completed 和 pendingSizes 会被 4 条并发任务同时改，必须加锁
        var completed = 0
        var pendingSizes: [String: Int64] = [:]
        let progressLock = NSLock()
        var operations: [Operation] = []

        for chunkStart in stride(from: 0, to: total, by: chunkSize) {
            let chunkEnd = min(chunkStart + chunkSize, total)
            let chunk = Array(assets[chunkStart..<chunkEnd])

            let operation = BlockOperation()
            operation.addExecutionBlock { [weak self, weak operation] in
                guard let self, let operation, !operation.isCancelled, self.isCurrent(myGeneration) else { return }

                var localSizes: [String: Int64] = [:]
                for asset in chunk {
                    // 一批最多 100 个，中途被取消时少算一批不影响正确性
                    if !self.isCurrent(myGeneration) { return }
                    if let size = self.computeSize(of: asset) {
                        localSizes[asset.localIdentifier] = size
                    }
                }
                guard self.isCurrent(myGeneration) else { return }

                progressLock.lock()
                completed += chunk.count
                localSizes.forEach { pendingSizes[$0.key] = $0.value }
                let sizesSnapshot = pendingSizes
                let completedSnapshot = completed
                pendingSizes.removeAll(keepingCapacity: true)
                progressLock.unlock()

                DispatchQueue.main.async {
                    guard self.isCurrent(myGeneration) else { return }
                    onProgress(PWFileSizeBatchProgress(completed: completedSnapshot, total: total, sizes: sizesSnapshot))
                }
            }
            operations.append(operation)
            batchQueue.addOperation(operation)
        }

        // 等所有分片跑完再收尾；用依赖关系而不是计数，代码更容易看懂
        let finishOperation = BlockOperation { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.isCurrent(myGeneration) else { return }
                onFinish?()
            }
        }
        operations.forEach { finishOperation.addDependency($0) }
        batchQueue.addOperation(finishOperation)
    }

    /// 取消当前批量统计。切换筛选、排序、关闭页面时都要调用。
    public func cancelBatchStatistics() {
        batchQueue.cancelAllOperations()
        _ = nextGeneration()
    }

    // MARK: - 私有实现

    private static func readFileSize(of asset: PHAsset) -> Int64? {
        let resources = PHAssetResource.assetResources(for: asset)
        // 优先取"编辑后"的资源，其次取原始资源；视频和图片的候选类型不一样
        let preferredTypes: [PHAssetResourceType] = asset.mediaType == .video
            ? [.fullSizeVideo, .video]
            : [.fullSizePhoto, .photo]

        var candidates: [PHAssetResource] = []
        for type in preferredTypes {
            if let resource = resources.first(where: { $0.type == type }) {
                candidates.append(resource)
            }
        }
        // 连拍、Live Photo 等资源的类型可能对不上，兜底把所有资源再排一遍
        for resource in resources where !candidates.contains(where: { $0 === resource }) {
            candidates.append(resource)
        }

        for resource in candidates {
            // 系统哪天移除这个私有 key 时，responds 检查能避免 KVC 抛异常直接把 App 打崩
            guard resource.responds(to: NSSelectorFromString("fileSize")) else { continue }
            // fileSize 不是公开属性，只能 KVC 读；读不到继续试下一个资源，绝不强解包
            if let number = resource.value(forKey: "fileSize") as? NSNumber, number.int64Value > 0 {
                return number.int64Value
            }
        }
        return nil
    }

    private func nextGeneration() -> Int {
        generationLock.lock()
        defer { generationLock.unlock() }
        generation += 1
        return generation
    }

    private func isCurrent(_ value: Int) -> Bool {
        generationLock.lock()
        defer { generationLock.unlock() }
        return generation == value
    }
}
