import Foundation

/// 播放器手势控制（对应 `PlayerScreenKt` 的左右滑倍速、上下滑亮度/音量、双击跳转）。
enum GestureTools {
    /// 水平滑动区域：左半屏调倍速，右半屏调进度（这里抽象为倍速）。
    static func horizontalAction(startX: CGFloat, screenWidth: CGFloat) -> String {
        startX < screenWidth / 2 ? "speed" : "seek"
    }

    /// 音量变化：上下滑动 dy（负=上滑=增大），步长 0.005/pt，钳制 0~1。
    static func volume(from initial: Double, dy: CGFloat) -> Double {
        min(1, max(0, initial - Double(dy) * 0.005))
    }

    /// 亮度变化（同音量逻辑）。
    static func brightness(from initial: Double, dy: CGFloat) -> Double {
        volume(from: initial, dy: dy)
    }

    /// 双击侧边跳转：左 1/3 后退 10s，右 1/3 前进 10s，中间暂停。
    static func doubleTapAction(x: CGFloat, screenWidth: CGFloat) -> String {
        if x < screenWidth / 3 { return "back10" }
        if x > screenWidth * 2 / 3 { return "forward10" }
        return "togglePlay"
    }

    /// 长按倍速恢复后的倍率。
    static func releaseSpeed(longPressSpeed: Double) -> Double { 1.0 }

    /// 跳转时间钳制。
    static func seekTime(current: Double, delta: Double, duration: Double) -> Double {
        guard duration > 0 else { return max(0, current + delta) }
        return min(duration, max(0, current + delta))
    }
}
