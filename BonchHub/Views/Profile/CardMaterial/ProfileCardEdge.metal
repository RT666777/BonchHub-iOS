#include "ProfileCardShaderCommon.h"

enum E : int {
    layerW, layerH, pixelScale, anchorX, anchorY,
    cardW, cardH, cornerRadius, thickness,
    toCard00, toCard01, toCard02, toCard10, toCard11, toCard12, toCard20, toCard21, toCard22,
    pressZ, perspective, darkTheme,
    headerBottom, footerTop, lightX, lightY, lightZ, alphaScale,
    edgeCount
};

struct EdgeVertexOut {
    float4 position [[position]];
};

static float3 toCard(float3 v, constant float *u) {
    return float3(dot(float3(u[toCard00], u[toCard01], u[toCard02]), v),
                  dot(float3(u[toCard10], u[toCard11], u[toCard12]), v),
                  dot(float3(u[toCard20], u[toCard21], u[toCard22]), v));
}

static float4 edgeSample(float2 p, constant float *u) {
    const float2 halfSize = float2(u[cardW], u[cardH]) * 0.5;
    const float radius = u[cornerRadius];
    const float depth = u[thickness];
    const float d = u[perspective];

    const float2 q = p - float2(u[anchorX], u[anchorY]);
    float3 origin = float3(0.0, 0.0, d);
    float3 direction = float3(q, 0.0) - origin;
    origin.z += u[pressZ];
    origin = toCard(origin, u);
    direction = toCard(direction, u);
    if (abs(direction.z) < 1e-5) { return float4(0); }

    const float t0 = -origin.z / direction.z;
    const float t1 = (-depth - origin.z) / direction.z;
    const float2 front = origin.xy + direction.xy * t0;
    const float2 back = origin.xy + direction.xy * t1;
    const float d0 = roundedRectDistance(front, halfSize, radius);
    if (d0 <= 0.0) { return float4(0); }
    const float span = length(back - front);
    if (d0 > span + 0.01) { return float4(0); }

    float previous = 0.0;
    float hit = -1.0;
    const int steps = 16;
    for (int i = 1; i <= steps; i++) {
        float s = float(i) / float(steps);
        float2 xy = mix(front, back, s);
        if (roundedRectDistance(xy, halfSize, radius) <= 0.0) {
            float lo = previous, hi = s;
            for (int k = 0; k < 6; k++) {
                float mid = 0.5 * (lo + hi);
                if (roundedRectDistance(mix(front, back, mid), halfSize, radius) <= 0.0) { hi = mid; } else { lo = mid; }
            }
            hit = hi;
            break;
        }
        previous = s;
    }
    if (hit < 0.0) { return float4(0); }

    const float t = mix(t0, t1, hit);
    const float3 point = origin + direction * t;
    const float e = 0.25;
    const float2 gradient = float2(
        roundedRectDistance(point.xy + float2(e, 0), halfSize, radius) - roundedRectDistance(point.xy - float2(e, 0), halfSize, radius),
        roundedRectDistance(point.xy + float2(0, e), halfSize, radius) - roundedRectDistance(point.xy - float2(0, e), halfSize, radius));
    const float3 normal = float3(normalize(gradient + 1e-6), 0.0);

    const float3 light = float3(u[lightX], u[lightY], u[lightZ]);
    const float3 view = normalize(origin - point);
    const float diffuse = max(dot(normal, light), 0.0);
    const float specular = pow(max(dot(normal, normalize(light + view)), 0.0), 48.0);

    const float y = point.y + halfSize.y;
    const bool isBand = y < u[headerBottom] || y > u[footerTop];
    const bool dark = u[darkTheme] > 0.5;
    const float3 base = isBand ? float3(0.80, 0.44, 0.16)
                      : (dark ? float3(0.33, 0.33, 0.35) : float3(0.80, 0.81, 0.83));

    const float along = clamp(-point.z / depth, 0.0, 1.0);
    const float3 bare = dark ? float3(0.70, 0.70, 0.73) : float3(0.95, 0.95, 0.97);
    const float chamfer = 1.0 - smoothstep(0.10, 0.40, along);
    const float3 metal = mix(base, bare, mix(0.35, 0.75, chamfer));
    float3 color = metal * (0.50 + 0.50 * diffuse) + float3(specular * (0.40 + 0.35 * chamfer));
    color *= mix(1.0, 0.78, along);
    return float4(clamp(color, 0.0, 1.0), 1.0);
}

fragment float4 profileCardEdgeFragment(EdgeVertexOut in [[stage_in]],
                                        constant float *u [[buffer(0)]]) {
    const float2 p = in.position.xy / u[pixelScale];
    const float o = 0.25 / u[pixelScale];
    float4 sum = edgeSample(p + float2(-o, -o), u)
               + edgeSample(p + float2( o, -o), u)
               + edgeSample(p + float2(-o,  o), u)
               + edgeSample(p + float2( o,  o), u);
    return sum * 0.25 * u[alphaScale];
}
