#include <metal_stdlib>
using namespace metal;

// MARK: - Uniform & Parameter Structs

struct BrushStampParams {
    float2 centerInTile;     // Local coordinates within 256x256 tile
    float radiusPx;
    float rotationRad;
    float4 color;            // Linear RGBA (non-premultiplied RGB, alpha in .a)
    float flow;
    float hardness;
    float grainScale;
    float grainDepth;
    uint isEraser;           // 1 = erase alpha, 0 = paint
    uint alphaLock;          // 1 = preserve destination alpha
    uint shapeKind;          // 0 = round/soft, 1 = textured/grainy, 2 = chisel/flat
    float smudgeStrength;    // >0 when using smudge tool
    float2 smudgeDelta;      // Stroke travel vector in pixels for directional smear
    float wetDilution;       // 0..1 Wet Mix dilution
    float wetCharge;         // 0..1 Wet Mix colour load
};

struct LayerCompositeParams {
    float opacity;
    uint blendMode;          // 0..17 matching LayerBlendMode.shaderIndex
    uint isClipped;          // 1 = clip alpha to destination (base layer) alpha
};

struct ViewportUniforms {
    float4x4 mvpMatrix;
    float4 backgroundColor;
    uint isTransparent;
    float2 canvasSize;
};

struct LiquifyParams {
    float2 center;           // Local pixel coordinates in texture
    float2 delta;            // Drag delta for Push/Edge
    float radius;
    float strength;          // 0..1
    uint mode;               // 0=Push, 1=TwirlCW, 2=TwirlCCW, 3=Pinch, 4=Expand, 5=Crystals, 6=Edge, 7=Reconstruct
    float seed;
};

struct QuadVertexIn {
    float2 position [[attribute(0)]];
    float2 texCoord [[attribute(1)]];
};

struct QuadVertexOut {
    float4 position [[position]];
    float2 texCoord;
};

// MARK: - Procedural Noise & Shape/Grain Helpers

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float computeShapeAlpha(float2 local, float radius, float hardness, uint shapeKind) {
    float distNorm;
    if (shapeKind == 2) {
        float2 scaled = float2(local.x / radius, local.y / max(0.5, radius * 0.38));
        distNorm = length(scaled);
    } else {
        distNorm = length(local) / radius;
    }
    if (distNorm >= 1.0) return 0.0;
    float edgeStart = clamp(hardness, 0.0, 0.99);
    return 1.0 - smoothstep(edgeStart, 1.0, distNorm);
}

// MARK: - Brush Stamp & Wet Mix Compute Kernel

kernel void brushStampCompute(
    texture2d<float, access::read_write> tileTex [[texture(0)]],
    constant BrushStampParams& params [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= tileTex.get_width() || gid.y >= tileTex.get_height()) {
        return;
    }

    float2 pos = float2(gid) + 0.5;
    float2 delta = pos - params.centerInTile;

    float c = cos(-params.rotationRad);
    float s = sin(-params.rotationRad);
    float2 local = float2(delta.x * c - delta.y * s, delta.x * s + delta.y * c);

    float radius = max(0.5, params.radiusPx);
    float shapeAlpha = computeShapeAlpha(local, radius, params.hardness, params.shapeKind);
    if (shapeAlpha <= 0.0) {
        return;
    }

    if (params.grainDepth > 0.001) {
        float2 grainUV = pos / max(1.0, params.grainScale * 8.0);
        float grain = valueNoise(grainUV) * 0.65 + valueNoise(grainUV * 2.7) * 0.35;
        float modulated = clamp(mix(1.0, grain * 1.35, params.grainDepth), 0.0, 1.0);
        shapeAlpha *= modulated;
    }

    float dabAlpha = clamp(shapeAlpha * params.flow * params.color.a, 0.0, 1.0);
    if (dabAlpha <= 0.0005) {
        return;
    }

    float4 dst = tileTex.read(gid);

    if (params.isEraser == 1) {
        float keep = 1.0 - dabAlpha;
        tileTex.write(dst * keep, gid);
        return;
    }

    if (params.alphaLock == 1 && dst.a <= 0.0001) {
        return;
    }

    // Wet Mix dilution blends paint colour with underlying canvas pigment
    float3 paintRGB = params.color.rgb;
    if (params.wetDilution > 0.001 && dst.a > 0.01) {
        float3 dstUnpremul = dst.rgb / dst.a;
        paintRGB = mix(paintRGB, dstUnpremul, params.wetDilution * (1.0 - params.wetCharge * 0.6));
    }

    float3 srcPremul = paintRGB * dabAlpha;
    float outA = dabAlpha + dst.a * (1.0 - dabAlpha);
    float3 outRGB = srcPremul + dst.rgb * (1.0 - dabAlpha);

    if (params.alphaLock == 1) {
        float origA = dst.a;
        float3 unpremul = outA > 0.0001 ? (outRGB / outA) : float3(0.0);
        tileTex.write(float4(unpremul * origA, origA), gid);
    } else {
        tileTex.write(float4(outRGB, outA), gid);
    }
}

// MARK: - Directional Smudge Compute Kernel

kernel void smudgeStampCompute(
    texture2d<float, access::read> srcTex [[texture(0)]],
    texture2d<float, access::write> dstTex [[texture(1)]],
    constant BrushStampParams& params [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = srcTex.get_width();
    uint h = srcTex.get_height();
    if (gid.x >= w || gid.y >= h) {
        return;
    }

    float4 cur = srcTex.read(gid);
    float2 pos = float2(gid) + 0.5;
    float2 delta = pos - params.centerInTile;

    float c = cos(-params.rotationRad);
    float s = sin(-params.rotationRad);
    float2 local = float2(delta.x * c - delta.y * s, delta.x * s + delta.y * c);

    float radius = max(0.5, params.radiusPx);
    float shapeAlpha = computeShapeAlpha(local, radius, params.hardness, params.shapeKind);
    if (shapeAlpha <= 0.001) {
        dstTex.write(cur, gid);
        return;
    }

    if (params.grainDepth > 0.001) {
        float2 grainUV = pos / max(1.0, params.grainScale * 8.0);
        float grain = valueNoise(grainUV);
        shapeAlpha *= clamp(mix(1.0, grain * 1.25, params.grainDepth), 0.0, 1.0);
    }

    // Pull pigment from trailing stroke direction
    float2 pullOffset = clamp(params.smudgeDelta, float2(-16.0), float2(16.0));
    int2 sampleCoord = clamp(int2(round(float2(gid) - pullOffset)), int2(0), int2(int(w) - 1, int(h) - 1));
    float4 dragged = srcTex.read(uint2(sampleCoord));

    float blendFactor = clamp(shapeAlpha * params.smudgeStrength, 0.0, 0.96);
    float4 result = mix(cur, dragged, blendFactor);

    if (params.alphaLock == 1) {
        float origA = cur.a;
        float3 unpremul = result.a > 0.0001 ? (result.rgb / result.a) : float3(0.0);
        dstTex.write(float4(unpremul * origA, origA), gid);
    } else {
        dstTex.write(result, gid);
    }
}

// MARK: - GPU Liquify Displacement Kernel

kernel void liquifyCompute(
    texture2d<float, access::read> srcTex [[texture(0)]],
    texture2d<float, access::read> origTex [[texture(1)]],
    texture2d<float, access::write> dstTex [[texture(2)]],
    constant LiquifyParams& params [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = srcTex.get_width();
    uint h = srcTex.get_height();
    if (gid.x >= w || gid.y >= h) return;

    float2 pos = float2(gid) + 0.5;
    float2 offset = pos - params.center;
    float dist = length(offset);

    if (dist >= params.radius || params.radius <= 0.5) {
        dstTex.write(srcTex.read(gid), gid);
        return;
    }

    float falloff = pow(1.0 - (dist / params.radius), 1.6) * params.strength;

    if (params.mode == 7) {
        // Reconstruct: blend back toward original pre-liquify texture
        float4 cur = srcTex.read(gid);
        float4 orig = origTex.read(gid);
        dstTex.write(mix(cur, orig, clamp(falloff, 0.0, 1.0)), gid);
        return;
    }

    float2 samplePos = pos;
    if (params.mode == 0) {
        // Push
        samplePos = pos - params.delta * falloff;
    } else if (params.mode == 1 || params.mode == 2) {
        // Twirl CW / CCW
        float dir = (params.mode == 1) ? 1.0 : -1.0;
        float angle = dir * falloff * 0.45;
        float cs = cos(angle);
        float sn = sin(angle);
        float2 rot = float2(offset.x * cs - offset.y * sn, offset.x * sn + offset.y * cs);
        samplePos = params.center + rot;
    } else if (params.mode == 3) {
        // Pinch
        samplePos = params.center + offset * (1.0 + falloff * 0.35);
    } else if (params.mode == 4) {
        // Expand
        samplePos = params.center + offset * max(0.25, 1.0 - falloff * 0.35);
    } else if (params.mode == 5) {
        // Crystals
        float n1 = hash21(floor(pos * 0.2) + params.seed) - 0.5;
        float n2 = hash21(floor(pos * 0.2) + params.seed + 19.3) - 0.5;
        samplePos = pos + float2(n1, n2) * params.radius * 0.18 * falloff;
    } else if (params.mode == 6) {
        // Edge (push perpendicular to drag)
        float2 perp = float2(-params.delta.y, params.delta.x);
        float side = dot(offset, perp) >= 0.0 ? 1.0 : -1.0;
        samplePos = pos - perp * side * falloff * 0.6;
    }

    // Bilinear fetch
    float2 clamped = clamp(samplePos - 0.5, float2(0.0), float2(float(w - 1), float(h - 1)));
    uint2 p0 = uint2(floor(clamped));
    uint2 p1 = min(p0 + uint2(1, 1), uint2(w - 1, h - 1));
    float2 f = fract(clamped);

    float4 c00 = srcTex.read(p0);
    float4 c10 = srcTex.read(uint2(p1.x, p0.y));
    float4 c01 = srcTex.read(uint2(p0.x, p1.y));
    float4 c11 = srcTex.read(p1);
    float4 finalColor = mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y);
    dstTex.write(finalColor, gid);
}

// MARK: - 18 Blend Mode Helpers

float3 rgbToHSL(float3 c) {
    float maxC = max(c.r, max(c.g, c.b));
    float minC = min(c.r, min(c.g, c.b));
    float l = (maxC + minC) * 0.5;
    float d = maxC - minC;
    if (d < 1e-5) return float3(0.0, 0.0, l);
    float s = l > 0.5 ? d / (2.0 - maxC - minC) : d / (maxC + minC);
    float h = 0.0;
    if (maxC == c.r) h = (c.g - c.b) / d + (c.g < c.b ? 6.0 : 0.0);
    else if (maxC == c.g) h = (c.b - c.r) / d + 2.0;
    else h = (c.r - c.g) / d + 4.0;
    return float3(h / 6.0, s, l);
}

float hueToRGB(float p, float q, float t) {
    if (t < 0.0) t += 1.0;
    if (t > 1.0) t -= 1.0;
    if (t < 1.0 / 6.0) return p + (q - p) * 6.0 * t;
    if (t < 0.5) return q;
    if (t < 2.0 / 3.0) return p + (q - p) * (2.0 / 3.0 - t) * 6.0;
    return p;
}

float3 hslToRGB(float3 hsl) {
    if (hsl.y < 1e-5) return float3(hsl.z);
    float q = hsl.z < 0.5 ? hsl.z * (1.0 + hsl.y) : hsl.z + hsl.y - hsl.z * hsl.y;
    float p = 2.0 * hsl.z - q;
    return float3(
        hueToRGB(p, q, hsl.x + 1.0 / 3.0),
        hueToRGB(p, q, hsl.x),
        hueToRGB(p, q, hsl.x - 1.0 / 3.0)
    );
}

float3 applyBlendMode(float3 b, float3 s, uint mode) {
    switch (mode) {
        case 0:  return s;
        case 1:  return b * s;
        case 2:  return min(b, s);
        case 3:  return select(1.0 - min(1.0, (1.0 - b) / max(s, 1e-4)), float3(0.0), s <= 1e-4);
        case 4:  return max(b + s - 1.0, 0.0);
        case 5:  return max(b, s);
        case 6:  return 1.0 - (1.0 - b) * (1.0 - s);
        case 7:  return select(min(1.0, b / max(1.0 - s, 1e-4)), float3(1.0), s >= 0.9999);
        case 8:  return min(b + s, 1.0);
        case 9:  {
            float3 lo = 2.0 * b * s;
            float3 hi = 1.0 - 2.0 * (1.0 - b) * (1.0 - s);
            return mix(lo, hi, step(0.5, b));
        }
        case 10: {
            float3 lo = b - (1.0 - 2.0 * s) * b * (1.0 - b);
            float3 hi = b + (2.0 * s - 1.0) * (sqrt(max(b, 0.0)) - b);
            return mix(lo, hi, step(0.5, s));
        }
        case 11: {
            float3 lo = 2.0 * b * s;
            float3 hi = 1.0 - 2.0 * (1.0 - b) * (1.0 - s);
            return mix(lo, hi, step(0.5, s));
        }
        case 12: return abs(b - s);
        case 13: return b + s - 2.0 * b * s;
        case 14: {
            float3 bh = rgbToHSL(b);
            float3 sh = rgbToHSL(s);
            return hslToRGB(float3(sh.x, bh.y, bh.z));
        }
        case 15: {
            float3 bh = rgbToHSL(b);
            float3 sh = rgbToHSL(s);
            return hslToRGB(float3(bh.x, sh.y, bh.z));
        }
        case 16: {
            float3 bh = rgbToHSL(b);
            float3 sh = rgbToHSL(s);
            return hslToRGB(float3(sh.x, sh.y, bh.z));
        }
        case 17: {
            float3 bh = rgbToHSL(b);
            float3 sh = rgbToHSL(s);
            return hslToRGB(float3(bh.x, bh.y, sh.z));
        }
        default: return s;
    }
}

kernel void blendLayerTileCompute(
    texture2d<float, access::read_write> compositeTex [[texture(0)]],
    texture2d<float, access::read> layerTex [[texture(1)]],
    constant LayerCompositeParams& params [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= compositeTex.get_width() || gid.y >= compositeTex.get_height()) {
        return;
    }

    float4 src = layerTex.read(gid);
    float srcA = src.a * params.opacity;
    if (srcA <= 0.0001) {
        return;
    }

    float4 dst = compositeTex.read(gid);
    if (params.isClipped == 1) {
        srcA *= dst.a;
        if (srcA <= 0.0001) return;
    }

    float3 srcRGB = src.a > 0.0001 ? (src.rgb / src.a) : float3(0.0);
    float3 dstRGB = dst.a > 0.0001 ? (dst.rgb / dst.a) : float3(0.0);

    float3 blended = applyBlendMode(dstRGB, srcRGB, params.blendMode);
    float3 finalRGB = mix(srcRGB, blended, dst.a);

    float outA = srcA + dst.a * (1.0 - srcA);
    float3 outPremul = finalRGB * srcA + dst.rgb * (1.0 - srcA);

    compositeTex.write(float4(outPremul, outA), gid);
}

// MARK: - Viewport Quad Presentation Shaders

vertex QuadVertexOut canvasQuadVertex(
    QuadVertexIn in [[stage_in]],
    constant ViewportUniforms& uniforms [[buffer(1)]]
) {
    QuadVertexOut out;
    out.position = uniforms.mvpMatrix * float4(in.position, 0.0, 1.0);
    out.texCoord = in.texCoord;
    return out;
}

fragment float4 canvasQuadFragment(
    QuadVertexOut in [[stage_in]],
    texture2d<float> tileTex [[texture(0)]],
    constant ViewportUniforms& uniforms [[buffer(1)]],
    sampler texSampler [[sampler(0)]]
) {
    float4 layerSample = tileTex.sample(texSampler, in.texCoord);

    float4 backdrop;
    if (uniforms.isTransparent == 1) {
        float2 px = in.texCoord * uniforms.canvasSize;
        int cx = int(floor(px.x / 16.0));
        int cy = int(floor(px.y / 16.0));
        float checker = ((cx + cy) & 1) == 0 ? 0.24 : 0.30;
        backdrop = float4(checker, checker, checker, 1.0);
    } else {
        backdrop = float4(uniforms.backgroundColor.rgb, 1.0);
    }

    float3 outRGB = layerSample.rgb + backdrop.rgb * (1.0 - layerSample.a);
    return float4(outRGB, 1.0);
}
