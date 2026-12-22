//
//  PresetStore.swift
//  PrequelCraft
//
//  Created by Rafi Mahmud on 22/12/26.
//
//  Saved styles (look + effects + tune + adjust) plus a few built-in starters.
//

import AdjustKit
import CraftKit
import Foundation
import Observation

@Observable
final class PresetStore {
    private(set) var presets: [Preset] = []
    private let url: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        url = support.appendingPathComponent("presets.json")
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([Preset].self, from: data) {
            presets = saved
        }
    }

    func add(name: String, style: EditStyle) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        presets.insert(Preset(name: trimmed.isEmpty ? "My style" : trimmed, style: style), at: 0)
        persist()
    }

    func delete(_ id: UUID) {
        presets.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Starter styles that ship with the app.
    static let starters: [Preset] = {
        func style(_ look: String?, _ amount: Double = 1, effects: [EffectInstance] = [],
                   tune: [TuneTool: Double] = [:], adjust: [AdjustTool: Double] = [:]) -> EditStyle {
            var t = TuneSettings()
            for (k, v) in tune { t[k] = v }
            var a = AdjustSettings()
            for (k, v) in adjust { a[k] = v }
            return EditStyle(look: look.map { LookSelection(id: $0, amount: amount) }, effects: effects, tune: t, adjust: a)
        }
        return [
            Preset(name: "Golden Hour", style: style("portrait.golden", effects: [EffectInstance(kind: .lightLeak, amount: 0.45, seed: 11)],
                                                     tune: [.highlights: -0.2, .shadows: 0.15])),
            Preset(name: "Dream Pop", style: style("vivid.candy", 0.8, effects: [EffectInstance(kind: .dreamy, amount: 0.5, seed: 5),
                                                                              EffectInstance(kind: .sparkle, amount: 0.6, variant: 2, seed: 5)])),
            Preset(name: "Late Show", style: style("cinema.night", effects: [EffectInstance(kind: .vhs, amount: 0.45, seed: 3)],
                                                   tune: [.grain: 0.3])),
            Preset(name: "Contact Sheet", style: style("mono.charcoal", effects: [EffectInstance(kind: .oldFilm, amount: 0.5, seed: 9)])),
            Preset(name: "Soft Focus", style: style("portrait.peach", 0.8, tune: [.fade: 0.2], adjust: [.mist: 0.35])),
        ]
    }()
}
