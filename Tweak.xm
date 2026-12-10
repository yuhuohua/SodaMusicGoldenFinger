#import <UIKit/UIKit.h>

// 汽水金手指 —— 汽水音乐注入插件
// 目标进程：com.soda.music（汽水音乐 iOS）
// 后续在这里加 hook / 功能。

%ctor {
    @autoreleasepool {
        NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
        NSLog(@"[SodaMusicTweak] loaded in %@", bid);

        if ([bid isEqualToString:@"com.soda.music"]) {
            // 仅注入汽水音乐本体，其它进程不做任何事
            NSLog(@"[SodaMusicTweak] attached to 汽水音乐");
        }
    }
}
