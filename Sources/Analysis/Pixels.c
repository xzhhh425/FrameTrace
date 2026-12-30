#include "PixelCore.h"

bool ft_signature(CVPixelBufferRef pixel, uint8_t *output) {
    if (CVPixelBufferGetPlaneCount(pixel) != 2 ||
        CVPixelBufferLockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) {
        return false;
    }
    thumbnail((int)CVPixelBufferGetWidthOfPlane(pixel, 0), (int)CVPixelBufferGetHeightOfPlane(pixel, 0),
              CVPixelBufferGetBaseAddressOfPlane(pixel, 0), CVPixelBufferGetBytesPerRowOfPlane(pixel, 0), output);
    CVPixelBufferUnlockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly);
    return true;
}

double ft_distance(const uint8_t *a, const uint8_t *b) {
#ifdef __ARM_NEON
    uint16x8_t sums = vdupq_n_u16(0);
    for (unsigned j = 0; j < FT_SIGNATURE; j += 16) {
        sums = vpadalq_u8(sums, vabdq_u8(vld1q_u8(a + j), vld1q_u8(b + j)));
    }
    return vaddlvq_u16(sums) / (double)FT_SIGNATURE;
#else
    unsigned sum = 0;
    for (int i = 0; i < FT_SIGNATURE; i++)
        sum += __builtin_abs(a[i] - b[i]);
    return (double)sum / FT_SIGNATURE;
#endif
}

FTMeasure ft_compare(CVPixelBufferRef a, CVPixelBufferRef b, float *heat) {
    FTMeasure m = {0};
    if (CVPixelBufferGetPlaneCount(a) != 2 || CVPixelBufferGetPlaneCount(b) != 2 ||
        CVPixelBufferGetPixelFormatType(a) != kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ||
        CVPixelBufferGetPixelFormatType(b) != kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        return m;
    for (int i = 0; i < 2; i++) {
        if (CVPixelBufferGetWidthOfPlane(a, i) != CVPixelBufferGetWidthOfPlane(b, i) ||
            CVPixelBufferGetHeightOfPlane(a, i) != CVPixelBufferGetHeightOfPlane(b, i))
            return m;
    }
    if (CVPixelBufferLockBaseAddress(a, kCVPixelBufferLock_ReadOnly)) return m;
    if (CVPixelBufferLockBaseAddress(b, kCVPixelBufferLock_ReadOnly)) {
        CVPixelBufferUnlockBaseAddress(a, kCVPixelBufferLock_ReadOnly);
        return m;
    }
    compareLuma(&m, CVPixelBufferGetBaseAddressOfPlane(a, 0), CVPixelBufferGetBaseAddressOfPlane(b, 0),
                CVPixelBufferGetBytesPerRowOfPlane(a, 0), CVPixelBufferGetBytesPerRowOfPlane(b, 0),
                (int)CVPixelBufferGetWidthOfPlane(a, 0), (int)CVPixelBufferGetHeightOfPlane(a, 0), heat);
    int cw = (int)CVPixelBufferGetWidthOfPlane(a, 1) * 2, ch = (int)CVPixelBufferGetHeightOfPlane(a, 1);
    uint64_t chroma =
        compareChroma(CVPixelBufferGetBaseAddressOfPlane(a, 1), CVPixelBufferGetBaseAddressOfPlane(b, 1),
                      CVPixelBufferGetBytesPerRowOfPlane(a, 1), CVPixelBufferGetBytesPerRowOfPlane(b, 1), cw, ch);
    m.chromaMAE = (double)chroma / ((double)cw * ch);
    m.identical = m.lumaMAE == 0 && chroma == 0;
    m.comparable = true;
    CVPixelBufferUnlockBaseAddress(b, kCVPixelBufferLock_ReadOnly);
    CVPixelBufferUnlockBaseAddress(a, kCVPixelBufferLock_ReadOnly);
    return m;
}
