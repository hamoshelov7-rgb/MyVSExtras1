#import "HamoGlitchViewController.h"
#import "HamoGlitchPresets.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <CoreVideo/CoreVideo.h>
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// ============================================================================
// Interactive Cubic-Bezier Graph View (Video Star Keyframes / Graph Style)
// Controls Glitch Fade-Out (Opacity / Intensity 100% -> 0%) from Peak to End
// ============================================================================
@class HamoGraphCurveView;
@protocol HamoGraphCurveViewDelegate <NSObject>
- (void)graphCurveViewDidChange:(HamoGraphCurveView *)view;
@end

@interface HamoGraphCurveView : UIView
@property (nonatomic, weak) id<HamoGraphCurveViewDelegate> delegate;
@property (nonatomic, assign) CGPoint cp1; // normalized [0..1]
@property (nonatomic, assign) CGPoint cp2; // normalized [0..1]
@property (nonatomic, assign) CGFloat playheadProgress; // normalized [0..1] inside fade-out
- (void)applyPreset:(HamoGraphPreset)preset;
@end

@implementation HamoGraphCurveView {
    NSInteger _draggingHandle; // 0 none, 1 cp1, 2 cp2
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1.0];
        self.layer.cornerRadius = 10.0;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        self.clipsToBounds = YES;
        _cp1 = CGPointMake(0.25, 0.90);
        _cp2 = CGPointMake(0.60, 0.12);
        _playheadProgress = -1.0;
        _draggingHandle = 0;
    }
    return self;
}

- (void)applyPreset:(HamoGraphPreset)preset {
    switch (preset) {
        case HamoGraphPresetSmooth:
            _cp1 = CGPointMake(0.42, 0.96);
            _cp2 = CGPointMake(0.58, 0.04);
            break;
        case HamoGraphPresetEaseOut:
            _cp1 = CGPointMake(0.12, 0.98);
            _cp2 = CGPointMake(0.32, 0.10);
            break;
        case HamoGraphPresetEaseIn:
            _cp1 = CGPointMake(0.70, 0.94);
            _cp2 = CGPointMake(0.92, 0.10);
            break;
        case HamoGraphPresetLinear:
            _cp1 = CGPointMake(0.33, 0.67);
            _cp2 = CGPointMake(0.67, 0.33);
            break;
        case HamoGraphPresetSharp:
            _cp1 = CGPointMake(0.08, 0.99);
            _cp2 = CGPointMake(0.18, 0.02);
            break;
    }
    [self setNeedsDisplay];
    [self.delegate graphCurveViewDidChange:self];
}

- (CGRect)plotRect {
    return CGRectInset(self.bounds, 18.0, 14.0);
}

- (CGPoint)ptFromNorm:(CGPoint)n {
    CGRect r = [self plotRect];
    return CGPointMake(r.origin.x + n.x * r.size.width,
                       r.origin.y + (1.0 - n.y) * r.size.height);
}

- (CGPoint)normFromPt:(CGPoint)p {
    CGRect r = [self plotRect];
    CGFloat nx = (p.x - r.origin.x) / MAX(1.0, r.size.width);
    CGFloat ny = 1.0 - (p.y - r.origin.y) / MAX(1.0, r.size.height);
    return CGPointMake(fmax(0.02, fmin(0.98, nx)), fmax(0.0, fmin(1.0, ny)));
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = [self plotRect];

    // Grid lines
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.10].CGColor);
    CGContextSetLineWidth(ctx, 1.0);
    for (int i = 0; i <= 4; i++) {
        CGFloat x = r.origin.x + r.size.width * (i / 4.0);
        CGFloat y = r.origin.y + r.size.height * (i / 4.0);
        CGContextMoveToPoint(ctx, x, r.origin.y);
        CGContextAddLineToPoint(ctx, x, CGRectGetMaxY(r));
        CGContextMoveToPoint(ctx, r.origin.x, y);
        CGContextAddLineToPoint(ctx, CGRectGetMaxX(r), y);
    }
    CGContextStrokePath(ctx);

    // Labels 100% -> 0%
    NSDictionary *attrs = @{
        NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:9 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.45]
    };
    [@"100%" drawAtPoint:CGPointMake(r.origin.x + 2, r.origin.y - 12) withAttributes:attrs];
    [@"0%" drawAtPoint:CGPointMake(CGRectGetMaxX(r) - 18, CGRectGetMaxY(r) - 11) withAttributes:attrs];
    [@"FADE OUT GRAPH" drawAtPoint:CGPointMake(CGRectGetMidX(r) - 42, r.origin.y - 12) withAttributes:attrs];

    CGPoint p0 = [self ptFromNorm:CGPointMake(0.0, 1.0)];
    CGPoint p1 = [self ptFromNorm:_cp1];
    CGPoint p2 = [self ptFromNorm:_cp2];
    CGPoint p3 = [self ptFromNorm:CGPointMake(1.0, 0.0)];

    // Handle guide lines
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithRed:0.35 green:0.78 blue:1.0 alpha:0.50].CGColor);
    CGContextSetLineWidth(ctx, 1.2);
    CGContextMoveToPoint(ctx, p0.x, p0.y);
    CGContextAddLineToPoint(ctx, p1.x, p1.y);
    CGContextMoveToPoint(ctx, p3.x, p3.y);
    CGContextAddLineToPoint(ctx, p2.x, p2.y);
    CGContextStrokePath(ctx);

    // Filled area under curve
    CGContextSaveGState(ctx);
    CGContextMoveToPoint(ctx, p0.x, p0.y);
    CGContextAddCurveToPoint(ctx, p1.x, p1.y, p2.x, p2.y, p3.x, p3.y);
    CGContextAddLineToPoint(ctx, p3.x, CGRectGetMaxY(r));
    CGContextAddLineToPoint(ctx, p0.x, CGRectGetMaxY(r));
    CGContextClosePath(ctx);
    CGContextSetFillColorWithColor(ctx, [UIColor colorWithRed:0.20 green:0.72 blue:1.0 alpha:0.14].CGColor);
    CGContextFillPath(ctx);
    CGContextRestoreGState(ctx);

    // Curve stroke
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithRed:0.35 green:0.84 blue:1.0 alpha:1.0].CGColor);
    CGContextSetLineWidth(ctx, 2.8);
    CGContextMoveToPoint(ctx, p0.x, p0.y);
    CGContextAddCurveToPoint(ctx, p1.x, p1.y, p2.x, p2.y, p3.x, p3.y);
    CGContextStrokePath(ctx);

    // Playhead indicator
    if (_playheadProgress >= 0.0 && _playheadProgress <= 1.0) {
        CGFloat px = r.origin.x + _playheadProgress * r.size.width;
        CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithRed:1.0 green:0.35 blue:0.45 alpha:0.9].CGColor);
        CGContextSetLineWidth(ctx, 1.5);
        CGContextMoveToPoint(ctx, px, r.origin.y);
        CGContextAddLineToPoint(ctx, px, CGRectGetMaxY(r));
        CGContextStrokePath(ctx);
    }

    // Endpoints (keyframe diamonds)
    CGPoint ends[2] = { p0, p3 };
    for (int i = 0; i < 2; i++) {
        CGPoint e = ends[i];
        CGContextSetFillColorWithColor(ctx, [UIColor whiteColor].CGColor);
        CGContextMoveToPoint(ctx, e.x, e.y - 5.5);
        CGContextAddLineToPoint(ctx, e.x + 5.5, e.y);
        CGContextAddLineToPoint(ctx, e.x, e.y + 5.5);
        CGContextAddLineToPoint(ctx, e.x - 5.5, e.y);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
    }

    // Draggable control handles
    CGPoint handles[2] = { p1, p2 };
    for (int i = 0; i < 2; i++) {
        CGPoint h = handles[i];
        CGContextSetFillColorWithColor(ctx, [UIColor colorWithRed:0.35 green:0.84 blue:1.0 alpha:1.0].CGColor);
        CGContextFillEllipseInRect(ctx, CGRectMake(h.x - 7, h.y - 7, 14, 14));
        CGContextSetStrokeColorWithColor(ctx, [UIColor whiteColor].CGColor);
        CGContextSetLineWidth(ctx, 1.8);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(h.x - 7, h.y - 7, 14, 14));
    }
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint p = [[touches anyObject] locationInView:self];
    CGPoint p1 = [self ptFromNorm:_cp1];
    CGPoint p2 = [self ptFromNorm:_cp2];
    CGFloat d1 = hypot(p.x - p1.x, p.y - p1.y);
    CGFloat d2 = hypot(p.x - p2.x, p.y - p2.y);
    if (d1 < 36.0 && d1 <= d2) _draggingHandle = 1;
    else if (d2 < 36.0) _draggingHandle = 2;
    else _draggingHandle = (p.x < CGRectGetMidX(self.bounds)) ? 1 : 2;
    [self touchesMoved:touches withEvent:event];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_draggingHandle == 0) return;
    CGPoint p = [[touches anyObject] locationInView:self];
    CGPoint n = [self normFromPt:p];
    if (_draggingHandle == 1) _cp1 = n;
    else _cp2 = n;
    [self setNeedsDisplay];
    [self.delegate graphCurveViewDidChange:self];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _draggingHandle = 0;
}

@end

// ============================================================================
// Clip Holder (Video or Still Photo)
// ============================================================================
@interface HamoGlitchClip : NSObject
@property (nonatomic, assign) BOOL isVideo;
@property (nonatomic, strong) NSURL *videoURL;
@property (nonatomic, strong) AVAsset *asset;
@property (nonatomic, strong) AVAssetImageGenerator *generator;
@property (nonatomic, strong) CIImage *stillImage;
@property (nonatomic, assign) CGFloat duration;
@property (nonatomic, assign) CGSize naturalSize;
- (CIImage *)imageAtTime:(CGFloat)t targetSize:(CGSize)targetSize;
@end

@implementation HamoGlitchClip

- (CIImage *)imageAtTime:(CGFloat)t targetSize:(CGSize)targetSize {
    CIImage *raw = nil;
    if (!self.isVideo) {
        raw = self.stillImage;
    } else if (self.generator) {
        CGFloat clamped = fmax(0.0, fmin(MAX(0.01, self.duration - 0.02), t));
        CMTime cm = CMTimeMakeWithSeconds(clamped, 600);
        NSError *err = nil;
        CGImageRef cg = [self.generator copyCGImageAtTime:cm actualTime:NULL error:&err];
        if (cg) {
            raw = [CIImage imageWithCGImage:cg];
            CGImageRelease(cg);
        }
    }
    if (!raw) return nil;

    // Aspect-fill into targetSize
    CGRect ext = raw.extent;
    if (ext.size.width <= 1 || ext.size.height <= 1) return nil;
    CGFloat scale = MAX(targetSize.width / ext.size.width, targetSize.height / ext.size.height);
    CGAffineTransform tr = CGAffineTransformMakeTranslation(-ext.origin.x, -ext.origin.y);
    tr = CGAffineTransformConcat(tr, CGAffineTransformMakeScale(scale, scale));
    CGFloat newW = ext.size.width * scale;
    CGFloat newH = ext.size.height * scale;
    tr = CGAffineTransformConcat(tr, CGAffineTransformMakeTranslation((targetSize.width - newW) * 0.5,
                                                                      (targetSize.height - newH) * 0.5));
    return [[raw imageByApplyingTransform:tr] imageByCroppingToRect:CGRectMake(0, 0, targetSize.width, targetSize.height)];
}

@end

// ============================================================================
// Main HAMO GLITCH Studio View Controller
// ============================================================================
@interface HamoGlitchViewController () <PHPickerViewControllerDelegate, HamoGraphCurveViewDelegate>
@property (nonatomic, strong) CIContext *ciContext;
@property (nonatomic, strong) HamoGlitchClip *clip1;
@property (nonatomic, strong) HamoGlitchClip *clip2;
@property (nonatomic, assign) NSInteger pickingSlot; // 1 or 2
@property (nonatomic, assign) HamoGlitchStyle selectedStyle;

// Timeline parameters (seconds)
@property (nonatomic, assign) CGFloat totalDuration;
@property (nonatomic, assign) CGFloat currentTime;
@property (nonatomic, assign) CGFloat glitchStart;
@property (nonatomic, assign) CGFloat glitchCut;
@property (nonatomic, assign) CGFloat glitchEnd;

// UI
@property (nonatomic, strong) UIImageView *previewView;
@property (nonatomic, strong) UIButton *playPauseBtn;
@property (nonatomic, strong) UIButton *clip1Btn;
@property (nonatomic, strong) UIButton *clip2Btn;
@property (nonatomic, strong) UIButton *exportBtn;
@property (nonatomic, strong) UISlider *timelineSlider;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UISlider *startSlider;
@property (nonatomic, strong) UISlider *cutSlider;
@property (nonatomic, strong) UISlider *endSlider;
@property (nonatomic, strong) UILabel *startValLabel;
@property (nonatomic, strong) UILabel *cutValLabel;
@property (nonatomic, strong) UILabel *endValLabel;
@property (nonatomic, strong) HamoGraphCurveView *graphView;
@property (nonatomic, strong) NSMutableArray<UIButton *> *styleButtons;
@property (nonatomic, strong) UILabel *statusLabel;

// Playback
@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic, assign) CFTimeInterval lastTickTime;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) BOOL isExporting;
@end

@implementation HamoGlitchViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.04 alpha:1.0];

    NSDictionary *opts = @{ kCIContextUseSoftwareRenderer: @NO };
    self.ciContext = [CIContext contextWithOptions:opts];

    self.selectedStyle = HamoGlitchStyle1;
    self.totalDuration = 3.0;
    self.currentTime = 0.0;
    self.glitchStart = 0.90;
    self.glitchCut = 1.20;
    self.glitchEnd = 1.53;

    // Seed clean sample gradient clips so user sees live preview immediately
    self.clip1 = [self makeSampleClipWithColor1:[CIColor colorWithRed:0.14 green:0.20 blue:0.32]
                                         color2:[CIColor colorWithRed:0.06 green:0.08 blue:0.14]
                                          label:@"CLIP 1"];
    self.clip2 = [self makeSampleClipWithColor1:[CIColor colorWithRed:0.38 green:0.14 blue:0.22]
                                         color2:[CIColor colorWithRed:0.10 green:0.05 blue:0.12]
                                          label:@"CLIP 2"];

    [self buildUI];
    [self selectStyle:HamoGlitchStyle1];
    [self renderCurrentFrame];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopPlayback];
}

- (HamoGlitchClip *)makeSampleClipWithColor1:(CIColor *)c1 color2:(CIColor *)c2 label:(NSString *)label {
    CGSize sz = CGSizeMake(720, 720);
    UIGraphicsBeginImageContextWithOptions(sz, YES, 1.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    NSArray *colors = @[
        (id)[UIColor colorWithCIColor:c1].CGColor,
        (id)[UIColor colorWithCIColor:c2].CGColor
    ];
    CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, NULL);
    CGContextDrawLinearGradient(ctx, grad, CGPointZero, CGPointMake(sz.width, sz.height), 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);

    NSDictionary *attrs = @{
        NSFontAttributeName: [UIFont boldSystemFontOfSize:64],
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.28]
    };
    CGSize ts = [label sizeWithAttributes:attrs];
    [label drawAtPoint:CGPointMake((sz.width - ts.width) * 0.5, (sz.height - ts.height) * 0.5) withAttributes:attrs];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    HamoGlitchClip *clip = [[HamoGlitchClip alloc] init];
    clip.isVideo = NO;
    clip.stillImage = [CIImage imageWithCGImage:img.CGImage];
    clip.duration = 2.0;
    clip.naturalSize = sz;
    return clip;
}

- (void)buildUI {
    CGFloat w = self.view.bounds.size.width;
    CGFloat topPad = 48.0;

    // Header
    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(12, topPad, 64, 34);
    [closeBtn setTitle:@"Close" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor colorWithWhite:0.85 alpha:1.0] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [closeBtn addTarget:self action:@selector(dismissSelf) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeBtn];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(80, topPad, w - 160, 34)];
    title.text = @"HAMO GLITCH";
    title.textAlignment = NSTextAlignmentCenter;
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:17];
    [self.view addSubview:title];

    self.exportBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.exportBtn.frame = CGRectMake(w - 86, topPad, 74, 34);
    self.exportBtn.backgroundColor = [UIColor colorWithRed:0.15 green:0.55 blue:0.95 alpha:1.0];
    self.exportBtn.layer.cornerRadius = 8.0;
    [self.exportBtn setTitle:@"Export" forState:UIControlStateNormal];
    [self.exportBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.exportBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [self.exportBtn addTarget:self action:@selector(exportTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.exportBtn];

    // Clip pickers
    CGFloat y = topPad + 42.0;
    CGFloat btnW = (w - 36.0) * 0.5;
    self.clip1Btn = [self makeActionButtonWithFrame:CGRectMake(12, y, btnW, 34) title:@"Pick Clip 1"];
    [self.clip1Btn addTarget:self action:@selector(pickClip1) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.clip1Btn];

    self.clip2Btn = [self makeActionButtonWithFrame:CGRectMake(24 + btnW, y, btnW, 34) title:@"Pick Clip 2"];
    [self.clip2Btn addTarget:self action:@selector(pickClip2) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.clip2Btn];

    // Preview canvas
    y += 42.0;
    CGFloat previewH = MIN(self.view.bounds.size.height * 0.30, 260.0);
    self.previewView = [[UIImageView alloc] initWithFrame:CGRectMake(12, y, w - 24, previewH)];
    self.previewView.backgroundColor = [UIColor blackColor];
    self.previewView.contentMode = UIViewContentModeScaleAspectFit;
    self.previewView.layer.cornerRadius = 10.0;
    self.previewView.layer.borderWidth = 1.0;
    self.previewView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.15].CGColor;
    self.previewView.clipsToBounds = YES;
    [self.view addSubview:self.previewView];

    // Status overlay
    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, y + previewH - 26, w - 40, 22)];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.textColor = [UIColor colorWithWhite:0.9 alpha:0.85];
    self.statusLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    self.statusLabel.text = @"Select Clip 1 & Clip 2 • Adjust Graph to fade out";
    [self.view addSubview:self.statusLabel];

    // Scrollable lower controls
    y += previewH + 8.0;
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, y, w, self.view.bounds.size.height - y)];
    scroll.showsVerticalScrollIndicator = YES;
    [self.view addSubview:scroll];

    CGFloat cy = 4.0;

    // Play + Timeline scrubber
    self.playPauseBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.playPauseBtn.frame = CGRectMake(12, cy, 46, 30);
    self.playPauseBtn.backgroundColor = [UIColor colorWithWhite:0.16 alpha:1.0];
    self.playPauseBtn.layer.cornerRadius = 6.0;
    [self.playPauseBtn setTitle:@"▶" forState:UIControlStateNormal];
    [self.playPauseBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.playPauseBtn addTarget:self action:@selector(togglePlay) forControlEvents:UIControlEventTouchUpInside];
    [scroll addSubview:self.playPauseBtn];

    self.timelineSlider = [[UISlider alloc] initWithFrame:CGRectMake(66, cy, w - 134, 30)];
    self.timelineSlider.minimumValue = 0.0;
    self.timelineSlider.maximumValue = self.totalDuration;
    self.timelineSlider.tintColor = [UIColor colorWithRed:0.35 green:0.84 blue:1.0 alpha:1.0];
    [self.timelineSlider addTarget:self action:@selector(timelineChanged:) forControlEvents:UIControlEventValueChanged];
    [scroll addSubview:self.timelineSlider];

    self.timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 64, cy, 52, 30)];
    self.timeLabel.textColor = [UIColor whiteColor];
    self.timeLabel.textAlignment = NSTextAlignmentRight;
    self.timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    self.timeLabel.text = @"0.00s";
    [scroll addSubview:self.timeLabel];
    cy += 38.0;

    // 4 Glitch style buttons
    NSInteger count = 0;
    const HamoGlitchPreset *presets = HamoGlitchGetPresets(&count);
    self.styleButtons = [NSMutableArray array];
    CGFloat chipW = (w - 24.0 - (count - 1) * 6.0) / count;
    for (NSInteger i = 0; i < count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(12 + i * (chipW + 6.0), cy, chipW, 34);
        b.tag = i;
        b.layer.cornerRadius = 7.0;
        b.layer.borderWidth = 1.0;
        [b setTitle:presets[i].name forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        [b addTarget:self action:@selector(styleBtnTapped:) forControlEvents:UIControlEventTouchUpInside];
        [scroll addSubview:b];
        [self.styleButtons addObject:b];
    }
    cy += 44.0;

    // Interactive Fade-Out Graph (Video Star style)
    self.graphView = [[HamoGraphCurveView alloc] initWithFrame:CGRectMake(12, cy, w - 24, 108)];
    self.graphView.delegate = self;
    [scroll addSubview:self.graphView];
    cy += 114.0;

    // Graph curve preset buttons
    NSArray<NSString *> *presetTitles = @[@"Smooth", @"Ease Out", @"Ease In", @"Linear", @"Sharp"];
    CGFloat gpW = (w - 24.0 - 4 * 5.0) / 5.0;
    for (NSInteger i = 0; i < 5; i++) {
        UIButton *gb = [UIButton buttonWithType:UIButtonTypeSystem];
        gb.frame = CGRectMake(12 + i * (gpW + 5.0), cy, gpW, 26);
        gb.tag = i;
        gb.backgroundColor = [UIColor colorWithWhite:0.13 alpha:1.0];
        gb.layer.cornerRadius = 6.0;
        [gb setTitle:presetTitles[i] forState:UIControlStateNormal];
        [gb setTitleColor:[UIColor colorWithWhite:0.9 alpha:1.0] forState:UIControlStateNormal];
        gb.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        [gb addTarget:self action:@selector(graphPresetTapped:) forControlEvents:UIControlEventTouchUpInside];
        [scroll addSubview:gb];
    }
    cy += 36.0;

    // Keyframe Start / Cut / End Sliders
    cy = [self addLabeledSliderIn:scroll y:cy title:@"Start" value:&self->_startValLabel slider:&self->_startSlider action:@selector(keyframeSlidersChanged)];
    cy = [self addLabeledSliderIn:scroll y:cy title:@"Cut" value:&self->_cutValLabel slider:&self->_cutSlider action:@selector(keyframeSlidersChanged)];
    cy = [self addLabeledSliderIn:scroll y:cy title:@"End" value:&self->_endValLabel slider:&self->_endSlider action:@selector(keyframeSlidersChanged)];

    scroll.contentSize = CGSizeMake(w, cy + 36.0);
}

- (CGFloat)addLabeledSliderIn:(UIView *)parent y:(CGFloat)y title:(NSString *)title value:(UILabel * __strong *)valLbl slider:(UISlider * __strong *)slider action:(SEL)sel {
    CGFloat w = self.view.bounds.size.width;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(12, y, 52, 26)];
    lbl.text = title;
    lbl.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    lbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [parent addSubview:lbl];

    UISlider *sl = [[UISlider alloc] initWithFrame:CGRectMake(64, y, w - 134, 26)];
    sl.minimumValue = 0.0;
    sl.maximumValue = self.totalDuration;
    sl.tintColor = [UIColor colorWithRed:0.35 green:0.84 blue:1.0 alpha:1.0];
    [sl addTarget:self action:sel forControlEvents:UIControlEventValueChanged];
    [parent addSubview:sl];

    UILabel *vl = [[UILabel alloc] initWithFrame:CGRectMake(w - 66, y, 54, 26)];
    vl.textColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    vl.textAlignment = NSTextAlignmentRight;
    vl.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    [parent addSubview:vl];

    *valLbl = vl;
    *slider = sl;
    return y + 34.0;
}

- (UIButton *)makeActionButtonWithFrame:(CGRect)frame title:(NSString *)title {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    b.backgroundColor = [UIColor colorWithWhite:0.13 alpha:1.0];
    b.layer.cornerRadius = 8.0;
    b.layer.borderWidth = 1.0;
    b.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    return b;
}

#pragma mark - Actions

- (void)dismissSelf {
    [self stopPlayback];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)pickClip1 { self.pickingSlot = 1; [self openPicker]; }
- (void)pickClip2 { self.pickingSlot = 2; [self openPicker]; }

- (void)openPicker {
    PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
    cfg.selectionLimit = 1;
    cfg.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[[PHPickerFilter videosFilter], [PHPickerFilter imagesFilter]]];
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:cfg];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0) return;

    NSItemProvider *provider = results.firstObject.itemProvider;
    NSInteger slot = self.pickingSlot;

    if ([provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
        [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
            if (!url || error) return;
            NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"hamo_glitch_clip%ld.mov", (long)slot]];
            NSFileManager *fm = [NSFileManager defaultManager];
            [fm removeItemAtPath:tmp error:nil];
            NSURL *dst = [NSURL fileURLWithPath:tmp];
            [fm copyItemAtURL:url toURL:dst error:nil];

            AVURLAsset *asset = [AVURLAsset URLAssetWithURL:dst options:nil];
            CGFloat dur = (CGFloat)CMTimeGetSeconds(asset.duration);
            if (dur < 0.2 || isnan(dur)) dur = 2.0;

            AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
            gen.appliesPreferredTrackTransform = YES;
            gen.requestedTimeToleranceBefore = kCMTimeZero;
            gen.requestedTimeToleranceAfter = kCMTimeZero;

            CGSize nat = CGSizeMake(1080, 1080);
            AVAssetTrack *vt = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
            if (vt) {
                CGRect r = CGRectApplyAffineTransform(CGRectMake(0, 0, vt.naturalSize.width, vt.naturalSize.height), vt.preferredTransform);
                nat = CGSizeMake(fabs(r.size.width), fabs(r.size.height));
            }

            HamoGlitchClip *clip = [[HamoGlitchClip alloc] init];
            clip.isVideo = YES;
            clip.videoURL = dst;
            clip.asset = asset;
            clip.generator = gen;
            clip.duration = dur;
            clip.naturalSize = nat;

            dispatch_async(dispatch_get_main_queue(), ^{
                [self assignClip:clip toSlot:slot];
            });
        }];
    } else if ([provider canLoadObjectOfClass:[UIImage class]]) {
        [provider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
            UIImage *img = (UIImage *)object;
            if (!img) return;
            CIImage *ci = [CIImage imageWithCGImage:img.CGImage];
            HamoGlitchClip *clip = [[HamoGlitchClip alloc] init];
            clip.isVideo = NO;
            clip.stillImage = ci;
            clip.duration = 2.0;
            clip.naturalSize = img.size;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self assignClip:clip toSlot:slot];
            });
        }];
    }
}

- (void)assignClip:(HamoGlitchClip *)clip toSlot:(NSInteger)slot {
    if (slot == 1) {
        self.clip1 = clip;
        [self.clip1Btn setTitle:[NSString stringWithFormat:@"Clip 1 ✓ (%.1fs)", clip.duration] forState:UIControlStateNormal];
    } else {
        self.clip2 = clip;
        [self.clip2Btn setTitle:[NSString stringWithFormat:@"Clip 2 ✓ (%.1fs)", clip.duration] forState:UIControlStateNormal];
    }
    self.totalDuration = fmax(1.5, self.clip1.duration + self.clip2.duration);
    self.timelineSlider.maximumValue = self.totalDuration;
    self.startSlider.maximumValue = self.totalDuration;
    self.cutSlider.maximumValue = self.totalDuration;
    self.endSlider.maximumValue = self.totalDuration;

    NSInteger cnt = 0;
    const HamoGlitchPreset *p = &HamoGlitchGetPresets(&cnt)[self.selectedStyle];
    CGFloat half = p->defaultDuration * 0.5;
    self.glitchCut = fmax(0.25, fmin(self.totalDuration - 0.25, self.clip1.duration));
    self.glitchStart = fmax(0.0, self.glitchCut - half);
    self.glitchEnd = fmin(self.totalDuration, self.glitchCut + half);
    [self syncSliders];
    [self renderCurrentFrame];
}

- (void)styleBtnTapped:(UIButton *)sender {
    [self selectStyle:(HamoGlitchStyle)sender.tag];
}

- (void)selectStyle:(HamoGlitchStyle)style {
    self.selectedStyle = style;
    for (UIButton *b in self.styleButtons) {
        BOOL active = (b.tag == style);
        b.backgroundColor = active ? [UIColor colorWithRed:0.15 green:0.55 blue:0.95 alpha:1.0]
                                   : [UIColor colorWithWhite:0.12 alpha:1.0];
        b.layer.borderColor = active ? [UIColor colorWithRed:0.45 green:0.86 blue:1.0 alpha:1.0].CGColor
                                     : [UIColor colorWithWhite:1.0 alpha:0.2].CGColor;
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    }
    NSInteger cnt = 0;
    const HamoGlitchPreset *p = &HamoGlitchGetPresets(&cnt)[style];
    CGFloat d = p->defaultDuration;
    self.glitchStart = fmax(0.0, self.glitchCut - d * p->defaultCutRatio);
    self.glitchEnd = fmin(self.totalDuration, self.glitchStart + d);
    self.statusLabel.text = [NSString stringWithFormat:@"%@ • %@", p->name, p->subtitle];
    [self syncSliders];
    [self renderCurrentFrame];
}

- (void)graphPresetTapped:(UIButton *)sender {
    [self.graphView applyPreset:(HamoGraphPreset)sender.tag];
}

- (void)graphCurveViewDidChange:(HamoGraphCurveView *)view {
    [self renderCurrentFrame];
}

- (void)timelineChanged:(UISlider *)sender {
    [self stopPlayback];
    self.currentTime = sender.value;
    [self renderCurrentFrame];
}

- (void)keyframeSlidersChanged {
    CGFloat s = self.startSlider.value;
    CGFloat c = self.cutSlider.value;
    CGFloat e = self.endSlider.value;
    if (s > c - 0.05) s = fmax(0.0, c - 0.05);
    if (e < c + 0.05) e = fmin(self.totalDuration, c + 0.05);
    self.glitchStart = s;
    self.glitchCut = c;
    self.glitchEnd = e;
    [self syncSliders];
    [self renderCurrentFrame];
}

- (void)syncSliders {
    self.startSlider.value = self.glitchStart;
    self.cutSlider.value = self.glitchCut;
    self.endSlider.value = self.glitchEnd;
    self.startValLabel.text = [NSString stringWithFormat:@"%.2fs", self.glitchStart];
    self.cutValLabel.text = [NSString stringWithFormat:@"%.2fs", self.glitchCut];
    self.endValLabel.text = [NSString stringWithFormat:@"%.2fs", self.glitchEnd];
}

#pragma mark - Playback

- (void)togglePlay {
    if (self.isPlaying) {
        [self stopPlayback];
    } else {
        self.isPlaying = YES;
        [self.playPauseBtn setTitle:@"❚❚" forState:UIControlStateNormal];
        self.lastTickTime = CACurrentMediaTime();
        self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(onTick:)];
        [self.displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
}

- (void)stopPlayback {
    self.isPlaying = NO;
    [self.displayLink invalidate];
    self.displayLink = nil;
    [self.playPauseBtn setTitle:@"▶" forState:UIControlStateNormal];
}

- (void)onTick:(CADisplayLink *)link {
    CFTimeInterval now = CACurrentMediaTime();
    CGFloat dt = (CGFloat)(now - self.lastTickTime);
    self.lastTickTime = now;
    self.currentTime += dt;
    if (self.currentTime > self.totalDuration) self.currentTime = 0.0;
    self.timelineSlider.value = self.currentTime;
    [self renderCurrentFrame];
}

#pragma mark - Core Image Glitch Renderer (All 4 XML Specs)

- (void)renderCurrentFrame {
    self.timeLabel.text = [NSString stringWithFormat:@"%.2fs", self.currentTime];
    if (self.currentTime >= self.glitchCut && self.currentTime <= self.glitchEnd) {
        self.graphView.playheadProgress = (self.currentTime - self.glitchCut) / MAX(0.01, self.glitchEnd - self.glitchCut);
    } else {
        self.graphView.playheadProgress = -1.0;
    }
    [self.graphView setNeedsDisplay];

    CGSize previewSize = CGSizeMake(540, 540);
    CIImage *frame = [self renderGlitchFrameAtTime:self.currentTime targetSize:previewSize];
    if (!frame) return;
    CGImageRef cg = [self.ciContext createCGImage:frame fromRect:CGRectMake(0, 0, previewSize.width, previewSize.height)];
    if (cg) {
        self.previewView.image = [UIImage imageWithCGImage:cg];
        CGImageRelease(cg);
    }
}

- (CIImage *)makeStripeMapWithSize:(CGSize)size angle:(CGFloat)angle width:(CGFloat)stripeW seed:(CGFloat)seed {
    CIFilter *stripes = [CIFilter filterWithName:@"CIStripesGenerator"];
    [stripes setValue:[CIVector vectorWithX:size.width * 0.5 + seed * 37.0 Y:size.height * 0.5 + seed * 19.0] forKey:@"inputCenter"];
    [stripes setValue:[CIColor colorWithRed:0.15 green:0.15 blue:0.15] forKey:@"inputColor0"];
    [stripes setValue:[CIColor colorWithRed:0.92 green:0.92 blue:0.92] forKey:@"inputColor1"];
    [stripes setValue:@(MAX(4.0, stripeW)) forKey:@"inputWidth"];
    [stripes setValue:@(0.85) forKey:@"inputSharpness"];
    CIImage *out = stripes.outputImage;
    if (fabs(angle) > 0.001) {
        CGAffineTransform tr = CGAffineTransformMakeTranslation(-size.width * 0.5, -size.height * 0.5);
        tr = CGAffineTransformConcat(tr, CGAffineTransformMakeRotation(angle));
        tr = CGAffineTransformConcat(tr, CGAffineTransformMakeTranslation(size.width * 0.5, size.height * 0.5));
        out = [out imageByApplyingTransform:tr];
    }
    return [out imageByCroppingToRect:CGRectMake(0, 0, size.width, size.height)];
}

- (CIImage *)applySolidColor:(CIColor *)color over:(CIImage *)base rect:(CGRect)rect alpha:(CGFloat)alpha {
    CIColor *c = [CIColor colorWithRed:color.red green:color.green blue:color.blue alpha:fmax(0.0, fmin(1.0, alpha))];
    CIImage *solid = [[CIImage imageWithColor:c] imageByCroppingToRect:rect];
    CIFilter *comp = [CIFilter filterWithName:@"CISourceOverCompositing"];
    [comp setValue:solid forKey:kCIInputImageKey];
    [comp setValue:base forKey:kCIInputBackgroundImageKey];
    return [comp.outputImage imageByCroppingToRect:rect];
}

- (CIImage *)applyZoom:(CGFloat)zoom to:(CIImage *)img rect:(CGRect)rect {
    if (fabs(zoom - 1.0) < 0.002) return img;
    CGFloat cx = rect.size.width * 0.5;
    CGFloat cy = rect.size.height * 0.5;
    CGAffineTransform tr = CGAffineTransformMakeTranslation(-cx, -cy);
    tr = CGAffineTransformConcat(tr, CGAffineTransformMakeScale(zoom, zoom));
    tr = CGAffineTransformConcat(tr, CGAffineTransformMakeTranslation(cx, cy));
    return [[[img imageByClampingToExtent] imageByApplyingTransform:tr] imageByCroppingToRect:rect];
}

- (CIImage *)renderGlitchFrameAtTime:(CGFloat)t targetSize:(CGSize)targetSize {
    CGRect rect = CGRectMake(0, 0, targetSize.width, targetSize.height);
    BOOL isSecond = (t >= self.glitchCut);

    CIImage *base = nil;
    if (!isSecond) {
        base = [self.clip1 imageAtTime:t targetSize:targetSize];
    } else {
        CGFloat t2 = fmax(0.0, t - self.glitchCut);
        base = [self.clip2 imageAtTime:t2 targetSize:targetSize];
    }
    if (!base) base = [[CIImage imageWithColor:[CIColor blackColor]] imageByCroppingToRect:rect];

    // Outside glitch window -> clean untouched Clip 1 / Clip 2
    if (t < self.glitchStart || t > self.glitchEnd) {
        return base;
    }

    NSInteger cnt = 0;
    const HamoGlitchPreset *p = &HamoGlitchGetPresets(&cnt)[self.selectedStyle];

    // Normalized progress inside glitch window
    CGFloat norm = 0.0;       // 0..1 overall
    CGFloat intensity = 0.0;  // 0..1 following Start->Cut build & user's Graph fade-out
    if (!isSecond) {
        CGFloat u = (t - self.glitchStart) / MAX(0.01, self.glitchCut - self.glitchStart);
        u = fmax(0.0, fmin(1.0, u));
        norm = u * 0.5;
        // Ease-in build matching Alight Motion XML (0.42,0,1,1) / (0.57,0,1,1)
        intensity = HamoCubicBezierY(u, 0.48, 0.0, 1.0, 1.0);
    } else {
        CGFloat u = (t - self.glitchCut) / MAX(0.01, self.glitchEnd - self.glitchCut);
        u = fmax(0.0, fmin(1.0, u));
        norm = 0.5 + u * 0.5;
        // User's interactive Bezier Graph curve controls fade-out (1.0 -> 0.0)!
        intensity = HamoCubicBezierY(u, self.graphView.cp1.x, self.graphView.cp1.y,
                                     self.graphView.cp2.x, self.graphView.cp2.y);
    }

    CGFloat scaleRef = targetSize.width / 1080.0;
    CIImage *out = base;

    // ------------------------------------------------------------------------
    // GLITCH #1: displacemap3 + 45° repeat.scatter + oscillate3 posterized bars
    // ------------------------------------------------------------------------
    if (p->style == HamoGlitchStyle1) {
        CGFloat dispPx = p->maxDisplacePx * scaleRef * intensity * (isSecond ? 0.55 : 1.0);
        if (dispPx > 1.0) {
            CIImage *map = [self makeStripeMapWithSize:targetSize angle:0.0 width:22.0 * scaleRef seed:t * 30.0];
            CIFilter *d = [CIFilter filterWithName:@"CIDisplacementDistortion"];
            [d setValue:[out imageByClampingToExtent] forKey:kCIInputImageKey];
            [d setValue:map forKey:@"inputDisplacementImage"];
            [d setValue:@(dispPx) forKey:@"inputScale"];
            out = [d.outputImage imageByCroppingToRect:rect];
        }

        // Posterize stepCount 8 + 45° scatter bars
        if (intensity > 0.25) {
            CIFilter *post = [CIFilter filterWithName:@"CIColorPosterize"];
            [post setValue:out forKey:kCIInputImageKey];
            [post setValue:@(8.0 + (1.0 - intensity) * 24.0) forKey:@"inputLevels"];
            CIImage *scatterBars = [self makeStripeMapWithSize:targetSize angle:M_PI_4 width:18.0 * scaleRef seed:t * 45.0];
            CIFilter *dodge = [CIFilter filterWithName:@"CIColorDodgeBlendMode"];
            [dodge setValue:scatterBars forKey:kCIInputImageKey];
            [dodge setValue:post.outputImage forKey:kCIInputBackgroundImageKey];
            CIImage *barMix = [dodge.outputImage imageByCroppingToRect:rect];
            out = [self blendImage:barMix over:out alpha:fmin(0.65, intensity * 0.72) rect:rect];
        }

        // Oscillating exposure spike (XML exposure=1.08)
        if (intensity > 0.08) {
            CIFilter *ev = [CIFilter filterWithName:@"CIExposureAdjust"];
            [ev setValue:out forKey:kCIInputImageKey];
            [ev setValue:@(p->peakExposure * intensity * 0.55 * fabs(sin(norm * M_PI * 7.0))) forKey:kCIInputEVKey];
            out = [ev.outputImage imageByCroppingToRect:rect];
        }
    }

    // ------------------------------------------------------------------------
    // GLITCH #2: noise3 + desat + threshold/flashes + findedges + turbulent + invert
    // (Skips FYXLZ text watermark)
    // ------------------------------------------------------------------------
    else if (p->style == HamoGlitchStyle2) {
        // Desaturation ramp (satvib 0 -> -1.0 -> 0)
        CIFilter *sat = [CIFilter filterWithName:@"CIColorControls"];
        [sat setValue:out forKey:kCIInputImageKey];
        [sat setValue:@(MAX(0.0, 1.0 - intensity * 1.15)) forKey:kCIInputSaturationKey];
        [sat setValue:@(1.0 + intensity * 0.35) forKey:kCIInputContrastKey];
        out = [sat.outputImage imageByCroppingToRect:rect];

        // Monochrome noise3 (amount 0 -> 0.33)
        if (intensity > 0.05) {
            CIImage *noise = [[[CIFilter filterWithName:@"CIRandomGenerator"].outputImage
                               imageByApplyingFilter:@"CIColorControls"
                               withInputParameters:@{kCIInputSaturationKey: @0.0, kCIInputContrastKey: @1.4}]
                              imageByCroppingToRect:rect];
            out = [self blendImage:noise over:out alpha:fmin(0.33, intensity * 0.33) rect:rect];
        }

        // Flash sequence around the cut (norm 0.30..0.60)
        if (norm >= 0.30 && norm < 0.36) {
            out = [self applySolidColor:[CIColor blackColor] over:out rect:rect alpha:intensity];
        } else if (norm >= 0.38 && norm < 0.44) {
            out = [self applySolidColor:[CIColor colorWithRed:0.53 green:0.53 blue:0.53] over:out rect:rect alpha:intensity];
        } else if (norm >= 0.44 && norm < 0.48) {
            out = [self applySolidColor:[CIColor whiteColor] over:out rect:rect alpha:intensity];
        } else if (norm >= 0.48 && norm < 0.56) {
            // Find edges normal (before cut) / inverted (after cut)
            CIFilter *edges = [CIFilter filterWithName:@"CIEdges"];
            [edges setValue:out forKey:kCIInputImageKey];
            [edges setValue:@(6.0) forKey:@"inputIntensity"];
            out = [edges.outputImage imageByCroppingToRect:rect];
            if (isSecond) {
                CIFilter *inv = [CIFilter filterWithName:@"CIColorInvert"];
                [inv setValue:out forKey:kCIInputImageKey];
                out = [inv.outputImage imageByCroppingToRect:rect];
            }
        } else if (norm >= 0.58 && norm < 0.64) {
            // Full RGB invert flash
            CIFilter *inv = [CIFilter filterWithName:@"CIColorInvert"];
            [inv setValue:out forKey:kCIInputImageKey];
            out = [inv.outputImage imageByCroppingToRect:rect];
        }

        // Post-cut turbulent displacement + motion blur + exposure spike
        if (isSecond && intensity > 0.05) {
            CIImage *map = [self makeStripeMapWithSize:targetSize angle:0.3 width:16.0 * scaleRef seed:t * 60.0];
            CIFilter *d = [CIFilter filterWithName:@"CIDisplacementDistortion"];
            [d setValue:[out imageByClampingToExtent] forKey:kCIInputImageKey];
            [d setValue:map forKey:@"inputDisplacementImage"];
            [d setValue:@(p->maxDisplacePx * scaleRef * intensity) forKey:@"inputScale"];
            out = [d.outputImage imageByCroppingToRect:rect];

            CIFilter *mb = [CIFilter filterWithName:@"CIMotionBlur"];
            [mb setValue:[out imageByClampingToExtent] forKey:kCIInputImageKey];
            [mb setValue:@(14.0 * scaleRef * intensity) forKey:kCIInputRadiusKey];
            [mb setValue:@(M_PI_2) forKey:kCIInputAngleKey];
            out = [mb.outputImage imageByCroppingToRect:rect];

            CIFilter *ev = [CIFilter filterWithName:@"CIExposureAdjust"];
            [ev setValue:out forKey:kCIInputImageKey];
            [ev setValue:@(p->peakExposure * intensity * 0.65) forKey:kCIInputEVKey];
            out = [ev.outputImage imageByCroppingToRect:rect];
        }
    }

    // ------------------------------------------------------------------------
    // GLITCH #4: Zoom + Red Multiply Squeeze + Posterize + Halftone + 300px disp
    // ------------------------------------------------------------------------
    else if (p->style == HamoGlitchStyle4) {
        CGFloat zoom = isSecond ? (1.0 + (p->maxZoomOut - 1.0) * intensity)
                                : (1.0 + (p->maxZoomIn - 1.0) * intensity);
        out = [self applyZoom:zoom to:out rect:rect];

        // Desaturation ramp
        CIFilter *sat = [CIFilter filterWithName:@"CIColorControls"];
        [sat setValue:out forKey:kCIInputImageKey];
        [sat setValue:@(MAX(0.0, 1.0 - intensity * 0.90)) forKey:kCIInputSaturationKey];
        out = [sat.outputImage imageByCroppingToRect:rect];

        // Posterize (255 -> 9 -> 255)
        CGFloat levels = 9.0 + (1.0 - intensity) * 48.0;
        CIFilter *post = [CIFilter filterWithName:@"CIColorPosterize"];
        [post setValue:out forKey:kCIInputImageKey];
        [post setValue:@(levels) forKey:@"inputLevels"];
        out = [post.outputImage imageByCroppingToRect:rect];

        // Halftone dots near peak
        if (intensity > 0.35) {
            CIFilter *dots = [CIFilter filterWithName:@"CIDotScreen"];
            [dots setValue:out forKey:kCIInputImageKey];
            [dots setValue:@(10.0 * scaleRef) forKey:kCIInputWidthKey];
            [dots setValue:@(M_PI_4) forKey:kCIInputAngleKey];
            [dots setValue:@(0.65) forKey:kCIInputSharpnessKey];
            out = [self blendImage:[dots.outputImage imageByCroppingToRect:rect] over:out alpha:(intensity - 0.35) * 0.45 rect:rect];
        }

        // Red multiply overlay + vertical squeeze bars
        if (intensity > 0.10) {
            CIImage *red = [[CIImage imageWithColor:[CIColor colorWithRed:1.0 green:0.05 blue:0.05 alpha:1.0]] imageByCroppingToRect:rect];
            CIFilter *mult = [CIFilter filterWithName:@"CIMultiplyBlendMode"];
            [mult setValue:red forKey:kCIInputImageKey];
            [mult setValue:out forKey:kCIInputBackgroundImageKey];
            out = [self blendImage:[mult.outputImage imageByCroppingToRect:rect] over:out alpha:fmin(0.60, intensity * 0.65) rect:rect];

            // Vertical mask squeeze top/bottom
            CGFloat barH = rect.size.height * 0.15 * intensity;
            out = [self applySolidColor:[CIColor blackColor] over:out rect:CGRectMake(0, 0, rect.size.width, barH) alpha:1.0];
            out = [self applySolidColor:[CIColor blackColor] over:out rect:CGRectMake(0, rect.size.height - barH, rect.size.width, barH) alpha:1.0];
        }

        // Heavy horizontal displacement up to 300px
        CGFloat dispPx = p->maxDisplacePx * scaleRef * intensity;
        if (dispPx > 1.0) {
            CIImage *map = [self makeStripeMapWithSize:targetSize angle:0.0 width:26.0 * scaleRef seed:t * 50.0];
            CIFilter *d = [CIFilter filterWithName:@"CIDisplacementDistortion"];
            [d setValue:[out imageByClampingToExtent] forKey:kCIInputImageKey];
            [d setValue:map forKey:@"inputDisplacementImage"];
            [d setValue:@(dispPx) forKey:@"inputScale"];
            out = [d.outputImage imageByCroppingToRect:rect];
        }
    }

    // ------------------------------------------------------------------------
    // GLITCH #5: 250px disp + Rainbow OminoDiff + Hue-shifted Oscillating Bar
    // (Skips hidden layer 10712306)
    // ------------------------------------------------------------------------
    else if (p->style == HamoGlitchStyle5) {
        CGFloat dispPx = p->maxDisplacePx * scaleRef * intensity;
        if (dispPx > 1.0) {
            CIImage *map = [self makeStripeMapWithSize:targetSize angle:0.0 width:20.0 * scaleRef seed:t * 48.0];
            CIFilter *d = [CIFilter filterWithName:@"CIDisplacementDistortion"];
            [d setValue:[out imageByClampingToExtent] forKey:kCIInputImageKey];
            [d setValue:map forKey:@"inputDisplacementImage"];
            [d setValue:@(dispPx) forKey:@"inputScale"];
            out = [d.outputImage imageByCroppingToRect:rect];
        }

        // Rainbow OminoDiff tint flash (magenta/cyan/blue/green/red)
        if (intensity > 0.22) {
            CIFilter *hue = [CIFilter filterWithName:@"CIHueAdjust"];
            [hue setValue:out forKey:kCIInputImageKey];
            [hue setValue:@((298.5 * M_PI / 180.0) * intensity + sin(t * 25.0) * 1.4) forKey:kCIInputAngleKey];
            CIFilter *post = [CIFilter filterWithName:@"CIColorPosterize"];
            [post setValue:hue.outputImage forKey:kCIInputImageKey];
            [post setValue:@(6.0) forKey:@"inputLevels"];
            out = [self blendImage:[post.outputImage imageByCroppingToRect:rect] over:out alpha:intensity * 0.58 rect:rect];
        }

        // Oscillating sharp hue-shifted horizontal bar (y: 868 -> 583 ref)
        if (intensity > 0.12) {
            CGFloat barY = rect.size.height * (0.20 + 0.55 * (1.0 - norm) + 0.05 * sin(t * 36.0));
            CGFloat barH = rect.size.height * 0.14 * intensity;
            CGRect barRect = CGRectMake(0, barY, rect.size.width, barH);
            CIImage *bar = [out imageByCroppingToRect:barRect];
            CIFilter *sh = [CIFilter filterWithName:@"CISharpenLuminance"];
            [sh setValue:bar forKey:kCIInputImageKey];
            [sh setValue:@(1.2) forKey:kCIInputSharpnessKey];
            CIFilter *hb = [CIFilter filterWithName:@"CIHueAdjust"];
            [hb setValue:sh.outputImage forKey:kCIInputImageKey];
            [hb setValue:@(298.5 * M_PI / 180.0) forKey:kCIInputAngleKey];
            CIImage *barOut = [hb.outputImage imageByCroppingToRect:barRect];
            CIFilter *comp = [CIFilter filterWithName:@"CISourceOverCompositing"];
            [comp setValue:barOut forKey:kCIInputImageKey];
            [comp setValue:out forKey:kCIInputBackgroundImageKey];
            out = [comp.outputImage imageByCroppingToRect:rect];
        }
    }

    return [out imageByCroppingToRect:rect];
}

- (CIImage *)blendImage:(CIImage *)top over:(CIImage *)bg alpha:(CGFloat)alpha rect:(CGRect)rect {
    alpha = fmax(0.0, fmin(1.0, alpha));
    if (alpha <= 0.001) return bg;
    CIFilter *alphaMat = [CIFilter filterWithName:@"CIColorMatrix"];
    [alphaMat setValue:top forKey:kCIInputImageKey];
    [alphaMat setValue:[CIVector vectorWithX:0 Y:0 Z:0 W:alpha] forKey:@"inputAVector"];
    CIFilter *comp = [CIFilter filterWithName:@"CISourceOverCompositing"];
    [comp setValue:alphaMat.outputImage forKey:kCIInputImageKey];
    [comp setValue:bg forKey:kCIInputBackgroundImageKey];
    return [comp.outputImage imageByCroppingToRect:rect];
}

#pragma mark - MP4 Export (Pixel-for-Pixel Match with Live Preview)

- (void)exportTapped {
    if (self.isExporting) return;
    [self stopPlayback];
    self.isExporting = YES;
    self.exportBtn.enabled = NO;
    self.statusLabel.text = @"Exporting MP4…";

    CGSize exportSize = CGSizeMake(1080, 1080);
    if (self.clip1.naturalSize.width > 10 && self.clip1.naturalSize.height > 10) {
        CGFloat aspect = self.clip1.naturalSize.width / self.clip1.naturalSize.height;
        if (aspect >= 1.0) {
            exportSize = CGSizeMake(1080, floor(1080.0 / aspect / 2.0) * 2.0);
        } else {
            exportSize = CGSizeMake(floor(1080.0 * aspect / 2.0) * 2.0, 1080);
        }
    }

    int32_t fps = 30;
    NSInteger totalFrames = (NSInteger)ceil(self.totalDuration * fps);
    NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"hamo_glitch_%.0f.mp4", [NSDate date].timeIntervalSince1970]];
    [[NSFileManager defaultManager] removeItemAtPath:outPath error:nil];
    NSURL *outURL = [NSURL fileURLWithPath:outPath];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_USER_INITIATED, 0), ^{
        NSError *err = nil;
        AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:outURL fileType:AVFileTypeMPEG4 error:&err];
        if (!writer || err) {
            [self finishExportWithSuccess:NO message:@"Writer failed"];
            return;
        }

        NSDictionary *videoSettings = @{
            AVVideoCodecKey: AVVideoCodecTypeH264,
            AVVideoWidthKey: @((NSInteger)exportSize.width),
            AVVideoHeightKey: @((NSInteger)exportSize.height),
        };
        AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:videoSettings];
        NSDictionary *pbAttrs = @{
            (NSString *)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (NSString *)kCVPixelBufferWidthKey: @((NSInteger)exportSize.width),
            (NSString *)kCVPixelBufferHeightKey: @((NSInteger)exportSize.height),
        };
        AVAssetWriterInputPixelBufferAdaptor *adaptor =
            [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
                                                                             sourcePixelBufferAttributes:pbAttrs];
        if (![writer canAddInput:input]) {
            [self finishExportWithSuccess:NO message:@"Cannot add input"];
            return;
        }
        [writer addInput:input];
        [writer startWriting];
        [writer startSessionAtSourceTime:kCMTimeZero];

        CGColorSpaceRef exportCS = CGColorSpaceCreateDeviceRGB();
        for (NSInteger f = 0; f < totalFrames; f++) {
            @autoreleasepool {
                while (!input.isReadyForMoreMediaData) {
                    [NSThread sleepForTimeInterval:0.005];
                }
                CGFloat t = (CGFloat)f / (CGFloat)fps;
                CIImage *ci = [self renderGlitchFrameAtTime:t targetSize:exportSize];
                CVPixelBufferRef pb = NULL;
                CVPixelBufferPoolCreatePixelBuffer(NULL, adaptor.pixelBufferPool, &pb);
                if (pb && ci) {
                    [self.ciContext render:ci toCVPixelBuffer:pb bounds:CGRectMake(0, 0, exportSize.width, exportSize.height) colorSpace:exportCS];
                    [adaptor appendPixelBuffer:pb withPresentationTime:CMTimeMake(f, fps)];
                    CVPixelBufferRelease(pb);
                }
                if (f % 10 == 0) {
                    NSInteger pct = (NSInteger)((f * 100) / MAX(1, totalFrames));
                    dispatch_async(dispatch_get_main_queue(), ^{
                        self.statusLabel.text = [NSString stringWithFormat:@"Exporting… %ld%%", (long)pct];
                    });
                }
            }
        }

        CGColorSpaceRelease(exportCS);
        [input markAsFinished];
        [writer finishWritingWithCompletionHandler:^{
            if (writer.status == AVAssetWriterStatusCompleted) {
                [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                    [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:outURL];
                } completionHandler:^(BOOL success, NSError *saveErr) {
                    [self finishExportWithSuccess:success message:(success ? @"Saved to Photos! ✓" : @"Save denied (check Photos permission)")];
                }];
            } else {
                [self finishExportWithSuccess:NO message:@"Export failed"];
            }
        }];
    });
}

- (void)finishExportWithSuccess:(BOOL)success message:(NSString *)msg {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.isExporting = NO;
        self.exportBtn.enabled = YES;
        self.statusLabel.text = msg;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:(success ? @"HAMO GLITCH" : @"Error")
                                                                    message:msg
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    });
}

@end
