//
//  WXCornerSettingsController.m — 设置页（由微信插件管理器 WCPluginsMgr 唤起）
//
//  滑块 0 ~ 100：0 = 正方形直角，100 = 正圆，中间按比例
//

#import <UIKit/UIKit.h>
#import "WXCorner.h"

@interface WXCornerSettingsController : UIViewController
@end

@implementation WXCornerSettingsController {
    UILabel  *_valueLabel;
    UISlider *_slider;
    UISwitch *_allSwitch;
    UISwitch *_enableSwitch;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"头像圆角";
    self.view.backgroundColor = [UIColor colorWithRed:0.95 green:0.95 blue:0.97 alpha:1.0];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:20],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-20],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32],
    ]];

    // ── 圆角比例卡片 ─────────────────────────────
    UIView *card = [self cardView];
    UIStackView *cardStack = [[UIStackView alloc] init];
    cardStack.axis = UILayoutConstraintAxisVertical;
    cardStack.spacing = 10;
    cardStack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:cardStack];
    [NSLayoutConstraint activateConstraints:@[
        [cardStack.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [cardStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [cardStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [cardStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
    ]];

    UILabel *title = [[UILabel alloc] init];
    title.text = @"头像圆角比例";
    title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    [cardStack addArrangedSubview:title];

    _valueLabel = [[UILabel alloc] init];
    _valueLabel.font = [UIFont systemFontOfSize:13];
    _valueLabel.textColor = [UIColor secondaryLabelColor];
    [cardStack addArrangedSubview:_valueLabel];

    _slider = [[UISlider alloc] init];
    _slider.minimumValue = 0;
    _slider.maximumValue = 100;
    _slider.continuous = YES;
    _slider.value = (float)WXCornerGetPercent();
    [_slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [cardStack addArrangedSubview:_slider];

    UILabel *hint = [[UILabel alloc] init];
    hint.text = @"0 = 正方形直角    100 = 正圆";
    hint.font = [UIFont systemFontOfSize:12];
    hint.textColor = [UIColor tertiaryLabelColor];
    [cardStack addArrangedSubview:hint];

    [stack addArrangedSubview:card];
    [self updateValueLabel];

    // ── 开关卡片 ─────────────────────────────────
    UIView *switchCard = [self cardView];
    UIStackView *switchStack = [[UIStackView alloc] init];
    switchStack.axis = UILayoutConstraintAxisVertical;
    switchStack.spacing = 0;
    switchStack.translatesAutoresizingMaskIntoConstraints = NO;
    [switchCard addSubview:switchStack];
    [NSLayoutConstraint activateConstraints:@[
        [switchStack.topAnchor constraintEqualToAnchor:switchCard.topAnchor constant:4],
        [switchStack.leadingAnchor constraintEqualToAnchor:switchCard.leadingAnchor constant:14],
        [switchStack.trailingAnchor constraintEqualToAnchor:switchCard.trailingAnchor constant:-14],
        [switchStack.bottomAnchor constraintEqualToAnchor:switchCard.bottomAnchor constant:-4],
    ]];

    _enableSwitch = [[UISwitch alloc] init];
    _enableSwitch.on = WXCornerGetEnabled();
    [_enableSwitch addTarget:self action:@selector(enableChanged:) forControlEvents:UIControlEventValueChanged];
    [switchStack addArrangedSubview:[self rowWithTitle:@"启用头像圆角" control:_enableSwitch]];

    UIView *line = [[UIView alloc] init];
    line.backgroundColor = [UIColor separatorColor];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    [line.heightAnchor constraintEqualToConstant:0.5].active = YES;
    [switchStack addArrangedSubview:line];

    _allSwitch = [[UISwitch alloc] init];
    _allSwitch.on = WXCornerGetAllImages();
    [_allSwitch addTarget:self action:@selector(allChanged:) forControlEvents:UIControlEventValueChanged];
    [switchStack addArrangedSubview:[self rowWithTitle:@"取消所有图片圆角（含聊天图片）" control:_allSwitch]];

    [stack addArrangedSubview:switchCard];

    // ── 诊断按钮 ─────────────────────────────────
    UIButton *diag = [UIButton buttonWithType:UIButtonTypeSystem];
    [diag setTitle:@"扫描当前界面（诊断）" forState:UIControlStateNormal];
    diag.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    diag.backgroundColor = [UIColor secondarySystemBackgroundColor];
    diag.layer.cornerRadius = 12;
    diag.translatesAutoresizingMaskIntoConstraints = NO;
    [diag.heightAnchor constraintEqualToConstant:48].active = YES;
    [diag addTarget:self action:@selector(diagnose:) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:diag];

    UILabel *footer = [[UILabel alloc] init];
    footer.text = @"改完立即生效，无需重启微信。默认只对头像类视图生效。";
    footer.font = [UIFont systemFontOfSize:12];
    footer.textColor = [UIColor tertiaryLabelColor];
    footer.numberOfLines = 0;
    [stack addArrangedSubview:footer];
}

#pragma mark - UI 小工具

- (UIView *)cardView {
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = [UIColor secondarySystemBackgroundColor];
    v.layer.cornerRadius = 12;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    return v;
}

- (UIView *)rowWithTitle:(NSString *)title control:(UIControl *)control {
    UIView *row = [[UIView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:50].active = YES;

    UILabel *l = [[UILabel alloc] init];
    l.text = title;
    l.font = [UIFont systemFontOfSize:15];
    l.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:l];

    control.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:control];

    [NSLayoutConstraint activateConstraints:@[
        [l.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [l.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [control.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [control.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [l.trailingAnchor constraintLessThanOrEqualToAnchor:control.leadingAnchor constant:-8],
    ]];
    return row;
}

- (void)updateValueLabel {
    int pct = (int)lround(WXCornerGetPercent());
    NSString *suffix = pct >= 100 ? @"正圆" : (pct <= 0 ? @"正方形直角" : @"圆角");
    _valueLabel.text = [NSString stringWithFormat:@"当前：%d%%  (%@)", pct, suffix];
}

- (void)diagnose:(id)sender {
    UINavigationController *nav = self.navigationController;
    UIViewController *presenter = nav.presentingViewController ?: nav ?: self.presentingViewController;

    if (nav) {
        [nav popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        NSInteger count = 0;
        NSArray<NSString *> *names = WXCornerScanVisibleClasses(&count);
        NSString *list = names.count ? [names componentsJoinedByString:@"\n"] : @"（没命中任何视图）";
        NSString *msg = [NSString stringWithFormat:@"当前屏幕命中 %ld 个头像视图\n\n%@", (long)count, list];

        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"头像圆角 · 诊断"
                                                                    message:msg
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];

        UIViewController *top = presenter;
        while (top.presentedViewController) top = top.presentedViewController;
        if (!top) top = self;
        [top presentViewController:ac animated:YES completion:nil];
    });
}

#pragma mark - 事件

- (void)sliderChanged:(UISlider *)sender {
    int pct = (int)lround(sender.value);
    sender.value = (float)pct;
    WXCornerSetPercent(pct);
    [self updateValueLabel];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"WXCornerPrefsChanged" object:nil];
}

- (void)enableChanged:(UISwitch *)sender {
    WXCornerSetEnabled(sender.isOn);
    [[NSNotificationCenter defaultCenter] postNotificationName:@"WXCornerPrefsChanged" object:nil];
}

- (void)allChanged:(UISwitch *)sender {
    WXCornerSetAllImages(sender.isOn);
    [[NSNotificationCenter defaultCenter] postNotificationName:@"WXCornerPrefsChanged" object:nil];
}

@end
