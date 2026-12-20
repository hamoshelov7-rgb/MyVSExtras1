#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "HamoCCViewController.h"

// ============================================================
// MyVSExtras - Modular Custom Features Dylib for Video Star
// Features:
//   1. HAMO CC (Transform-style editor + 7 embedded 3D LUTs)
// ============================================================

static UIButton *gFloatingButton = nil;

static UIWindow *mvse_activeWindow(void) {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive &&
                [scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in ws.windows) {
                    if (w.isKeyWindow) return w;
                }
                if (ws.windows.count > 0) return ws.windows.firstObject;
            }
        }
    }
    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return [UIApplication sharedApplication].keyWindow;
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

@interface MVSEMenuHandler : NSObject
+ (instancetype)shared;
- (void)showMenu;
- (void)handlePan:(UIPanGestureRecognizer *)pan;
@end

@implementation MVSEMenuHandler

+ (instancetype)shared {
    static MVSEMenuHandler *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MVSEMenuHandler alloc] init];
    });
    return instance;
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *btn = pan.view;
    UIView *superview = btn.superview;
    if (!superview) return;

    CGPoint translation = [pan translationInView:superview];
    CGPoint newCenter = CGPointMake(btn.center.x + translation.x, btn.center.y + translation.y);

    CGFloat halfW = btn.bounds.size.width / 2.0 + 8.0;
    CGFloat halfH = btn.bounds.size.height / 2.0 + 44.0;
    newCenter.x = MAX(halfW, MIN(superview.bounds.size.width - halfW, newCenter.x));
    newCenter.y = MAX(halfH, MIN(superview.bounds.size.height - halfH, newCenter.y));

    btn.center = newCenter;
    [pan setTranslation:CGPointZero inView:superview];
}

- (void)showMenu {
    UIViewController *topVC = mvse_topViewController();
    if (!topVC) return;

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"MyVSExtras"
                                                                   message:@"قائمة المميزات الإضافية"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];

    // ---- Feature 1: HAMO CC ----
    [sheet addAction:[UIAlertAction actionWithTitle:@"HAMO CC"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
        HamoCCViewController *ccVC = [[HamoCCViewController alloc] init];
        ccVC.modalPresentationStyle = UIModalPresentationFullScreen;
        [topVC presentViewController:ccVC animated:YES completion:nil];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"حالة الدايلب"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
        UIAlertController *ok = [UIAlertController alertControllerWithTitle:@"يعمل بنجاح"
                                                                    message:@"MyVSExtras.dylib مُفعّل مع ميزة HAMO CC (7 فلاتر LUT)."
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ok addAction:[UIAlertAction actionWithTitle:@"تم" style:UIAlertActionStyleCancel handler:nil]];
        [topVC presentViewController:ok animated:YES completion:nil];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"إغلاق"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];

    if (sheet.popoverPresentationController && gFloatingButton) {
        sheet.popoverPresentationController.sourceView = gFloatingButton;
        sheet.popoverPresentationController.sourceRect = gFloatingButton.bounds;
    }

    [topVC presentViewController:sheet animated:YES completion:nil];
}

@end

static void mvse_installFloatingButton(void) {
    if (gFloatingButton) return;
    UIWindow *window = mvse_activeWindow();
    if (!window) return;

    CGFloat size = 44.0;
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(window.bounds.size.width - size - 16.0, 120.0, size, size);
    btn.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.78];
    btn.layer.cornerRadius = size / 2.0;
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
    [btn setTitle:@"+" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:24.0];
    btn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;

    [btn addTarget:[MVSEMenuHandler shared] action:@selector(showMenu) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:[MVSEMenuHandler shared] action:@selector(handlePan:)];
    [btn addGestureRecognizer:pan];

    [window addSubview:btn];
    gFloatingButton = btn;
}

%ctor {
    @autoreleasepool {
        NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
        if (![bundleID isEqualToString:@"com.frontierdesign.videostar"]) {
            return;
        }
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                        object:nil
                                                         queue:[NSOperationQueue mainQueue]
                                                    usingBlock:^(NSNotification * _Nonnull note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                mvse_installFloatingButton();
            });
        }];
    }
}
