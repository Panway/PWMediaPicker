import UIKit
import Photos

/// 相册权限的四种状态，对应计划书 F1。
public enum PWPhotoAccessLevel: Int {
    case notDetermined
    case authorized
    case limited
    case denied
    case restricted

    /// 只有这两种状态可以读取相册。
    public var canReadLibrary: Bool {
        self == .authorized || self == .limited
    }
}

/// 权限检查、申请、跳设置的统一入口。
/// 所有回调都保证在主线程，调用方不需要再 dispatch 一次。
public enum PWPhotoAuthorizationManager {
    public static func currentLevel() -> PWPhotoAccessLevel {
        map(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    /// 申请读写权限。只读、读写都能拿到相册内容，这里按计划书用 .readWrite。
    public static func request(_ completion: @escaping (PWPhotoAccessLevel) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            let level = map(status)
            DispatchQueue.main.async {
                completion(level)
            }
        }
    }

    /// 跳到系统设置里的本 App 页面。
    public static func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        DispatchQueue.main.async {
            UIApplication.shared.open(url)
        }
    }

    /// 有限授权下让用户补选照片。macOS 没有这套管理面板，直接跳系统设置更省事。
    public static func presentLimitedLibraryPicker(from viewController: UIViewController) {
        #if targetEnvironment(macCatalyst)
        openSystemSettings()
        #else
        guard currentLevel() == .limited else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: viewController)
        #endif
    }

    private static func map(_ status: PHAuthorizationStatus) -> PWPhotoAccessLevel {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorized: return .authorized
        case .limited: return .limited
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }
}
