#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "HamoCCViewController.h"
#import "HamoGlitchViewController.h"

// ============================================================
// MyVSExtras - Custom Features Dylib for Video Star
// v0.7.0:
//   - Keeps all 7 4K-matched HAMO CC filters untouched.
//   - Adds HAMO GLITCH studio (Glitch #1, #2, #4, #5 from XML)
//     with two-clip selection, Start/Cut/End keyframes, and
//     interactive cubic-Bezier fade-out graph (Video Star style).
//   - Fixes duplicate HAMO CC button in the New menu.
//   - Injects a GLITCH button inside Multi-Layer's Layer Effects
//     screen right where the user requested.
//   - Sideload-safe (no strict bundleIdentifier gate).
// ============================================================

static const NSInteger kHamoCCButtonTag = 984210;
static const NSInteger kHamoGlitchLayerTag = 984211;
static UIButton *gFloatingCCButton = nil;
static UIButton *gFloatingGlitchButton = nil;
static BOOL gScanScheduled = NO;

static UIWindow *mvse_activeWindow(void) {
    if (@available(iOS 13.0, *)) {
        UIWindow *fallback = nil;
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in ws.windows) {
                    if (!w.hidden && w.bounds.size.width > 100 && w.bounds.size.height > 100) {
                        if (w.isKeyWindow) return w;
                        if (!fallback) fallback = w;
                    }
                }
            }
        }
        if (fallback) return fallback;
    }
    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Wdeprecated-declarations"
    UIWindow *kw = [UIApplication sharedApplication].keyWindow;
    if (kw) return kw;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (!w.hidden && w.bounds.size.width > 100) return w;
    }
    return nil;
    #pragma clang diagnostic pop
}

static UIViewController *mvse_topViewController(void) {
    UIWindow *window = mvse_activeWindow();
    UIViewController *vc = window.rootViewController;
    while (vc.presentedViewController) {
        vc = vc.presentedViewController;
    }
    if ([vc isKindOfClass:[UINavigationController class]]) {
        vc = ((UINavigationController *)vc).visibleViewController;
    } else if ([vc isKindOfClass:[UITabBarController class]]) {
        vc = ((UITabBarController *)vc).selectedViewController;
    }
    return vc;
}

static void mvse_presentHamoCC(void) {
    UIViewController *topVC = mvse_topViewController();
    if (!topVC) return;
    if ([topVC isKindOfClass:[HamoCCViewController class]]) return;
    HamoCCViewController *ccVC = [[HamoCCViewController alloc] init];
    ccVC.modalPresentationStyle = UIModalPresentationFullScreen;
    [topVC presentViewController:ccVC animated:YES completion:nil];
}

static void mvse_presentHamoGlitch(void) {
    UIViewController *topVC = mvse_topViewController();
    if (!topVC) return;
    if ([topVC isKindOfClass:[HamoGlitchViewController class]]) return;
    HamoGlitchViewController *glVC = [[HamoGlitchViewController alloc] init];
    glVC.modalPresentationStyle = UIModalPresentationFullScreen;
    [topVC presentViewController:glVC animated:YES completion:nil];
}

@interface MVSEMenuInjector : NSObject
+ (instancetype)shared;
- (void)openHamoCC:(id)sender;
- (void)openHamoGlitch:(id)sender;
- (void)handlePan:(UIPanGestureRecognizer *)pan;
@end

@implementation MVSEMenuInjector

+ (instancetype)shared {
    static MVSEMenuInjector *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MVSEMenuInjector alloc] init];
    });
    return instance;
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *btn = pan.view;
    UIView *superview = btn.superview;
    if (!superview) return;

    CGPoint translation = [pan translationInView:superview];
    CGPoint newCenter = CGPointMake(btn.center.x + translation.x, btn.center.y + translation.y);

    CGFloat halfW = btn.bounds.size.width / 2.0 + 6.0;
    CGFloat halfH = btn.bounds.size.height / 2.0 + 44.0;
    newCenter.x = MAX(halfW, MIN(superview.bounds.size.width - halfW, newCenter.x));
    newCenter.y = MAX(halfH, MIN(superview.bounds.size.height - halfH, newCenter.y));

    btn.center = newCenter;
    [pan setTranslation:CGPointZero inView:superview];
}

- (void)openHamoCC:(id)sender {
    UIViewController *topVC = mvse_topViewController();
    if (topVC && [topVC isKindOfClass:[UIAlertController class]]) {
        [topVC dismissViewControllerAnimated:YES completion:^{
            mvse_presentHamoCC();
        }];
    } else {
        mvse_presentHamoCC();
    }
}

- (void)openHamoGlitch:(id)sender {
    UIViewController *topVC = mvse_topViewController();
    if (topVC && [topVC isKindOfClass:[UIAlertController class]]) {
        [topVC dismissViewControllerAnimated:YES completion:^{
            mvse_presentHamoGlitch();
        }];
    } else {
        mvse_presentHamoGlitch();
    }
}

@end

static NSString *mvse_textForView(UIView *v) {
    if ([v isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)v;
        NSString *t = [btn titleForState:UIControlStateNormal] ?: btn.titleLabel.text;
        if (t.length > 0) return t;
    } else if ([v isKindOfClass:[UILabel class]]) {
        NSString *t = ((UILabel *)v).text;
        if (t.length > 0) return t;
    }
    if (v.accessibilityLabel.length > 0) return v.accessibilityLabel;
    return nil;
}

static void mvse_collectMenuItems(UIView *root, NSMutableArray<UIView *> *outNewMenu, NSMutableArray<UIView *> *outLayerEffects) {
    if (!root || root.hidden || root.alpha < 0.05) return;
    NSString *text = mvse_textForView(root);
    if (text.length > 0) {
        NSString *low = text.lowercaseString;
        if ([low containsString:@"hamz"] ||
            [low containsString:@"multi-layer"] ||
            [low containsString:@"re-effect"] ||
            [low containsString:@"transform"] ||
            [low containsString:@"velocity"] ||
            [low containsString:@"timing"] ||
            [low containsString:@"record video"]) {
            [outNewMenu addObject:root];
        }
        if ([low containsString:@"layer effects"] ||
            [low containsString:@"edit keyframes"] ||
            [low containsString:@"weird bg"] ||
            [low containsString:@"neon edge"] ||
            [low containsString:@"halftone"] ||
            [low containsString:@"black & white"]) {
            [outLayerEffects addObject:root];
        }
    }
    for (UIView *sub in root.subviews) {
        mvse_collectMenuItems(sub, outNewMenu, outLayerEffects);
    }
}

static void mvse_tryInjectMenus(UIView *rootView) {
    if (!rootView) return;
    @try {
        NSMutableArray<UIView *> *foundNew = [NSMutableArray array];
        NSMutableArray<UIView *> *foundLayers = [NSMutableArray array];
        mvse_collectMenuItems(rootView, foundNew, foundLayers);

        // 1) Inject HAMO CC into the "New" popup menu (deduplicated across whole window)
        if (foundNew.count >= 3 && ![rootView viewWithTag:kHamoCCButtonTag]) {
            UIView *hamzView = nil;
            UIView *timingView = nil;
            for (UIView *v in foundNew) {
                NSString *t = (mvse_textForView(v) ?: @"").lowercaseString;
                if ([t containsString:@"hamz"] && (!hamzView || [v isKindOfClass:[UIButton class]])) {
                    hamzView = v;
                }
                if ([t containsString:@"timing"] && (!timingView || [v isKindOfClass:[UIButton class]])) {
                    timingView = v;
                }
            }

            UIView *anchor = hamzView ?: timingView ?: foundNew.lastObject;
            if ([anchor isKindOfClass:[UILabel class]] && anchor.superview && anchor.superview.superview) {
                anchor = anchor.superview;
            }
            UIView *container = anchor.superview;
            if (container && ![container viewWithTag:kHamoCCButtonTag]) {
                CGRect targetFrame = anchor.frame;
                UIView *timingHost = timingView;
                if (timingHost && [timingHost isKindOfClass:[UILabel class]] && timingHost.superview && timingHost.superview != container) {
                    timingHost = timingHost.superview;
                }
                if (hamzView && timingHost && timingHost.superview == container) {
                    // Place strictly in the right column beside HAMZ AI
                    CGFloat rightX = MAX(timingHost.frame.origin.x,
                                         container.bounds.size.width - anchor.frame.origin.x - anchor.frame.size.width);
                    targetFrame = CGRectMake(rightX,
                                             anchor.frame.origin.y,
                                             anchor.frame.size.width,
                                             anchor.frame.size.height);
                } else {
                    targetFrame.origin.x = container.bounds.size.width - anchor.frame.origin.x - anchor.frame.size.width;
                }

                UIButton *hamoBtn = [UIButton buttonWithType:UIButtonTypeCustom];
                hamoBtn.tag = kHamoCCButtonTag;
                hamoBtn.frame = targetFrame;
                hamoBtn.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.90];
                hamoBtn.layer.cornerRadius = anchor.layer.cornerRadius > 0 ? anchor.layer.cornerRadius : 6.0;
                hamoBtn.layer.borderWidth = 1.0;
                hamoBtn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.65].CGColor;
                [hamoBtn setTitle:@"HAMO CC" forState:UIControlStateNormal];
                [hamoBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
                hamoBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
                hamoBtn.titleLabel.adjustsFontSizeToFitWidth = YES;
                hamoBtn.titleLabel.minimumScaleFactor = 0.7;

                [hamoBtn addTarget:[MVSEMenuInjector shared] action:@selector(openHamoCC:) forControlEvents:UIControlEventTouchUpInside];
                [container addSubview:hamoBtn];
                [container bringSubviewToFront:hamoBtn];
            }
        }

        // 2) Inject GLITCH pill button inside Multi-Layer / Layer Effects screen
        if (foundLayers.count >= 1 && ![rootView viewWithTag:kHamoGlitchLayerTag]) {
            CGFloat bw = 88.0;
            CGFloat bh = 32.0;
            CGFloat bx = 12.0;
            CGFloat by = MAX(100.0, rootView.bounds.size.height - 152.0);
            UIButton *glBtn = [UIButton buttonWithType:UIButtonTypeCustom];
            glBtn.tag = kHamoGlitchLayerTag;
            glBtn.frame = CGRectMake(bx, by, bw, bh);
            glBtn.backgroundColor = [UIColor colorWithRed:0.08 green:0.14 blue:0.22 alpha:0.94];
            glBtn.layer.cornerRadius = 16.0;
            glBtn.layer.borderWidth = 1.3;
            glBtn.layer.borderColor = [UIColor colorWithRed:0.35 green:0.84 blue:1.0 alpha:0.95].CGColor;
            [glBtn setTitle:@"⚡ GLITCH" forState:UIControlStateNormal];
            [glBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            glBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
            glBtn.autoresizingMask = UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin;
            [glBtn addTarget:[MVSEMenuInjector shared] action:@selector(openHamoGlitch:) forControlEvents:UIControlEventTouchUpInside];
            [rootView addSubview:glBtn];
            [rootView bringSubviewToFront:glBtn];
        }
    } @catch (NSException *exception) {
    }
}

static void mvse_scheduleMenuScan(void) {
    if (gScanScheduled) return;
    gScanScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        gScanScheduled = NO;
        UIWindow *w = mvse_activeWindow();
        if (w) mvse_tryInjectMenus(w);
    });
}

static UIButton *mvse_makeFloatingButton(NSString *title, UIColor *borderColor, CGFloat y, SEL action) {
    CGFloat size = 44.0;
    UIWindow *window = mvse_activeWindow();
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(window.bounds.size.width - size - 14.0, y, size, size);
    btn.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.86];
    btn.layer.cornerRadius = size / 2.0;
    btn.layer.borderWidth = 1.5;
    btn.layer.borderColor = borderColor.CGColor;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    btn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;
    [btn addTarget:[MVSEMenuInjector shared] action:action forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:[MVSEMenuInjector shared] action:@selector(handlePan:)];
    [btn addGestureRecognizer:pan];
    return btn;
}

static void mvse_installFloatingButtons(void) {
    UIWindow *window = mvse_activeWindow();
    if (!window) return;

    if (!gFloatingCCButton || gFloatingCCButton.superview != window) {
        [gFloatingCCButton removeFromSuperview];
        gFloatingCCButton = mvse_makeFloatingButton(@"CC",
                                                    [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:0.9],
                                                    140.0,
                                                    @selector(openHamoCC:));
        [window addSubview:gFloatingCCButton];
    }
    [window bringSubviewToFront:gFloatingCCButton];

    if (!gFloatingGlitchButton || gFloatingGlitchButton.superview != window) {
        [gFloatingGlitchButton removeFromSuperview];
        gFloatingGlitchButton = mvse_makeFloatingButton(@"GL",
                                                        [UIColor colorWithRed:1.0 green:0.35 blue:0.55 alpha:0.9],
                                                        192.0,
                                                        @selector(openHamoGlitch:));
        [window addSubview:gFloatingGlitchButton];
    }
    [window bringSubviewToFront:gFloatingGlitchButton];
}

static void mvse_scheduleButtonAttach(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        mvse_installFloatingButtons();
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        mvse_installFloatingButtons();
    });
}

%hook UIView

- (void)didMoveToWindow {
    %orig;
    if (self.window && (self.subviews.count >= 3 || [self isKindOfClass:[UIButton class]] || [self isKindOfClass:[UILabel class]])) {
        mvse_scheduleMenuScan();
    }
}

%end

%hook UIViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    mvse_scheduleMenuScan();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        mvse_installFloatingButtons();
    });
}

%end

%ctor {
    @autoreleasepool {
        %init;
        mvse_scheduleButtonAttach();
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                        object:nil
                                                         queue:[NSOperationQueue mainQueue]
                                                    usingBlock:^(NSNotification * _Nonnull note) {
            mvse_scheduleButtonAttach();
        }];
    }
}
