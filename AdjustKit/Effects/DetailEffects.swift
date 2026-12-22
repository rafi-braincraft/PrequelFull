//
//  DetailEffects.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//
//  Details sheet: Unsharp, Clarity, Midtone details.
//

import CoreImage

enum DetailEffects {
    /// Unsharp (adj-Ultrasharp, parameter SSVAR_adj_tt_unsharp), OBSERVED.
    /// Two unsharp masks, wide then fine, on an ease-out curve, blended at a fixed 30 %.
    static func unsharp(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        let ease = 1 - pow(1 - x, 2)
        let wide = img.unsharp(radius: (0.4 + 0.4 * x) * 20 * s.m, intensity: ease * 6)
        let fine = wide.unsharp(radius: 0.8 * s.m, intensity: ease * 2.5)
        return fine.mix(over: img, 0.3)
    }

    /// Clarity (adj-Clarity), REBUILT: Prequel's ACIFilterClarity is private. A wide-radius
    /// local contrast boost limited to the midtones, so highlights and shadows don't halo.
    static func clarity(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        let local = img.unsharp(radius: 40 * s.m, intensity: 0.7 * x)
        return local.blended(with: img, mask: Kernels.toneWindow(img, lo0: 0.08, lo1: 0.35, hi0: 0.7, hi1: 0.95))
    }

    /// Midtone details (adj-MidtoneDetails), OBSERVED. x −1…1, inside a midtone mask
    /// (≈ mask_1.png on the grey axis):
    /// − : disc blur |x|·10·m, blended at 60 %.  + : 15·m unsharp, blended at 80 %.
    static func midtoneDetails(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        let mask = Kernels.toneWindow(img, lo0: 0.23, lo1: 0.44, hi0: 0.67, hi1: 0.86)
        let branch: CIImage
        if x < 0 {
            let soft = img.discBlur(abs(x) * 10 * s.m)
            branch = soft.blended(with: img, mask: mask).mix(over: img, 0.6)
        } else {
            // getIntensity(): 0.05 − 0.02·reverseHalf, reverseHalf = |1 − 2x| for x ≥ 0.5
            let reverseHalf: CGFloat = x >= 0.5 ? abs(1 - 2 * x) : 0
            let detail = img.unsharp(radius: 15 * s.m, intensity: (0.05 - 0.02 * reverseHalf) * 40)
            branch = detail.blended(with: img, mask: mask).mix(over: img, 0.8)
        }
        return branch.mix(over: img, abs(x))
    }
}
