#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

// OCR 识别到的一个文字框（坐标为屏幕左上原点、点单位）
@interface SMBox : NSObject
@property (nonatomic, assign) CGFloat x;
@property (nonatomic, assign) CGFloat y;
@property (nonatomic, assign) CGFloat width;
@property (nonatomic, assign) CGFloat height;
@property (nonatomic, copy) NSString *text;
- (CGPoint)center;
@end

@interface SMScreenHelper : NSObject

+ (instancetype)sharedHelper;
+ (CGSize)screenSize;

// OCR：返回 ROI 内所有识别到的文字框
- (NSArray<SMBox *> *)recognizeAllTextInROI:(CGRect)roi;

// 在 ROI 内查找包含任一关键字的第一个文本框
- (SMBox *)findTextBox:(NSArray<NSString *> *)patterns inROI:(CGRect)roi;

@end
