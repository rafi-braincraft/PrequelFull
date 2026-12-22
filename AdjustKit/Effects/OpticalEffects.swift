//
//  OpticalEffects.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//
//  Optical sheet: RGB, Aberration, Fisheye.
//

import CoreImage

enum OpticalEffects {
    /// RGB split (adj-Rgb), OBSERVED parameters (radius 10·(w/720)·x, angle 0), REBUILT
    /// AFPCIChromaticAberration: red shifted +r and blue −r along `angle`.
    static func rgbSplit(_ img: CIImage, _ x: CGFloat, _ s: RenderScale, angle: CGFloat = 0) -> CIImage {
        let r = 10 * s.w720 * x
        let source = img.edgePadded(r + 2)
        let dx = r * cos(angle), dy = r * sin(angle)
        return Kernels.rgbMerge(red: source.transformed(by: CGAffineTransform(translationX: dx, y: dy)),
                                green: source,
                                blue: source.transformed(by: CGAffineTransform(translationX: -dx, y: -dy)),
                                extent: img.extent)
    }

    /// Aberration (adj-Aberration), OBSERVED parameters (blur 10·(w/720)·x px, 20 samples,
    /// centre 0.5/0.5), REBUILT AFPCITransverseChromaticAberrationEx: radial colour fringes
    /// that grow toward the corners.
    static func aberration(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        let reach = 10 * s.w720 * x                          // px of fringe at the corners
        let spread = reach / s.halfDiagonal
        return Kernels.transverseCA(img, center: s.center, spread: spread, samples: 20, reach: reach)
    }

    /// Fisheye (adj-Fisheye), REBUILT ACIFilterOpticalCompensation(intensity x), x −1…1:
    /// x > 0 barrel (fisheye bulge), x < 0 pincushion. `strength` is a tuning choice.
    static let fisheyeStrength: CGFloat = 0.45

    static func fisheye(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        Kernels.lensWarp(img, center: s.center, radius: s.halfDiagonal, k: x * fisheyeStrength)
    }
}
