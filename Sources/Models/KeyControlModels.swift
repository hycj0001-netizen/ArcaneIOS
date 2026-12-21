import Foundation

/// 播放器按键控制（对应 `KeyControl`）：外接键盘/遥控的快进快退步长。
enum KeyControlTools {
    /// 短按左右方向键的跳转步长（秒）。
    static func seekStep(key: String) -> Double? {
        switch key {
        case "left", "right": return 5
        case "up", "down": return 10
        default: return nil
        }
    }

    /// 音量键步长（0~1）。
    static func volumeStep(key: String) -> Double? {
        switch key {
        case "volumeUp": return 0.05
        case "volumeDown": return -0.05
        default: return nil
        }
    }

    /// 把跳转步长钳制在视频时长范围内。
    static func clampedSeek(current: Double, delta: Double, duration: Double) -> Double {
        guard duration > 0 else { return max(0, current + delta) }
        return min(duration, max(0, current + delta))
    }
}
