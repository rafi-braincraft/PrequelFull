//
//  AdjustAnalysis.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//

import CoreImage

/// What the Depth and Refocus tools need to know about a photo: where the subject is and
/// how far away everything is. Computed once per photo by `AdjustAnalyzer`, then stretched
/// onto whatever resolution is being rendered (preview or export).
public struct AdjustAnalysis: @unchecked Sendable {
    public enum SubjectSource: String, Sendable {
        /// Vision foreground-instance segmentation (people, pets, objects).
        case foreground
        /// Vision person segmentation.
        case person
        /// Nothing was found: a soft centred ellipse.
        case fallbackEllipse
    }

    public enum DepthSource: String, Sendable {
        /// The photo's own Portrait-mode disparity.
        case portrait
        /// A Core ML monocular depth model (`AdjustDepthModel`).
        case model
        /// Estimated from the subject mask and the frame layout.
        case estimated
    }

    /// White-on-black subject matte, extent at (0, 0).
    public let subject: CIImage
    /// 0 = nearest … 1 = farthest, extent at (0, 0).
    public let depth: CIImage
    /// The depth Refocus blurs by: `depth`, or for the stand-in a softer one (the subject's edge
    /// feathered more, as an AI depth map's would be), so a big blur shows no cut-out outline.
    public let refocusDepth: CIImage
    public let subjectSource: SubjectSource
    public let depthSource: DepthSource
    /// The depth below which `p` % of the photo lies, for p = 0…100.
    public let depthPercentiles: [Float]
    /// Average depth of the subject (of the middle of the frame when none was found).
    public let subjectDepth: Float

    public init(subject: CIImage, depth: CIImage, subjectSource: SubjectSource, depthSource: DepthSource,
                depthPercentiles: [Float]? = nil, subjectDepth: Float? = nil, refocusDepth: CIImage? = nil) {
        self.subject = subject
        self.depth = depth
        self.refocusDepth = refocusDepth ?? depth
        self.subjectSource = subjectSource
        self.depthSource = depthSource
        self.depthPercentiles = depthPercentiles ?? (0...100).map { Float($0) / 100 }
        self.subjectDepth = subjectDepth ?? self.depthPercentiles[50]
    }

    /// The depth at percentile `fraction` (0…1) of the photo, interpolated.
    public func depth(atPercentile fraction: Double) -> CGFloat {
        let t = min(max(fraction, 0), 1) * Double(depthPercentiles.count - 1)
        let i = min(Int(t), depthPercentiles.count - 2)
        let f = Float(t - Double(i))
        return CGFloat(depthPercentiles[i] + (depthPercentiles[i + 1] - depthPercentiles[i]) * f)
    }

    func depthMap(fitting extent: CGRect) -> CIImage { depth.scaled(toFill: extent) }
    func refocusDepthMap(fitting extent: CGRect) -> CIImage { refocusDepth.scaled(toFill: extent) }
}
