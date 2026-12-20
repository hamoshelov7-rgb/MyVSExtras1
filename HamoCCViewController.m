#import "HamoCCViewController.h"
#import "HamoCCPresets.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <Photos/Photos.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static float hamo_interpCurve(float x, const float *xs, const float *ys, int count) {
    if (x <= xs[0]) return ys[0];
    if (x >= xs[count - 1]) return ys[count - 1];
    for (int i = 0; i < count - 1; i++) {
        if (x >= xs[i] && x <= xs[i + 1]) {
            float t = (x - xs[i]) / (xs[i + 1] - xs[i]);
            return ys[i] + (ys[i + 1] - ys[i]) * t;
        }
    }
    return x;
}

static NSData *hamo_buildPresetCubeData(const HamoCCPreset *p, float intensity) {
    const int dim = 16;
    const size_t total = (size_t)(dim * dim * dim * 4);
    float *cube = (float *)malloc(total * sizeof(float));
    if (!cube) return nil;

    const float inv = 1.0f / (float)(dim - 1);
    const float t = fmaxf(0.0f, fminf(1.0f, intensity));
    size_t idx = 0;
    for (int b = 0; b < dim; b++) {
        float ib = (float)b * inv;
        float ob = ib + (hamo_interpCurve(ib, kHamoCCCurveX, p->bCurve, HAMO_CC_CURVE_KNOTS) - ib) * t;
        for (int g = 0; g < dim; g++) {
            float ig = (float)g * inv;
            float og = ig + (hamo_interpCurve(ig, kHamoCCCurveX, p->gCurve, HAMO_CC_CURVE_KNOTS) - ig) * t;
            for (int r = 0; r < dim; r++) {
                float ir = (float)r * inv;
                float or_ = ir + (hamo_interpCurve(ir, kHamoCCCurveX, p->rCurve, HAMO_CC_CURVE_KNOTS) - ir) * t;
                cube[idx++] = or_;
                cube[idx++] = og;
                cube[idx++] = ob;
                cube[idx++] = 1.0f;
            }
        }
    }
    return [NSData dataWithBytesNoCopy:cube length:total * sizeof(float) freeWhenDone:YES];
}

// Complete 6-stage Core Image pipeline for every preset:
//   1. Exact per-channel monotonic S-curve (CIColorCube 16x16x16)
//   2. Saturation calibration (CIColorControls)
//   3. Mid-scale clarity / sharpening (CIUnsharpMask)
//   4. Highlight glow / bloom (CIBloom)
//   5. Spatial spotlight + edge vignette (CIRadialGradient + CIMultiplyBlendMode)
//   6. Bottom edge lighting falloff (CILinearGradient + CIMultiplyBlendMode) + center EV lift
static CIImage *hamo_applyPreset(CIImage *source, NSInteger presetIndex, float intensity) {
    if (!source || presetIndex <= 0 || presetIndex >= (NSInteger)HAMO_CC_PRESET_COUNT || intensity <= 0.001f) {
        return source;
    }

    const HamoCCPreset *p = &kHamoCCPresets[presetIndex];
    const CGFloat t = fmax(0.0, fmin(1.0, (CGFloat)intensity));
    const CGRect extent = source.extent;
    CIImage *current = source;

    // 1. Per-channel S-curve via exact 16x16x16 CIColorCube
    NSData *cubeData = hamo_buildPresetCubeData(p, intensity);
    if (cubeData) {
        CIFilter *cube = [CIFilter filterWithName:@"CIColorCube"];
        [cube setValue:@16 forKey:@"inputCubeDimension"];
        [cube setValue:cubeData forKey:@"inputCubeData"];
        [cube setValue:current forKey:kCIInputImageKey];
        if (cube.outputImage) {
            current = [cube.outputImage imageByCroppingToRect:extent];
        }
    }

    // 2. Saturation adjustment
    if (fabs(p->saturation - 1.0f) > 0.01f) {
        CIFilter *ctrl = [CIFilter filterWithName:@"CIColorControls"];
        [ctrl setValue:current forKey:kCIInputImageKey];
        [ctrl setValue:@(1.0 + (p->saturation - 1.0) * t) forKey:kCIInputSaturationKey];
        if (ctrl.outputImage) {
            current = [ctrl.outputImage imageByCroppingToRect:extent];
        }
    }

    // 3. Clarity / Unsharp Mask
    if (p->sharpenIntensity > 0.005f) {
        CIFilter *unsharp = [CIFilter filterWithName:@"CIUnsharpMask"];
        [unsharp setValue:[current imageByClampingToExtent] forKey:kCIInputImageKey];
        [unsharp setValue:@(p->sharpenRadius) forKey:kCIInputRadiusKey];
        [unsharp setValue:@(p->sharpenIntensity * t) forKey:kCIInputIntensityKey];
        if (unsharp.outputImage) {
            current = [unsharp.outputImage imageByCroppingToRect:extent];
        }
    }

    // 4. Soft highlight bloom / glow
    if (p->bloomIntensity > 0.005f) {
        CIFilter *bloom = [CIFilter filterWithName:@"CIBloom"];
        [bloom setValue:[current imageByClampingToExtent] forKey:kCIInputImageKey];
        [bloom setValue:@(p->bloomRadius) forKey:kCIInputRadiusKey];
        [bloom setValue:@(p->bloomIntensity * t) forKey:kCIInputIntensityKey];
        if (bloom.outputImage) {
            current = [bloom.outputImage imageByCroppingToRect:extent];
        }
    }

    // 5. Spatial Lighting: soft center-right spotlight + darker outer corners/edges
    CGFloat w = extent.size.width;
    CGFloat h = extent.size.height;
    CGFloat maxDim = MAX(w, h);
    if (p->edgeDarken > 0.01f) {
        CIVector *spotCenter = [CIVector vectorWithX:extent.origin.x + w * 0.52
                                                   Y:extent.origin.y + h * 0.52];
        CGFloat edgeVal = fmax(0.15, 1.0 - (p->edgeDarken * t));
        CIFilter *radial = [CIFilter filterWithName:@"CIRadialGradient"];
        [radial setValue:spotCenter forKey:@"inputCenter"];
        [radial setValue:@(maxDim * 0.12) forKey:@"inputRadius0"];
        [radial setValue:@(maxDim * 0.78) forKey:@"inputRadius1"];
        [radial setValue:[CIColor colorWithRed:1.0 green:1.0 blue:1.0 alpha:1.0] forKey:@"inputColor0"];
        [radial setValue:[CIColor colorWithRed:edgeVal green:edgeVal blue:edgeVal alpha:1.0] forKey:@"inputColor1"];
        if (radial.outputImage) {
            CIImage *vigMask = [radial.outputImage imageByCroppingToRect:extent];
            CIFilter *mul = [CIFilter filterWithName:@"CIMultiplyBlendMode"];
            [mul setValue:vigMask forKey:kCIInputImageKey];
            [mul setValue:current forKey:kCIInputBackgroundImageKey];
            if (mul.outputImage) {
                current = [mul.outputImage imageByCroppingToRect:extent];
            }
        }
    }

    // 6. Gentle bottom lighting falloff
    if (p->bottomDarken > 0.01f) {
        CGFloat bottomVal = fmax(0.20, 1.0 - (p->bottomDarken * t));
        CIFilter *linear = [CIFilter filterWithName:@"CILinearGradient"];
        [linear setValue:[CIVector vectorWithX:extent.origin.x + w * 0.5 Y:extent.origin.y + h * 0.38] forKey:@"inputPoint0"];
        [linear setValue:[CIVector vectorWithX:extent.origin.x + w * 0.5 Y:extent.origin.y] forKey:@"inputPoint1"];
        [linear setValue:[CIColor colorWithRed:1.0 green:1.0 blue:1.0 alpha:1.0] forKey:@"inputColor0"];
        [linear setValue:[CIColor colorWithRed:bottomVal green:bottomVal blue:bottomVal alpha:1.0] forKey:@"inputColor1"];
        if (linear.outputImage) {
            CIImage *botMask = [linear.outputImage imageByCroppingToRect:extent];
            CIFilter *mulBot = [CIFilter filterWithName:@"CIMultiplyBlendMode"];
            [mulBot setValue:botMask forKey:kCIInputImageKey];
            [mulBot setValue:current forKey:kCIInputBackgroundImageKey];
            if (mulBot.outputImage) {
                current = [mulBot.outputImage imageByCroppingToRect:extent];
            }
        }
    }

    // Final center EV lift
    if (fabs(p->exposureEV) > 0.005f) {
        CIFilter *exp = [CIFilter filterWithName:@"CIExposureAdjust"];
        [exp setValue:current forKey:kCIInputImageKey];
        [exp setValue:@(p->exposureEV * t) forKey:kCIInputEVKey];
        if (exp.outputImage) {
            current = [exp.outputImage imageByCroppingToRect:extent];
        }
    }

    return current ?: source;
}

static UIImage *hamo_normalizeImage(UIImage *image) {
    if (!image) return nil;
    if (image.imageOrientation == UIImageOrientationUp) return image;
    UIGraphicsBeginImageContextWithOptions(image.size, NO, image.scale);
    [image drawInRect:CGRectMake(0, 0, image.size.width, image.size.height)];
    UIImage *normalized = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return normalized ?: image;
}

@interface HamoCCViewController () <UINavigationControllerDelegate, UIImagePickerControllerDelegate>

@property (nonatomic, strong) CIContext *ciContext;
@property (nonatomic, strong) UIImageView *previewImageView;
@property (nonatomic, strong) UIView *videoContainerView;
@property (nonatomic, strong) UILabel *emptyHintLabel;
@property (nonatomic, strong) UIButton *saveButton;
@property (nonatomic, strong) UISlider *intensitySlider;
@property (nonatomic, strong) UILabel *intensityLabel;
@property (nonatomic, strong) UIScrollView *carouselScrollView;
@property (nonatomic, strong) NSMutableArray<UIView *> *cardViews;
@property (nonatomic, strong) NSMutableArray<UIImageView *> *cardImageViews;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;

@property (nonatomic, strong) UIImage *sourceImage;
@property (nonatomic, strong) UIImage *thumbnailBaseImage;
@property (nonatomic, strong) NSURL *sourceVideoURL;
@property (nonatomic, strong) AVAsset *videoAsset;
@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) AVPlayerLayer *playerLayer;
@property (nonatomic, strong) id loopObserver;

@property (nonatomic, assign) NSInteger selectedPresetIndex;
@property (nonatomic, assign) float currentIntensity;

@end

@implementation HamoCCViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.ciContext = [CIContext contextWithOptions:nil];
    self.cardViews = [NSMutableArray array];
    self.cardImageViews = [NSMutableArray array];
    self.selectedPresetIndex = 0; // Starts cleanly on "No Effect"
    self.currentIntensity = 1.0f;

    [self setupUI];
    [self buildCarousel];
    [self updateCardSelectionUI];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.playerLayer) {
        self.playerLayer.frame = self.videoContainerView.bounds;
    }
}

- (void)dealloc {
    [self cleanupPlayer];
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (void)setupUI {
    UIView *topBar = [[UIView alloc] init];
    topBar.translatesAutoresizingMaskIntoConstraints = NO;
    topBar.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.95];
    [self.view addSubview:topBar];

    UIButton *cancelBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    cancelBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [cancelBtn setTitle:@"Cancel" forState:UIControlStateNormal];
    [cancelBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    cancelBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    [cancelBtn addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:cancelBtn];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = @"HAMO CC";
    titleLabel.textColor = [UIColor whiteColor];
    titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    [topBar addSubview:titleLabel];

    self.saveButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.saveButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.saveButton setTitle:@"Save" forState:UIControlStateNormal];
    [self.saveButton setTitleColor:[UIColor colorWithRed:0.30 green:0.75 blue:1.0 alpha:1.0] forState:UIControlStateNormal];
    [self.saveButton setTitleColor:[UIColor colorWithWhite:0.45 alpha:1.0] forState:UIControlStateDisabled];
    self.saveButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    self.saveButton.enabled = NO;
    [self.saveButton addTarget:self action:@selector(saveTapped) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:self.saveButton];

    UIView *previewArea = [[UIView alloc] init];
    previewArea.translatesAutoresizingMaskIntoConstraints = NO;
    previewArea.backgroundColor = [UIColor blackColor];
    previewArea.clipsToBounds = YES;
    [self.view addSubview:previewArea];

    self.previewImageView = [[UIImageView alloc] init];
    self.previewImageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.previewImageView.contentMode = UIViewContentModeScaleAspectFit;
    self.previewImageView.backgroundColor = [UIColor blackColor];
    [previewArea addSubview:self.previewImageView];

    self.videoContainerView = [[UIView alloc] init];
    self.videoContainerView.translatesAutoresizingMaskIntoConstraints = NO;
    self.videoContainerView.backgroundColor = [UIColor blackColor];
    self.videoContainerView.hidden = YES;
    [previewArea addSubview:self.videoContainerView];

    self.emptyHintLabel = [[UILabel alloc] init];
    self.emptyHintLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyHintLabel.text = @"اضغط «اختيار ميديا» لتحميل صورة أو فيديو\nوتطبيق فلاتر HAMO CC الكاملة (7 فلاتر)";
    self.emptyHintLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    self.emptyHintLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    self.emptyHintLabel.numberOfLines = 2;
    self.emptyHintLabel.textAlignment = NSTextAlignmentCenter;
    [previewArea addSubview:self.emptyHintLabel];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.color = [UIColor whiteColor];
    self.spinner.hidesWhenStopped = YES;
    [previewArea addSubview:self.spinner];

    UIView *bottomPanel = [[UIView alloc] init];
    bottomPanel.translatesAutoresizingMaskIntoConstraints = NO;
    bottomPanel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.95];
    [self.view addSubview:bottomPanel];

    UIView *controlsRow = [[UIView alloc] init];
    controlsRow.translatesAutoresizingMaskIntoConstraints = NO;
    [bottomPanel addSubview:controlsRow];

    UIButton *pickBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    pickBtn.translatesAutoresizingMaskIntoConstraints = NO;
    if (@available(iOS 15.0, *)) {
        UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
        cfg.title = @"اختيار ميديا";
        cfg.baseBackgroundColor = [UIColor colorWithWhite:0.20 alpha:1.0];
        cfg.baseForegroundColor = [UIColor whiteColor];
        cfg.cornerStyle = UIButtonConfigurationCornerStyleMedium;
        cfg.contentInsets = NSDirectionalEdgeInsetsMake(6, 12, 6, 12);
        pickBtn.configuration = cfg;
    } else {
        [pickBtn setTitle:@"اختيار ميديا" forState:UIControlStateNormal];
        [pickBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        pickBtn.backgroundColor = [UIColor colorWithWhite:0.20 alpha:1.0];
        pickBtn.layer.cornerRadius = 8.0;
    }
    [pickBtn addTarget:self action:@selector(pickMediaTapped) forControlEvents:UIControlEventTouchUpInside];
    [controlsRow addSubview:pickBtn];

    self.intensitySlider = [[UISlider alloc] init];
    self.intensitySlider.translatesAutoresizingMaskIntoConstraints = NO;
    self.intensitySlider.minimumValue = 0.0f;
    self.intensitySlider.maximumValue = 1.0f;
    self.intensitySlider.value = self.currentIntensity;
    self.intensitySlider.minimumTrackTintColor = [UIColor whiteColor];
    self.intensitySlider.maximumTrackTintColor = [UIColor colorWithWhite:0.35 alpha:1.0];
    [self.intensitySlider addTarget:self action:@selector(intensityChanged:) forControlEvents:UIControlEventValueChanged];
    [controlsRow addSubview:self.intensitySlider];

    self.intensityLabel = [[UILabel alloc] init];
    self.intensityLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.intensityLabel.text = @"100%";
    self.intensityLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    self.intensityLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    self.intensityLabel.textAlignment = NSTextAlignmentRight;
    [controlsRow addSubview:self.intensityLabel];

    self.carouselScrollView = [[UIScrollView alloc] init];
    self.carouselScrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.carouselScrollView.showsHorizontalScrollIndicator = NO;
    [bottomPanel addSubview:self.carouselScrollView];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [topBar.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [topBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [topBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [topBar.bottomAnchor constraintEqualToAnchor:safe.topAnchor constant:48],

        [cancelBtn.leadingAnchor constraintEqualToAnchor:topBar.leadingAnchor constant:16],
        [cancelBtn.bottomAnchor constraintEqualToAnchor:topBar.bottomAnchor constant:-10],

        [titleLabel.centerXAnchor constraintEqualToAnchor:topBar.centerXAnchor],
        [titleLabel.centerYAnchor constraintEqualToAnchor:cancelBtn.centerYAnchor],

        [self.saveButton.trailingAnchor constraintEqualToAnchor:topBar.trailingAnchor constant:-16],
        [self.saveButton.centerYAnchor constraintEqualToAnchor:cancelBtn.centerYAnchor],

        [previewArea.topAnchor constraintEqualToAnchor:topBar.bottomAnchor],
        [previewArea.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [previewArea.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [previewArea.bottomAnchor constraintEqualToAnchor:bottomPanel.topAnchor],

        [self.previewImageView.topAnchor constraintEqualToAnchor:previewArea.topAnchor],
        [self.previewImageView.leadingAnchor constraintEqualToAnchor:previewArea.leadingAnchor],
        [self.previewImageView.trailingAnchor constraintEqualToAnchor:previewArea.trailingAnchor],
        [self.previewImageView.bottomAnchor constraintEqualToAnchor:previewArea.bottomAnchor],

        [self.videoContainerView.topAnchor constraintEqualToAnchor:previewArea.topAnchor],
        [self.videoContainerView.leadingAnchor constraintEqualToAnchor:previewArea.leadingAnchor],
        [self.videoContainerView.trailingAnchor constraintEqualToAnchor:previewArea.trailingAnchor],
        [self.videoContainerView.bottomAnchor constraintEqualToAnchor:previewArea.bottomAnchor],

        [self.emptyHintLabel.centerXAnchor constraintEqualToAnchor:previewArea.centerXAnchor],
        [self.emptyHintLabel.centerYAnchor constraintEqualToAnchor:previewArea.centerYAnchor],
        [self.emptyHintLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:previewArea.leadingAnchor constant:24],
        [self.emptyHintLabel.trailingAnchor constraintLessThanOrEqualToAnchor:previewArea.trailingAnchor constant:-24],

        [self.spinner.centerXAnchor constraintEqualToAnchor:previewArea.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:previewArea.centerYAnchor],

        [bottomPanel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bottomPanel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bottomPanel.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [bottomPanel.topAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-166],

        [controlsRow.topAnchor constraintEqualToAnchor:bottomPanel.topAnchor constant:10],
        [controlsRow.leadingAnchor constraintEqualToAnchor:bottomPanel.leadingAnchor constant:12],
        [controlsRow.trailingAnchor constraintEqualToAnchor:bottomPanel.trailingAnchor constant:-12],
        [controlsRow.heightAnchor constraintEqualToConstant:36],

        [pickBtn.leadingAnchor constraintEqualToAnchor:controlsRow.leadingAnchor],
        [pickBtn.centerYAnchor constraintEqualToAnchor:controlsRow.centerYAnchor],

        [self.intensityLabel.trailingAnchor constraintEqualToAnchor:controlsRow.trailingAnchor],
        [self.intensityLabel.centerYAnchor constraintEqualToAnchor:controlsRow.centerYAnchor],
        [self.intensityLabel.widthAnchor constraintEqualToConstant:40],

        [self.intensitySlider.leadingAnchor constraintEqualToAnchor:pickBtn.trailingAnchor constant:12],
        [self.intensitySlider.trailingAnchor constraintEqualToAnchor:self.intensityLabel.leadingAnchor constant:-8],
        [self.intensitySlider.centerYAnchor constraintEqualToAnchor:controlsRow.centerYAnchor],

        [self.carouselScrollView.topAnchor constraintEqualToAnchor:controlsRow.bottomAnchor constant:12],
        [self.carouselScrollView.leadingAnchor constraintEqualToAnchor:bottomPanel.leadingAnchor],
        [self.carouselScrollView.trailingAnchor constraintEqualToAnchor:bottomPanel.trailingAnchor],
        [self.carouselScrollView.heightAnchor constraintEqualToConstant:100],
    ]];
}

- (void)buildCarousel {
    CGFloat x = 12.0;
    CGFloat cardW = 96.0;
    CGFloat imgH = 68.0;
    CGFloat spacing = 10.0;

    for (NSInteger i = 0; i < (NSInteger)HAMO_CC_PRESET_COUNT; i++) {
        UIView *card = [[UIView alloc] initWithFrame:CGRectMake(x, 0, cardW, 96)];
        card.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1.0];
        card.layer.cornerRadius = 8.0;
        card.clipsToBounds = YES;
        card.tag = i;

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(presetCardTapped:)];
        [card addGestureRecognizer:tap];
        card.userInteractionEnabled = YES;

        UIImageView *imgView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, cardW, imgH)];
        imgView.contentMode = UIViewContentModeScaleAspectFill;
        imgView.clipsToBounds = YES;
        imgView.backgroundColor = [UIColor colorWithWhite:0.22 alpha:1.0];
        [card addSubview:imgView];

        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(2, imgH + 2, cardW - 4, 22)];
        label.text = [NSString stringWithUTF8String:kHamoCCPresets[i].name];
        label.textColor = [UIColor whiteColor];
        label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        label.textAlignment = NSTextAlignmentCenter;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.78;
        [card addSubview:label];

        [self.carouselScrollView addSubview:card];
        [self.cardViews addObject:card];
        [self.cardImageViews addObject:imgView];

        x += cardW + spacing;
    }

    self.carouselScrollView.contentSize = CGSizeMake(x + 2, 100);
}

- (void)updateCardSelectionUI {
    for (NSInteger i = 0; i < (NSInteger)self.cardViews.count; i++) {
        UIView *card = self.cardViews[i];
        if (i == self.selectedPresetIndex) {
            card.layer.borderWidth = 2.5;
            card.layer.borderColor = [UIColor whiteColor].CGColor;
        } else {
            card.layer.borderWidth = 0.0;
            card.layer.borderColor = [UIColor clearColor].CGColor;
        }
    }
}

- (void)refreshThumbnails {
    UIImage *base = self.thumbnailBaseImage;
    if (!base) return;
    CIImage *ciBase = [[CIImage alloc] initWithImage:base];
    if (!ciBase) return;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<UIImage *> *thumbs = [NSMutableArray arrayWithCapacity:HAMO_CC_PRESET_COUNT];
        for (NSInteger i = 0; i < (NSInteger)HAMO_CC_PRESET_COUNT; i++) {
            CIImage *output = hamo_applyPreset(ciBase, i, 1.0f);
            CGImageRef cg = [self.ciContext createCGImage:output fromRect:ciBase.extent];
            UIImage *img = cg ? [UIImage imageWithCGImage:cg] : base;
            if (cg) CGImageRelease(cg);
            [thumbs addObject:img];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSInteger i = 0; i < (NSInteger)thumbs.count && i < (NSInteger)self.cardImageViews.count; i++) {
                self.cardImageViews[i].image = thumbs[i];
            }
        });
    });
}

- (void)applyPreviewFilter {
    if (self.sourceImage) {
        if (self.selectedPresetIndex <= 0 || self.currentIntensity <= 0.001f) {
            self.previewImageView.image = self.sourceImage;
            return;
        }
        CIImage *ciInput = [[CIImage alloc] initWithImage:self.sourceImage];
        if (!ciInput) return;
        CIImage *output = hamo_applyPreset(ciInput, self.selectedPresetIndex, self.currentIntensity);
        CGImageRef cg = [self.ciContext createCGImage:output fromRect:ciInput.extent];
        if (cg) {
            self.previewImageView.image = [UIImage imageWithCGImage:cg];
            CGImageRelease(cg);
        }
    } else if (self.videoAsset && self.player.currentItem) {
        AVVideoComposition *comp = [self buildVideoCompositionForAsset:self.videoAsset
                                                                preset:self.selectedPresetIndex
                                                             intensity:self.currentIntensity];
        self.player.currentItem.videoComposition = comp;
    }
}

- (AVVideoComposition *)buildVideoCompositionForAsset:(AVAsset *)asset preset:(NSInteger)preset intensity:(float)intensity {
    if (preset <= 0 || intensity <= 0.001f) {
        return nil;
    }
    return [AVVideoComposition videoCompositionWithAsset:asset applyingCIFiltersWithHandler:^(AVAsynchronousCIImageFilteringRequest * _Nonnull request) {
        CIImage *output = hamo_applyPreset(request.sourceImage, preset, intensity);
        [request finishWithImage:output context:nil];
    }];
}

- (void)cleanupPlayer {
    if (self.loopObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:self.loopObserver];
        self.loopObserver = nil;
    }
    if (self.player) {
        [self.player pause];
        self.player = nil;
    }
    if (self.playerLayer) {
        [self.playerLayer removeFromSuperlayer];
        self.playerLayer = nil;
    }
}

- (void)loadImage:(UIImage *)image {
    [self cleanupPlayer];
    self.sourceVideoURL = nil;
    self.videoAsset = nil;
    self.sourceImage = hamo_normalizeImage(image);
    self.videoContainerView.hidden = YES;
    self.previewImageView.hidden = NO;
    self.emptyHintLabel.hidden = YES;
    self.saveButton.enabled = YES;

    CGSize thumbSize = CGSizeMake(192, 136);
    UIGraphicsBeginImageContextWithOptions(thumbSize, YES, 1.0);
    [self.sourceImage drawInRect:CGRectMake(0, 0, thumbSize.width, thumbSize.height)];
    self.thumbnailBaseImage = UIGraphicsGetImageFromCurrentImageContext() ?: self.sourceImage;
    UIGraphicsEndImageContext();

    [self applyPreviewFilter];
    [self refreshThumbnails];
}

- (void)loadVideoAtURL:(NSURL *)url {
    [self cleanupPlayer];
    self.sourceImage = nil;
    self.sourceVideoURL = url;
    self.videoAsset = [AVAsset assetWithURL:url];

    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:self.videoAsset];
    item.videoComposition = [self buildVideoCompositionForAsset:self.videoAsset preset:self.selectedPresetIndex intensity:self.currentIntensity];

    self.player = [AVPlayer playerWithPlayerItem:item];
    self.player.actionAtItemEnd = AVPlayerActionAtItemEndNone;

    self.playerLayer = [AVPlayerLayer playerLayerWithPlayer:self.player];
    self.playerLayer.videoGravity = AVLayerVideoGravityResizeAspect;
    self.playerLayer.frame = self.videoContainerView.bounds;
    [self.videoContainerView.layer addSublayer:self.playerLayer];

    __weak typeof(self) weakSelf = self;
    self.loopObserver = [[NSNotificationCenter defaultCenter] addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
                                                                          object:item
                                                                           queue:[NSOperationQueue mainQueue]
                                                                      usingBlock:^(NSNotification * _Nonnull note) {
        [weakSelf.player seekToTime:kCMTimeZero];
        [weakSelf.player play];
    }];

    self.previewImageView.hidden = YES;
    self.videoContainerView.hidden = NO;
    self.emptyHintLabel.hidden = YES;
    self.saveButton.enabled = YES;
    [self.player play];

    AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:self.videoAsset];
    gen.appliesPreferredTrackTransform = YES;
    gen.maximumSize = CGSizeMake(220, 220);
    CGImageRef cg = [gen copyCGImageAtTime:CMTimeMake(0, 1) actualTime:NULL error:nil];
    if (cg) {
        self.thumbnailBaseImage = [UIImage imageWithCGImage:cg];
        CGImageRelease(cg);
        [self refreshThumbnails];
    }
}

#pragma mark - Actions

- (void)cancelTapped {
    [self cleanupPlayer];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)pickMediaTapped {
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.delegate = self;
    picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.mediaTypes = @[UTTypeImage.identifier, UTTypeMovie.identifier];
    picker.videoExportPreset = AVAssetExportPresetPassthrough;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)presetCardTapped:(UITapGestureRecognizer *)tap {
    NSInteger idx = tap.view.tag;
    if (idx < 0 || idx >= (NSInteger)HAMO_CC_PRESET_COUNT) return;
    self.selectedPresetIndex = idx;
    [self updateCardSelectionUI];
    [self applyPreviewFilter];
}

- (void)intensityChanged:(UISlider *)slider {
    self.currentIntensity = slider.value;
    self.intensityLabel.text = [NSString stringWithFormat:@"%d%%", (int)roundf(slider.value * 100.0f)];
    [self applyPreviewFilter];
}

- (void)saveTapped {
    if (self.sourceImage) {
        UIImage *toSave = self.previewImageView.image ?: self.sourceImage;
        UIImageWriteToSavedPhotosAlbum(toSave, self, @selector(image:didFinishSavingWithError:contextInfo:), nil);
    } else if (self.videoAsset) {
        [self exportFilteredVideo];
    }
}

- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo {
    NSString *title = error ? @"خطأ" : @"تم الحفظ";
    NSString *msg = error ? error.localizedDescription : @"تم حفظ الصورة بفلتر HAMO CC في الألبوم.";
    [self showAlertWithTitle:title message:msg];
}

- (void)exportFilteredVideo {
    self.saveButton.enabled = NO;
    [self.spinner startAnimating];

    NSURL *outURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"HAMO_CC_%ld.mp4", (long)[[NSDate date] timeIntervalSince1970]]]];
    [[NSFileManager defaultManager] removeItemAtURL:outURL error:nil];

    AVAssetExportSession *exporter = [[AVAssetExportSession alloc] initWithAsset:self.videoAsset presetName:AVAssetExportPresetHighestQuality];
    exporter.outputURL = outURL;
    exporter.outputFileType = AVFileTypeMPEG4;
    exporter.shouldOptimizeForNetworkUse = YES;
    exporter.videoComposition = [self buildVideoCompositionForAsset:self.videoAsset preset:self.selectedPresetIndex intensity:self.currentIntensity];

    [exporter exportAsynchronouslyWithCompletionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (exporter.status == AVAssetExportSessionStatusCompleted) {
                [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                    [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:outURL];
                } completionHandler:^(BOOL success, NSError * _Nullable error) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self.spinner stopAnimating];
                        self.saveButton.enabled = YES;
                        if (success) {
                            [self showAlertWithTitle:@"تم الحفظ" message:@"تم حفظ الفيديو بفلتر HAMO CC في الألبوم."];
                        } else {
                            [self showAlertWithTitle:@"خطأ" message:error.localizedDescription ?: @"تعذر حفظ الفيديو في الألبوم."];
                        }
                    });
                }];
            } else {
                [self.spinner stopAnimating];
                self.saveButton.enabled = YES;
                [self showAlertWithTitle:@"خطأ" message:exporter.error.localizedDescription ?: @"فشل تصدير الفيديو."];
            }
        });
    }];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)msg {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"تم" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - UIImagePickerControllerDelegate

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
    [picker dismissViewControllerAnimated:YES completion:^{
        NSString *mediaType = info[UIImagePickerControllerMediaType];
        if ([mediaType isEqualToString:UTTypeMovie.identifier]) {
            NSURL *url = info[UIImagePickerControllerMediaURL];
            if (url) [self loadVideoAtURL:url];
        } else {
            UIImage *img = info[UIImagePickerControllerOriginalImage];
            if (img) [self loadImage:img];
        }
    }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

@end
