//
//  AdjustKernels.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//
//  Loads the Metal kernels in AdjustKernels.metal (compiled into the framework's
//  default.metallib) and wraps each one in a typed Swift call.
//

import CoreImage
import Foundation

private final class AdjustKitBundleToken {}

enum Kernels {
    /// default.metallib from the AdjustKit bundle. Loaded once, on first use.
    static let library: Data = {
        let bundle = Bundle(for: AdjustKitBundleToken.self)
        guard let url = bundle.url(forResource: "default", withExtension: "metallib"),
              let data = try? Data(contentsOf: url) else {
            fatalError("AdjustKit: default.metallib is missing from \(bundle.bundlePath). "
                       + "Check that AdjustKernels.metal is in the AdjustKit target and "
                       + "MTLLINKER_FLAGS contains -framework CoreImage.")
        }
        return data
    }()

    private static func color(_ name: String) -> CIColorKernel {
        do { return try CIColorKernel(functionName: name, fromMetalLibraryData: library) }
        catch { fatalError("AdjustKit: cannot load colour kernel \(name): \(error)") }
    }

    private static func general(_ name: String) -> CIKernel {
        do { return try CIKernel(functionName: name, fromMetalLibraryData: library) }
        catch { fatalError("AdjustKit: cannot load kernel \(name): \(error)") }
    }

    private static func warp(_ name: String) -> CIWarpKernel {
        do { return try CIWarpKernel(functionName: name, fromMetalLibraryData: library) }
        catch { fatalError("AdjustKit: cannot load warp kernel \(name): \(error)") }
    }

    private static let kPushPull = color("adjPushPull")
    private static let kBrilliance = color("adjBrilliance")
    private static let kCleanup = color("adjCleanup")
    private static let kSkinTone = color("adjSkinTone")
    private static let kTint = color("adjTint")
    private static let kHDR = color("adjHDR")
    private static let kToneWindow = color("adjToneWindow")
    private static let kLumaThreshold = color("adjLumaThreshold")
    private static let kEncodeSRGB = color("adjEncodeSRGB")
    private static let kHazeMask = color("adjHazeMask")
    private static let kMistBlend = color("adjMistBlend")
    private static let kRadialMask = color("adjRadialMask")
    private static let kEllipseMask = color("adjEllipseMask")
    private static let kSyntheticDepth = color("adjSyntheticDepth")
    private static let kBloomPrefilter = color("adjBloomPrefilter")
    private static let kSpeck = color("adjSpeck")
    private static let kApplyGain = color("adjApplyGain")
    private static let kAddHalo = color("adjAddHalo")
    private static let kRGBMerge = color("adjRGBMerge")
    private static let kPointLight = color("adjPointLight")
    private static let kRefocusMask = general("adjRefocusMask")
    private static let kSpinBlur = general("adjSpinBlur")
    private static let kTransverseCA = general("adjTransverseCA")
    private static let kBlockPixellate = general("adjBlockPixellate")
    private static let kLensWarp = warp("adjLensWarp")

    /// Compile every kernel now (call off the main thread at launch) so the first edit
    /// doesn't pay for it.
    static func warmUp() {
        _ = [kPushPull, kBrilliance, kCleanup, kSkinTone, kTint, kHDR, kToneWindow, kLumaThreshold,
             kRadialMask, kEllipseMask, kSyntheticDepth, kBloomPrefilter, kSpeck, kApplyGain, kPointLight, kAddHalo, kRGBMerge,
             kEncodeSRGB, kHazeMask, kMistBlend]
        _ = [kRefocusMask, kSpinBlur, kTransverseCA, kBlockPixellate]
        _ = kLensWarp
    }

    // MARK: Grades

    static func pushPull(_ img: CIImage, _ x: CGFloat) -> CIImage {
        kPushPull.apply(extent: img.extent, arguments: [img, x]) ?? img
    }

    static func brilliance(detail: CIImage, original: CIImage, mask: CIImage, _ x: CGFloat) -> CIImage {
        kBrilliance.apply(extent: original.extent, arguments: [detail, original, mask, x]) ?? original
    }

    static func cleanup(_ img: CIImage, _ x: CGFloat) -> CIImage {
        kCleanup.apply(extent: img.extent, arguments: [img, x]) ?? img
    }

    static func skinTone(_ img: CIImage, _ x: CGFloat) -> CIImage {
        kSkinTone.apply(extent: img.extent, arguments: [img, x]) ?? img
    }

    static func tint(_ img: CIImage, _ x: CGFloat) -> CIImage {
        kTint.apply(extent: img.extent, arguments: [img, x]) ?? img
    }

    static func hdr(_ img: CIImage, _ x: CGFloat) -> CIImage {
        kHDR.apply(extent: img.extent, arguments: [img, x]) ?? img
    }

    // MARK: Masks

    /// Luma window on sRGB-encoded values: rises lo0→lo1, falls hi0→hi1.
    static func toneWindow(_ img: CIImage, lo0: CGFloat, lo1: CGFloat, hi0: CGFloat = 2, hi1: CGFloat = 3) -> CIImage {
        kToneWindow.apply(extent: img.extent, arguments: [img, CIVector(x: lo0, y: lo1, z: hi0, w: hi1)]) ?? img
    }

    /// Linear → sRGB-encoded values (for recipes Prequel runs in that encoding).
    static func encodeSRGB(_ img: CIImage) -> CIImage {
        kEncodeSRGB.apply(extent: img.extent, arguments: [img]) ?? img
    }

    /// `haze` where the encoded luma of `img` is above `threshold`, black elsewhere.
    static func hazeMask(_ img: CIImage, haze: CIVector, threshold: CGFloat) -> CIImage {
        kHazeMask.apply(extent: img.extent, arguments: [img, haze, threshold]) ?? img
    }

    /// Encoded `soft` over the linear `photo` at opacity `amount`; returns linear.
    static func mistBlend(_ photo: CIImage, soft: CIImage, amount: CGFloat) -> CIImage {
        kMistBlend.apply(extent: photo.extent, arguments: [photo, soft, amount]) ?? photo
    }

    static func lumaThreshold(_ img: CIImage, _ t: CGFloat) -> CIImage {
        kLumaThreshold.apply(extent: img.extent, arguments: [img, t]) ?? img
    }

    /// Black centre → white edges. Measured from adj-Blur's blurmask.jpg: 0 inside r ≈ 0.3,
    /// ~0.36 at the edge midpoints, ~0.8 in the corners.
    static func radialMask(_ extent: CGRect, inner: CGFloat = 0.3, outer: CGFloat = 1.5) -> CIImage {
        kRadialMask.apply(extent: extent, arguments: [CIVector(cgRect: extent), inner, outer]) ?? CIImage.empty()
    }

    static func ellipseMask(_ extent: CGRect) -> CIImage {
        kEllipseMask.apply(extent: extent, arguments: [CIVector(cgRect: extent)]) ?? CIImage.empty()
    }

    static func syntheticDepth(subject: CIImage, extent: CGRect) -> CIImage {
        kSyntheticDepth.apply(extent: extent, arguments: [subject, CIVector(cgRect: extent)]) ?? CIImage.empty()
    }

    static func bloomPrefilter(_ img: CIImage, threshold: CGFloat, knee: CGFloat) -> CIImage {
        kBloomPrefilter.apply(extent: img.extent, arguments: [img, threshold, knee]) ?? img
    }

    static func speck(_ noise: CIImage, threshold: CGFloat) -> CIImage {
        kSpeck.apply(extent: noise.extent, arguments: [noise, threshold]) ?? noise
    }

    static func applyGain(_ img: CIImage, light: CIImage, ambient: CGFloat, strength: CGFloat) -> CIImage {
        kApplyGain.apply(extent: img.extent, arguments: [img, light, ambient, strength]) ?? img
    }

    static func addHalo(_ img: CIImage, halo: CIImage, amount: CGFloat) -> CIImage {
        kAddHalo.apply(extent: img.extent, arguments: [img, halo, amount]) ?? img
    }

    /// Red from `red`, green from `green`, blue from `blue`, over `extent`.
    static func rgbMerge(red: CIImage, green: CIImage, blue: CIImage, extent: CGRect) -> CIImage {
        kRGBMerge.apply(extent: extent, arguments: [red, green, blue, CIVector(cgRect: extent)]) ?? green
    }

    static func pointLight(distance: CIImage, extent: CGRect, lightPosition: CIVector,
                           lightRadius: CGFloat, lightRange: CGFloat) -> CIImage {
        kPointLight.apply(extent: extent, arguments: [distance, CIVector(cgRect: extent),
                                                      extent.width / extent.height, lightPosition,
                                                      lightRadius, lightRange]) ?? CIImage.empty()
    }

    /// 1 where Refocus should blur fully, 0 inside the focus slab.
    static func refocusMask(depth: CIImage, focus: CGPoint, tap: CGFloat, range: CGFloat, soft: CGFloat) -> CIImage {
        let extent = depth.extent
        let focusRect = CGRect(x: focus.x - tap - 2, y: focus.y - tap - 2, width: 2 * tap + 4, height: 2 * tap + 4)
        return kRefocusMask.apply(extent: extent, roiCallback: { _, rect in rect.union(focusRect) },
                                  arguments: [depth.edgePadded(tap + 4), CIVector(cgPoint: focus), tap, range, soft,
                                              CIVector(cgRect: extent)])
            ?? CIImage.empty()
    }

    // MARK: Sampling
    //
    // Kernels that read neighbouring pixels get an edge-padded input that is *finite*
    // (Prequel's ACIFilterInset). Feeding a custom kernel an infinite clampedToExtent()
    // image makes Core Image ignore later crops when a whole frame is rendered, and the
    // smeared edge pixels leak outside the photo.

    /// Spin blur over ±maxAngle radians around `center`.
    static func spinBlur(_ img: CIImage, center: CGPoint, maxAngle: CGFloat, samples: Int) -> CIImage {
        let extent = img.extent
        // A point at distance r moves at most 2·r·sin(angle/2) when rotated by ≤ angle.
        let roi: CIKernelROICallback = { _, rect in
            let corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                           CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)]
            let r = corners.map { hypot($0.x - center.x, $0.y - center.y) }.max() ?? 0
            let d = 2 * r * sin(min(abs(maxAngle), .pi) / 2) + 2
            return rect.insetBy(dx: -d, dy: -d)
        }
        let farthest = [CGPoint(x: extent.minX, y: extent.minY), CGPoint(x: extent.maxX, y: extent.minY),
                        CGPoint(x: extent.minX, y: extent.maxY), CGPoint(x: extent.maxX, y: extent.maxY)]
            .map { hypot($0.x - center.x, $0.y - center.y) }.max() ?? 0
        let pad = 2 * farthest * sin(min(abs(maxAngle), .pi) / 2) + 2
        return kSpinBlur.apply(extent: extent, roiCallback: roi,
                               arguments: [img.edgePadded(pad), CIVector(cgPoint: center), maxAngle, samples,
                                           CIVector(cgRect: extent)])
            ?? img
    }

    static func transverseCA(_ img: CIImage, center: CGPoint, spread: CGFloat, samples: Int, reach: CGFloat) -> CIImage {
        kTransverseCA.apply(extent: img.extent, roiCallback: { _, rect in rect.insetBy(dx: -reach - 2, dy: -reach - 2) },
                            arguments: [img.edgePadded(reach + 2), CIVector(cgPoint: center), spread, samples,
                                        CIVector(cgRect: img.extent)]) ?? img
    }

    static func blockPixellate(_ img: CIImage, size: CGFloat) -> CIImage {
        let origin = img.extent.origin
        return kBlockPixellate.apply(extent: img.extent, roiCallback: { _, rect in rect.insetBy(dx: -size, dy: -size) },
                                     arguments: [img.edgePadded(size), CIVector(cgPoint: origin), size,
                                                 CIVector(cgRect: img.extent)]) ?? img
    }

    // MARK: Warps

    static func lensWarp(_ img: CIImage, center: CGPoint, radius: CGFloat, k: CGFloat) -> CIImage {
        // Barrel samples nearer the centre than the output pixel, pincushion further out
        // (by at most |k|·radius); the source is edge-clamped either way.
        let reach = abs(k) * radius + 2
        return kLensWarp.apply(extent: img.extent, roiCallback: { _, rect in rect.insetBy(dx: -reach, dy: -reach) },
                               image: img.edgePadded(reach),
                               arguments: [CIVector(cgPoint: center), radius, k, CIVector(cgRect: img.extent)]) ?? img
    }
}
