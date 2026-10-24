import { useCallback, useSyncExternalStore } from 'react';

export function useMediaQuery(query) {
  const subscribe = useCallback(
    (onChange) => {
      const list = window.matchMedia(query);
      list.addEventListener('change', onChange);
      return () => list.removeEventListener('change', onChange);
    },
    [query],
  );
  return useSyncExternalStore(subscribe, () => window.matchMedia(query).matches, () => false);
}

export const COMPACT_QUERY = '(max-width: 720px)';
/**
 * Phones (either way up) and portrait tablets get the tab-based mobile app. A phone
 * turned sideways is wider than 820px, and used to switch to the desktop layout:
 * the mobile app unmounted, so the page, open list and scroll position were lost
 * and it came back on Tasks. Short, touch-first screens now stay on the mobile app.
 */
export const MOBILE_QUERY = '(max-width: 820px), (max-height: 520px) and (pointer: coarse)';
export const usePrefersReducedMotion = () => useMediaQuery('(prefers-reduced-motion: reduce)');
