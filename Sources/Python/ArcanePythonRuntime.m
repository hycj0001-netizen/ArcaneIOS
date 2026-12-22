#import "ArcanePythonRuntime.h"
#import <os/log.h>

// 直接声明本工程用到的 CPython 3.13 C API（不引入 Python.h，避免头文件路径依赖）。
// 符号由嵌入的 Python.framework 提供（device arm64，Python 3.13.15）。
typedef struct _object PyObject;
typedef long Py_ssize_t;

extern int Py_IsInitialized(void);
extern void Py_Initialize(void);
extern void *PyEval_SaveThread(void);
extern int PyGILState_Ensure(void);
extern void PyGILState_Release(int state);
extern PyObject *PyImport_ImportModule(const char *name);
extern PyObject *PyObject_GetAttrString(PyObject *object, const char *name);
extern PyObject *PyObject_CallObject(PyObject *callable, PyObject *args);
extern PyObject *PyUnicode_FromString(const char *value);
extern const char *PyUnicode_AsUTF8(PyObject *unicode);
extern PyObject *PyTuple_New(Py_ssize_t size);
extern int PyTuple_SetItem(PyObject *tuple, Py_ssize_t pos, PyObject *item);
extern void Py_DecRef(PyObject *object);
extern void PyErr_Fetch(PyObject **type, PyObject **value, PyObject **traceback);
extern void PyErr_NormalizeException(PyObject **type, PyObject **value, PyObject **traceback);
extern void PyErr_Clear(void);
extern PyObject *PyObject_Str(PyObject *object);
extern const char *Py_GetVersion(void);

static PyObject *gCall = NULL;
static BOOL gStarted = NO;

/// 取当前 Python 异常并清掉；返回可读文本。
static NSString *ArcaneTakePythonError(void) {
    PyObject *ptype = NULL, *pvalue = NULL, *tb = NULL;
    PyErr_Fetch(&ptype, &pvalue, &tb);
    PyErr_NormalizeException(&ptype, &pvalue, &tb);
    NSString *message = @"Python 调用失败";
    if (pvalue) {
        PyObject *str = PyObject_Str(pvalue);
        if (str) {
            const char *c = PyUnicode_AsUTF8(str);
            if (c && c[0]) message = [NSString stringWithUTF8String:c] ?: message;
            Py_DecRef(str);
        }
    }
    if (ptype) Py_DecRef(ptype);
    if (pvalue) Py_DecRef(pvalue);
    if (tb) Py_DecRef(tb);
    PyErr_Clear();
    return message;
}

@implementation ArcanePythonRuntime

+ (nullable NSString *)startWithResourcePath:(NSString *)resourcePath
                                        error:(NSString *_Nullable *_Nullable)errorOut {
    @synchronized (self) {
        if (gStarted) return @"already";
        if (Py_IsInitialized()) {
            // 理论上不会走到（单例），保留保护
            gStarted = (gCall != NULL);
            return gStarted ? @"already" : nil;
        }
        NSString *appDir = [resourcePath stringByAppendingPathComponent:@"app"];
        NSString *stdlib = [resourcePath stringByAppendingPathComponent:@"stdlib"];
        NSString *sitePackages = [resourcePath stringByAppendingPathComponent:@"site-packages"];
        NSString *dynload = [stdlib stringByAppendingPathComponent:@"lib-dynload"];
        setenv("PYTHONHOME", resourcePath.fileSystemRepresentation, 1);
        setenv("PYTHONPATH", [@[appDir, sitePackages, stdlib, dynload] componentsJoinedByString:@":"].fileSystemRepresentation, 1);
        setenv("PYTHONDONTWRITEBYTECODE", "1", 1);
        setenv("PYTHONNOUSERSITE", "1", 1);
        setenv("PYTHONUNBUFFERED", "1", 1);
        setenv("LC_CTYPE", "UTF-8", 1);

        Py_Initialize();
        if (!Py_IsInitialized()) {
            if (errorOut) *errorOut = @"CPython 初始化失败";
            return nil;
        }
        NSString *version = [NSString stringWithUTF8String:Py_GetVersion()] ?: @"Python";
        os_log_t log = os_log_create("com.arcane.ios", "python");
        os_log(log, "CPython initialized: %{public}@", version);

        PyObject *module = PyImport_ImportModule("arcane_bridge");
        if (!module) {
            NSString *message = ArcaneTakePythonError();
            os_log(log, "arcane_bridge import failed: %{public}@", message);
            PyEval_SaveThread();
            if (errorOut) *errorOut = [NSString stringWithFormat:@"导入 arcane_bridge 失败：%@", message];
            return nil;
        }
        gCall = PyObject_GetAttrString(module, "call");
        Py_DecRef(module);
        if (!gCall) {
            NSString *message = ArcaneTakePythonError();
            PyEval_SaveThread();
            if (errorOut) *errorOut = [NSString stringWithFormat:@"找不到 arcane_bridge.call：%@", message];
            return nil;
        }
        gStarted = YES;
        PyEval_SaveThread();   // 让出 GIL，后续调用在各自线程里 PyGILState_Ensure/Release
        return version;
    }
}

+ (nullable NSString *)callWithKey:(NSString *)key
                              path:(NSString *)path
                               ext:(NSString *)ext
                            method:(NSString *)method
                          argsJSON:(NSString *)argsJSON
                             error:(NSString *_Nullable *_Nullable)errorOut {
    if (!gStarted || !gCall) {
        if (errorOut) *errorOut = @"Python 运行时尚未启动";
        return nil;
    }
    int gil = PyGILState_Ensure();
    PyObject *args = PyTuple_New(5);
    PyTuple_SetItem(args, 0, PyUnicode_FromString((key ?: @"").UTF8String));
    PyTuple_SetItem(args, 1, PyUnicode_FromString((path ?: @"").UTF8String));
    PyTuple_SetItem(args, 2, PyUnicode_FromString((ext ?: @"").UTF8String));
    PyTuple_SetItem(args, 3, PyUnicode_FromString((method ?: @"").UTF8String));
    PyTuple_SetItem(args, 4, PyUnicode_FromString((argsJSON ?: @"[]").UTF8String));
    PyObject *result = PyObject_CallObject(gCall, args);
    Py_DecRef(args);
    NSString *output = nil;
    if (!result) {
        NSString *message = ArcaneTakePythonError();
        if (errorOut) *errorOut = message;
    } else {
        const char *c = PyUnicode_AsUTF8(result);
        if (c) output = [NSString stringWithUTF8String:c];
        else if (errorOut) *errorOut = @"Python 返回值不是字符串";
        Py_DecRef(result);
    }
    PyGILState_Release(gil);
    return output;
}

@end
