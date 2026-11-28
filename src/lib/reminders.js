import { addDays, isDateKey, parseDateKey, toDateKey } from './dates.js';
import { isScheduledOn } from './schedule.js';

const offsets = new Map([
  ['scheduled', 0], ['fiveMinutes', 5], ['tenMinutes', 10], ['fifteenMinutes', 15], ['thirtyMinutes', 30], ['hour', 60],
]);
const TIME = /^(?:[01]\d|2[0-3]):[0-5]\d$/;

export async function reminderKey(kind, id) {
  const digest = await globalThis.crypto.subtle.digest('SHA-256', new TextEncoder().encode(id));
  const hex = Array.from(new Uint8Array(digest), (n) => n.toString(16).padStart(2, '0')).join('');
  return `reminder.${kind}.${hex}`;
}

function localTime(day, time) {
  if (!isDateKey(day) || typeof time !== 'string' || !TIME.test(time)) return NaN;
  const date = parseDateKey(day);
  const [hours, minutes] = time.split(':').map(Number);
  return date.setHours(hours, minutes, 0, 0);
}

function taskReminderTime(task, reminder) {
  if (reminder.kind === 'absolute') return reminder.epochMillis;
  const scheduled = localTime(task.dueDate, task.dueTime);
  if (reminder.kind !== 'day') return scheduled - offsets.get(reminder.kind) * 60_000;
  const previous = new Date(scheduled);
  return previous.setDate(previous.getDate() - 1);
}

function excludedHabitDay(exceptions, day) {
  if (exceptions?.skips?.[day]) return true;
  return Array.isArray(exceptions?.pauses) && exceptions.pauses.some((pause) => {
    const { start, resume } = pause ?? {};
    return isDateKey(start) && start <= day && (resume == null || (isDateKey(resume) && day < resume));
  });
}

export async function reminderEvents(state, now = Date.now()) {
  const preferences = state.preferences ?? {};
  if (!Object.keys(preferences).some((key) => key.startsWith('reminder.') && preferences[key]?.enabled)) return [];
  const today = toDateKey(new Date(now));
  const events = [];
  const add = (key, reminder, at, title) => {
    if (typeof reminder.id === 'string' && Number.isFinite(at)) {
      events.push({ id: `${key}.${reminder.id}.${at}`, at, title });
    }
  };
  await Promise.all([
    ...(state.tasks ?? []).filter((task) => task.completedAt == null).map(async (task) => {
      const key = await reminderKey('task', task.id);
      const config = preferences[key];
      if (!config?.enabled) return;
      for (const reminder of config.reminders) {
        if (!reminder || typeof reminder !== 'object') continue;
        add(key, reminder, taskReminderTime(task, reminder), task.name);
      }
    }),
    ...(state.habits ?? []).map(async (habit) => {
      const key = await reminderKey('habit', habit.id);
      const config = preferences[key];
      const exceptions = preferences[`habitExceptions_${key.slice('reminder.habit.'.length, -16)}`];
      if (!config?.enabled) return;
      for (const delta of [-1, 0, 1]) {
        const day = addDays(today, delta);
        if (!isScheduledOn(habit.schedule, day) || day < habit.createdAt ||
            state.completions?.[habit.id]?.[day] || excludedHabitDay(exceptions, day)) continue;
        for (const reminder of config.reminders) {
          if (!reminder || typeof reminder !== 'object') continue;
          const time = reminder.kind === 'clock' ? reminder.localTime : reminder.kind === 'scheduled' ? config.habitTime : null;
          add(`${key}.${day}`, reminder, localTime(day, time), habit.name);
        }
      }
    }),
  ]);
  return events.sort((a, b) => a.at - b.at || a.id.localeCompare(b.id));
}

const deliveredKey = 'mink.deliveredReminders';
export const reminderPermissionChange = 'mink:reminder-permission';

export function observeReminders(readState) {
  if (!('Notification' in globalThis) || !globalThis.crypto?.subtle) return () => {};
  let closed = false;
  let revision = 0;
  let timer;

  const refresh = async () => {
    const run = ++revision;
    clearTimeout(timer);
    if (Notification.permission !== 'granted') return;
    try {
      const now = Date.now();
      const events = await reminderEvents(readState(), now);
      if (closed || run !== revision) return;
      const deliver = async () => {
        if (closed || run !== revision) return;
        const due = events.filter((event) => event.at <= now && event.at >= now - 5 * 60_000);
        if (due.length === 0) return;
        const saved = JSON.parse(localStorage.getItem(deliveredKey) || '{}');
        const delivered = Object.fromEntries(Object.entries(saved).filter(([, time]) => now - time < 60 * 60_000));
        const registration = await navigator.serviceWorker?.getRegistration();
        for (const event of due) {
          if (closed || run !== revision) return;
          if (event.id in delivered) continue;
          if (registration?.active) await registration.showNotification(event.title, { tag: event.id });
          else new Notification(event.title, { tag: event.id });
          delivered[event.id] = now;
          localStorage.setItem(deliveredKey, JSON.stringify(delivered));
        }
      };
      if (navigator.locks) await navigator.locks.request(deliveredKey, deliver);
      else await deliver();
      if (!closed && run === revision && events.length) {
        const next = events.find((event) => event.at > now)?.at ?? Infinity;
        timer = setTimeout(refresh, Math.max(100, Math.min(60_000, next - Date.now())));
      }
    } catch {
      // Some browser or embedded contexts expose the API but prohibit delivery.
    }
  };

  void refresh();
  window.addEventListener('focus', refresh);
  window.addEventListener(reminderPermissionChange, refresh);
  return () => {
    closed = true;
    clearTimeout(timer);
    window.removeEventListener('focus', refresh);
    window.removeEventListener(reminderPermissionChange, refresh);
  };
}
