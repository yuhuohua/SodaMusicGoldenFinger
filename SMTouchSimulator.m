#import "SMTouchSimulator.h"

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "SMLog.h"
#include <math.h>

/*
 * 私有 API 只做「声明」：ObjC 动态派发，声明后即可编译；全部调用前
 * respondsToSelector 判断 + @try/@catch 包住，iOS 版本差异不会崩。
 */
@interface UITouch (SMSimPrivate)
- (id)initWithPoint:(CGPoint)point;
- (void)setPhase:(UITouchPhase)phase;
- (void)setTapCount:(NSUInteger)tapCount;
- (void)setWindow:(UIWindow *)window;
- (void)setView:(UIView *)view;
- (void)setIsTap:(BOOL)isTap;
- (void)setTimestamp:(NSTimeInterval)timestamp;
- (void)_setLocationInWindow:(CGPoint)location resetPrevious:(BOOL)resetPrevious;
@end

@interface UIEvent (SMSimPrivate)
- (void)_addTouch:(UITouch *)touch forDelayedDelivery:(BOOL)delayed;
- (void)_addTouch:(UITouch *)touch;
- (void)_clearTouches;
@end

@interface UIApplication (SMSimPrivate)
- (UIEvent *)_touchesEvent;
@end

// 悬浮球 UI 的 tag 范围（命中测试时跳过自己的球，避免自己点自己）
static const NSInteger SMHUDTagMin = 0x534D00;
static const NSInteger SMHUDTagMax = 0x534D5F;

static BOOL SMIsHUD(UIView *v) {
    UIView *cur = v;
    while (cur) {
        if (cur.tag >= SMHUDTagMin && cur.tag <= SMHUDTagMax) return YES;
        cur = cur.superview;
    }
    return NO;
}

static NSArray<UIWindow *> *SMSimWindows(void) {
    UIApplication *app = [UIApplication sharedApplication];
    NSMutableArray<UIWindow *> *arr = [NSMutableArray array];
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in app.connectedScenes) {
            if (scene.activationState != UISceneActivationStateForegroundActive) continue;
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (!w.hidden && w.alpha > 0.01 && ![arr containsObject:w]) [arr addObject:w];
            }
        }
    }
    for (UIWindow *w in app.windows) {
        if (!w.hidden && w.alpha > 0.01 && ![arr containsObject:w]) [arr addObject:w];
    }
    [arr sortUsingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
        if (a.windowLevel > b.windowLevel) return NSOrderedAscending;
        if (a.windowLevel < b.windowLevel) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    return arr;
}

static void SMKVCSet(id obj, NSString *key, id value) {
    if (!obj || !key || !value) return;
    @try { [obj setValue:value forKey:key]; }
    @catch (NSException *e) { (void)e; }
}

static void SMSetPhase(UITouch *touch, UITouchPhase phase) {
    @try {
        if ([touch respondsToSelector:@selector(setPhase:)]) [touch setPhase:phase];
    } @catch (NSException *e) { (void)e; }
    SMKVCSet(touch, @"_phase", @(phase));
    SMKVCSet(touch, @"phase", @(phase));
}

@interface SMTouchSimulator ()
+ (UIView *)hitViewAtScreenPoint:(CGPoint)screenPoint window:(UIWindow **)outWindow local:(CGPoint *)outLocal;
+ (NSString *)directResponderTapOnView:(UIView *)hit point:(CGPoint)local window:(UIWindow *)window;
@end

@implementation SMTouchSimulator

#pragma mark - 命中测试

+ (UIView *)hitViewAtScreenPoint:(CGPoint)screenPoint window:(UIWindow **)outWindow local:(CGPoint *)outLocal {
    for (UIWindow *w in SMSimWindows()) {
        CGPoint p = CGPointMake(screenPoint.x - w.frame.origin.x,
                                screenPoint.y - w.frame.origin.y);
        if (!CGRectContainsPoint(w.bounds, p)) continue;
        UIView *hit = nil;
        @try { hit = [w hitTest:p withEvent:nil]; }
        @catch (NSException *e) { (void)e; }
        if (!hit || SMIsHUD(hit)) continue;
        if (outWindow) *outWindow = w;
        if (outLocal) *outLocal = p;
        return hit;
    }
    return nil;
}

#pragma mark - 主通道：合成 UITouch/UIEvent → sendEvent:

+ (NSString *)sendTapAtScreenPoint:(CGPoint)screenPoint {
    if (![NSThread isMainThread]) {
        __block NSString *result = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{
            result = [self sendTapAtScreenPoint:screenPoint];
        });
        return result ?: @"✗ 触摸失败(非主线程)";
    }

    UIWindow *window = nil;
    CGPoint local = screenPoint;
    UIView *hit = [self hitViewAtScreenPoint:screenPoint window:&window local:&local];
    if (!hit || !window) return @"✗ 触摸失败(命中为空)";

    NSString *hitClass = NSStringFromClass([hit class]);
    NSTimeInterval ts = [[NSProcessInfo processInfo] systemUptime];

    // ---- 1. 构造 UITouch ----
    UITouch *touch = nil;
    @try {
        if ([UITouch instancesRespondToSelector:@selector(initWithPoint:)]) {
            touch = [[UITouch alloc] initWithPoint:local];
        }
    } @catch (NSException *e) { touch = nil; }
    if (!touch) touch = [[UITouch alloc] init];
    if (!touch) return @"✗ 触摸失败(UITouch 构造失败)";

    @try { if ([touch respondsToSelector:@selector(setWindow:)]) [touch setWindow:window]; } @catch (NSException *e) { (void)e; }
    @try { if ([touch respondsToSelector:@selector(setView:)]) [touch setView:hit]; } @catch (NSException *e) { (void)e; }
    @try { if ([touch respondsToSelector:@selector(setTapCount:)]) [touch setTapCount:1]; } @catch (NSException *e) { (void)e; }
    @try { if ([touch respondsToSelector:@selector(setIsTap:)]) [touch setIsTap:YES]; } @catch (NSException *e) { (void)e; }
    @try { if ([touch respondsToSelector:@selector(setTimestamp:)]) [touch setTimestamp:ts]; } @catch (NSException *e) { (void)e; }
    @try {
        if ([touch respondsToSelector:@selector(_setLocationInWindow:resetPrevious:)]) {
            [touch _setLocationInWindow:local resetPrevious:YES];
        }
    } @catch (NSException *e) { (void)e; }

    NSValue *ptValue = [NSValue valueWithCGPoint:local];
    SMKVCSet(touch, @"_window", window);
    SMKVCSet(touch, @"_view", hit);
    SMKVCSet(touch, @"_tapCount", @(1));
    SMKVCSet(touch, @"_isTap", @(YES));
    SMKVCSet(touch, @"_timestamp", @(ts));
    SMKVCSet(touch, @"_locationInWindow", ptValue);
    SMKVCSet(touch, @"_previousLocationInWindow", ptValue);
    SMKVCSet(touch, @"_phase", @(UITouchPhaseBegan));
    SMKVCSet(touch, @"_sendEventType", @(0));
    SMSetPhase(touch, UITouchPhaseBegan);

    BOOL windowOK = NO, viewOK = NO, locOK = NO, phaseOK = NO;
    @try {
        windowOK = (touch.window == window);
        viewOK = (touch.view != nil);
        CGPoint check = [touch locationInView:window];
        locOK = (fabs(check.x - local.x) < 2.0 && fabs(check.y - local.y) < 2.0);
        phaseOK = (touch.phase == UITouchPhaseBegan);
    } @catch (NSException *e) { (void)e; }

    // ---- 2. 构造 UIEvent（复用系统 _touchesEvent）----
    UIApplication *app = [UIApplication sharedApplication];
    UIEvent *event = nil;
    NSString *eventSource = @"none";
    if ([app respondsToSelector:@selector(_touchesEvent)]) {
        @try {
            event = [app _touchesEvent];
            if (event) eventSource = @"_touchesEvent";
        } @catch (NSException *e) { event = nil; }
    }
    if (!event) return [self directResponderTapOnView:hit point:local window:window];

    if ([event respondsToSelector:@selector(_clearTouches)]) {
        @try { [event _clearTouches]; } @catch (NSException *e) { (void)e; }
    }

    BOOL added = NO;
    if ([event respondsToSelector:@selector(_addTouch:forDelayedDelivery:)]) {
        @try { [event _addTouch:touch forDelayedDelivery:NO]; added = YES; } @catch (NSException *e) { (void)e; }
    }
    if (!added && [event respondsToSelector:@selector(_addTouch:)]) {
        @try { [event _addTouch:touch]; added = YES; } @catch (NSException *e) { (void)e; }
    }
    if (!added) {
        @try {
            NSMutableSet *set = [NSMutableSet setWithObject:touch];
            [event setValue:set forKey:@"_touches"];
            added = YES;
        } @catch (NSException *e) { (void)e; }
    }
    SMKVCSet(event, @"_type", @(UIEventTypeTouches));
    SMKVCSet(event, @"_timestamp", @(ts));

    BOOL touchesOK = NO;
    @try { touchesOK = ([[event allTouches] count] > 0); } @catch (NSException *e) { (void)e; }
    if (!touchesOK) {
        NSString *direct = [self directResponderTapOnView:hit point:local window:window];
        return [NSString stringWithFormat:@"%@ (事件未挂触摸 源:%@)", direct ?: @"✗ 触摸失败", eventSource];
    }

    // ---- 3. 按下 ----
    BOOL sentDown = NO, sentUp = NO;
    @try { [app sendEvent:event]; sentDown = YES; }
    @catch (NSException *e) { SMLogf(@"[SMGF] sendEvent(down) 异常: %@", e.reason); }

    // ---- 4. 抬起 ----
    SMSetPhase(touch, UITouchPhaseEnded);
    @try {
        if ([touch respondsToSelector:@selector(_setLocationInWindow:resetPrevious:)]) {
            [touch _setLocationInWindow:local resetPrevious:NO];
        }
    } @catch (NSException *e) { (void)e; }
    SMKVCSet(touch, @"_locationInWindow", ptValue);
    SMKVCSet(touch, @"_timestamp", @(ts + 0.05));
    @try {
        if ([event respondsToSelector:@selector(_clearTouches)]) [event _clearTouches];
        if ([event respondsToSelector:@selector(_addTouch:forDelayedDelivery:)])
            [event _addTouch:touch forDelayedDelivery:NO];
        SMKVCSet(event, @"_type", @(UIEventTypeTouches));
        [app sendEvent:event];
        sentUp = YES;
    } @catch (NSException *e) { SMLogf(@"[SMGF] sendEvent(up) 异常: %@", e.reason); }
    @try {
        if ([event respondsToSelector:@selector(_clearTouches)]) [event _clearTouches];
    } @catch (NSException *e) { (void)e; }

    NSString *diag = [NSString stringWithFormat:
        @"触摸%@(%.0f,%.0f) 命中:%@ [下:%d 上:%d win:%d view:%d loc:%d phase:%d 源:%@ add:%@]",
        (sentDown && sentUp) ? @"已发" : @"异常",
        screenPoint.x, screenPoint.y, hitClass,
        sentDown, sentUp, windowOK, viewOK, locOK, phaseOK, eventSource,
        added ? @"yes" : @"no"];
    SMLogf(@"[SMGF] %@", diag);
    return (sentDown && sentUp) ? diag : [NSString stringWithFormat:@"✗ %@", diag];
}

#pragma mark - 兜底：直接调用响应链 touchesBegan/Ended

+ (NSString *)directResponderTapOnView:(UIView *)hit point:(CGPoint)local window:(UIWindow *)window {
    UITouch *touch = [[UITouch alloc] init];
    SMKVCSet(touch, @"_window", window);
    SMKVCSet(touch, @"_view", hit);
    SMKVCSet(touch, @"_locationInWindow", [NSValue valueWithCGPoint:local]);
    SMKVCSet(touch, @"_previousLocationInWindow", [NSValue valueWithCGPoint:local]);
    SMKVCSet(touch, @"_tapCount", @(1));
    SMSetPhase(touch, UITouchPhaseBegan);
    NSSet *set = [NSSet setWithObject:touch];

    SEL endSel = @selector(touchesEnded:withEvent:);
    IMP baseIMP = [UIView instanceMethodForSelector:endSel];

    UIView *v = hit;
    NSInteger fired = 0;
    for (int i = 0; i < 14 && v; i++, v = v.superview) {
        IMP imp = [[v class] instanceMethodForSelector:endSel];
        if (imp == baseIMP && ![v isKindOfClass:[UIControl class]]) continue;
        @try {
            SMSetPhase(touch, UITouchPhaseBegan);
            [v touchesBegan:set withEvent:nil];
            SMSetPhase(touch, UITouchPhaseEnded);
            [v touchesEnded:set withEvent:nil];
            fired++;
        } @catch (NSException *e) { (void)e; }
    }
    if (fired > 0) {
        return [NSString stringWithFormat:@"响应链直触 x%ld 命中:%@",
                (long)fired, NSStringFromClass([hit class])];
    }
    return [NSString stringWithFormat:@"✗ 响应链无处理者 命中:%@", NSStringFromClass([hit class])];
}

@end
