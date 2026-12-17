#import "NodeRunner.h"
#import <NodeMobile/NodeMobile.h>

#include <stdlib.h>
#include <string.h>

@implementation NodeRunner

// Node 的 libuv 要求 argv 指向的字符串位于连续内存（官方样例做法）。
+ (void)startEngineWithArguments:(NSArray<NSString *> *)arguments {
    if (arguments.count == 0) { return; }

    size_t bufferSize = 0;
    for (NSString *arg in arguments) {
        const char *c = arg.UTF8String;
        if (c == NULL) { continue; }
        bufferSize += strlen(c) + 1;
    }
    if (bufferSize == 0) { return; }

    char *argsBuffer = (char *)calloc(bufferSize, sizeof(char));
    if (argsBuffer == NULL) { return; }
    char **argv = (char **)calloc(arguments.count, sizeof(char *));
    if (argv == NULL) {
        free(argsBuffer);
        return;
    }

    char *cursor = argsBuffer;
    int argc = 0;
    for (NSString *arg in arguments) {
        const char *c = arg.UTF8String;
        if (c == NULL) { continue; }
        size_t len = strlen(c);
        memcpy(cursor, c, len + 1);
        argv[argc++] = cursor;
        cursor += len + 1;
    }

    if (argc > 0) {
        node_start(argc, argv);
    }

    free(argv);
    free(argsBuffer);
}

@end
