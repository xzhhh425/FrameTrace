#include "../../Sources/Analysis/PixelCore.h"

// WebCodecs exposes either planar or interleaved 4:2:0. Normalize only the
// chroma layout, without converting pixels to RGB or rescaling the originals.
void ft_planar(const uint8_t *uv, uint8_t *dest, int pixels) {
    for (int i = 0; i < pixels; i++) {
        dest[i] = uv[i * 2];
        dest[pixels + i] = uv[i * 2 + 1];
    }
}

void ft_reduce10(const uint16_t *src, uint8_t *dest, int length) {
    for (int i = 0; i < length; i++)
        dest[i] = (uint8_t)(src[i] >> 2);
}

void ft_measure(int w, int h, const uint8_t *a, const uint8_t *b, const uint8_t *u, const uint8_t *v, float *heat,
                double *scores) {
    FTMeasure m = {0};
    compareLuma(&m, a, b, w, w, w, h, heat);
    int cw = (w + 1) / 2, ch = (h + 1) / 2;
    uint64_t chroma = compareChroma(u, v, cw, cw, cw, 2 * ch);
    scores[0] = m.ssim;
    scores[1] = m.lumaMAE;
    scores[2] = (double)chroma / (2 * cw * ch);
    scores[3] = m.mseY;
}

void ft_thumbnail(int w, int h, const uint8_t *src, uint8_t *out) {
    thumbnail(w, h, src, w, out);
}
