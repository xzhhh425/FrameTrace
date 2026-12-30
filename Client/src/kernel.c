#include "../../Sources/Analysis/PixelCore.h"

// Preserve the decoded 4:2:0 samples when only the chroma layout differs.
void ft_planar(const uint8_t *uv, uint8_t *dest, int pixels) {
    for (int i = 0; i < pixels; i++) {
        dest[i] = uv[i * 2];
        dest[pixels + i] = uv[i * 2 + 1];
    }
}

// Chromium on Android can deliver canvas-backed frames. Convert packed RGB
// to video-range BT.709 with 16 fractional bits. Average chroma over the
// visible samples of each 2x2 block, including partial right and bottom edges.
void ft_rgb420(int w, int h, const uint8_t *src, int bgr, uint8_t *dest) {
    uint8_t *u = dest + w * h;
    uint8_t *v = u + ((w + 1) / 2) * ((h + 1) / 2);
    int red = bgr ? 2 : 0, blue = 2 - red;
    for (int y = 0; y < h; y += 2) {
        int rows = y + 1 < h ? 2 : 1;
        for (int x = 0; x < w; x += 2) {
            int cols = x + 1 < w ? 2 : 1;
            int sr = 0, sg = 0, sb = 0;
            for (int j = 0; j < rows; j++) {
                int i = (y + j) * w + x;
                for (int k = 0; k < cols; k++, i++) {
                    const uint8_t *p = src + 4 * i;
                    int r = p[red], g = p[1], b = p[blue];
                    dest[i] = 16 + ((11966 * r + 40254 * g + 4064 * b + 32768) >> 16);
                    sr += r;
                    sg += g;
                    sb += b;
                }
            }
            int scale = rows * cols * 65536;
            int bias = 128 * scale + scale / 2;
            *u++ = (bias - 6596 * sr - 22188 * sg + 28784 * sb) / scale;
            *v++ = (bias + 28784 * sr - 26145 * sg - 2639 * sb) / scale;
        }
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
