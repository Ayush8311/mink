// Cloud sync for the web app (Windows, macOS, browsers), against the same Supabase
// tables and rules as the Android app. Local-first: the app keeps saving to
// LocalStorage exactly as before; this module pushes the changes it records
// (syncModel.recordChanges) and merges remote changes back into the app state.
//
//   push  pending rows are upserted (idempotent) in dependency order
//   pull  rows changed since this browser's cursor (one minute of overlap),
//         merged with the server's rules; a full pull after sign-in and daily
//   when  after local changes (debounced), on reconnect, when the tab becomes
//         visible, every few minutes while visible, and on realtime notifications
//         (only a hint: correctness never depends on them)

import { createClient } from '@supabase/supabase-js';
import { TABLES, adoptAll, confirmPushed, emptyMeta, hasData, mergeRemote, pendingRows, recordChanges } from './syncModel.js';

const META_KEY = 'mink.sync.v1';
// Vite provides these at build time; scripts and tests running in Node read process.env.
const ENV = import.meta.env ?? globalThis.process?.env ?? {};
const URL = ENV.VITE_SUPABASE_URL ?? '';
const KEY = ENV.VITE_SUPABASE_PUBLISHABLE_KEY ?? '';
const CONFLICT = { habits: 'user_id,id', habit_completions: 'user_id,habit_id,day', task_lists: 'user_id,id', tasks: 'user_id,id', user_settings: 'user_id,key' };
const PAGE = 1000;
const FULL_INTERVAL = 24 * 3600e3;

export const syncConfigured = URL.startsWith('https://') && KEY.length > 0;

let client = null;
export function getSupabase() {
  if (!syncConfigured) return null;
  client ??= createClient(URL, KEY, {
    auth: { persistSession: true, autoRefreshToken: true, storageKey: 'mink.auth', detectSessionInUrl: true },
  });
  return client;
}

function loadMeta() {
  try {
    const raw = window.localStorage.getItem(META_KEY);
    if (raw) return { ...emptyMeta(), ...JSON.parse(raw) };
  } catch {
    // Unreadable bookkeeping: start over (data itself is untouched).
  }
  return null;
}

function saveMeta(meta) {
  try {
    window.localStorage.setItem(META_KEY, JSON.stringify(meta));
  } catch {
    // Storage full or blocked: the next change tries again.
  }
}

const EMPTY_STATE = { habits: [], completions: {}, tasks: [], taskLists: [], preferences: {} };

/**
 * `getState()` returns the current app state; `applyRemote(state)` replaces it
 * without being recorded as a local change; `onStatus(status)` reports progress.
 */
export function createSync({ getState, applyRemote, onStatus, initialPristine = false }) {
  const supabase = getSupabase();
  let meta = loadMeta();
  if (!meta) {
    // First run with sync: everything already saved here is local data that a
    // first sign-in uploads (stamped 1, so a cloud copy of the same id wins).
    meta = adoptAll(emptyMeta(), getState());
    meta.pristine = initialPristine;
    saveMeta(meta);
  }
  let user = null;
  let running = null;
  let again = false;
  let timer = 0;
  let channel = null;
  let status = { phase: supabase ? 'signed-out' : 'unavailable', lastSyncedAt: null, message: null, user: null };

  const report = (patch) => {
    status = { ...status, ...patch, user };
    onStatus?.(status);
  };

  /** Called by the store after every local change. */
  function recordLocal(before, after) {
    recordChanges(meta, before, after);
    saveMeta(meta);
    if (user) schedule(1500);
  }

  function schedule(delay = 0) {
    window.clearTimeout(timer);
    timer = window.setTimeout(() => sync(), delay);
  }

  async function sync({ full = false } = {}) {
    if (!supabase || !user) return;
    if (running) {
      again = true;
      return running;
    }
    running = (async () => {
      report({ phase: 'syncing', message: null });
      try {
        const doFull = full || Date.now() - (meta.lastFull ?? 0) > FULL_INTERVAL;
        const problem = await push();
        await pull(doFull);
        if (doFull) meta.lastFull = Date.now();
        saveMeta(meta);
        report({ phase: problem ? 'error' : 'idle', lastSyncedAt: Date.now(), message: problem });
      } catch (error) {
        const offline = typeof navigator !== 'undefined' && navigator.onLine === false;
        report({ phase: offline ? 'offline' : 'error', message: offline ? 'Offline. Changes sync when you’re back online.' : (error?.message ?? 'Sync failed. Will retry.') });
      } finally {
        running = null;
        if (again) {
          again = false;
          schedule(200);
        }
      }
    })();
    return running;
  }

  async function push() {
    const rows = pendingRows(meta, getState(), user.id);
    let problem = null;
    for (const table of TABLES) {
      const list = rows[table];
      if (!list?.length) continue;
      // PostgREST applies a batch's combined columns to every row.
      const groups = table === 'task_lists'
        ? [list.filter((row) => 'color' in row), list.filter((row) => !('color' in row))]
        : [list];
      for (const group of groups) {
        for (let start = 0; start < group.length; start += 200) {
          const batch = group.slice(start, start + 200);
          const { error } = await supabase.from(table).upsert(batch, { onConflict: CONFLICT[table], ignoreDuplicates: false });
          if (!error) {
            confirmPushed(meta, table, batch);
            continue;
          }
          if (isTransient(error)) throw error;
          // One refused row must not hold back the others: retry them one by one.
          for (const row of batch) {
            const single = await supabase.from(table).upsert([row], { onConflict: CONFLICT[table] });
            if (single.error) {
              if (isTransient(single.error)) throw single.error;
              problem = `Some changes couldn’t be synced yet (${single.error.message}).`;
            } else {
              confirmPushed(meta, table, [row]);
            }
          }
        }
      }
      saveMeta(meta);
    }
    return problem;
  }

  async function pull(full) {
    let state = getState();
    let changed = false;
    for (const table of TABLES) {
      const cursor = full ? null : meta.cursors[table];
      const since = cursor ? new Date(new Date(cursor).getTime() - 60_000).toISOString() : null;
      let newest = cursor;
      for (let offset = 0; ; offset += PAGE) {
        let query = supabase.from(table).select('*').order('server_updated_at', { ascending: true }).range(offset, offset + PAGE - 1);
        if (since) query = query.gte('server_updated_at', since);
        const { data, error } = await query;
        if (error) throw error;
        const merged = mergeRemote(meta, state, table, data);
        if (merged.changed) {
          state = merged.state;
          changed = true;
        }
        for (const row of data) if (!newest || new Date(row.server_updated_at) > new Date(newest)) newest = row.server_updated_at;
        if (data.length < PAGE) break;
      }
      if (newest) meta.cursors[table] = newest;
    }
    if (changed) applyRemote(state);
  }

  /**
   * Whose data this browser holds. Local-only data is merged into the first
   * account that signs in (untouched default habits are dropped when that account
   * already has data). Another account's data is never merged: it is replaced.
   */
  async function adopt(nextUser) {
    if (meta.owner === nextUser.id) return;
    let wipe = meta.owner !== null;
    if (!wipe && meta.pristine) {
      const { data } = await supabase.from('habits').select('id').eq('deleted', false).limit(1);
      const { data: tasks } = await supabase.from('tasks').select('id').eq('deleted', false).limit(1);
      wipe = (data?.length ?? 0) + (tasks?.length ?? 0) > 0;
    }
    if (wipe) {
      meta = emptyMeta();
      applyRemote(EMPTY_STATE);
    }
    meta.owner = nextUser.id;
    meta.lastFull = 0;
    saveMeta(meta);
  }

  function subscribe() {
    channel?.unsubscribe();
    channel = supabase.channel(`mink-${user.id}`);
    for (const table of TABLES) {
      channel.on('postgres_changes', { event: '*', schema: 'public', table, filter: `user_id=eq.${user.id}` }, () => schedule(400));
    }
    channel.subscribe((state) => {
      // Back after a disconnection: catch up on anything missed.
      if (state === 'SUBSCRIBED') schedule(0);
    });
  }

  async function onSession(session) {
    const nextUser = session?.user ?? null;
    if (nextUser?.id === user?.id) return;
    if (!nextUser) {
      user = null;
      channel?.unsubscribe();
      channel = null;
      report({ phase: 'signed-out', message: null });
      return;
    }
    user = { id: nextUser.id, email: nextUser.email };
    report({ phase: 'syncing' });
    await adopt(user);
    subscribe();
    await sync({ full: true });
  }

  if (supabase) {
    supabase.auth.getSession().then(({ data }) => onSession(data.session));
    supabase.auth.onAuthStateChange((_event, session) => {
      // Run outside the auth callback (supabase-js holds a lock while it runs).
      window.setTimeout(() => onSession(session), 0);
    });
    window.addEventListener('online', () => schedule(300));
    document.addEventListener('visibilitychange', () => {
      if (document.visibilityState === 'visible') schedule(0);
    });
    window.setInterval(() => {
      if (document.visibilityState === 'visible') schedule(0);
    }, 5 * 60e3);
  }

  return {
    recordLocal,
    sync,
    get status() {
      return status;
    },
    pendingCount: () => Object.values(meta.pending).reduce((sum, list) => sum + list.length, 0),
    markPristine(value) {
      meta.pristine = value;
      saveMeta(meta);
    },
    async signIn(email, password) {
      const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
      if (error) throw error;
    },
    async signUp(email, password) {
      const { data, error } = await supabase.auth.signUp({
        email: email.trim(),
        password,
        options: { emailRedirectTo: window.location.origin + window.location.pathname },
      });
      if (error) throw error;
      return { needsConfirmation: !data.session };
    },
    /** The cloud keeps the data; this browser's copy is removed. */
    async signOut() {
      try {
        await sync();
      } catch {
        // Signing out still works offline; unsynced changes were confirmed by the user.
      }
      await supabase.auth.signOut({ scope: 'local' });
      meta = emptyMeta();
      meta.pristine = true;
      saveMeta(meta);
      applyRemote(EMPTY_STATE);
    },
  };
}

/** Network failures, expired tokens and server trouble are retried; refused rows are not. */
function isTransient(error) {
  const code = String(error?.code ?? '');
  if (!code) return true; // fetch failed: no answer from the server
  if (code === 'PGRST301' || code === 'PGRST303') return true; // token expired or invalid
  return /^(08|53|57|58|XX)/.test(code); // connection, resources, shutdown, internal
}

export { hasData };
