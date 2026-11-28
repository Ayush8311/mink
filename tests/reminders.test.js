import assert from 'node:assert/strict';
import test from 'node:test';
import { sanitizePreferences } from '../src/lib/preferences.js';
import { reminderEvents, reminderKey } from '../src/lib/reminders.js';

test('reminder sync keys are stable across clients and survive browser storage', async () => {
  const key = await reminderKey('task', 'abc');
  assert.equal(key, 'reminder.task.ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  const configuration = { enabled: true, reminders: [{ id: 'early', kind: 'fifteenMinutes' }] };
  assert.deepEqual(sanitizePreferences({ [key]: configuration, notifyNewTasks: true, foreign: 1 }),
    { [key]: configuration, notifyNewTasks: true });
  const task = { id: 'abc', name: 'Report', dueDate: '2027-03-15', dueTime: '09:00' };
  const state = { tasks: [task], preferences: { [key]: configuration } };
  const events = await reminderEvents(state);
  assert.equal(events.length, 1);
  assert.equal(events[0].at, new Date(2027, 2, 15, 8, 45).getTime());
  task.completedAt = 1;
  assert.deepEqual(await reminderEvents(state), []);
});

test('browser habit reminders follow weekdays and skip checked occurrences', async () => {
  const habit = { id: 'abc', name: 'Read', createdAt: '2027-03-15', schedule: [1] };
  const key = await reminderKey('habit', habit.id);
  const now = new Date(2027, 2, 15, 7).getTime();
  const state = {
    habits: [habit],
    preferences: { [key]: { enabled: true, habitTime: '08:00', reminders: [{ id: 'morning', kind: 'scheduled' }] } },
  };
  const events = await reminderEvents(state, now);
  assert.deepEqual(events.map((event) => event.at), [new Date(2027, 2, 15, 8).getTime()]);
  state.completions = { abc: { '2027-03-15': true } };
  assert.deepEqual(await reminderEvents(state, now), []);
});

test('synced habit exceptions survive reload and suppress only matching reminders', async () => {
  const habit = { id: 'abc', name: 'Read', createdAt: '2027-03-14', schedule: null };
  const reminder = await reminderKey('habit', habit.id);
  const exceptions = 'habitExceptions_ba7816bf8f01cfea414140de5dae2223b00361a396177a9c';
  const preferences = sanitizePreferences({
    [reminder]: { enabled: true, habitTime: '08:00', reminders: [{ id: 'morning', kind: 'scheduled' }] },
    [exceptions]: {
      skips: { '2027-03-14': {} },
      pauses: [{ start: '2027-03-15', resume: '2027-03-16' }],
    },
  });
  assert.ok(preferences[exceptions]);
  const now = new Date(2027, 2, 15, 7).getTime();
  const state = { habits: [habit], preferences };
  assert.deepEqual((await reminderEvents(state, now)).map((event) => event.at), [new Date(2027, 2, 16, 8).getTime()]);
});

test('web sanitization preserves known phase 3 data and excludes unrelated keys', () => {
  const id = '0'.repeat(48);
  const data = {
    [`taskTiming_${id}`]: { scheduledMinutes: 120, effortMinutes: 45 },
    [`taskChecklist_${id}`]: [{ id: 'subtask', title: 'Read' }],
    [`todayPriorities_${id}`]: ['task'],
    [`focusSession_${id}`]: { id: 'session', began: 100, ended: 200, intervals: [] },
  };
  assert.deepEqual(sanitizePreferences({ ...data, foreignFlag: true }), data);
});
