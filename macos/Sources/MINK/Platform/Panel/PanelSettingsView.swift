import AppKit
import SwiftUI

struct PanelSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Shell.self) private var shell
    @State private var displays = NSScreen.screens

    var body: some View {
        @Bindable var prefs = model.prefs
        VStack(alignment: .leading, spacing: 10) {
            Picker("Screen edge", selection: $prefs.panelOptions.edge) {
                ForEach(PanelEdge.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Toggle("Pin the panel above other windows", isOn: $prefs.panelOptions.pinned)
            Toggle("Dismiss when clicking another app", isOn: $prefs.panelOptions.dismissOutside)
                .disabled(prefs.panelOptions.pinned)
            Picker("Open on", selection: $prefs.panelOptions.openingPage) {
                Text("Last Visited Page").tag("")
                ForEach(model.visiblePages + [.settings, .account]) { page in
                    Text(page.title).tag(page.rawValue)
                }
            }
            Picker("Display", selection: Binding(get: {
                let preferred = prefs.panelOptions.display
                if !preferred.hasPrefix("display:") { return preferred }
                return displays.contains(where: { "display:" + String($0.minkDisplayID ?? 0) == preferred }) ? preferred : "active"
            }, set: { prefs.panelOptions.display = $0 })) {
                Text("Active Application").tag("active")
                Text("Mouse Pointer").tag("pointer")
                Text("Primary Display").tag("primary")
                ForEach(displays.compactMap { screen in screen.minkDisplayID.map { ($0, screen.localizedName) } }, id: \.0) { id, name in
                    Text(name).tag("display:" + String(id))
                }
            }
            Text("When the active display is unavailable, MINK uses the pointer’s display, then the primary display.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Animation", selection: Binding(get: { prefs.panelOptions.animation }, set: { prefs.panelOptions.animation = $0 })) {
                ForEach(PanelAnimation.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Show across Spaces", isOn: $prefs.panelOptions.allSpaces)
            Text("Full-screen availability depends on macOS window management. Reduce Motion takes precedence.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Toggle("Show on screen-edge hover", isOn: $prefs.panelOptions.hover).settingsAnchor("edge-hover")
            if prefs.panelOptions.hover {
                Toggle("Allow hovering on any display", isOn: $prefs.panelOptions.hoverAnyDisplay)
                VStack(alignment: .leading) {
                    LabeledContent("Activation delay", value: prefs.panelOptions.hoverDelay.formatted(.number.precision(.fractionLength(2))) + " s")
                    Slider(value: $prefs.panelOptions.hoverDelay, in: 0.25...2, step: 0.05).accessibilityLabel("Activation delay")
                    LabeledContent("Edge region", value: prefs.panelOptions.hoverRegion.formatted(.number.precision(.fractionLength(0))) + " pt")
                    Slider(value: $prefs.panelOptions.hoverRegion, in: 1...12, step: 1).accessibilityLabel("Edge region")
                }
            }
            Divider()
            Text("Panel Sizes by Page").font(.headline)
            ForEach(model.visiblePages + [.settings, .account]) { page in
                Picker(page.title, selection: Binding(get: { model.preferredPanelMode(for: page) },
                                                      set: { model.setPanelMode($0, for: page) })) {
                    Text("Compact").tag(PanelMode.compact)
                    Text("Expanded").tag(PanelMode.expanded)
                }
            }
            Button("Reset Panel Preferences") {
                prefs.panelOptions = .init()
                for page in Page.allCases { model.setPanelMode(.compact, for: page) }
            }
        }
        .onChange(of: prefs.panelOptions) { old, new in
            shell.panel.applyPreferences(chooseDisplay: old.display != new.display)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = NSScreen.screens
        }
    }
}
