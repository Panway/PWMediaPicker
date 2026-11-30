import AVFoundation
import Photos
import UIKit

/// 整个预览页唯一的播放器管理者。
///
/// 两条硬规则（任务书要求）：
/// 1. 任何时刻最多只有一个 AVPlayer，播新的之前先把旧的停掉释放；
/// 2. 翻页离开、切后台、关闭预览时一定要暂停并释放，否则会偷偷在后台放声音。
///
/// 音频策略按产品确认：跟随系统静音开关，所以用 .ambient 而不是 .playback。
final class PWPreviewPlayerCoordinator {

    private(set) var player: AVPlayer?
    private(set) var currentID: String?

    /// 进度变化回调（当前时间, 总时长），交给当前视频页更新进度条。
    var onTimeChange: ((CMTime, CMTime) -> Void)?
    /// 播放状态变化，用来同步中央播放按钮的显隐。
    var onPlaybackStateChange: ((Bool) -> Void)?

    private var itemRequestID: PHImageRequestID = PHInvalidImageRequestID
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    /// 当前这次播放要渲染到哪个 cell。cell 被复用或重建时，回调按这里的最新值走。
    private weak var targetCell: PWPreviewVideoCell?

    private var previousCategory: AVAudioSession.Category?
    private var previousCategoryOptions: AVAudioSession.CategoryOptions?

    // MARK: - 播放

    /// 请求并播放指定视频。同一项重复调用不会重新请求。
    func play(asset: PHAsset, id: String, in cell: PWPreviewVideoCell) {
        // 同一项已经在播、或者资源还在请求中：只把渲染目标换成当前 cell，
        // 绝对不能再发一次请求 —— 发新的会先把旧的取消掉，旧回调带着错误回来，
        // 界面就会闪一下「加载失败」。
        if currentID == id {
            targetCell = cell
            if let player {
                cell.attach(player: player)
                player.play()
                onPlaybackStateChange?(true)
            }
            return
        }

        stopAndRelease()
        currentID = id
        targetCell = cell
        cell.showLoading()

        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        options.progressHandler = { [weak self] progress, _, _, _ in
            // 进度回调线程不确定，统一回主线程。
            // 这里必须弱捕获：闭包会被 PHImageManager 持有到请求结束，强捕获等于把协调器一起拖住。
            DispatchQueue.main.async {
                self?.targetCell?.updateDownloadProgress(progress)
            }
        }

        itemRequestID = PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { [weak self] playerItem, info in
            DispatchQueue.main.async {
                guard let self, let cell = self.targetCell else { return }
                // 请求期间可能已经翻到别的页了，过期结果直接丢
                guard self.currentID == id else { return }

                if let playerItem {
                    self.attach(playerItem: playerItem, id: id, to: cell)
                } else {
                    cell.showFailure()
                    if info?[PHImageErrorKey] != nil {
                        self.currentID = nil
                    }
                }
            }
        }
    }

    func togglePlayPause() {
        guard let player else { return }
        if player.timeControlStatus == .playing {
            player.pause()
            onPlaybackStateChange?(false)
        } else {
            // 播完再点播放，从头开始
            if let item = player.currentItem, item.currentTime() >= item.duration {
                player.seek(to: .zero)
            }
            player.play()
            onPlaybackStateChange?(true)
        }
    }

    func seek(toFraction fraction: Double) {
        guard let player, let item = player.currentItem else { return }
        let seconds = item.duration.seconds
        guard seconds.isFinite, seconds > 0 else { return }
        let target = CMTime(seconds: seconds * min(max(fraction, 0), 1), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// 停掉并释放当前播放器。翻页、切后台、关闭预览都要调。
    func stopAndRelease() {
        removeTimeObserver()
        removeEndObserver()

        if itemRequestID != PHInvalidImageRequestID {
            PHImageManager.default().cancelImageRequest(itemRequestID)
            itemRequestID = PHInvalidImageRequestID
        }

        player?.pause()
        // replaceCurrentItem(with: nil) 才会真正释放解码资源
        player?.replaceCurrentItem(with: nil)
        player = nil
        currentID = nil
        targetCell = nil

        restoreAudioSession()
        onPlaybackStateChange?(false)
    }

    // MARK: - 私有

    private func attach(playerItem: AVPlayerItem, id: String, to cell: PWPreviewVideoCell) {
        let player = AVPlayer(playerItem: playerItem)
        player.actionAtItemEnd = .pause
        self.player = player

        cell.attach(player: player)
        cell.showPlaying()

        activateAudioSession()
        addTimeObserver(for: player)
        observePlaybackEnd(for: playerItem)

        player.play()
        onPlaybackStateChange?(true)
    }

    private func addTimeObserver(for player: AVPlayer) {
        removeTimeObserver()
        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self, weak player] time in
            guard let self, let item = player?.currentItem else { return }
            self.onTimeChange?(time, item.duration)
        }
    }

    private func removeTimeObserver() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
    }

    private func observePlaybackEnd(for item: AVPlayerItem) {
        removeEndObserver()
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            // 播完回到起点，状态切回"可重新播放"
            self.player?.seek(to: .zero)
            self.player?.pause()
            self.onPlaybackStateChange?(false)
        }
    }

    private func removeEndObserver() {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
    }

    // MARK: - 音频会话

    /// 用 .ambient：跟随静音开关，且不打断用户正在听的音乐。
    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        previousCategory = session.category
        previousCategoryOptions = session.categoryOptions
        do {
            try session.setCategory(.ambient, mode: .moviePlayback, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // 音频会话设置失败不影响画面播放，静默忽略即可
        }
    }

    private func restoreAudioSession() {
        guard previousCategory != nil else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(previousCategory ?? .soloAmbient,
                                    mode: .default,
                                    options: previousCategoryOptions ?? [])
            try session.setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            // 还原失败没有补救手段，记录下来也没人看，直接跳过
        }
        previousCategory = nil
        previousCategoryOptions = nil
    }

    deinit {
        removeTimeObserver()
        removeEndObserver()
    }
}
