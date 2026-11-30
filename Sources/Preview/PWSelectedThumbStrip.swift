import Photos
import UIKit

/// 已选缩略图条里的一项，只描述怎么显示，数据由外部算好。
struct PWSelectedThumbItem {
    let id: String
    let asset: PHAsset
    let isVideo: Bool
    /// 是否仍在选中集合里（selectedOnly 模式下被取消的项会变 false，但不清除）
    let isSelected: Bool
    /// 是否是当前正在预览的那一项
    let isCurrent: Bool
    /// 能否跳过去。all 模式下被筛选条件排除掉的项点了没反应
    let canJump: Bool
}

/// 预览页底部横向滚动的已选缩略图条。
/// 点某一项跳到那一页；当前项加白框；不在预览范围内的项置灰。
final class PWSelectedThumbStrip: UIView {

    var onSelect: ((String) -> Void)?

    private let collectionView: UICollectionView
    private var items: [PWSelectedThumbItem] = []
    private weak var imageManager: PHImageManager?

    private static let cellSide: CGFloat = 48
    private static let spacing: CGFloat = 8

    init(imageManager: PHImageManager) {
        self.imageManager = imageManager

        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: Self.cellSide, height: Self.cellSide)
        layout.minimumInteritemSpacing = Self.spacing
        layout.minimumLineSpacing = Self.spacing
        layout.sectionInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)

        super.init(frame: .zero)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 外部接口

    func update(items: [PWSelectedThumbItem]) {
        self.items = items
        collectionView.reloadData()

        // 当前页对应的缩略图滚到可见位置，用户才知道自己在条里的哪一格
        if let index = items.firstIndex(where: \.isCurrent) {
            collectionView.scrollToItem(at: IndexPath(item: index, section: 0), at: .centeredHorizontally, animated: true)
        }
    }

    /// 新选中一项后滚到末尾，让用户看到刚加进来的那张。
    func scrollToEnd() {
        guard !items.isEmpty else { return }
        let last = IndexPath(item: items.count - 1, section: 0)
        collectionView.scrollToItem(at: last, at: .right, animated: true)
    }

    // MARK: - 界面

    private func setupViews() {
        backgroundColor = .clear

        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(PWThumbCell.self, forCellWithReuseIdentifier: PWThumbCell.reuseIdentifier)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collectionView)

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
}

extension PWSelectedThumbStrip: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PWThumbCell.reuseIdentifier,
                                                      for: indexPath) as! PWThumbCell
        let item = items[indexPath.item]
        cell.configure(item: item, imageManager: imageManager)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let item = items[indexPath.item]
        guard item.canJump else {
            // 被当前筛选排除掉的项，点了没反应，由外面提示
            return
        }
        onSelect?(item.id)
    }
}

/// 缩略图条里的一格。
private final class PWThumbCell: UICollectionViewCell {
    static let reuseIdentifier = "PWThumbCell"

    private let imageView = UIImageView()
    private let videoBadge = UIImageView()
    private let dimOverlay = UIView()
    private var requestID: PHImageRequestID = PHInvalidImageRequestID
    private weak var requestManager: PHImageManager?
    private var representedID: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(item: PWSelectedThumbItem, imageManager: PHImageManager?) {
        representedID = item.id
        layer.borderWidth = item.isCurrent ? 2 : 0
        layer.borderColor = UIColor.white.cgColor
        layer.cornerRadius = 6
        clipsToBounds = true
        // 已取消的项半透明显示，但不从条里移除，避免格子位置乱跳
        dimOverlay.isHidden = item.isSelected
        alpha = item.canJump ? 1 : 0.4
        videoBadge.isHidden = !item.isVideo

        guard let imageManager else { return }
        requestManager = imageManager
        if requestID != PHInvalidImageRequestID {
            imageManager.cancelImageRequest(requestID)
        }
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let side = Self.estimatedSide * scale
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        requestID = imageManager.requestImage(for: item.asset,
                                              targetSize: CGSize(width: side, height: side),
                                              contentMode: .aspectFill,
                                              options: options) { [weak self] image, _ in
            guard let self, let image, self.representedID == item.id else { return }
            self.imageView.image = image
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        if requestID != PHInvalidImageRequestID {
            requestManager?.cancelImageRequest(requestID)
            requestID = PHInvalidImageRequestID
        }
        imageView.image = nil
        representedID = nil
        alpha = 1
    }

    private static let estimatedSide: CGFloat = 48

    private func setupViews() {
        contentView.backgroundColor = .tertiarySystemFill

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(imageView)

        videoBadge.image = UIImage(systemName: "play.fill")
        videoBadge.tintColor = .white
        videoBadge.contentMode = .scaleAspectFit
        videoBadge.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(videoBadge)

        dimOverlay.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        dimOverlay.isHidden = true
        dimOverlay.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(dimOverlay)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            dimOverlay.topAnchor.constraint(equalTo: contentView.topAnchor),
            dimOverlay.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            dimOverlay.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            dimOverlay.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            videoBadge.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 3),
            videoBadge.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),
            videoBadge.widthAnchor.constraint(equalToConstant: 9),
            videoBadge.heightAnchor.constraint(equalToConstant: 9)
        ])
    }
}
