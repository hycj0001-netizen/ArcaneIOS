import Foundation

/// 投屏设备（对应 `PlaybackCastingKt`）：AVPlayer 的 AirPlay 设备列表抽象。
struct CastingDevice: Identifiable, Hashable {
    let id: String
    let name: String
    let kind: String
}

/// 投屏纯逻辑（不依赖 AVFoundation，可单测）。
enum CastingTools {
    /// 设备展示名：空名称回退为「未知设备」。
    static func displayName(_ name: String) -> String {
        let s = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "未知设备" : s
    }

    /// 设备去重（按 id），保持首次出现顺序。
    static func dedupe(_ devices: [CastingDevice]) -> [CastingDevice] {
        var seen = Set<String>()
        return devices.filter { seen.insert($0.id).inserted }
    }

    /// 该片源是否可投屏：光盘镜像（ISO/ISO9660）不可 DLNA 投屏，返回 false。
    static func canCast(url: String) -> Bool {
        let lower = url.lowercased()
        if lower.hasSuffix(".iso") || lower.contains("bluray") || lower.contains("bdmv") { return false }
        return lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("file://")
    }

    /// 设备类型可读化。
    static func kindLabel(_ raw: String) -> String {
        switch raw.lowercased() {
        case "airplay", "airplayvideo": return "AirPlay"
        case "dlna", "upnp": return "DLNA"
        default: return raw.isEmpty ? "投屏设备" : raw
        }
    }
}
