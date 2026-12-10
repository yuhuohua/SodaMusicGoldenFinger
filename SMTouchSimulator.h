#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// 进程内合成真实触摸：自造 UITouch + UIEvent → [UIApplication sendEvent:]，
// 不依赖系统注入权限，适配各种自绘页面。必须在主线程调用。
// 返回诊断串（可直接打日志）。
@interface SMTouchSimulator : NSObject

+ (NSString *)sendTapAtScreenPoint:(CGPoint)screenPoint;

@end
