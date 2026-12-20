#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "HamoCCViewController.h"

// ============================================================
// MyVSExtras - Custom Features Dylib for Video Star
// v0.6.0:
//   - All 7 4K-calibrated CC filters (full 6-stage pipeline).
//   - Sideload-safe (no strict bundleIdentifier gate).
//   - Hooks UIView -didMoveToWindow & UIViewController -viewDidAppear:
//     so Video Star's overlay "New" menu is caught reliably and
//     "HAMO CC" is injected in the bottom-right slot next to HAMZ AI.
//   - Keeps a compact draggable "CC" button as fallback so HAMO CC
//     is always accessible.
// ============================================================

static const NSInteger kHamoCCButtonTag = 984210;
static UIButton *gFloatingButton = nil;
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

@interface MVSEMenuInjector : NSObject
+ (instancetype)shared;
- (void)openHamoCC:(id)sender;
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

static void mvse_collectMenuItems(UIView *root, NSMutableArray<UIView *> *outViews) {
    if (!root || root.hidden || root.alpha < 0.05) return;
    NSString *text = mvse_textForView(root);
    if (text.length > 0) {
        NSString *low = text.lowercaseString;
        if ([low containsString:@"hamz"] ||
            [low containsString:@"multi-layer"] ||
            [low containsString:@"multilayer"] ||
            [low containsString:@"re-effect"] ||
            [low containsString:@"transform"] ||
            [low containsString:@"velocity"] ||
            [low containsString:@"timing"] ||
            [low containsString:@"record video"]) {
            [outViews addObject:root];
        }
    }
    for (UIView *sub in root.subviews) {
        mvse_collectMenuItems(sub, outViews);
    }
}

static void mvse_tryInjectIntoNewMenu(UIView *rootView) {
    if (!rootView) return;
    @try {
        NSMutableArray<UIView *> *found = [NSMutableArray array];
        mvse_collectMenuItems(rootView, found);
        if (found.count < 3) return;

        UIView *hamzView = nil;
        UIView *timingView = nil;
        for (UIView *v in found) {
            NSString *t = (mvse_textForView(v) ?: @"").lowercaseString;
            if ([t containsString:@"hamz"]) hamzView = v;
            if ([t containsString:@"timing"]) timingView = v;
        }

        UIView *anchor = hamzView ?: timingView ?: found.lastObject;
        if ([anchor isKindOfClass:[UILabel class]] && anchor.superview && anchor.superview.superview) {
            anchor = anchor.superview;
        }
        UIView *container = anchor.superview;
        if (!container || [container viewWithTag:kHamoCCButtonTag]) return;

        CGRect targetFrame = anchor.frame;
        UIView *timingHost = timingView;
        if (timingHost && [timingHost isKindOfClass:[UILabel class]] && timingHost.superview && timingHost.superview != container) {
            timingHost = timingHost.superview;
        }
        if (hamzView && timingHost && timingHost.superview == container) {
            targetFrame = CGRectMake(timingHost.frame.origin.x,
                                     anchor.frame.origin.y,
                                     timingHost.frame.size.width,
                                     anchor.frame.size.height);
        } else {
            targetFrame.origin.x = container.bounds.size.width - anchor.frame.origin.x - anchor.frame.size.width;
        }

        UIButton *hamoBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        hamoBtn.tag = kHamoCCButtonTag;
        hamoBtn.frame = targetFrame;
        hamoBtn.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.88];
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
    } @catch (NSException *exception) {
    }
}

static void mvse_scheduleMenuScan(void) {
    if (gScanScheduled) return;
    gScanScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        gScanScheduled = NO;
        UIWindow *w = mvse_activeWindow();
        if (w) mvse_tryInjectIntoNewMenu(w);
    });
}

static void mvse_installFloatingButton(void) {
    UIWindow *window = mvse_activeWindow();
    if (!window) return;

    if (gFloatingButton && gFloatingButton.superview == window) {
        [window bringSubviewToFront:gFloatingButton];
        return;
    }
    if (gFloatingButton) {
        [gFloatingButton removeFromSuperview];
    }

    CGFloat size = 44.0;
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(window.bounds.size.width - size - 14.0, 140.0, size, size);
    btn.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.86];
    btn.layer.cornerRadius = size / 2.0;
    btn.layer.borderWidth = 1.5;
    btn.layer.borderColor = [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:0.9].CGColor;
    [btn setTitle:@"CC" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    btn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;

    [btn addTarget:[MVSEMenuInjector shared] action:@selector(openHamoCC:) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:[MVSEMenuInjector shared] action:@selector(handlePan:)];
    [btn addGestureRecognizer:pan];

    [window addSubview:btn];
    [window bringSubviewToFront:btn];
    gFloatingButton = btn;
}

static void mvse_scheduleButtonAttach(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        mvse_installFloatingButton();
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        mvse_installFloatingButton();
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
        mvse_installFloatingButton();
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
