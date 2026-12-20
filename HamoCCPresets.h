#pragma once
#include <CoreGraphics/CoreGraphics.h>

typedef struct {
    const char *name;
    // CIColorMatrix (row vectors + bias) fitted directly from 4K before/after videos
    CGFloat rX, rY, rZ;
    CGFloat gX, gY, gZ;
    CGFloat bX, bY, bZ;
    CGFloat biasR, biasG, biasB;
    // Full post-processing stages (not just color!)
    CGFloat sharpen;       // CIUnsharpMask intensity (0 = off)
    CGFloat sharpenRadius; // CIUnsharpMask radius
    CGFloat bloom;         // CIBloom intensity (0 = off)
    CGFloat bloomRadius;   // CIBloom radius
    CGFloat vignette;      // CIVignette intensity (0 = off)
    CGFloat vignetteRad;   // CIVignette radius
} HamoCCPreset;

static const HamoCCPreset kHamoCCPresets[] = {
    // 0. Clean empty baseline
    {
        "No Effect",
        1, 0, 0,   0, 1, 0,   0, 0, 1,
        0, 0, 0,
        0, 0,  0, 0,  0, 1.0
    },
    // 1. Cold Main CC
    {
        "Cold Main",
        1.3090,  0.0425, -0.3095,
        0.3982,  0.7720, -0.1154,
        0.1165,  0.1964,  0.7289,
        0.0004, -0.0134, -0.0019,
        0.22, 1.6,   0.10, 14.0,   0.52, 1.35
    },
    // 2. Cold CC (Regular)
    {
        "Cold Reg",
        0.7695,  0.1805,  0.0484,
        0.3894,  0.3050,  0.1517,
        0.1834,  0.0834,  0.6483,
        0.0025,  0.0001,  0.0150,
        0.28, 1.5,   0.05, 12.0,   0.42, 1.30
    },
    // 3. Main CC
    {
        "Main CC",
        0.9659, -0.0003, -0.0073,
        0.1758,  0.6063,  0.0766,
        0.1188, -0.0799,  0.9273,
        0.0347,  0.0183,  0.0510,
        0.32, 1.6,   0.00, 10.0,   0.38, 1.35
    },
    // 4. Dark CC (crushed monochrome contrast + strong sharpen + glow + heavy vignette)
    {
        "Dark CC",
        0.9561, -0.2785,  0.6658,
        0.7689,  0.0396,  0.6001,
        0.7773,  0.0092,  0.6106,
       -0.0761, -0.1309, -0.1196,
        0.65, 1.8,   0.42, 18.0,   1.65, 1.15
    },
    // 5. Slicx7 Like CC (bright glowing highlights + cool lift + soft bloom)
    {
        "Slicx7 CC",
        1.3627, -0.6536,  0.2279,
        0.0872,  1.0147, -0.0953,
        0.0666,  0.0406,  0.8416,
        0.1274,  0.0833,  0.1523,
        0.30, 1.6,   0.48, 20.0,   0.34, 1.35
    },
    // 6. Metal CC (cool metallic desaturation + crisp sharpen + highlight glow)
    {
        "Metal CC",
        1.0761, -0.4014,  0.3698,
        0.3439,  0.3391,  0.3706,
        0.3057,  0.0424,  0.6897,
        0.0408,  0.0457,  0.0528,
        0.58, 1.7,   0.38, 16.0,   0.40, 1.30
    },
    // 7. Movie CC (cinematic contrast + blue lift + halation bloom + vignette)
    {
        "Movie CC",
        1.1797, -0.2921,  0.2475,
        0.2432,  0.6572,  0.2348,
        0.3058, -0.2449,  1.0202,
        0.0569,  0.0304,  0.0876,
        0.55, 1.7,   0.52, 22.0,   0.82, 1.25
    },
};

#define HAMO_CC_PRESET_COUNT (sizeof(kHamoCCPresets) / sizeof(kHamoCCPresets[0]))
