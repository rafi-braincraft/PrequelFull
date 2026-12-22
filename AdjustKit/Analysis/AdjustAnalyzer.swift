//
//  AdjustAnalyzer.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//

import CoreImage
import CoreVideo
import Foundation
import Vision

/// Finds the subject and the depth of a photo for the Depth and Refocus tools.
///
/// Runs synchronously and takes roughly 0.1–0.5 s on a phone: call it off the main thread.
public enum AdjustAnalyzer {
    /// Longest side analysed. Masks are stretched to the render size afterwards.
    public static let analysisSize = 1536

    /// - Parameters:
    ///   - image: the photo (normally the preview proxy), oriented.
    ///   - source: the original file, for Portrait-mode depth.
    ///   - depthModel: optional Core ML depth model for photos without depth.
    public static func analyze(_ image: CIImage, source: AdjustSource? = nil,
                               depthModel: AdjustDepthModel? = nil,
                               renderer: AdjustRenderer = .shared) -> AdjustAnalysis {
        let context = renderer.exportContext
        let input = downscaled(image.normalizedToOrigin, maxSide: analysisSize)
        let extent = input.extent
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let cgImage = context.createCGImage(input, from: extent, format: .RGBA8, colorSpace: sRGB)

        // Subject
        var subjectSource = AdjustAnalysis.SubjectSource.fallbackEllipse
        var subject = Kernels.ellipseMask(extent)
        if let cgImage, let found = segmentSubject(cgImage, extent: extent, context: context) {
            subject = found.mask
            subjectSource = found.source
        }
        subject = materialize(subject, context: context, highPrecision: false) ?? subject

        // Depth
        var depthSource = AdjustAnalysis.DepthSource.estimated
        var depth: CIImage?
        if let disparity = source?.disparityImage() {
            depth = normalizedDepth(disparity, nearIsBright: true, extent: extent, context: context)
            depthSource = .portrait
        } else if let depthModel, let cgImage, let raw = depthModel.estimate(cgImage) {
            depth = normalizedDepth(raw.greyFromMaxComponent, nearIsBright: depthModel.nearIsBright,
                                    extent: extent, context: context)
            depthSource = .model
        }
        let rawDepth = depth ?? Kernels.syntheticDepth(subject: subject.gaussian(12), extent: extent)
        if depth == nil { depthSource = .estimated }
        let finalDepth = materialize(rawDepth, context: context, highPrecision: true) ?? rawDepth

        return AdjustAnalysis(subject: subject, depth: finalDepth,
                              subjectSource: subjectSource, depthSource: depthSource)
    }

    // MARK: - Subject

    private static func segmentSubject(_ cgImage: CGImage, extent: CGRect, context: CIContext)
        -> (mask: CIImage, source: AdjustAnalysis.SubjectSource)? {
        let handler = VNImageRequestHandler(cgImage: cgImage)

        // 1. Foreground instances: people, pets and salient objects.
        let foreground = VNGenerateForegroundInstanceMaskRequest()
        if (try? handler.perform([foreground])) != nil,
           let observation = foreground.results?.first, !observation.allInstances.isEmpty,
           let buffer = try? observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler) {
            let mask = CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()]).greyFromMaxComponent
            return (mask.scaled(toFill: extent), .foreground)
        }

        // 2. People only (older hardware, or when 1. finds nothing).
        let person = VNGeneratePersonSegmentationRequest()
        person.qualityLevel = .accurate
        person.outputPixelFormat = kCVPixelFormatType_OneComponent8
        if (try? handler.perform([person])) != nil, let result = person.results?.first {
            let mask = CIImage(cvPixelBuffer: result.pixelBuffer, options: [.colorSpace: NSNull()])
                .greyFromMaxComponent.scaled(toFill: extent)
            if coverage(of: mask, context: context) > 0.01 { return (mask, .person) }
        }
        return nil
    }

    // MARK: - Depth

    /// Stretch a depth/disparity image onto `extent` and normalise it to 0 (near) … 1 (far).
    private static func normalizedDepth(_ raw: CIImage, nearIsBright: Bool, extent: CGRect,
                                        context: CIContext) -> CIImage? {
        let fitted = raw.normalizedToOrigin.scaled(toFill: extent).gaussian(1.5)
        guard let (lo, hi) = minMax(of: fitted, context: context), hi - lo > 1e-5 else { return nil }
        // nearIsBright: depth = (hi − v)/(hi − lo); otherwise (v − lo)/(hi − lo)
        let k = (nearIsBright ? -1 : 1) / (hi - lo)
        let b = nearIsBright ? hi / (hi - lo) : -lo / (hi - lo)
        return fitted.f("CIColorMatrix", [
            "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: k, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: k, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: b, y: b, z: b, w: 1),
        ]).f("CIColorClamp").cropped(to: extent)
    }

    // MARK: - Helpers

    private static func downscaled(_ image: CIImage, maxSide: Int) -> CIImage {
        let longSide = max(image.extent.width, image.extent.height)
        guard longSide > CGFloat(maxSide) else { return image }
        let scale = CGFloat(maxSide) / longSide
        return image.f("CILanczosScaleTransform", [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1])
            .normalizedToOrigin
    }

    /// Render a grey data image into a CGImage once, so Vision/ML work isn't repeated per frame.
    /// Linear grey keeps the values exactly as computed (no gamma).
    private static func materialize(_ image: CIImage, context: CIContext, highPrecision: Bool) -> CIImage? {
        guard let linearGrey = CGColorSpace(name: CGColorSpace.linearGray),
              let cg = context.createCGImage(image, from: image.extent,
                                             format: highPrecision ? .L16 : .L8, colorSpace: linearGrey)
        else { return nil }
        return CIImage(cgImage: cg)
    }

    private static func minMax(of image: CIImage, context: CIContext) -> (CGFloat, CGFloat)? {
        let result = image.f("CIAreaMinMax", [kCIInputExtentKey: CIVector(cgRect: image.extent)])
        var pixels = [Float](repeating: 0, count: 8)
        // The 2×1 result sits at the input's origin.
        context.render(result, toBitmap: &pixels, rowBytes: 32, bounds: result.extent, format: .RGBAf, colorSpace: nil)
        guard pixels[0].isFinite, pixels[4].isFinite else { return nil }
        return (CGFloat(pixels[0]), CGFloat(pixels[4]))
    }

    private static func coverage(of mask: CIImage, context: CIContext) -> CGFloat {
        let average = mask.f("CIAreaAverage", [kCIInputExtentKey: CIVector(cgRect: mask.extent)])
        var pixel = [Float](repeating: 0, count: 4)
        context.render(average, toBitmap: &pixel, rowBytes: 16, bounds: average.extent, format: .RGBAf, colorSpace: nil)
        return CGFloat(pixel[0])
    }
}
