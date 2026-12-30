#pragma once
#include "Pixels.h"
#include <stddef.h>
#ifdef __ARM_NEON
#include <arm_neon.h>
#endif

// Shared by CoreVideo and WebCodecs. Only visible samples are compared.
// The portable path also handles partial 8x8 blocks on Apple Silicon.
typedef struct {
    uint32_t a, b, aa, bb, ab, absDiff;
} Block;

#ifdef __ARM_NEON
// Use integer sums for full 8x8 tiles. The final row/column can be partial.
static inline Block block8(const uint8_t *a, const uint8_t *b, size_t sa, size_t sb) {
    uint16x8_t sumA = {0}, sumB = {0}, sumD = {0};
    uint32x4_t aa = {0}, bb = {0}, ab = {0};
    for (int y = 0; y < 8; y++) {
        uint8x8_t x = vld1_u8(a), z = vld1_u8(b);
        sumA = vaddw_u8(sumA, x);
        sumB = vaddw_u8(sumB, z);
        sumD = vabal_u8(sumD, x, z);
        aa = vpadalq_u16(aa, vmull_u8(x, x));
        bb = vpadalq_u16(bb, vmull_u8(z, z));
        ab = vpadalq_u16(ab, vmull_u8(x, z));
        a += sa;
        b += sb;
    }
    return (Block){vaddlvq_u16(sumA), vaddlvq_u16(sumB), vaddvq_u32(aa),
                   vaddvq_u32(bb),    vaddvq_u32(ab),    vaddlvq_u16(sumD)};
}

#endif

static inline Block edge(const uint8_t *a, const uint8_t *b, size_t sa, size_t sb, int h, int w) {
    Block c = {0};
    for (int j = 0; j < h; j++) {
        for (int k = 0; k < w; k++) {
            int x = a[k], y = b[k];
            c.a += x;
            c.b += y;
            c.aa += x * x;
            c.bb += y * y;
            c.ab += x * y;
            c.absDiff += __builtin_abs(x - y);
        }
        a += sa;
        b += sb;
    }
    return c;
}

static void compareLuma(FTMeasure *out, const uint8_t *a, const uint8_t *b, size_t sa, size_t sb, int width, int height,
                        float *heat) {
    uint64_t absDiff = 0, squared = 0;
    double score = 0;
    for (int y = 0; y < height; y += 8) {
        int h = height - y < 8 ? height - y : 8;
        int row = (y / 8) * ((width + 7) / 8);
        for (int x = 0; x < width; x += 8) {
            int w = width - x < 8 ? width - x : 8;
            Block c;
#ifdef __ARM_NEON
            if (w == 8 && h == 8)
                c = block8(a + y * sa + x, b + y * sb + x, sa, sb);
            else
#endif
                c = edge(a + y * sa + x, b + y * sb + x, sa, sb, h, w);
            double n = w * h;
            if (!c.absDiff) {
                score += n;
                continue;
            }
            double mx = c.a / n, my = c.b / n;
            double variance = (c.aa + c.bb) / n - mx * mx - my * my;
            double cov = c.ab / n - mx * my;
            const double c1 = 6.5025, c2 = 58.5225; // (.01*255)^2, (.03*255)^2
            double ssim = ((2 * mx * my + c1) * (2 * cov + c2)) / ((mx * mx + my * my + c1) * (variance + c2));
            score += n * ssim;
            absDiff += c.absDiff;
            squared += c.aa + c.bb - 2 * c.ab;
            if (heat) heat[row + x / 8] += (float)c.absDiff / n;
        }
    }
    double count = (double)width * height;
    out->lumaMAE = absDiff / count;
    out->mseY = squared / count;
    out->ssim = score / count;
}

static uint64_t compareChroma(const uint8_t *a, const uint8_t *b, size_t sa, size_t sb, int w, int h) {
    uint64_t total = 0;
    for (int y = 0; y < h; y++) {
        int x = 0;
#ifdef __ARM_NEON
        uint32x4_t diff = {0};
        for (; x + 16 <= w; x += 16) {
            uint8x16_t delta = vabdq_u8(vld1q_u8(a + x), vld1q_u8(b + x));
            diff = vpadalq_u16(diff, vpaddlq_u8(delta));
        }
        total += vaddlvq_u32(diff);
#endif
        for (; x < w; x++)
            total += __builtin_abs(a[x] - b[x]);
        a += sa;
        b += sb;
    }
    return total;
}

// Equal-area luminance thumbnails are only used by the temporal search.
static inline void thumbnail(int w, int h, const uint8_t *src, size_t stride, uint8_t *out) {
    for (int j = 0; j < 16; j++) {
        int y0 = j * h / 16, y1 = (j + 1) * h / 16;
        if (y1 == y0) y1++;
        for (int i = 0; i < 24; i++) {
            int x0 = i * w / 24, x1 = (i + 1) * w / 24;
            if (x1 == x0) x1++;
            unsigned sum = 0;
            for (int y = y0; y < y1; y++)
                for (int x = x0; x < x1; x++)
                    sum += src[y * stride + x];
            int n = (y1 - y0) * (x1 - x0);
            out[j * 24 + i] = (sum + n / 2) / n;
        }
    }
}
