#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 嵌入式 CPython 3.13 运行时（底座来自 BieCuiLe iOS 的 serious_python 资产：
/// Python.framework + python.bundle（stdlib/site-packages/app）+ 106 个扩展模块 framework）。
/// Swift 侧通过 PythonRuntime.swift 调用；本类直接使用 CPython C API，不依赖 Flutter/Dart。
@interface ArcanePythonRuntime : NSObject

/// 启动解释器（只初始化一次，需在主线程调用）。成功返回 Python 版本串，失败返回 nil 并写 errorOut。
+ (nullable NSString *)startWithResourcePath:(NSString *)resourcePath
                                        error:(NSString *_Nullable *_Nullable)errorOut;

/// 在 GIL 保护下调用 app/arcane_bridge.py 的 call(key, path, ext, method, argsJSON)。
/// 成功返回 JSON 字符串；Python 抛异常时返回 nil 并在 errorOut 中给出异常文本。
+ (nullable NSString *)callWithKey:(NSString *)key
                              path:(NSString *)path
                               ext:(NSString *)ext
                            method:(NSString *)method
                          argsJSON:(NSString *)argsJSON
                             error:(NSString *_Nullable *_Nullable)errorOut;

@end

NS_ASSUME_NONNULL_END
