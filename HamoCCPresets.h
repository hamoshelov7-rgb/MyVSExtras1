#pragma once
#include <CoreGraphics/CoreGraphics.h>

// Only 2 entries per user request:
//   0: No Effect (clean empty baseline)
//   1: Cold Main CC (full 5-stage pipeline tuned directly from 4K before/after video)

#define HAMO_CC_PRESET_COUNT 2

static const char *const kHamoCCPresetNames[HAMO_CC_PRESET_COUNT] = {
    "No Effect",
    "Cold Main CC"
};

// Measured per-channel monotonic S-curve knots for Cold Main CC
static const float kColdMainX[11] = {0.00f, 0.08f, 0.17f, 0.28f, 0.40f, 0.50f, 0.62f, 0.72f, 0.84f, 0.96f, 1.00f};
static const float kColdMainR[11] = {0.00f, 0.06f, 0.15f, 0.26f, 0.41f, 0.55f, 0.75f, 0.89f, 0.97f, 1.00f, 1.00f};
static const float kColdMainG[11] = {0.00f, 0.06f, 0.15f, 0.26f, 0.42f, 0.57f, 0.74f, 0.87f, 0.96f, 1.00f, 1.00f};
static const float kColdMainB[11] = {0.00f, 0.08f, 0.16f, 0.29f, 0.46f, 0.61f, 0.76f, 0.86f, 0.95f, 1.00f, 1.00f};
