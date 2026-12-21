import SwiftUI

/// 全局海报样式设置（对应 `PosterMode` / `PosterPetal`），供首页 VideoCard 读取。
/// 通过 @AppStorage 的 same key 与媒体库联动。
struct PosterStyleKey {
    static let storage = "arcane.posterStyle"
}
