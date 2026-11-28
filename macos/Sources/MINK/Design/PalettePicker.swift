import MINKCore
import SwiftUI

struct PalettePicker: View {
    @Binding var selection: String
    var includeHabitColors = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let colors = [
        ("#ff3b30", "Red"), ("#ff9500", "Orange"), ("#ffcc00", "Yellow"),
        ("#34c759", "Green"), ("#00c7be", "Mint"), ("#30b0c7", "Teal"),
        ("#32ade6", "Cyan"), ("#007aff", "Blue"), ("#5856d6", "Indigo"),
        ("#af52de", "Purple"), ("#ff2d55", "Pink"), ("#8e8e93", "Gray"),
    ]

    var body: some View {
        let colors = includeHabitColors ? HabitOptions.swatches + Self.colors : Self.colors
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 28), spacing: 5)], spacing: 5) {
            ForEach(colors.indices, id: \.self) { index in
                let (value, name) = colors[index]
                let selected = selection.caseInsensitiveCompare(value) == .orderedSame
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { selection = value }
                } label: {
                    let palette = HabitPalette.of(value)
                    Circle().fill(palette.base).frame(width: 22, height: 22)
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(palette.on)
                            }
                        }
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(name)
                .accessibilityLabel(name)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            ColorPicker("Custom color", selection: Binding(
                get: { HabitPalette.of(selection).base },
                set: { if let hex = Self.hex($0) { selection = hex } }
            ), supportsOpacity: false)
            .labelsHidden()
            .help("Custom color")
        }
    }

    static func hex(_ color: Color) -> String? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let values = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
            Int((min(max($0, 0), 1) * 255).rounded())
        }
        return String(format: "#%02x%02x%02x", values[0], values[1], values[2])
    }
}
