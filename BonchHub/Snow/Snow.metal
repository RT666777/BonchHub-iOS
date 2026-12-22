#include <metal_stdlib>
using namespace metal;

struct SnowScreen {
    float2 size;
    float isDark;
    float pad;
};

struct SnowFlakeOut {
    float4 position [[position]];
    float2 uv;
    float alpha [[flat]];
    float soft [[flat]];
    float crystal [[flat]];
    float2 look [[flat]];
    float cool [[flat]];
};

static constant float snowTau = 6.28318530718;

static inline float4 snowClip(float2 point, float2 size) {
    return float4(point.x / size.x * 2.0 - 1.0, 1.0 - point.y / size.y * 2.0, 0.0, 1.0);
}

vertex SnowFlakeOut snowFlakeVertex(uint vertexID [[vertex_id]],
                                    uint instanceID [[instance_id]],
                                    const device float *flakes [[buffer(0)]],
                                    constant SnowScreen &screen [[buffer(1)]]) {
    const device float *f = flakes + instanceID * 12u;
    float2 corner = float2(float(vertexID & 1u), float(vertexID >> 1u)) * 2.0 - 1.0;
    float2 point = float2(f[0], f[1]) + corner.x * float2(f[2], f[3]) + corner.y * float2(f[4], f[5]);

    SnowFlakeOut out;
    out.position = snowClip(point, screen.size);
    out.uv = corner;
    out.alpha = f[6];
    out.soft = f[7];
    out.crystal = f[8];
    out.look = float2(f[9], f[10]);
    out.cool = f[11];
    return out;
}

static inline float snowSegment(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    return length(pa - ba * saturate(dot(pa, ba) / dot(ba, ba)));
}

static inline float snowCrystal(float2 p, float2 look) {
    float sector = snowTau / 6.0;
    float a = atan2(p.y, p.x);
    a = abs(a - sector * floor(a / sector + 0.5));
    float r = length(p);
    float2 q = r * float2(cos(a), sin(a));
    float2 side = float2(0.5, 0.8660254);

    float inner = mix(0.26, 0.42, look.x);
    float outer = mix(0.54, 0.68, look.y);
    float d = snowSegment(q, float2(0.0), float2(0.92, 0.0));
    d = min(d, snowSegment(q, float2(inner, 0.0), float2(inner, 0.0) + side * mix(0.16, 0.34, look.y)));
    d = min(d, snowSegment(q, float2(outer, 0.0), float2(outer, 0.0) + side * mix(0.12, 0.26, look.x)));
    if (look.x > 0.5) {
        d = min(d, snowSegment(q, float2(0.8, 0.0), float2(0.8, 0.0) + side * 0.11));
    }

    float pixel = max(fwidth(p.x), fwidth(p.y));
    float width = max(mix(0.075, 0.04, r), pixel * 0.6);
    float line = 1.0 - smoothstep(width - pixel * 0.6, width + pixel * 0.6, d);

    float plate = 0.0;
    if (look.y > 0.5) {
        float hex = q.x * 0.8660254 + q.y * 0.5;
        plate = 0.55 * (1.0 - smoothstep(0.2 - pixel, 0.2 + pixel, hex));
    }
    float glow = 0.13 * (1.0 - smoothstep(0.0, 1.0, r));
    return max(max(line, plate), glow);
}

fragment float4 snowFlakeFragment(SnowFlakeOut in [[stage_in]],
                                  constant SnowScreen &screen [[buffer(1)]]) {
    float r = length(in.uv);
    float shape;
    float glint = 0.0;
    if (in.crystal > 0.5) {
        shape = snowCrystal(in.uv, in.look);
        glint = in.soft;
        shape = max(shape, glint * 0.5 * (1.0 - smoothstep(0.0, 1.0, r)));
    } else {
        float angle = atan2(in.uv.y, in.uv.x);
        float bump = 0.1 * sin(3.0 * angle + in.look.x * snowTau) + 0.06 * sin(5.0 * angle + in.look.y * snowTau);
        float edge = r / (0.86 + bump * (1.0 - in.soft * 0.6));
        shape = 1.0 - smoothstep(1.0 - in.soft, 1.0, edge);
    }

    float3 white = mix(float3(1.0), float3(0.88, 0.93, 1.0), saturate(in.uv.y * 0.5 + 0.5));
    float3 cool = float3(0.60, 0.71, 0.88);
    float3 color = mix(mix(white, cool, in.cool), float3(1.0), glint * (1.0 - in.cool));
    float alpha = saturate(shape * in.alpha * mix(1.0, 0.85, in.cool));
    return float4(color * alpha, alpha);
}

struct SnowGroundOut {
    float4 position [[position]];
    float depth;
    float total;
};

vertex SnowGroundOut snowGroundVertex(uint vertexID [[vertex_id]],
                                      const device float *points [[buffer(0)]],
                                      constant SnowScreen &screen [[buffer(1)]]) {
    const device float *p = points + vertexID * 4u;
    SnowGroundOut out;
    out.position = snowClip(float2(p[0], p[1]), screen.size);
    out.depth = p[2];
    out.total = p[3];
    return out;
}

fragment float4 snowGroundFragment(SnowGroundOut in [[stage_in]],
                                   constant SnowScreen &screen [[buffer(1)]]) {
    float dark = screen.isDark;
    float surface = smoothstep(0.0, 1.6, in.depth);
    float fade = 1.0 - smoothstep(0.15, 1.0, in.depth / in.total);
    float3 crest = mix(float3(1.0), float3(0.86, 0.91, 1.0), dark);
    float3 body = mix(float3(0.985, 0.99, 1.0), float3(0.42, 0.52, 0.72), dark);
    float3 color = mix(crest, body, smoothstep(1.0, 11.0, in.depth));
    float alpha = surface * fade * mix(1.0, 0.62, dark);
    return float4(color * alpha, alpha);
}
