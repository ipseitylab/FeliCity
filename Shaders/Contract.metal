#if !defined(__METAL_VERSION__) || __METAL_VERSION__ != 410 || __cplusplus != 201703L
#error Felicity requires MSL 4.1 and its C++17 dialect.
#endif
#include <metal_stdlib>
using namespace metal;

// Exactly antisymmetric pair flux, including at the UInt32 extremes.
inline int flux(uint center, uint neighbor) {
    return neighbor >= center ? int((neighbor - center) / 8u) : -int((center - neighbor) / 8u);
}

// A conservative stencil contract, independent of the eventual momentum solver.
kernel void exchange_depth(device const uint *src [[buffer(0)]],
                           device uint *dst [[buffer(1)]],
                           constant uint2 &size [[buffer(2)]],
                           uint2 p [[thread_position_in_grid]]) {
    if (any(p >= size)) return;
    uint i = p.y * size.x + p.x;
    uint v = src[i];
    int delta = flux(v, src[p.x > 0 ? i-1 : i])
              + flux(v, src[p.x+1 < size.x ? i+1 : i])
              + flux(v, src[p.y > 0 ? i-size.x : i])
              + flux(v, src[p.y+1 < size.y ? i+size.x : i]);
    dst[i] = delta < 0 ? v - uint(-delta) : v + uint(delta);
}
