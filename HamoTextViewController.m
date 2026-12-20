#import "HamoTextViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreImage/CoreImage.h>
#import <CoreVideo/CoreVideo.h>
#import <Photos/Photos.h>
#include <math.h>

typedef NS_ENUM(NSInteger, HamoTextStyle) {
    HamoTextStyleBlue3D = 0,      // gujju1copy23.x.aep — Bold ice-blue 3D + electric glow + trail
    HamoTextStyleWhiteShine = 1,  // gujju2.aep — White serif 3D + per-letter flip + outward light rays
    HamoTextStyleGoldSparkle = 2, // gujju4.aep — Warm gold/white 3D zoom + sparkles + golden bloom
};

static inline CGFloat hte_clamp(CGFloat v, CGFloat lo, CGFloat hi) {
    return fmax(lo, fmin(hi, v));
}

static inline CGFloat hte_easeOutCubic(CGFloat t) {
    t = hte_clamp(t, 0.0, 1.0);
    CGFloat inv = 1.0 - t;
    return 1.0 - inv * inv * inv;
}

static inline CGFloat hte_easeInCubic(CGFloat t) {
    t = hte_clamp(t, 0.0, 1.0);
    return t * t * t;
}

static inline CGFloat hte_easeInOutCubic(CGFloat t) {
    t = hte_clamp(t, 0.0, 1.0);
    return (t < 0.5) ? (4.0 * t * t * t) : (1.0 - pow(-2.0 * t + 2.0, 3.0) / 2.0);
}

static inline CGFloat hte_hash(NSInteger n) {
    CGFloat x = sin((CGFloat)n * 127.1 + 311.7) * 43758.5453123;
    return x - floor(x);
}

@interface HamoTextViewController () <UITextFieldDelegate>
@property (nonatomic, strong) CIContext *ciContext;
@property (nonatomic, strong) UIImageView *previewView;
@property (nonatomic, strong) UITextField *textField;
@property (nonatomic, strong) NSMutableArray<UIButton *> *styleButtons;
@property (nonatomic, strong) UIButton *playPauseBtn;
@property (nonatomic, strong) UIButton *exportBtn;
@property (nonatomic, strong) UISlider *timelineSlider;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *statusLabel;

@property (nonatomic, strong) UISlider *startSpeedSlider;
@property (nonatomic, strong) UISlider *holdSlider;
@property (nonatomic, strong) UISlider *endSpeedSlider;
@property (nonatomic, strong) UISlider *fontSizeSlider;
@property (nonatomic, strong) UILabel *startSpeedLbl;
@property (nonatomic, strong) UILabel *holdLbl;
@property (nonatomic, strong) UILabel *endSpeedLbl;
@property (nonatomic, strong) UILabel *fontSizeLbl;

@property (nonatomic, assign) HamoTextStyle selectedStyle;
@property (nonatomic, assign) CGFloat startDuration; // seconds (lower = faster entrance)
@property (nonatomic, assign) CGFloat holdDuration;  // seconds
@property (nonatomic, assign) CGFloat endDuration;   // seconds (lower = faster exit)
@property (nonatomic, assign) CGFloat fontSize;
@property (nonatomic, assign) CGFloat currentTime;

@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic, assign) CFTimeInterval lastTickTime;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) BOOL isExporting;
@end

@implementation HamoTextViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.04 alpha:1.0];
    self.ciContext = [CIContext contextWithOptions:@{ kCIContextUseSoftwareRenderer: @NO }];

    self.selectedStyle = HamoTextStyleBlue3D;
    self.startDuration = 0.90;
    self.holdDuration = 1.40;
    self.endDuration = 0.85;
    self.fontSize = 118.0;
    self.currentTime = 0.95;

    [self buildUI];
    [self selectStyle:HamoTextStyleBlue3D];
    [self togglePlay];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopPlayback];
}

- (CGFloat)totalDuration {
    return MAX(0.6, self.startDuration + self.holdDuration + self.endDuration);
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
    title.text = @"HAMO TE";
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

    // Text input
    CGFloat y = topPad + 44.0;
    self.textField = [[UITextField alloc] initWithFrame:CGRectMake(12, y, w - 24, 38)];
    self.textField.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1.0];
    self.textField.layer.cornerRadius = 9.0;
    self.textField.layer.borderWidth = 1.0;
    self.textField.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    self.textField.textColor = [UIColor whiteColor];
    self.textField.textAlignment = NSTextAlignmentCenter;
    self.textField.font = [UIFont boldSystemFontOfSize:17];
    self.textField.text = @"HAMO";
    self.textField.attributedPlaceholder = [[NSAttributedString alloc]
        initWithString:@"Type your text..."
            attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:0.5 alpha:1.0]}];
    self.textField.returnKeyType = UIReturnKeyDone;
    self.textField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.textField.delegate = self;
    [self.textField addTarget:self action:@selector(textChanged) forControlEvents:UIControlEventEditingChanged];
    [self.view addSubview:self.textField];

    // Preview canvas (1:1 black background ready for Video Star Screen/Add blend)
    y += 46.0;
    CGFloat previewH = MIN(self.view.bounds.size.height * 0.34, 280.0);
    self.previewView = [[UIImageView alloc] initWithFrame:CGRectMake(12, y, w - 24, previewH)];
    self.previewView.backgroundColor = [UIColor blackColor];
    self.previewView.contentMode = UIViewContentModeScaleAspectFit;
    self.previewView.layer.cornerRadius = 10.0;
    self.previewView.layer.borderWidth = 1.0;
    self.previewView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.15].CGColor;
    self.previewView.clipsToBounds = YES;
    [self.view addSubview:self.previewView];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, y + previewH - 24, w - 40, 20)];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.textColor = [UIColor colorWithWhite:0.88 alpha:0.8];
    self.statusLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    [self.view addSubview:self.statusLabel];

    // Controls
    y += previewH + 10.0;
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, y, w, self.view.bounds.size.height - y)];
    [self.view addSubview:scroll];

    CGFloat cy = 2.0;

    // Play + scrubber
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
    self.timelineSlider.maximumValue = [self totalDuration];
    self.timelineSlider.tintColor = [UIColor colorWithRed:0.35 green:0.84 blue:1.0 alpha:1.0];
    [self.timelineSlider addTarget:self action:@selector(timelineChanged:) forControlEvents:UIControlEventValueChanged];
    [scroll addSubview:self.timelineSlider];

    self.timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 64, cy, 52, 30)];
    self.timeLabel.textColor = [UIColor whiteColor];
    self.timeLabel.textAlignment = NSTextAlignmentRight;
    self.timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    self.timeLabel.text = @"0.00s";
    [scroll addSubview:self.timeLabel];
    cy += 40.0;

    // 3 Style buttons
    NSArray<NSString *> *titles = @[@"1. Blue 3D", @"2. White Shine", @"3. Gold Sparkle"];
    self.styleButtons = [NSMutableArray array];
    CGFloat bw = (w - 24.0 - 12.0) / 3.0;
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(12 + i * (bw + 6.0), cy, bw, 38);
        b.tag = i;
        b.layer.cornerRadius = 8.0;
        b.layer.borderWidth = 1.2;
        [b setTitle:titles[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.75;
        [b addTarget:self action:@selector(styleBtnTapped:) forControlEvents:UIControlEventTouchUpInside];
        [scroll addSubview:b];
        [self.styleButtons addObject:b];
    }
    cy += 48.0;

    // Speed & Size Sliders
    cy = [self addSliderRowIn:scroll y:cy title:@"Start" min:0.20 max:2.50 val:self.startDuration slot:0];
    cy = [self addSliderRowIn:scroll y:cy title:@"Hold"  min:0.30 max:3.00 val:self.holdDuration  slot:1];
    cy = [self addSliderRowIn:scroll y:cy title:@"End"   min:0.20 max:2.50 val:self.endDuration   slot:2];
    cy = [self addSliderRowIn:scroll y:cy title:@"Size"  min:60.0 max:180.0 val:self.fontSize     slot:3];

    scroll.contentSize = CGSizeMake(w, cy + 40.0);
}

- (CGFloat)addSliderRowIn:(UIView *)parent y:(CGFloat)y title:(NSString *)title min:(CGFloat)minV max:(CGFloat)maxV val:(CGFloat)val slot:(NSInteger)slot {
    CGFloat w = self.view.bounds.size.width;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(12, y, 52, 26)];
    lbl.text = title;
    lbl.textColor = [UIColor colorWithWhite:0.86 alpha:1.0];
    lbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [parent addSubview:lbl];

    UISlider *sl = [[UISlider alloc] initWithFrame:CGRectMake(64, y, w - 134, 26)];
    sl.minimumValue = minV;
    sl.maximumValue = maxV;
    sl.value = val;
    sl.tintColor = [UIColor colorWithRed:0.35 green:0.84 blue:1.0 alpha:1.0];
    [sl addTarget:self action:@selector(slidersChanged) forControlEvents:UIControlEventValueChanged];
    [parent addSubview:sl];

    UILabel *vl = [[UILabel alloc] initWithFrame:CGRectMake(w - 66, y, 54, 26)];
    vl.textColor = [UIColor whiteColor];
    vl.textAlignment = NSTextAlignmentRight;
    vl.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    vl.text = (slot == 3) ? [NSString stringWithFormat:@"%.0fpt", val] : [NSString stringWithFormat:@"%.2fs", val];
    [parent addSubview:vl];

    if (slot == 0) { self.startSpeedSlider = sl; self.startSpeedLbl = vl; }
    else if (slot == 1) { self.holdSlider = sl; self.holdLbl = vl; }
    else if (slot == 2) { self.endSpeedSlider = sl; self.endSpeedLbl = vl; }
    else { self.fontSizeSlider = sl; self.fontSizeLbl = vl; }
    return y + 36.0;
}

#pragma mark - Actions

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    [self renderCurrentFrame];
    return YES;
}

- (void)textChanged {
    [self renderCurrentFrame];
}

- (void)dismissSelf {
    [self stopPlayback];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)styleBtnTapped:(UIButton *)sender {
    [self selectStyle:(HamoTextStyle)sender.tag];
}

- (void)selectStyle:(HamoTextStyle)style {
    self.selectedStyle = style;
    UIColor *accent = [UIColor colorWithRed:0.25 green:0.65 blue:1.0 alpha:1.0];
    NSString *desc = @"Blue Electric 3D • Deep Glow • Trail";
    if (style == HamoTextStyleWhiteShine) {
        accent = [UIColor colorWithWhite:0.95 alpha:1.0];
        desc = @"White Serif 3D • Flip • Light Rays";
    } else if (style == HamoTextStyleGoldSparkle) {
        accent = [UIColor colorWithRed:1.0 green:0.80 blue:0.32 alpha:1.0];
        desc = @"Gold 3D Zoom • Sparkles • Bloom";
    }
    for (UIButton *b in self.styleButtons) {
        BOOL active = (b.tag == style);
        b.backgroundColor = active ? [accent colorWithAlphaComponent:0.25] : [UIColor colorWithWhite:0.12 alpha:1.0];
        b.layer.borderColor = active ? accent.CGColor : [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    }
    self.statusLabel.text = desc;
    [self renderCurrentFrame];
}

- (void)slidersChanged {
    self.startDuration = self.startSpeedSlider.value;
    self.holdDuration = self.holdSlider.value;
    self.endDuration = self.endSpeedSlider.value;
    self.fontSize = self.fontSizeSlider.value;

    self.startSpeedLbl.text = [NSString stringWithFormat:@"%.2fs", self.startDuration];
    self.holdLbl.text = [NSString stringWithFormat:@"%.2fs", self.holdDuration];
    self.endSpeedLbl.text = [NSString stringWithFormat:@"%.2fs", self.endDuration];
    self.fontSizeLbl.text = [NSString stringWithFormat:@"%.0fpt", self.fontSize];

    CGFloat total = [self totalDuration];
    self.timelineSlider.maximumValue = total;
    if (self.currentTime > total) self.currentTime = total;
    [self renderCurrentFrame];
}

- (void)timelineChanged:(UISlider *)sender {
    [self stopPlayback];
    self.currentTime = sender.value;
    [self renderCurrentFrame];
}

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
    CGFloat total = [self totalDuration];
    if (self.currentTime > total) self.currentTime = 0.0;
    self.timelineSlider.value = self.currentTime;
    [self renderCurrentFrame];
}

#pragma mark - 3D Text Frame Renderer (Core Graphics + Core Image)

- (UIFont *)fontForStyle:(HamoTextStyle)style size:(CGFloat)size {
    UIFont *f = nil;
    if (style == HamoTextStyleBlue3D) {
        f = [UIFont fontWithName:@"AvenirNextCondensed-Heavy" size:size];
        if (!f) f = [UIFont systemFontOfSize:size weight:UIFontWeightBlack];
    } else if (style == HamoTextStyleWhiteShine) {
        f = [UIFont fontWithName:@"TimesNewRomanPS-BoldMT" size:size];
        if (!f) f = [UIFont fontWithName:@"Georgia-Bold" size:size];
        if (!f) f = [UIFont boldSystemFontOfSize:size];
    } else {
        f = [UIFont fontWithName:@"Georgia-BoldItalic" size:size];
        if (!f) f = [UIFont italicSystemFontOfSize:size];
    }
    return f;
}

- (CIImage *)renderFrameAtTime:(CGFloat)t targetSize:(CGSize)size {
    NSString *text = self.textField.text;
    if (!text || text.length == 0) text = @"HAMO";

    CGFloat total = [self totalDuration];
    CGFloat tStartEnd = self.startDuration;
    CGFloat tHoldEnd = self.startDuration + self.holdDuration;

    // inP: 0->1 during entrance, outP: 0->1 during exit
    CGFloat inP = (t <= tStartEnd) ? hte_clamp(t / MAX(0.01, self.startDuration), 0.0, 1.0) : 1.0;
    CGFloat outP = (t > tHoldEnd) ? hte_clamp((t - tHoldEnd) / MAX(0.01, self.endDuration), 0.0, 1.0) : 0.0;

    CGFloat scaleRef = size.width / 720.0;
    CGFloat drawFontSize = self.fontSize * scaleRef;
    UIFont *font = [self fontForStyle:self.selectedStyle size:drawFontSize];

    // Colors per style
    UIColor *faceColor = [UIColor whiteColor];
    UIColor *extrudeColor = [UIColor colorWithRed:0.06 green:0.20 blue:0.48 alpha:1.0];
    UIColor *glowColor = [UIColor colorWithRed:0.22 green:0.62 blue:1.0 alpha:1.0];
    if (self.selectedStyle == HamoTextStyleBlue3D) {
        faceColor = [UIColor colorWithRed:0.78 green:0.93 blue:1.0 alpha:1.0];
        extrudeColor = [UIColor colorWithRed:0.08 green:0.30 blue:0.68 alpha:1.0];
        glowColor = [UIColor colorWithRed:0.18 green:0.58 blue:1.0 alpha:1.0];
    } else if (self.selectedStyle == HamoTextStyleWhiteShine) {
        faceColor = [UIColor whiteColor];
        extrudeColor = [UIColor colorWithWhite:0.36 alpha:1.0];
        glowColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    } else {
        faceColor = [UIColor colorWithRed:1.0 green:0.95 blue:0.76 alpha:1.0];
        extrudeColor = [UIColor colorWithRed:0.55 green:0.36 blue:0.10 alpha:1.0];
        glowColor = [UIColor colorWithRed:1.0 green:0.74 blue:0.24 alpha:1.0];
    }

    // Create base bitmap context (black bg for Video Star Screen/Add mode)
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)size.width, (size_t)size.height, 8, 0, cs, kCGImageAlphaPremultipliedLast);
    CGContextSetFillColorWithColor(ctx, [UIColor blackColor].CGColor);
    CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));

    // Flip to UIKit coords for text drawing
    UIGraphicsPushContext(ctx);
    CGContextTranslateCTM(ctx, 0, size.height);
    CGContextScaleCTM(ctx, 1.0, -1.0);

    // Measure full word to center characters
    NSDictionary *baseAttrs = @{ NSFontAttributeName: font };
    CGSize wordSize = [text sizeWithAttributes:baseAttrs];
    CGFloat maxAllowedW = size.width * 0.84;
    if (wordSize.width > maxAllowedW && wordSize.width > 1.0) {
        CGFloat shrink = maxAllowedW / wordSize.width;
        font = [self fontForStyle:self.selectedStyle size:drawFontSize * shrink];
        baseAttrs = @{ NSFontAttributeName: font };
        wordSize = [text sizeWithAttributes:baseAttrs];
    }

    CGFloat cx = size.width * 0.5;
    CGFloat cy = size.height * 0.5;
    CGFloat cursorX = cx - wordSize.width * 0.5;
    NSUInteger len = text.length;

    // Style 1: Subtle horizontal/curved reflection streak on entrance
    if (self.selectedStyle == HamoTextStyleBlue3D && inP < 0.92 && outP < 0.05) {
        CGFloat trailAlpha = (1.0 - inP) * 0.36;
        CGContextSaveGState(ctx);
        CGContextSetStrokeColorWithColor(ctx, [glowColor colorWithAlphaComponent:trailAlpha].CGColor);
        CGContextSetLineWidth(ctx, 18.0 * scaleRef * (1.0 - inP * 0.6));
        CGFloat rx = 90.0 * scaleRef + inP * (size.width * 0.32);
        CGContextAddArc(ctx, cx, cy, rx, -0.7, 0.7, 0);
        CGContextStrokePath(ctx);
        CGContextRestoreGState(ctx);
    }

    // Style 2: Outward white radial light rays (CC Light Rays / Shine)
    if (self.selectedStyle == HamoTextStyleWhiteShine && inP > 0.25 && outP < 0.85) {
        CGFloat rayAlpha = hte_clamp(inP, 0.0, 1.0) * (1.0 - outP) * 0.16;
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, cx, cy);
        for (int r = 0; r < 24; r++) {
            CGFloat ang = ((CGFloat)r / 24.0) * M_PI * 2.0 + sin(t * 0.9) * 0.04;
            CGFloat rLen = (150.0 + 95.0 * hte_hash(r + 7)) * scaleRef;
            CGContextSaveGState(ctx);
            CGContextRotateCTM(ctx, ang);
            CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:rayAlpha].CGColor);
            CGContextFillRect(ctx, CGRectMake(0, -1.5 * scaleRef, rLen, 3.0 * scaleRef));
            CGContextRestoreGState(ctx);
        }
        CGContextRestoreGState(ctx);
    }

    // Global zoom for Style 3 (gujju4 zoom in -> zoom out)
    CGFloat globalScale = 1.0;
    CGFloat globalAlpha = 1.0;
    if (self.selectedStyle == HamoTextStyleGoldSparkle) {
        if (inP < 1.0) {
            globalScale = 0.22 + 0.78 * hte_easeOutCubic(inP);
            globalAlpha = hte_easeOutCubic(inP);
        }
        if (outP > 0.0) {
            globalScale *= (1.0 - 0.82 * hte_easeInCubic(outP));
            globalAlpha *= (1.0 - hte_easeInCubic(outP));
        }
    }

    // Draw per-character 3D extruded glyphs
    for (NSUInteger i = 0; i < len; i++) {
        NSString *ch = [text substringWithRange:NSMakeRange(i, 1)];
        CGSize chSize = [ch sizeWithAttributes:baseAttrs];
        CGFloat charCenterX = cursorX + chSize.width * 0.5;
        CGFloat charCenterY = cy;
        cursorX += chSize.width;

        CGFloat frac = (len > 1) ? ((CGFloat)i / (CGFloat)(len - 1)) : 0.5;

        // Per-letter staggered progress
        CGFloat lIn = hte_clamp((inP - frac * 0.32) / 0.68, 0.0, 1.0);
        CGFloat lOut = hte_clamp((outP - frac * 0.32) / 0.68, 0.0, 1.0);
        CGFloat easeIn = hte_easeOutCubic(lIn);
        CGFloat easeOut = hte_easeInCubic(lOut);

        CGFloat dx = 0.0, dy = 0.0, rot = 0.0, sx = 1.0, sy = 1.0, alpha = 1.0;

        if (self.selectedStyle == HamoTextStyleBlue3D) {
            // Horizontal fan-in from center + gentle glow fade out
            dx = (charCenterX - cx) * (1.0 - easeIn) * -0.55;
            sx = 0.15 + 0.85 * easeIn;
            sy = 0.75 + 0.25 * easeIn;
            alpha = easeIn * (1.0 - hte_easeInOutCubic(outP));
        } else if (self.selectedStyle == HamoTextStyleWhiteShine) {
            // Per-letter 3D tumble/flip + scatter out (matching gujju2.mp4)
            CGFloat dir = (hte_hash((NSInteger)i + 3) > 0.5) ? 1.0 : -1.0;
            dx = (1.0 - easeIn) * dir * 80.0 * scaleRef + easeOut * dir * 130.0 * scaleRef;
            dy = (1.0 - easeIn) * (hte_hash((NSInteger)i + 19) - 0.5) * 90.0 * scaleRef + easeOut * 110.0 * scaleRef;
            rot = (1.0 - easeIn) * dir * 1.4 + easeOut * dir * 1.8;
            sx = (0.18 + 0.82 * easeIn) * (1.0 - 0.65 * easeOut);
            sy = (0.55 + 0.45 * easeIn) * (1.0 - 0.65 * easeOut);
            alpha = easeIn * (1.0 - easeOut);
        } else {
            // Gold Sparkle 3D subtle wave during hold
            dy = sin(t * 2.8 + frac * 3.14) * 3.5 * scaleRef;
            sx = globalScale;
            sy = globalScale;
            alpha = globalAlpha;
        }

        if (alpha <= 0.02) continue;

        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, charCenterX + dx, charCenterY + dy);
        if (fabs(rot) > 0.001) CGContextRotateCTM(ctx, rot);
        CGContextScaleCTM(ctx, sx, sy);

        // 3D Extrusion depth layers (Element 3D look)
        NSInteger depthLayers = (self.selectedStyle == HamoTextStyleBlue3D) ? 9 : 6;
        for (NSInteger d = depthLayers; d >= 1; d--) {
            CGFloat offX = (CGFloat)d * 0.85 * scaleRef;
            CGFloat offY = (CGFloat)d * 0.95 * scaleRef;
            NSDictionary *extAttrs = @{
                NSFontAttributeName: font,
                NSForegroundColorAttributeName: [extrudeColor colorWithAlphaComponent:alpha * (0.45 + 0.05 * (depthLayers - d))]
            };
            [ch drawAtPoint:CGPointMake(-chSize.width * 0.5 + offX, -chSize.height * 0.5 + offY) withAttributes:extAttrs];
        }

        // Main front glyph with subtle glow shadow
        CGContextSetShadowWithColor(ctx, CGSizeZero, 18.0 * scaleRef, [glowColor colorWithAlphaComponent:alpha * 0.85].CGColor);
        NSDictionary *faceAttrs = @{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: [faceColor colorWithAlphaComponent:alpha]
        };
        [ch drawAtPoint:CGPointMake(-chSize.width * 0.5, -chSize.height * 0.5) withAttributes:faceAttrs];
        CGContextRestoreGState(ctx);
    }

    // Style 3: Golden sparkle glint particles over text
    if (self.selectedStyle == HamoTextStyleGoldSparkle && globalAlpha > 0.15) {
        CGFloat sparkBase = globalAlpha;
        for (int s = 0; s < 28; s++) {
            CGFloat phase = hte_hash(s + 41) * 6.28 + t * (4.0 + 3.0 * hte_hash(s + 13));
            CGFloat tw = pow(fmax(0.0, sin(phase)), 4.0);
            if (tw < 0.25) continue;
            CGFloat px = cx + (hte_hash(s + 5) - 0.5) * wordSize.width * globalScale * 1.1;
            CGFloat py = cy + (hte_hash(s + 29) - 0.5) * wordSize.height * globalScale * 0.9;
            CGFloat sz = (2.5 + 5.5 * tw) * scaleRef;
            CGContextSaveGState(ctx);
            CGContextSetFillColorWithColor(ctx, [UIColor colorWithRed:1.0 green:0.96 blue:0.75 alpha:tw * sparkBase].CGColor);
            CGContextFillEllipseInRect(ctx, CGRectMake(px - sz * 0.5, py - sz * 0.5, sz, sz));
            CGContextRestoreGState(ctx);
        }
    }

    UIGraphicsPopContext();
    CGImageRef rawCG = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);

    if (!rawCG) return [[CIImage imageWithColor:[CIColor blackColor]] imageByCroppingToRect:CGRectMake(0, 0, size.width, size.height)];
    CIImage *img = [CIImage imageWithCGImage:rawCG];
    CGImageRelease(rawCG);

    // Core Image Deep Glow (CIBloom) matching AE Deep Glow / Light Rays
    CGRect rect = CGRectMake(0, 0, size.width, size.height);
    CIFilter *bloom = [CIFilter filterWithName:@"CIBloom"];
    [bloom setValue:img forKey:kCIInputImageKey];
    [bloom setValue:@((self.selectedStyle == HamoTextStyleWhiteShine ? 26.0 : 20.0) * scaleRef) forKey:kCIInputRadiusKey];
    [bloom setValue:@(self.selectedStyle == HamoTextStyleBlue3D ? 0.95 : 0.85) forKey:kCIInputIntensityKey];
    CIImage *out = [bloom.outputImage imageByCroppingToRect:rect];

    // Subtle motion blur pulse when entering/exiting fast
    if ((inP < 0.28 || outP > 0.72) && self.selectedStyle == HamoTextStyleGoldSparkle) {
        CIFilter *gb = [CIFilter filterWithName:@"CIGaussianBlur"];
        [gb setValue:[out imageByClampingToExtent] forKey:kCIInputImageKey];
        CGFloat amt = (inP < 0.28) ? (1.0 - inP / 0.28) : ((outP - 0.72) / 0.28);
        [gb setValue:@(8.0 * scaleRef * amt) forKey:kCIInputRadiusKey];
        out = [gb.outputImage imageByCroppingToRect:rect];
    }

    (void)total;
    return out;
}

- (void)renderCurrentFrame {
    CGFloat total = [self totalDuration];
    self.timeLabel.text = [NSString stringWithFormat:@"%.2fs", self.currentTime];
    self.timelineSlider.maximumValue = total;

    CGSize sz = CGSizeMake(540, 540);
    CIImage *ci = [self renderFrameAtTime:self.currentTime targetSize:sz];
    CGImageRef cg = [self.ciContext createCGImage:ci fromRect:CGRectMake(0, 0, sz.width, sz.height)];
    if (cg) {
        self.previewView.image = [UIImage imageWithCGImage:cg];
        CGImageRelease(cg);
    }
}

#pragma mark - MP4 Export (1080x1080 Black BG for Video Star Screen/Add Blend)

- (void)exportTapped {
    if (self.isExporting) return;
    [self stopPlayback];
    [self.textField resignFirstResponder];
    self.isExporting = YES;
    self.exportBtn.enabled = NO;
    self.statusLabel.text = @"Exporting MP4…";

    CGSize exportSize = CGSizeMake(1080, 1080);
    int32_t fps = 30;
    CGFloat total = [self totalDuration];
    NSInteger totalFrames = (NSInteger)ceil(total * fps);
    NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"hamo_te_%.0f.mp4", [NSDate date].timeIntervalSince1970]];
    [[NSFileManager defaultManager] removeItemAtPath:outPath error:nil];
    NSURL *outURL = [NSURL fileURLWithPath:outPath];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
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
                CIImage *ci = [self renderFrameAtTime:t targetSize:exportSize];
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
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:(success ? @"HAMO TE" : @"Error")
                                                                    message:msg
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    });
}

@end
