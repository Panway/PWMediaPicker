import Photos
import UIKit

/// 一张预览大图的加载器，每个图片页持有一个。
/// 把"请求、取消、防错位、高清升级只做一次"这些容易写错的部分收在一处。
final class PWPreviewImageLoader {

    /// 加载结果。全部在主线程回调，调用方不用再切线程。
    struct Result {
        let image: UIImage?
        /// 是否是先到的模糊版本（低清占位）
        let isDegraded: Bool
        let error: Error?
    }

    private let imageManager: PHImageManager
    private var requestID: PHImageRequestID = PHInvalidImageRequestID
    /// 当前请求对应的资源 id，回调回来先比对，防止 cell 复用后图片错位。
    private(set) var requestedID: String?
    private var didUpgradeQuality = false

    init(imageManager: PHImageManager) {
        self.imageManager = imageManager
    }

    deinit {
        cancel()
    }

    // MARK: - 请求

    /// 请求屏幕尺寸的大图。占位图和正式图可能分两次回调，isDegraded 用来区分。
    func load(asset: PHAsset,
              id: String,
              targetSize: CGSize,
              onProgress: @escaping (Double) -> Void,
              onResult: @escaping (Result) -> Void) {
        cancel()
        requestedID = id
        didUpgradeQuality = false

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        // 进度回调的线程不确定，统一转回主线程再交给 UI
        options.progressHandler = { progress, _, _, _ in
            DispatchQueue.main.async { onProgress(progress) }
        }

        requestID = imageManager.requestImage(for: asset,
                                              targetSize: targetSize,
                                              contentMode: .aspectFit,
                                              options: options) { [weak self] image, info in
            guard let self, self.requestedID == id else { return }
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            let error = info?[PHImageErrorKey] as? Error
            let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            if cancelled { return }
            DispatchQueue.main.async {
                onResult(Result(image: image, isDegraded: isDegraded, error: error))
            }
        }
    }

    /// 用户放大到一定倍数后升级高清图，只做一次。
    /// 目标尺寸最长边限制在 4096，直接要原图会吃几百 MB。
    func upgradeToHighQuality(asset: PHAsset,
                              id: String,
                              onResult: @escaping (Result) -> Void) {
        guard !didUpgradeQuality, requestedID == id else { return }
        didUpgradeQuality = true
        // 升级请求不复用原来的 requestID，避免取消时把当前请求也干掉
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true

        let target = PWPreviewMath.highQualityTargetSize(pixelWidth: asset.pixelWidth,
                                                       pixelHeight: asset.pixelHeight)
        imageManager.requestImage(for: asset,
                                  targetSize: target,
                                  contentMode: .aspectFit,
                                  options: options) { [weak self] image, info in
            guard let self, self.requestedID == id, let image else { return }
            DispatchQueue.main.async {
                onResult(Result(image: image, isDegraded: false, error: nil))
            }
        }
    }

    func cancel() {
        if requestID != PHInvalidImageRequestID {
            imageManager.cancelImageRequest(requestID)
            requestID = PHInvalidImageRequestID
        }
        requestedID = nil
    }

    /// 只清标记不清图片，用于"加载失败后重试"：允许再次发起高清升级。
    func resetQualityFlag() {
        didUpgradeQuality = false
    }
}
