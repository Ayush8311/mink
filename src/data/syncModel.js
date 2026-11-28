// The pure half of cloud sync: turning app-state changes into row changes, rows
// into app state, and merging remote rows with the same rules as the server
// (supabase/migrations) and the Android app (SyncEngine.kt):
//
//   - every row has `updated_at` (client epoch ms); the newer write wins
//   - deletions are tombstones and permanent: a deleted row never comes back
//   - a local change not yet pushed is kept when it is newer than the remote row
//
// The app state stays exactly as before (arrays in display order, completions as
// { habitId: { day: true } }); sync bookkeeping lives in a separate `meta` object
// (timestamps, positions, pending changes), so nothing else in the app changes.

import { sanitizeState } from '../lib/storage.js';

export const TABLES = ['task_lists', 'tasks', 'habits', 'habit_completions', 'user_settings'];

/** Fresh bookkeeping for a device copy. */
export function emptyMeta() {
  return {
    version: 1,
    owner: null,
    pristine: false,
    // Last change time of each record we know: id → updated_at.
    stamps: { habits: {}, habit_completions: {}, task_lists: {}, tasks: {}, user_settings: {} },
    // Sort positions shared with Android (arrays are shown in this order).
    positions: { habits: {}, task_lists: {}, tasks: {} },
    // Records changed here and not yet confirmed by the server.
    pending: { habits: [], habit_completions: [], task_lists: [], tasks: [], user_settings: [] },
    // Last content of records deleted here, so their tombstones can be pushed.
    tombs: { habits: {}, task_lists: {}, tasks: {} },
    // Ids known to be deleted everywhere; they are never shown again.
    deleted: { habits: [], task_lists: [], tasks: [] },
    cursors: {},
    lastFull: 0,
  };
}

const completionKey = (habitId, day) => `${habitId}|${day}`;
const splitCompletionKey = (key) => {
  const at = key.lastIndexOf('|');
  return [key.slice(0, at), key.slice(at + 1)];
};

const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

function addPending(meta, table, key) {
  if (!meta.pending[table].includes(key)) meta.pending[table].push(key);
}

/** updated_at for a change: now, but always after the record's previous version. */
function stamp(meta, table, key, now) {
  const next = Math.max(now, (meta.stamps[table][key] ?? 0) + 1);
  meta.stamps[table][key] = next;
  addPending(meta, table, key);
}

/**
 * Keeps positions strictly increasing in array order, changing as few as possible:
 * an item already in order keeps its position; a new or moved one gets a position
 * between its neighbours. Returns the ids whose position changed.
 */
export function assignPositions(ids, positions) {
  const changed = [];
  let previous = -Infinity;
  for (let index = 0; index < ids.length; index += 1) {
    const id = ids[index];
    const current = positions[id];
    if (Number.isFinite(current) && current > previous) {
      previous = current;
      continue;
    }
    // Next item that is already in order, to fit between.
    let next = Infinity;
    for (let j = index + 1; j < ids.length; j += 1) {
      const p = positions[ids[j]];
      if (Number.isFinite(p) && p > previous) {
        next = p;
        break;
      }
    }
    let value;
    if (previous === -Infinity) value = Number.isFinite(next) ? next - 1 : index;
    else if (next === Infinity) value = previous + 1;
    else value = (previous + next) / 2;
    positions[id] = value;
    previous = value;
    changed.push(id);
  }
  return changed;
}

const habitFields = (h) => [h.name, h.icon, h.emoji, h.color, h.createdAt, h.schedule];
const taskFields = (t) => [t.name, t.notes, t.dueDate, t.dueTime, t.priority, t.completedAt, t.createdAt, t.listId ?? null];
const listFields = (l) => [l.name, l.createdAt, l.color ?? null];

function diffRecords(meta, table, before, after, fields, now) {
  const old = new Map(before.map((item) => [item.id, item]));
  const current = new Set();
  for (const item of after) {
    current.add(item.id);
    const previous = old.get(item.id);
    if (!previous || !same(fields(previous), fields(item))) stamp(meta, table, item.id, now);
  }
  for (const [id, item] of old) {
    if (!current.has(id)) {
      meta.tombs[table][id] = item;
      stamp(meta, table, id, now);
    }
  }
  for (const id of assignPositions(after.map((item) => item.id), meta.positions[table])) {
    if (!meta.pending[table].includes(id)) stamp(meta, table, id, now);
  }
}

/**
 * Records every difference between two app states as pending row changes.
 * Mutates and returns `meta`.
 */
export function recordChanges(meta, before, after, now = Date.now()) {
  if (before === after) return meta;
  diffRecords(meta, 'habits', before.habits ?? [], after.habits ?? [], habitFields, now);
  diffRecords(meta, 'task_lists', before.taskLists ?? [], after.taskLists ?? [], listFields, now);
  diffRecords(meta, 'tasks', before.tasks ?? [], after.tasks ?? [], taskFields, now);

  const days = (state) => {
    const set = new Set();
    for (const [habitId, record] of Object.entries(state.completions ?? {})) {
      for (const day of Object.keys(record)) if (record[day]) set.add(completionKey(habitId, day));
    }
    return set;
  };
  const was = days(before);
  const is = days(after);
  const removedHabits = new Set((before.habits ?? []).map((h) => h.id));
  for (const h of after.habits ?? []) removedHabits.delete(h.id);
  for (const key of is) if (!was.has(key)) stamp(meta, 'habit_completions', key, now);
  for (const key of was) {
    // A deleted habit keeps its check-ins (hidden with it), like on Android.
    if (!is.has(key) && !removedHabits.has(splitCompletionKey(key)[0])) stamp(meta, 'habit_completions', key, now);
  }

  const prefsBefore = before.preferences ?? {};
  const prefsAfter = after.preferences ?? {};
  for (const key of new Set([...Object.keys(prefsBefore), ...Object.keys(prefsAfter)])) {
    if (key in prefsAfter && !same(prefsBefore[key], prefsAfter[key])) stamp(meta, 'user_settings', key, now);
  }
  // Only a real edit makes the data "not pristine" (the untouched default habits of
  // a new install are dropped when signing in to an account that has data).
  // Housekeeping such as recording when task retention started doesn't count.
  const contentChanged =
    !same(before.habits, after.habits) || !same(before.tasks, after.tasks) ||
    !same(before.taskLists, after.taskLists) || !same(before.completions, after.completions) ||
    Object.keys(prefsAfter).some((key) => key !== 'retentionSince' && !same(prefsBefore[key], prefsAfter[key]));
  if (contentChanged) meta.pristine = false;
  return meta;
}

/** Marks everything in a state as needing upload, stamped 1 (so the cloud copy wins on a clash). */
export function adoptAll(meta, state) {
  const legacy = (table, key) => {
    if (!(key in meta.stamps[table])) meta.stamps[table][key] = 1;
    addPending(meta, table, key);
  };
  for (const h of state.habits ?? []) legacy('habits', h.id);
  for (const l of state.taskLists ?? []) legacy('task_lists', l.id);
  for (const t of state.tasks ?? []) legacy('tasks', t.id);
  for (const [habitId, record] of Object.entries(state.completions ?? {})) {
    for (const day of Object.keys(record)) if (record[day]) legacy('habit_completions', completionKey(habitId, day));
  }
  for (const key of Object.keys(state.preferences ?? {})) legacy('user_settings', key);
  assignPositions((state.habits ?? []).map((h) => h.id), meta.positions.habits);
  assignPositions((state.taskLists ?? []).map((l) => l.id), meta.positions.task_lists);
  assignPositions((state.tasks ?? []).map((t) => t.id), meta.positions.tasks);
  return meta;
}

// ── Rows ────────────────────────────────────────────────────────────────────

/** The rows to upsert for everything pending, in dependency order. */
export function pendingRows(meta, state, userId) {
  const byId = (list) => new Map((list ?? []).map((item) => [item.id, item]));
  const habits = byId(state.habits);
  const lists = byId(state.taskLists);
  const tasks = byId(state.tasks);
  const rows = {};
  const position = (table, id) => meta.positions[table][id] ?? 0;
  const deletedRow = (table, id) => meta.tombs[table][id];

  rows.task_lists = meta.pending.task_lists.map((id) => {
    const list = lists.get(id) ?? deletedRow('task_lists', id);
    if (!list) return null;
    return {
      user_id: userId, id, name: list.name, created_at: list.createdAt ?? 0, position: position('task_lists', id),
      ...(!list.color ? {} : { color: list.color }),
      deleted: !lists.has(id), updated_at: meta.stamps.task_lists[id] ?? 1,
    };
  }).filter(Boolean);

  rows.tasks = meta.pending.tasks.map((id) => {
    const task = tasks.get(id) ?? deletedRow('tasks', id);
    if (!task) return null;
    return {
      user_id: userId, id, list_id: task.listId ?? null, name: task.name, notes: task.notes ?? '',
      due_date: task.dueDate ?? null, due_time: task.dueTime ?? null, priority: task.priority ?? null,
      completed_at: task.completedAt ?? null, created_at: task.createdAt ?? 0, position: position('tasks', id),
      deleted: !tasks.has(id), updated_at: meta.stamps.tasks[id] ?? 1,
    };
  }).filter(Boolean);

  rows.habits = meta.pending.habits.map((id) => {
    const habit = habits.get(id) ?? deletedRow('habits', id);
    if (!habit) return null;
    return {
      user_id: userId, id, name: habit.name, icon: habit.icon, emoji: habit.emoji ?? null, color: habit.color,
      created_on: habit.createdAt ?? null, schedule: habit.schedule ?? null, position: position('habits', id),
      deleted: !habits.has(id), updated_at: meta.stamps.habits[id] ?? 1,
    };
  }).filter(Boolean);

  rows.habit_completions = meta.pending.habit_completions.map((key) => {
    const [habitId, day] = splitCompletionKey(key);
    if (!habits.has(habitId) && !meta.tombs.habits[habitId]) return null;
    return {
      user_id: userId, habit_id: habitId, day, done: state.completions?.[habitId]?.[day] === true,
      updated_at: meta.stamps.habit_completions[key] ?? 1,
    };
  }).filter(Boolean);

  rows.user_settings = meta.pending.user_settings
    .filter((key) => key in (state.preferences ?? {}))
    .map((key) => ({ user_id: userId, key, value: state.preferences[key], updated_at: meta.stamps.user_settings[key] ?? 1 }));
  return rows;
}

/** After a successful push: rows not changed again meanwhile are confirmed. */
export function confirmPushed(meta, table, rows) {
  const keyOf = (row) => (table === 'habit_completions' ? completionKey(row.habit_id, row.day) : table === 'user_settings' ? row.key : row.id);
  const confirmed = new Set(rows.filter((row) => meta.stamps[table][keyOf(row)] === row.updated_at).map(keyOf));
  meta.pending[table] = meta.pending[table].filter((key) => !confirmed.has(key));
  if (meta.tombs[table]) {
    for (const row of rows) {
      if (row.deleted && confirmed.has(row.id)) {
        delete meta.tombs[table][row.id];
        if (!meta.deleted[table].includes(row.id)) meta.deleted[table].push(row.id);
      }
    }
  }
  return meta;
}

// ── Merging remote rows ─────────────────────────────────────────────────────

const isPending = (meta, table, key) => meta.pending[table].includes(key);

/**
 * Applies rows from the server to a state. Returns { state, changed }. Mutates
 * `meta`. The rules are those of the server: deleted stays deleted; otherwise the
 * newer updated_at wins, and a newer local change waiting to be pushed is kept.
 */
export function mergeRemote(meta, state, table, rows) {
  let changed = false;
  const next = {
    habits: [...(state.habits ?? [])],
    completions: { ...(state.completions ?? {}) },
    tasks: [...(state.tasks ?? [])],
    taskLists: [...(state.taskLists ?? [])],
    preferences: { ...(state.preferences ?? {}) },
  };
  const listKey = { habits: 'habits', tasks: 'tasks', task_lists: 'taskLists' }[table];

  const accept = (key, remoteUpdated, remoteDeleted) => {
    const localDeleted = meta.deleted[table]?.includes(key) || (meta.tombs[table] && key in meta.tombs[table]);
    if (localDeleted) return false; // deleted here: stays deleted (and the tombstone is pushed)
    if (remoteDeleted) return true;
    const local = meta.stamps[table][key];
    if (local === undefined) return true;
    if (isPending(meta, table, key) && local > remoteUpdated) return false;
    return remoteUpdated >= local;
  };

  for (const row of rows) {
    if (table === 'habit_completions') {
      const key = completionKey(row.habit_id, row.day);
      const local = meta.stamps[table][key];
      if (local !== undefined && local > row.updated_at) continue;
      meta.stamps[table][key] = row.updated_at;
      meta.pending[table] = meta.pending[table].filter((k) => k !== key);
      const record = { ...(next.completions[row.habit_id] ?? {}) };
      const had = record[row.day] === true;
      if (row.done) record[row.day] = true;
      else delete record[row.day];
      next.completions[row.habit_id] = record;
      if (had !== row.done) changed = true;
      continue;
    }
    if (table === 'user_settings') {
      const local = meta.stamps[table][row.key];
      if (local !== undefined && local > row.updated_at) continue;
      meta.stamps[table][row.key] = row.updated_at;
      meta.pending[table] = meta.pending[table].filter((k) => k !== row.key);
      if (!same(next.preferences[row.key], row.value)) {
        next.preferences[row.key] = row.value;
        changed = true;
      }
      continue;
    }
    if (!accept(row.id, row.updated_at, row.deleted)) continue;
    meta.stamps[table][row.id] = row.updated_at;
    meta.pending[table] = meta.pending[table].filter((k) => k !== row.id);
    const items = next[listKey];
    const index = items.findIndex((item) => item.id === row.id);
    if (row.deleted) {
      if (!meta.deleted[table].includes(row.id)) meta.deleted[table].push(row.id);
      delete meta.positions[table][row.id];
      if (index >= 0) {
        items.splice(index, 1);
        if (table === 'habits') {
          const { [row.id]: _gone, ...rest } = next.completions;
          next.completions = rest;
        }
        changed = true;
      }
      continue;
    }
    meta.positions[table][row.id] = row.position ?? 0;
    const item = fromRow(table, row);
    if (index >= 0) {
      if (!same(items[index], item)) {
        items[index] = item;
        changed = true;
      }
    } else {
      items.push(item);
      if (table === 'habits' && !next.completions[row.id]) next.completions[row.id] = {};
      changed = true;
    }
  }
  if (listKey) {
    const positions = meta.positions[table];
    const before = next[listKey].map((item) => item.id).join();
    next[listKey].sort((a, b) => (positions[a.id] ?? 0) - (positions[b.id] ?? 0) || (a.createdAt ?? 0) - (b.createdAt ?? 0));
    if (next[listKey].map((item) => item.id).join() !== before) changed = true;
  }
  if (!changed) return { state, changed: false };
  // Validated exactly like data read from storage (also drops tasks in missing lists).
  return { state: sanitizeState(next) ?? state, changed: true };
}

function fromRow(table, row) {
  if (table === 'habits') {
    return {
      id: row.id, name: row.name, icon: row.icon, emoji: row.emoji ?? null, color: row.color,
      createdAt: row.created_on ?? null, schedule: row.schedule ?? null,
    };
  }
  if (table === 'task_lists') return { id: row.id, name: row.name, createdAt: row.created_at ?? 0, ...(row.color ? { color: row.color } : {}) };
  const task = {
    id: row.id, name: row.name, notes: row.notes ?? '', dueDate: row.due_date ?? null, dueTime: row.due_time ?? null,
    priority: row.priority ?? null, completedAt: row.completed_at ?? null, createdAt: row.created_at ?? 0,
  };
  if (row.list_id) task.listId = row.list_id;
  return task;
}

/** Whether a state holds anything (used to decide what a first sign-in does). */
export const hasData = (state) => (state.habits?.length ?? 0) + (state.tasks?.length ?? 0) + (state.taskLists?.length ?? 0) > 0;
