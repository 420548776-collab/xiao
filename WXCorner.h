//
//  WXCorner.h — 微信全局头像圆角控制（签名注入 dylib 版）
//
//  cornerPercent : 0   = 正方形直角
//                  100 = 正圆
//                  中间值 = 按比例圆角 (半径 = 短边 / 2 * percent / 100)
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

extern NSString * const kWXCornerSuite;        // NSUserDefaults 域
extern NSString * const kWXCornerPercentKey;   // 0 ~ 100
extern NSString * const kWXCornerAllKey;       // 是否连普通图片一起圆角
extern NSString * const kWXCornerEnabledKey;   // 总开关

double WXCornerGetPercent(void);
void   WXCornerSetPercent(double percent);

BOOL   WXCornerGetAllImages(void);
void   WXCornerSetAllImages(BOOL value);

BOOL   WXCornerGetEnabled(void);
void   WXCornerSetEnabled(BOOL value);

/// 立刻按当前配置重新扫一遍已上屏的头像（设置页改完值后调用）
void   WXCornerReloadPrefs(void);

/// 诊断：列出当前屏幕上被判定为头像的视图类名（outCount 返回总数）
NSArray<NSString *> *WXCornerScanVisibleClasses(NSInteger *outCount);
