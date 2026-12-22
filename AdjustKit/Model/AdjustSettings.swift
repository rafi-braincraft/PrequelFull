//
//  AdjustSettings.swift
//  AdjustKit
//
//  Created by Rafi Mahmud on 21/12/26.
//

import CoreGraphics
import Foundation

/// The complete state of an edit: one value per tool plus the Refocus focus point.
/// A value type, so undo/redo is just keeping old copies.
public struct AdjustSettings: Hashable, Codable, Sendable {
    /// Only tools that differ from their default are stored.
    public private(set) var values: [AdjustTool: Double] = [:]

    /// Refocus focus point, normalised 0…1 with the origin at the top-left (UI convention).
    public var focusX: Double = 0.5
    public var focusY: Double = 0.5

    /// Seed for Dust's random specks, kept so the preview and the export match.
    public var seed: Int = 1

    public init() {}

    public var focusPoint: CGPoint {
        get { CGPoint(x: focusX, y: focusY) }
        set {
            focusX = min(max(Double(newValue.x), 0), 1)
            focusY = min(max(Double(newValue.y), 0), 1)
        }
    }

    public subscript(tool: AdjustTool) -> Double {
        get { values[tool] ?? tool.defaultValue }
        set {
            let clamped = min(max(newValue, tool.range.lowerBound), tool.range.upperBound)
            values[tool] = abs(clamped - tool.defaultValue) < 0.0005 ? nil : clamped
        }
    }

    /// The user changed this tool from its default.
    public func isModified(_ tool: AdjustTool) -> Bool {
        if tool == .focusPoint { return focusX != 0.5 || focusY != 0.5 }
        return values[tool] != nil
    }

    public func isModified(_ group: AdjustGroup) -> Bool {
        group == .refocus ? isActive(.blurAmount) : group.tools.contains { isModified($0) }
    }

    /// The tool changes the rendered image. Focus point and range only matter with a blur amount.
    public func isActive(_ tool: AdjustTool) -> Bool {
        switch tool {
        case .focusPoint, .focusRange: false
        default: values[tool] != nil
        }
    }

    /// Nothing to render: the output equals the input.
    public var isNeutral: Bool { !AdjustTool.allCases.contains { isActive($0) } }

    public var hasChanges: Bool { !values.isEmpty || focusX != 0.5 || focusY != 0.5 }

    public mutating func reset(_ tool: AdjustTool) {
        if tool == .focusPoint { focusX = 0.5; focusY = 0.5 } else { values[tool] = nil }
    }

    public mutating func reset(group: AdjustGroup) {
        group.tools.forEach { reset($0) }
    }

    public mutating func resetAll() {
        let keptSeed = seed
        self = AdjustSettings()
        seed = keptSeed
    }
}
