#import <Foundation/Foundation.h>

// 汽水金手指 · 日志
// 正式版（-DSM_OFFICIAL_BUILD=1）完全不写日志；带日志版写入 /tmp/SodaMusicGoldenFinger.log
#define SMLogf(...) [SMLog log:__VA_ARGS__]

@interface SMLog : NSObject

+ (NSString *)logFilePath;
+ (void)log:(NSString *)format, ...;
+ (NSString *)recentText;
+ (void)clear;

@end
