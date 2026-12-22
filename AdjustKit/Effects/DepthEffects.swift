//
//  DepthEffects.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//
//  Depth sheet (Pop & Fade, Cinematic split, Studio focus, Subject glow, Flash glow) and
//  Refocus. These presets are not in the analysed Prequel build (they are delivered from
//  its server), so the looks are DESIGN. Two pieces of maths are OBSERVED in Prequel's
//  `relightLight` Metal kernel: the soft depth slab (Refocus, Cinematic split) and the
//  point light (Flash glow).
//
//  `subject` is a white-on-black matte; `depth` runs 0 (near) … 1 (far). Both are already
//  in the image's geometry.
//

import CoreImage

enum DepthEffects {
    /// Pop & Fade: the subject gets punch (vibrance, contrast, clarity); the background fades
    /// (lifted blacks, less saturation and contrast).
    static func popAndFade(_ img: CIImage, _ x: CGFloat, _ s: RenderScale, subject: CIImage) -> CIImage {
        let punchy = img.f("CIVibrance", ["inputAmount": 0.6 * x])
            .f("CIColorControls", [kCIInputContrastKey: 1 + 0.12 * x])
        let pop = DetailEffects.clarity(punchy.cropped(to: img.extent), x, s)
        // The lift is in linear light: 0.012 raises black to ≈ 0.11 in sRGB.
        let fade = img.f("CIColorControls", [kCIInputSaturationKey: 1 - 0.45 * x, kCIInputContrastKey: 1 - 0.12 * x])
            .f("CIColorMatrix", ["inputBiasVector": CIVector(x: 0.012 * x, y: 0.012 * x, z: 0.012 * x, w: 0)])
        return pop.blended(with: fade, mask: subject).cropped(to: img.extent)
    }

    /// Cinematic split: warm near planes and subject, teal far planes. The split follows depth
    /// (a soft slab over the nearest 45 %), with the subject always counted as near.
    static func cinematicSplit(_ img: CIImage, _ x: CGFloat, _ s: RenderScale,
                               subject: CIImage, depth: CIImage) -> CIImage {
        let nearByDepth = depth.f("CIColorMatrix", [           // 1 − smoothstep-ish ramp 0.35…0.55
            "inputRVector": CIVector(x: -5, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: -5, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: -5, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 2.75, y: 2.75, z: 2.75, w: 0)]).f("CIColorClamp")
        let near = subject.f("CIMaximumCompositing", [kCIInputBackgroundImageKey: nearByDepth])
            .gaussian(4 * s.m)
        let warm = img.f("CIColorMatrix", ["inputRVector": CIVector(x: 1 + 0.10 * x, y: 0, z: 0, w: 0),
                                           "inputBVector": CIVector(x: 0, y: 0, z: 1 - 0.12 * x, w: 0)])
        let teal = img.f("CIColorMatrix", ["inputRVector": CIVector(x: 1 - 0.14 * x, y: 0, z: 0, w: 0),
                                           "inputGVector": CIVector(x: 0, y: 1 + 0.02 * x, z: 0, w: 0),
                                           "inputBVector": CIVector(x: 0, y: 0, z: 1 + 0.10 * x, w: 0)])
            .f("CIColorControls", [kCIInputSaturationKey: 1 - 0.2 * x])
        return warm.blended(with: teal, mask: near).cropped(to: img.extent)
    }

    /// Studio focus: the background is darkened, softened and vignetted, so the subject reads
    /// like a studio portrait.
    static func studioFocus(_ img: CIImage, _ x: CGFloat, _ s: RenderScale, subject: CIImage) -> CIImage {
        let background = img.gaussian(12 * x * s.m)
            .f("CIExposureAdjust", [kCIInputEVKey: -1.2 * x])
            .f("CIColorControls", [kCIInputSaturationKey: 1 - 0.3 * x])
            .f("CIVignette", [kCIInputIntensityKey: 1.2 * x, kCIInputRadiusKey: 1.5])
            .cropped(to: img.extent)
        return img.blended(with: background, mask: subject.gaussian(2 * s.m)).cropped(to: img.extent)
    }

    /// Subject glow: a soft halo spills from the subject onto the background (back-light look).
    static func subjectGlow(_ img: CIImage, _ x: CGFloat, _ s: RenderScale, subject: CIImage) -> CIImage {
        let e = img.extent
        let halo = img.f("CIExposureAdjust", [kCIInputEVKey: 1]).masked(by: subject)
            .f("CIGaussianBlur", [kCIInputRadiusKey: 35 * s.m]).cropped(to: e)
            .masked(by: subject.f("CIColorInvert")).opacity(x)
        return halo.screen(over: img).cropped(to: e)
    }

    /// Flash glow: on-camera flash using the OBSERVED point-light maths. The light sits at the
    /// camera, near pixels brighten and far ones fall off, then the new highlights bloom a little.
    static func flashGlow(_ img: CIImage, _ x: CGFloat, _ s: RenderScale, depth: CIImage) -> CIImage {
        let e = img.extent
        // depth 0…1 → scene distance 0.6…4 units
        let distance = depth.f("CIColorMatrix", ["inputRVector": CIVector(x: 3.4, y: 0, z: 0, w: 0),
                                                 "inputBiasVector": CIVector(x: 0.6, y: 0, z: 0, w: 1)])
        let light = Kernels.pointLight(distance: distance, extent: e, lightPosition: CIVector(x: 0, y: 0, z: 0),
                                       lightRadius: 0.3, lightRange: 1.2)
        let lit = Kernels.applyGain(img, light: light, ambient: 1 - 0.45 * x, strength: 1.6 * x)
        return BlurEffects.glow(lit, 0.35 * x, s, threshold: 0.8, knee: 0.4)
    }

    /// Refocus: pixels whose depth is inside the focus slab stay sharp; blur grows outside it.
    /// - blurAmount 0…1 (max radius 30·m)
    /// - focus: the focus point in image coordinates (origin bottom-left)
    /// - range 0…1: thickness of the sharp slab ("Depth range" Near/Far in Prequel's UI)
    static func refocus(_ img: CIImage, blurAmount: CGFloat, focus: CGPoint, range: CGFloat,
                        _ s: RenderScale, depth: CIImage) -> CIImage {
        let soft = 0.05 + 0.3 * (1 - range)
        let mask = Kernels.refocusMask(depth: depth, focus: focus, tap: 6 * s.m, range: range, soft: soft)
        return img.clampedToExtent()
            .f("CIMaskedVariableBlur", ["inputMask": mask.clampedToExtent(),
                                        kCIInputRadiusKey: blurAmount * 30 * s.m])
            .cropped(to: img.extent)
    }
}
