import CoreGraphics

/// 网格列数与单元格边长的计算。
///
/// 抽成纯函数有两个原因：
/// 1. 规则集中在一处，列表页只负责把算出来的值塞给 layout；
/// 2. 不依赖 UIKit，可以进逻辑自检脚本跑断言。
enum PWGridMath {

    /// 配置允许的最小列数。1 列等于列表，组件不提供服务。
    static let minColumns = 2

    /// 配置允许的最大列数。再多每格不到 40pt，手指点不准也看不清。
    static let maxColumns = 16

    /// 单元格边长下限。低于 44pt 就不满足最小点击区域了。
    static let minItemWidth: CGFloat = 44

    /// 宽屏自动增列时，单元格的目标边长。
    /// iPhone 上受配置值约束用不到它，iPad / Catalyst 宽窗口才是主力。
    static let preferredItemWidth: CGFloat = 100

    /// 实际列数。
    ///
    /// 规则按优先级排：
    /// 1. 配置值先钳进 `minColumns...maxColumns`，挡住传 0 或 100 这种值；
    /// 2. 宽度够大时按 `preferredItemWidth` 自动补列，否则 iPad 上会被拉成 200pt 的大方块；
    /// 3. 再用 `minItemWidth` 封顶，防止极窄屏上配了 8 列、每格只有 30pt。
    static func columns(configured: Int, width: CGFloat, spacing: CGFloat) -> Int {
        let base = min(max(configured, minColumns), maxColumns)
        // 宽度还没算出来时（首帧之前）先按配置走
        guard width > 0 else { return base }

        let estimated = Int((width + spacing) / (preferredItemWidth + spacing))
        let wanted = max(base, estimated)

        let fitLimit = Int((width + spacing) / (minItemWidth + spacing))
        return max(minColumns, min(wanted, max(minColumns, fitLimit), maxColumns))
    }

    /// 单元格边长：按列数均分后向下取整。
    ///
    /// 取整而不是四舍五入，是为了让总宽永远不超过给定宽度——
    /// 多出来的零点几 pt 留在右边，比挤出屏幕外好。
    static func itemWidth(width: CGFloat, columns: Int, spacing: CGFloat) -> CGFloat {
        guard columns > 0 else { return 0 }
        return floor((width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
    }
}
