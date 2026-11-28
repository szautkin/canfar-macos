// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct ResourceSelectorView: View {
    @Binding var cores: Int
    @Binding var ram: Int
    @Binding var gpus: Int
    let coreOptions: [Int]
    let ramOptions: [Int]
    /// A batch job's GPU counts on offer (plan 41): its stepper runs through
    /// 0 and them, disabled at 0 when there are none. Nil: no stepper — an
    /// interactive session's one GPU is its checkbox.
    let gpuOptions: [Int]?

    private var minCores: Int { coreOptions.min() ?? 1 }
    private var maxCores: Int { coreOptions.max() ?? 16 }
    private var minRam: Int { ramOptions.min() ?? 1 }
    private var maxRam: Int { ramOptions.max() ?? 256 }
    private var gpuOffer: GPUOffer { GPUOffer(options: gpuOptions ?? []) }

    // Selectable RAM values. Honor the API-provided `ramOptions` exactly
    // (deduped + sorted) so a non-power-of-2 option is never silently
    // remapped to a nearby power of 2 — that would change the resources the
    // user actually requested. Only synthesize a power-of-2 ladder when no
    // options were supplied at all.
    private var ramPower2Values: [Int] {
        let opts = Array(Set(ramOptions)).sorted()
        if !opts.isEmpty { return opts }
        var values: [Int] = []
        var v = 1
        while v <= maxRam {
            if v >= minRam {
                values.append(v)
            }
            v *= 2
        }
        return values.isEmpty ? [minRam] : values
    }

    var body: some View {
        VStack(spacing: 12) {
            // CPU Cores
            HStack {
                Text("CPU Cores:")
                    .frame(width: 80, alignment: .leading)
                Stepper(value: $cores, in: minCores...maxCores) {
                    Text("\(cores)")
                        .monospacedDigit()
                        .frame(width: 40)
                }
                .named("CPU Cores", value: cores)
                Slider(
                    value: Binding(
                        get: { Double(cores) },
                        set: { cores = Int($0) }
                    ),
                    in: Double(minCores)...Double(maxCores),
                    step: 1
                )
                .named("CPU Cores", value: cores)
            }

            // RAM
            HStack {
                Text("RAM (GB):")
                    .frame(width: 80, alignment: .leading)
                Stepper(value: Binding(
                    get: { ramPower2Index },
                    set: { newIdx in
                        let clamped = max(0, min(newIdx, ramPower2Values.count - 1))
                        ram = ramPower2Values[clamped]
                    }
                ), in: 0...(ramPower2Values.count - 1)) {
                    Text("\(ram)")
                        .monospacedDigit()
                        .frame(width: 40)
                }
                .named("RAM (GB)", value: ram)
                Slider(
                    value: Binding(
                        get: { Double(ramPower2Index) },
                        set: { newVal in
                            let idx = Int(newVal.rounded())
                            let clamped = max(0, min(idx, ramPower2Values.count - 1))
                            ram = ramPower2Values[clamped]
                        }
                    ),
                    in: 0...Double(max(ramPower2Values.count - 1, 1)),
                    step: 1
                )
                .named("RAM (GB)", value: ram)
            }

            // GPUs
            if gpuOptions != nil {
                HStack {
                    Text("GPUs:")
                        .frame(width: 80, alignment: .leading)
                    Stepper {
                        Text("\(gpus)")
                            .monospacedDigit()
                            .frame(width: 40)
                    } onIncrement: {
                        gpus = gpuOffer.step(from: gpus, up: true)
                    } onDecrement: {
                        gpus = gpuOffer.step(from: gpus, up: false)
                    }
                    .disabled(!gpuOffer.offersAny)
                    .help(gpuOffer.offersAny ? Text("0, or one of the counts the platform offers")
                                             : Text("This platform offers no GPUs"))
                    .named("GPUs", value: gpus)
                    // The sliders' room, unseen: the stepper stands in the
                    // cores' and RAM's column (a Spacer does not hold it in a
                    // form's row: the stepper went to the far end, 584fc698).
                    // Disabled, so it never takes a stop in the Tab order.
                    Slider(value: .constant(0)).hidden().disabled(true).accessibilityHidden(true)
                }
                // Greyed as a whole, label and count too, while none is offered.
                .foregroundStyle(gpuOffer.offersAny ? .primary : .tertiary)
            }
        }
    }

    private var ramPower2Index: Int {
        ramPower2Values.firstIndex(of: ram)
            ?? ramPower2Values.enumerated().min(by: { abs($0.element - ram) < abs($1.element - ram) })?.offset
            ?? 0
    }
}

private extension View {
    /// A resource control's name, as its caption beside it reads, and its
    /// number as its value — SwiftUI does not tie the two, so VoiceOver and
    /// an assistant read "1" for the cores stepper and nothing for its slider.
    func named(_ label: LocalizedStringKey, value: Int) -> some View {
        accessibilityLabel(Text(label)).accessibilityValue(Text("\(value)"))
    }
}
