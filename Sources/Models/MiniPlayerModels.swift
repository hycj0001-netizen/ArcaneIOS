import Foundation

/// 详情页下滑小窗播放（对应 `detail_pull_play`）与画中画徽章（对应 `PipBadgeOverlay`）。
enum MiniPlayerTools {
    /// 触发小窗的下拉距离阈值（点）。
    static let pullThreshold: CGFloat = 120

    /// 下拉是否触发小窗：开关开启 + 下拉距离超阈值 + 向下拉。
    static func shouldOpen(enabled: Bool, pullDistance: CGFloat, isScrollingDown: Bool) -> Bool {
        enabled && isScrollingDown && pullDistance >= pullThreshold
    }

    /// 小窗标题：片名 + 集名（过长截断）。
    static func badgeText(title: String, episode: String, maxLength: Int = 24) -> String {
        let s = episode.isEmpty ? title : "\(title) · \(episode)"
        guard s.count > maxLength else { return s }
        return String(s.prefix(maxLength - 1)) + "…"
    }

    /// 画中画是否可用：系统支持 + 有可播放地址 + 非直播（这里用标志位抽象）。
    static func pipAvailable(systemSupported: Bool, hasURL: Bool, isLive: Bool) -> Bool {
        systemSupported && hasURL && !isLive
    }

    /// 小窗尺寸（宽高比 16:9）。
    static func size(width: CGFloat) -> CGSize {
        CGSize(width: width, height: width * 9 / 16)
    }
}
