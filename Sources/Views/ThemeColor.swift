import SwiftUI

extension Color {
    /// 由 ARGB 十六进制构造颜色（对应 `ThemeUtil` 的 ARGB 主题色）。
    init(argb: UInt32) {
        let a = Double((argb >> 24) & 0xFF) / 255.0
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

extension ArcaneTheme {
    var accent: Color { Color(argb: accentARGB) }
    var background: Color { Color(argb: backgroundARGB) }
    var surface: Color { Color(argb: surfaceARGB) }
    var preferredScheme: ColorScheme { isLight ? .light : .dark }
}
