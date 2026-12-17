# ArcaneIOS — Arcane mod 1.0.60beta107 的 iOS 重写版

用 SwiftUI 复刻 `Arcane mod 1.0.60beta107`（原包 `com.arcane.android.betamod2`）的界面与功能。
Android 原包是 Jetpack Compose + Media3/MPV + Node + Chaquopy Python 的 FongMi 系原生应用，
APK 无法机械转成 IPA，因此这里逐模块用 iOS 原生实现等价功能。

## 当前进度

- [x] M0 工程骨架：XcodeGen 工程、SwiftUI 四 Tab 骨架、订阅增删（本地持久化）、App 图标
- [x] GitHub Actions（macos-15 runner）自动归档并产出未签名 `ArcaneIOS-unsigned.ipa`
- [ ] M1 订阅配置解析（TVBox / FongMi JSON：sites、lives、parses、doh、wallpaper、spider）
- [ ] M1 首页/分类/搜索/详情/选集（对应 APK 首页与搜索界面）
- [ ] M1 播放：AVPlayer + 自定义控制层、字幕、倍速、记住进度、画中画、后台音频
- [ ] M2 解码增强：KSPlayer / VLCKit / libmpv xcframework
- [ ] M3 JS/PY 源运行时、直播、弹幕、多仓
- [ ] M4 对齐 beta107 mod 行为（MPV 进度同步、长按删除、网盘封面、TMDB）

## 构建

本地需要 macOS + Xcode 15+：

```bash
brew install xcodegen
cd ArcaneIOS
xcodegen generate
open ArcaneIOS.xcodeproj
```

云端（GitHub Actions）：仓库根目录包含 `ArcaneIOS/`，push 到 `main` 或在 Actions 页手动触发
`iOS Build`，完成后在 Artifacts 下载 `ArcaneIOS-unsigned-ipa`。

未签名 IPA 在 iPhone 上用 Sideloadly / AltStore / TrollStore 等以个人 Apple ID 重签安装。
之后可在 workflow 里加可选签名步骤（证书 p12 + provisioning profile 放 GitHub Secrets）。

## 目录

- `Sources/ArcaneIOSApp.swift` 入口
- `Sources/AppState.swift` 全局状态与订阅存储
- `Sources/RootView.swift` 首页 / 直播 / 搜索 / 我的
- `Resources/Assets.xcassets` 图标与主题色
- `project.yml` XcodeGen 工程定义
- `.github/workflows/ios.yml` 云端构建
