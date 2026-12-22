//
//  BlurEffects.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//
//  Blur sheet: Mist, Gaussian, Vignette, Zoom, Radial, Directional.
//  `x` is the slider value (0…1), `s` the render scale of the current image.
//

import CoreImage

enum BlurEffects {
    /// Mist (adj-Mist), OBSERVED and checked against Prequel's own exports (mean error under
    /// 1.3/255 on a photo and a colour chart at full strength). A warm haze blooms out of the
    /// highlights. Three details matter: the chain runs on sRGB-encoded values, the highlight
    /// threshold is hard (Rec.709 luma > 0.6), and the blurs are not edge-extended, so the
    /// glow fades out toward the borders.
    static func mist(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        let e = img.extent
        let encoded = Kernels.encodeSRGB(img)
        let bloomImage = encoded.f("CIBloom", [kCIInputRadiusKey: 10 * s.w1080, kCIInputIntensityKey: 1])
            .cropped(to: e)
        // hazecolor.jpg is a flat colour: sRGB (216, 170, 127).
        let toneMask = Kernels.hazeMask(bloomImage, haze: CIVector(x: 216 / 255, y: 170 / 255, z: 127 / 255),
                                        threshold: 0.6)
        let maskGlow = toneMask.f("CIGaussianBlur", [kCIInputRadiusKey: 80 * s.m])
            .f("CIBloom", [kCIInputRadiusKey: 25 * s.m, kCIInputIntensityKey: 1.5])
            .cropped(to: e)
        let soft = maskGlow.screen(over: bloomImage)
        return Kernels.mistBlend(img, soft: soft, amount: 0.7 * x)
    }

    /// Gaussian blur (adj-GaussianBlur), OBSERVED: edge-extend, CIGaussianBlur(40·x·m), crop.
    static func gaussian(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        img.gaussian(40 * x * s.m)
    }

    /// Vignette blur (adj-Blur), OBSERVED: CIMaskedVariableBlur through a radial mask (sharp
    /// centre, blurred edges), radius 30·x·m.
    static func vignette(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        img.clampedToExtent()
            .f("CIMaskedVariableBlur", ["inputMask": Kernels.radialMask(img.extent).clampedToExtent(),
                                        kCIInputRadiusKey: 30 * x * s.m])
            .cropped(to: img.extent)
    }

    /// Zoom blur (adj-ZoomBlur), OBSERVED: CIZoomBlur from the centre, amount 20·x.
    /// Prequel doesn't scale the amount; it is scaled by `m` here so an export matches the preview.
    static func zoom(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        img.clampedToExtent()
            .f("CIZoomBlur", [kCIInputCenterKey: CIVector(cgPoint: s.center), "inputAmount": 20 * x * s.m])
            .cropped(to: img.extent)
    }

    /// Radial (spin) blur (adj-RadialBlur), REBUILT. Prequel runs its private
    /// ACIFilterRadialBlur forwards and backwards around the centre. Here: a 24-sample spin
    /// over ±6°·x, then an 8-sample pass that fills the gaps between those samples:
    /// 192 effective samples for 32 texture reads per pixel.
    static func radial(_ img: CIImage, _ x: CGFloat, _ s: RenderScale) -> CIImage {
        let angle = x * 6 * .pi / 180
        let coarse = 24
        let first = Kernels.spinBlur(img, center: s.center, maxAngle: angle, samples: coarse)
        let gap = angle / CGFloat(coarse - 1)                     // half the angular step
        return Kernels.spinBlur(first, center: s.center, maxAngle: gap, samples: 8)
    }

    /// Directional blur (adj-DirectionalBlur), OBSERVED. A motion blur that keeps the finest
    /// detail: a ~0.5 px high-pass is hard-light blended back over the motion-blurred copy,
    /// so the photo looks fast but stays crisp.
    static func directional(_ img: CIImage, _ x: CGFloat, _ s: RenderScale, angle: CGFloat = 0) -> CIImage {
        let e = img.extent
        let radius = 7 * s.w720 * x
        // 0.5 + 0.5·(orig − blur(orig)) == (invert → α 0.5 → tiny blur) over orig
        let detail = img.f("CIColorInvert").opacity(0.5).gaussian(0.5 * s.w720).over(img).cropped(to: e)
        let motion = img.clampedToExtent()
            .f("CIMotionBlur", [kCIInputRadiusKey: radius, kCIInputAngleKey: angle]).cropped(to: e)
        let sharpened = detail.f("CIHardLightBlendMode", [kCIInputBackgroundImageKey: motion])
        // Prequel feeds the radius in as the mix amount, which saturates at 1.
        return sharpened.mix(over: img, radius)
    }

    /// Glow (adj-Glow), OBSERVED parameters, REBUILT ACIFilterBloom: soft-knee prefilter,
    /// blur 50·m, add back. Used by Flash glow.
    static func glow(_ img: CIImage, _ x: CGFloat, _ s: RenderScale, threshold: CGFloat = 1, knee: CGFloat = 1) -> CIImage {
        let halo = Kernels.bloomPrefilter(img, threshold: threshold, knee: knee).gaussian(50 * s.m)
        return Kernels.addHalo(img, halo: halo, amount: x)
    }
}
