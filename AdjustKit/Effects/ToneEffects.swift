//
//  ToneEffects.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//
//  Light sheet (Push-pull, Brilliance, Clean up) and Color sheet (Skin tone, Tint, HDR).
//  Prequel drives these with 512² LUT PNGs; AdjustKit evaluates fitted versions of those
//  grades directly in Metal (one pass, no cube to build) unless a custom LUT is supplied.
//

import CoreImage

enum ToneEffects {
    // MARK: Light

    /// Push-pull (adj-Push-pull), OBSERVED. x > 0 "Push" (bright, airy), x < 0 "Pull" (flat,
    /// lifted blacks), mixed by |x|.
    static func pushPull(_ img: CIImage, _ x: CGFloat, luts: AdjustLUTSet) -> CIImage {
        if let lut = luts[x > 0 ? .push : .pull] { return lut.apply(to: img).mix(over: img, abs(x)) }
        return Kernels.pushPull(img, x)
    }

    /// Brilliance (adj-Brilliance), OBSERVED. A tone mask (0 below ~0.25, 1 above ~0.56,
    /// disc-blurred 5·m) picks the mids and highlights.
    /// + : 1·m unsharp inside the mask, then a shadow-lifting, more saturated grade.
    /// − : 1·m disc blur inside the mask, then a shadow-deepening grade.
    static func brilliance(_ img: CIImage, _ x: CGFloat, _ s: RenderScale, luts: AdjustLUTSet) -> CIImage {
        let mask = Kernels.toneWindow(img, lo0: 0.25, lo1: 0.56).discBlur(5 * s.m)
        let detail = x < 0 ? img.discBlur(1 * s.m) : img.unsharp(radius: 1 * s.m, intensity: 1)
        if let lut = luts[x > 0 ? .brilliancePlus : .brillianceMinus] {
            return lut.apply(to: detail.blended(with: img, mask: mask)).mix(over: img, abs(x))
        }
        return Kernels.brilliance(detail: detail, original: img, mask: mask, x)
    }

    /// Clean up (adj-Cleanup), OBSERVED: one grade mixed by x. Neutralises colour casts in
    /// bright areas (light skin, yellow light, sky); darker colours are left alone.
    static func cleanup(_ img: CIImage, _ x: CGFloat, luts: AdjustLUTSet) -> CIImage {
        if let lut = luts[.cleanup] { return lut.apply(to: img).mix(over: img, x) }
        return Kernels.cleanup(img, x)
    }

    // MARK: Color

    /// Skin tone (adj-Skintone), OBSERVED. x > 0 tanner and richer, x < 0 paler and pinker,
    /// applied at |x|. Only skin-like hues change. Test your own grades on all skin tones.
    static func skinTone(_ img: CIImage, _ x: CGFloat, luts: AdjustLUTSet) -> CIImage {
        if let lut = luts[x > 0 ? .skinToneUp : .skinToneDown] { return lut.apply(to: img).mix(over: img, abs(x)) }
        return Kernels.skinTone(img, x)
    }

    /// Tint (adj-Tint), OBSERVED. x ≥ 0 magenta, x < 0 green: a midtone-weighted shift.
    static func tint(_ img: CIImage, _ x: CGFloat, luts: AdjustLUTSet) -> CIImage {
        if let lut = luts[x >= 0 ? .tintMagenta : .tintGreen] { return lut.apply(to: img).mix(over: img, abs(x)) }
        return Kernels.tint(img, x)
    }

    /// HDR (adj-HDR), OBSERVED: a vivid global grade (saturated, cool shadows), not tone mapping.
    static func hdr(_ img: CIImage, _ x: CGFloat, luts: AdjustLUTSet) -> CIImage {
        if let lut = luts[.hdr] { return lut.apply(to: img).mix(over: img, x) }
        return Kernels.hdr(img, x)
    }
}
