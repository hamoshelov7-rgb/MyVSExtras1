#import "HamoHDViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Metal/Metal.h>
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <math.h>

typedef NS_ENUM(NSInteger, HamoHDScaleMode) {
    HamoHDScaleMode2x = 0,
    HamoHDScaleMode4K = 1,
    HamoHDScaleMode4xUltra = 2
};

typedef NS_ENUM(NSInteger, HamoHDPreset) {
    HamoHDPresetNatural = 0,
    HamoHDPresetCinema = 1,
    HamoHDPresetUltraMax = 2
};

@interface HamoHDViewController () <PHPickerViewControllerDelegate>

// Core Image / Metal GPU Engine
@property (nonatomic, strong) CIContext *ciContext;
@property (nonatomic, strong) dispatch_queue_t renderQueue;

// Media state
@property (nonatomic, strong, nullable) UIImage *originalImage;
@property (nonatomic, strong, nullable) UIImage *previewEnhancedImage;
@property (nonatomic, strong, nullable) NSURL *selectedVideoURL;
@property (nonatomic, assign) BOOL isVideo;
@property (nonatomic, assign) BOOL showingOriginal;
@property (nonatomic, assign) BOOL isExporting;
@property (nonatomic, assign) BOOL cancelRequested;

// Settings
@property (nonatomic, assign) HamoHDScaleMode scaleMode;
@property (nonatomic, assign) HamoHDPreset selectedPreset;
@property (nonatomic, assign) float clarityValue;
@property (nonatomic, assign) float sharpenValue;
@property (nonatomic, assign) float denoiseValue;
@property (nonatomic, assign) float punchValue;

// UI
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *contentView;
@property (nonatomic, strong) UIImageView *previewImageView;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UILabel *infoBadgeLabel;
@property (nonatomic, strong) UIButton *compareButton;
@property (nonatomic, strong) UISegmentedControl *scaleControl;
@property (nonatomic, strong) UISegmentedControl *presetControl;

@property (nonatomic, strong) UISlider *claritySlider;
@property (nonatomic, strong) UILabel *clarityValLabel;
@property (nonatomic, strong) UISlider *sharpenSlider;
@property (nonatomic, strong) UILabel *sharpenValLabel;
@property (nonatomic, strong) UISlider *denoiseSlider;
@property (nonatomic, strong) UILabel *denoiseValLabel;
@property (nonatomic, strong) UISlider *punchSlider;
@property (nonatomic, strong) UILabel *punchValLabel;

@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *pickButton;
@property (nonatomic, strong) UIButton *exportButton;

@property (nonatomic, assign) NSUInteger previewToken;

@end

@implementation HamoHDViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.043 green:0.051 blue:0.071 alpha:1.0];

    id<MTLDevice> mtlDevice = MTLCreateSystemDefaultDevice();
    if (mtlDevice) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        NSDictionary *opts = @{
            kCIContextWorkingColorSpace: (__bridge id)cs,
            kCIContextOutputColorSpace: (__bridge id)cs,
            kCIContextUseSoftwareRenderer: @NO,
            kCIContextCacheIntermediates: @NO
        };
        self.ciContext = [CIContext contextWithMTLDevice:mtlDevice options:opts];
        CGColorSpaceRelease(cs);
    } else {
        self.ciContext = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @NO}];
    }
    self.renderQueue = dispatch_queue_create("com.hamo.hd.render", DISPATCH_QUEUE_SERIAL);

    // Default to Ultra Max 4K
    self.scaleMode = HamoHDScaleMode4K;
    self.selectedPreset = HamoHDPresetUltraMax;
    self.clarityValue = 0.72f;
    self.sharpenValue = 0.68f;
    self.denoiseValue = 0.35f;
    self.punchValue = 0.45f;

    [self buildUI];
    [self syncPresetUI];
}

#pragma mark - UI Construction

- (void)buildUI {
    // Top Header
    UIView *header = [[UIView alloc] init];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:header];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightBold];
    closeBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    closeBtn.layer.cornerRadius = 17;
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:closeBtn];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = @"HAMO HD";
    titleLabel.textColor = [UIColor whiteColor];
    titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightHeavy];
    [header addSubview:titleLabel];

    UILabel *badge = [[UILabel alloc] init];
    badge.translatesAutoresizingMaskIntoConstraints = NO;
    badge.text = @"  4K ULTRA  ";
    badge.textColor = [UIColor colorWithRed:0.05 green:0.08 blue:0.12 alpha:1.0];
    badge.backgroundColor = [UIColor colorWithRed:0.22 green:0.74 blue:0.97 alpha:1.0];
    badge.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBlack];
    badge.layer.cornerRadius = 9;
    badge.clipsToBounds = YES;
    [header addSubview:badge];

    // Scroll View
    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:self.scrollView];

    self.contentView = [[UIView alloc] init];
    self.contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:self.contentView];

    // Preview Container
    UIView *previewBox = [[UIView alloc] init];
    previewBox.translatesAutoresizingMaskIntoConstraints = NO;
    previewBox.backgroundColor = [UIColor colorWithRed:0.082 green:0.098 blue:0.133 alpha:1.0];
    previewBox.layer.cornerRadius = 18;
    previewBox.layer.borderWidth = 1.0;
    previewBox.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.09].CGColor;
    previewBox.clipsToBounds = YES;
    [self.contentView addSubview:previewBox];

    self.previewImageView = [[UIImageView alloc] init];
    self.previewImageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.previewImageView.contentMode = UIViewContentModeScaleAspectFit;
    [previewBox addSubview:self.previewImageView];

    self.placeholderLabel = [[UILabel alloc] init];
    self.placeholderLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.placeholderLabel.text = @"اختر صورة أو فيديو\nلرفع الجودة والدقة لأعلى مستوى";
    self.placeholderLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    self.placeholderLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    self.placeholderLabel.textAlignment = NSTextAlignmentCenter;
    self.placeholderLabel.numberOfLines = 2;
    [previewBox addSubview:self.placeholderLabel];

    self.infoBadgeLabel = [[UILabel alloc] init];
    self.infoBadgeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.infoBadgeLabel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
    self.infoBadgeLabel.textColor = [UIColor colorWithRed:0.49 green:0.87 blue:1.0 alpha:1.0];
    self.infoBadgeLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightBold];
    self.infoBadgeLabel.layer.cornerRadius = 8;
    self.infoBadgeLabel.clipsToBounds = YES;
    self.infoBadgeLabel.hidden = YES;
    [previewBox addSubview:self.infoBadgeLabel];

    self.compareButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.compareButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.compareButton setTitle:@"اضغط مطولاً: قبل" forState:UIControlStateNormal];
    [self.compareButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.compareButton.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    self.compareButton.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.68];
    self.compareButton.layer.cornerRadius = 12;
    self.compareButton.contentEdgeInsets = UIEdgeInsetsMake(6, 12, 6, 12);
    self.compareButton.hidden = YES;
    [self.compareButton addTarget:self action:@selector(compareDown) forControlEvents:UIControlEventTouchDown];
    [self.compareButton addTarget:self action:@selector(compareUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [previewBox addSubview:self.compareButton];

    // Pick Media Button
    self.pickButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.pickButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.pickButton setTitle:@"اختيار صورة أو فيديو" forState:UIControlStateNormal];
    [self.pickButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.pickButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    self.pickButton.backgroundColor = [UIColor colorWithRed:0.13 green:0.16 blue:0.22 alpha:1.0];
    self.pickButton.layer.cornerRadius = 14;
    self.pickButton.layer.borderWidth = 1.0;
    self.pickButton.layer.borderColor = [UIColor colorWithRed:0.22 green:0.74 blue:0.97 alpha:0.45].CGColor;
    [self.pickButton addTarget:self action:@selector(pickMediaTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:self.pickButton];

    // Scale Mode Card
    UIView *scaleCard = [self makeCard];
    [self.contentView addSubview:scaleCard];

    UILabel *scaleTitle = [self makeSectionTitle:@"دقة التصدير (Resolution)"];
    [scaleCard addSubview:scaleTitle];

    self.scaleControl = [[UISegmentedControl alloc] initWithItems:@[@"2× HD", @"4K MAX", @"4× ULTRA"]];
    self.scaleControl.translatesAutoresizingMaskIntoConstraints = NO;
    self.scaleControl.selectedSegmentIndex = 1;
    self.scaleControl.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    if (@available(iOS 13.0, *)) {
        self.scaleControl.selectedSegmentTintColor = [UIColor colorWithRed:0.22 green:0.74 blue:0.97 alpha:1.0];
    }
    [self.scaleControl setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor], NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightBold]} forState:UIControlStateNormal];
    [self.scaleControl setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor colorWithRed:0.04 green:0.06 blue:0.10 alpha:1.0], NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightBlack]} forState:UIControlStateSelected];
    [self.scaleControl addTarget:self action:@selector(scaleChanged:) forControlEvents:UIControlEventValueChanged];
    [scaleCard addSubview:self.scaleControl];

    // Preset Card
    UILabel *presetTitle = [self makeSectionTitle:@"نمط التحسين"];
    [scaleCard addSubview:presetTitle];

    self.presetControl = [[UISegmentedControl alloc] initWithItems:@[@"طبيعي", @"سينمائي", @"أقصى دقة"]];
    self.presetControl.translatesAutoresizingMaskIntoConstraints = NO;
    self.presetControl.selectedSegmentIndex = 2;
    self.presetControl.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    if (@available(iOS 13.0, *)) {
        self.presetControl.selectedSegmentTintColor = [UIColor colorWithRed:0.98 green:0.80 blue:0.08 alpha:1.0];
    }
    [self.presetControl setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor], NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightBold]} forState:UIControlStateNormal];
    [self.presetControl setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor colorWithRed:0.06 green:0.06 blue:0.06 alpha:1.0], NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightBlack]} forState:UIControlStateSelected];
    [self.presetControl addTarget:self action:@selector(presetChanged:) forControlEvents:UIControlEventValueChanged];
    [scaleCard addSubview:self.presetControl];

    // Sliders Card
    UIView *slidersCard = [self makeCard];
    [self.contentView addSubview:slidersCard];

    UILabel *clTitle = [self makeSliderLabel:@"الوضوح والتفاصيل (Clarity)"];
    self.clarityValLabel = [self makeValueLabel];
    self.claritySlider = [self makeSliderWithValue:self.clarityValue];
    [self.claritySlider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [slidersCard addSubview:clTitle];
    [slidersCard addSubview:self.clarityValLabel];
    [slidersCard addSubview:self.claritySlider];

    UILabel *shTitle = [self makeSliderLabel:@"الحدة الدقيقة (Sharpen)"];
    self.sharpenValLabel = [self makeValueLabel];
    self.sharpenSlider = [self makeSliderWithValue:self.sharpenValue];
    [self.sharpenSlider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [slidersCard addSubview:shTitle];
    [slidersCard addSubview:self.sharpenValLabel];
    [slidersCard addSubview:self.sharpenSlider];

    UILabel *dnTitle = [self makeSliderLabel:@"تنقية النويز والضبابية (Denoise)"];
    self.denoiseValLabel = [self makeValueLabel];
    self.denoiseSlider = [self makeSliderWithValue:self.denoiseValue];
    [self.denoiseSlider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [slidersCard addSubview:dnTitle];
    [slidersCard addSubview:self.denoiseValLabel];
    [slidersCard addSubview:self.denoiseSlider];

    UILabel *pnTitle = [self makeSliderLabel:@"التباين والحيوية (Punch)"];
    self.punchValLabel = [self makeValueLabel];
    self.punchSlider = [self makeSliderWithValue:self.punchValue];
    [self.punchSlider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [slidersCard addSubview:pnTitle];
    [slidersCard addSubview:self.punchValLabel];
    [slidersCard addSubview:self.punchSlider];

    // Progress & Status
    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.progressView.translatesAutoresizingMaskIntoConstraints = NO;
    self.progressView.trackTintColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    self.progressView.progressTintColor = [UIColor colorWithRed:0.22 green:0.74 blue:0.97 alpha:1.0];
    self.progressView.hidden = YES;
    [self.contentView addSubview:self.progressView];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.75];
    self.statusLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.text = @"جاهز — يعمل أوفلاين عبر Metal GPU";
    [self.contentView addSubview:self.statusLabel];

    // Export Button
    self.exportButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.exportButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.exportButton setTitle:@"تحسين وحفظ بأعلى جودة" forState:UIControlStateNormal];
    [self.exportButton setTitleColor:[UIColor colorWithRed:0.04 green:0.06 blue:0.10 alpha:1.0] forState:UIControlStateNormal];
    self.exportButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBlack];
    self.exportButton.backgroundColor = [UIColor colorWithRed:0.22 green:0.74 blue:0.97 alpha:1.0];
    self.exportButton.layer.cornerRadius = 15;
    self.exportButton.enabled = NO;
    self.exportButton.alpha = 0.45;
    [self.exportButton addTarget:self action:@selector(exportTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:self.exportButton];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        // Header
        [header.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [header.heightAnchor constraintEqualToConstant:44],

        [closeBtn.leadingAnchor constraintEqualToAnchor:header.leadingAnchor],
        [closeBtn.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [closeBtn.widthAnchor constraintEqualToConstant:34],
        [closeBtn.heightAnchor constraintEqualToConstant:34],

        [titleLabel.centerXAnchor constraintEqualToAnchor:header.centerXAnchor constant:-28],
        [titleLabel.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],

        [badge.leadingAnchor constraintEqualToAnchor:titleLabel.trailingAnchor constant:8],
        [badge.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [badge.heightAnchor constraintEqualToConstant:18],

        // Scroll
        [self.scrollView.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:8],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],

        [self.contentView.topAnchor constraintEqualToAnchor:self.scrollView.topAnchor],
        [self.contentView.leadingAnchor constraintEqualToAnchor:self.scrollView.leadingAnchor],
        [self.contentView.trailingAnchor constraintEqualToAnchor:self.scrollView.trailingAnchor],
        [self.contentView.bottomAnchor constraintEqualToAnchor:self.scrollView.bottomAnchor],
        [self.contentView.widthAnchor constraintEqualToAnchor:self.scrollView.widthAnchor],

        // Preview
        [previewBox.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
        [previewBox.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [previewBox.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [previewBox.heightAnchor constraintEqualToConstant:300],

        [self.previewImageView.topAnchor constraintEqualToAnchor:previewBox.topAnchor],
        [self.previewImageView.leadingAnchor constraintEqualToAnchor:previewBox.leadingAnchor],
        [self.previewImageView.trailingAnchor constraintEqualToAnchor:previewBox.trailingAnchor],
        [self.previewImageView.bottomAnchor constraintEqualToAnchor:previewBox.bottomAnchor],

        [self.placeholderLabel.centerXAnchor constraintEqualToAnchor:previewBox.centerXAnchor],
        [self.placeholderLabel.centerYAnchor constraintEqualToAnchor:previewBox.centerYAnchor],

        [self.infoBadgeLabel.topAnchor constraintEqualToAnchor:previewBox.topAnchor constant:10],
        [self.infoBadgeLabel.leadingAnchor constraintEqualToAnchor:previewBox.leadingAnchor constant:10],
        [self.infoBadgeLabel.heightAnchor constraintEqualToConstant:22],

        [self.compareButton.bottomAnchor constraintEqualToAnchor:previewBox.bottomAnchor constant:-10],
        [self.compareButton.trailingAnchor constraintEqualToAnchor:previewBox.trailingAnchor constant:-10],

        // Pick button
        [self.pickButton.topAnchor constraintEqualToAnchor:previewBox.bottomAnchor constant:12],
        [self.pickButton.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.pickButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [self.pickButton.heightAnchor constraintEqualToConstant:46],

        // Scale & Preset card
        [scaleCard.topAnchor constraintEqualToAnchor:self.pickButton.bottomAnchor constant:12],
        [scaleCard.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [scaleCard.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],

        [scaleTitle.topAnchor constraintEqualToAnchor:scaleCard.topAnchor constant:12],
        [scaleTitle.leadingAnchor constraintEqualToAnchor:scaleCard.leadingAnchor constant:14],
        [scaleTitle.trailingAnchor constraintEqualToAnchor:scaleCard.trailingAnchor constant:-14],

        [self.scaleControl.topAnchor constraintEqualToAnchor:scaleTitle.bottomAnchor constant:8],
        [self.scaleControl.leadingAnchor constraintEqualToAnchor:scaleCard.leadingAnchor constant:14],
        [self.scaleControl.trailingAnchor constraintEqualToAnchor:scaleCard.trailingAnchor constant:-14],
        [self.scaleControl.heightAnchor constraintEqualToConstant:34],

        [presetTitle.topAnchor constraintEqualToAnchor:self.scaleControl.bottomAnchor constant:14],
        [presetTitle.leadingAnchor constraintEqualToAnchor:scaleCard.leadingAnchor constant:14],
        [presetTitle.trailingAnchor constraintEqualToAnchor:scaleCard.trailingAnchor constant:-14],

        [self.presetControl.topAnchor constraintEqualToAnchor:presetTitle.bottomAnchor constant:8],
        [self.presetControl.leadingAnchor constraintEqualToAnchor:scaleCard.leadingAnchor constant:14],
        [self.presetControl.trailingAnchor constraintEqualToAnchor:scaleCard.trailingAnchor constant:-14],
        [self.presetControl.heightAnchor constraintEqualToConstant:34],
        [self.presetControl.bottomAnchor constraintEqualToAnchor:scaleCard.bottomAnchor constant:-14],

        // Sliders card
        [slidersCard.topAnchor constraintEqualToAnchor:scaleCard.bottomAnchor constant:12],
        [slidersCard.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [slidersCard.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],

        [clTitle.topAnchor constraintEqualToAnchor:slidersCard.topAnchor constant:12],
        [clTitle.leadingAnchor constraintEqualToAnchor:slidersCard.leadingAnchor constant:14],
        [self.clarityValLabel.centerYAnchor constraintEqualToAnchor:clTitle.centerYAnchor],
        [self.clarityValLabel.trailingAnchor constraintEqualToAnchor:slidersCard.trailingAnchor constant:-14],
        [self.claritySlider.topAnchor constraintEqualToAnchor:clTitle.bottomAnchor constant:4],
        [self.claritySlider.leadingAnchor constraintEqualToAnchor:slidersCard.leadingAnchor constant:14],
        [self.claritySlider.trailingAnchor constraintEqualToAnchor:slidersCard.trailingAnchor constant:-14],

        [shTitle.topAnchor constraintEqualToAnchor:self.claritySlider.bottomAnchor constant:10],
        [shTitle.leadingAnchor constraintEqualToAnchor:slidersCard.leadingAnchor constant:14],
        [self.sharpenValLabel.centerYAnchor constraintEqualToAnchor:shTitle.centerYAnchor],
        [self.sharpenValLabel.trailingAnchor constraintEqualToAnchor:slidersCard.trailingAnchor constant:-14],
        [self.sharpenSlider.topAnchor constraintEqualToAnchor:shTitle.bottomAnchor constant:4],
        [self.sharpenSlider.leadingAnchor constraintEqualToAnchor:slidersCard.leadingAnchor constant:14],
        [self.sharpenSlider.trailingAnchor constraintEqualToAnchor:slidersCard.trailingAnchor constant:-14],

        [dnTitle.topAnchor constraintEqualToAnchor:self.sharpenSlider.bottomAnchor constant:10],
        [dnTitle.leadingAnchor constraintEqualToAnchor:slidersCard.leadingAnchor constant:14],
        [self.denoiseValLabel.centerYAnchor constraintEqualToAnchor:dnTitle.centerYAnchor],
        [self.denoiseValLabel.trailingAnchor constraintEqualToAnchor:slidersCard.trailingAnchor constant:-14],
        [self.denoiseSlider.topAnchor constraintEqualToAnchor:dnTitle.bottomAnchor constant:4],
        [self.denoiseSlider.leadingAnchor constraintEqualToAnchor:slidersCard.leadingAnchor constant:14],
        [self.denoiseSlider.trailingAnchor constraintEqualToAnchor:slidersCard.trailingAnchor constant:-14],

        [pnTitle.topAnchor constraintEqualToAnchor:self.denoiseSlider.bottomAnchor constant:10],
        [pnTitle.leadingAnchor constraintEqualToAnchor:slidersCard.leadingAnchor constant:14],
        [self.punchValLabel.centerYAnchor constraintEqualToAnchor:pnTitle.centerYAnchor],
        [self.punchValLabel.trailingAnchor constraintEqualToAnchor:slidersCard.trailingAnchor constant:-14],
        [self.punchSlider.topAnchor constraintEqualToAnchor:pnTitle.bottomAnchor constant:4],
        [self.punchSlider.leadingAnchor constraintEqualToAnchor:slidersCard.leadingAnchor constant:14],
        [self.punchSlider.trailingAnchor constraintEqualToAnchor:slidersCard.trailingAnchor constant:-14],
        [self.punchSlider.bottomAnchor constraintEqualToAnchor:slidersCard.bottomAnchor constant:-14],

        // Progress & Status
        [self.progressView.topAnchor constraintEqualToAnchor:slidersCard.bottomAnchor constant:14],
        [self.progressView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:20],
        [self.progressView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-20],

        [self.statusLabel.topAnchor constraintEqualToAnchor:self.progressView.bottomAnchor constant:8],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],

        // Export
        [self.exportButton.topAnchor constraintEqualToAnchor:self.statusLabel.bottomAnchor constant:12],
        [self.exportButton.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [self.exportButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
        [self.exportButton.heightAnchor constraintEqualToConstant:52],
        [self.exportButton.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-24]
    ]];
}

- (UIView *)makeCard {
    UIView *v = [[UIView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.backgroundColor = [UIColor colorWithRed:0.082 green:0.098 blue:0.133 alpha:1.0];
    v.layer.cornerRadius = 16;
    v.layer.borderWidth = 1.0;
    v.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.07].CGColor;
    return v;
}

- (UILabel *)makeSectionTitle:(NSString *)text {
    UILabel *l = [[UILabel alloc] init];
    l.translatesAutoresizingMaskIntoConstraints = NO;
    l.text = text;
    l.textColor = [UIColor colorWithWhite:1.0 alpha:0.85];
    l.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    l.textAlignment = NSTextAlignmentRight;
    return l;
}

- (UILabel *)makeSliderLabel:(NSString *)text {
    UILabel *l = [[UILabel alloc] init];
    l.translatesAutoresizingMaskIntoConstraints = NO;
    l.text = text;
    l.textColor = [UIColor colorWithWhite:1.0 alpha:0.82];
    l.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    return l;
}

- (UILabel *)makeValueLabel {
    UILabel *l = [[UILabel alloc] init];
    l.translatesAutoresizingMaskIntoConstraints = NO;
    l.textColor = [UIColor colorWithRed:0.22 green:0.74 blue:0.97 alpha:1.0];
    l.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightBold];
    l.text = @"0%";
    return l;
}

- (UISlider *)makeSliderWithValue:(float)value {
    UISlider *s = [[UISlider alloc] init];
    s.translatesAutoresizingMaskIntoConstraints = NO;
    s.minimumValue = 0.0f;
    s.maximumValue = 1.0f;
    s.value = value;
    s.minimumTrackTintColor = [UIColor colorWithRed:0.22 green:0.74 blue:0.97 alpha:1.0];
    s.maximumTrackTintColor = [UIColor colorWithWhite:1.0 alpha:0.15];
    return s;
}

#pragma mark - Actions

- (void)closeTapped {
    if (self.isExporting) {
        self.cancelRequested = YES;
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)compareDown {
    if (!self.originalImage) return;
    self.showingOriginal = YES;
    self.previewImageView.image = self.originalImage;
    [self.compareButton setTitle:@"الأصل (قبل)" forState:UIControlStateNormal];
}

- (void)compareUp {
    if (!self.previewEnhancedImage) return;
    self.showingOriginal = NO;
    self.previewImageView.image = self.previewEnhancedImage;
    [self.compareButton setTitle:@"اضغط مطولاً: قبل" forState:UIControlStateNormal];
}

- (void)scaleChanged:(UISegmentedControl *)sender {
    self.scaleMode = (HamoHDScaleMode)sender.selectedSegmentIndex;
    [self updateInfoBadge];
    [self refreshPreview];
}

- (void)presetChanged:(UISegmentedControl *)sender {
    self.selectedPreset = (HamoHDPreset)sender.selectedSegmentIndex;
    if (self.selectedPreset == HamoHDPresetNatural) {
        self.clarityValue = 0.38f;
        self.sharpenValue = 0.35f;
        self.denoiseValue = 0.25f;
        self.punchValue = 0.22f;
    } else if (self.selectedPreset == HamoHDPresetCinema) {
        self.clarityValue = 0.62f;
        self.sharpenValue = 0.55f;
        self.denoiseValue = 0.30f;
        self.punchValue = 0.52f;
    } else {
        self.clarityValue = 0.78f;
        self.sharpenValue = 0.72f;
        self.denoiseValue = 0.38f;
        self.punchValue = 0.45f;
    }
    [self syncPresetUI];
    [self refreshPreview];
}

- (void)syncPresetUI {
    self.claritySlider.value = self.clarityValue;
    self.sharpenSlider.value = self.sharpenValue;
    self.denoiseSlider.value = self.denoiseValue;
    self.punchSlider.value = self.punchValue;
    [self updateValueLabels];
}

- (void)sliderChanged:(UISlider *)sender {
    self.clarityValue = self.claritySlider.value;
    self.sharpenValue = self.sharpenSlider.value;
    self.denoiseValue = self.denoiseSlider.value;
    self.punchValue = self.punchSlider.value;
    [self updateValueLabels];
    [self refreshPreview];
}

- (void)updateValueLabels {
    self.clarityValLabel.text = [NSString stringWithFormat:@"%.0f%%", self.clarityValue * 100.0f];
    self.sharpenValLabel.text = [NSString stringWithFormat:@"%.0f%%", self.sharpenValue * 100.0f];
    self.denoiseValLabel.text = [NSString stringWithFormat:@"%.0f%%", self.denoiseValue * 100.0f];
    self.punchValLabel.text = [NSString stringWithFormat:@"%.0f%%", self.punchValue * 100.0f];
}

#pragma mark - Media Picker

- (void)pickMediaTapped {
    if (self.isExporting) return;
    if (@available(iOS 14.0, *)) {
        PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
        config.selectionLimit = 1;
        config.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[
            [PHPickerFilter imagesFilter],
            [PHPickerFilter videosFilter]
        ]];
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    } else {
        [self showAlertTitle:@"تنبيه" message:@"ميزة اختيار الملفات تحتاج iOS 14 أو أحدث."];
    }
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)) {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *result = results.firstObject;
    if (!result) return;

    NSItemProvider *provider = result.itemProvider;
    self.statusLabel.text = @"جاري تحميل الملف...";

    if ([provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
        __weak typeof(self) weakSelf = self;
        [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
            if (!url || error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    weakSelf.statusLabel.text = @"تعذّر تحميل الفيديو";
                });
                return;
            }
            NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"hamo_hd_in_%@.mov", [NSUUID UUID].UUIDString]];
            NSURL *dst = [NSURL fileURLWithPath:tmpPath];
            [[NSFileManager defaultManager] removeItemAtURL:dst error:nil];
            NSError *copyErr = nil;
            [[NSFileManager defaultManager] copyItemAtURL:url toURL:dst error:&copyErr];
            if (copyErr) return;

            UIImage *thumb = [weakSelf extractVideoThumbnail:dst];
            dispatch_async(dispatch_get_main_queue(), ^{
                weakSelf.isVideo = YES;
                weakSelf.selectedVideoURL = dst;
                weakSelf.originalImage = thumb;
                weakSelf.placeholderLabel.hidden = YES;
                weakSelf.compareButton.hidden = NO;
                weakSelf.exportButton.enabled = YES;
                weakSelf.exportButton.alpha = 1.0;
                [weakSelf updateInfoBadge];
                [weakSelf refreshPreview];
            });
        }];
    } else if ([provider canLoadObjectOfClass:[UIImage class]]) {
        __weak typeof(self) weakSelf = self;
        [provider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
            UIImage *img = (UIImage *)object;
            if (![img isKindOfClass:[UIImage class]]) return;
            UIImage *normalized = [weakSelf normalizeImageOrientation:img];
            dispatch_async(dispatch_get_main_queue(), ^{
                weakSelf.isVideo = NO;
                weakSelf.selectedVideoURL = nil;
                weakSelf.originalImage = normalized;
                weakSelf.placeholderLabel.hidden = YES;
                weakSelf.compareButton.hidden = NO;
                weakSelf.exportButton.enabled = YES;
                weakSelf.exportButton.alpha = 1.0;
                [weakSelf updateInfoBadge];
                [weakSelf refreshPreview];
            });
        }];
    }
}

#pragma mark - Resolution Calculation

- (CGSize)targetOutputSizeForInputSize:(CGSize)inSize isVideo:(BOOL)isVideo {
    double maxEdge = isVideo ? 3840.0 : 4096.0;
    double w = fmax(1.0, inSize.width);
    double h = fmax(1.0, inSize.height);
    double longest = fmax(w, h);

    double scale = 1.0;
    if (self.scaleMode == HamoHDScaleMode2x) {
        scale = 2.0;
    } else if (self.scaleMode == HamoHDScaleMode4K) {
        scale = fmax(1.0, 3840.0 / longest);
    } else {
        scale = 4.0;
    }

    if (longest * scale > maxEdge) {
        scale = maxEdge / longest;
    }

    double outW = round((w * scale) / 2.0) * 2.0;
    double outH = round((h * scale) / 2.0) * 2.0;
    return CGSizeMake(fmax(2.0, outW), fmax(2.0, outH));
}

- (void)updateInfoBadge {
    if (!self.originalImage) {
        self.infoBadgeLabel.hidden = YES;
        return;
    }
    CGSize inSize = CGSizeMake(self.originalImage.size.width * self.originalImage.scale,
                                self.originalImage.size.height * self.originalImage.scale);
    if (self.isVideo && self.selectedVideoURL) {
        AVAsset *asset = [AVAsset assetWithURL:self.selectedVideoURL];
        AVAssetTrack *vt = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        if (vt) {
            CGSize ts = CGSizeApplyAffineTransform(vt.naturalSize, vt.preferredTransform);
            inSize = CGSizeMake(fabs(ts.width), fabs(ts.height));
        }
    }
    CGSize outSize = [self targetOutputSizeForInputSize:inSize isVideo:self.isVideo];
    NSString *kind = self.isVideo ? @"VIDEO" : @"PHOTO";
    self.infoBadgeLabel.text = [NSString stringWithFormat:@"  %@  %.0f×%.0f → %.0f×%.0f  ",
                                kind, inSize.width, inSize.height, outSize.width, outSize.height];
    self.infoBadgeLabel.hidden = NO;
}

#pragma mark - Multi-Stage Core Image / Metal HD Pipeline

- (CIImage *)applyHDPipelineToCIImage:(CIImage *)input
                           targetSize:(CGSize)targetSize
                        forPreviewOnly:(BOOL)forPreview {
    if (!input) return nil;
    CGRect srcRect = input.extent;
    if (CGRectIsEmpty(srcRect) || srcRect.size.width < 1.0 || srcRect.size.height < 1.0) {
        return input;
    }

    // Normalize origin to (0,0)
    CIImage *img = [input imageByApplyingTransform:CGAffineTransformMakeTranslation(-srcRect.origin.x, -srcRect.origin.y)];
    CGRect baseExtent = CGRectMake(0, 0, srcRect.size.width, srcRect.size.height);

    // Stage 1: Adaptive Pre-Upscale Denoise (removes JPEG / H.264 noise before scaling)
    if (self.denoiseValue > 0.01f) {
        CIFilter *nr = [CIFilter filterWithName:@"CINoiseReduction"];
        if (nr) {
            [nr setValue:img forKey:kCIInputImageKey];
            [nr setValue:@(0.008 + self.denoiseValue * 0.032) forKey:@"inputNoiseLevel"];
            [nr setValue:@(0.35 + self.sharpenValue * 0.40) forKey:@"inputSharpness"];
            if (nr.outputImage) img = [nr.outputImage imageByCroppingToRect:baseExtent];
        }
    }

    // Stage 2: Progressive High-Precision Lanczos Upscaling
    if (!forPreview) {
        double scaleX = targetSize.width / fmax(1.0, baseExtent.size.width);
        double scaleY = targetSize.height / fmax(1.0, baseExtent.size.height);
        double totalScale = fmax(scaleX, scaleY);

        if (totalScale > 1.01) {
            if (totalScale > 2.2) {
                // Two-pass progressive scaling for cleaner edges & less ringing
                double midScale = sqrt(totalScale);
                img = [self lanczosScaleImage:img scale:midScale];
                // Subtle mid-stage sharpen
                CIFilter *midSharp = [CIFilter filterWithName:@"CISharpenLuminance"];
                if (midSharp) {
                    [midSharp setValue:img forKey:kCIInputImageKey];
                    [midSharp setValue:@(0.18 * self.sharpenValue) forKey:kCIInputSharpnessKey];
                    if (midSharp.outputImage) img = [midSharp.outputImage imageByCroppingToRect:img.extent];
                }
                double remScale = totalScale / midScale;
                img = [self lanczosScaleImage:img scale:remScale];
            } else {
                img = [self lanczosScaleImage:img scale:totalScale];
            }
            CGRect exactRect = CGRectMake(0, 0, targetSize.width, targetSize.height);
            img = [img imageByCroppingToRect:exactRect];
        }
    }

    CGRect workExtent = img.extent;

    // Stage 3: Dual-Scale Clarity (Macro dehaze + Micro detail)
    if (self.clarityValue > 0.01f) {
        // Macro clarity / dehaze
        CIFilter *macro = [CIFilter filterWithName:@"CIUnsharpMask"];
        if (macro) {
            [macro setValue:img forKey:kCIInputImageKey];
            [macro setValue:@(forPreview ? 6.0 : 12.0) forKey:kCIInputRadiusKey];
            [macro setValue:@(0.10 + self.clarityValue * 0.28) forKey:kCIInputIntensityKey];
            if (macro.outputImage) img = [macro.outputImage imageByCroppingToRect:workExtent];
        }
        // Micro detail restoration
        CIFilter *micro = [CIFilter filterWithName:@"CIUnsharpMask"];
        if (micro) {
            [micro setValue:img forKey:kCIInputImageKey];
            [micro setValue:@(forPreview ? 1.5 : 2.1) forKey:kCIInputRadiusKey];
            [micro setValue:@(0.20 + self.clarityValue * 0.65) forKey:kCIInputIntensityKey];
            if (micro.outputImage) img = [micro.outputImage imageByCroppingToRect:workExtent];
        }
    }

    // Stage 4: Luminance-Only Sharpening (avoids color fringe / rainbow noise)
    if (self.sharpenValue > 0.01f) {
        CIFilter *sharp = [CIFilter filterWithName:@"CISharpenLuminance"];
        if (sharp) {
            [sharp setValue:img forKey:kCIInputImageKey];
            [sharp setValue:@(0.15 + self.sharpenValue * 0.72) forKey:kCIInputSharpnessKey];
            if (sharp.outputImage) img = [sharp.outputImage imageByCroppingToRect:workExtent];
        }
    }

    // Stage 5: Dynamic Range Recovery + Natural Skin-Safe Vibrance
    if (self.punchValue > 0.01f) {
        CIFilter *hs = [CIFilter filterWithName:@"CIHighlightShadowAdjust"];
        if (hs) {
            [hs setValue:img forKey:kCIInputImageKey];
            [hs setValue:@(0.08 * self.punchValue) forKey:@"inputShadowAmount"];
            [hs setValue:@(1.0 - 0.10 * self.punchValue) forKey:@"inputHighlightAmount"];
            if (hs.outputImage) img = [hs.outputImage imageByCroppingToRect:workExtent];
        }

        CIFilter *cc = [CIFilter filterWithName:@"CIColorControls"];
        if (cc) {
            [cc setValue:img forKey:kCIInputImageKey];
            [cc setValue:@(1.0 + 0.12 * self.punchValue) forKey:kCIInputContrastKey];
            [cc setValue:@(1.0 + 0.05 * self.punchValue) forKey:kCIInputSaturationKey];
            [cc setValue:@(0.005 * self.punchValue) forKey:kCIInputBrightnessKey];
            if (cc.outputImage) img = [cc.outputImage imageByCroppingToRect:workExtent];
        }

        CIFilter *vib = [CIFilter filterWithName:@"CIVibrance"];
        if (vib) {
            [vib setValue:img forKey:kCIInputImageKey];
            [vib setValue:@(0.18 * self.punchValue) forKey:@"inputAmount"];
            if (vib.outputImage) img = [vib.outputImage imageByCroppingToRect:workExtent];
        }
    }

    return img;
}

- (CIImage *)lanczosScaleImage:(CIImage *)input scale:(double)scale {
    CIFilter *lanczos = [CIFilter filterWithName:@"CILanczosScaleTransform"];
    if (!lanczos) return input;
    [lanczos setValue:input forKey:kCIInputImageKey];
    [lanczos setValue:@(scale) forKey:kCIInputScaleKey];
    [lanczos setValue:@(1.0) forKey:kCIInputAspectRatioKey];
    return lanczos.outputImage ?: input;
}

#pragma mark - Live Preview

- (void)refreshPreview {
    if (!self.originalImage) return;
    self.previewToken++;
    NSUInteger token = self.previewToken;

    UIImage *src = self.originalImage;
    __weak typeof(self) weakSelf = self;
    dispatch_async(self.renderQueue, ^{
        if (!weakSelf || token != weakSelf.previewToken) return;
        CIImage *ci = [[CIImage alloc] initWithImage:src];
        if (!ci) return;

        // Limit preview size for fast interactive dragging
        double maxPrev = 1100.0;
        double longest = fmax(ci.extent.size.width, ci.extent.size.height);
        if (longest > maxPrev) {
            ci = [weakSelf lanczosScaleImage:ci scale:(maxPrev / longest)];
        }

        CIImage *outCI = [weakSelf applyHDPipelineToCIImage:ci targetSize:ci.extent.size forPreviewOnly:YES];
        CGImageRef cg = [weakSelf.ciContext createCGImage:outCI fromRect:outCI.extent];
        if (!cg) return;
        UIImage *outImg = [UIImage imageWithCGImage:cg scale:1.0 orientation:UIImageOrientationUp];
        CGImageRelease(cg);

        dispatch_async(dispatch_get_main_queue(), ^{
            if (!weakSelf || token != weakSelf.previewToken) return;
            weakSelf.previewEnhancedImage = outImg;
            if (!weakSelf.showingOriginal) {
                weakSelf.previewImageView.image = outImg;
            }
            weakSelf.statusLabel.text = @"اضغط مطولاً على زر «قبل» للمقارنة الفورية";
        });
    });
}

#pragma mark - Export

- (void)exportTapped {
    if (self.isExporting || !self.originalImage) return;
    self.isExporting = YES;
    self.cancelRequested = NO;
    self.exportButton.enabled = NO;
    self.pickButton.enabled = NO;
    self.progressView.hidden = NO;
    self.progressView.progress = 0.05f;

    if (self.isVideo && self.selectedVideoURL) {
        self.statusLabel.text = @"جاري رفع دقة الفيديو وإعادة الترميز بأعلى بت ريت...";
        [self exportEnhancedVideo:self.selectedVideoURL];
    } else {
        self.statusLabel.text = @"جاري معالجة الصورة بأعلى دقة...";
        [self exportEnhancedPhoto:self.originalImage];
    }
}

- (void)exportEnhancedPhoto:(UIImage *)photo {
    __weak typeof(self) weakSelf = self;
    dispatch_async(self.renderQueue, ^{
        @try {
            @autoreleasepool {
                if (!weakSelf || !photo) {
                    [weakSelf finishExportSuccess:NO message:@"لم يتم العثور على صورة صالحة."];
                    return;
                }
                CIImage *inCI = [[CIImage alloc] initWithImage:photo];
                if (!inCI) {
                    [weakSelf finishExportSuccess:NO message:@"تعذّر قراءة بيانات الصورة."];
                    return;
                }
                CGSize targetSize = [weakSelf targetOutputSizeForInputSize:inCI.extent.size isVideo:NO];

                dispatch_async(dispatch_get_main_queue(), ^{
                    weakSelf.progressView.progress = 0.40f;
                });

                CIImage *outCI = [weakSelf applyHDPipelineToCIImage:inCI targetSize:targetSize forPreviewOnly:NO];
                CGImageRef cg = [weakSelf.ciContext createCGImage:outCI fromRect:CGRectMake(0, 0, targetSize.width, targetSize.height)];
                if (!cg) {
                    [weakSelf finishExportSuccess:NO message:@"فشل إنشاء الصورة المحسّنة (جرب دقة 2× HD)."];
                    return;
                }

                UIImage *finalImage = [UIImage imageWithCGImage:cg scale:1.0 orientation:UIImageOrientationUp];
                CGImageRelease(cg);

                NSData *imgData = UIImagePNGRepresentation(finalImage);
                NSString *ext = @"png";
                NSString *fmtLabel = @"PNG بدون ضغط";
                if (!imgData || imgData.length == 0) {
                    imgData = UIImageJPEGRepresentation(finalImage, 1.0);
                    ext = @"jpg";
                    fmtLabel = @"JPEG بأعلى جودة";
                }

                if (!imgData || imgData.length == 0) {
                    [weakSelf finishExportSuccess:NO message:@"فشل ترميز بيانات الصورة."];
                    return;
                }

                NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"hamo_hd_photo_%@.%@", [NSUUID UUID].UUIDString, ext]];
                NSURL *tmpURL = [NSURL fileURLWithPath:tmpPath];
                NSError *writeErr = nil;
                BOOL wrote = [imgData writeToURL:tmpURL options:NSDataWritingAtomic error:&writeErr];
                if (!wrote || writeErr) {
                    [weakSelf finishExportSuccess:NO message:writeErr.localizedDescription ?: @"فشل كتابة الصورة مؤقتاً."];
                    return;
                }

                dispatch_async(dispatch_get_main_queue(), ^{
                    weakSelf.progressView.progress = 0.85f;
                });

                [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus status) {
                    if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
                        [[NSFileManager defaultManager] removeItemAtURL:tmpURL error:nil];
                        [weakSelf finishExportSuccess:NO message:@"يرجى السماح بالوصول إلى الصور لحفظ الصورة."];
                        return;
                    }
                    [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                        [PHAssetChangeRequest creationRequestForAssetFromImageAtFileURL:tmpURL];
                    } completionHandler:^(BOOL success, NSError *error) {
                        [[NSFileManager defaultManager] removeItemAtURL:tmpURL error:nil];
                        if (success) {
                            NSString *msg = [NSString stringWithFormat:@"تم حفظ الصورة بأعلى جودة (%@)\nالدقة: %.0f×%.0f", fmtLabel, targetSize.width, targetSize.height];
                            [weakSelf finishExportSuccess:YES message:msg];
                        } else {
                            // Fallback to creationRequestForAssetFromImage: if file URL fails
                            [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                                [PHAssetChangeRequest creationRequestForAssetFromImage:finalImage];
                            } completionHandler:^(BOOL ok2, NSError *err2) {
                                if (ok2) {
                                    NSString *msg = [NSString stringWithFormat:@"تم حفظ الصورة بأعلى جودة\nالدقة: %.0f×%.0f", targetSize.width, targetSize.height];
                                    [weakSelf finishExportSuccess:YES message:msg];
                                } else {
                                    [weakSelf finishExportSuccess:NO message:err2.localizedDescription ?: error.localizedDescription ?: @"فشل حفظ الصورة."];
                                }
                            }];
                        }
                    }];
                }];
            }
        } @catch (NSException *ex) {
            [weakSelf finishExportSuccess:NO message:[NSString stringWithFormat:@"حدث خطأ غير متوقع: %@", ex.reason ?: ex.name]];
        }
    });
}

- (void)exportEnhancedVideo:(NSURL *)inputURL {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        @try {
            @autoreleasepool {
                if (!weakSelf || !inputURL) {
                    [weakSelf finishExportSuccess:NO message:@"لم يتم العثور على ملف الفيديو."];
                    return;
                }

                AVURLAsset *asset = [AVURLAsset URLAssetWithURL:inputURL options:nil];
                AVAssetTrack *videoTrack = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
                if (!videoTrack) {
                    [weakSelf finishExportSuccess:NO message:@"لم يتم العثور على مسار فيديو."];
                    return;
                }

                // Properly orient natural dimensions
                CGAffineTransform prefTransform = videoTrack.preferredTransform;
                CGSize rawSize = CGSizeApplyAffineTransform(videoTrack.naturalSize, prefTransform);
                CGSize orientedInSize = CGSizeMake(fabs(rawSize.width), fabs(rawSize.height));
                if (orientedInSize.width < 2.0 || orientedInSize.height < 2.0) {
                    orientedInSize = CGSizeMake(videoTrack.naturalSize.width, videoTrack.naturalSize.height);
                }
                CGSize outSize = [weakSelf targetOutputSizeForInputSize:orientedInSize isVideo:YES];
                NSInteger outW = ((NSInteger)round(outSize.width) / 2) * 2;
                NSInteger outH = ((NSInteger)round(outSize.height) / 2) * 2;
                if (outW < 2) outW = 2;
                if (outH < 2) outH = 2;
                outSize = CGSizeMake((CGFloat)outW, (CGFloat)outH);

                double durationSec = CMTimeGetSeconds(asset.duration);
                if (isnan(durationSec) || durationSec <= 0.0) durationSec = 1.0;

                NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"hamo_hd_out_%@.mp4", [NSUUID UUID].UUIDString]];
                NSURL *outURL = [NSURL fileURLWithPath:outPath];
                [[NSFileManager defaultManager] removeItemAtURL:outURL error:nil];

                NSError *err = nil;
                AVAssetReader *reader = [[AVAssetReader alloc] initWithAsset:asset error:&err];
                if (!reader || err) {
                    [weakSelf finishExportSuccess:NO message:err.localizedDescription ?: @"فشل قراءة ملف الفيديو."];
                    return;
                }

                NSDictionary *readerVideoOpts = @{
                    (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)
                };
                AVAssetReaderTrackOutput *videoReaderOut = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:videoTrack outputSettings:readerVideoOpts];
                videoReaderOut.alwaysCopiesSampleData = NO;
                if (![reader canAddOutput:videoReaderOut]) {
                    [weakSelf finishExportSuccess:NO message:@"تعذّر إعداد قارئ الفيديو."];
                    return;
                }
                [reader addOutput:videoReaderOut];

                AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:outURL fileType:AVFileTypeMPEG4 error:&err];
                if (!writer || err) {
                    [weakSelf finishExportSuccess:NO message:err.localizedDescription ?: @"فشل إنشاء ملف الفيديو الناتج."];
                    return;
                }

                // Safe high bitrate scaled dynamically by output resolution (integer value required by VideoToolbox)
                double pixels = (double)(outW * outH);
                NSInteger targetBitrate = 22000000; // 22 Mbps (1080p)
                if (pixels >= 7000000.0) {
                    targetBitrate = 45000000; // 45 Mbps (4K)
                } else if (pixels >= 3500000.0) {
                    targetBitrate = 32000000; // 32 Mbps (2K/1440p)
                }

                NSDictionary *compressionProps = @{
                    AVVideoAverageBitRateKey: @(targetBitrate),
                    AVVideoMaxKeyFrameIntervalKey: @30,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
                };
                NSDictionary *videoWriterOpts = @{
                    AVVideoCodecKey: AVVideoCodecTypeH264,
                    AVVideoWidthKey: @(outW),
                    AVVideoHeightKey: @(outH),
                    AVVideoCompressionPropertiesKey: compressionProps
                };
                AVAssetWriterInput *videoWriterIn = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:videoWriterOpts];
                videoWriterIn.expectsMediaDataInRealTime = NO;

                NSDictionary *adaptorAttrs = @{
                    (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
                    (id)kCVPixelBufferWidthKey: @(outW),
                    (id)kCVPixelBufferHeightKey: @(outH)
                };
                AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:videoWriterIn sourcePixelBufferAttributes:adaptorAttrs];
                if (![writer canAddInput:videoWriterIn]) {
                    [weakSelf finishExportSuccess:NO message:@"الدقة المطلوبة غير مدعومة من جهازك. جرّب 2× HD."];
                    return;
                }
                [writer addInput:videoWriterIn];

                // Audio: decode to Linear PCM and re-encode cleanly to high-quality AAC 256kbps (prevents passthrough MP4 crashes!)
                AVAssetTrack *audioTrack = [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
                AVAssetReaderTrackOutput *audioReaderOut = nil;
                AVAssetWriterInput *audioWriterIn = nil;
                if (audioTrack) {
                    NSDictionary *pcmSettings = @{
                        AVFormatIDKey: @(kAudioFormatLinearPCM),
                        AVSampleRateKey: @44100.0,
                        AVNumberOfChannelsKey: @2,
                        AVLinearPCMBitDepthKey: @16,
                        AVLinearPCMIsBigEndianKey: @NO,
                        AVLinearPCMIsFloatKey: @NO,
                        AVLinearPCMIsNonInterleaved: @NO
                    };
                    AVAssetReaderTrackOutput *aOut = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:audioTrack outputSettings:pcmSettings];

                    NSDictionary *aacSettings = @{
                        AVFormatIDKey: @(kAudioFormatMPEG4AAC),
                        AVSampleRateKey: @44100.0,
                        AVNumberOfChannelsKey: @2,
                        AVEncoderBitRateKey: @256000
                    };
                    AVAssetWriterInput *aIn = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:aacSettings];
                    aIn.expectsMediaDataInRealTime = NO;

                    if ([reader canAddOutput:aOut] && [writer canAddInput:aIn]) {
                        [reader addOutput:aOut];
                        [writer addInput:aIn];
                        audioReaderOut = aOut;
                        audioWriterIn = aIn;
                    }
                }

                // Safely start reader & writer and verify status BEFORE startSessionAtSourceTime:
                if (![reader startReading]) {
                    [weakSelf finishExportSuccess:NO message:reader.error.localizedDescription ?: @"فشل بدء قراءة الفيديو."];
                    return;
                }
                if (![writer startWriting] || writer.status != AVAssetWriterStatusWriting) {
                    [reader cancelReading];
                    [weakSelf finishExportSuccess:NO message:writer.error.localizedDescription ?: @"فشل بدء التصدير (جرب 2× HD)."];
                    return;
                }
                [writer startSessionAtSourceTime:kCMTimeZero];

                dispatch_group_t group = dispatch_group_create();
                CGColorSpaceRef renderCS = CGColorSpaceCreateDeviceRGB();

                // Video loop
                dispatch_group_enter(group);
                __block BOOL videoDidLeave = NO;
                dispatch_queue_t vQueue = dispatch_queue_create("com.hamo.hd.video", DISPATCH_QUEUE_SERIAL);
                [videoWriterIn requestMediaDataWhenReadyOnQueue:vQueue usingBlock:^{
                    void (^finishVideo)(void) = ^{
                        if (!videoDidLeave) {
                            videoDidLeave = YES;
                            if (writer.status == AVAssetWriterStatusWriting) {
                                [videoWriterIn markAsFinished];
                            }
                            dispatch_group_leave(group);
                        }
                    };
                    @try {
                        while (videoWriterIn.isReadyForMoreMediaData) {
                            if (weakSelf.cancelRequested || writer.status != AVAssetWriterStatusWriting || reader.status != AVAssetReaderStatusReading) {
                                finishVideo();
                                return;
                            }
                            CMSampleBufferRef sample = [videoReaderOut copyNextSampleBuffer];
                            if (!sample) {
                                finishVideo();
                                return;
                            }

                            @autoreleasepool {
                                CMTime pts = CMSampleBufferGetPresentationTimeStamp(sample);
                                CVImageBufferRef srcBuf = CMSampleBufferGetImageBuffer(sample);
                                if (srcBuf && adaptor.pixelBufferPool) {
                                    CIImage *ci = [CIImage imageWithCVPixelBuffer:srcBuf];
                                    ci = [ci imageByApplyingTransform:prefTransform];
                                    CIImage *enhanced = [weakSelf applyHDPipelineToCIImage:ci targetSize:outSize forPreviewOnly:NO];

                                    CVPixelBufferRef dstBuf = NULL;
                                    CVReturn cvRet = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, adaptor.pixelBufferPool, &dstBuf);
                                    if (cvRet == kCVReturnSuccess && dstBuf) {
                                        [weakSelf.ciContext render:enhanced
                                                   toCVPixelBuffer:dstBuf
                                                            bounds:CGRectMake(0, 0, outSize.width, outSize.height)
                                                        colorSpace:renderCS];
                                        [adaptor appendPixelBuffer:dstBuf withPresentationTime:pts];
                                        CVPixelBufferRelease(dstBuf);
                                    }
                                }

                                double sec = CMTimeGetSeconds(pts);
                                if (!isnan(sec)) {
                                    float pct = (float)fmin(0.98, fmax(0.02, sec / durationSec));
                                    dispatch_async(dispatch_get_main_queue(), ^{
                                        weakSelf.progressView.progress = pct;
                                        weakSelf.statusLabel.text = [NSString stringWithFormat:@"جاري معالجة الفيديو: %.0f%%", pct * 100.0f];
                                    });
                                }
                            }
                            CFRelease(sample);
                        }
                    } @catch (NSException *ex) {
                        finishVideo();
                    }
                }];

                // Audio loop
                if (audioWriterIn && audioReaderOut) {
                    dispatch_group_enter(group);
                    __block BOOL audioDidLeave = NO;
                    dispatch_queue_t aQueue = dispatch_queue_create("com.hamo.hd.audio", DISPATCH_QUEUE_SERIAL);
                    [audioWriterIn requestMediaDataWhenReadyOnQueue:aQueue usingBlock:^{
                        void (^finishAudio)(void) = ^{
                            if (!audioDidLeave) {
                                audioDidLeave = YES;
                                if (writer.status == AVAssetWriterStatusWriting) {
                                    [audioWriterIn markAsFinished];
                                }
                                dispatch_group_leave(group);
                            }
                        };
                        @try {
                            while (audioWriterIn.isReadyForMoreMediaData) {
                                if (weakSelf.cancelRequested || writer.status != AVAssetWriterStatusWriting) {
                                    finishAudio();
                                    return;
                                }
                                CMSampleBufferRef sample = [audioReaderOut copyNextSampleBuffer];
                                if (!sample) {
                                    finishAudio();
                                    return;
                                }
                                [audioWriterIn appendSampleBuffer:sample];
                                CFRelease(sample);
                            }
                        } @catch (NSException *ex) {
                            finishAudio();
                        }
                    }];
                }

                dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
                CGColorSpaceRelease(renderCS);

                if (weakSelf.cancelRequested) {
                    [reader cancelReading];
                    [writer cancelWriting];
                    return;
                }

                if (writer.status != AVAssetWriterStatusWriting) {
                    [weakSelf finishExportSuccess:NO message:writer.error.localizedDescription ?: @"فشل تصدير الفيديو."];
                    return;
                }

                [writer finishWritingWithCompletionHandler:^{
                    if (writer.status != AVAssetWriterStatusCompleted) {
                        [weakSelf finishExportSuccess:NO message:writer.error.localizedDescription ?: @"فشل إنهاء تصدير الفيديو."];
                        return;
                    }
                    [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus status) {
                        if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
                            [weakSelf finishExportSuccess:NO message:@"يرجى السماح بالوصول إلى الصور لحفظ الفيديو."];
                            return;
                        }
                        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                            [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:outURL];
                        } completionHandler:^(BOOL success, NSError *saveErr) {
                            [[NSFileManager defaultManager] removeItemAtURL:outURL error:nil];
                            if (success) {
                                NSString *msg = [NSString stringWithFormat:@"تم حفظ الفيديو بأعلى جودة\nالدقة: %ld×%ld | البت ريت: %ld Mbps", (long)outW, (long)outH, (long)(targetBitrate / 1000000)];
                                [weakSelf finishExportSuccess:YES message:msg];
                            } else {
                                [weakSelf finishExportSuccess:NO message:saveErr.localizedDescription ?: @"فشل حفظ الفيديو."];
                            }
                        }];
                    }];
                }];
            }
        } @catch (NSException *ex) {
            [weakSelf finishExportSuccess:NO message:[NSString stringWithFormat:@"حدث خطأ غير متوقع: %@", ex.reason ?: ex.name]];
        }
    });
}

- (void)finishExportSuccess:(BOOL)success message:(NSString *)msg {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.isExporting = NO;
        self.exportButton.enabled = (self.originalImage != nil);
        self.exportButton.alpha = self.exportButton.enabled ? 1.0 : 0.45;
        self.pickButton.enabled = YES;
        self.progressView.progress = success ? 1.0f : 0.0f;
        self.progressView.hidden = YES;
        self.statusLabel.text = success ? @"تم الحفظ بنجاح في تطبيق الصور ✓" : @"حدث خطأ أثناء التصدير";
        [self showAlertTitle:(success ? @"تم بنجاح" : @"خطأ") message:msg];
    });
}

#pragma mark - Helpers

- (UIImage *)extractVideoThumbnail:(NSURL *)videoURL {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:videoURL options:nil];
    AVAssetImageGenerator *gen = [[AVAssetImageGenerator alloc] initWithAsset:asset];
    gen.appliesPreferredTrackTransform = YES;
    NSError *err = nil;
    CGImageRef cg = [gen copyCGImageAtTime:CMTimeMake(0, 1) actualTime:NULL error:&err];
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return img;
}

- (UIImage *)normalizeImageOrientation:(UIImage *)img {
    if (img.imageOrientation == UIImageOrientationUp) return img;
    UIGraphicsBeginImageContextWithOptions(img.size, NO, img.scale);
    [img drawInRect:CGRectMake(0, 0, img.size.width, img.size.height)];
    UIImage *normalized = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return normalized ?: img;
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"حسناً" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
