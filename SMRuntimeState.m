#import "SMRuntimeState.h"
#import "SMLog.h"

NSString * const SMRuntimeStateDidChangeNotification = @"com.huohua.sodamusic.runtimeStateDidChange";

static BOOL sRunning = NO;

@implementation SMRuntimeState

+ (BOOL)isRunning {
    return sRunning;
}

+ (void)setRunning:(BOOL)running {
    if (sRunning == running) return;
    sRunning = running;
    SMLogf(@"[SMGF] 运行状态 -> %@", running ? @"开" : @"关");
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter]
            postNotificationName:SMRuntimeStateDidChangeNotification object:nil];
    });
}

+ (void)toggle {
    [self setRunning:!sRunning];
}

@end
