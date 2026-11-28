// App preferences stored with the habit data (so they are mirrored on Android
// and travel in backups). Absent values mean the defaults, so data saved before a
// preference existed keeps the established behaviour.

export const THEMES = ['light', 'dark', 'system'];
export const DEFAULT_THEME = 'light';

// 'separate': Today and Tasks are their own pages (the original layout).
// 'combined': habits and tasks share one Home page; there is no Tasks tab.
export const PAGE_LAYOUTS = ['separate', 'combined'];
export const DEFAULT_PAGE_LAYOUT = 'separate';

// Combined page only: which section comes first.
export const COMBINED_ORDERS = ['tasks-first', 'habits-first'];
export const DEFAULT_COMBINED_ORDER = 'tasks-first';

// Separate pages only: the page the app opens on. 'today' is the Habit page.
export const OPENING_PAGES = ['tasks', 'today'];
export const DEFAULT_OPENING_PAGE = 'tasks';

// Add new bar and Add new sheet: which choice is first (the bar's left side, the
// sheet's top row). 'habits-first' is the original arrangement.
export const ADD_BAR_ORDERS = ['habits-first', 'tasks-first'];
export const DEFAULT_ADD_BAR_ORDER = 'habits-first';

// Separate pages only: the order of the Tasks and Habit tabs in the tab bar.
export const PAGE_ORDERS = ['tasks-first', 'habits-first'];
export const DEFAULT_PAGE_ORDER = 'tasks-first';

// Which main sections are enabled. Hiding one never deletes its data.
export const SECTIONS = ['both', 'habits', 'tasks'];
export const DEFAULT_SECTIONS = 'both';

// Completed tasks are deleted this long after completion ('never' keeps them).
export const TASK_RETENTIONS = ['never', '1d', '2d', '7d', '30d'];
export const DEFAULT_TASK_RETENTION = '2d';
export const RETENTION_MS = { '1d': 24 * 3600e3, '2d': 48 * 3600e3, '7d': 7 * 24 * 3600e3, '30d': 30 * 24 * 3600e3 };

// The same keys and values the Android app syncs (user_settings), so every
// preference means the same thing on every device.
const CHOICES = {
  theme: THEMES,
  pageLayout: PAGE_LAYOUTS,
  combinedOrder: COMBINED_ORDERS,
  openingPage: OPENING_PAGES,
  addBarOrder: ADD_BAR_ORDERS,
  pageOrder: PAGE_ORDERS,
  sections: SECTIONS,
  taskRetention: TASK_RETENTIONS,
};

/** Whether `value` is valid for preference `key`. */
export function isPreferenceValue(key, value) {
  if (key === 'notifyNewTasks' || key === 'notifyNewHabits') return typeof value === 'boolean';
  if (/^reminder\.(task|habit)\.[0-9a-f]{64}$/.test(key)) {
    return value && typeof value.enabled === 'boolean' && Array.isArray(value.reminders);
  }
  // Preserve the macOS sidecars on load and backup. Their feature UI lives on macOS.
  if (/^habitExceptions_[0-9a-f]{48}$/.test(key)) {
    return value && typeof value === 'object' && !Array.isArray(value.skips) &&
      value.skips && typeof value.skips === 'object' && Array.isArray(value.pauses);
  }
  if (/^taskTiming_[0-9a-f]{48}$/.test(key)) {
    return value && typeof value === 'object' && !Array.isArray(value) &&
      ['scheduledMinutes', 'effortMinutes'].every((entry) =>
        value[entry] == null || (Number.isInteger(value[entry]) && value[entry] >= 1 && value[entry] <= 1440));
  }
  if (/^taskChecklist_[0-9a-f]{48}$/.test(key)) return Array.isArray(value) && value.length <= 100;
  if (/^focusSession_[0-9a-f]{48}$/.test(key)) {
    return value && typeof value.id === 'string' && Array.isArray(value.intervals) &&
      Number.isFinite(value.began) && Number.isFinite(value.ended);
  }
  if (/^todayPriorities_[0-9a-f]{48}$/.test(key)) {
    return Array.isArray(value) && value.length <= 3 && value.every((id) => typeof id === 'string');
  }
  if (key in CHOICES) return CHOICES[key].includes(value);
  if (key === 'retentionSince') return Number.isFinite(value) && value > 0;
  return false;
}

// The landscape split view was removed in 2.0: older 'splitLandscape' and
// 'splitOrder' values (saved, synced or in backups) are not known keys any more, so
// they're dropped on load and every device opens in a normal page layout.
export const PREFERENCE_KEYS = [...Object.keys(CHOICES), 'retentionSince', 'notifyNewTasks', 'notifyNewHabits'];

/** Only known values are kept; an older save or backup without preferences gives {}. */
export function sanitizePreferences(input) {
  const preferences = {};
  if (input && typeof input === 'object') {
    for (const key of Object.keys(input)) if (isPreferenceValue(key, input[key])) preferences[key] = input[key];
  }
  return preferences;
}

export const getTheme = (preferences) => preferences?.theme ?? DEFAULT_THEME;
export const getPageLayout = (preferences) => preferences?.pageLayout ?? DEFAULT_PAGE_LAYOUT;
export const getCombinedOrder = (preferences) => preferences?.combinedOrder ?? DEFAULT_COMBINED_ORDER;
export const getOpeningPage = (preferences) => preferences?.openingPage ?? DEFAULT_OPENING_PAGE;
export const getAddBarOrder = (preferences) => preferences?.addBarOrder ?? DEFAULT_ADD_BAR_ORDER;
export const getPageOrder = (preferences) => preferences?.pageOrder ?? DEFAULT_PAGE_ORDER;
export const getSections = (preferences) => preferences?.sections ?? DEFAULT_SECTIONS;
export const getTaskRetention = (preferences) => preferences?.taskRetention ?? DEFAULT_TASK_RETENTION;
export const showsHabits = (preferences) => getSections(preferences) !== 'tasks';
export const showsTasks = (preferences) => getSections(preferences) !== 'habits';

/**
 * Completed tasks past the retention period. A task completed before retention
 * started on this account counts from `retentionSince`, so turning the feature on
 * (or upgrading) never deletes old completed tasks at once.
 */
export function expiredTasks(tasks, preferences, now = Date.now()) {
  const period = RETENTION_MS[getTaskRetention(preferences)];
  if (!period) return [];
  const since = preferences?.retentionSince ?? now;
  return tasks.filter((task) => task.completedAt !== null && Math.max(task.completedAt, since) + period <= now);
}

/**
 * Tab ids in tab-bar order. Combined has no Tasks tab (tasks are on its single
 * page); Separate puts Tasks and Habit (the 'today' page) in the chosen order.
 * Ids never change with the order, so links, saved settings and the opening page
 * always mean the same page.
 */
export function tabOrder(preferences) {
  // Calendar and Insights are about habits: hidden in Tasks-only mode.
  const habitPages = showsHabits(preferences) ? ['calendar', 'insights'] : [];
  if (getSections(preferences) === 'habits') return ['today', ...habitPages, 'settings'];
  if (getSections(preferences) === 'tasks') return ['tasks', 'settings'];
  if (getPageLayout(preferences) === 'combined') return ['today', ...habitPages, 'settings'];
  const pages = getPageOrder(preferences) === 'habits-first' ? ['today', 'tasks'] : ['tasks', 'today'];
  return [...pages, ...habitPages, 'settings'];
}

/**
 * The page to show at launch: a valid #/page link wins (reloads, deep links);
 * otherwise Combined opens on its single Home page and Separate on the chosen
 * opening page. A link to Tasks in the Combined layout shows Home.
 */
export function launchTab(preferences, hashTab, availableTabs) {
  if (availableTabs.includes(hashTab)) return hashTab;
  if (getPageLayout(preferences) === 'combined' && availableTabs.includes('today')) return 'today';
  const opening = getOpeningPage(preferences);
  return availableTabs.includes(opening) ? opening : availableTabs[0];
}
