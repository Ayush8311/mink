import MINKCore
import SwiftUI
import UniformTypeIdentifiers

private struct ModuleDrag: Codable, Transferable {
    let module: TodayModule
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "com.ayush8311.mink.dashboard-module", conformingTo: .data))
    }
}

struct DashboardSettings: View {
    @Environment(AppModel.self) private var model
    private var mode: DashboardMode { model.dashboardSettingsMode }
    @State private var dropBefore: TodayModule?

    private var layout: DashboardLayout { model.prefs.dashboardLayout(mode) }

    var body: some View {
        @Bindable var application = model
        return VStack(alignment: .leading, spacing: 10) {
            Picker("Layout", selection: $application.dashboardSettingsMode) {
                ForEach(DashboardMode.allCases) { Text($0.rawValue).tag($0) }
            }
            ForEach(layout.order) { module in
                HStack {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.secondary)
                        .padding(5)
                        .draggable(ModuleDrag(module: module))
                        .help("Drag to reorder " + module.rawValue)
                        .accessibilityLabel("Drag to reorder " + module.rawValue)
                    Toggle(isOn: Binding(get: { !layout.hidden.contains(module) }, set: { visible in
                        update { if visible { $0.hidden.remove(module) } else { $0.hidden.insert(module) } }
                    })) {
                        Label(module.rawValue, systemImage: module.symbol)
                    }
                    Spacer(minLength: 3)
                    IconButton(symbol: "chevron.up", label: "Move " + module.rawValue + " up", size: 10) {
                        move(module, offset: -1)
                    }.disabled(layout.order.first == module)
                    IconButton(symbol: "chevron.down", label: "Move " + module.rawValue + " down", size: 10) {
                        move(module, offset: 1)
                    }.disabled(layout.order.last == module)
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
                .overlay(alignment: .top) {
                    if dropBefore == module { Capsule().fill(.tint).frame(height: 2) }
                }
                .dropDestination(for: ModuleDrag.self) { items, _ in
                    dropBefore = nil
                    guard let id = items.first?.module, id != module else { return false }
                    update { layout in
                        layout.order.removeAll { $0 == id }
                        if let index = layout.order.firstIndex(of: module) { layout.order.insert(id, at: index) }
                    }
                    return true
                } isTargeted: { active in
                    if active { dropBefore = module } else if dropBefore == module { dropBefore = nil }
                }
            }
            Button("Restore Default Layout") { model.prefs.dashboardLayouts[mode.rawValue] = DashboardLayout() }
        }
    }

    private func update(_ change: (inout DashboardLayout) -> Void) {
        var layout = layout
        change(&layout)
        model.prefs.dashboardLayouts[mode.rawValue] = layout
    }

    private func move(_ module: TodayModule, offset: Int) {
        update { layout in
            guard let index = layout.order.firstIndex(of: module), layout.order.indices.contains(index + offset) else { return }
            layout.order.swapAt(index, index + offset)
        }
    }
}
