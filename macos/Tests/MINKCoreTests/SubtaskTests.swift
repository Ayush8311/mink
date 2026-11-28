import MINKCore
import Testing

@Suite struct SubtaskTests {
    @Test func checklistIsIndependentAndReplaysWithParentDeletion() async throws {
        let store = try MinkStore(path: ":memory:", seedDefaults: false, localOnly: true)
        let taskID = IDs.new(), first = IDs.new(), second = IDs.new()
        var fields = TaskFields(name: "Prepare")
        fields.subtasks = [SubtaskDraft(id: first, title: "Read"), SubtaskDraft(id: second, title: "Write")]
        try await store.addTask(id: taskID, fields)
        let before = try #require(try await store.task(taskID))
        #expect(before.subtasks.map(\.id) == [first, second])

        let changes = try await store.changeTasks([taskID], action: .completeSubtask(first, true))
        #expect(try await store.task(taskID)?.isDone == false)
        #expect(try await store.task(taskID)?.subtasks.map(\.isDone) == [true, false])
        _ = try await store.changeTasks([taskID], action: .completion(true))
        #expect(try await store.task(taskID)?.subtasks.map(\.isDone) == [true, false])

        let deleted = try await store.deleteTasks([taskID])
        #expect(try await store.snapshot().tasks.isEmpty)
        let restored = try await store.restoreDeletedTasks(deleted)
        #expect(restored == deleted)
        _ = try await store.changeTasks([taskID], action: .completion(false))
        try await store.replayTaskChanges(changes, undo: true)
        #expect(try await store.task(taskID) == before)
    }

    @Test func editingReordersAndRemovesWithoutChangingSurvivingIDs() async throws {
        let store = try MinkStore(path: ":memory:", seedDefaults: false)
        let id = IDs.new(), first = IDs.new(), second = IDs.new(), third = IDs.new()
        var fields = TaskFields(name: "Checklist")
        fields.subtasks = [SubtaskDraft(id: first, title: "A"), SubtaskDraft(id: second, title: "B"), SubtaskDraft(id: third, title: "C")]
        try await store.addTask(id: id, fields)
        fields.subtasks = [SubtaskDraft(id: third, title: "Edited"), SubtaskDraft(id: first, title: "A")]
        let changes = try await store.changeTasks([id], action: .edit(fields, reminders: nil))
        #expect(try await store.task(id)?.subtasks.map(\.title) == ["Edited", "A"])
        #expect(try await store.task(id)?.subtasks.map(\.id) == [third, first])
        try await store.replayTaskChanges(changes, undo: true)
        #expect(try await store.task(id)?.subtasks.map(\.id) == [first, second, third])
    }

    @Test func checklistSyncsAndSurvivesOlderTaskWrites() async throws {
        let server = FakeSupabase()
        let mac = try Device(server: server), other = try Device(server: server)
        try await mac.signIn("a@x.com")
        try await other.signIn("a@x.com")
        let id = IDs.new()
        var fields = TaskFields(name: "Prepare")
        fields.subtasks = [SubtaskDraft(title: "Read", isDone: true)]
        try await mac.store.addTask(id: id, fields)
        #expect(await mac.engine.sync() == .done)
        #expect(await other.engine.sync() == .done)

        try await other.store.updateTask(id, TaskFields(name: "Prepare again"))
        #expect(await other.engine.sync() == .done)
        #expect(await mac.engine.sync() == .done)
        let result = try #require(try await mac.store.task(id))
        #expect(result.name == "Prepare again")
        #expect(result.subtasks.first?.title == "Read")
        #expect(result.subtasks.first?.isDone == true)
    }
}
