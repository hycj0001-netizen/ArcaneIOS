# M2 解码内核：MobileVLCKit（libvlc，LGPL v2.1），用于播放 AVPlayer 原生不支持的封装格式
# （MKV / FLV / AVI / TS / RMVB 等，对应原 APK 的 libmpv + FFmpeg 解码层）。
#
# 用法（macOS，XcodeGen 生成工程后执行）：
#   cd ArcaneIOS && pod install --repo-update
# 生成 ArcaneIOS.xcworkspace，打开它构建即可（不要再用 xcodeproj）。
#
# 注意：MobileVLCKit 3.7.5 预编译包约 222 MB（含模拟器切片），首次 pod install 需下载并缓存。
# 若暂时不需要 M2 解码，可跳过 pod install：代码里 `#if canImport(MobileVLCKit)` 会自动走降级路径。

platform :ios, '16.0'
use_frameworks!

target 'ArcaneIOS' do
  pod 'MobileVLCKit', '~> 3.7.5'
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '16.0'
      config.build_settings['ENABLE_BITCODE'] = 'NO'
    end
  end
end
