#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "HamoCCViewController.h"

// ============================================================
// MyVSExtras - Custom Features Dylib for Video Star
// v0.3.0:
//   - Removes the floating "+" button from the Home screen.
//   - Dynamically detects Video Star's "New" popup menu
//     (matching HAMZ AI / Multi-Layer / Re-Effect / Transform)
//     and injects "HAMO CC" right next to "HAMZ AI".
// ============================================================

static const NSInteger kHamoCCButtonTag = 984210;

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

static void mvse_presentHamoCC(void) {
    UIViewController *topVC = mvse_topViewController();
    if (!topVC) return;
    HamoCCViewController *ccVC = [[HamoCCViewController alloc] init];
    ccVC.modalPresentationStyle = UIModalPresentationFullScreen;
    [topVC presentViewController:ccVC animated:YES completion:nil];
}

@interface MVSEMenuInjector : NSObject
+ (instancetype)shared;
- (void)openHamoCC:(UIButton *)sender;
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

- (void)openHamoCC:(UIButton *)sender {
    // Dismiss the "New" popup menu if it's a presented controller, then show HAMO CC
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

// Recursively find buttons matching target titles inside a view hierarchy
static void mvse_collectMatchingButtons(UIView *root, NSMutableArray<UIButton *> *outButtons) {
    if (!root || root.hidden || root.alpha < 0.05) return;
    if ([root isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)root;
        NSString *title = [[btn titleForState:UIControlStateNormal] lowercaseString] ?: @"";
        NSString *labelText = [btn.titleLabel.text lowercaseString] ?: @"";
        NSString *combined = [title stringByAppendingString:labelText];
        if ([combined containsString:@"hamz"] ||
            [combined containsString:@"multi-layer"] ||
            [combined containsString:@"multilayer"] ||
            [combined containsString:@"re-effect"] ||
            [combined containsString:@"transform"] ||
            [combined containsString:@"velocity"] ||
            [combined containsString:@"timing"]) {
            [outButtons addObject:btn];
        }
    }
    for (UIView *sub in root.subviews) {
        mvse_collectMatchingButtons(sub, outButtons);
    }
}

static void mvse_tryInjectIntoNewMenu(UIView *rootView) {
    if (!rootView) return;
    @try {
        NSMutableArray<UIButton *> *found = [NSMutableArray array];
        mvse_collectMatchingButtons(rootView, found);
        if (found.count < 3) return; // Not the "New" popup grid

        // Find the bottom-left anchor button ("HAMZ AI" or "Timing")
        UIButton *hamzBtn = nil;
        UIButton *timingBtn = nil;
        for (UIButton *b in found) {
            NSString *t = [([b titleForState:UIControlStateNormal] ?: b.titleLabel.text ?: @"") lowercaseString];
            if ([t containsString:@"hamz"]) hamzBtn = b;
            if ([t containsString:@"timing"]) timingBtn = b;
        }

        UIButton *anchorBtn = hamzBtn ?: timingBtn ?: found.lastObject;
        UIView *container = anchorBtn.superview;
        if (!container || [container viewWithTag:kHamoCCButtonTag]) return;

        // Calculate right-column X position from the existing grid buttons
        CGRect targetFrame = anchorBtn.frame;
        if (hamzBtn && timingBtn && timingBtn.superview == container) {
            targetFrame = CGRectMake(timingBtn.frame.origin.x,
                                     hamzBtn.frame.origin.y,
                                     timingBtn.frame.size.width,
                                     hamzBtn.frame.size.height);
        } else {
            // Find another button in the right column to mirror its X & width
            for (UIButton *b in found) {
                if (b != anchorBtn && b.superview == container && b.frame.origin.x > anchorBtn.frame.origin.x + 20.0) {
                    targetFrame.origin.x = b.frame.origin.x;
                    targetFrame.size.width = b.frame.size.width;
                    break;
                }
            }
        }

        UIButton *hamoBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        hamoBtn.tag = kHamoCCButtonTag;
        hamoBtn.frame = targetFrame;
        hamoBtn.backgroundColor = anchorBtn.backgroundColor;
        hamoBtn.layer.cornerRadius = anchorBtn.layer.cornerRadius;
        hamoBtn.layer.borderWidth = anchorBtn.layer.borderWidth;
        hamoBtn.layer.borderColor = anchorBtn.layer.borderColor;
        [hamoBtn setTitle:@"HAMO CC" forState:UIControlStateNormal];
        UIColor *titleColor = [anchorBtn titleColorForState:UIControlStateNormal] ?: [UIColor whiteColor];
        [hamoBtn setTitleColor:titleColor forState:UIControlStateNormal];
        hamoBtn.titleLabel.font = anchorBtn.titleLabel.font ?: [UIFont boldSystemFontOfSize:14];
        hamoBtn.titleLabel.adjustsFontSizeToFitWidth = YES;
        hamoBtn.titleLabel.minimumScaleFactor = 0.7;
        hamoBtn.autoresizingMask = anchorBtn.autoresizingMask;

        [hamoBtn addTarget:[MVSEMenuInjector shared] action:@selector(openHamoCC:) forControlEvents:UIControlEventTouchUpInside];
        [container addSubview:hamoBtn];
    } @catch (NSException *exception) {
        // Safely ignore any unexpected view hierarchy mutations
    }
}

%hook UIViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if ([self isKindOfClass:[UIAlertController class]]) {
        UIAlertController *alert = (UIAlertController *)self;
        NSString *joined = @"";
        for (UIAlertAction *a in alert.actions) {
            joined = [joined stringByAppendingFormat:@" %@", (a.title ?: @"").lowercaseString];
        }
        if ([joined containsString:@"hamz"] ||
            ([joined containsString:@"multi-layer"] && [joined containsString:@"transform"])) {
            // Avoid adding duplicate action
            BOOL alreadyAdded = NO;
            for (UIAlertAction *a in alert.actions) {
                if ([a.title isEqualToString:@"HAMO CC"]) {
                    alreadyAdded = YES;
                    break;
                }
            }
            if (!alreadyAdded) {
                [alert addAction:[UIAlertAction actionWithTitle:@"HAMO CC"
                                                          style:UIAlertActionStyleDefault
                                                        handler:^(UIAlertAction * _Nonnull action) {
                    mvse_presentHamoCC();
                }]];
            }
        }
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        mvse_tryInjectIntoNewMenu(self.view);
        mvse_tryInjectIntoNewMenu(mvse_activeWindow());
    });
}

%end

%hook UIView

- (void)didMoveToSuperview {
    %orig;
    if (self.superview && self.subviews.count >= 4) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            mvse_tryInjectIntoNewMenu(self);
        });
    }
}

%end

%ctor {
    @autoreleasepool {
        NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
        if (![bundleID isEqualToString:@"com.frontierdesign.videostar"]) {
            return;
        }
        %init;
    }
}
