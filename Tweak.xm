#import <UIKit/UIKit.h>
#import "SMFloatingBall.h"
#import "SMLog.h"

// 汽水金手指 · 入口
// 仅在汽水音乐（com.soda.music）进程里挂悬浮球 + 运行识别循环。
// 插件仅注入使用，不在「设置」插件列表显示（不装 PreferenceLoader 面板）。

%ctor {
    @autoreleasepool {
        NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
        if (![bid isEqualToString:@"com.soda.music"]) return;

        SMLogf(@"[SMGF] 插件已注入汽水音乐 · v1.0.0");

        // 等 App 建好 window / scene 再挂球
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [SMFloatingBall attachInApp];
        });
    }
}
