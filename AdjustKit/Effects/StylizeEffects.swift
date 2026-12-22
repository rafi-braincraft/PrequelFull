//
//  StylizeEffects.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//
//  Stylize sheet: Dust, Vintage, Pixelation.
//

import CoreImage

enum StylizeEffects {
    /// Dust (adj-Dust), OBSERVED structure, REBUILT noise. x > 0 white specks, x < 0 black
    /// specks; more |x| means more specks. Prequel uses an After Effects-style Fractal Noise
    /// seeded by the date; here two layers of thresholded random cells.
    /// Cell size scales with `m`, so the specks land in the same places at any resolution.
    static func dust(_ img: CIImage, _ x: CGFloat, _ s: RenderScale, seed: Int) -> CIImage {
        let e = img.extent
        let shift = CGAffineTransform(translationX: CGFloat((seed &* 7919) % 2048),
                                      y: CGFloat((seed &* 104_729) % 2048))
        func specks(cell: CGFloat, density: CGFloat) -> CIImage {
            // Nearest sampling keeps one random value per cell, so `density` ≈ fraction of cells lit.
            let noise = CIFilter(name: "CIRandomGenerator")?.outputImage ?? CIImage(color: .black)
            let cells = noise.transformed(by: shift).samplingNearest()
                .transformed(by: CGAffineTransform(scaleX: cell, y: cell)).cropped(to: e)
            return Kernels.speck(cells, threshold: 1 - density)
        }
        let a = abs(x)
        let mask = specks(cell: 10 * s.m, density: 0.004 + 0.012 * a)
            .f("CIMaximumCompositing", [kCIInputBackgroundImageKey: specks(cell: 4 * s.m, density: 0.002 + 0.008 * a)])
            .discBlur(1 * s.m)
        let color = CIImage(color: x > 0 ? .white : .black).cropped(to: e)
        return color.masked(by: mask).opacity(0.7).over(img).cropped(to: e)
    }

    /// Vintage (adj-Vintage), OBSERVED: soft focus + halation.
    /// 1) blur 2·x·m, re-sharpen (unsharp x, 5·x·m), keep the lighter of the two;
    /// 2) highlights above 0.75 at 80 %·x, blurred 30·x·m, screened on twice.
    static func vintage(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        let e = img.extent
        let blurred = img.gaussian(2 * x * s.m)
        let resharpened = blurred.unsharp(radius: 5 * x * s.m, intensity: x)
        let soft = blurred.f("CILightenBlendMode", [kCIInputBackgroundImageKey: resharpened]).cropped(to: e)
        let highlights = img.masked(by: Kernels.lumaThreshold(img, 0.75)).opacity(0.8 * x)
        let halation = highlights.f("CIGaussianBlur", [kCIInputRadiusKey: 30 * x * s.m]).cropped(to: e)
        return halation.screen(over: halation.screen(over: soft)).cropped(to: e)
    }

    /// Pixelation: port of the OBSERVED `pixellate` Metal kernel (each block copies its
    /// top-left pixel). The slider mapping, up to 60·m px blocks, is DESIGN.
    static func pixelation(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        let size = max(2, (x * 60 * s.m).rounded())
        return Kernels.blockPixellate(img, size: size)
    }
}
