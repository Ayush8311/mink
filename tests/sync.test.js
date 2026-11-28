import { test } from 'node:test';
import assert from 'node:assert/strict';
import { adoptAll, assignPositions, confirmPushed, emptyMeta, mergeRemote, pendingRows, recordChanges } from '../src/data/syncModel.js';
import { expiredTasks, isPreferenceValue, sanitizePreferences, tabOrder } from '../src/lib/preferences.js';
import { appReducer } from '../src/data/appReducer.js';

const habit = (id, name = id) => ({ id, name, icon: 'leaf', emoji: null, color: 'sage', createdAt: '2026-10-01', schedule: null });
const task = (id, extra = {}) => ({ id, name: id, notes: '', dueDate: null, dueTime: null, priority: null, completedAt: null, createdAt: 1, ...extra });
const state = (extra = {}) => ({ habits: [], completions: {}, tasks: [], taskLists: [], preferences: {}, ...extra });
const USER = 'user-1';

test('assignPositions keeps items in order and only moves what moved', () => {
  const positions = { a: 0, b: 1, c: 2 };
  assert.deepEqual(assignPositions(['a', 'b', 'c'], positions), []);
  const changed = assignPositions(['a', 'c', 'b'], positions);
  assert.deepEqual(changed, ['b']);
  assert.ok(positions.a < positions.c && positions.c < positions.b);
  const fresh = {};
  assignPositions(['x', 'y'], fresh);
  assert.ok(fresh.x < fresh.y);
});

test('recordChanges stamps added, edited and removed records', () => {
  const meta = emptyMeta();
  const before = state({ habits: [habit('h1')], completions: { h1: {} } });
  const after = state({ habits: [habit('h1', 'Read more'), habit('h2')], completions: { h1: { '2026-10-24': true }, h2: {} } });
  recordChanges(meta, before, after, 1000);
  assert.ok(meta.pending.habits.includes('h1') && meta.pending.habits.includes('h2'));
  assert.deepEqual(meta.pending.habit_completions, ['h1|2026-10-24']);
  const removed = state({ habits: [habit('h2')], completions: { h2: {} } });
  recordChanges(meta, after, removed, 2000);
  const rows = pendingRows(meta, removed, USER);
  const tomb = rows.habits.find((row) => row.id === 'h1');
  assert.equal(tomb.deleted, true);
  assert.equal(tomb.name, 'Read more');
});

test('a stamp is always newer than the previous one, even with a clock behind', () => {
  const meta = emptyMeta();
  meta.stamps.tasks.t1 = 5000;
  recordChanges(meta, state({ tasks: [task('t1')] }), state({ tasks: [task('t1', { name: 'edited' })] }), 1000);
  assert.equal(meta.stamps.tasks.t1, 5001);
});

test('un-checking a habit is pushed as done = false', () => {
  const meta = emptyMeta();
  const done = state({ habits: [habit('h1')], completions: { h1: { '2026-10-24': true } } });
  const undone = state({ habits: [habit('h1')], completions: { h1: {} } });
  recordChanges(meta, done, undone, 10);
  const rows = pendingRows(meta, undone, USER);
  assert.deepEqual(rows.habit_completions.map((row) => [row.day, row.done]), [['2026-10-24', false]]);
});

test('confirmPushed clears only rows that were not changed again', () => {
  const meta = emptyMeta();
  const s1 = state({ tasks: [task('t1')] });
  recordChanges(meta, state(), s1, 100);
  const rows = pendingRows(meta, s1, USER);
  recordChanges(meta, s1, state({ tasks: [task('t1', { name: 'again' })] }), 200);
  confirmPushed(meta, 'tasks', rows.tasks);
  assert.deepEqual(meta.pending.tasks, ['t1']);
});

test('remote rows are merged: newer wins, pending newer local change is kept', () => {
  const meta = emptyMeta();
  const local = state({ tasks: [task('t1', { name: 'local' })] });
  recordChanges(meta, state(), local, 5000);
  const older = { id: 't1', name: 'remote', notes: '', position: 0, deleted: false, updated_at: 4000, created_at: 1 };
  assert.equal(mergeRemote(meta, local, 'tasks', [older]).changed, false);
  const newer = { ...older, updated_at: 6000 };
  const { state: merged, changed } = mergeRemote(meta, local, 'tasks', [newer]);
  assert.equal(changed, true);
  assert.equal(merged.tasks[0].name, 'remote');
  assert.deepEqual(meta.pending.tasks, []);
});

test('deletions are permanent: a remote tombstone removes, a later undelete never resurrects', () => {
  const meta = emptyMeta();
  const local = state({ tasks: [task('t1')] });
  adoptAll(meta, local);
  const tomb = { id: 't1', name: 't1', deleted: true, position: 0, updated_at: 10 };
  const { state: gone } = mergeRemote(meta, local, 'tasks', [tomb]);
  assert.equal(gone.tasks.length, 0);
  const back = { ...tomb, deleted: false, updated_at: 99 };
  assert.equal(mergeRemote(meta, gone, 'tasks', [back]).changed, false);
});

test('a task deleted here is not brought back by a pull before the push', () => {
  const meta = emptyMeta();
  const before = state({ tasks: [task('t1')] });
  adoptAll(meta, before);
  const after = state({ tasks: [] });
  recordChanges(meta, before, after, 500);
  const remote = { id: 't1', name: 't1', deleted: false, position: 0, updated_at: 9999 };
  assert.equal(mergeRemote(meta, after, 'tasks', [remote]).changed, false);
});

test('remote order is applied by position', () => {
  const meta = emptyMeta();
  const local = state({ taskLists: [{ id: 'a', name: 'A', createdAt: 1 }, { id: 'b', name: 'B', createdAt: 2 }] });
  adoptAll(meta, local);
  const rows = [
    { id: 'a', name: 'A', created_at: 1, position: 5, deleted: false, updated_at: 50 },
    { id: 'b', name: 'B', created_at: 2, position: 1, deleted: false, updated_at: 50 },
  ];
  const { state: merged } = mergeRemote(meta, local, 'task_lists', rows);
  assert.deepEqual(merged.taskLists.map((list) => list.id), ['b', 'a']);
});

test('legacy data is adopted with stamp 1 so a cloud copy of the same id wins', () => {
  const meta = adoptAll(emptyMeta(), state({ habits: [habit('h1')], completions: { h1: { '2026-10-01': true } } }));
  assert.equal(meta.stamps.habits.h1, 1);
  assert.deepEqual(meta.pending.habit_completions, ['h1|2026-10-01']);
});

test('settings sync per key', () => {
  const meta = emptyMeta();
  const s1 = state({ preferences: { theme: 'dark' } });
  recordChanges(meta, state(), s1, 10);
  assert.deepEqual(pendingRows(meta, s1, USER).user_settings, [{ user_id: USER, key: 'theme', value: 'dark', updated_at: 10 }]);
  const { state: merged } = mergeRemote(meta, s1, 'user_settings', [{ key: 'sections', value: 'tasks', updated_at: 20 }]);
  assert.equal(merged.preferences.sections, 'tasks');
  assert.equal(merged.preferences.theme, 'dark');
});

// ── Preferences ──

test('new preferences are validated and kept', () => {
  assert.deepEqual(sanitizePreferences({ sections: 'tasks', taskRetention: '7d', addBarOrder: 'tasks-first', bogus: 1 }), {
    sections: 'tasks', taskRetention: '7d', addBarOrder: 'tasks-first',
  });
  assert.equal(isPreferenceValue('sections', 'nope'), false);
});

test('the removed split view preferences are dropped safely on upgrade', () => {
  // A 2.0 pre-release saved these; loading them must give a normal layout, nothing else lost.
  assert.deepEqual(sanitizePreferences({ theme: 'dark', pageLayout: 'separate', splitLandscape: true, splitOrder: 'habits-tasks' }), {
    theme: 'dark', pageLayout: 'separate',
  });
  assert.equal(isPreferenceValue('splitLandscape', true), false);
  assert.equal(isPreferenceValue('splitOrder', 'tasks-habits'), false);
});

test('sections hide pages from the tab bar, never data', () => {
  assert.deepEqual(tabOrder({ sections: 'habits' }), ['today', 'calendar', 'insights', 'settings']);
  assert.deepEqual(tabOrder({ sections: 'tasks' }), ['tasks', 'settings']);
  assert.deepEqual(tabOrder({}), ['tasks', 'today', 'calendar', 'insights', 'settings']);
});

test('retention deletes only completed tasks past the period, counted from completion', () => {
  const now = 10 * 24 * 3600e3;
  const tasks = [
    task('old', { completedAt: now - 3 * 24 * 3600e3 }),
    task('recent', { completedAt: now - 3600e3 }),
    task('open'),
  ];
  assert.deepEqual(expiredTasks(tasks, { retentionSince: 1 }, now).map((t) => t.id), ['old']);
  assert.deepEqual(expiredTasks(tasks, { taskRetention: 'never', retentionSince: 1 }, now), []);
  // Completed before retention existed: counted from when it started (no instant purge).
  assert.deepEqual(expiredTasks(tasks, { retentionSince: now - 3600e3 }, now), []);
});

test('clearing completed tasks never touches active ones', () => {
  const s = state({ tasks: [task('a', { completedAt: 5 }), task('b'), task('c', { completedAt: 6 })] });
  assert.deepEqual(appReducer(s, { type: 'clearCompletedTasks' }).tasks.map((t) => t.id), ['b']);
  assert.deepEqual(appReducer(s, { type: 'clearCompletedTasks', ids: ['a', 'b'] }).tasks.map((t) => t.id), ['b', 'c']);
});

test('task lists reorder', () => {
  const s = state({ taskLists: [{ id: 'a', name: 'A', createdAt: 1 }, { id: 'b', name: 'B', createdAt: 2 }] });
  assert.deepEqual(appReducer(s, { type: 'reorderTaskLists', ids: ['b', 'a'] }).taskLists.map((l) => l.id), ['b', 'a']);
});

test('housekeeping (retentionSince) keeps untouched default data pristine; a real edit does not', () => {
  const meta = emptyMeta();
  meta.pristine = true;
  const defaults = state({ habits: [habit('h1')], completions: { h1: {} } });
  const withSince = { ...defaults, preferences: { retentionSince: 123 } };
  recordChanges(meta, defaults, withSince, 10);
  assert.equal(meta.pristine, true);
  recordChanges(meta, withSince, { ...withSince, completions: { h1: { '2026-10-24': true } } }, 20);
  assert.equal(meta.pristine, false);
});
