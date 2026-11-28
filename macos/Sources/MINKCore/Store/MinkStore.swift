import Foundation

/// What a change touched, and whether it was made on this Mac (local changes are pushed).
public struct StoreChange: Sendable, Equatable {
    public enum Kind: Sendable { case habits, tasks, settings, all }
    public var kind: Kind
    public var local: Bool
}

/// Everything the interface shows, read in one go.
public struct Snapshot: Sendable, Equatable {
    public var ownerID: String?
    public var habits: [Habit] = []
    public var completions: Completions = [:]
    public var lists: [TaskList] = []
    public var tasks: [TaskItem] = []
    public var settings: AppSettings = AppSettings()
    public var priorityDay: String?
    public var todayPriorities: [String] = []
    public var focusSessions: [FocusSession] = []
    public var reminderConfigurations: [String: ReminderConfiguration] = [:]
    public init() {}
}

/// The local database and the only writer, like Android's `MinkRepository`. Every
/// change is one SQLite write marked `dirty` (the durable outbox the sync engine
/// pushes), so everything works offline and survives restarts. An actor, so no
/// disk work ever runs on the main thread.
public actor MinkStore {
    let db: SQLiteDB
    let clock: @Sendable () -> Int64
    let today: @Sendable () -> String
    private let localOnly: Bool
    private var batchingTaskChanges = false
    private var onChange: (@Sendable (StoreChange) -> Void)?

    public static let metaOwner = "owner.userId"
    public static let metaPristine = "pristine"

    /// Opens (or creates) the database. A new database starts with the default habits.
    public init(
        path: String,
        clock: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) },
        today: @escaping @Sendable () -> String = { Dates.todayKey() },
        seedDefaults: Bool = true,
        localOnly: Bool = false
    ) throws {
        let database = try SQLiteDB(path: path)
        let fresh = database.userVersion == 0
        try Self.migrate(database)
        if fresh && seedDefaults {
            try database.transaction {
                try Self.seedDefaults(database, today: today(), stamp: clock())
                try database.run("INSERT OR REPLACE INTO meta(key, value) VALUES (?, 'true')", .text(Self.metaPristine))
            }
        }
        db = database
        self.clock = clock
        self.today = today
        self.localOnly = localOnly
    }

    public func setOnChange(_ handler: @escaping @Sendable (StoreChange) -> Void) { onChange = handler }

    // MARK: Schema

    static func migrate(_ db: SQLiteDB) throws {
        if db.userVersion < 1 {
            try db.transaction {
                try db.exec("""
                CREATE TABLE IF NOT EXISTS habits (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, icon TEXT NOT NULL, emoji TEXT,
                  color TEXT NOT NULL, createdOn TEXT, schedule TEXT, position REAL NOT NULL, deleted INTEGER NOT NULL,
                  updatedAt INTEGER NOT NULL, dirty INTEGER NOT NULL);
                CREATE INDEX IF NOT EXISTS habits_dirty ON habits(dirty);
                CREATE TABLE IF NOT EXISTS completions (habitId TEXT NOT NULL, day TEXT NOT NULL, done INTEGER NOT NULL,
                  updatedAt INTEGER NOT NULL, dirty INTEGER NOT NULL, PRIMARY KEY (habitId, day));
                CREATE INDEX IF NOT EXISTS completions_dirty ON completions(dirty);
                CREATE TABLE IF NOT EXISTS task_lists (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, createdAt INTEGER NOT NULL,
                  position REAL NOT NULL, deleted INTEGER NOT NULL, updatedAt INTEGER NOT NULL, dirty INTEGER NOT NULL);
                CREATE INDEX IF NOT EXISTS task_lists_dirty ON task_lists(dirty);
                CREATE TABLE IF NOT EXISTS tasks (id TEXT PRIMARY KEY NOT NULL, listId TEXT, name TEXT NOT NULL, notes TEXT NOT NULL,
                  dueDate TEXT, dueTime TEXT, priority TEXT, completedAt INTEGER, createdAt INTEGER NOT NULL, position REAL NOT NULL,
                  deleted INTEGER NOT NULL, updatedAt INTEGER NOT NULL, dirty INTEGER NOT NULL);
                CREATE INDEX IF NOT EXISTS tasks_dirty ON tasks(dirty);
                CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL, updatedAt INTEGER NOT NULL, dirty INTEGER NOT NULL);
                CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL);
                """)
            }
            db.userVersion = 1
        }
        if db.userVersion < 2 {
            try db.transaction {
                try db.exec("ALTER TABLE task_lists ADD COLUMN color TEXT; PRAGMA user_version = 2;")
            }
        }
    }

    static func seedDefaults(_ db: SQLiteDB, today: String, stamp: Int64) throws {
        var position = (try db.query("SELECT COALESCE(MAX(position), -1) FROM habits") { $0.double(0) }.first ?? -1) + 1
        for (name, icon, color) in HabitOptions.defaultHabits {
            try writeHabit(db, HabitEntity(id: IDs.new(), name: name, icon: icon, emoji: nil, color: color, createdOn: today,
                                           schedule: nil, position: position, deleted: false, updatedAt: stamp, dirty: true))
            position += 1
        }
    }

    // MARK: Row access

    static let habitCols = "id, name, icon, emoji, color, createdOn, schedule, position, deleted, updatedAt, dirty"
    static func habit(_ r: SQLiteDB.Row) -> HabitEntity {
        HabitEntity(id: r.text(0), name: r.text(1), icon: r.text(2), emoji: r.textOrNil(3), color: r.text(4), createdOn: r.textOrNil(5),
                    schedule: r.textOrNil(6), position: r.double(7), deleted: r.bool(8), updatedAt: r.int64(9), dirty: r.bool(10))
    }
    static func writeHabit(_ db: SQLiteDB, _ h: HabitEntity) throws {
        try db.run("INSERT OR REPLACE INTO habits(\(habitCols)) VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                   .text(h.id), .text(h.name), .text(h.icon), .of(h.emoji), .text(h.color), .of(h.createdOn), .of(h.schedule),
                   .real(h.position), .of(h.deleted), .int(h.updatedAt), .of(h.dirty))
    }

    static let taskCols = "id, listId, name, notes, dueDate, dueTime, priority, completedAt, createdAt, position, deleted, updatedAt, dirty"
    static func task(_ r: SQLiteDB.Row) -> TaskEntity {
        TaskEntity(id: r.text(0), listId: r.textOrNil(1), name: r.text(2), notes: r.text(3), dueDate: r.textOrNil(4), dueTime: r.textOrNil(5),
                   priority: r.textOrNil(6), completedAt: r.int64OrNil(7), createdAt: r.int64(8), position: r.double(9),
                   deleted: r.bool(10), updatedAt: r.int64(11), dirty: r.bool(12))
    }
    static func writeTask(_ db: SQLiteDB, _ t: TaskEntity) throws {
        try db.run("INSERT OR REPLACE INTO tasks(\(taskCols)) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)",
                   .text(t.id), .of(t.listId), .text(t.name), .text(t.notes), .of(t.dueDate), .of(t.dueTime), .of(t.priority),
                   .of(t.completedAt), .int(t.createdAt), .real(t.position), .of(t.deleted), .int(t.updatedAt), .of(t.dirty))
    }

    static let listCols = "id, name, createdAt, position, deleted, updatedAt, dirty, color"
    static func list(_ r: SQLiteDB.Row) -> TaskListEntity {
        TaskListEntity(id: r.text(0), name: r.text(1), createdAt: r.int64(2), position: r.double(3), deleted: r.bool(4), updatedAt: r.int64(5), dirty: r.bool(6), color: r.textOrNil(7))
    }
    static func writeList(_ db: SQLiteDB, _ l: TaskListEntity) throws {
        try db.run("INSERT OR REPLACE INTO task_lists(\(listCols)) VALUES (?,?,?,?,?,?,?,?)",
                   .text(l.id), .text(l.name), .int(l.createdAt), .real(l.position), .of(l.deleted), .int(l.updatedAt), .of(l.dirty), .of(l.color))
    }

    static func completion(_ r: SQLiteDB.Row) -> CompletionEntity {
        CompletionEntity(habitId: r.text(0), day: r.text(1), done: r.bool(2), updatedAt: r.int64(3), dirty: r.bool(4))
    }
    static func writeCompletion(_ db: SQLiteDB, _ c: CompletionEntity) throws {
        try db.run("INSERT OR REPLACE INTO completions(habitId, day, done, updatedAt, dirty) VALUES (?,?,?,?,?)",
                   .text(c.habitId), .text(c.day), .of(c.done), .int(c.updatedAt), .of(c.dirty))
    }

    static func writeSetting(_ db: SQLiteDB, _ s: SettingEntity) throws {
        try db.run("INSERT OR REPLACE INTO settings(key, value, updatedAt, dirty) VALUES (?,?,?,?)", .text(s.key), .text(s.value), .int(s.updatedAt), .of(s.dirty))
    }

    func getHabit(_ id: String) throws -> HabitEntity? { try db.query("SELECT \(Self.habitCols) FROM habits WHERE id = ?", .text(id), map: Self.habit).first }
    func getTask(_ id: String) throws -> TaskEntity? { try db.query("SELECT \(Self.taskCols) FROM tasks WHERE id = ?", .text(id), map: Self.task).first }
    func getList(_ id: String) throws -> TaskListEntity? { try db.query("SELECT \(Self.listCols) FROM task_lists WHERE id = ?", .text(id), map: Self.list).first }
    func getCompletion(_ habitId: String, _ day: String) throws -> CompletionEntity? {
        try db.query("SELECT habitId, day, done, updatedAt, dirty FROM completions WHERE habitId = ? AND day = ?", .text(habitId), .text(day), map: Self.completion).first
    }
    func getSetting(_ key: String) throws -> SettingEntity? {
        try db.query("SELECT key, value, updatedAt, dirty FROM settings WHERE key = ?", .text(key)) {
            SettingEntity(key: $0.text(0), value: $0.text(1), updatedAt: $0.int64(2), dirty: $0.bool(3))
        }.first
    }

    func activeHabits() throws -> [HabitEntity] { try db.query("SELECT \(Self.habitCols) FROM habits WHERE deleted = 0 ORDER BY position, id", map: Self.habit) }
    func activeTasks() throws -> [TaskEntity] { try db.query("SELECT \(Self.taskCols) FROM tasks WHERE deleted = 0 ORDER BY position, createdAt, id", map: Self.task) }
    func activeLists() throws -> [TaskListEntity] { try db.query("SELECT \(Self.listCols) FROM task_lists WHERE deleted = 0 ORDER BY position, createdAt, id", map: Self.list) }
    func maxPosition(_ table: String) throws -> Double { try db.query("SELECT COALESCE(MAX(position), -1) FROM \(table)") { $0.double(0) }.first ?? -1 }

    // MARK: Reading

    public func snapshot() throws -> Snapshot {
        var s = Snapshot()
        s.ownerID = try meta(Self.metaOwner)
        let exceptions = Dictionary(uniqueKeysWithValues: try db.query("SELECT key, value FROM settings WHERE key GLOB 'habitExceptions_*'") {
            ($0.text(0), $0.text(1))
        })
        s.habits = try activeHabits().map { row in
            var habit = row.domain
            if !exceptions.isEmpty { habit.exceptions = HabitExceptions.decode(exceptions[HabitExceptions.key(row.id)]) }
            return habit
        }
        var completions: Completions = [:]
        for (h, d) in try db.query("SELECT habitId, day FROM completions WHERE done = 1", map: { ($0.text(0), $0.text(1)) }) {
            completions[h, default: []].insert(d)
        }
        s.completions = completions
        s.lists = try activeLists().map(\.domain)
        let listIds = Set(s.lists.map(\.id))
        // A task whose list is gone shows in no list (web: withValidList).
        let timing = Dictionary(uniqueKeysWithValues: try db.query("SELECT key, value FROM settings WHERE key GLOB 'taskTiming_*'") {
            ($0.text(0), TaskTiming.fromJSON($0.text(1)))
        })
        let checklists = Dictionary(uniqueKeysWithValues: try db.query("SELECT key, value FROM settings WHERE key GLOB 'taskChecklist_*'") {
            ($0.text(0), $0.text(1))
        })
        s.tasks = try activeTasks().map {
            var task = $0.domain
            if let list = task.listId, !listIds.contains(list) { task.listId = nil }
            if !timing.isEmpty { task.timing = timing[TaskTiming.key(task.id)] ?? .init() }
            if !checklists.isEmpty { task.subtasks = SubtaskChecklist.decode(checklists[SubtaskChecklist.key(task.id)], taskID: task.id) }
            return task
        }
        s.settings = try currentSettings()
        let decoder = JSONDecoder()
        for (key, value) in try db.query("SELECT key, value FROM settings WHERE key GLOB 'reminder.*'", map: { ($0.text(0), $0.text(1)) }) {
            s.reminderConfigurations[key] = try? decoder.decode(ReminderConfiguration.self, from: Data(value.utf8))
        }
        s.priorityDay = today()
        if let day = s.priorityDay { s.todayPriorities = try dailyPriorities(day) }
        s.focusSessions = try db.query("SELECT value FROM settings WHERE key GLOB 'focusSession_*'") {
            try? decoder.decode(FocusSession.self, from: Data($0.text(0).utf8))
        }.compactMap { $0 }.sorted { ($0.ended, $0.id) > ($1.ended, $1.id) }
        return s
    }

    public func currentSettings() throws -> AppSettings {
        var values: [String: String] = [:]
        for (k, v) in try db.query("SELECT key, value FROM settings", map: { ($0.text(0), $0.text(1)) }) { values[k] = v }
        return AppSettings.from(values)
    }

    public func task(_ id: String) throws -> TaskItem? {
        guard let row = try getTask(id), !row.deleted else { return nil }
        return try taskItem(row)
    }

    private func taskItem(_ row: TaskEntity) throws -> TaskItem {
        var item = row.domain
        item.timing = TaskTiming.fromJSON(try getSetting(TaskTiming.key(row.id))?.value)
        item.subtasks = try checklist(row.id)
        return item
    }

    // MARK: Stamping

    /// updatedAt for a change: now, but always after the row's previous version.
    func stamp(_ previous: Int64?) -> Int64 { max(clock(), (previous ?? 0) + 1) }

    private func touched(_ kind: StoreChange.Kind) throws {
        guard !batchingTaskChanges else { return }
        try db.run("INSERT OR REPLACE INTO meta(key, value) VALUES (?, 'false')", .text(Self.metaPristine))
        onChange?(StoreChange(kind: kind, local: true))
    }

    // MARK: Habits

    func normalise(_ f: HabitFields) -> HabitFields {
        HabitFields(name: String(f.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(HabitOptions.maxName)),
                    icon: HabitOptions.isIcon(f.icon) ? f.icon : HabitOptions.defaultIcon,
                    emoji: HabitOptions.isEmoji(f.emoji) ? f.emoji : nil,
                    color: HabitOptions.normalizeColor(f.color),
                    schedule: Schedule.normalize(f.schedule))
    }

    @discardableResult
    public func addHabit(_ fields: HabitFields, reminders: ReminderConfiguration? = nil) throws -> String? {
        let clean = normalise(fields)
        guard !clean.name.isEmpty else { return nil }
        let id = IDs.new()
        try db.transaction {
            try Self.writeHabit(db, HabitEntity(id: id, name: clean.name, icon: clean.icon, emoji: clean.emoji, color: clean.color,
                                                createdOn: today(), schedule: clean.schedule?.map(String.init).joined(separator: ","),
                                                position: try maxPosition("habits") + 1, deleted: false, updatedAt: stamp(nil), dirty: true))
            try writeReminders(reminders, id: id, habit: true)
        }
        try touched(.habits)
        return id
    }

    public func updateHabit(_ id: String, _ fields: HabitFields, reminders: ReminderConfiguration? = nil) throws {
        guard var h = try getHabit(id), !h.deleted else { return }
        let clean = normalise(fields)
        guard !clean.name.isEmpty else { return }
        h.name = clean.name; h.icon = clean.icon; h.emoji = clean.emoji; h.color = clean.color
        h.schedule = clean.schedule?.map(String.init).joined(separator: ",")
        h.updatedAt = stamp(h.updatedAt); h.dirty = true
        try db.transaction {
            try Self.writeHabit(db, h)
            try writeReminders(reminders, id: id, habit: true)
        }
        try touched(.habits)
    }

    public func createHabitForHistory(_ fields: HabitFields, reminders: ReminderConfiguration?) throws -> Habit? {
        guard let id = try addHabit(fields, reminders: reminders) else { return nil }
        return try getHabit(id)?.domain
    }

    public func replayHabitCreation(_ habit: Habit, undo: Bool) throws -> Habit {
        let result = try db.transaction {
            guard var row = try getHabit(habit.id), row.deleted != undo, row.domain == habit,
                  try habitExceptions(habit.id) == habit.exceptions else { throw TaskChangeError.conflict }
            if undo {
                let completed = try db.query("SELECT 1 FROM completions WHERE habitId = ? AND done = 1 LIMIT 1",
                                             .text(habit.id)) { $0.bool(0) }.first ?? false
                guard !completed else { throw TaskChangeError.conflict }
            } else if !localOnly {
                let id = IDs.new()
                if let old = try getSetting(ReminderConfiguration.key(habit.id, habit: true)) {
                    let key = ReminderConfiguration.key(id, habit: true)
                    try Self.writeSetting(db, SettingEntity(key: key, value: old.value, updatedAt: stamp(nil), dirty: true))
                }
                row.id = id
            }
            row.deleted = undo
            row.updatedAt = stamp(row.updatedAt)
            row.dirty = true
            try Self.writeHabit(db, row)
            return row.domain
        }
        try touched(.habits)
        return result
    }

    public struct HabitEdit: Sendable {
        let before: HabitEntity
        let after: HabitEntity
        let remindersBefore: ReminderConfiguration?
        let remindersAfter: ReminderConfiguration?
    }

    public func editHabitForHistory(_ id: String, _ fields: HabitFields, reminders: ReminderConfiguration?) throws -> HabitEdit? {
        guard let before = try getHabit(id), !before.deleted else { return nil }
        let remindersBefore = try reminders.map { _ in try reminderConfiguration(id, habit: true) }
        try updateHabit(id, fields, reminders: reminders)
        guard let after = try getHabit(id) else { return nil }
        let remindersAfter = try reminders.map { _ in try reminderConfiguration(id, habit: true) }
        guard before.domain != after.domain || remindersBefore != remindersAfter else { return nil }
        return HabitEdit(before: before, after: after,
                         remindersBefore: remindersBefore != remindersAfter ? remindersBefore : nil,
                         remindersAfter: remindersBefore != remindersAfter ? remindersAfter : nil)
    }

    public func replayHabitEdit(_ edit: HabitEdit, undo: Bool, replacementID: String? = nil) throws {
        var expected = undo ? edit.after : edit.before
        expected.id = replacementID ?? expected.id
        let expectedReminders = undo ? edit.remindersAfter : edit.remindersBefore
        var destination = undo ? edit.before : edit.after
        destination.id = expected.id
        try db.transaction {
            guard let current = try getHabit(expected.id), !current.deleted, current.domain == expected.domain else {
                throw TaskChangeError.conflict
            }
            if let expectedReminders, try reminderConfiguration(expected.id, habit: true) != expectedReminders {
                throw TaskChangeError.conflict
            }
            destination.updatedAt = stamp(current.updatedAt)
            destination.dirty = true
            try Self.writeHabit(db, destination)
            try writeReminders(undo ? edit.remindersBefore : edit.remindersAfter, id: expected.id, habit: true)
        }
        try touched(.habits)
    }

    /// Removes the habit; its check-ins stay recorded (hidden with it).
    public func deleteHabit(_ id: String) throws {
        guard var h = try getHabit(id), !h.deleted else { return }
        h.deleted = true; h.updatedAt = stamp(h.updatedAt); h.dirty = true
        try Self.writeHabit(db, h)
        try touched(.habits)
    }

    public func reorderHabits(_ orderedIds: [String]) throws {
        try db.transaction {
            let active = try activeHabits()
            let changes = Ordering.reorderSubset(active.map { ($0.id, $0.position) }, orderedIds)
            for var h in active where changes[h.id] != nil {
                h.position = changes[h.id]!; h.updatedAt = stamp(h.updatedAt); h.dirty = true
                try Self.writeHabit(db, h)
            }
        }
        try touched(.habits)
    }

    /// Sets one habit's check-in on one day. Future days can't be checked off.
    public func setCompletion(_ habitId: String, day: String, done: Bool) throws {
        guard day <= today(), let h = try getHabit(habitId), !h.deleted else { return }
        if done, try habitExceptions(habitId).isNeutral(day) { return }
        let current = try getCompletion(habitId, day)
        guard (current?.done ?? false) != done else { return }
        try Self.writeCompletion(db, CompletionEntity(habitId: habitId, day: day, done: done, updatedAt: stamp(current?.updatedAt), dirty: true))
        try touched(.habits)
    }

    /// Returns the prior state for a reversible check-in.
    public func changeCompletion(_ habitId: String, day: String, done: Bool) throws -> Bool? {
        guard Dates.isDateKey(day), day <= today(), let habit = try getHabit(habitId), !habit.deleted else { return nil }
        if done, try habitExceptions(habitId).isNeutral(day) { return nil }
        let previous = try getCompletion(habitId, day)?.done ?? false
        guard previous != done else { return nil }
        try setCompletion(habitId, day: day, done: done)
        return previous
    }

    public func replayCompletion(_ habitId: String, day: String, expected: Bool, done: Bool) throws {
        guard let habit = try getHabit(habitId), !habit.deleted,
              (try getCompletion(habitId, day)?.done ?? false) == expected,
              try changeCompletion(habitId, day: day, done: done) != nil else {
            throw TaskChangeError.conflict
        }
    }

    public func toggleCompletion(_ habitId: String, day: String) throws {
        let done = try getCompletion(habitId, day)?.done ?? false
        try setCompletion(habitId, day: day, done: !done)
    }

    public enum HabitOccurrenceAction: Sendable {
        case skip(day: String, note: String?)
        case unskip(day: String)
        case pause(until: String?)
        case resume
    }

    public struct HabitExceptionChange: Sendable {
        let habitID: String
        let before: HabitExceptions
        let after: HabitExceptions
    }

    public func changeHabitOccurrence(_ id: String, action: HabitOccurrenceAction) throws -> HabitExceptionChange? {
        guard let row = try getHabit(id), !row.deleted else { return nil }
        let today = today()
        let before = try habitExceptions(id)
        var after = before
        switch action {
        case .skip(let day, let note):
            guard Dates.isDateKey(day), day <= today, Schedule.isScheduled(row.domain.schedule, day),
                  row.createdOn.map({ day >= $0 }) ?? true, try getCompletion(id, day)?.done != true,
                  before.pause(on: day) == nil else { return nil }
            if row.createdOn == nil {
                let oldest = try db.query("SELECT MIN(day) FROM completions WHERE habitId = ? AND done = 1", .text(id)) {
                    $0.textOrNil(0)
                }.first ?? nil
                if let oldest, day < oldest { return nil }
            }
            after.skips[day] = .init(note: note)
        case .unskip(let day):
            after.skips.removeValue(forKey: day)
        case .pause(let resume):
            guard before.pause(on: today) == nil, resume.map({ Dates.isDateKey($0) && $0 > today }) ?? true else { return nil }
            after = .init(skips: before.skips, pauses: before.pauses + [.init(start: today, resume: resume)])
        case .resume:
            guard let index = before.pauses.firstIndex(where: { $0.contains(today) }) else { return nil }
            if before.pauses[index].start == today { after.pauses.remove(at: index) }
            else { after.pauses[index].resume = today }
        }
        guard after != before else { return nil }
        try writeHabitExceptions(after, id: id)
        return HabitExceptionChange(habitID: id, before: before, after: after)
    }

    public func replayHabitOccurrence(_ change: HabitExceptionChange, undo: Bool, replacementID: String? = nil) throws {
        let id = replacementID ?? change.habitID
        let expected = undo ? change.after : change.before
        guard let habit = try getHabit(id), !habit.deleted,
              try habitExceptions(id) == expected else {
            throw TaskChangeError.conflict
        }
        try writeHabitExceptions(undo ? change.before : change.after, id: id)
    }

    private func habitExceptions(_ id: String) throws -> HabitExceptions {
        HabitExceptions.decode(try getSetting(HabitExceptions.key(id))?.value)
    }

    private func writeHabitExceptions(_ value: HabitExceptions, id: String) throws {
        let key = HabitExceptions.key(id)
        let current = try getSetting(key)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(value), as: UTF8.self)
        try Self.writeSetting(db, SettingEntity(key: key, value: json, updatedAt: stamp(current?.updatedAt), dirty: true))
        try touched(.habits)
    }

    // MARK: Tasks

    private func listExists(_ id: String) throws -> Bool { try getList(id).map { !$0.deleted } ?? false }

    /// `id` is fixed when the editor opens, so submitting twice can't add a second copy.
    @discardableResult
    public func addTask(id: String, _ fields: TaskFields, reminders: ReminderConfiguration? = nil) throws -> Bool {
        let clean = TaskRules.normalise(fields)
        guard !clean.name.isEmpty else { return false }
        let added: Bool = try db.transaction {
            if try getTask(id) != nil { return false }
            let listId = try clean.listId.flatMap { try listExists($0) ? $0 : nil }
            try Self.writeTask(db, TaskEntity(id: id, listId: listId, name: clean.name, notes: clean.notes, dueDate: clean.dueDate,
                                              dueTime: clean.dueTime, priority: clean.priority?.rawValue, completedAt: nil, createdAt: clock(),
                                              position: try maxPosition("tasks") + 1, deleted: false, updatedAt: stamp(nil), dirty: true))
            try writeReminders(reminders, id: id, habit: false)
            try writeTaskTiming(fields.timing, id: id)
            try editChecklist(fields.subtasks, id: id)
            return true
        }
        if added { try touched(.tasks) }
        return added
    }

    public func createTaskForHistory(id: String, _ fields: TaskFields, reminders: ReminderConfiguration?) throws -> TaskItem? {
        guard try addTask(id: id, fields, reminders: reminders) else { return nil }
        return try task(id)
    }

    public func updateTask(_ id: String, _ fields: TaskFields, reminders: ReminderConfiguration? = nil) throws {
        guard var t = try getTask(id), !t.deleted else { return }
        let original = t
        let clean = TaskRules.normalise(fields)
        guard !clean.name.isEmpty else { return }
        t.listId = try clean.listId.flatMap { try listExists($0) ? $0 : nil }
        t.name = clean.name; t.notes = clean.notes; t.dueDate = clean.dueDate; t.dueTime = clean.dueTime
        t.priority = clean.priority?.rawValue
        let changed = t != original
        let metadataChanged = try db.transaction {
            if changed {
                t.updatedAt = stamp(t.updatedAt)
                t.dirty = true
                try Self.writeTask(db, t)
            }
            let remindersChanged = try writeReminders(reminders, id: id, habit: false)
            let timingChanged = try writeTaskTiming(fields.timing, id: id)
            let checklistChanged = try editChecklist(fields.subtasks, id: id)
            return remindersChanged || timingChanged || checklistChanged
        }
        if changed || metadataChanged { try touched(.tasks) }
    }

    public enum TaskScheduleDestination: Sendable {
        case day(String)
        case allDay(String)
        case timed(day: String, time: String)
        case unscheduled
    }

    public func postponeTask(_ id: String, to day: String) throws {
        try moveTaskSchedule(id, to: .day(day))
    }

    /// Changes the schedule on the existing row and retains the reminder configuration.
    @discardableResult
    public func moveTaskSchedule(_ id: String, to destination: TaskScheduleDestination) throws -> TaskItem? {
        guard var task = try getTask(id), !task.deleted else { return nil }
        let previous = task.domain
        let day: String?
        let time: String?
        switch destination {
        case .day(let date):
            (day, time) = (date, task.dueTime)
        case .allDay(let date):
            (day, time) = (date, nil)
        case .timed(let date, let clock):
            guard TaskRules.isTime(clock) else { return nil }
            (day, time) = (date, clock)
        case .unscheduled:
            (day, time) = (nil, nil)
        }
        if let day, !Dates.isDateKey(day) { return nil }
        guard task.dueDate != day || task.dueTime != time else { return nil }
        task.dueDate = day
        task.dueTime = time
        task.updatedAt = stamp(task.updatedAt)
        task.dirty = true
        try Self.writeTask(db, task)
        try touched(.tasks)
        return previous
    }

    @discardableResult
    public func moveTask(_ id: String, toList listID: String?) throws -> TaskItem? {
        if let listID, try !listExists(listID) { return nil }
        guard var task = try getTask(id), !task.deleted, task.listId != listID else { return nil }
        let previous = task.domain
        task.listId = listID
        task.updatedAt = stamp(task.updatedAt)
        task.dirty = true
        try Self.writeTask(db, task)
        try touched(.tasks)
        return previous
    }

    public enum TaskChangeError: Error {
        case taskUnavailable, listUnavailable, invalidSchedule, mixedSchedule, incompatibleReminders, conflict
    }

    public enum TaskChangeAction: Sendable {
        case completion(Bool)
        case list(String?)
        case schedule(TaskScheduleDestination)
        case shiftSchedule(anchor: String, day: String, time: String)
        case previewedSchedule([TaskScheduleProposal])
        case priority(Priority?)
        case edit(TaskFields, reminders: ReminderConfiguration?)
        case reminders(ReminderConfiguration)
        case completeSubtask(String, Bool)
    }

    public struct TaskChange: Sendable {
        let before: TaskItem
        let after: TaskItem
        let remindersBefore: ReminderConfiguration?
        let remindersAfter: ReminderConfiguration?
    }

    /// Validates the entire selection before applying any changes.
    public func changeTasks(_ ids: Set<String>, action: TaskChangeAction) throws -> [TaskChange] {
        let changes = try db.transaction {
            batchingTaskChanges = true
            defer { batchingTaskChanges = false }
            let originals = try ids.sorted().map { id in
                guard let task = try self.task(id) else { throw TaskChangeError.taskUnavailable }
                return task
            }
            var minuteShift: Int?
            var proposals: [String: TaskScheduleProposal] = [:]
            switch action {
            case .previewedSchedule(let proposed):
                guard Set(proposed.map(\.id)) == ids && proposed.count == originals.count else { throw TaskChangeError.conflict }
                proposals = Dictionary(uniqueKeysWithValues: proposed.map { ($0.id, $0) })
                for item in originals {
                    guard let preview = proposals[item.id], item.dueDate == preview.fromDay, item.dueTime == preview.fromTime,
                          Dates.isDateKey(preview.day), preview.time.map(TaskRules.isTime) ?? true else {
                        throw TaskChangeError.conflict
                    }
                }
            case .shiftSchedule(let anchor, let day, let time):
                guard Dates.isDateKey(day), TaskRules.isTime(time) else { throw TaskChangeError.invalidSchedule }
                guard let task = originals.first(where: { $0.id == anchor }),
                      let oldDay = task.dueDate, let oldTime = task.dueTime,
                      originals.allSatisfy({ $0.dueDate != nil && $0.dueTime != nil }) else {
                    throw TaskChangeError.mixedSchedule
                }
                minuteShift = (Dates.number(day) - Dates.number(oldDay)) * 1440
                    + TaskCalendar.minutes(time) - TaskCalendar.minutes(oldTime)
            case .reminders(let configuration):
                let needsTime = configuration.enabled && configuration.reminders.contains { $0.kind != .absolute }
                if needsTime && originals.contains(where: { $0.dueDate == nil || $0.dueTime == nil }) {
                    throw TaskChangeError.incompatibleReminders
                }
            case .list(let id):
                if let id, try !listExists(id) { throw TaskChangeError.listUnavailable }
            case .schedule(let destination):
                switch destination {
                case .day(let day), .allDay(let day):
                    guard Dates.isDateKey(day) else { throw TaskChangeError.invalidSchedule }
                case .timed(let day, let time):
                    guard Dates.isDateKey(day), TaskRules.isTime(time) else { throw TaskChangeError.invalidSchedule }
                case .unscheduled: break
                }
            default: break
            }
            return try originals.compactMap { original -> TaskChange? in
                let remindersBefore: ReminderConfiguration?
                switch action {
                case .edit(_, .some), .reminders: remindersBefore = try reminderConfiguration(original.id, habit: false)
                default: remindersBefore = nil
                }
                switch action {
                case .edit(let fields, let reminders):
                    let clean = TaskRules.normalise(fields)
                    if let list = clean.listId, try !listExists(list) { throw TaskChangeError.listUnavailable }
                    try updateTask(original.id, fields, reminders: reminders)
                case .completeSubtask(let id, let done):
                    var drafts = original.subtasks.map(SubtaskDraft.init)
                    guard let index = drafts.firstIndex(where: { $0.id == id }) else {
                        throw SubtaskChecklist.ChecklistError.missingSubtask
                    }
                    drafts[index].isDone = done
                    try editChecklist(drafts, id: original.id)
                case .reminders(let configuration): try writeReminders(configuration, id: original.id, habit: false)
                case .completion(let done): try setTaskCompleted(original.id, done)
                case .list(let id): try moveTask(original.id, toList: id)
                case .schedule(let destination): try moveTaskSchedule(original.id, to: destination)
                case .shiftSchedule:
                    guard let day = original.dueDate, let time = original.dueTime, let minuteShift else {
                        throw TaskChangeError.mixedSchedule
                    }
                    guard let shifted = TaskCalendar.shifted(day: day, time: time, by: minuteShift) else {
                        throw TaskChangeError.invalidSchedule
                    }
                    try moveTaskSchedule(original.id, to: .timed(day: shifted.day, time: shifted.time))
                case .previewedSchedule:
                    guard let preview = proposals[original.id] else { throw TaskChangeError.conflict }
                    let destination: TaskScheduleDestination = preview.time.map { .timed(day: preview.day, time: $0) } ?? .allDay(preview.day)
                    try moveTaskSchedule(original.id, to: destination)
                case .priority(let priority):
                    guard var row = try getTask(original.id), original.priority != priority else { return nil }
                    row.priority = priority?.rawValue
                    row.updatedAt = stamp(row.updatedAt)
                    row.dirty = true
                    try Self.writeTask(db, row)
                    try touched(.tasks)
                }
                let remindersAfter = try remindersBefore.map { _ in try reminderConfiguration(original.id, habit: false) }
                guard let updated = try task(original.id), original != updated || remindersBefore != remindersAfter else { return nil }
                let changedReminders = remindersBefore != remindersAfter
                return TaskChange(before: original, after: updated,
                                  remindersBefore: changedReminders ? remindersBefore : nil,
                                  remindersAfter: changedReminders ? remindersAfter : nil)
            }
        }
        if !changes.isEmpty { try touched(.tasks) }
        return changes
    }

    /// A changed task blocks replay of the entire group. Acknowledging a sync push only
    /// changes metadata, so it does not invalidate the operation.
    public func replayTaskChanges(_ changes: [TaskChange], undo: Bool, replacementIDs: [String: String] = [:]) throws {
        func resolve(_ task: TaskItem) -> TaskItem {
            var task = task
            if let replacement = replacementIDs[task.id] {
                task.id = replacement
                task.subtasks = task.subtasks.map { item in
                    var item = item
                    item.taskID = replacement
                    return item
                }
            }
            return task
        }
        try db.transaction {
            for change in changes {
                let expected = resolve(undo ? change.after : change.before)
                guard try task(expected.id) == expected else { throw TaskChangeError.conflict }
                if let reminders = undo ? change.remindersAfter : change.remindersBefore {
                    guard try reminderConfiguration(expected.id, habit: false) == reminders else { throw TaskChangeError.conflict }
                }
                let destination = resolve(undo ? change.before : change.after)
                if let list = destination.listId, try !listExists(list) { throw TaskChangeError.listUnavailable }
            }
            for change in changes {
                let destination = resolve(undo ? change.before : change.after)
                guard var row = try getTask(destination.id) else { throw TaskChangeError.taskUnavailable }
                row.listId = destination.listId
                row.name = destination.name
                row.notes = destination.notes
                row.dueDate = destination.dueDate
                row.dueTime = destination.dueTime
                row.priority = destination.priority?.rawValue
                row.completedAt = destination.completedAt
                row.updatedAt = stamp(row.updatedAt)
                row.dirty = true
                try Self.writeTask(db, row)
                if destination.timing != (undo ? change.after.timing : change.before.timing) {
                    try writeTaskTiming(destination.timing, id: destination.id)
                }
                if destination.subtasks != (undo ? change.after.subtasks : change.before.subtasks) {
                    try writeChecklist(destination.subtasks, id: destination.id)
                }
                if let reminders = undo ? change.remindersBefore : change.remindersAfter {
                    try writeReminders(reminders, id: destination.id, habit: false)
                }
            }
        }
        if !changes.isEmpty { try touched(.tasks) }
    }

    /// Completing stamps completedAt (the retention clock); reopening clears it.
    public func setTaskCompleted(_ id: String, _ completed: Bool) throws {
        guard var t = try getTask(id), !t.deleted, (t.completedAt != nil) != completed else { return }
        t.completedAt = completed ? clock() : nil; t.updatedAt = stamp(t.updatedAt); t.dirty = true
        try Self.writeTask(db, t)
        try touched(.tasks)
    }

    /// Returns the deleted task, for Undo.
    @discardableResult
    public func deleteTask(_ id: String) throws -> TaskItem? {
        guard var t = try getTask(id), !t.deleted else { return nil }
        let before = try taskItem(t)
        t.deleted = true; t.updatedAt = stamp(t.updatedAt); t.dirty = true
        try Self.writeTask(db, t)
        try touched(.tasks)
        return before
    }

    /// Deletes all selected tasks as one write. Replay of a deletion requires the
    /// restored tasks to still match their recorded state.
    public func deleteTasks(_ ids: Set<String>, expected: [TaskItem]? = nil) throws -> [TaskItem] {
        let originals = try db.transaction {
            batchingTaskChanges = true
            defer { batchingTaskChanges = false }
            let items = try ids.sorted().map { id in
                guard let task = try self.task(id) else { throw TaskChangeError.taskUnavailable }
                return task
            }
            if let expected, Set(expected) != Set(items) { throw TaskChangeError.conflict }
            for task in items { try deleteTask(task.id) }
            return items
        }
        if !originals.isEmpty { try touched(.tasks) }
        return originals
    }

    public func restoreDeletedTasks(_ originals: [TaskItem]) throws -> [TaskItem] {
        let restored = try db.transaction {
            batchingTaskChanges = true
            defer { batchingTaskChanges = false }
            return try originals.map { task -> TaskItem in
                guard var row = try getTask(task.id), row.deleted, try taskItem(row) == task else {
                    throw TaskChangeError.conflict
                }
                if let list = task.listId, try !listExists(list) { throw TaskChangeError.listUnavailable }
                let id: String
                if localOnly {
                    row.deleted = false
                    row.updatedAt = stamp(row.updatedAt)
                    row.dirty = true
                    try Self.writeTask(db, row)
                    id = task.id
                } else {
                    id = try restoreTask(task)
                }
                guard let item = try self.task(id) else { throw TaskChangeError.conflict }
                return item
            }
        }
        if !restored.isEmpty { try touched(.tasks) }
        return restored
    }

    /// Undo of a deletion: deletions are permanent once synced, so the task comes back
    /// as a copy with a new id, in the same place, with the same content and completion.
    @discardableResult
    public func restoreTask(_ task: TaskItem) throws -> String {
        let id = IDs.new()
        try db.transaction {
            let listId = try task.listId.flatMap { try listExists($0) ? $0 : nil }
            try Self.writeTask(db, TaskEntity(id: id, listId: listId, name: task.name, notes: task.notes, dueDate: task.dueDate, dueTime: task.dueTime,
                                              priority: task.priority?.rawValue, completedAt: task.completedAt, createdAt: task.createdAt,
                                              position: task.position, deleted: false, updatedAt: stamp(nil), dirty: true))
            try writeTaskTiming(task.timing, id: id)
            let children = task.subtasks.map { item in
                var item = item
                item.taskID = id
                return item
            }
            try writeChecklist(children, id: id)
            if let old = try getSetting(ReminderConfiguration.key(task.id, habit: false)) {
                try Self.writeSetting(db, SettingEntity(key: ReminderConfiguration.key(id, habit: false),
                                                        value: old.value, updatedAt: stamp(nil), dirty: true))
            }
        }
        try touched(.tasks)
        return id
    }

    /// Deletes completed tasks only (optionally only those in `ids`); returns how many.
    @discardableResult
    public func clearCompletedTasks(_ ids: Set<String>? = nil) throws -> Int {
        let count: Int = try db.transaction {
            var n = 0
            for var t in try db.query("SELECT \(Self.taskCols) FROM tasks WHERE deleted = 0 AND completedAt IS NOT NULL", map: Self.task) where ids?.contains(t.id) ?? true {
                t.deleted = true; t.updatedAt = stamp(t.updatedAt); t.dirty = true
                try Self.writeTask(db, t)
                n += 1
            }
            return n
        }
        if count > 0 { try touched(.tasks) }
        return count
    }

    /// `orderedIds` in their new order; tasks not named keep their places.
    public func reorderTasks(_ orderedIds: [String]) throws {
        try db.transaction {
            let active = try activeTasks()
            let changes = Ordering.reorderSubset(active.map { ($0.id, $0.position) }, orderedIds)
            for var t in active where changes[t.id] != nil {
                t.position = changes[t.id]!; t.updatedAt = stamp(t.updatedAt); t.dirty = true
                try Self.writeTask(db, t)
            }
        }
        try touched(.tasks)
    }

    // MARK: Task lists

    @discardableResult
    public func addTaskList(_ name: String) throws -> String? {
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TaskRules.maxListName))
        guard !clean.isEmpty else { return nil }
        let id = IDs.new()
        try Self.writeList(db, TaskListEntity(id: id, name: clean, createdAt: clock(), position: try maxPosition("task_lists") + 1,
                                              deleted: false, updatedAt: stamp(nil), dirty: true))
        try touched(.tasks)
        return id
    }

    public func renameTaskList(_ id: String, _ name: String) throws {
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TaskRules.maxListName))
        guard !clean.isEmpty, var l = try getList(id), !l.deleted else { return }
        l.name = clean; l.updatedAt = stamp(l.updatedAt); l.dirty = true
        try Self.writeList(db, l)
        try touched(.tasks)
    }

    public func setTaskListColor(_ id: String, _ color: String) throws {
        guard color.utf8.count == 7, color.hasPrefix("#"),
              color.dropFirst().utf8.allSatisfy({ "0123456789abcdefABCDEF".utf8.contains($0) }),
              var list = try getList(id), !list.deleted, list.color != color else { return }
        list.color = color
        list.updatedAt = stamp(list.updatedAt)
        list.dirty = true
        try Self.writeList(db, list)
        try touched(.tasks)
    }

    /// The list goes. By default its tasks stay, in no list (General Tasks), like Android
    /// and the web; with `deletingTasks` they are deleted (tombstoned) with it, in the same
    /// transaction.
    public func deleteTaskList(_ id: String, deletingTasks: Bool = false) throws {
        try db.transaction {
            guard var l = try getList(id) else { return }
            for var t in try db.query("SELECT \(Self.taskCols) FROM tasks WHERE deleted = 0 AND listId = ?", .text(id), map: Self.task) {
                if deletingTasks { t.deleted = true } else { t.listId = nil }
                t.updatedAt = stamp(t.updatedAt); t.dirty = true
                try Self.writeTask(db, t)
            }
            l.deleted = true; l.updatedAt = stamp(l.updatedAt); l.dirty = true
            try Self.writeList(db, l)
        }
        try touched(.tasks)
    }

    public struct TaskListChange: Sendable {
        let before: TaskListEntity
        let after: TaskListEntity
        let affected: [TaskEntity]
        let deletingTasks: Bool
    }

    public func createTaskListForHistory(_ name: String) throws -> (id: String, change: TaskListChange?)? {
        guard let id = try addTaskList(name), let created = try getList(id) else { return nil }
        guard localOnly else { return (id, nil) }
        var deleted = created
        deleted.deleted = true
        return (id, TaskListChange(before: deleted, after: created, affected: [], deletingTasks: false))
    }

    public func deleteTaskListForHistory(_ id: String, deletingTasks: Bool) throws -> TaskListChange? {
        guard let before = try getList(id), !before.deleted else { return nil }
        let affected = localOnly ? try activeTasks().filter { $0.listId == id } : []
        try deleteTaskList(id, deletingTasks: deletingTasks)
        guard localOnly, let after = try getList(id) else { return nil }
        return TaskListChange(before: before, after: after, affected: affected, deletingTasks: deletingTasks)
    }

    public func editTaskListForHistory(_ id: String, name: String? = nil, color: String? = nil) throws -> TaskListChange? {
        guard let before = try getList(id), !before.deleted else { return nil }
        if let name { try renameTaskList(id, name) }
        if let color { try setTaskListColor(id, color) }
        guard let after = try getList(id), before.domain != after.domain else { return nil }
        return TaskListChange(before: before, after: after, affected: [], deletingTasks: false)
    }

    public func replayTaskListChange(_ change: TaskListChange, undo: Bool) throws {
        let expected = undo ? change.after : change.before
        var destination = undo ? change.before : change.after
        try db.transaction {
            guard let current = try getList(expected.id),
                  current.deleted == expected.deleted, current.domain == expected.domain else {
                throw TaskChangeError.conflict
            }
            if expected.deleted != destination.deleted {
                guard localOnly else { throw TaskChangeError.conflict }
                if destination.deleted {
                    let remaining = try activeTasks().filter { $0.listId == expected.id }
                    guard Set(remaining.map(\.id)) == Set(change.affected.map(\.id)) else { throw TaskChangeError.conflict }
                }
                for original in change.affected {
                    var removed = original
                    if change.deletingTasks { removed.deleted = true } else { removed.listId = nil }
                    let expectedTask = undo ? removed : original
                    var destinationTask = undo ? original : removed
                    guard let currentTask = try getTask(original.id), currentTask.deleted == expectedTask.deleted,
                          currentTask.domain == expectedTask.domain else { throw TaskChangeError.conflict }
                    destinationTask.updatedAt = stamp(currentTask.updatedAt)
                    destinationTask.dirty = true
                    try Self.writeTask(db, destinationTask)
                }
            }
            destination.updatedAt = stamp(current.updatedAt)
            destination.dirty = true
            try Self.writeList(db, destination)
        }
        try touched(.tasks)
    }

    public func reorderTaskLists(_ orderedIds: [String]) throws {
        try db.transaction {
            let active = try activeLists()
            let changes = Ordering.reorderSubset(active.map { ($0.id, $0.position) }, orderedIds)
            for var l in active where changes[l.id] != nil {
                l.position = changes[l.id]!; l.updatedAt = stamp(l.updatedAt); l.dirty = true
                try Self.writeList(db, l)
            }
        }
        try touched(.tasks)
    }

    public func replayTaskListOrder(expected: [String], order: [String]) throws {
        guard try activeLists().map(\.id) == expected else { throw TaskChangeError.conflict }
        try reorderTaskLists(order)
    }

    // MARK: Settings

    private func checklist(_ id: String) throws -> [Subtask] {
        SubtaskChecklist.decode(try getSetting(SubtaskChecklist.key(id))?.value, taskID: id)
    }

    @discardableResult
    private func editChecklist(_ drafts: [SubtaskDraft]?, id: String) throws -> Bool {
        guard let drafts else { return false }
        return try writeChecklist(SubtaskChecklist.apply(drafts, to: checklist(id), taskID: id, now: clock()), id: id)
    }

    @discardableResult
    private func writeChecklist(_ items: [Subtask], id: String) throws -> Bool {
        let key = SubtaskChecklist.key(id)
        let current = try getSetting(key)
        guard SubtaskChecklist.decode(current?.value, taskID: id) != items else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let value = String(decoding: try encoder.encode(items), as: UTF8.self)
        try Self.writeSetting(db, SettingEntity(key: key, value: value, updatedAt: stamp(current?.updatedAt), dirty: true))
        return true
    }

    @discardableResult
    private func writeTaskTiming(_ timing: TaskTiming?, id: String) throws -> Bool {
        guard let timing else { return false }
        let clean = TaskTiming(scheduledMinutes: timing.scheduledMinutes, effortMinutes: timing.effortMinutes)
        let key = TaskTiming.key(id)
        let current = try getSetting(key)
        guard TaskTiming.fromJSON(current?.value) != clean else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let value = String(decoding: try encoder.encode(clean), as: UTF8.self)
        try Self.writeSetting(db, SettingEntity(key: key, value: value, updatedAt: stamp(current?.updatedAt), dirty: true))
        return true
    }

    private func reminderConfiguration(_ id: String, habit: Bool) throws -> ReminderConfiguration {
        let key = ReminderConfiguration.key(id, habit: habit)
        guard let value = try getSetting(key)?.value else { return .init() }
        return (try? JSONDecoder().decode(ReminderConfiguration.self, from: Data(value.utf8))) ?? .init()
    }

    @discardableResult
    private func writeReminders(_ configuration: ReminderConfiguration?, id: String, habit: Bool) throws -> Bool {
        guard let configuration else { return false }
        let key = ReminderConfiguration.key(id, habit: habit)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let value = String(decoding: try encoder.encode(configuration), as: UTF8.self)
        let current = try getSetting(key)
        guard current?.value != value, configuration.enabled || current != nil else { return false }
        try Self.writeSetting(db, SettingEntity(key: key, value: value, updatedAt: stamp(current?.updatedAt), dirty: true))
        return true
    }

    /// `json` is the JSON value (e.g. `"\"2d\""` or `"true"`).
    public func setSetting(_ key: String, json: String) throws {
        let current = try getSetting(key)
        guard current?.value != json else { return }
        try Self.writeSetting(db, SettingEntity(key: key, value: json, updatedAt: stamp(current?.updatedAt), dirty: true))
        onChange?(StoreChange(kind: .settings, local: true))
    }

    public enum ReminderCompletion: Sendable {
        case tasks([TaskChange])
        case habit(id: String, day: String)
    }

    public func completeReminder(_ target: ReminderDestination, expectedOwner: String?, actionID: String? = nil) throws -> ReminderCompletion? {
        try db.transaction {
            guard try meta(Self.metaOwner) == expectedOwner else { return nil }
            let actionKey = actionID.map { TaskSettingKey.make("notificationAction_", id: $0) }
            if let actionKey {
                if try meta(actionKey) != nil { return nil }
                try putMeta(actionKey, String(clock()))
                try db.run("DELETE FROM meta WHERE key GLOB 'notificationAction_*' AND CAST(value AS INTEGER) < ?",
                           .int(clock() - 30 * 86_400_000))
            }
            let result: ReminderCompletion
            switch target.kind {
            case .task:
                guard let item = try task(target.id), !item.isDone else { return nil }
                result = .tasks(try changeTasks([item.id], action: .completion(true)))
            case .habit:
                guard let day = target.day, Dates.isDateKey(day), day <= today(),
                      let row = try getHabit(target.id), !row.deleted else { return nil }
                var habit = row.domain
                habit.exceptions = try habitExceptions(habit.id)
                guard Stats.isApplicable(habit, [:], day),
                      try changeCompletion(habit.id, day: day, done: true) != nil else { return nil }
                result = .habit(id: habit.id, day: day)
            }
            return result
        }
    }

    private func priorityKey(_ day: String) -> String { TaskSettingKey.make("todayPriorities_", id: day) }

    private func dailyPriorities(_ day: String) throws -> [String] {
        guard let json = try getSetting(priorityKey(day))?.value,
              let ids = try? JSONDecoder().decode([String].self, from: Data(json.utf8)) else { return [] }
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }.prefix(3).map { $0 }
    }

    public func updateTodayPriorities(_ day: String, action: TodayPriorityAction) throws {
        guard Dates.isDateKey(day), day == today() else { return }
        let existing = try dailyPriorities(day)
        let result = action.applying(to: existing, available: Set(try activeTasks().map(\.id)))
        guard result != existing else { return }
        let json = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
        try setSetting(priorityKey(day), json: json)
    }

    /// A saved session is immutable and keyed by its ID. Replaying after a crash or
    /// reconnect leaves the history and outbox unchanged.
    public func recordFocusSession(_ session: FocusSession, expectedOwner: String?) throws {
        guard try meta(Self.metaOwner) == expectedOwner else { throw FocusWriteError.accountChanged }
        let key = FocusSession.key(session.id)
        guard try getSetting(key) == nil, session.activeSeconds > 0 else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(session), as: UTF8.self)
        try Self.writeSetting(db, SettingEntity(key: key, value: json, updatedAt: stamp(nil), dirty: true))
        try touched(.settings)
    }

    public enum FocusWriteError: Error { case accountChanged }

    // MARK: Retention

    /// Deletes completed tasks past the retention period (default 48 h after completion).
    /// Idempotent and safe on every device: it only tombstones tasks that are completed
    /// now, re-read inside the transaction. Returns how many tasks were deleted.
    @discardableResult
    public func applyRetention() throws -> Int { try retention().deleted }

    /// Retention, also saying whether it recorded `retentionSince` (a change to push).
    func retention() throws -> (deleted: Int, wroteSetting: Bool) {
        let settings = try currentSettings()
        guard settings.taskRetention != .never else { return (0, false) }
        let since: Int64
        let wrote = settings.retentionSince == nil
        if let s = settings.retentionSince { since = s } else {
            since = clock()
            try setSetting(AppSettings.retentionSinceKey, json: String(since))
        }
        let now = clock()
        let count: Int = try db.transaction {
            var n = 0
            for var t in try db.query("SELECT \(Self.taskCols) FROM tasks WHERE deleted = 0 AND completedAt IS NOT NULL", map: Self.task)
            where TaskRules.isExpired(t.domain, retention: settings.taskRetention, retentionSince: since, now: now) {
                t.deleted = true; t.updatedAt = stamp(t.updatedAt); t.dirty = true
                try Self.writeTask(db, t)
                n += 1
            }
            return n
        }
        if count > 0 { onChange?(StoreChange(kind: .tasks, local: true)) }
        return (count, wrote)
    }

    // MARK: Device copy

    public func meta(_ key: String) throws -> String? { try db.query("SELECT value FROM meta WHERE key = ?", .text(key)) { $0.text(0) }.first }
    public func putMeta(_ key: String, _ value: String) throws { try db.run("INSERT OR REPLACE INTO meta(key, value) VALUES (?, ?)", .text(key), .text(value)) }
    public func removeMeta(_ key: String) throws { try db.run("DELETE FROM meta WHERE key = ?", .text(key)) }

    public func pendingChanges() throws -> Int {
        try ["habits", "completions", "task_lists", "tasks", "settings"].reduce(0) { sum, t in
            sum + (try db.query("SELECT COUNT(*) FROM \(t) WHERE dirty = 1") { $0.int(0) }.first ?? 0)
        }
    }

    /// True while the only data is the untouched default habits of a new installation.
    public func isPristine() throws -> Bool { try meta(Self.metaPristine) == "true" }

    /// Removes every habit, task, list, check-in and setting here (account switch, sign-out).
    public func wipeLocalData() throws {
        try db.transaction {
            try db.exec("DELETE FROM habits; DELETE FROM completions; DELETE FROM task_lists; DELETE FROM tasks; DELETE FROM settings;")
            try db.run("DELETE FROM meta WHERE key LIKE 'sync.%' OR key GLOB 'notificationAction_*'")
            try db.run("DELETE FROM meta WHERE key = ?", .text(Self.metaOwner))
            try db.run("INSERT OR REPLACE INTO meta(key, value) VALUES (?, 'true')", .text(Self.metaPristine))
        }
        onChange?(StoreChange(kind: .all, local: false))
    }

    /// Raw SQL, for tests only.
    func execForTesting(_ sql: String) throws { try db.exec(sql) }

    func notifyRemote(_ kind: StoreChange.Kind) { onChange?(StoreChange(kind: kind, local: false)) }
}
