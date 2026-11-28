import { useEffect, useMemo, useReducer, useRef, useState } from 'react';
import { createSync } from '../data/sync.js';
import { expiredTasks } from '../lib/preferences.js';
import { observeReminders } from '../lib/reminders.js';
import { appReducer } from '../data/appReducer.js';
import { habitRepository } from '../data/repository.js';
import { createDefaultState, loadInitialState } from '../data/defaultHabits.js';
import { getTodayKey, isDateKey } from '../lib/dates.js';
import {
  DEFAULT_COLOR,
  DEFAULT_ICON,
  MAX_NAME_LENGTH,
  isEmoji,
  isHabitIcon,
  isPresetColor,
  normalizeHex,
} from '../lib/habitOptions.js';
import { createId } from '../lib/ids.js';
import { normalizeSchedule } from '../lib/schedule.js';
import { normaliseTaskFields } from '../lib/tasks.js';

function normaliseFields({ name, icon, emoji, color, schedule }) {
  return {
    name: name.trim().slice(0, MAX_NAME_LENGTH),
    icon: isHabitIcon(icon) ? icon : DEFAULT_ICON,
    emoji: isEmoji(emoji) ? emoji : null,
    color: isPresetColor(color) ? color : (normalizeHex(color) ?? DEFAULT_COLOR),
    schedule: normalizeSchedule(schedule),
  };
}

/**
 * App state plus every mutation the UI may perform. Persistence goes through
 * `repository` (see src/data/repository.js), so swapping storage backends
 * never touches components.
 */
let pristineAtStart = false;

// One sync engine per page (StrictMode renders twice; listeners must not double).
let syncSingleton = null;

export function useHabitStore(repository = habitRepository) {
  const [state, dispatch] = useReducer(appReducer, repository, (repo) => {
    const saved = repo.load();
    pristineAtStart = saved === null;
    return saved ?? loadInitialState(repo, getTodayKey());
  });
  const [saveFailed, setSaveFailed] = useState(false);
  const [syncStatus, setSyncStatus] = useState(null);

  // Cloud sync: every local change is recorded for upload; remote changes replace
  // the state without being recorded again.
  const stateRef = useRef(state);
  stateRef.current = state;
  const previous = useRef(state);
  const remote = useRef(null);
  const statusListener = useRef(setSyncStatus);
  statusListener.current = setSyncStatus;
  syncSingleton ??= createSync({
    getState: () => stateRef.current,
    applyRemote: (next) => {
      remote.current = next;
      stateRef.current = next;
      dispatch({ type: 'replace', state: next });
    },
    onStatus: (status) => statusListener.current(status),
    initialPristine: pristineAtStart,
  });
  const sync = syncSingleton;
  useEffect(() => {
    if (state !== remote.current && state !== previous.current) sync.recordLocal(previous.current, state);
    previous.current = state;
  }, [state, sync]);

  useEffect(() => observeReminders(() => stateRef.current), [state]);

  // Completed-task retention: at launch, every ten minutes, and after remote changes.
  useEffect(() => {
    const tidy = () => {
      const current = stateRef.current;
      if (current.preferences?.retentionSince === undefined) {
        dispatch({ type: 'setPreference', key: 'retentionSince', value: Date.now() });
        return;
      }
      const ids = expiredTasks(current.tasks, current.preferences).map((task) => task.id);
      if (ids.length) dispatch({ type: 'clearCompletedTasks', ids });
    };
    tidy();
    const interval = window.setInterval(tidy, 10 * 60e3);
    return () => window.clearInterval(interval);
  }, [state.preferences?.taskRetention, state.preferences?.retentionSince]);

  // Saving after each change. The flag only updates when it actually changes, so a
  // normal save doesn't cause a second render of the whole app.
  const saveFailedRef = useRef(false);
  useEffect(() => {
    const failed = !repository.save(state);
    if (failed !== saveFailedRef.current) {
      saveFailedRef.current = failed;
      setSaveFailed(failed);
    }
  }, [state, repository]);

  useEffect(() => repository.subscribe((next) => dispatch({ type: 'replace', state: next })), [repository]);

  const actions = useMemo(
    () => ({
      toggleCompletion(habitId, dateKey) {
        if (dateKey > getTodayKey()) return; // Future days cannot be checked off.
        dispatch({ type: 'toggle', habitId, dateKey });
      },
      /** Marks one habit done (or not) on one day, whatever it was before. */
      setCompletion(habitId, dateKey, done) {
        if (dateKey > getTodayKey()) return;
        dispatch({ type: 'setCompletion', habitId, dateKey, done });
      },
      addHabit(fields) {
        dispatch({ type: 'add', habit: { id: createId(), createdAt: getTodayKey(), ...normaliseFields(fields) } });
      },
      updateHabit(id, fields) {
        dispatch({ type: 'update', id, fields: normaliseFields(fields) });
      },
      deleteHabit(id) {
        dispatch({ type: 'delete', id });
      },
      clearCompletions() {
        dispatch({ type: 'clear' });
      },
      // Reset and delete-all replace habits and check-ins; tasks and the theme stay.
      resetToDefaults() {
        const { habits, completions } = createDefaultState(getTodayKey());
        dispatch({ type: 'replaceHabits', habits, completions });
      },
      deleteEverything() {
        dispatch({ type: 'replaceHabits', habits: [], completions: {} });
      },
      /** `backup` comes from readBackup/parseBackup, so it is already validated. */
      restoreBackup(backup) {
        dispatch({ type: 'restore', backup });
      },

      // Tasks never touch habits or check-ins. `id` is created when a form opens,
      // so submitting twice dispatches the same task and the second is ignored.
      addTask(id, fields) {
        dispatch({
          type: 'addTask',
          task: { id, ...normaliseTaskFields(fields), listId: fields.listId ?? undefined, completedAt: null, createdAt: Date.now() },
        });
      },
      updateTask(id, fields) {
        dispatch({ type: 'updateTask', id, fields });
      },
      setTaskCompleted(id, completed) {
        dispatch({ type: 'setTaskCompleted', id, completed, at: Date.now() });
      },
      deleteTask(id) {
        dispatch({ type: 'deleteTask', id });
      },
      /** Moves a task to another day; its time, list, priority and notes stay. */
      postponeTask(id, dateKey) {
        if (!isDateKey(dateKey)) return;
        dispatch({ type: 'updateTask', id, fields: { dueDate: dateKey } });
      },
      /** Returns the new list's id. */
      addTaskList(name) {
        const id = createId();
        dispatch({ type: 'addTaskList', list: { id, name, createdAt: Date.now() } });
        return id;
      },
      renameTaskList(id, name) {
        dispatch({ type: 'renameTaskList', id, name });
      },
      /** The list goes; its tasks stay, in no list. */
      deleteTaskList(id) {
        dispatch({ type: 'deleteTaskList', id });
      },
      /** `ids` in their new order; habits not listed keep their places. */
      reorderHabits(ids) {
        dispatch({ type: 'reorderHabits', ids });
      },
      /** `ids` in their new order; tasks not listed (e.g. completed ones) keep their places. */
      reorderTasks(ids) {
        dispatch({ type: 'reorderTasks', ids });
      },

      setTheme(theme) {
        dispatch({ type: 'setTheme', theme });
      },
      setPageLayout(layout) {
        dispatch({ type: 'setPageLayout', layout });
      },
      setCombinedOrder(order) {
        dispatch({ type: 'setCombinedOrder', order });
      },
      setOpeningPage(page) {
        dispatch({ type: 'setOpeningPage', page });
      },
      setAddBarOrder(order) {
        dispatch({ type: 'setAddBarOrder', order });
      },
      setPageOrder(order) {
        dispatch({ type: 'setPageOrder', order });
      },
      /** Any synced preference (sections, taskRetention, addBarOrder, …). */
      setPreference(key, value) {
        dispatch({ type: 'setPreference', key, value });
      },
      reorderTaskLists(ids) {
        dispatch({ type: 'reorderTaskLists', ids });
      },
      /** Deletes completed tasks only: all of them, or those in `ids`. */
      clearCompletedTasks(ids) {
        dispatch({ type: 'clearCompletedTasks', ids });
      },
    }),
    [],
  );

  return { state, saveFailed, syncStatus: syncStatus ?? sync.status, sync, ...actions };
}
