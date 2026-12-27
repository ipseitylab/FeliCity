#include "FelCodec.h"

// Reorder bytes only. No floating point read, rounding or canonicalization,
// including for negative zero and NaN payloads. Buffers are disjoint.
static uint32_t word(const uint8_t *p, size_t step) {
    return (uint32_t)p[0] | (uint32_t)p[step] << 8 |
           (uint32_t)p[2 * step] << 16 | (uint32_t)p[3 * step] << 24;
}

static void put(uint8_t *p, size_t step, uint32_t value) {
    for (size_t i = 0; i < 4; ++i) p[i * step] = (uint8_t)(value >> (8 * i));
}

int fel_columns(void *output, const void *input, size_t bytes, size_t width, size_t period, int reverse) {
    if (!input || !output || input == output || !bytes || bytes > 1048576 ||
        width < 2 || width > 128 || bytes % width || (period && width % 4) || period > 65535 ||
        (period > 1 && period >= bytes / width)) return 0;
    uint8_t *restrict out = output;
    const uint8_t *restrict in = input;
    const size_t rows = bytes / width;
    if (period) {
        // Subtract consecutive little-endian words modulo 2^32. Each
        // component and each frame starts with its own zero predictor.
        for (size_t c = 0; c < width; c += 4) {
            uint32_t previous = 0;
            for (size_t r = 0; r < rows; ++r) {
                size_t index = r * width + c, plane = c * rows + r;
                // A period above one supplies the row length of a grid.
                // Predict from the preceding cell and the change in the
                // previous row. Only earlier words of this frame are read.
                uint32_t prediction = previous;
                if (period > 1 && r > period) {
                    const uint8_t *north = (reverse ? out : in) + index - period * width;
                    prediction += word(north, 1) - word(north - width, 1);
                }
                if (reverse) {
                    uint32_t error = word(in + plane, rows);
                    if (period > 1) error = (error >> 1) ^ (0u - (error & 1u));
                    previous = prediction + error;
                    put(out + index, 1, previous);
                } else {
                    previous = word(in + index, 1);
                    uint32_t error = previous - prediction;
                    // ZigZag packs small deviations of either sign near zero.
                    if (period > 1) error = (error << 1) ^ (0u - (error >> 31));
                    put(out + plane, rows, error);
                }
            }
        }
    } else {
        // Work on a few byte planes at a time to keep both traversal
        // directions cache friendly even for a 128-byte resident record.
        for (size_t c = 0; c < width; c += 8) {
            size_t n = width - c < 8 ? width - c : 8;
            for (size_t r = 0; r < rows; ++r) {
                size_t index = r * width + c, plane = c * rows + r;
                for (size_t j = 0; j < n; ++j) {
                    if (reverse) out[index + j] = in[plane + j * rows];
                    else out[plane + j * rows] = in[index + j];
                }
            }
        }
    }
    return 1;
}
