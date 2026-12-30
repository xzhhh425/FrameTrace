#pragma once
#include <stdbool.h>
#include <stdint.h>

// Fingerprints are for temporal matching only. The equality test uses every plane.
enum { FT_SIGNATURE = 24 * 16 };

typedef struct {
    double ssim;
    double lumaMAE;
    double chromaMAE;
    double mseY;
    bool identical;
    bool comparable;
} FTMeasure;

#ifndef __wasm__
#include <CoreVideo/CoreVideo.h>
bool ft_signature(CVPixelBufferRef _Nonnull pixel, uint8_t *_Nonnull output);
FTMeasure ft_compare(CVPixelBufferRef _Nonnull a, CVPixelBufferRef _Nonnull b, float *_Nullable heat);
double ft_distance(const uint8_t *_Nonnull a, const uint8_t *_Nonnull b);
#endif
