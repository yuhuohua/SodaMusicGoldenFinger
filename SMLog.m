#import "SMLog.h"

#import <UIKit/UIKit.h>
#include <fcntl.h>
#include <unistd.h>
#include <pthread.h>
#include <stdarg.h>
#include <sys/time.h>
#include <time.h>

static NSString * const SMLogPath = @"/tmp/SodaMusicGoldenFinger.log";
static NSMutableArray<NSString *> *sMemoryLines = nil;
static pthread_mutex_t sLock = PTHREAD_MUTEX_INITIALIZER;

@implementation SMLog

+ (NSString *)logFilePath {
    return SMLogPath;
}

+ (void)log:(NSString *)format, ... {
#ifdef SM_OFFICIAL_BUILD
    // 正式版：完全不写日志（不落盘也不 NSLog），省电且不留痕迹。
    (void)format;
    return;
#endif
    if (!format) return;
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    struct timeval tv;
    gettimeofday(&tv, NULL);
    struct tm tmv;
    localtime_r(&tv.tv_sec, &tmv);
    NSString *line = [NSString stringWithFormat:
                      @"%02d:%02d:%02d.%03d [%d] %@",
                      tmv.tm_hour, tmv.tm_min, tmv.tm_sec, (int)(tv.tv_usec / 1000),
                      (int)getpid(), msg];

    NSLog(@"[SMGF] %@", msg);

    pthread_mutex_lock(&sLock);
    if (!sMemoryLines) sMemoryLines = [NSMutableArray array];
    [sMemoryLines addObject:line];
    if (sMemoryLines.count > 800) {
        [sMemoryLines removeObjectsInRange:
         NSMakeRange(0, sMemoryLines.count - 800)];
    }
    pthread_mutex_unlock(&sLock);

    const char *path = [SMLogPath fileSystemRepresentation];
    int fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0) {
        NSData *data = [[line stringByAppendingString:@"\n"]
                        dataUsingEncoding:NSUTF8StringEncoding];
        if (data) (void)write(fd, data.bytes, data.length);
        close(fd);
    }
}

+ (NSString *)recentText {
    NSData *data = [NSData dataWithContentsOfFile:SMLogPath];
    if (!data) {
        pthread_mutex_lock(&sLock);
        NSString *fallback = [sMemoryLines componentsJoinedByString:@"\n"] ?: @"";
        pthread_mutex_unlock(&sLock);
        return fallback;
    }
    NSString *all = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
    NSArray<NSString *> *lines = [all componentsSeparatedByString:@"\n"];
    NSInteger n = MIN((NSInteger)lines.count, 400);
    if (n <= 0) return @"";
    NSArray *tail = [lines subarrayWithRange:NSMakeRange(lines.count - n, n)];
    return [tail componentsJoinedByString:@"\n"];
}

+ (void)clear {
    pthread_mutex_lock(&sLock);
    [sMemoryLines removeAllObjects];
    pthread_mutex_unlock(&sLock);
    const char *path = [SMLogPath fileSystemRepresentation];
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) close(fd);
}

@end
