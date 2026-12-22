#ifndef ProfileCardShaderCommon_h
#define ProfileCardShaderCommon_h

#include <metal_stdlib>
using namespace metal;

static inline float roundedRectDistance(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

#endif
