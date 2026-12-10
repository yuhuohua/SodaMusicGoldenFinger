#import "SMFloatingBall.h"
#import "SMRuntimeState.h"
#import "SMAutoTask.h"
#import "SMLog.h"

#import <UIKit/UIKit.h>

static const CGFloat SMBallSize = 54.0;
static const NSInteger SMBallTag = 0x534D10;    // 落在 SMTouchSimulator 的 HUD tag 区间内
static const NSInteger SMStatusTag = 0x534D11;

extern NSString * const SMTaskStatusNotification;

@interface SMFloatingBall ()
@property (nonatomic, strong) UIButton *ball;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, assign) BOOL attached;
@property (nonatomic, strong) NSTimer *hideTimer;
@property (nonatomic, assign) BOOL didRegister;
+ (instancetype)sharedInstance;
- (UIWindow *)hostWindow;
- (void)attachRetry:(NSInteger)attempt;
- (void)buildInWindow:(UIWindow *)w;
- (void)layoutStatusLabel;
- (void)refresh;
- (void)onTap;
- (void)onPan:(UIPanGestureRecognizer *)gesture;
- (void)postStatusText:(NSString *)text;
@end

@implementation SMFloatingBall

+ (instancetype)sharedInstance {
    static SMFloatingBall *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[self alloc] init]; });
    return instance;
}

+ (void)attachInApp {
    dispatch_async(dispatch_get_main_queue(), ^{
        SMFloatingBall *ball = [self sharedInstance];
        [ball attachRetry:0];
    });
}

- (void)attachRetry:(NSInteger)attempt {
    if (self.attached) {
        [self refresh];
        return;
    }
    if (!self.didRegister) {
        self.didRegister = YES;
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(onStateChanged)
                   name:SMRuntimeStateDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(onTaskStatus:)
                   name:SMTaskStatusNotification object:nil];
        [nc addObserver:self selector:@selector(onBecomeActive)
                   name:UIApplicationDidBecomeActiveNotification object:nil];
    }
    UIWindow *w = [self hostWindow];
    if (!w) {
        // 巨魔注入时机可能比越狱更早，重试到 30 秒，保证一定能挂上
        if (attempt < 30) {
            __weak SMFloatingBall *weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                [weakSelf attachRetry:attempt + 1];
            });
        }
        return;
    }
    [self buildInWindow:w];
    self.attached = YES;
    [self refresh];
    SMLogf(@"[SMGF] 悬浮球已挂载");
}

- (UIWindow *)hostWindow {
    UIApplication *app = [UIApplication sharedApplication];
    if ([app respondsToSelector:@selector(connectedScenes)]) {
        for (UIScene *scene in [app connectedScenes]) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            if (scene.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (!w.hidden && w.alpha > 0.01) return w;
            }
        }
    }
    return [app keyWindow];
}

- (void)buildInWindow:(UIWindow *)w {
    CGFloat height = w.bounds.size.height;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(14.0, height - SMBallSize - 120.0, SMBallSize, SMBallSize);
    b.tag = SMBallTag;
    b.layer.cornerRadius = SMBallSize / 2.0;
    b.clipsToBounds = YES;
    b.alpha = 0.90;
    b.titleLabel.font = [UIFont boldSystemFontOfSize:18.0];
    [b setTitle:@"汽" forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [b addTarget:self action:@selector(onTap) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                                          action:@selector(onPan:)];
    [b addGestureRecognizer:pan];
    [w addSubview:b];
    self.ball = b;

    UILabel *lab = [[UILabel alloc] initWithFrame:CGRectZero];
    lab.tag = SMStatusTag;
    lab.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.70];
    lab.textColor = [UIColor whiteColor];
    lab.font = [UIFont systemFontOfSize:10.0];
    lab.numberOfLines = 2;
    lab.lineBreakMode = NSLineBreakByWordWrapping;
    lab.layer.cornerRadius = 6.0;
    lab.clipsToBounds = YES;
    lab.alpha = 0.0;
    [w addSubview:lab];
    self.statusLabel = lab;
    [self layoutStatusLabel];
}

- (void)layoutStatusLabel {
    if (!self.ball || !self.statusLabel || !self.ball.superview) return;
    UIView *sup = self.ball.superview;
    CGFloat sw = sup.bounds.size.width, sh = sup.bounds.size.height;
    CGFloat lw = MIN(240.0, sw * 0.70), lh = 36.0;
    CGRect bf = self.ball.frame;
    CGFloat x = (bf.origin.x + bf.size.width * 0.5 > sw * 0.5)
                ? (bf.origin.x - lw - 8.0) : (CGRectGetMaxX(bf) + 8.0);
    x = MAX(4.0, MIN(x, sw - lw - 4.0));
    CGFloat y = MAX(4.0, MIN(bf.origin.y + (bf.size.height - lh) * 0.5, sh - lh - 4.0));
    self.statusLabel.frame = CGRectMake(x, y, lw, lh);
}

- (void)refresh {
    BOOL running = [SMRuntimeState isRunning];
    UIColor *bg = running
        ? [UIColor colorWithRed:0.10 green:0.72 blue:0.32 alpha:0.95]
        : [UIColor colorWithWhite:0.42 alpha:0.92];
    [self.ball setBackgroundColor:bg];
    [self.ball setTitle:running ? @"汽" : @"汽" forState:UIControlStateNormal];
}

- (void)onTap {
    [SMRuntimeState toggle];
    BOOL running = [SMRuntimeState isRunning];
    if (running) {
        [[SMAutoTask sharedTask] start];
        [self postStatusText:@"已开启 · 点悬浮球可关闭"];
    } else {
        [[SMAutoTask sharedTask] stop];
        [self postStatusText:@"已关闭"];
    }
    [self refresh];
}

- (void)onStateChanged {
    dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
}

- (void)onBecomeActive {
    if (!self.attached) { [self attachRetry:0]; return; }
    if (self.ball.superview) [self.ball.superview bringSubviewToFront:self.ball];
    if (self.statusLabel.superview) [self.statusLabel.superview bringSubviewToFront:self.statusLabel];
}

- (void)onPan:(UIPanGestureRecognizer *)gesture {
    UIView *v = [gesture view];
    UIView *sup = [v superview];
    if (!sup) return;
    CGPoint t = [gesture translationInView:sup];
    CGPoint c = [v center];
    CGFloat nx = c.x + t.x, ny = c.y + t.y;
    CGFloat half = v.bounds.size.width * 0.5;
    nx = MAX(half, MIN(nx, sup.bounds.size.width - half));
    ny = MAX(half, MIN(ny, sup.bounds.size.height - half));
    [v setCenter:CGPointMake(nx, ny)];
    [gesture setTranslation:CGPointZero inView:sup];
    [self layoutStatusLabel];
}

- (void)onTaskStatus:(NSNotification *)note {
    NSString *text = note.userInfo[@"text"] ?: @"";
    if (![text isKindOfClass:[NSString class]]) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [self postStatusText:text]; });
}

- (void)postStatusText:(NSString *)text {
    if (!self.statusLabel || !self.ball) return;
    self.statusLabel.text = [@"  " stringByAppendingString:(text ?: @"")];
    self.statusLabel.alpha = 1.0;
    [self layoutStatusLabel];
    [self.hideTimer invalidate];
    __weak SMFloatingBall *weakSelf = self;
    self.hideTimer = [NSTimer scheduledTimerWithTimeInterval:5.0 repeats:NO block:^(NSTimer *t) {
        (void)t;
        [UIView animateWithDuration:0.4 animations:^{
            weakSelf.statusLabel.alpha = 0.2;
        }];
    }];
}

@end
