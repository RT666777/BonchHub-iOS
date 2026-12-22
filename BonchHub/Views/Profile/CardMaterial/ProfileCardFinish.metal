#include "ProfileCardShaderCommon.h"

enum U : int {
    sizeX, sizeY, scale, strength, dark,
    header, footer, corner,
    photoX, photoY, photoW, photoH, photoR,
    highlightGain, filmGain, brushGain, grainGain, rimGain, shadeGain, foilGain, reliefGain, wearGain,
    hasMask, maskX, maskY, maskW, maskH,
    eyeX, eyeY, eyeZ, upX, upY, upZ, dirX, dirY, vivid, seed,
    maskMix, hasPrevious, previousX, previousY, previousW, previousH,
    hasStickers, previousHasStickers,
    drapeHeight,
    hasStickerMaterial, previousHasStickerMaterial, glossGain, hologramGain,
    stickerSettleX, stickerSettleY, stickerSettleRadius, stickerSettleLight,
    lamps
};

constant int LAMP_COUNT [[function_constant(0)]];
constant int LAMP_STRIDE [[function_constant(1)]];

struct VertexOut {
    float4 position [[position]];
};

vertex VertexOut profileCardFinishVertex(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    VertexOut out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1));
    float d = hash21(i + float2(1, 1));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float2 hash22(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

struct Scratch {
    float cover;
    float angle;
};

struct Scratches {
    Scratch first;
    Scratch second;
};

static Scratches scratchesAt(float2 p, float sd, float pixel) {
    const float cellSize = 26.0;
    const float2 c = floor(p / cellSize);
    const float main = hash22(float2(sd * 137.0, 4.2)).x * 3.14159;
    const float2 seedCell = floor(hash22(float2(sd * 251.0, 9.4)) * 97.0);
    Scratches out;
    out.first.cover = 0.0;
    out.first.angle = 0.0;
    out.second = out.first;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            const float2 cell = c + float2(i, j);
            for (int k = 0; k < 2; k++) {
                const float2 key = cell + seedCell + float2(k * 41, k * 17);
                const float2 h1 = hash22(key);
                if (h1.x > 0.17) { continue; }
                const float2 h2 = hash22(key + 71.3);
                const float2 h3 = hash22(key + 19.7);
                const float2 center = (cell + h2) * cellSize;
                const float angle = h1.y < 0.65 ? main + (h3.x - 0.5) * 0.7 : h3.x * 3.14159;
                const float2 along = float2(cos(angle), sin(angle));
                const float2 across = float2(-along.y, along.x);
                const float reach = mix(2.5, 15.0, h3.y * h3.y);
                const float2 v = p - center;
                const float t = dot(v, along);
                const float n = dot(v, across);
                const float d = length(float2(t - clamp(t, -reach, reach), n));
                const float width = mix(0.18, 0.42, h2.x);
                const float s = max(width, pixel);
                const float line = exp(-d * d / (2.0 * s * s)) * min(1.0, width / s);
                const float taper = smoothstep(0.0, 0.4, 1.0 - abs(t) / reach);
                const float depth = mix(0.35, 1.0, h2.y);
                const float cover = line * taper * depth;
                if (cover > out.first.cover) {
                    out.second = out.first;
                    out.first.cover = cover;
                    out.first.angle = angle;
                } else if (cover > out.second.cover) {
                    out.second.cover = cover;
                    out.second.angle = angle;
                }
            }
        }
    }
    return out;
}

static float scratchGlint(Scratch scratch, float2 lightDir) {
    const float2 across = float2(-sin(scratch.angle), cos(scratch.angle));
    return scratch.cover * pow(abs(dot(across, lightDir)), 4.0);
}

struct Zones {
    float edge;
    bool isPhoto;
    bool isBand;
};

static Zones zonesAt(float2 p, constant float *u) {
    const float2 size = float2(u[sizeX], u[sizeY]);
    const float2 photoOrigin = float2(u[photoX], u[photoY]);
    const float2 photoSize = float2(u[photoW], u[photoH]);
    Zones z;
    z.edge = roundedRectDistance(p - size * 0.5, size * 0.5, u[U::corner]);
    z.isPhoto = roundedRectDistance(p - photoOrigin - photoSize * 0.5, photoSize * 0.5, u[photoR]) < 0.0;
    z.isBand = p.y < u[header] || p.y > size.y - u[footer];
    return z;
}

static float2 seedShiftFor(float sd) {
    return float2(hash21(float2(sd * 97.0, 1.3)), hash21(float2(sd * 89.0, 7.9))) * 37.0;
}

static float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

struct Reflection {
    float spec;
    float slope;
    float sky;
};

static Reflection environmentAt(float3 r, float stretch, float sharp, constant float *u) {
    float keep = 1.0;
    float slope = 0.0;
    const float squeeze = 1.0 / (stretch * stretch);
    for (int i = 0; i < LAMP_COUNT; i++) {
        const int b = U::lamps + i * LAMP_STRIDE;
        const float3 e = r - float3(u[b], u[b + 1], u[b + 2]);
        const float s = u[b + 3] / sharp;
        const float x = (e.x * e.x + e.z * e.z + e.y * e.y * squeeze) / (2.0 * s * s);
        const float power = u[b + 4];
        keep *= 1.0 - exp(-x) * power;
        slope = max(slope, x * exp(1.0 - x) * power);
    }
    Reflection out;
    out.spec = 1.0 - keep;
    out.slope = slope;
    const float3 up = float3(u[upX], u[upY], u[upZ]);
    out.sky = 0.5 + 0.5 * tanh(dot(r, up) / 0.2);
    return out;
}

static Reflection environmentAt(float3 r, float stretch, constant float *u) {
    return environmentAt(r, stretch, 1.0, u);
}

static float3 filmTint(float phase) {
    float t = 0.5 - 0.5 * cos(phase * 6.2831853);
    const float3 blue   = float3(0.70, 0.82, 1.00);
    const float3 lilac  = float3(0.83, 0.75, 1.00);
    const float3 pink   = float3(1.00, 0.77, 0.87);
    const float3 gold   = float3(1.00, 0.88, 0.64);
    float s = t * 3.0;
    float3 c = s < 1.0 ? mix(blue, lilac, smoothstep(0.0, 1.0, s))
             : s < 2.0 ? mix(lilac, pink, smoothstep(0.0, 1.0, s - 1.0))
             : mix(pink, gold, smoothstep(0.0, 1.0, s - 2.0));
    float3 tint = c - luma(c);
    return tint / max(1e-3, max(max(abs(tint.r), abs(tint.g)), abs(tint.b)));
}

static float3 foilSpectrum(float t) {
    const float3 stops[6] = {
        float3(0.62, 0.42, 1.00),
        float3(0.30, 0.58, 1.00),
        float3(0.25, 0.92, 0.92),
        float3(0.50, 0.96, 0.45),
        float3(1.00, 0.84, 0.36),
        float3(1.00, 0.50, 0.68),
    };
    float x = fract(t) * 6.0;
    int i = int(floor(x));
    float f = smoothstep(0.0, 1.0, x - float(i));
    return mix(stops[i % 6], stops[(i + 1) % 6], f);
}

static float3 tintKeepingLuma(float3 spectrum, float target) {
    float3 c = min(spectrum * (target / max(luma(spectrum), 1e-3)), 1.0);
    const float deficit = target - luma(c);
    if (deficit > 0.0) {
        c = mix(c, float3(1.0), clamp(deficit / max(1.0 - luma(c), 1e-3), 0.0, 1.0));
    }
    return c;
}

struct Diffraction {
    float3 spectrum;
    float strength;
};

static Diffraction foilDiffraction(float2 cell, float3 r, float turn, float hue, float2 uv, constant float *u) {
    float3 spectrumSum = float3(0);
    float energy = 0.0;
    float weightSum = 0.0;
    float baseHue = 0.0;
    for (int k = 0; k < 3; k++) {
        const float fk = float(k);
        const float theta = 0.35 + turn + fk * 1.0472;
        const float3 g = float3(cos(theta), -sin(theta), 0.0);
        const float3 gp = float3(sin(theta), cos(theta), 0.0);
        const float w = pow(valueNoise(cell + fk * 7.31), 6.0) + 1e-4;
        float3 colorK = float3(0);
        float energyK = 0.0;
        for (int i = 0; i < LAMP_COUNT; i++) {
            const int b = U::lamps + i * LAMP_STRIDE;
            const float3 e = r - float3(u[b], u[b + 1], u[b + 2]);
            const float t = (abs(dot(e, g)) - 0.09) / 0.16;
            const float fan = smoothstep(-0.15, 0.1, t) * (1.0 - smoothstep(0.9, 1.15, t));
            const float across = dot(e, gp);
            const float width = u[b + 3] * 0.8 + 0.02;
            const float c = fan * exp(-across * across / (2.0 * width * width)) * u[b + 4];
            colorK += foilSpectrum(clamp(t, 0.0, 1.0) * 0.83 + hue * 0.1) * c;
            energyK += c;
        }
        spectrumSum += colorK * w;
        energy += energyK * w;
        weightSum += w;
        baseHue += (dot(r, g) * 2.5 + fk * 0.37) * w;
    }
    Diffraction out;
    out.strength = clamp(energy / weightSum, 0.0, 1.0);
    baseHue = baseHue / weightSum + dot(uv, float2(0.9, 0.35)) * 0.5 + hue;
    const float3 fanColor = spectrumSum / max(energy, 1e-4);
    out.spectrum = mix(foilSpectrum(baseHue), fanColor, clamp(energy / weightSum * 4.0, 0.0, 1.0));
    return out;
}

struct Element {
    float coverage;
    float3 color;
    float foil;
    float bevel;
    float shadow;
};

static Element elementAt(texture2d<float> colors, texture2d<float> relief, sampler smp, float2 uv) {
    const float4 c = colors.sample(smp, uv);
    const float4 r = relief.sample(smp, uv);
    Element e;
    e.coverage = r.a;
    e.color = c.rgb / max(c.a, 1e-3);
    e.foil = r.r / max(r.a, 1e-3);
    e.bevel = r.g;
    e.shadow = r.b;
    return e;
}

static float3 printedInk(float3 c) {
    const float L = luma(c);
    c = mix(float3(L), c, 0.93);
    return c * 0.955 + 0.022;
}

static float4 overBase(float3 base, float3 target) {
    const float3 darkening = (base - target) / max(base, float3(0.02));
    const float alpha = clamp(max3(darkening.r, darkening.g, darkening.b), 0.0, 1.0);
    const float3 color = max(target - base * (1.0 - alpha), 0.0);
    return float4(color, alpha);
}

static float3 withRim(float3 target, float rimLight, float rimShade, bool dark) {
    const float rimWhite = dark ? 0.32 : 0.55;
    target = mix(target, float3(1.0), clamp(rimLight * rimWhite, 0.0, 1.0));
    target *= 1.0 - rimShade * 0.12;
    return clamp(target, 0.0, 1.0);
}

struct Statics {
    float texture;
    float mottle;
    float scuff;
    float edgeWear;
    Scratches scratches;
};

static Statics staticsAt(float2 px, constant float *u) {
    const float scale = u[U::scale];
    const float2 p = px / scale;
    const float2 size = float2(u[sizeX], u[sizeY]);
    const Zones zones = zonesAt(p, u);
    const bool brushed = !zones.isBand && !zones.isPhoto;
    const float sd = u[U::seed];
    const float2 ps = p + seedShiftFor(sd);

    Statics s;
    if (brushed) {
        const float fiber = valueNoise(float2(ps.x / 60.0, ps.y * 3.0)) * 0.55
                          + valueNoise(float2(ps.x / 14.0, ps.y * 5.5)) * 0.30
                          + valueNoise(float2(ps.x / 4.0, ps.y * 9.0)) * 0.15;
        s.texture = fiber * 2.0 - 1.0;
    } else {
        const float satin = valueNoise(ps * 1.4) * 0.6 + valueNoise(ps * 3.1) * 0.4;
        s.texture = satin * 2.0 - 1.0;
    }

    s.mottle = (valueNoise(ps / 38.0 + 5.1) * 0.65 + valueNoise(ps / 11.0 + 2.3) * 0.35) * 2.0 - 1.0;
    const float scuffNoise = valueNoise(ps / 64.0 + 13.7) * 0.6 + valueNoise(ps / 21.0 + 7.9) * 0.4;
    s.scuff = smoothstep(0.58, 0.78, scuffNoise);
    const float nearCorner = smoothstep(44.0, 10.0, length(abs(p - size * 0.5) - size * 0.5));
    const float edgeBand = smoothstep(-3.2, -0.6, zones.edge);
    const float speckNoise = valueNoise(ps * 0.9 + 11.0) * 0.6 + valueNoise(ps * 2.4 + 3.3) * 0.4;
    s.edgeWear = smoothstep(0.55, 0.78, speckNoise) * edgeBand * (0.35 + 0.65 * nearCorner);
    s.scratches = scratchesAt(p, sd, 1.0 / scale);
    return s;
}

struct StaticsOut {
    float4 surface [[color(0)]];
    float4 wear [[color(1)]];
};

fragment StaticsOut profileCardFinishStaticsFragment(VertexOut in [[stage_in]],
                                                     constant float *u [[buffer(0)]]) {
    const Statics s = staticsAt(in.position.xy, u);
    StaticsOut out;
    out.surface = float4(s.texture, s.mottle, s.scratches.first.cover, fract(s.scratches.first.angle / M_PI_F));
    out.wear = float4(s.scuff, s.edgeWear, s.scratches.second.cover, fract(s.scratches.second.angle / M_PI_F));
    return out;
}

static Statics readStatics(float2 px, texture2d<float> surface, texture2d<float> wear) {
    const uint2 pixel = uint2(px);
    const float4 a = surface.read(pixel);
    const float4 b = wear.read(pixel);
    Statics s;
    s.texture = a.r;
    s.mottle = a.g;
    s.scratches.first.cover = a.b;
    s.scratches.first.angle = a.a * M_PI_F;
    s.scuff = b.r;
    s.edgeWear = b.g;
    s.scratches.second.cover = b.b;
    s.scratches.second.angle = b.a * M_PI_F;
    return s;
}

static float4 finishAt(float2 px,
                       const Statics st,
                       constant float *u,
                       texture2d<float> maskColor,
                       texture2d<float> maskRelief,
                       texture2d<float> stickerColor,
                       texture2d<float> stickerRelief,
                       texture2d<float> stickerMaterial,
                       const bool hasMask,
                       const bool hasStickers,
                       const bool hasStickerMaterial,
                       const float4 maskRect) {
    constexpr sampler smp(filter::linear, address::clamp_to_zero);
    const float2 size = float2(u[sizeX], u[sizeY]);
    const float scale = u[U::scale];
    const float2 p = px / scale;
    const bool dark = u[U::dark] > 0.5;
    const float strength = u[U::strength];

    const float corner = u[U::corner];
    const Zones zones = zonesAt(p, u);
    const float edge = zones.edge;
    const float coverage = clamp(0.5 - edge * scale, 0.0, 1.0);
    if (coverage <= 0.0 || strength <= 0.0) { return float4(0); }

    const bool isPhoto = zones.isPhoto;
    const bool isBand = zones.isBand;
    const float2 uv = p / size;
    const float vivid = u[U::vivid];

    const float sd = u[U::seed];
    const float2 seedShift = seedShiftFor(sd);
    const float seedTurn = (hash21(float2(sd * 71.0, 3.1)) - 0.5) * 0.5;
    const float seedScale = 0.88 + 0.24 * hash21(float2(sd * 53.0, 5.7));
    const float seedHue = hash21(float2(sd * 61.0, 9.2)) * 0.3;

    Element el;
    el.coverage = 0.0; el.color = float3(0); el.foil = 0; el.bevel = 0; el.shadow = 0;
    float2 slope = float2(0);
    float castShadow = 0.0;
    float2 dir = float2(u[dirX], u[dirY]);
    if (hasMask) {
        const float2 origin = maskRect.xy;
        const float2 inv = 1.0 / maskRect.zw;
        const float2 m = (p + origin) * inv;
        el = elementAt(maskColor, maskRelief, smp, m);
        const float e = 0.5;
        const float hl = maskRelief.sample(smp, (p + origin + float2(-e, 0)) * inv).g;
        const float hr = maskRelief.sample(smp, (p + origin + float2( e, 0)) * inv).g;
        const float ht = maskRelief.sample(smp, (p + origin + float2(0, -e)) * inv).g;
        const float hb = maskRelief.sample(smp, (p + origin + float2(0,  e)) * inv).g;
        const float reliefHeight = 1.1 * u[reliefGain];
        slope = -float2(hr - hl, hb - ht) / (2.0 * e) * reliefHeight;
        const float2 toLight = dir * 1.1;
        const float above = maskRelief.sample(smp, (p + origin + toLight) * inv).b;
        castShadow = clamp(above - el.shadow * 0.6, 0.0, 1.0) * u[reliefGain];
    }
    const float3 normal = normalize(float3(slope, 1.0));

    float paper = 0.0;
    float paperShadow = 0.0;
    float4 paperSample = float4(0);
    if (hasMask && hasStickers) {
        const float2 origin = maskRect.xy;
        const float2 inv = 1.0 / maskRect.zw;
        const float2 m = (p + origin) * inv;
        paperSample = stickerColor.sample(smp, m);
        const float4 paperRelief = stickerRelief.sample(smp, m);
        paper = paperRelief.a;
        const float above = stickerRelief.sample(smp, (p + origin + dir * 0.7) * inv).b;
        paperShadow = clamp(above - paperRelief.b * 0.7, 0.0, 1.0) * 0.20 * strength * (dark ? 1.3 : 1.0);
    }
    const bool underSheet = paper > 0.998;

    const float3 P = float3(p.x - size.x * 0.5, size.y * 0.5 - p.y, 0.0);
    const float3 eye = float3(u[eyeX], u[eyeY], u[eyeZ]);
    const float3 view = normalize(P - eye);
    const float3 mirror = normalize(float3(slope.x * 0.6, -slope.y * 0.6, 1.0));
    const float3 r = reflect(view, mirror);
    const bool brushed = !isBand && !isPhoto;
    const Reflection ref = environmentAt(r, brushed ? 1.7 : (isBand ? 1.2 : 1.0), u);

    const float fall = ref.sky;

    const float grain = hash21(floor(px) + floor(seedShift)) * 2.0 - 1.0;
    const float texture = st.texture;
    const float textureDepth = (brushed ? 0.32 : 0.20) * u[brushGain];

    const float wearGainU = u[wearGain] * strength;
    const float mottle = st.mottle;
    const float scuff = st.scuff * wearGainU;
    const float edgeWear = st.edgeWear * wearGainU;
    const float2 scratchLight = normalize(dir + 1e-4);
    const float scratchCover = underSheet ? 0.0 : st.scratches.first.cover * wearGainU;
    const float scratchCatch = underSheet ? 0.0
        : max(scratchGlint(st.scratches.first, scratchLight), scratchGlint(st.scratches.second, scratchLight)) * wearGainU;

    const float polish = 1.0 - 0.7 * scuff;
    const float spec = clamp(strength * ref.spec * (1.0 + 0.10 * mottle * wearGainU + 0.10 * scuff), 0.0, 1.0)
                     * (1.0 + textureDepth * texture * polish);
    const float slopeLight = clamp(strength * ref.slope, 0.0, 1.0);
    const float scratchFlash = scratchCatch * strength * (0.3 + 0.7 * clamp(strength * ref.spec * 1.6, 0.0, 1.0));

    const float cosView = dot(-view, mirror);
    const float phase = 0.15 + 8.0 * (1.0 - cosView) + 0.10 * (uv.x * 0.6 + uv.y * 0.4);
    const float3 tint = filmTint(phase);

    const float2 eps = float2(0.5, 0.0);
    const float2 grad = float2(
        roundedRectDistance(p + eps.xy - size * 0.5, size * 0.5, corner) - roundedRectDistance(p - eps.xy - size * 0.5, size * 0.5, corner),
        roundedRectDistance(p + eps.yx - size * 0.5, size * 0.5, corner) - roundedRectDistance(p - eps.yx - size * 0.5, size * 0.5, corner));
    const float2 outward = normalize(grad + 1e-5);
    const float rim = smoothstep(-1.4, -0.2, edge) * clamp(-edge * scale + 0.5, 0.0, 1.0);
    const float facing = dot(outward, dir);
    float rimSpec = 0.0;
    if (rim > 0.0) {
        const float3 bevelNormal = normalize(float3(outward.x, -outward.y, 0.0) * 0.75 + float3(0.0, 0.0, 0.66));
        rimSpec = environmentAt(reflect(view, bevelNormal), 1.0, u).spec;
    }
    const float rimLight = rim * (max(facing, 0.0) * 0.35 + rimSpec * 0.9 + spec * 0.25) * u[rimGain] * strength;
    const float rimShade = rim * max(-facing, 0.0) * u[rimGain] * strength;

    float4 sheetOut = float4(0);
    if (paper > 0.002) {
        const float3 printed = paperSample.rgb / max(paperSample.a, 1e-3);

        const float2 sheetOrigin = p + maskRect.xy;
        const float2 sheetInv = 1.0 / maskRect.zw;

        float3 laminate = float3(0);
        if (hasStickerMaterial) {
            laminate = clamp(stickerMaterial.sample(smp, sheetOrigin * sheetInv).rgb / max(paper, 1e-3), 0.0, 1.0);
        }

        float drapeAmount = 1.0;
        if (laminate.b > 0.0) {
            const float reach = u[stickerSettleRadius];
            const float distance = length(p - float2(u[stickerSettleX], u[stickerSettleY]));
            const float wave = 1.0 - smoothstep(reach - 10.0, reach, distance);
            drapeAmount = mix(1.0, wave, laminate.b);
        }

        const float2 heights = float2(u[drapeHeight] * drapeAmount, 0.35) * u[reliefGain];
        const float e = 0.5;
        const float hl = dot(stickerRelief.sample(smp, (sheetOrigin + float2(-e, 0)) * sheetInv).rg, heights);
        const float hr = dot(stickerRelief.sample(smp, (sheetOrigin + float2( e, 0)) * sheetInv).rg, heights);
        const float ht = dot(stickerRelief.sample(smp, (sheetOrigin + float2(0, -e)) * sheetInv).rg, heights);
        const float hb = dot(stickerRelief.sample(smp, (sheetOrigin + float2(0,  e)) * sheetInv).rg, heights);
        const float2 paperSlope = -float2(hr - hl, hb - ht) / (2.0 * e);
        const float3 paperNormal = normalize(float3(paperSlope.x, -paperSlope.y, 1.0));

        float crease = 0.0;
        if (u[drapeHeight] > 0.0) {
            const float a = 1.2;
            const float center = stickerRelief.sample(smp, sheetOrigin * sheetInv).r;
            const float around = (stickerRelief.sample(smp, (sheetOrigin + float2(-a, 0)) * sheetInv).r
                                 + stickerRelief.sample(smp, (sheetOrigin + float2( a, 0)) * sheetInv).r
                                 + stickerRelief.sample(smp, (sheetOrigin + float2(0, -a)) * sheetInv).r
                                 + stickerRelief.sample(smp, (sheetOrigin + float2(0,  a)) * sheetInv).r) * 0.25;
            crease = clamp((around - center) * 3.0, 0.0, 1.0) * u[drapeHeight] * drapeAmount * u[reliefGain];
        }

        const float3 key = float3(u[U::lamps], u[U::lamps + 1], u[U::lamps + 2]);
        const float diffuse = max(dot(paperNormal, key), 0.0);
        float lightness = 1.0 + (diffuse - 0.932) * 1.25 + (fall - 0.5) * 0.035;
        lightness *= 1.0 - 0.08 * clamp(crease, 0.0, 1.0);
        lightness *= dark ? 0.90 : 1.0;

        const float tooth = valueNoise((p + seedShift) * 2.3) - 0.5;
        const float blotch = valueNoise((p + seedShift) / 5.5 + 17.3) - 0.5;
        const float fleck = hash21(floor(px) + float2(91.0, 37.0)) - 0.5;
        lightness *= 1.0 + (tooth * 0.022 + blotch * 0.018 + fleck * 0.010) * u[grainGain];

        if (brushed) {
            lightness *= 1.0 + texture * 0.010 * u[brushGain];
        }

        float3 sheet = printedInk(printed) * clamp(lightness, 0.80, 1.06);

        {
            const float gloss = laminate.r;
            const float holo = laminate.g;
            if (gloss + holo > 0.004) {
                const float2 q = (p + seedShift) / 19.0;
                const float2 wave = float2(valueNoise(q + 3.1), valueNoise(q + 8.7)) - 0.5;
                const float3 laminateNormal = normalize(paperNormal + float3(wave * 0.06, 0.0));
                const float3 rSheet = reflect(view, laminateNormal);

                const float Ls = luma(sheet);
                sheet = max(mix(float3(Ls), sheet, 1.0 + 0.14 * gloss) * (1.0 - 0.045 * gloss), 0.0);

                if (holo > 0.002) {
                    const Diffraction holoLight = foilDiffraction((p + seedShift) / (16.0 * seedScale) + 23.9, rSheet,
                                                                  seedTurn + 0.52, seedHue + 0.37, uv * 1.7, u);
                    const float L = luma(sheet);
                    const float onLight = mix(0.22, 1.0, smoothstep(0.45, 0.95, L));
                    const float amount = clamp((0.14 + 1.2 * holoLight.strength) * onLight, 0.0, 0.6)
                                       * holo * u[hologramGain] * strength;
                    const float3 rainbow = tintKeepingLuma(holoLight.spectrum, min(1.0, L * (1.0 + 0.10 * holoLight.strength)));
                    sheet = mix(sheet, rainbow, amount);
                }

                const Reflection gleam = environmentAt(rSheet, 1.0, 2.4, u);
                const float cosV = clamp(dot(-view, laminateNormal), 0.0, 1.0);
                const float fresnel = 0.04 + 0.96 * pow(1.0 - cosV, 5.0);
                const float sheen = clamp(gleam.spec * (1.0 + 4.0 * fresnel), 0.0, 1.0);
                sheet = mix(sheet, float3(1.0), sheen * 0.35 * gloss * u[glossGain] * strength);
                sheet *= 1.0 + (gleam.sky - 0.5) * 0.04 * gloss * strength;
            }
        }

        sheet = clamp(mix(printed, sheet, strength), 0.0, 1.0);
        sheet = withRim(sheet, rimLight, rimShade, dark);
        sheetOut = overBase(printed, sheet);
        if (laminate.b > 0.0) {
            sheetOut *= mix(1.0, u[stickerSettleLight], laminate.b);
        }
    }

    float3 base;
    float3 target;
    if (isPhoto) {
        const float add = 0.12 * 0.25 * clamp(strength * ref.spec, 0.0, 1.0) * u[highlightGain];
        const float4 photoOut = float4(float3(add), paperShadow);
        return mix(photoOut, sheetOut, paper) * coverage;
    } else if (isBand) {
        base = float3(239.0, 135.0, 51.0) / 255.0;
        const float shade = 0.10 * u[shadeGain] * (1.0 - fall * 0.55) * (1.0 - min(spec, 1.0)) * strength;
        target = base * (1.0 - shade);
        target += float3(1.0, 0.74, 0.48) * (dark ? 0.10 : 0.16) * spec * u[highlightGain];
        target += base * grain * 0.006 * u[grainGain] * strength;
        target += tint * 0.03 * slopeLight * u[filmGain];
        const float3 silver = float3(0.93, 0.91, 0.88);
        target = mix(target, silver, clamp(scratchCover * 0.10 + scratchFlash * 0.35 + edgeWear * 0.30, 0.0, 0.5));
    } else if (dark) {
        base = float3(0.15, 0.15, 0.16);
        target = base + float3(0.034, 0.036, 0.042) * fall * strength * u[shadeGain] * 2.0;
        target += float3(0.22, 0.226, 0.24) * spec * u[highlightGain];
        target += grain * 0.006 * u[grainGain] * strength;
        target += (tint - min3(tint.r, tint.g, tint.b)) * 0.5 * 0.03 * slopeLight * u[filmGain];
        target += float3(0.022) * scratchCover + float3(0.15, 0.155, 0.165) * scratchFlash;
        target += float3(0.006) * mottle * wearGainU + float3(0.05) * edgeWear;
    } else {
        base = float3(1.0);
        const float lit = min(spec, 1.0);
        const float shade = 0.10 * u[shadeGain] * 2.0 * (1.0 - 0.45 * fall) * (1.0 - lit) * strength;
        const float fibers = (1.0 - lit) * max(-texture, 0.0) * 0.025 * u[brushGain] * strength * smoothstep(0.02, 0.4, strength * ref.spec);
        const float3 film = tint * 0.03 * slopeLight * u[filmGain];
        const float3 filmShade = max3(film.r, film.g, film.b) - film;
        const float scratchShade = scratchCover * 0.05 * (1.0 - clamp(scratchFlash * 3.0, 0.0, 1.0))
                                 + max(-mottle, 0.0) * 0.008 * wearGainU + edgeWear * 0.025;
        target = base * (1.0 - min(float3(0.15), shade + fibers + filmShade + scratchShade + (grain * 0.5 + 0.5) * 0.006 * u[grainGain] * strength));
    }

    if (hasMask) {
        target *= 1.0 - castShadow * 0.15 * (1.0 - el.coverage) * strength * (dark ? 1.2 : 0.8);

        if (el.coverage * (1.0 - paper) > 0.002) {
            const float3 ink = el.color;
            const float L = luma(ink);
            const bool isText = el.foil < 0.4;

            const float3 key = normalize(float3(dir * 0.62, 0.78));
            const float bevelLight = (dot(normal, key) - key.z) * u[reliefGain] * strength;

            const float lit = clamp(strength * ref.spec, 0.0, 1.0);
            const float dim = isText ? 0.0 : (1.0 - lit) * 0.16 * strength * u[foilGain];
            float3 metal = ink * (1.0 - dim) * (1.0 + bevelLight * (L < 0.35 ? 1.4 : 0.55));
            metal += float3(L < 0.35 ? 0.40 : 0.22) * spec * u[highlightGain];
            const float edgeGlint = pow(clamp(bevelLight * 2.2, 0.0, 1.0), 2.0) * (0.25 + 0.75 * clamp(strength * ref.spec * 2.0, 0.0, 1.0));
            metal += float3(edgeGlint) * (isText ? 0.10 : 0.35) * strength;

            const Diffraction foilLight = foilDiffraction((p + seedShift) / (45.0 * seedScale), r,
                                                          seedTurn, seedHue, uv, u);
            const float diffraction = foilLight.strength;
            const float3 spectrum = foilLight.spectrum;
            const float grainFoil = 0.6 + 0.4 * valueNoise((p + seedShift) / 2.6 + 3.7);
            const float lobe = clamp((0.22 + 1.5 * diffraction) * grainFoil, 0.0, 1.0);
            const float amount = clamp(mix(0.35, 1.0, vivid) * el.foil * u[foilGain] * lobe * 0.85, 0.0, 0.65) * strength;
            const float foilLuma = L < 0.35 ? L + 0.08 + (isText ? 0.10 : 0.34) * lobe * vivid : max(0.6, L * 0.82);
            const float3 foil = tintKeepingLuma(spectrum, foilLuma);
            metal = mix(metal, foil, amount);

            if (isText) {
                const float Lm = luma(metal);
                const float Lc = clamp(Lm, L - 0.12, L + 0.12);
                metal *= Lc / max(Lm, 1e-3);
            }
            metal = clamp(metal, 0.0, 1.0);

            target = mix(target, metal, el.coverage);
        }
        base = mix(base, el.color, el.coverage);
    }

    target *= 1.0 - paperShadow;

    target = withRim(target, rimLight, rimShade, dark);
    return mix(overBase(base, target), sheetOut, paper) * coverage;
}

fragment float4 profileCardFinishFragment(VertexOut in [[stage_in]],
                                          constant float *u [[buffer(0)]],
                                          texture2d<float> maskColor [[texture(0)]],
                                          texture2d<float> maskRelief [[texture(1)]],
                                          texture2d<float> previousColor [[texture(2)]],
                                          texture2d<float> previousRelief [[texture(3)]],
                                          texture2d<float> stickerColor [[texture(4)]],
                                          texture2d<float> stickerRelief [[texture(5)]],
                                          texture2d<float> previousStickerColor [[texture(6)]],
                                          texture2d<float> previousStickerRelief [[texture(7)]],
                                          texture2d<float> stickerMaterial [[texture(8)]],
                                          texture2d<float> previousStickerMaterial [[texture(9)]],
                                          texture2d<float> staticsSurface [[texture(10)]],
                                          texture2d<float> staticsWear [[texture(11)]]) {
    const float2 px = in.position.xy;
    const bool hasMask = u[U::hasMask] > 0.5;
    const float4 rect = float4(u[maskX], u[maskY], u[maskW], u[maskH]);
    const Statics st = readStatics(px, staticsSurface, staticsWear);
    const float4 current = finishAt(px, st, u, maskColor, maskRelief, stickerColor, stickerRelief, stickerMaterial,
                                    hasMask, u[U::hasStickers] > 0.5, u[U::hasStickerMaterial] > 0.5, rect);
    const float mixAmount = clamp(u[U::maskMix], 0.0, 1.0);
    if (!hasMask || mixAmount >= 1.0) { return current; }
    const float4 previousRect = float4(u[previousX], u[previousY], u[previousW], u[previousH]);
    const float4 previous = finishAt(px, st, u, previousColor, previousRelief, previousStickerColor, previousStickerRelief,
                                     previousStickerMaterial, u[U::hasPrevious] > 0.5, u[U::previousHasStickers] > 0.5,
                                     u[U::previousHasStickerMaterial] > 0.5, previousRect);
    return mix(previous, current, mixAmount);
}
