#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// nodejs-mobile（NodeMobile.xcframework）启动桥，对应原 APK 的 libnode.so 启动。
/// 说明：整个 App 生命周期内只能启动一次 Node 运行时，结束后不支持重启。
@interface NodeRunner : NSObject

/// 在后台线程调用；arguments 形如 @[@"node", @"<...>/main.js", @"<packageDir>"]。
+ (void)startEngineWithArguments:(NSArray<NSString *> *)arguments;

@end

NS_ASSUME_NONNULL_END
