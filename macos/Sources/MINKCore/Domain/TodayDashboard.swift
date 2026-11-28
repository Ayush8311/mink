import Foundation

public enum TodayModule: String, Codable, CaseIterable, Identifiable, Sendable {
    case progress = "Daily Progress"
    case upNext = "Up Next"
    case priorities = "Top Priorities"
    case tasks = "Today’s Tasks"
    case habits = "Today’s Habits"
    case focus = "Focus"
    case overdue = "Overdue Tasks"
    case appleEvents = "Apple Calendar"
    case timeline = "Daily Timeline"

    public var id: Self { self }
    public var symbol: String {
        switch self {
        case .progress: "chart.bar.xaxis"
        case .upNext: "clock.arrow.circlepath"
        case .priorities: "star"
        case .tasks: "checklist"
        case .habits: "leaf"
        case .focus: "timer"
        case .overdue: "exclamationmark.circle"
        case .appleEvents: "calendar"
        case .timeline: "clock"
        }
    }
}

public enum DashboardMode: String, CaseIterable, Identifiable, Sendable {
    case compact = "Compact Panel", expanded = "Expanded Panel", window = "Full Window"
    public var id: Self { self }
}

public struct DashboardLayout: Codable, Equatable, Sendable {
    public var order: [TodayModule]
    public var hidden: Set<TodayModule>

    public init(order: [TodayModule] = TodayModule.allCases, hidden: Set<TodayModule> = [.timeline]) {
        var seen = Set<TodayModule>()
        self.order = (order + TodayModule.allCases).filter { seen.insert($0).inserted }
        self.hidden = hidden
    }

    public var visible: [TodayModule] { order.filter { !hidden.contains($0) } }

    public func normalized() -> Self { DashboardLayout(order: order, hidden: hidden) }

    public func rows(wide: Bool) -> [[TodayModule]] {
        visible.reduce(into: [[TodayModule]]()) { groups, module in
            if wide, let last = groups.last, last.count == 1,
               Set(last + [module]) == [.tasks, .habits] {
                groups[groups.count - 1].append(module)
            } else { groups.append([module]) }
        }
    }
}

public enum TodayPriorityAction: Sendable {
    case add(String), remove(String), move(String, offset: Int)

    public func applying(to existing: [String], available: Set<String>) -> [String] {
        var seen = Set<String>()
        var values = existing.filter { available.contains($0) && seen.insert($0).inserted }.prefix(3).map { $0 }
        switch self {
        case .add(let id):
            if available.contains(id), !values.contains(id), values.count < 3 { values.append(id) }
        case .remove(let id):
            values.removeAll { $0 == id }
        case .move(let id, let offset):
            guard let index = values.firstIndex(of: id), [-1, 1].contains(offset), values.indices.contains(index + offset) else {
                return values
            }
            values.swapAt(index, index + offset)
        }
        return values
    }
}
