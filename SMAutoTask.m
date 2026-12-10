#import "SMAutoTask.h"
#import "SMScreenHelper.h"
#import "SMTouchSimulator.h"
#import "SMRuntimeState.h"
#import "SMLog.h"

#import <UIKit/UIKit.h>

// 悬浮球状态文字更新
NSString * const SMTaskStatusNotification = @"com.huohua.sodamusic.taskStatus";

static const NSTimeInterval kClickGap = 2.6;   // 两次点击最小间隔（等广告秒过 2~3s）
static const NSInteger kTargetDays = 30;       // 目标：点满 30 天
static const NSInteger kMaxClicks = 80;        // 硬上限，防死循环

static CGRect SMRectFrac(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1) {
    CGSize s = [SMScreenHelper screenSize];
    return CGRectMake(s.width * x0, s.height * y0,
                      s.width * (x1 - x0), s.height * (y1 - y0));
}

@interface SMAutoTask ()
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, assign) NSTimeInterval lastClickAt;
@property (nonatomic, assign) NSInteger clickCount;
@property (nonatomic, assign) NSInteger lastDay;
- (void)tick;
- (void)decide;
- (void)finishWithReason:(NSString *)reason;
@end

@implementation SMAutoTask

+ (instancetype)sharedTask {
    static SMAutoTask *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (void)start {
    if (self.timer) return;
    self.clickCount = 0;
    self.lastClickAt = 0;
    self.lastDay = 0;
    SMLogf(@"[SMGF] 任务启动");
    [self postStatus:@"已开启"];
    __weak SMAutoTask *weakSelf = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1.2 repeats:YES block:^(NSTimer *t) {
        (void)t;
        [weakSelf tick];
    }];
}

- (void)stop {
    if (!self.timer) return;
    [self.timer invalidate];
    self.timer = nil;
    SMLogf(@"[SMGF] 任务停止");
    [self postStatus:@"已关闭"];
}

- (void)postStatus:(NSString *)text {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter]
            postNotificationName:SMTaskStatusNotification
                          object:nil userInfo:@{@"text": text ?: @""}];
    });
}

#pragma mark - 每拍决策

- (void)tick {
    if (![SMRuntimeState isRunning]) { [self stop]; return; }
    if (self.busy) return;
    self.busy = YES;
    @try { [self decide]; }
    @catch (NSException *e) { SMLogf(@"[SMGF] decide 异常: %@", e.reason); }
    @finally { self.busy = NO; }
}

- (void)finishWithReason:(NSString *)reason {
    SMLogf(@"[SMGF] %@", reason);
    [self postStatus:reason];
    [SMRuntimeState setRunning:NO];
    [self stop];
}

- (BOOL)canClick {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    return (now - self.lastClickAt) >= kClickGap;
}

- (void)doClickAt:(CGPoint)pt note:(NSString *)note {
    self.lastClickAt = [NSDate timeIntervalSinceReferenceDate];
    self.clickCount++;
    SMLogf(@"[SMGF] 点击(%.0f,%.0f) %@ · 第%ld次", pt.x, pt.y, note, (long)self.clickCount);
    NSString *r = [SMTouchSimulator sendTapAtScreenPoint:pt];
    SMLogf(@"[SMGF] 结果: %@", r);
    [self postStatus:note];
}

- (void)decide {
    SMScreenHelper *h = [SMScreenHelper sharedHelper];
    CGSize ss = [SMScreenHelper screenSize];
    CGRect full = CGRectMake(0, 0, ss.width, ss.height);

    // ---------- 第二步优先：畅听弹窗 ----------
    // 弹窗一般覆盖屏幕下半部；整屏扫一遍找「第N天畅听」最稳（弹窗可能在独立 window 上）
    NSArray<SMBox *> *boxes = [h recognizeAllTextInROI:full];
    if (boxes.count == 0) { return; }

    NSMutableArray<SMBox *> *dayBoxes = [NSMutableArray array];      // 含 第N天畅听
    NSMutableArray<SMBox *> *claimedBoxes = [NSMutableArray array];  // 含 已领取
    NSMutableArray<SMBox *> *preclaimBoxes = [NSMutableArray array]; // 含 提前领 / 再看
    NSMutableArray<SMBox *> *unlockBoxes = [NSMutableArray array];   // 含 立即解锁

    NSRegularExpression *re = [NSRegularExpression
        regularExpressionWithPattern:@"第\\s*(\\d+)\\s*天\\s*畅听" options:0 error:nil];

    for (SMBox *b in boxes) {
        NSString *t = b.text ?: @"";
        if ([re firstMatchInString:t options:0 range:NSMakeRange(0, t.length)]) {
            [dayBoxes addObject:b];
        }
        if ([t rangeOfString:@"已领取"].location != NSNotFound) [claimedBoxes addObject:b];
        if ([t rangeOfString:@"提前领"].location != NSNotFound ||
            [t rangeOfString:@"再看"].location != NSNotFound) [preclaimBoxes addObject:b];
        if ([t rangeOfString:@"立即解锁"].location != NSNotFound) [unlockBoxes addObject:b];
    }

    // 从文本里抽天数
    NSInteger (^dayOf)(NSString *) = ^NSInteger(NSString *t) {
        NSTextCheckingResult *m = [re firstMatchInString:t options:0 range:NSMakeRange(0, t.length)];
        if (!m) return 0;
        return [[t substringWithRange:[m rangeAtIndex:1]] integerValue];
    };

    // 是否被「已领取」标记（同一张卡：x 接近且 y 接近）
    BOOL (^isClaimed)(SMBox *) = ^BOOL(SMBox *day) {
        CGPoint dc = [day center];
        for (SMBox *c in claimedBoxes) {
            CGPoint cc = [c center];
            if (fabs(cc.x - dc.x) < 90.0 && fabs(cc.y - dc.y) < 80.0) return YES;
        }
        return NO;
    };

    if (dayBoxes.count > 0) {
        // 计算弹窗里出现过的最大天数（含标题/已领取卡）
        NSInteger maxDay = 0;
        for (SMBox *day in dayBoxes) {
            NSInteger d = dayOf(day.text ?: @"");
            if (d > maxDay) maxDay = d;
        }

        // 优先：绿色可点卡（旁边有「提前领/再看」副标题，且未被已领取）
        SMBox *card = nil, *unlock = nil;
        NSInteger cardDay = 0;
        for (SMBox *day in dayBoxes) {
            if (isClaimed(day)) continue;
            NSString *t = day.text ?: @"";
            if ([t rangeOfString:@"立即解锁"].location != NSNotFound) { unlock = day; continue; }
            if ([t rangeOfString:@"提前享"].location != NSNotFound) continue; // 标题，跳过
            // 找它下方/附近的「提前领」副标题
            CGPoint dc = [day center];
            BOOL hasPreclaim = NO;
            for (SMBox *p in preclaimBoxes) {
                CGPoint pc = [p center];
                if (fabs(pc.x - dc.x) < 100.0 && pc.y > dc.y - 10.0 && pc.y < dc.y + 110.0) {
                    hasPreclaim = YES; break;
                }
            }
            if (hasPreclaim) { card = day; cardDay = dayOf(t); break; }
        }
        // 退而求其次：任一张未被领取、非标题、非解锁按钮的日卡
        if (!card) {
            for (SMBox *day in dayBoxes) {
                if (isClaimed(day)) continue;
                NSString *t = day.text ?: @"";
                if ([t rangeOfString:@"提前享"].location != NSNotFound) continue;
                if ([t rangeOfString:@"立即解锁"].location != NSNotFound) continue;
                card = day; cardDay = dayOf(t); break;
            }
        }
        // 再退：直接点底部「立即解锁 第N天畅听」
        if (!card && unlock) { card = unlock; cardDay = dayOf(unlock.text ?: @""); }

        if (card) {
            // 已满 30 天：第 31 天出现即收工
            if (cardDay > kTargetDays) {
                [self finishWithReason:[NSString stringWithFormat:@"已到第%ld天(>30)，收工", (long)cardDay]];
                return;
            }
            if (cardDay > 0) self.lastDay = cardDay;
            BOOL isLast = (cardDay >= kTargetDays);
            if ([self canClick]) {
                NSString *note = [NSString stringWithFormat:@"点第%ld天", (long)(cardDay > 0 ? cardDay : 0)];
                [self doClickAt:[card center] note:note];
                // 点到第 30 天这张卡，收工（广告秒过后即满 30 天）
                if (isLast) {
                    [self finishWithReason:[NSString stringWithFormat:@"已点第%ld天，收工", (long)cardDay]];
                }
            }
            return;
        }

        // 弹窗存在但当前无「未领取」的可点卡：
        //   - 最大天数 >= 30 → 已点满，收工
        //   - 否则（正处在广告返回/刷新间隙）→ 留在弹窗等待，绝不回头点「免」字，避免误触
        if (maxDay >= kTargetDays) {
            [self finishWithReason:[NSString stringWithFormat:@"已点满%ld天，收工", (long)maxDay]];
        }
        return;
    }

    // ---------- 第一步：播放页「免」字入口 ----------
    // 两个候选区域（用户框定）：右上角金币/搜索区、右下角「免费听13天」区
    if (![self canClick]) return;

    CGRect bottomROI = SMRectFrac(0.55, 0.74, 1.0, 0.95);
    CGRect topROI    = SMRectFrac(0.60, 0.02, 1.0, 0.14);

    SMBox *freeBox = [h findTextBox:@[@"免费听", @"免费"] inROI:bottomROI];
    if (!freeBox) freeBox = [h findTextBox:@[@"免费听", @"免费"] inROI:topROI];
    if (!freeBox) freeBox = [h findTextBox:@[@"免"] inROI:bottomROI];
    if (!freeBox) freeBox = [h findTextBox:@[@"免"] inROI:topROI];

    if (freeBox) {
        if (self.clickCount >= kMaxClicks) {
            SMLogf(@"[SMGF] 点击次数达上限，停止");
            [self postStatus:@"已达上限"];
            [SMRuntimeState setRunning:NO];
            [self stop];
            return;
        }
        [self doClickAt:[freeBox center] note:@"点免字入口"];
    }
}

@end
