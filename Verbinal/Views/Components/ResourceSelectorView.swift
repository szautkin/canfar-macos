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


    /// What a control offers: the platform's own values, each once and in order,
    /// so a size it does not offer is never asked for; `fallback` when it sent none.
    static func choices(_ options: [Int], else fallback: [Int]) -> [Int] {
        options.isEmpty ? fallback : Set(options).sorted()
    }

    /// Where `value` stands among `values`: the nearest, when it is not one of them.
    static func index(of value: Int, in values: [Int]) -> Int {
        values.indices.min { abs(values[$0] - value) < abs(values[$1] - value) } ?? 0
    }

    var body: some View {
        VStack(spacing: 12) {
            sizeRow("CPU Cores:", name: "CPU Cores", value: $cores,
                    in: Self.choices(coreOptions, else: Array(1...16)))
            sizeRow("RAM (GB):", name: "RAM (GB)", value: $ram,
                    in: Self.choices(ramOptions, else: [1, 2, 4, 8, 16, 32, 64, 128, 256]))

            // GPUs
            if let gpuOptions {
                let gpuOffer = GPUOffer(options: gpuOptions)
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

    /// A size's stepper and slider, both stepping through `values`.
    private func sizeRow(_ caption: LocalizedStringKey, name: LocalizedStringKey, value: Binding<Int>,
                         in values: [Int]) -> some View {
        let index = Binding(
            get: { Self.index(of: value.wrappedValue, in: values) },
            set: { value.wrappedValue = values[min(max($0, 0), values.count - 1)] })
        return HStack {
            Text(caption)
                .frame(width: 80, alignment: .leading)
            Stepper(value: index, in: 0...(values.count - 1)) {
                Text("\(value.wrappedValue)")
                    .monospacedDigit()
                    .frame(width: 40)
            }
            .named(name, value: value.wrappedValue)
            Slider(value: Binding(get: { Double(index.wrappedValue) }, set: { index.wrappedValue = Int($0.rounded()) }),
                   // A slider over no range traps: one choice is shown, disabled.
                   in: 0...Double(max(values.count - 1, 1)), step: 1)
                .named(name, value: value.wrappedValue)
                .disabled(values.count < 2)
        }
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
