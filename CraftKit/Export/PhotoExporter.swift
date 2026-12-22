//
//  PhotoExporter.swift
//  CraftKit
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Renders a photo edit at full (or chosen) resolution and encodes it.
//

import AdjustKit
import CoreImage
import Foundation
import ImageIO

public struct PhotoExporter: Sendable {
    private let renderer: AdjustRenderer

    public init(renderer: AdjustRenderer = .shared) { self.renderer = renderer }

    public static var exportDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("LumicraftExports", isDirectory: true)
    }

    /// Final pixel size of an export.
    public static func outputSize(doc: EditDocument, sourceSize: CGSize, maxPixelSize: Int?) -> CGSize {
        let size = CanvasRenderer.outputSize(doc.canvas, sourceSize: sourceSize)
        guard let maxPixelSize, CGFloat(maxPixelSize) < max(size.width, size.height) else { return size }
        let s = CGFloat(maxPixelSize) / max(size.width, size.height)
        return CGSize(width: (size.width * s).rounded(), height: (size.height * s).rounded())
    }

    /// Renders and writes the file. Synchronous: call it off the main thread.
    /// - Parameter overlay: text and stickers drawn at (about) the output size; scaled to fit.
    public func export(source: AdjustSource, doc: EditDocument, adjustAnalysis: AdjustAnalysis?, faces: FaceAnalysis?,
                       options: ExportOptions, overlay: CGImage?) throws -> ExportResult {
        // Decode big enough that the canvas output reaches the requested size.
        let full = CanvasRenderer.outputSize(doc.canvas, sourceSize: source.pixelSize)
        var decodeLimit: Int?
        if let maxPixelSize = options.maxPixelSize {
            let ratio = CGFloat(maxPixelSize) / max(full.width, full.height)
            if ratio < 1 { decodeLimit = Int((CGFloat(source.longSide) * ratio).rounded(.up)) }
        }
        let input = try source.image(maxPixelSize: decodeLimit)
        var context = RenderContext(adjustAnalysis: adjustAnalysis, faces: faces)
        if let overlay { context.overlay = CIImage(cgImage: overlay) }

        var output = CraftPipeline.render(doc, image: input, context: context)
        let target = Self.outputSize(doc: doc, sourceSize: source.pixelSize, maxPixelSize: options.maxPixelSize)
        if abs(output.extent.width - target.width) > 1.5 { output = output.f("CILanczosScaleTransform", [
            kCIInputScaleKey: target.width / output.extent.width, kCIInputAspectRatioKey: 1]).atOrigin }
        let extent = CGRect(origin: .zero, size: CGSize(width: floor(output.extent.width), height: floor(output.extent.height)))

        let space = source.colorSpace.model == .rgb ? source.colorSpace : (CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB())
        guard let rendered = renderer.exportContext.createCGImage(output, from: extent, format: .RGBA8, colorSpace: space)
        else { throw AdjustError.renderFailed }
        let image = Self.opaque(rendered) ?? rendered

        let directory = Self.exportDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Lumicraft_\(Self.timestamp()).\(options.format.fileExtension)")
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, options.format.utType.identifier as CFString, 1, nil)
        else { throw AdjustError.encodingFailed(options.format.title) }
        var properties = Self.metadata(from: source.properties, includeLocation: options.includeLocation, size: extent.size)
        if options.format.isLossy {
            properties[kCGImageDestinationLossyCompressionQuality as String] = options.quality
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw AdjustError.encodingFailed(options.format.title) }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        return ExportResult(url: url, pixelSize: extent.size, byteCount: bytes, format: options.format)
    }

    public static func removeOldExports() {
        try? FileManager.default.removeItem(at: exportDirectory)
    }

    private static func opaque(_ image: CGImage) -> CGImage? {
        guard let provider = image.dataProvider, let space = image.colorSpace else { return nil }
        return CGImage(width: image.width, height: image.height, bitsPerComponent: image.bitsPerComponent,
                       bitsPerPixel: image.bitsPerPixel, bytesPerRow: image.bytesPerRow, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func metadata(from original: [String: Any], includeLocation: Bool, size: CGSize) -> [String: Any] {
        var properties: [String: Any] = [:]
        for key in [kCGImagePropertyExifDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary] {
            if let dictionary = original[key as String] { properties[key as String] = dictionary }
        }
        if includeLocation, let gps = original[kCGImagePropertyGPSDictionary as String] {
            properties[kCGImagePropertyGPSDictionary as String] = gps
        }
        properties[kCGImagePropertyOrientation as String] = 1
        if var tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
            tiff[kCGImagePropertyTIFFOrientation as String] = 1
            tiff[kCGImagePropertyTIFFSoftware as String] = "Lumicraft"
            properties[kCGImagePropertyTIFFDictionary as String] = tiff
        }
        if var exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            exif[kCGImagePropertyExifPixelXDimension as String] = Int(size.width)
            exif[kCGImagePropertyExifPixelYDimension as String] = Int(size.height)
            properties[kCGImagePropertyExifDictionary as String] = exif
        }
        return properties
    }

    static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
        return formatter.string(from: Date())
    }
}
