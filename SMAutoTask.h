#import <Foundation/Foundation.h>

// 汽水金手指·核心任务：
//   第一步：播放页识别「免」字入口（如「免费听13天」），点它；
//   第二步：弹出的畅听弹窗里识别「第N天畅听」绿色卡片，点它；广告秒过后
//           弹窗刷新成第 N+1 天，继续点，直到 30 天。
@interface SMAutoTask : NSObject

+ (instancetype)sharedTask;

- (void)start;   // 开启识别循环
- (void)stop;    // 停止识别循环

@end
