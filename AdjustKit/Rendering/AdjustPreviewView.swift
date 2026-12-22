//
//  AdjustPreviewView.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//

import CoreImage
import MetalKit
import QuartzCore

/// A Metal view that draws a Core Image graph straight into its drawable: no CGImage, no
/// CPU copy. It only redraws on demand, and several changes within one display frame
/// collapse into a single render.
public final class AdjustPreviewView: MTKView, MTKViewDelegate {
    /// The image to show, aspect-fitted. Set it as often as you like.
    public var image: CIImage? {
        didSet { requestRedraw() }
    }

    private let renderer: AdjustRenderer
    private let displayColorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

    public init(renderer: AdjustRenderer = .shared) {
        self.renderer = renderer
        super.init(frame: .zero, device: renderer.device)
        framebufferOnly = false                       // Core Image may write with compute
        colorPixelFormat = .bgra8Unorm
        isPaused = true
        enableSetNeedsDisplay = true
        autoResizeDrawable = true
        delegate = self
        #if os(macOS)
        wantsLayer = true
        (layer as? CAMetalLayer)?.colorspace = displayColorSpace
        #else
        isOpaque = true
        (layer as? CAMetalLayer)?.colorspace = displayColorSpace
        #endif
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public func requestRedraw() {
        #if os(macOS)
        needsDisplay = true
        #else
        setNeedsDisplay()
        #endif
    }

    /// Where an image of `imageSize` lands inside `bounds` (aspect fit). Use the same maths in
    /// points to map taps on the view back to the image.
    public static func fitRect(imageSize: CGSize, in bounds: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    // MARK: MTKViewDelegate

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        requestRedraw()
    }

    public func draw(in view: MTKView) {
        let size = drawableSize
        guard size.width > 0, size.height > 0,
              let drawable = currentDrawable,
              let commandBuffer = renderer.commandQueue.makeCommandBuffer() else { return }

        let destination = CIRenderDestination(width: Int(size.width), height: Int(size.height),
                                              pixelFormat: colorPixelFormat, commandBuffer: commandBuffer,
                                              mtlTextureProvider: { drawable.texture })
        destination.colorSpace = displayColorSpace
        _ = try? renderer.previewContext.startTask(toClear: destination)      // black around the photo

        if let image, !image.extent.isEmpty, !image.extent.isInfinite {
            let fit = Self.fitRect(imageSize: image.extent.size, in: size).integral
            let scale = fit.width / image.extent.width
            let placement = CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: fit.minX, y: fit.minY))
            // Render only the photo's rectangle: the rest of the drawable stays cleared.
            _ = try? renderer.previewContext.startTask(toRender: image.transformed(by: placement), from: fit,
                                                       to: destination, at: fit.origin)
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}
