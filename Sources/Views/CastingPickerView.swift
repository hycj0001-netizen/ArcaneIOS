import SwiftUI
import AVKit

/// AirPlay/投屏选择器（对应 `PlaybackCastingKt`）：AVRoutePickerView 的 SwiftUI 包装。
struct CastingPickerView: UIViewRepresentable {
    /// 按钮 tint 颜色。
    var tintColor: UIColor = .white

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = tintColor
        picker.activeTintColor = tintColor
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tintColor
        uiView.activeTintColor = tintColor
    }
}
