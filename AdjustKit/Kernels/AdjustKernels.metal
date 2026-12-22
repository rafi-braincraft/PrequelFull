//
//  AdjustKernels.metal
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//
//  Every custom Core Image kernel used by AdjustKit, written as Metal
//  [[stitchable]] functions (iOS 17 / macOS 14 / visionOS 1). The target links
//  them with `-framework CoreImage` (build setting MTLLINKER_FLAGS), which is all
//  stitchable CI kernels need: no -fcikernel build rules.
//
//  Colour conventions: Core Image hands kernels linear, premultiplied RGBA in its
//  working space. Grades that reproduce Prequel's LUTs are defined on sRGB-encoded
//  values (that is what a PNG LUT indexes), so they encode, grade and decode in place.
//

#include <metal_stdlib>
#include <CoreImage/CoreImage.h>

using namespace metal;

namespace adj {

constant float3 kLuma = float3(0.2126, 0.7152, 0.0722);

inline float luma(float3 c) { return dot(c, kLuma); }

/// Linear → sRGB transfer, sign-preserving so extended-range values survive.
inline float3 toSRGB(float3 c) {
    float3 a = abs(c);
    float3 encoded = select(1.055 * pow(a, float3(1.0 / 2.4)) - 0.055, a * 12.92, a <= 0.0031308);
    return sign(c) * encoded;
}

/// sRGB → linear transfer.
inline float3 toLinear(float3 c) {
    float3 a = abs(c);
    float3 decoded = select(pow((a + 0.055) / 1.055, float3(2.4)), a / 12.92, a <= 0.04045);
    return sign(c) * decoded;
}

inline float3 saturation(float3 c, float s) {
    float y = luma(c);
    return y + (c - y) * s;
}

/// RGB → (hue in degrees, saturation, value).
inline float3 rgbToHSV(float3 c) {
    float mx = max(c.r, max(c.g, c.b));
    float mn = min(c.r, min(c.g, c.b));
    float d = mx - mn;
    float h = 0.0;
    if (d > 0.0) {
        if (mx == c.r)      h = 60.0 * fmod((c.g - c.b) / d, 6.0);
        else if (mx == c.g) h = 60.0 * ((c.b - c.r) / d + 2.0);
        else                h = 60.0 * ((c.r - c.g) / d + 4.0);
    }
    if (h < 0.0) h += 360.0;
    return float3(h, mx > 0.0 ? d / mx : 0.0, mx);
}

inline float3 hsvToRGB(float h, float s, float v) {
    float c = v * s;
    float hp = fmod(fmod(h, 360.0) + 360.0, 360.0) / 60.0;
    float x = c * (1.0 - abs(fmod(hp, 2.0) - 1.0));
    float3 rgb;
    int sector = int(hp);
    if (sector == 0)      rgb = float3(c, x, 0.0);
    else if (sector == 1) rgb = float3(x, c, 0.0);
    else if (sector == 2) rgb = float3(0.0, c, x);
    else if (sector == 3) rgb = float3(0.0, x, c);
    else if (sector == 4) rgb = float3(x, 0.0, c);
    else                  rgb = float3(c, 0.0, x);
    return rgb + (v - c);
}

// MARK: - Tone curves measured on the neutral axis of Prequel's LUTs (input → output, 0…255)

constant float2 kPushR[7] = { {0, 12}, {57, 71}, {113, 174}, {128, 194}, {170, 218}, {227, 240}, {255, 246} };
constant float2 kPushG[7] = { {0, 12}, {57, 66}, {113, 165}, {128, 186}, {170, 214}, {227, 237}, {255, 245} };
constant float2 kPushB[7] = { {0, 12}, {57, 65}, {113, 164}, {128, 185}, {170, 213}, {227, 237}, {255, 245} };

constant float2 kPullR[6] = { {0, 10}, {57, 79}, {113, 128}, {170, 162}, {227, 200}, {255, 215} };
constant float2 kPullG[6] = { {0, 10}, {57, 80}, {113, 130}, {170, 164}, {227, 201}, {255, 216} };

constant float2 kBrilliancePlus[6]   = { {0, 0}, {57, 72}, {113, 144}, {170, 198}, {227, 239}, {255, 252} };
constant float2 kBrillianceMinusR[6] = { {0, 10}, {57, 26}, {113, 98}, {170, 180}, {227, 231}, {255, 248} };
constant float2 kBrillianceMinusG[6] = { {0, 12}, {57, 30}, {113, 98}, {170, 180}, {227, 230}, {255, 248} };

constant float2 kHDRR[6] = { {0, 0}, {57, 43}, {113, 96}, {170, 158}, {227, 244}, {255, 255} };
constant float2 kHDRG[6] = { {0, 0}, {57, 49}, {113, 104}, {170, 167}, {227, 247}, {255, 255} };
constant float2 kHDRB[6] = { {0, 0}, {57, 56}, {113, 113}, {170, 178}, {227, 251}, {255, 255} };

/// Piecewise-linear curve through `n` control points.
inline float curve(float v, constant float2 *p, int n) {
    float x = clamp(v, 0.0, 1.0) * 255.0;
    float y = p[n - 1].y;
    for (int i = 1; i < n; i++) {
        if (x <= p[i].x) {
            float t = (x - p[i - 1].x) / (p[i].x - p[i - 1].x);
            y = mix(p[i - 1].y, p[i].y, t);
            break;
        }
    }
    return y / 255.0;
}

inline float3 curves(float3 c, constant float2 *r, constant float2 *g, constant float2 *b, int n) {
    return float3(curve(c.r, r, n), curve(c.g, g, n), curve(c.b, b, n));
}

// MARK: - Grades (sRGB-encoded in, sRGB-encoded out, 0…1)

inline float3 gradePush(float3 c)  { return saturation(curves(c, kPushR, kPushG, kPushB, 7), 0.8); }
inline float3 gradePull(float3 c)  { return saturation(curves(c, kPullR, kPullG, kPullG, 6), 0.85); }
inline float3 gradeBrilliancePlus(float3 c) {
    return saturation(curves(c, kBrilliancePlus, kBrilliancePlus, kBrilliancePlus, 6), 1.55);
}
inline float3 gradeBrillianceMinus(float3 c) {
    return curves(c, kBrillianceMinusR, kBrillianceMinusG, kBrillianceMinusG, 6);
}
inline float3 gradeHDR(float3 c) { return saturation(curves(c, kHDRR, kHDRG, kHDRB, 6), 1.6); }

/// Clean up: keyed on luma. Bright coloured areas (luma ≳ 0.6) are pulled toward a neutral
/// light grey (~0.82) and lose ~65 % saturation; neutrals and darker colours are untouched.
inline float3 gradeCleanup(float3 c) {
    float3 hsv = rgbToHSV(c);
    float y = luma(c);
    float wSat = smoothstep(0.58, 0.72, y);
    float wVal = smoothstep(0.55, 0.65, y) * smoothstep(0.05, 0.3, hsv.y);
    float v = hsv.z + (min(hsv.z, 0.82) - hsv.z) * wVal;
    return hsvToRGB(hsv.x, hsv.y * (1.0 - 0.68 * wSat), v);
}

/// Skin tone: only skin-like hues (≈5°–55°) at skin-like saturation (≈0.15–0.6).
/// Strongest on light skin (≈½ on mid, ≈¼ on dark skin, as measured).
inline float3 gradeSkinTone(float3 c, bool up) {
    float3 hsv = rgbToHSV(c);
    float h = hsv.x, s = hsv.y, v = hsv.z;
    float w = smoothstep(2.0, 15.0, h) * (1.0 - smoothstep(40.0, 58.0, h))
            * smoothstep(0.12, 0.25, s) * (1.0 - smoothstep(0.6, 0.75, s))
            * (0.25 + 0.75 * smoothstep(0.65, 0.95, v));
    return up ? hsvToRGB(h - 2.0 * w, min(1.0, s * (1.0 + 0.485 * w)), v)
              : hsvToRGB(h - 9.0 * w, s * (1.0 - 0.45 * w), v * (1.0 - 0.04 * w));
}

/// Tint: a midtone-weighted RGB shift (magenta: +15 R, −5 G, +27 B at mid-grey).
inline float3 gradeTint(float3 c, bool magenta) {
    float3 k = magenta ? float3(0.06, -0.02, 0.105) : float3(-0.008, 0.095, -0.024);
    return c + k * 4.0 * c * (1.0 - c);
}

inline float3 encode(float3 linearRGB) { return clamp(toSRGB(linearRGB), 0.0, 1.0); }
inline float3 decode(float3 srgb) { return toLinear(clamp(srgb, 0.0, 1.0)); }

/// Core Image runs general and warp kernels over whole tiles, including pixels outside the
/// extent they were applied with, and drops crops that don't shrink that extent. Kernels that
/// sample neighbours therefore clip themselves to `rect` (x, y, width, height).
inline bool outside(float2 p, float4 rect) {
    return p.x < rect.x || p.y < rect.y || p.x >= rect.x + rect.z || p.y >= rect.y + rect.w;
}

/// Soft slab: 1 inside [near, far], smoothstep ramps outside. Port of `slabMask()` from
/// Prequel's `relightLight` Metal kernel.
inline float slab(float z, float near, float far, float nearSoft, float farSoft) {
    float a = clamp((z - near + nearSoft) / max(nearSoft, 1e-5), 0.0, 1.0);
    float b = clamp((z - far) / max(farSoft, 1e-5), 0.0, 1.0);
    return smoothstep(0.0, 1.0, a) * (1.0 - smoothstep(0.0, 1.0, b));
}

} // namespace adj

extern "C" {
namespace coreimage {

// MARK: - Grades (each mixes its own result over the input, so one pass per tool)

/// Push-pull. x > 0 Push (bright, airy, pastel), x < 0 Pull (flat, lifted blacks), mixed by |x|.
[[stitchable]] float4 adjPushPull(sample_t s, float x) {
    float3 c = adj::encode(s.rgb);
    float3 g = adj::decode(x > 0.0 ? adj::gradePush(c) : adj::gradePull(c));
    return float4(mix(s.rgb, g, abs(x)), s.a);
}

/// Brilliance finish: blend `detail` (sharpened for +, softened for −) into `original`
/// through the tone mask, grade it, then mix by |x|.
[[stitchable]] float4 adjBrilliance(sample_t detail, sample_t original, sample_t mask, float x) {
    float3 p = mix(original.rgb, detail.rgb, mask.r);
    float3 c = adj::encode(p);
    float3 g = adj::decode(x > 0.0 ? adj::gradeBrilliancePlus(c) : adj::gradeBrillianceMinus(c));
    return float4(mix(original.rgb, g, abs(x)), original.a);
}

[[stitchable]] float4 adjCleanup(sample_t s, float x) {
    float3 g = adj::decode(adj::gradeCleanup(adj::encode(s.rgb)));
    return float4(mix(s.rgb, g, x), s.a);
}

[[stitchable]] float4 adjSkinTone(sample_t s, float x) {
    float3 g = adj::decode(adj::gradeSkinTone(adj::encode(s.rgb), x > 0.0));
    return float4(mix(s.rgb, g, abs(x)), s.a);
}

[[stitchable]] float4 adjTint(sample_t s, float x) {
    float3 g = adj::decode(adj::gradeTint(adj::encode(s.rgb), x >= 0.0));
    return float4(mix(s.rgb, g, abs(x)), s.a);
}

[[stitchable]] float4 adjHDR(sample_t s, float x) {
    float3 g = adj::decode(adj::gradeHDR(adj::encode(s.rgb)));
    return float4(mix(s.rgb, g, x), s.a);
}

// MARK: - Masks and helpers

/// Tone window on sRGB luma: rises w.x→w.y, falls w.z→w.w (Prequel bakes these into LUT PNGs).
[[stitchable]] float4 adjToneWindow(sample_t s, float4 w) {
    float y = adj::luma(adj::encode(s.rgb));
    float m = smoothstep(w.x, w.y, y) * (1.0 - smoothstep(w.z, w.w, y));
    return float4(m, m, m, 1.0);
}

// MARK: Mist
//
// Prequel runs adj-Mist on sRGB-encoded values; these three kernels move the chain into that
// encoding and back. Samples are premultiplied, so colours are unpremultiplied first.

/// Linear → sRGB-encoded, keeping alpha.
[[stitchable]] float4 adjEncodeSRGB(sample_t s) {
    float a = max(s.a, 1e-5);
    return float4(adj::toSRGB(s.rgb / a) * s.a, s.a);
}

/// The haze colour where the (encoded) Rec.709 luma is above `t`, black elsewhere. Prequel's
/// AFPCIThresholdFilter → CIColorInvert → CIScreenBlendMode(haze) → CIMinimumCompositing
/// reduces to exactly this, because the threshold is either 0 or 1.
[[stitchable]] float4 adjHazeMask(sample_t s, float3 haze, float t) {
    float3 c = s.rgb / max(s.a, 1e-5);
    return float4(adj::luma(c) > t ? haze : float3(0.0), 1.0);
}

/// `soft` (encoded, premultiplied) over the photo at opacity `amount`, decoded back to linear.
[[stitchable]] float4 adjMistBlend(sample_t photo, sample_t soft, float amount) {
    float a = max(photo.a, 1e-5);
    float3 base = adj::toSRGB(photo.rgb / a);
    float3 c = soft.rgb * amount + base * (1.0 - amount * soft.a);
    return float4(adj::toLinear(c) * photo.a, photo.a);
}

/// White where sRGB luma ≥ t (AFPCIThresholdFilter stand-in).
[[stitchable]] float4 adjLumaThreshold(sample_t s, float t) {
    float m = step(t, adj::luma(adj::encode(s.rgb)));
    return float4(m, m, m, 1.0);
}

/// Elliptical radial mask over `ext`: black centre → white edges, like adj-Blur's blurmask.jpg.
[[stitchable]] float4 adjRadialMask(float4 ext, float inner, float outer, destination dest) {
    float2 uv = (dest.coord() - ext.xy) / ext.zw * 2.0 - 1.0;
    float t = clamp((length(uv) - inner) / (outer - inner), 0.0, 1.0);
    float m = t * t;
    return float4(m, m, m, 1.0);
}

/// Soft centred ellipse: the subject-mask fallback when segmentation finds nothing.
[[stitchable]] float4 adjEllipseMask(float4 ext, destination dest) {
    float2 uv = (dest.coord() - ext.xy) / ext.zw;
    float2 d = (uv - float2(0.5, 0.46)) / float2(0.30, 0.40);
    float m = 1.0 - smoothstep(0.75, 1.05, length(d));
    return float4(m, m, m, 1.0);
}

/// Stand-in depth when the photo has none: the subject sits at 0.15, the rest of the
/// scene recedes from 0.35 at the bottom of the frame to 1.0 at the top.
[[stitchable]] float4 adjSyntheticDepth(sample_t subject, float4 ext, destination dest) {
    float v = clamp((dest.coord().y - ext.y) / ext.w, 0.0, 1.0);
    float scene = mix(0.35, 1.0, smoothstep(0.0, 1.0, v));
    float d = mix(scene, 0.15, clamp(subject.r, 0.0, 1.0));
    return float4(d, d, d, 1.0);
}

/// Bloom prefilter with a soft knee (ACIFilterBloom threshold / softThreshold).
[[stitchable]] float4 adjBloomPrefilter(sample_t s, float threshold, float knee) {
    float b = max(s.r, max(s.g, s.b));
    float soft = clamp(b - threshold + knee, 0.0, 2.0 * knee);
    soft = soft * soft / (4.0 * knee + 1e-5);
    float c = max(soft, b - threshold) / max(b, 1e-5);
    return float4(s.rgb * c, 1.0);
}

/// Dust specks: noise above `t` becomes white.
[[stitchable]] float4 adjSpeck(sample_t n, float t) {
    float m = smoothstep(t, t + 0.004, n.r);
    return float4(m, m, m, 1.0);
}

/// Glow: base + k · halo, keeping the base's alpha.
[[stitchable]] float4 adjAddHalo(sample_t base, sample_t halo, float k) {
    return float4(base.rgb + halo.rgb * k, base.a);
}

/// RGB split: red, green and blue taken from three shifted copies of the photo.
[[stitchable]] float4 adjRGBMerge(sample_t r, sample_t g, sample_t b, float4 rect, destination dest) {
    if (adj::outside(dest.coord(), rect)) return float4(0.0);
    return float4(r.r, g.g, b.b, g.a);
}

/// colour × (ambient + strength × light); the shape of Prequel's `sh_mixer_f`.
[[stitchable]] float4 adjApplyGain(sample_t c, sample_t l, float ambient, float strength) {
    return float4(c.rgb * (ambient + strength * l.r), c.a);
}

/// Point light at `lightPos` over a depth map (port of the point-light term in Prequel's
/// `relightLight`): pinhole reconstruction with a 60° field of view (1.1547 = 2·tan 30°),
/// wrap diffuse, 1 / (1 + d²/r²) falloff. `dep` holds scene distance.
[[stitchable]] float4 adjPointLight(sample_t dep, float4 ext, float aspect, float3 lightPos,
                                    float lightRadius, float lightRange, destination dest) {
    float2 uv = (dest.coord() - ext.xy) / ext.zw;
    float z = dep.r > 1e-6 ? dep.r : 10.0;
    float3 P = float3((uv.x - 0.5) * 1.1547 * z, (uv.y - 0.5) * 1.1547 * z / aspect, -z);
    float3 L = lightPos - P;
    float dist = max(length(L), 1e-4);
    float wrap = clamp(lightRadius / dist, 0.0, 1.0);
    float ndl = clamp((L.z / dist + wrap) / (1.0 + wrap), 0.0, 1.0);
    float att = 1.0 / (1.0 + dist * dist / (lightRange * lightRange));
    float v = att * ndl;
    return float4(v, v, v, 1.0);
}

/// Refocus blur mask: reads the depth under the focus point (5 taps), keeps a soft slab of
/// `range` around it sharp and returns how much blur each pixel gets (1 = full).
/// Sampling in the kernel means no GPU→CPU read-back when the focus point moves.
[[stitchable]] float4 adjRefocusMask(sampler depth, float2 focus, float tap, float range, float soft,
                                     float4 rect, destination dest) {
    if (adj::outside(dest.coord(), rect)) return float4(0.0);
    float fd = depth.sample(depth.transform(focus)).r
             + depth.sample(depth.transform(focus + float2(tap, 0.0))).r
             + depth.sample(depth.transform(focus - float2(tap, 0.0))).r
             + depth.sample(depth.transform(focus + float2(0.0, tap))).r
             + depth.sample(depth.transform(focus - float2(0.0, tap))).r;
    fd *= 0.2;
    float z = depth.sample(depth.coord()).r;
    float half_range = max(range * 0.5, 0.005);
    float sharp = adj::slab(z, fd - half_range, fd + half_range, soft, soft);
    float m = 1.0 - sharp;
    return float4(m, m, m, 1.0);
}

// MARK: - Sampling kernels

/// Spin blur around `center`: `count` samples spread evenly over ±maxAngle.
/// The rotation is stepped incrementally, so each sample costs one multiply-add, not a sin/cos.
[[stitchable]] float4 adjSpinBlur(sampler src, float2 center, float maxAngle, float count, float4 rect,
                                  destination dest) {
    if (adj::outside(dest.coord(), rect)) return float4(0.0);
    int n = clamp(int(count), 1, 96);
    float2 p = dest.coord() - center;
    if (n == 1) return src.sample(src.transform(dest.coord()));
    float step = 2.0 * maxAngle / float(n - 1);
    float2 r = float2(cos(-maxAngle), sin(-maxAngle));
    float2 dr = float2(cos(step), sin(step));
    float4 acc = float4(0.0);
    for (int i = 0; i < n; i++) {
        float2 q = float2(p.x * r.x - p.y * r.y, p.x * r.y + p.y * r.x) + center;
        acc += src.sample(src.transform(q));
        r = float2(r.x * dr.x - r.y * dr.y, r.x * dr.y + r.y * dr.x);
    }
    return acc / float(n);
}

/// Transverse chromatic aberration: red magnified and blue shrunk around `center`, each
/// smeared over `count` steps, so colour fringes grow toward the corners.
[[stitchable]] float4 adjTransverseCA(sampler src, float2 center, float spread, float count, float4 rect,
                                      destination dest) {
    if (adj::outside(dest.coord(), rect)) return float4(0.0);
    int n = clamp(int(count), 2, 64);
    float2 dc = dest.coord();
    float2 d = dc - center;
    float r = 0.0, b = 0.0;
    for (int i = 0; i < n; i++) {
        float t = float(i) / float(n - 1);
        r += src.sample(src.transform(center + d * (1.0 + spread * t))).r;
        b += src.sample(src.transform(center + d * (1.0 - spread * t))).b;
    }
    float4 g = src.sample(src.transform(dc));
    return float4(r / float(n), g.g, b / float(n), g.a);
}

/// Port of Prequel's `pixellate` kernel: every pixel copies the top-left texel of its block.
[[stitchable]] float4 adjBlockPixellate(sampler src, float2 origin, float size, float4 rect, destination dest) {
    if (adj::outside(dest.coord(), rect)) return float4(0.0);
    float2 p = dest.coord() - origin;
    float2 cell = floor(p / size) * size + origin + 0.5;
    return src.sample(src.transform(cell));
}

// MARK: - Warps

/// Radial (Brown) lens distortion that never samples outside the frame.
/// k > 0 barrel / fisheye (centre magnified, corners fixed), k < 0 pincushion.
/// Outside `rect` it points far beyond the (finite) input, which samples as transparent.
[[stitchable]] float2 adjLensWarp(float2 center, float radius, float k, float4 rect, destination dest) {
    if (adj::outside(dest.coord(), rect)) return float2(-1.0e7);
    float2 d = (dest.coord() - center) / radius;
    float f = (1.0 + k * dot(d, d)) / (1.0 + max(k, 0.0));
    return center + d * f * radius;
}

} // namespace coreimage
} // extern "C"
