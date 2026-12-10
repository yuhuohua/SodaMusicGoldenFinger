#import <Foundation/Foundation.h>

extern NSString * const SMRuntimeStateDidChangeNotification;

// 脚本运行状态（开 / 关），跨 tick 共享，悬浮球点击切换。
@interface SMRuntimeState : NSObject

+ (BOOL)isRunning;
+ (void)setRunning:(BOOL)running;
+ (void)toggle;

@end
