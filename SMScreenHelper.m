#import "SMScreenHelper.h"

#import <UIKit/UIKit.h>
#import <Vision/Vision.h>
#import <CoreGraphics/CoreGraphics.h>

@implementation SMBox

- (CGPoint)center {
    return CGPointMake(self.x + self.width * 0.5, self.y + self.height * 0.5);
}

@end

static NSString *SMCleanText(NSString *s) {
    if (!s) return @"";
    NSString *t = [s stringByReplacingOccurrencesOfString:@"　" withString:@""];
    NSArray *parts = [t componentsSeparatedByCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [parts componentsJoinedByString:@""];
}

@interface SMScreenHelper ()
@property (nonatomic, strong) UIImage *cachedFrame;
@property (nonatomic, assign) NSTimeInterval cachedAt;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<SMBox *> *> *ocrCache;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *ocrCacheTime;
@end

@implementation SMScreenHelper

+ (instancetype)sharedHelper {
    static SMScreenHelper *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[self alloc] init]; });
    return instance;
}

+ (CGSize)screenSize {
    return [UIScreen mainScreen].bounds.size;
}

- (instancetype)init {
    if (self = [super init]) {
        _ocrCache = [NSMutableDictionary dictionary];
        _ocrCacheTime = [NSMutableDictionary dictionary];
    }
    return self;
}

#pragma mark - 截屏

- (UIImage *)captureScreenImage {
    if ([NSThread isMainThread]) return [self smCaptureFrame];
    __block UIImage *image = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        image = [self smCaptureFrame];
    });
    return image;
}

- (UIImage *)smCaptureFrame {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (self.cachedFrame && (now - self.cachedAt) < 0.30) return self.cachedFrame;

    UIApplication *app = [UIApplication sharedApplication];
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];

    // 弹窗常常挂在独立 UIWindow 上，只截 keyWindow 会漏掉弹窗文字
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in app.connectedScenes) {
            if (scene.activationState != UISceneActivationStateForegroundActive) continue;
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (!w.hidden && w.alpha > 0.01 && ![windows containsObject:w]) [windows addObject:w];
            }
        }
    }
    for (UIWindow *w in app.windows) {
        if (!w.hidden && w.alpha > 0.01 && ![windows containsObject:w]) [windows addObject:w];
    }
    if (windows.count == 0) return nil;

    // 按 windowLevel 升序：先画主界面，再叠高层级弹窗
    [windows sortUsingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
        if (a.windowLevel < b.windowLevel) return NSOrderedAscending;
        if (a.windowLevel > b.windowLevel) return NSOrderedDescending;
        return NSOrderedSame;
    }];

    CGRect bounds = [UIScreen mainScreen].bounds;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1.0;   // 像素坐标 == 点坐标
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:bounds format:format];
    UIImage *fresh = [renderer imageWithActions:^(UIGraphicsImageRendererContext *rc) {
        CGContextRef ctx = rc.CGContext;
        for (UIWindow *w in windows) {
            if (w.bounds.size.width <= 0 || w.bounds.size.height <= 0) continue;
            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx, w.frame.origin.x, w.frame.origin.y);
            [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:NO];
            CGContextRestoreGState(ctx);
        }
    }];
    self.cachedFrame = fresh;
    self.cachedAt = now;
    return fresh;
}

#pragma mark - OCR

- (NSArray<SMBox *> *)recognizeAllTextInROI:(CGRect)roi {
    UIImage *image = [self captureScreenImage];
    if (!image) return @[];

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    NSString *cacheKey = [NSString stringWithFormat:@"%.0f_%.0f_%.0f_%.0f",
                          roi.origin.x, roi.origin.y, roi.size.width, roi.size.height];
    NSArray<SMBox *> *cached = self.ocrCache[cacheKey];
    NSNumber *cachedAtNum = self.ocrCacheTime[cacheKey];
    if (cached && cachedAtNum && (now - cachedAtNum.doubleValue) < 0.80) return cached;

    CGImageRef full = image.CGImage;
    CGRect integralROI = CGRectMake(floor(roi.origin.x), floor(roi.origin.y),
                                    ceil(roi.size.width), ceil(roi.size.height));
    CGRect imageBounds = CGRectMake(0, 0, (CGFloat)CGImageGetWidth(full), (CGFloat)CGImageGetHeight(full));
    CGRect clipped = CGRectIntersection(integralROI, imageBounds);
    if (CGRectIsNull(clipped) || CGRectIsEmpty(clipped)) return @[];

    CGImageRef cropped = CGImageCreateWithImageInRect(full, clipped);
    if (!cropped) return @[];

    VNRecognizeTextRequest *request = [[VNRecognizeTextRequest alloc] initWithCompletionHandler:nil];
    request.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
    request.recognitionLanguages = @[@"zh-Hans", @"en-US"];
    request.usesLanguageCorrection = NO;

    VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:cropped options:@{}];
    NSError *error = nil;
    [handler performRequests:@[request] error:&error];
    CGImageRelease(cropped);
    if (error || !request.results) return @[];

    NSMutableArray<SMBox *> *result = [NSMutableArray array];
    CGFloat iw = CGRectGetWidth(clipped);
    CGFloat ih = CGRectGetHeight(clipped);
    for (VNRecognizedTextObservation *obs in request.results) {
        VNRecognizedText *candidate = [[obs topCandidates:1] firstObject];
        if (!candidate.string.length) continue;
        CGRect bb = obs.boundingBox;   // 归一化，原点左下
        SMBox *box = [[SMBox alloc] init];
        box.text = candidate.string;
        box.x = clipped.origin.x + bb.origin.x * iw;
        box.y = clipped.origin.y + (1.0 - bb.origin.y - bb.size.height) * ih;
        box.width = bb.size.width * iw;
        box.height = bb.size.height * ih;
        [result addObject:box];
    }
    self.ocrCache[cacheKey] = result;
    self.ocrCacheTime[cacheKey] = @(now);
    return result;
}

- (SMBox *)findTextBox:(NSArray<NSString *> *)patterns inROI:(CGRect)roi {
    NSArray<SMBox *> *boxes = [self recognizeAllTextInROI:roi];
    for (SMBox *box in boxes) {
        NSString *clean = SMCleanText(box.text);
        for (NSString *pattern in patterns) {
            NSString *needle = SMCleanText(pattern);
            if (needle.length && [clean rangeOfString:needle].location != NSNotFound) {
                return box;
            }
        }
    }
    return nil;
}

@end
