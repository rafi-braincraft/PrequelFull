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
    public let subjectSource: SubjectSource
    public let depthSource: DepthSource

    public init(subject: CIImage, depth: CIImage, subjectSource: SubjectSource, depthSource: DepthSource) {
        self.subject = subject
        self.depth = depth
        self.subjectSource = subjectSource
        self.depthSource = depthSource
    }

    func subjectMask(fitting extent: CGRect) -> CIImage { subject.scaled(toFill: extent) }

    func depthMap(fitting extent: CGRect) -> CIImage { depth.scaled(toFill: extent) }
}
