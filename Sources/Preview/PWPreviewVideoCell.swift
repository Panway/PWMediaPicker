import AVFoundation
import Photos
import UIKit

/// 预览里的一页视频。
///
/// 按产品确认：翻到这一页就自动播放，声音跟随系统静音开关。
/// 播放器本身不在这里创建，由 PWPreviewPlayerCoordinator 统一管理，本页只负责承载画面和控件。
final class PWPreviewVideoCell: UICollectionViewCell {
    static let reuseIdentifier = "PWPreviewVideoCell"

    /// 单击画面，交给控制器切换工具栏。
    var onSingleTap: (() -> Void)?
    /// 点播放/暂停按钮。
    var onTogglePlayPause: (() -> Void)?
    /// 拖动进度条。
    var onSeek: ((Double) -> Void)?
    /// 加载失败后点重试。
    var onRetry: (() -> Void)?

    private let coverImageView = UIImageView()
    private let playerView = PWPlayerLayerView()
    private let playButton = UIButton(type: .system)
    private let loadingIndicator = UIActivityIndicatorView(style: .medium)
    private let failureButton = UIButton(type: .system)
    private let progressTrackLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()

    private let controlBar = UIView()
    private let playPauseButton = UIButton(type: .system)
    private let currentTimeLabel = UILabel()
    private let durationLabel = UILabel()
    private let slider = UISlider()

    /// 控制条离屏幕底部多远。由外部按预览底栏的实际高度传进来，
    /// 默认 16 只是没有底栏时的兜底值。
    private var controlsBottomInset: CGFloat = 16
    private var controlBarBottomConstraint: NSLayoutConstraint!

    private var coverRequestID: PHImageRequestID = PHInvalidImageRequestID
    private weak var coverRequestManager: PHImageManager?
    private(set) var representedID: String?
    /// 用户正在拖进度条时不要被时间回调覆盖
    private var isScrubbing = false
    private var hasCover = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 外部接口

    func configure(item: PWMediaItem, imageManager: PHImageManager) {
        representedID = item.id
        hasCover = false
        playButton.isHidden = false
        failureButton.isHidden = true
        loadingIndicator.stopAnimating()
        setProgress(nil)
        controlBar.isHidden = true
        slider.value = 0
        currentTimeLabel.text = PWMediaFormatters.durationText(0)
        durationLabel.text = PWMediaFormatters.durationText(item.duration)
        playerView.playerLayer.player = nil

        loadCover(for: item.asset, imageManager: imageManager)
    }

    /// 控制条显隐跟随工具栏，工具栏隐藏时控制条一起藏起来。
    func setControlsVisible(_ visible: Bool) {
        controlBar.isHidden = !visible
    }

    /// 预览底栏盖住了屏幕底部多高，控制条整体上移这么多。
    /// 底部还有 Home 指示条时，底栏本身就压着安全区，所以这里直接让开底栏，不再单独算安全区。
    func setControlsBottomInset(_ inset: CGFloat) {
        controlsBottomInset = inset
        guard let constraint = controlBarBottomConstraint, constraint.constant != -inset else { return }
        constraint.constant = -inset
    }

    func attach(player: AVPlayer) {
        playerView.playerLayer.player = player
        coverImageView.isHidden = true
    }

    func showLoading() {
        failureButton.isHidden = true
        loadingIndicator.startAnimating()
        playButton.isHidden = true
    }

    func showPlaying() {
        loadingIndicator.stopAnimating()
        setProgress(nil)
        playButton.isHidden = true
        failureButton.isHidden = true
        coverImageView.isHidden = true
        playPauseButton.setImage(UIImage(systemName: "pause.fill"), for: .normal)
    }

    func showPaused() {
        playButton.isHidden = false
        playPauseButton.setImage(UIImage(systemName: "play.fill"), for: .normal)
        // 暂停时画面已经停在某一帧，不用再把封面露出来
    }

    func showFailure() {
        loadingIndicator.stopAnimating()
        setProgress(nil)
        playButton.isHidden = true
        failureButton.isHidden = false
    }

    func updateDownloadProgress(_ progress: Double) {
        loadingIndicator.stopAnimating()
        setProgress(progress)
    }

    func updateTime(current: CMTime, duration: CMTime) {
        guard !isScrubbing else { return }
        let currentSeconds = current.seconds
        let totalSeconds = duration.seconds
        guard currentSeconds.isFinite else { return }
        currentTimeLabel.text = PWMediaFormatters.durationText(currentSeconds)
        if totalSeconds.isFinite, totalSeconds > 0 {
            slider.value = Float(min(max(currentSeconds / totalSeconds, 0), 1))
            durationLabel.text = PWMediaFormatters.durationText(totalSeconds)
        }
    }

    /// 页离开屏幕：停封面请求、断开播放器（播放器由 coordinator 释放）。
    func cancelLoading() {
        if coverRequestID != PHInvalidImageRequestID {
            coverRequestManager?.cancelImageRequest(coverRequestID)
            coverRequestID = PHInvalidImageRequestID
        }
        playerView.playerLayer.player = nil
        loadingIndicator.stopAnimating()
        setProgress(nil)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancelLoading()
        representedID = nil
        onSingleTap = nil
        onTogglePlayPause = nil
        onSeek = nil
        onRetry = nil
        coverImageView.image = nil
        coverImageView.isHidden = false
        isScrubbing = false
    }

    // MARK: - 封面

    private func loadCover(for asset: PHAsset, imageManager: PHImageManager) {
        coverRequestManager = imageManager
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let target = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        coverRequestID = imageManager.requestImage(for: asset,
                                                   targetSize: target,
                                                   contentMode: .aspectFit,
                                                   options: options) { [weak self] image, _ in
            guard let self, let image, self.representedID == asset.localIdentifier else { return }
            self.coverImageView.image = image
            self.hasCover = true
        }
    }

    // MARK: - 界面

    private func setupViews() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        coverImageView.contentMode = .scaleAspectFit
        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(coverImageView)

        // 播放画面必须夹在封面之上、控件之下。
        // 直接 addSubview 到 cell 上会盖住 contentView 里的控制条，视频一出画进度条就看不见了。
        playerView.translatesAutoresizingMaskIntoConstraints = false
        contentView.insertSubview(playerView, aboveSubview: coverImageView)

        loadingIndicator.color = .white
        loadingIndicator.hidesWhenStopped = true
        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(loadingIndicator)

        var playConfiguration = UIButton.Configuration.plain()
        playConfiguration.image = UIImage(systemName: "play.circle.fill",
                                          withConfiguration: UIImage.SymbolConfiguration(pointSize: 56, weight: .regular))
        playConfiguration.baseForegroundColor = UIColor.white.withAlphaComponent(0.92)
        playButton.configuration = playConfiguration
        playButton.translatesAutoresizingMaskIntoConstraints = false
        playButton.addTarget(self, action: #selector(playButtonTapped), for: .touchUpInside)
        playButton.accessibilityLabel = "播放"
        contentView.addSubview(playButton)

        var failureConfiguration = UIButton.Configuration.plain()
        failureConfiguration.title = "加载失败，点击重试"
        failureConfiguration.baseForegroundColor = .white
        failureButton.configuration = failureConfiguration
        failureButton.isHidden = true
        failureButton.translatesAutoresizingMaskIntoConstraints = false
        failureButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        contentView.addSubview(failureButton)

        setupControlBar()

        for layer in [progressTrackLayer, progressLayer] {
            layer.fillColor = UIColor.clear.cgColor
            layer.lineWidth = 2.5
            layer.lineCap = .round
            layer.isHidden = true
            contentView.layer.addSublayer(layer)
        }
        progressTrackLayer.strokeColor = UIColor.white.withAlphaComponent(0.25).cgColor
        progressLayer.strokeColor = UIColor.white.cgColor
        progressLayer.strokeEnd = 0
        progressLayer.transform = CATransform3DMakeRotation(-CGFloat.pi / 2, 0, 0, 1)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        contentView.addGestureRecognizer(singleTap)

        NSLayoutConstraint.activate([
            coverImageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            coverImageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            coverImageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            coverImageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            playerView.topAnchor.constraint(equalTo: contentView.topAnchor),
            playerView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            playerView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            playerView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            playButton.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            playButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            playButton.widthAnchor.constraint(equalToConstant: 72),
            playButton.heightAnchor.constraint(equalToConstant: 72),

            loadingIndicator.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            failureButton.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            failureButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    private func setupControlBar() {
        controlBar.backgroundColor = UIColor.black.withAlphaComponent(0.36)
        controlBar.layer.cornerRadius = 10
        controlBar.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(controlBar)

        playPauseButton.tintColor = .white
        playPauseButton.setImage(UIImage(systemName: "pause.fill"), for: .normal)
        playPauseButton.translatesAutoresizingMaskIntoConstraints = false
        playPauseButton.addTarget(self, action: #selector(playButtonTapped), for: .touchUpInside)
        controlBar.addSubview(playPauseButton)

        for label in [currentTimeLabel, durationLabel] {
            label.textColor = .white
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            label.translatesAutoresizingMaskIntoConstraints = false
            label.setContentHuggingPriority(.required, for: .horizontal)
            controlBar.addSubview(label)
        }
        currentTimeLabel.text = "00:00"

        slider.minimumTrackTintColor = .white
        slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.3)
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.addTarget(self, action: #selector(sliderTouchDown), for: .touchDown)
        slider.addTarget(self, action: #selector(sliderValueChanged), for: .valueChanged)
        slider.addTarget(self, action: #selector(sliderTouchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        controlBar.addSubview(slider)

        controlBarBottomConstraint = controlBar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor,
                                                                        constant: -controlsBottomInset)
        NSLayoutConstraint.activate([
            controlBar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            controlBar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            controlBarBottomConstraint,
            controlBar.heightAnchor.constraint(equalToConstant: 44),

            playPauseButton.leadingAnchor.constraint(equalTo: controlBar.leadingAnchor, constant: 10),
            playPauseButton.centerYAnchor.constraint(equalTo: controlBar.centerYAnchor),
            playPauseButton.widthAnchor.constraint(equalToConstant: 28),
            playPauseButton.heightAnchor.constraint(equalToConstant: 28),

            currentTimeLabel.leadingAnchor.constraint(equalTo: playPauseButton.trailingAnchor, constant: 8),
            currentTimeLabel.centerYAnchor.constraint(equalTo: controlBar.centerYAnchor),

            durationLabel.trailingAnchor.constraint(equalTo: controlBar.trailingAnchor, constant: -10),
            durationLabel.centerYAnchor.constraint(equalTo: controlBar.centerYAnchor),

            slider.leadingAnchor.constraint(equalTo: currentTimeLabel.trailingAnchor, constant: 8),
            slider.trailingAnchor.constraint(equalTo: durationLabel.leadingAnchor, constant: -8),
            slider.centerYAnchor.constraint(equalTo: controlBar.centerYAnchor)
        ])
    }

    private func setProgress(_ progress: Double?) {
        guard let progress else {
            progressTrackLayer.isHidden = true
            progressLayer.isHidden = true
            return
        }
        progressTrackLayer.isHidden = false
        progressLayer.isHidden = false
        progressLayer.strokeEnd = CGFloat(min(max(progress, 0), 1))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        let radius: CGFloat = 20
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let path = UIBezierPath(arcCenter: center,
                                radius: radius,
                                startAngle: 0,
                                endAngle: .pi * 2,
                                clockwise: true).cgPath
        progressTrackLayer.path = path
        progressTrackLayer.frame = bounds
        progressLayer.path = path
        progressLayer.frame = bounds
    }

    // MARK: - 事件

    @objc private func handleSingleTap() {
        onSingleTap?()
    }

    @objc private func playButtonTapped() {
        onTogglePlayPause?()
    }

    @objc private func retryTapped() {
        onRetry?()
    }

    @objc private func sliderTouchDown() {
        // 拖动期间暂停时间回调覆盖滑块位置，否则手一松就跳回去
        isScrubbing = true
    }

    @objc private func sliderValueChanged() {
        guard let total = playerView.playerLayer.player?.currentItem?.duration.seconds, total.isFinite else { return }
        currentTimeLabel.text = PWMediaFormatters.durationText(Double(slider.value) * total)
    }

    @objc private func sliderTouchUp() {
        isScrubbing = false
        onSeek?(Double(slider.value))
    }
}

/// 只承载 AVPlayerLayer 的容器。
/// 用 layerClass 而不是手动 layoutSublayers，旋转时视频画面会自动跟着填充。
final class PWPlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        // layerClass 已经指定成 AVPlayerLayer，这里强转一定成功
        layer as! AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        playerLayer.videoGravity = .resizeAspect
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
