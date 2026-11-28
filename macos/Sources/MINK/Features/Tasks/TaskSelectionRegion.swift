import AppKit
import SwiftUI

/// Lets the existing AppKit event monitor resolve a contextual click before SwiftUI
/// builds the menu. Background probes leave the row's normal hit testing intact.
struct TaskSelectionRegion: NSViewRepresentable {
    let id: String
    let scope: [String]

    final class Probe: NSView {
        static let regions = NSHashTable<Probe>.weakObjects()
        var taskID = ""
        var scope: [String] = []

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        Probe.regions.add(probe)
        return probe
    }

    func updateNSView(_ probe: Probe, context: Context) {
        probe.taskID = id
        probe.scope = scope
    }

    static func contextualSelection(_ event: NSEvent, model: AppModel) {
        guard let window = event.window, window.sheetParent == nil, window.attachedSheet == nil else { return }
        for probe in Probe.regions.allObjects {
            guard probe.window === window, !probe.isHiddenOrHasHiddenAncestor, !probe.scope.isEmpty,
                  probe.visibleRect.contains(probe.convert(event.locationInWindow, from: nil)) else { continue }
            if !model.selectedTaskIDs.contains(probe.taskID) {
                model.selectTasks([probe.taskID], scope: probe.scope)
            }
            return
        }
    }
}
