//
//  AdjustExporter.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//

import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ExportFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case jpeg, heic, png

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .png: "PNG"
        }
    }

    public var utType: UTType {
        switch self {
        case .jpeg: .jpeg
        case .heic: .heic
        case .png: .png
        }
    }

    public var fileExtension: String { utType.preferredFilenameExtension ?? rawValue }

    public var isLossy: Bool { self != .png }

    /// Formats this device can encode (HEIC needs encoder support).
    public static var available: [ExportFormat] {
        let encodable = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        return allCases.filter { encodable.contains($0.utType.identifier) }
    }
}

public struct ExportOptions: Hashable, Codable, Sendable {
    public var format: ExportFormat = .jpeg
    /// 0…1, for JPEG and HEIC.
    public var quality: Double = 0.92
    /// Longest side of the output. Nil keeps the original resolution.
    public var maxPixelSize: Int?
    /// Keep the GPS location from the original's metadata.
    public var includeLocation = false

    public init() {}
}

public struct ExportResult: Sendable {
    public let url: URL
    public let pixelSize: CGSize
    public let byteCount: Int
    public let format: ExportFormat

    public init(url: URL, pixelSize: CGSize, byteCount: Int, format: ExportFormat) {
        self.url = url
        self.pixelSize = pixelSize
        self.byteCount = byteCount
        self.format = format
    }
}

/// Renders an edit at full (or chosen) resolution and encodes it to a file.
///
/// Every tool scales with the image (see `RenderScale`), so the export matches the preview.
/// Rendering is synchronous and can take a second on a large photo: call it off the main thread.
public struct AdjustExporter: Sendable {
    private let renderer: AdjustRenderer

    public init(renderer: AdjustRenderer = .shared) { self.renderer = renderer }

    public static var exportDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("AdjustExports", isDirectory: true)
    }

    /// Output size for `source` with an optional longest-side limit.
    public static func outputSize(for source: AdjustSource, maxPixelSize: Int?) -> CGSize {
        let size = source.pixelSize
        guard let maxPixelSize, CGFloat(maxPixelSize) < max(size.width, size.height) else { return size }
        let scale = CGFloat(maxPixelSize) / max(size.width, size.height)
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    public func export(source: AdjustSource, settings: AdjustSettings, analysis: AdjustAnalysis?,
                       luts: AdjustLUTSet = .builtIn, options: ExportOptions) throws -> ExportResult {
        let input = try source.image(maxPixelSize: options.maxPixelSize)
        let output = AdjustPipeline.apply(settings, to: input, analysis: analysis, luts: luts)
        let extent = input.normalizedToOrigin.extent

        guard let rendered = renderer.exportContext.createCGImage(output, from: extent, format: .RGBA8,
                                                                 colorSpace: source.colorSpace)
        else { throw AdjustError.renderFailed }
        let image = Self.opaque(rendered) ?? rendered

        let directory = Self.exportDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Adjust_\(Self.timestamp()).\(options.format.fileExtension)")

        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, options.format.utType.identifier as CFString,
                                                                1, nil)
        else { throw AdjustError.encodingFailed(options.format.title) }
        var properties = Self.metadata(from: source.properties, includeLocation: options.includeLocation,
                                       size: extent.size)
        if options.format.isLossy {
            properties[kCGImageDestinationLossyCompressionQuality as String] = options.quality
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw AdjustError.encodingFailed(options.format.title) }

        let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        return ExportResult(url: url, pixelSize: extent.size, byteCount: bytes, format: options.format)
    }

    /// Delete earlier exports (they live in the temporary directory).
    public static func removeOldExports(keeping keep: URL? = nil) {
        let files = (try? FileManager.default.contentsOfDirectory(at: exportDirectory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file != keep { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: - Helpers

    /// The render is fully opaque: drop the alpha channel without copying pixels, so HEIC/PNG
    /// don't store a useless alpha plane.
    private static func opaque(_ image: CGImage) -> CGImage? {
        guard let provider = image.dataProvider, let space = image.colorSpace else { return nil }
        return CGImage(width: image.width, height: image.height, bitsPerComponent: image.bitsPerComponent,
                       bitsPerPixel: image.bitsPerPixel, bytesPerRow: image.bytesPerRow, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Original EXIF/TIFF/IPTC kept, orientation reset (the pixels are already upright),
    /// location removed unless asked for.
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
            tiff[kCGImagePropertyTIFFSoftware as String] = "Adjust"
            properties[kCGImagePropertyTIFFDictionary as String] = tiff
        }
        if var exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            exif[kCGImagePropertyExifPixelXDimension as String] = Int(size.width)
            exif[kCGImagePropertyExifPixelYDimension as String] = Int(size.height)
            properties[kCGImagePropertyExifDictionary as String] = exif
        }
        return properties
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
        return formatter.string(from: Date())
    }
}
