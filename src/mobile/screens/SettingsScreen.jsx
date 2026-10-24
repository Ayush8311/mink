import { useState } from 'react';
import { ArrowLeftRight, ChevronRight, Cloud, Download, Eraser, HardDrive, ListTodo, CircleCheckBig, LogOut, RefreshCw, RotateCcw, Trash2, Upload, UserRound } from 'lucide-react';
import { AccountDialog } from '../../components/AccountDialog.jsx';
import { syncConfigured } from '../../data/sync.js';
import { InstallCard } from '../../components/install/InstallCard.jsx';
import { useInstallFlow } from '../../components/install/useInstallFlow.jsx';
import { SegmentedControl } from '../../components/ui/SegmentedControl.jsx';
import { countCheckIns } from '../../lib/backup.js';
import { cx } from '../../lib/classNames.js';
import { isNativeApp } from '../../lib/platform.js';
import {
  getAddBarOrder,
  getCombinedOrder,
  getOpeningPage,
  getPageLayout,
  getPageOrder,
  getSections,
  getSplitLandscape,
  getSplitOrder,
  getTaskRetention,
  getTheme,
} from '../../lib/preferences.js';
import { ScreenHeader } from '../ScreenHeader.jsx';
import './SettingsScreen.css';

const BUILD_LABEL = new Date(__BUILD_TIME__).toLocaleString('en-US', {
  month: 'short',
  day: 'numeric',
  hour: 'numeric',
  minute: '2-digit',
});

const plural = (count, word) => `${count} ${word}${count === 1 ? '' : 's'}`;

function Row({ icon: Icon, label, detail, tone, chevron = false, onClick, leading }) {
  const content = (
    <>
      {leading ?? (
        <span className={cx('settings-row-icon', tone && `is-${tone}`)} aria-hidden="true">
          <Icon size={17} strokeWidth={2} />
        </span>
      )}
      <span className="settings-row-text">
        <span className={cx('settings-row-label', tone === 'danger' && 'is-danger')}>{label}</span>
        {detail && <span className="settings-row-detail">{detail}</span>}
      </span>
      {chevron && <ChevronRight className="settings-row-chevron" size={18} strokeWidth={2} aria-hidden="true" />}
    </>
  );
  return (
    <li>
      {onClick ? (
        <button type="button" className="settings-row is-interactive" onClick={onClick}>
          {content}
        </button>
      ) : (
        <div className="settings-row">{content}</div>
      )}
    </li>
  );
}

function Group({ title, footer, children }) {
  return (
    <section className="m-section">
      {title && <h2 className="m-section-title">{title}</h2>}
      <ul className="m-card settings-group">{children}</ul>
      {footer && <p className="m-footnote">{footer}</p>}
    </section>
  );
}

const THEME_OPTIONS = [
  { value: 'light', label: 'Light' },
  { value: 'dark', label: 'Dark' },
  { value: 'system', label: 'System' },
];

/** Only offered while mink isn't installed; once installed there is nothing to show. */
function InstallGroup() {
  const flow = useInstallFlow();
  const installed = flow.status === 'installed' || flow.status === 'just-installed';
  if (isNativeApp || (installed && !flow.dialog)) return null;

  return (
    <section className="m-section">
      <h2 className="m-section-title">App</h2>
      {!installed && (
        <div className="m-card">
          <InstallCard flow={flow} />
        </div>
      )}
      {flow.dialog}
    </section>
  );
}

const LAYOUT_OPTIONS = [
  { value: 'separate', label: 'Separate pages' },
  { value: 'combined', label: 'Combined page' },
];
const LAYOUT_HINTS = {
  separate: 'Tasks and habits on their own pages.',
  combined: 'Tasks and habits together on one page. No separate Tasks page.',
};
const ORDER_OPTIONS = [
  { value: 'tasks-first', label: 'Tasks first' },
  { value: 'habits-first', label: 'Habits first' },
];
const OPENING_OPTIONS = [
  { value: 'tasks', label: 'Tasks' },
  { value: 'today', label: 'Habit' },
];
const PAGE_ORDER_OPTIONS = [
  { value: 'tasks-first', label: 'Tasks first' },
  { value: 'habits-first', label: 'Habit first' },
];
const ADD_BAR_ORDER_OPTIONS = [
  { value: 'habits-first', label: 'habits-tasks' },
  { value: 'tasks-first', label: 'tasks-habits' },
];

function AppearanceGroup({ store }) {
  const { preferences } = store.state;
  const theme = getTheme(preferences);
  const layout = getPageLayout(preferences);
  const order = getCombinedOrder(preferences);
  const opening = getOpeningPage(preferences);
  const pageOrder = getPageOrder(preferences);
  const addBarOrder = getAddBarOrder(preferences);
  return (
    <section className="m-section">
      <h2 className="m-section-title" id="appearance-title">
        Appearance
      </h2>
      <div className="m-card settings-appearance">
        <SegmentedControl options={THEME_OPTIONS} value={theme} onChange={store.setTheme} label="Appearance" />
        <p className="settings-appearance-hint">
          {theme === 'system' ? 'Follows your device’s light or dark setting.' : `Always ${theme}.`}
        </p>
      </div>
      <h2 className="m-section-title settings-subtitle" id="layout-title">
        Layout
      </h2>
      <div className="m-card settings-appearance">
        {getSections(preferences) === 'both' ? (
        <>
        <SegmentedControl options={LAYOUT_OPTIONS} value={layout} onChange={store.setPageLayout} label="Page layout" />
        <p className="settings-appearance-hint">{LAYOUT_HINTS[layout]}</p>
        {layout === 'combined' ? (
          <div className="settings-subsetting">
            <p className="settings-subsetting-label" id="combined-order-label">
              Combined page order
            </p>
            <SegmentedControl options={ORDER_OPTIONS} value={order} onChange={store.setCombinedOrder} label="Combined page order" />
            <p className="settings-appearance-hint">Which section comes first on the combined page.</p>
          </div>
        ) : (
          <>
            <div className="settings-subsetting">
              <p className="settings-subsetting-label" id="page-order-label">
                Page order
              </p>
              <SegmentedControl options={PAGE_ORDER_OPTIONS} value={pageOrder} onChange={store.setPageOrder} label="Page order" />
              <p className="settings-appearance-hint">The order of the Tasks and Habit pages in the tab bar.</p>
            </div>
            <div className="settings-subsetting">
              <p className="settings-subsetting-label" id="opening-page-label">
                Opening page
              </p>
              <SegmentedControl options={OPENING_OPTIONS} value={opening} onChange={store.setOpeningPage} label="Opening page" />
              <p className="settings-appearance-hint">The page the app opens on next time.</p>
            </div>
          </>
        )}
        <div className="settings-subsetting">
          <p className="settings-subsetting-label" id="add-bar-order-label">
            Add New - Order
          </p>
          <SegmentedControl
            options={ADD_BAR_ORDER_OPTIONS}
            value={addBarOrder}
            onChange={store.setAddBarOrder}
            label="Add New - Order"
          />
          <p className="settings-appearance-hint">
            {addBarOrder === 'tasks-first'
              ? 'Task on the left of the Add new bar and first in Add new; Habit on the right.'
              : 'Habit on the left of the Add new bar and first in Add new; Task on the right.'}
          </p>
        </div>
        </>
        ) : null}
        <SplitGroup store={store} />
      </div>
    </section>
  );
}

const SECTION_OPTIONS = [
  { value: 'both', label: 'Both' },
  { value: 'habits', label: 'Habits only' },
  { value: 'tasks', label: 'Tasks only' },
];
const SECTION_HINTS = {
  both: 'Habits and tasks are both shown.',
  habits: 'Tasks are hidden, never deleted. Switch back any time.',
  tasks: 'Habits, the calendar and insights are hidden, never deleted.',
};
const RETENTION_OPTIONS = [
  { value: 'never', label: 'Never automatically' },
  { value: '1d', label: 'After 1 day' },
  { value: '2d', label: 'After 2 days (default)' },
  { value: '7d', label: 'After 7 days' },
  { value: '30d', label: 'After 30 days' },
];

function describeSync(status) {
  if (!status) return 'Signed in';
  if (status.phase === 'syncing') return 'Syncing…';
  if (status.phase === 'offline') return 'Offline · changes sync when you’re back online';
  if (status.phase === 'error') return status.message ?? 'Sync problem. Will retry.';
  if (status.lastSyncedAt) return `Synced ${new Date(status.lastSyncedAt).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}`;
  return 'Signed in';
}

function AccountGroup({ store, confirm }) {
  const [open, setOpen] = useState(false);
  const status = store.syncStatus;
  const user = status?.user;
  return (
    <Group
      title="Account and sync"
      footer={
        !syncConfigured
          ? 'Cloud sync isn’t set up for this site.'
          : user
            ? 'Your habits, tasks and settings sync with the Android app and your other devices.'
            : 'Everything is saved in this browser. Sign in to sync with your phone and other computers.'
      }
    >
      {user ? (
        <>
          <Row icon={UserRound} tone="accent" label={user.email} detail={describeSync(status)} />
          <Row icon={RefreshCw} label="Sync now" onClick={() => store.sync.sync({ full: true })} />
          <Row
            icon={LogOut}
            label="Sign out"
            onClick={() => {
              const pending = store.sync.pendingCount();
              confirm({
                title: 'Sign out?',
                message: `${pending > 0 ? `${pending} changes haven’t synced yet and will be lost. ` : ''}Your data stays in your account; this browser’s copy is removed until you sign in again.`,
                confirmLabel: 'Sign out',
                onConfirm: () => store.sync.signOut(),
              });
            }}
          />
        </>
      ) : (
        <Row
          icon={Cloud}
          tone="accent"
          label="Sign in or create an account"
          detail={syncConfigured ? 'Sync across devices' : 'Not available'}
          chevron={syncConfigured}
          onClick={syncConfigured ? () => setOpen(true) : undefined}
        />
      )}
      {open && <AccountDialog sync={store.sync} onClose={() => setOpen(false)} />}
    </Group>
  );
}

function SectionsGroup({ store }) {
  const sections = getSections(store.state.preferences);
  return (
    <section className="m-section">
      <h2 className="m-section-title">Sections</h2>
      <div className="m-card settings-appearance">
        <SegmentedControl options={SECTION_OPTIONS} value={sections} onChange={(value) => store.setPreference('sections', value)} label="Sections" />
        <p className="settings-appearance-hint">{SECTION_HINTS[sections]}</p>
      </div>
    </section>
  );
}

function TasksGroup({ store, confirm }) {
  const retention = getTaskRetention(store.state.preferences);
  const completed = store.state.tasks.filter((task) => task.completedAt !== null).length;
  return (
    <section className="m-section">
      <h2 className="m-section-title">Tasks</h2>
      <div className="m-card settings-appearance">
        <p className="settings-subsetting-label">Delete completed tasks</p>
        <div className="settings-radio-list" role="radiogroup" aria-label="Delete completed tasks">
          {RETENTION_OPTIONS.map((option) => (
            <label key={option.value} className="settings-radio">
              <input
                type="radio"
                name="task-retention"
                value={option.value}
                checked={retention === option.value}
                onChange={() => store.setPreference('taskRetention', option.value)}
              />
              <span>{option.label}</span>
            </label>
          ))}
        </div>
        <p className="settings-appearance-hint">
          {retention === 'never'
            ? 'Completed tasks stay until you delete them.'
            : 'Counted from when each task was completed. Reopened and unfinished tasks are never deleted.'}
        </p>
      </div>
      <ul className="m-card settings-group settings-group-spaced">
        <Row
          icon={Trash2}
          tone="danger"
          label="Clear completed tasks"
          detail={completed > 0 ? 'Only completed tasks are deleted' : 'No completed tasks'}
          onClick={
            completed > 0
              ? () =>
                  confirm({
                    title: 'Delete all completed tasks?',
                    message: `${plural(completed, 'completed task')} will be deleted on all your devices. Active tasks stay.`,
                    confirmLabel: 'Delete',
                    onConfirm: () => store.clearCompletedTasks(),
                  })
              : undefined
          }
        />
      </ul>
    </section>
  );
}

/** [ Tasks | Habits ]: the landscape split arrangement and the swap control. */
function SplitGroup({ store }) {
  const { preferences } = store.state;
  const on = getSplitLandscape(preferences);
  const order = getSplitOrder(preferences);
  const both = getSections(preferences) === 'both';
  const [left, right] = order === 'habits-tasks' ? ['Habits', 'Tasks'] : ['Tasks', 'Habits'];
  const icon = (name) => (name === 'Tasks' ? <ListTodo size={16} strokeWidth={2} aria-hidden="true" /> : <CircleCheckBig size={16} strokeWidth={2} aria-hidden="true" />);
  return (
    <div className="settings-subsetting">
      <label className="settings-switch">
        <span>
          <span className="settings-subsetting-label">Landscape split view</span>
          <span className="settings-appearance-hint">
            {both ? 'Tasks and Habits side by side on a phone or tablet held sideways.' : 'Needs both sections enabled.'}
          </span>
        </span>
        <input type="checkbox" role="switch" checked={on} onChange={(event) => store.setPreference('splitLandscape', event.target.checked)} />
      </label>
      {on && (
        <>
          <div className="split-diagram" aria-label={`Landscape: ${left} on the left, ${right} on the right`} role="img">
            <span>{icon(left)}{left}</span>
            <span>{icon(right)}{right}</span>
          </div>
          <button
            type="button"
            className="split-swap"
            onClick={() => store.setPreference('splitOrder', order === 'habits-tasks' ? 'tasks-habits' : 'habits-tasks')}
          >
            <ArrowLeftRight size={16} strokeWidth={2} aria-hidden="true" />
            Swap sides
          </button>
        </>
      )}
    </div>
  );
}

export function SettingsScreen({ store, confirm, backup }) {
  const { habits, tasks } = store.state;
  const checkIns = countCheckIns(store.state);
  const sections = getSections(store.state.preferences);

  return (
    <div className="settings-screen">
      <ScreenHeader title="Settings" />

      <AccountGroup store={store} confirm={confirm} />

      <SectionsGroup store={store} />

      {sections !== 'habits' && <TasksGroup store={store} confirm={confirm} />}

      <AppearanceGroup store={store} />

      <InstallGroup />


      <Group
        title="Data"
        footer={
          backup.status ??
          'A backup is a file in the same format on the web and on Android.'
        }
      >
        <Row
          icon={HardDrive}
          label="In this browser"
          detail={`${plural(habits.length, 'habit')} · ${plural(checkIns, 'check-in')} · ${plural(tasks.length, 'task')}`}
        />
        <Row icon={Download} label="Export backup" detail="Save a copy as a file" onClick={backup.exportData} />
        <Row icon={Upload} label="Import backup" detail="Replace data from a backup file" onClick={backup.chooseFile} />
      </Group>

      {sections !== 'tasks' && (
      <Group title="Reset">
        <Row
          icon={RotateCcw}
          label="Reset to default habits"
          onClick={() =>
            confirm({
              title: 'Reset to default habits?',
              message: 'Your habits and check-ins will be replaced with the default habits, with no check-ins. Your tasks stay.',
              confirmLabel: 'Reset',
              onConfirm: store.resetToDefaults,
            })
          }
        />
        <Row
          icon={Eraser}
          label="Clear all check-ins"
          tone="danger"
          onClick={() =>
            confirm({
              title: 'Clear all check-ins?',
              message: `Your habits stay, but ${plural(checkIns, 'check-in')} will be removed. This can’t be undone.`,
              confirmLabel: 'Clear check-ins',
              onConfirm: store.clearCompletions,
            })
          }
        />
        <Row
          icon={Trash2}
          label="Delete all habits"
          tone="danger"
          onClick={() =>
            confirm({
              title: 'Delete all habits?',
              message: `${plural(habits.length, 'habit')} and ${plural(checkIns, 'check-in')} will be removed so you can start fresh. Your tasks stay. This can’t be undone.`,
              confirmLabel: 'Delete everything',
              onConfirm: store.deleteEverything,
            })
          }
        />
      </Group>
      )}

      <p className="settings-version">
        mink · version {__APP_VERSION__} · built {BUILD_LABEL}
      </p>
    </div>
  );
}
