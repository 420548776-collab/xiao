//
//  WXCorner.m — 微信全局头像圆角控制
//
//  纯 ObjC runtime 方法替换，不依赖 Logos / Substrate，
//  可直接作为 dylib 注入签名后的微信 ipa。
//
//  cornerPercent : 0 = 正方形直角，100 = 正圆
//
//  实现要点（v2）：
//   1. 不再只依赖类名 —— 头像图片经常放在子图层里，直接改外层 layer 的
//      cornerRadius 在 cornerPercent=0 时看不出任何变化。
//      这里会把候选视图的图层树里所有带 contents 的图层都按尺寸重设圆角。
//   2. 摘掉微信自己挂的圆角/圆形遮罩（CAShapeLayer mask），形状完全由我们控制。
//   3. 全局 UIView layoutSubviews 钩子 + 0.4s 定时扫描双保险，列表滚动、cell 复用、
//      切页、朋友圈图片加载完都会立刻套上。
//   4. 候选判定：类名含 head/avatar/portrait，或方形、尺寸 28~96 且真的载着图片。
//

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "WXCorner.h"

NSString * const kWXCornerSuite      = @"com.zaka.wxcorner";
NSString * const kWXCornerPercentKey = @"cornerPercent";
NSString * const kWXCornerAllKey     = @"squareAllImages";
NSString * const kWXCornerEnabledKey = @"enabled";

static CGFloat        gCornerPercent = 100.0;
static BOOL           gAllImageViews = YES;   // 取消所有图片圆角
static BOOL           gEnabled       = YES;
static BOOL           gLoaded        = NO;
static CFAbsoluteTime gLastReload    = 0;
static BOOL           gApplying      = NO;

#pragma mark - 配置读写

static NSUserDefaults *WXDefaults(void) {
    static NSUserDefaults *d = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        d = [[NSUserDefaults alloc] initWithSuiteName:kWXCornerSuite];
    });
    return d;
}

void WXCornerReloadPrefs(void) {
    gLastReload = CFAbsoluteTimeGetCurrent();

    NSUserDefaults *d = WXDefaults();
    id v = [d objectForKey:kWXCornerPercentKey];

    CGFloat p = 100.0;
    if ([v isKindOfClass:[NSNumber class]] || [v isKindOfClass:[NSString class]]) {
        p = [v doubleValue];
    }
    if (p < 0.0)   p = 0.0;
    if (p > 100.0) p = 100.0;
    gCornerPercent = p;

    id a = [d objectForKey:kWXCornerAllKey];
    gAllImageViews = [a respondsToSelector:@selector(boolValue)] ? [a boolValue] : YES;

    id e = [d objectForKey:kWXCornerEnabledKey];
    gEnabled = e ? [e boolValue] : YES;

    gLoaded = YES;
}

double WXCornerGetPercent(void) { if (!gLoaded) WXCornerReloadPrefs(); return gCornerPercent; }
void   WXCornerSetPercent(double percent) {
    if (percent < 0.0) percent = 0.0;
    if (percent > 100.0) percent = 100.0;
    [WXDefaults() setDouble:percent forKey:kWXCornerPercentKey];
    [WXDefaults() synchronize];
    gCornerPercent = percent;
}

BOOL WXCornerGetAllImages(void) { if (!gLoaded) WXCornerReloadPrefs(); return gAllImageViews; }
void WXCornerSetAllImages(BOOL value) {
    [WXDefaults() setBool:value forKey:kWXCornerAllKey];
    [WXDefaults() synchronize];
    gAllImageViews = value;
}

BOOL WXCornerGetEnabled(void) { if (!gLoaded) WXCornerReloadPrefs(); return gEnabled; }
void WXCornerSetEnabled(BOOL value) {
    [WXDefaults() setBool:value forKey:kWXCornerEnabledKey];
    [WXDefaults() synchronize];
    gEnabled = value;
}

static inline void ZA_TickPref(void) {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!gLoaded || now - gLastReload > 0.4) {
        WXCornerReloadPrefs();
    }
}

#pragma mark - 类名判定（按 Class 缓存）

static BOOL ZA_ClassIsNamedAvatar(Class cls) {
    if (!cls) return NO;
    static char kFlag;
    NSNumber *cached = objc_getAssociatedObject(cls, &kFlag);
    if (cached) return cached.boolValue;

    BOOL result = NO;
    for (Class c = cls; c && c != [UIView class] && c != [NSObject class]; c = class_getSuperclass(c)) {
        NSString *lower = NSStringFromClass(c).lowercaseString;
        if (lower.length == 0) continue;
        if ([lower containsString:@"header"]) continue;      // 排除各种 Header 视图
        if ([lower containsString:@"head"] ||
            [lower containsString:@"avatar"] ||
            [lower containsString:@"portrait"]) {
            result = YES;
            break;
        }
    }
    objc_setAssociatedObject(cls, &kFlag, @(result), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return result;
}

static BOOL ZA_ClassIsExcluded(Class cls) {
    if (!cls) return NO;
    static char kFlag;
    NSNumber *cached = objc_getAssociatedObject(cls, &kFlag);
    if (cached) return cached.boolValue;

    static NSArray<NSString *> *keys = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @[@"emoji", @"emoticon", @"sticker", @"icon", @"badge", @"qrcode",
                 @"tabbar", @"toolbar", @"navigation", @"input", @"keyboard", @"search"];
    });

    BOOL result = NO;
    for (Class c = cls; c && c != [UIView class] && c != [NSObject class]; c = class_getSuperclass(c)) {
        NSString *lower = NSStringFromClass(c).lowercaseString;
        for (NSString *k in keys) {
            if ([lower containsString:k]) { result = YES; break; }
        }
        if (result) break;
    }
    objc_setAssociatedObject(cls, &kFlag, @(result), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return result;
}

static BOOL ZA_HasControlAncestor(UIView *v) {
    UIView *p = v.superview;
    for (int i = 0; i < 6 && p; i++, p = p.superview) {
        if ([p isKindOfClass:[UIControl class]]) return YES;
    }
    return NO;
}

static BOOL ZA_HasBarAncestor(UIView *v) {
    UIView *p = v.superview;
    for (int i = 0; i < 8 && p; i++, p = p.superview) {
        NSString *lower = NSStringFromClass([p class]).lowercaseString;
        if ([lower containsString:@"navigationbar"] ||
            [lower containsString:@"tabbar"] ||
            [lower containsString:@"toolbar"] ||
            [lower containsString:@"searchbar"] ||
            [lower containsString:@"keyboard"]) {
            return YES;
        }
    }
    return NO;
}

#pragma mark - 候选视图判定

static BOOL ZA_IsCandidateView(UIView *v) {
    if (!v || !v.layer) return NO;
    if (v.hidden || v.alpha <= 0.01) return NO;

    CGSize sz = v.bounds.size;
    CGFloat w = sz.width, h = sz.height;
    if (w < 16.0 || h < 16.0) return NO;

    Class cls = [v class];

    // 1) 类名命中：MMHeadImageView / HeadImageView / AvatarView / WCFinderHeadImageView ...
    if (ZA_ClassIsNamedAvatar(cls)) {
        if (w > 300.0 || h > 300.0) return NO;
        return YES;
    }

    if (ZA_ClassIsExcluded(cls)) return NO;

    // 2) 兜底：方形、头像尺寸、真的载着图
    if (fabs(w - h) > 2.0) return NO;
    CGFloat side = w;
    if (side < 28.0 || side > 96.0) return NO;

    BOOL hasContents = (v.layer.contents != nil);

    if ([v isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)v;
        if (!iv.image && !hasContents) return NO;
        CGSize isz = iv.image.size;
        if (isz.width > 1.0 && isz.height > 1.0) {
            CGFloat ratio = isz.width / isz.height;
            if (ratio < 0.72 || ratio > 1.38) return NO;   // 只要方形图
        }
    } else if (!hasContents || v.subviews.count > 0) {
        return NO;
    }

    if (ZA_HasControlAncestor(v)) return NO;               // 按钮里的图标不动
    if (ZA_HasBarAncestor(v)) return NO;                   // 导航栏/标签栏/输入栏里的不动

    return YES;
}

#pragma mark - 图层圆角

// 被插件接管的图层：1 = 头像(跟随滑块)  2 = 普通图片(强制直角)
static char kZAKind;

static NSInteger ZA_Kind(CALayer *layer) {
    return [objc_getAssociatedObject(layer, &kZAKind) integerValue];
}

static CGFloat ZA_Radius(CGRect b, NSInteger kind) {
    if (kind != 1 || gCornerPercent <= 0.5) return 0.0;
    return MIN(b.size.width, b.size.height) * 0.5 * (gCornerPercent / 100.0);
}

static void ZA_ShapeLayer(CALayer *layer, NSInteger kind) {
    if (!layer) return;
    if (kind == 2 && ZA_Kind(layer) == 1) return;      // 头像优先
    objc_setAssociatedObject(layer, &kZAKind, @(kind), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (layer.mask) layer.mask = nil;                  // 摘掉圆形遮罩
    layer.cornerRadius = ZA_Radius(layer.bounds, kind);
    if (kind == 1) layer.masksToBounds = YES;
    [CATransaction commit];
}

// 整棵图层树都处理（包括没有 contents 的裁剪容器）
static void ZA_ShapeTree(CALayer *layer, NSInteger kind, int depth) {
    if (!layer || depth > 8) return;
    ZA_ShapeLayer(layer, kind);
    for (CALayer *sub in [layer.sublayers copy]) ZA_ShapeTree(sub, kind, depth + 1);
}

static void ZA_ApplyCorner(UIView *view) {
    if (!view || gApplying) return;
    ZA_TickPref();
    if (!gEnabled) return;

    gApplying = YES;
    ZA_ShapeTree(view.layer, 1, 0);       // 子视图的图层也在这棵树里

    // 和头像一样大的外层包装视图，也会把头像裁圆
    CGSize sz = view.bounds.size;
    UIView *p = view.superview;
    for (int i = 0; i < 2 && p; i++, p = p.superview) {
        if (fabs(p.bounds.size.width - sz.width) > 6.0 ||
            fabs(p.bounds.size.height - sz.height) > 6.0) break;
        ZA_ShapeLayer(p.layer, 1);
    }
    gApplying = NO;
}

// 普通图片（聊天图片、表情、封面等）一律直角
static void ZA_ApplyAllImages(UIView *view) {
    if (!view || gApplying) return;
    ZA_TickPref();
    if (!gEnabled || !gAllImageViews) return;
    if (![view isKindOfClass:[UIImageView class]] || !((UIImageView *)view).image) return;
    if (ZA_Kind(view.layer) == 1) return;

    gApplying = YES;
    ZA_ShapeLayer(view.layer, 2);
    // 同尺寸的外层容器（气泡/缩略图的裁剪层）
    UIView *p = view.superview;
    if (p && fabs(p.bounds.size.width - view.bounds.size.width) <= 2.0 &&
             fabs(p.bounds.size.height - view.bounds.size.height) <= 2.0) {
        ZA_ShapeLayer(p.layer, 2);
    }
    gApplying = NO;
}

// 把当前屏幕上已经显示的视图刷一遍
static void ZA_WalkRefresh(UIView *v, int depth) {
    if (!v || depth > 80) return;
    if (v.hidden || v.alpha <= 0.01) return;
    if (ZA_IsCandidateView(v)) {
        ZA_ApplyCorner(v);
    } else if (gAllImageViews) {
        ZA_ApplyAllImages(v);
    }
    for (UIView *sub in v.subviews) ZA_WalkRefresh(sub, depth + 1);
}

static void ZA_RefreshVisibleViews(void) {
    if (gApplying) return;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        ZA_WalkRefresh(w, 0);
    }
}

static void ZA_Sweep(void) {
    ZA_TickPref();
    if (!gEnabled || gApplying) return;
    ZA_RefreshVisibleViews();
}

#pragma mark - 诊断：列出当前屏幕上的候选类名

static void ZA_WalkScan(UIView *v, int depth, NSMutableArray<NSString *> *names,
                        NSMutableSet<NSString *> *seen, NSInteger *count) {
    if (!v || depth > 80) return;
    if (v.hidden || v.alpha <= 0.01) return;
    if (ZA_IsCandidateView(v)) {
        (*count)++;
        NSString *n = NSStringFromClass([v class]);
        if (n && ![seen containsObject:n]) {
            [seen addObject:n];
            [names addObject:n];
        }
    }
    for (UIView *sub in v.subviews) ZA_WalkScan(sub, depth + 1, names, seen, count);
}

NSArray<NSString *> *WXCornerScanVisibleClasses(NSInteger *outCount) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    NSInteger count = 0;

    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        ZA_WalkScan(w, 0, names, seen, &count);
    }

    if (outCount) *outCount = count;
    return names;
}

#pragma mark - 方法替换

static void ZA_Swizzle(Class cls, SEL origSel, SEL swizSel) {
    Method orig = class_getInstanceMethod(cls, origSel);
    Method swiz = class_getInstanceMethod(cls, swizSel);
    if (!orig || !swiz) return;
    BOOL added = class_addMethod(cls, origSel,
                                 method_getImplementation(swiz),
                                 method_getTypeEncoding(swiz));
    if (added) {
        class_replaceMethod(cls, swizSel,
                            method_getImplementation(orig),
                            method_getTypeEncoding(orig));
    } else {
        method_exchangeImplementations(orig, swiz);
    }
}

@interface UIView (WXCornerHook)
@end

@implementation UIView (WXCornerHook)

// 全局 layoutSubviews：每个视图布局完都过一遍候选判定
- (void)wx_layoutSubviews {
    [self wx_layoutSubviews];          // 原实现
    if (gEnabled && ZA_IsCandidateView(self)) {
        ZA_ApplyCorner(self);
    }
}

@end

@interface UIImageView (WXCornerHook)
@end

@implementation UIImageView (WXCornerHook)

- (void)wx_setImage:(UIImage *)image {
    [self wx_setImage:image];          // 原实现
    if (!gEnabled) return;
    if (ZA_IsCandidateView(self)) {
        ZA_ApplyCorner(self);
    } else if (gAllImageViews) {
        ZA_ApplyAllImages(self);
    }
}

@end

#pragma mark - 拦截微信后续设置的圆角/遮罩

@interface CALayer (WXCornerHook)
@end
@implementation CALayer (WXCornerHook)
- (void)wx_setCornerRadius:(CGFloat)r {
    if (gEnabled) {
        NSInteger kind = ZA_Kind(self);
        if (kind == 1 || (kind == 2 && gAllImageViews)) r = ZA_Radius(self.bounds, kind);
    }
    [self wx_setCornerRadius:r];
}
- (void)wx_setMask:(CALayer *)mask {
    if (gEnabled) {
        NSInteger kind = ZA_Kind(self);
        if (kind == 1 || (kind == 2 && gAllImageViews)) mask = nil;
    }
    [self wx_setMask:mask];
}
@end

#pragma mark - 拦截“把圆角画进图片里”的裁剪

static char kZARect;

@interface UIBezierPath (WXCornerHook)
@end
@implementation UIBezierPath (WXCornerHook)
+ (UIBezierPath *)wx_bezierPathWithRoundedRect:(CGRect)rect cornerRadius:(CGFloat)r {
    UIBezierPath *path = [self wx_bezierPathWithRoundedRect:rect cornerRadius:r];
    objc_setAssociatedObject(path, &kZARect, [NSValue valueWithCGRect:rect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return path;
}
+ (UIBezierPath *)wx_bezierPathWithRoundedRect:(CGRect)rect
                             byRoundingCorners:(UIRectCorner)corners
                                   cornerRadii:(CGSize)radii {
    UIBezierPath *path = [self wx_bezierPathWithRoundedRect:rect byRoundingCorners:corners cornerRadii:radii];
    objc_setAssociatedObject(path, &kZARect, [NSValue valueWithCGRect:rect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return path;
}
+ (UIBezierPath *)wx_bezierPathWithOvalInRect:(CGRect)rect {
    UIBezierPath *path = [self wx_bezierPathWithOvalInRect:rect];
    objc_setAssociatedObject(path, &kZARect, [NSValue valueWithCGRect:rect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return path;
}
- (void)wx_addClip {
    NSValue *v = objc_getAssociatedObject(self, &kZARect);
    if (v && gEnabled && gAllImageViews) {
        CGRect rect = v.CGRectValue;
        BOOL square = fabs(rect.size.width - rect.size.height) <= 2.0;   // 方形按头像处理
        UIBezierPath *np = [UIBezierPath bezierPathWithRect:rect];
        CGFloat r = ZA_Radius(rect, square ? 1 : 2);
        if (r > 0.0) np = [UIBezierPath wx_bezierPathWithRoundedRect:rect cornerRadius:r];
        [np wx_addClip];
        return;
    }
    [self wx_addClip];
}
@end

#pragma mark - 插件入口（WCPluginsMgr）

static BOOL gRegistered = NO;

static id ZA_PluginManager(void) {
    Class mgr = NSClassFromString(@"WCPluginsMgr");
    if (!mgr) return nil;
    SEL shared = sel_registerName("sharedInstance");
    if (![mgr respondsToSelector:shared]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)((id)mgr, shared);
}

static BOOL ZA_TryRegister(void) {
    if (gRegistered) return YES;

    id inst = ZA_PluginManager();
    if (!inst) return NO;

    SEL withController = sel_registerName("registerControllerWithTitle:version:controller:");
    if ([inst respondsToSelector:withController]) {
        ((void (*)(id, SEL, NSString *, NSString *, NSString *))objc_msgSend)(
            inst, withController, @"头像圆角", @"2.0", @"WXCornerSettingsController");
        gRegistered = YES;
        return YES;
    }

    SEL withSwitch = sel_registerName("registerSwitchWithTitle:key:");
    if ([inst respondsToSelector:withSwitch]) {
        ((void (*)(id, SEL, NSString *, NSString *))objc_msgSend)(
            inst, withSwitch, @"头像圆角", kWXCornerEnabledKey);
        gRegistered = YES;
        return YES;
    }

    return NO;
}

static void ZA_ScheduleRegister(int attempt) {
    if (gRegistered) return;
    if (ZA_TryRegister()) return;
    if (attempt >= 20) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        ZA_ScheduleRegister(attempt + 1);
    });
}

#pragma mark - 构造

__attribute__((constructor))
static void WXCornerInit(void) {
    WXCornerReloadPrefs();

    // 全局 UIView layoutSubviews 钩子
    ZA_Swizzle([UIView class],
               NSSelectorFromString(@"layoutSubviews"),
               NSSelectorFromString(@"wx_layoutSubviews"));

    // UIImageView setImage: 钩子
    ZA_Swizzle([UIImageView class],
               NSSelectorFromString(@"setImage:"),
               NSSelectorFromString(@"wx_setImage:"));

    ZA_Swizzle([CALayer class], @selector(setCornerRadius:), NSSelectorFromString(@"wx_setCornerRadius:"));
    ZA_Swizzle([CALayer class], @selector(setMask:), NSSelectorFromString(@"wx_setMask:"));
    ZA_Swizzle([UIBezierPath class], @selector(addClip), NSSelectorFromString(@"wx_addClip"));

    // 类方法要在元类上替换
    Class meta = object_getClass([UIBezierPath class]);
    ZA_Swizzle(meta, @selector(bezierPathWithRoundedRect:cornerRadius:),
               NSSelectorFromString(@"wx_bezierPathWithRoundedRect:cornerRadius:"));
    ZA_Swizzle(meta, @selector(bezierPathWithRoundedRect:byRoundingCorners:cornerRadii:),
               NSSelectorFromString(@"wx_bezierPathWithRoundedRect:byRoundingCorners:cornerRadii:"));
    ZA_Swizzle(meta, @selector(bezierPathWithOvalInRect:),
               NSSelectorFromString(@"wx_bezierPathWithOvalInRect:"));

    // 注册到微信插件管理器
    dispatch_async(dispatch_get_main_queue(), ^{
        ZA_ScheduleRegister(0);

        // 定时扫描兜底：列表滚动 / cell 复用 / 切页 都能套上
        NSTimer *timer = [NSTimer timerWithTimeInterval:0.4
                                                repeats:YES
                                                  block:^(NSTimer *__unused t) {
                                                      ZA_Sweep();
                                                  }];
        [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];

        // 回到前台时立刻刷一遍
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *__unused n) {
                        ZA_TickPref();
                        ZA_RefreshVisibleViews();
                    }];
    });

    // 设置页改完立刻生效
    [[NSNotificationCenter defaultCenter]
        addObserverForName:@"WXCornerPrefsChanged"
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *__unused n) {
                    WXCornerReloadPrefs();
                    ZA_RefreshVisibleViews();
                }];
}
