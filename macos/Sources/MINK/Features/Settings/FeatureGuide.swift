import SwiftUI

enum FeatureGuide: String, CaseIterable {
    case palette, capture, selection, focus, dashboard, habit, panel, calendar

    var text: String {
        switch self {
        case .palette: "Search task notes and list names, or type a date to open it."
        case .capture: "Try “Study SQL tomorrow at 6pm !high”. Review the recognized fields before creating the task."
        case .selection: "Command-click tasks to select a group. Shift-click extends the selection."
        case .focus: "The timer keeps running when you close MINK’s windows."
        case .dashboard: "Compact and Expanded keep separate Today layouts."
        case .habit: "Right-click a date to skip it or add a note. A skip leaves your streak unchanged."
        case .panel: "Pin the panel to keep it open while you work in another app."
        case .calendar: "Choose visible calendars here. To export a task, open its context menu."
        }
    }
}

struct FeatureGuideBanner: View {
    @Environment(AppModel.self) private var model
    let guide: FeatureGuide

    var body: some View {
        if model.prefs.featureGuidesEnabled && !model.prefs.seenFeatureGuides.contains(guide.rawValue) {
            HStack(alignment: .top, spacing: 7) {
                Text(guide.text).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                Button {
                    model.prefs.seenFeatureGuides.insert(guide.rawValue)
                } label: {
                    Image(systemName: "xmark").font(.caption2.weight(.semibold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss this tip")
            }
            .padding(7)
            .background(W.surfaceMuted, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

struct FeatureGuideSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var prefs = model.prefs
        Toggle("Show contextual tips", isOn: $prefs.featureGuidesEnabled)
        Button("Replay Feature Guides") {
            prefs.seenFeatureGuides = []
            prefs.featureGuidesEnabled = true
        }
    }
}
