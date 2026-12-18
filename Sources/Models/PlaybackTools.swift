import Foundation

/// 播放增强纯逻辑（对应 `PlayerScreenKt` 的自动下一集、跳过片头片尾、画面比例）。
enum PlaybackTools {
    /// 下一集下标；已是最后一集返回 nil。
    static func nextEpisodeIndex(current: Int, count: Int) -> Int? {
        let next = current + 1
        guard current >= 0, next < count else { return nil }
        return next
    }

    /// 是否应跳过片头：设置了片头秒数、当前进度落在片头区间内、且本次播放尚未跳过。
    static func shouldSkipIntro(current: Double, introSeconds: Double, alreadySkipped: Bool) -> Bool {
        guard !alreadySkipped, introSeconds > 0 else { return false }
        return current > 0.5 && current < introSeconds
    }

    /// 是否应跳到片尾（触发自动下一集）：设置了片尾秒数、时长有效、当前进度进入片尾区间、且尚未跳过。
    static func shouldSkipOutro(current: Double, duration: Double, outroSeconds: Double, alreadySkipped: Bool) -> Bool {
        guard !alreadySkipped, outroSeconds > 0, duration > 0 else { return false }
        // 片尾秒数不能大于等于视频时长，否则不生效
        guard outroSeconds < duration - 1 else { return false }
        return current >= duration - outroSeconds
    }

    /// 续播位置：已保存进度有效且未接近片尾时返回该进度，否则 nil（从头播放）。
    static func resumePosition(saved: Double, duration: Double) -> Double? {
        guard saved > 3 else { return nil }
        if duration > 30 && saved > duration - 5 { return nil }
        return saved
    }

    /// 把秒数格式化为 mm:ss 或 h:mm:ss。
    static func formatDuration(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

/// 画面比例模式（对应 `PlayerScreenKt` 的「画面比例」）。
enum AspectMode: String, CaseIterable, Identifiable {
    case fit
    case fill
    case stretch

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fit: return "适应屏幕"
        case .fill: return "铺满裁剪"
        case .stretch: return "拉伸"
        }
    }

    static func from(_ raw: String) -> AspectMode {
        AspectMode(rawValue: raw) ?? .fit
    }
}
