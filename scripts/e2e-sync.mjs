// End-to-end check of the web app's sync code (src/data/sync.js) against a real
// Supabase project, run in Node with a stand-in browser environment.
//   VITE_SUPABASE_URL=… VITE_SUPABASE_PUBLISHABLE_KEY=… \
//   node scripts/e2e-sync.mjs <email> <password> <action> [args]
// Actions: show | add-task <name> | delete-task <name> | set <key> <json> | add-list <name> | reorder-lists
const store = new Map();
globalThis.window = {
  localStorage: { getItem: (k) => store.get(k) ?? null, setItem: (k, v) => store.set(k, String(v)), removeItem: (k) => store.delete(k) },
  setTimeout, clearTimeout, setInterval: () => 0, addEventListener() {}, location: { origin: 'http://localhost', pathname: '/' },
};
globalThis.document = { visibilityState: 'hidden', addEventListener() {} };
globalThis.localStorage = window.localStorage;

const { createSync } = await import('../src/data/sync.js');
const { appReducer } = await import('../src/data/appReducer.js');
const [email, password, action = 'show', ...args] = process.argv.slice(2);

let state = { habits: [], completions: {}, tasks: [], taskLists: [], preferences: {} };
const sync = createSync({ getState: () => state, applyRemote: (next) => { state = next; }, onStatus() {}, initialPristine: true });
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
await sync.signIn(email, password);
for (let i = 0; i < 40 && sync.status.phase !== 'idle'; i++) await wait(250);
const dispatch = async (a) => {
  const next = appReducer(state, a);
  sync.recordLocal(state, next);
  state = next;
  await sync.sync();
};
if (action === 'add-task') await dispatch({ type: 'addTask', task: { id: `web-${Date.now()}`, name: args[0], notes: '', dueDate: null, dueTime: null, priority: 'low', completedAt: null, createdAt: Date.now() } });
if (action === 'delete-task') await dispatch({ type: 'deleteTask', id: state.tasks.find((t) => t.name === args[0])?.id });
if (action === 'set') await dispatch({ type: 'setPreference', key: args[0], value: JSON.parse(args[1]) });
if (action === 'add-list') await dispatch({ type: 'addTaskList', list: { id: `list-${Date.now()}`, name: args[0], createdAt: Date.now() } });
if (action === 'reorder-lists') await dispatch({ type: 'reorderTaskLists', ids: [...state.taskLists].reverse().map((l) => l.id) });
console.log(JSON.stringify({
  status: sync.status.phase, message: sync.status.message, pending: sync.pendingCount(),
  habits: state.habits.map((h) => h.name), checkIns: Object.values(state.completions).reduce((n, r) => n + Object.keys(r).length, 0),
  tasks: state.tasks.map((t) => `${t.name}${t.completedAt ? ' ✓' : ''}${t.listId ? ' [' + state.taskLists.find((l) => l.id === t.listId)?.name + ']' : ''}`),
  lists: state.taskLists.map((l) => l.name), preferences: state.preferences,
}, null, 1));
process.exit(0);
