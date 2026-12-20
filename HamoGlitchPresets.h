#ifndef HAMO_GLITCH_PRESETS_H
#define HAMO_GLITCH_PRESETS_H

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>

typedef NS_ENUM(NSInteger, HamoGlitchStyle) {
    HamoGlitchStyle1 = 0, // Glitch#1.xml (1080x1080, 30fps, 0.63s active)
    HamoGlitchStyle2 = 1, // glitch#2.xml (1440x1440, 60fps, 0.45s active)
    HamoGlitchStyle4 = 2, // Glitch#4.xml (1080x1080, 60fps, 1.63s active)
    HamoGlitchStyle5 = 3, // GLITCH#5.xml (1080x1080, 60fps, 1.02s active)
};

typedef NS_ENUM(NSInteger, HamoGraphPreset) {
    HamoGraphPresetSmooth = 0,  // Ease in-out (default fade in/out)
    HamoGraphPresetEaseOut = 1, // Fast hit, slow fade out (like Video Star opacity drop)
    HamoGraphPresetEaseIn = 2,  // Slow build, sharp cut
    HamoGraphPresetLinear = 3,  // Linear ramp
    HamoGraphPresetSharp = 4,   // Hard punchy glitch peak
};

typedef struct {
    HamoGlitchStyle style;
    __unsafe_unretained NSString *name;
    __unsafe_unretained NSString *subtitle;
    CGFloat defaultDuration;   // Total glitch duration (seconds) from XML active window
    CGFloat defaultCutRatio;   // Where Clip 1 switches to Clip 2 within [0..1]
    CGFloat maxDisplacePx;     // Peak horizontal displacement in 1080p ref space
    CGFloat maxScatterCount;   // Peak repeat.scatter count
    CGFloat minPosterizeSteps; // Minimum posterize steps at peak
    CGFloat peakExposure;      // Exposure spike EV
    CGFloat maxZoomIn;         // Clip 1 end zoom
    CGFloat maxZoomOut;        // Clip 2 start zoom
    BOOL hasRedMultiply;       // Glitch #4 red multiply + vertical squeeze
    BOOL hasHalftone;          // Glitch #4 halftone dots
    BOOL hasFlashesAndEdges;   // Glitch #2 noise/threshold/flashes/findedges/invert
    BOOL hasRainbowOmino;      // Glitch #5 rainbow ominodiff + hue-shift bar
} HamoGlitchPreset;

static inline const HamoGlitchPreset *HamoGlitchGetPresets(NSInteger *outCount) {
    static const HamoGlitchPreset presets[4] = {
        {
            .style = HamoGlitchStyle1,
            .name = @"Glitch #1",
            .subtitle = @"Displacement • 45° Scatter • Bars",
            .defaultDuration = 0.63,
            .defaultCutRatio = 0.47,   // 900 -> 1200 -> 1532ms
            .maxDisplacePx = 87.0,
            .maxScatterCount = 21.0,
            .minPosterizeSteps = 8.0,
            .peakExposure = 1.08,
            .maxZoomIn = 1.0,
            .maxZoomOut = 1.0,
            .hasRedMultiply = NO,
            .hasHalftone = NO,
            .hasFlashesAndEdges = NO,
            .hasRainbowOmino = NO,
        },
        {
            .style = HamoGlitchStyle2,
            .name = @"Glitch #2",
            .subtitle = @"Flashes • Edges • Turbulent • Invert",
            .defaultDuration = 0.45,
            .defaultCutRatio = 0.67,   // 1633 -> 1933 -> 2082ms
            .maxDisplacePx = 120.0,
            .maxScatterCount = 0.0,
            .minPosterizeSteps = 6.0,
            .peakExposure = 1.40,
            .maxZoomIn = 1.0,
            .maxZoomOut = 1.0,
            .hasRedMultiply = NO,
            .hasHalftone = NO,
            .hasFlashesAndEdges = YES,
            .hasRainbowOmino = NO,
        },
        {
            .style = HamoGlitchStyle4,
            .name = @"Glitch #4",
            .subtitle = @"Zoom • Red Squeeze • Halftone • 300px",
            .defaultDuration = 1.63,
            .defaultCutRatio = 0.52,   // 1150 -> 2000 -> 2782ms
            .maxDisplacePx = 300.0,
            .maxScatterCount = 21.0,
            .minPosterizeSteps = 9.0,
            .peakExposure = 1.08,
            .maxZoomIn = 1.296,
            .maxZoomOut = 1.389,
            .hasRedMultiply = YES,
            .hasHalftone = YES,
            .hasFlashesAndEdges = NO,
            .hasRainbowOmino = NO,
        },
        {
            .style = HamoGlitchStyle5,
            .name = @"Glitch #5",
            .subtitle = @"Rainbow Omino • Hue Bar • 250px",
            .defaultDuration = 1.02,
            .defaultCutRatio = 0.49,   // 1000 -> 1500 -> 2015ms
            .maxDisplacePx = 250.0,
            .maxScatterCount = 28.0,
            .minPosterizeSteps = 6.0,
            .peakExposure = 0.65,
            .maxZoomIn = 1.0,
            .maxZoomOut = 1.0,
            .hasRedMultiply = NO,
            .hasHalftone = NO,
            .hasFlashesAndEdges = NO,
            .hasRainbowOmino = YES,
        },
    };
    if (outCount) *outCount = 4;
    return presets;
}

// Evaluate cubic Bezier curve Y(x) using Newton-Raphson (matching Alight Motion XML easing)
static inline CGFloat HamoCubicBezierY(CGFloat t, CGFloat p1x, CGFloat p1y, CGFloat p2x, CGFloat p2y) {
    t = fmax(0.0, fmin(1.0, t));
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;

    // Solve Bx(u) = t for u
    CGFloat u = t;
    for (int i = 0; i < 6; i++) {
        CGFloat inv = 1.0 - u;
        CGFloat bx = 3.0 * inv * inv * u * p1x + 3.0 * inv * u * u * p2x + u * u * u;
        CGFloat dbx = 3.0 * inv * inv * p1x + 6.0 * inv * u * (p2x - p1x) + 3.0 * u * u * (1.0 - p2x);
        if (fabs(dbx) < 1e-5) break;
        u = fmax(0.0, fmin(1.0, u - (bx - t) / dbx));
    }
    CGFloat inv = 1.0 - u;
    CGFloat by = 3.0 * inv * inv * u * p1y + 3.0 * inv * u * u * p2y + u * u * u;
    return fmax(0.0, fmin(1.0, by));
}

#endif // HAMO_GLITCH_PRESETS_H
