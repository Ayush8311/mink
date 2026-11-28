import Foundation

public struct Subtask: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var taskID: String
    public var title: String
    public var order: Int
    public var createdAt: Int64
    public var updatedAt: Int64
    public var completedAt: Int64?

    public var isDone: Bool { completedAt != nil }
}

public struct SubtaskDraft: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var isDone: Bool

    public init(id: String = IDs.new(), title: String = "", isDone: Bool = false) {
        self.id = id
        self.title = title
        self.isDone = isDone
    }

    public init(_ subtask: Subtask) {
        self.init(id: subtask.id, title: subtask.title, isDone: subtask.isDone)
    }
}

public enum SubtaskChecklist {
    public static let limit = 100
    static let prefix = "taskChecklist_"

    static func key(_ taskID: String) -> String { TaskSettingKey.make(prefix, id: taskID) }

    static func decode(_ json: String?, taskID: String) -> [Subtask] {
        guard let json, let records = try? JSONDecoder().decode([Subtask].self, from: Data(json.utf8)) else { return [] }
        var seen = Set<String>()
        return records.sorted { ($0.order, $0.id) < ($1.order, $1.id) }.filter {
            $0.taskID == taskID && !$0.id.isEmpty && TaskRules.validateTaskName($0.title) == nil && seen.insert($0.id).inserted
        }.prefix(limit).map { $0 }
    }

    static func apply(_ drafts: [SubtaskDraft], to old: [Subtask], taskID: String, now: Int64) throws -> [Subtask] {
        guard drafts.count <= limit, Set(drafts.map(\.id)).count == drafts.count else { throw ChecklistError.invalid }
        let previous = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
        return try drafts.enumerated().map { order, draft in
            let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !draft.id.isEmpty, TaskRules.validateTaskName(title) == nil else { throw ChecklistError.invalid }
            if var item = previous[draft.id] {
                guard item.title != title || item.order != order || item.isDone != draft.isDone else { return item }
                item.title = title
                item.order = order
                item.completedAt = draft.isDone ? item.completedAt ?? now : nil
                item.updatedAt = max(now, item.updatedAt + 1)
                return item
            }
            return Subtask(id: draft.id, taskID: taskID, title: title, order: order,
                           createdAt: now, updatedAt: now, completedAt: draft.isDone ? now : nil)
        }
    }

    public enum ChecklistError: Error { case invalid, missingSubtask }
}
