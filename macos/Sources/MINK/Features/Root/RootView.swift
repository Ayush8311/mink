import MINKCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Shell.self) private var shell
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GeometryReader { bounds in
            let pageWidth = max(0, bounds.size.width - NavRail.width - 1)
            HStack(spacing: 0) {
                NavRail()
                Rectangle().fill(Mink.hairline).frame(width: 1).padding(.vertical, 14)
                ZStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        toolbar.frame(width: pageWidth)
                        FeatureGuideBanner(guide: .panel).padding(.horizontal, 7)
                        if let error = model.storeError {
                            ContentUnavailable(symbol: "exclamationmark.triangle", title: "Database unavailable", message: error)
                        } else {
                            PageHost().frame(width: pageWidth, alignment: .leading)
                        }
                    }
                    UndoToast()
                }
                .frame(width: pageWidth, height: bounds.size.height, alignment: .topLeading)
                .clipped()
            }
        }
        .tint(shell.accent.resolved(model.prefs).base)
        .environment(\.calendarComposerTarget, .panel)
        .environment(\.accentTokens, shell.accent.resolved(model.prefs))
        .environment(\.cardColors, reduceTransparency || model.prefs.glassIntensity == 0 ? .panelOpaque : .glass)
        .font(.system(size: model.prefs.interfaceTextSize.points))
        .modifier(HabitDecisionPresentation(target: .panel))
        .modifier(FocusHistoryPresentation(target: .panel))
        .calendarExportPresentation(.panel)
        .modifier(BulkCalendarDropPresentation(target: .panel))
        .bulkTaskPresentation(target: .panel)
        .sheet(item: Binding(get: { model.composer?.target == .panel ? model.composer : nil }, set: { if $0 == nil { model.composer = nil } })) { request in
            TaskComposer(request: request) { model.composer = nil }.environment(model)
        }
    }

    private var toolbar: some View {
        let expanded = model.panelMode == .expanded
        let label = expanded ? "Compact panel" : "Expand panel"
        return HStack(spacing: 8) {
            Text(model.page.title).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            if (model.page == .today || model.page == .tasks) && model.settings.sections.showsTasks {
                IconButton(symbol: "plus", label: "New task") { model.composeNew(.panel, page: model.page) }
                    .disabled(model.storeError != nil)
            } else if model.page == .habits {
                IconButton(symbol: "plus", label: "New habit") { model.newHabitTarget = .panel }
                    .disabled(model.storeError != nil)
            }
            let right = model.prefs.panelOptions.edge == .right
            IconButton(symbol: expanded != right ? "arrow.left.to.line" : "arrow.right.to.line", label: label) {
                model.togglePanelMode()
            }
            .disabled(model.constrainedPanel)
            .help(model.prefs.binding(for: .panelMode).map { label + "  " + $0.display } ?? label)
            let pinned = model.prefs.panelOptions.pinned
            IconButton(symbol: pinned ? "pin.fill" : "pin", label: pinned ? "Unpin panel" : "Pin panel") { shell.panel.togglePin() }
                .accessibilityValue(pinned ? "Pinned" : "Unpinned")
            IconButton(symbol: model.prefs.panelOptions.edge.chevron, label: "Close panel") { shell.panel.hide() }
        }
        .frame(height: 40)
        .padding(.horizontal, 12)
        .background(alignment: .bottom) { Divider() }
    }

}

/// Shows the current page and crossfades between pages. The current and the previous
/// page stay alive, so going back and forth (Today ↔ Tasks, the common case) is instant
/// and keeps scroll position; any other page is built when opened.
///
/// Measured on an M3 Pro with 80 tasks / 12 habits: all five pages alive settled at
/// ~120 MB; rebuilding every page on each switch kept memory lower but hitched (worst
/// frames 30–70 ms). Two alive is the balance. Pages are never moved during the
/// transition: an offset (even a render-time visualEffect) made AppKit reposition the
/// lists' NSScrollViews every frame (57–76 fps at 120 Hz), while a crossfade holds the
/// display rate. The rail's sliding highlight carries the direction.
struct PageHost: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let order: [Page] = Page.main

    var body: some View {
        let current = model.page
        ZStack {
            ForEach(order.filter { $0 == current || model.alivePages.contains($0) }) { page in
                let active = page == current
                pageView(page, active: active)
                    .opacity(active ? 1 : 0)
                    .allowsHitTesting(active)
                    .accessibilityHidden(!active)
                    .zIndex(active ? 1 : 0)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.17), value: current)
    }

    @ViewBuilder private func pageView(_ page: Page, active: Bool) -> some View {
        switch page {
        case .today: PanelTodayPage(expanded: model.panelMode(for: .today) == .expanded, active: active)
        case .tasks: WindowCalendarPage(target: .panel, active: active)
        case .habits: PanelHabitsPage(expanded: model.panelMode(for: .habits) == .expanded)
        case .settings: SettingsView(panel: true)
        case .account: AccountView(panel: true)
        }
    }
}

struct NavRail: View {
    @Environment(AppModel.self) private var model
    static let width: CGFloat = 54
    @Namespace private var selection

    var body: some View {
        VStack(spacing: 6) {
            ForEach(model.visiblePages.filter { $0 != .settings && $0 != .account }) { page in item(page) }
            Spacer(minLength: 8)
            WindowButton()
            SyncDot()
            item(.settings)
            item(.account)
        }
        .padding(.vertical, 14)
        .frame(width: Self.width)
        .animation(.spring(response: 0.3, dampingFraction: 0.82), value: model.page)
    }

    private func item(_ page: Page) -> some View {
        let selected = model.page == page
        let shortcut = ShortcutAction.allCases.first { $0.page == page }.flatMap { model.prefs.binding(for: $0) }
        return Button { model.page = page } label: {
            Image(systemName: selected ? page.selectedSymbol : page.symbol)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 36, height: 34)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.tint.opacity(0.16))
                            .matchedGeometryEffect(id: "selection", in: selection)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(shortcut.map { page.title + "  " + $0.display } ?? page.title)
        .accessibilityLabel(page.title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// A tiny status light above the account button: only shown when something needs attention.
struct SyncDot: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let (color, text): (Color?, String) = {
            switch model.sync.phase {
            case .offline: (.orange, "Offline. Changes are saved on this Mac and sync later.")
            case .error: (.red, model.sync.message ?? "Sync problem")
            case .syncing: (nil, "Syncing")
            default: (nil, "")
            }
        }()
        if let color {
            Circle().fill(color).frame(width: 6, height: 6).help(text).accessibilityLabel(text).padding(.bottom, 2)
        }
    }
}

struct UndoToast: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let error = model.taskChangeError {
            HStack {
                Label(error, systemImage: "exclamationmark.triangle").font(.caption)
                IconButton(symbol: "xmark", label: "Dismiss", size: 10) { model.taskChangeError = nil }
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .padding(12)
        } else if let undo = model.pendingUndo {
            HStack(spacing: 10) {
                Image(systemName: undo.symbol).foregroundStyle(.secondary)
                Text(undo.title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Button("Undo") { model.undoLastChange() }.buttonStyle(.borderless).fontWeight(.semibold)
                    .help(model.prefs.binding(for: .undo)?.display ?? "Undo")
                IconButton(symbol: "xmark", label: "Dismiss", size: 10) { model.dismissUndo() }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Mink.hairline))
            .padding(12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
        }
    }
}

struct ContentUnavailable: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(.tertiary)
            Text(title).font(.headline)
            Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Small empty-state line used inside sections.
struct EmptyLine: View {
    let symbol: String
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.tertiary)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Opens the full application window (same data, wider layout).
struct WindowButton: View {
    @Environment(Shell.self) private var shell
    var body: some View {
        Button { shell.showWindow() } label: {
            Image(systemName: "macwindow").font(.system(size: 14)).foregroundStyle(.secondary)
                .frame(width: 36, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help("Open MINK window")
        .accessibilityLabel("Open MINK window")
    }
}
