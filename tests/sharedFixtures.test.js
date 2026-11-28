// Runs the shared rule cases (shared/fixtures/rules.json) against the web app's own rules, the
// source the other clients port. The Windows (C#) and Linux (Rust) suites load the same file, so a
// case that passes here and there means the clients agree with the web. Cases whose web API has a
// different shape (reorderSubset returns items, not positions) are covered by order.test.js.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import {
  addDays, formatFullDate, formatMonthYear, formatWeekRange, getDateRange, getMonthDays, getRecentDays,
  getWeekStart, isDateKey, shiftMonth,
} from '../src/lib/dates.js';
import { extractEmoji, getHabitPalette, isEmoji } from '../src/lib/habitOptions.js';
import { buildTodayInsight } from '../src/lib/insights.js';
import { describeSchedule, normalizeSchedule } from '../src/lib/schedule.js';
import {
  getBestStreak, getCalendarDay, getCurrentStreak, getHabitProgress, getTrackingStart, getWeekComparison, toPercent,
} from '../src/lib/stats.js';
import {
  formatDue, formatDueDate, formatTime, generalTasks, isOverdue, isTime, normaliseTaskFields, tasksInList, todaysTasks,
  validateListName, validateTaskName,
} from '../src/lib/tasks.js';

const F = JSON.parse(readFileSync(new URL('../shared/fixtures/rules.json', import.meta.url), 'utf8'));
const record = (days) => Object.fromEntries(days.map((d) => [d, true]));
// The web marks "no list" by leaving listId out (undefined), not null.
const task = (t) => ({ id: 'x', ...(t.list ? { listId: t.list } : {}), name: t.name ?? 'T', notes: '', dueDate: t.due ?? null, dueTime: t.time ?? null,
  priority: null, completedAt: t.done ? 1 : null, createdAt: 0, position: t.position ?? 0 });
// The web keeps a habit's start day as `createdAt` (a day key; `created_on` on the server).
const habit = (h) => ({ id: h.id ?? 'h', name: h.name ?? 'Read', icon: 'book', color: 'sage', createdAt: h.createdOn ?? null, schedule: h.schedule ?? null });
const at = (clock) => { const [h, m] = clock.split(':').map(Number); return new Date(2026, 10, 9, h, m); };

test('dates', () => {
  for (const [k, n, out] of F.addDays) assert.equal(addDays(k, n), out);
  for (const [k, out] of F.weekStart) assert.equal(getWeekStart(k), out);
  for (const [k, n, out] of F.shiftMonth) assert.equal(shiftMonth(k, n), out, `${k} ${n}`);
  for (const [k, n] of F.monthLength) assert.equal(getMonthDays(Number(k.slice(0, 4)), Number(k.slice(5, 7)) - 1).length, n);
  for (const [a, b, out] of F.range) assert.deepEqual(getDateRange(a, b), out);
  for (const [k, n, out] of F.recentDays) assert.deepEqual(getRecentDays(k, n).map((d) => d.key), out);
  for (const [k, ok] of F.isDateKey) assert.equal(isDateKey(k), ok, String(k));
  for (const [k, out] of F.formatDueDate.cases) assert.equal(formatDueDate(k, F.formatDueDate.today), out);
  for (const [k, out] of F.formatWeekRange) assert.equal(formatWeekRange(k), out);
  for (const [k, out] of F.formatFullDate) assert.equal(formatFullDate(k), out);
  for (const [k, out] of F.formatMonthYear) assert.equal(formatMonthYear(k), out);
});

test('tasks', () => {
  for (const [v, ok] of F.isTime) assert.equal(isTime(v), ok, String(v));
  for (const [v, out] of F.formatTime) assert.equal(formatTime(v), out);
  for (const c of F.normaliseTask) {
    const n = normaliseTaskFields(c.in);
    assert.deepEqual([n.name, n.notes, n.dueDate, n.dueTime], [c.out.name, c.out.notes, c.out.dueDate, c.out.dueTime]);
  }
  for (const c of F.overdue) assert.equal(isOverdue(task(c), c.today, at(c.now)), c.expected, JSON.stringify(c));
  for (const c of F.formatDue) assert.equal(c.due ? formatDue(task(c), c.today) : null, c.expected);
  const v = F.taskViews;
  const tasks = v.tasks.map(task);
  assert.equal(todaysTasks(tasks, v.today).length, v.todays);
  assert.equal(generalTasks(tasks, v.today).length, v.general);
  assert.equal(tasksInList(tasks, 'L').length, v.inListL);
  assert.equal(tasksInList(tasks, null).length, v.inNoList);
  for (const c of F.listNames) assert.equal(validateListName(c.name, new Set(c.existing)), c.expected, c.name);
  for (const c of F.taskNames) assert.equal(validateTaskName(c.name), c.expected);
});

test('habit schedules, streaks and progress', () => {
  for (const [input, out] of F.scheduleNormalize) assert.deepEqual(normalizeSchedule(input), out, JSON.stringify(input));
  for (const [s, out] of F.scheduleDescribe) assert.equal(describeSchedule(s), out);
  for (const c of F.currentStreak) assert.equal(getCurrentStreak(record(c.record), c.today, c.schedule), c.expected, JSON.stringify(c));
  for (const c of F.bestStreak) assert.equal(getBestStreak(record(c.record), c.schedule), c.expected);
  for (const c of F.habitProgress) {
    const p = getHabitProgress(habit(c.habit), { h: record(c.completions) }, getDateRange(c.from, c.to));
    assert.deepEqual([p.done, p.total], [c.done, c.total]);
  }
  for (const c of F.calendarDay) {
    const p = getCalendarDay([habit(c.habit)], { h: record(c.completions) }, c.day);
    assert.deepEqual([p.done, p.total], [c.done, c.total]);
  }
  for (const c of F.trackingStart) assert.equal(getTrackingStart(habit({ createdOn: c.createdOn }), { h: record(c.completions) }), c.expected);
  for (const [rate, out] of F.toPercent) assert.equal(toPercent(rate), out);
  for (const c of F.insightsToday) {
    const habits = c.habits.map(habit);
    const completions = Object.fromEntries(Object.entries(c.completions).map(([id, days]) => [id, record(days)]));
    const week = getWeekComparison(habits, completions, c.today);
    assert.equal(buildTodayInsight({ habits, completions, todayKey: c.today, week }), c.expected);
  }
});

test('colours and emoji', () => {
  for (const [value, soft] of F.colors.palette) assert.equal(getHabitPalette(value).soft.toLowerCase(), soft);
  for (const e of F.emoji.valid) assert.equal(isEmoji(e), true, e);
  for (const e of F.emoji.invalid) assert.equal(isEmoji(e), false, e);
  for (const [text, out] of F.emoji.first) assert.equal(extractEmoji(text) ?? null, out);
});
