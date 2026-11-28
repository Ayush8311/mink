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
