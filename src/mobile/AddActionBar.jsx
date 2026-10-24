import { memo, useEffect, useRef } from 'react';
import { ChevronLeft, ChevronRight, Plus } from 'lucide-react';
import { usePrefersReducedMotion } from '../hooks/useMediaQuery.js';
import { tapFeedback } from '../lib/haptics.js';
import { classifyMovement, knobOffset, resolveSwipe } from '../lib/swipe.js';
import './AddActionBar.css';

const COMMIT_ANIMATION = 170;
const REOPEN_LOCK = 700;

const LABELS = { habit: 'Habit', task: 'Task' };

/**
 * The add control. Tap: the Add new sheet. Swipe towards a side: that side's kind
 * (Habit on the left and Task on the right by default; `order` 'tasks-first' swaps
 * them, from Settings). The knob follows the finger through direct style writes
 * (no React render per move), and each gesture can open at most one form.
 */
export const AddActionBar = memo(function AddActionBar({ order = 'habits-first', single = null, onTap, onTask, onHabit }) {
  const left = order === 'tasks-first' ? 'task' : 'habit';
  const right = left === 'task' ? 'habit' : 'task';
  // Only one kind can be added (inside a task list, or with a section hidden): the
  // bar widens, the knob moves to the other end and that kind's side becomes a
  // wide area. Tapping then adds that kind directly.
  const singleSide = single ? (single === right ? 'right' : 'left') : null;
  const singleRef = useRef(singleSide);
  singleRef.current = singleSide;
  const barRef = useRef(null);
  const knobRef = useRef(null);
  const maskRef = useRef(null);
  const gesture = useRef(null);
  const frame = useRef(0);
  const lockedUntil = useRef(0);
  const suppressClick = useRef(false);
  const reducedMotion = usePrefersReducedMotion();

  useEffect(() => () => window.cancelAnimationFrame(frame.current), []);

  // The knob carries a white copy of the "Habit" and "Task" labels, clipped to the
  // knob and moved the opposite way, so it lines up exactly with the real labels.
  // Wherever the green knob covers a label, the white copy shows on green; elsewhere
  // the original grey label shows on the track. Both stay readable at every point.
  useEffect(() => {
    const bar = barRef.current;
    const knob = knobRef.current;
    const measure = () => {
      bar.style.setProperty('--bar-w', `${bar.clientWidth}px`);
      bar.style.setProperty('--bar-h', `${bar.clientHeight}px`);
      bar.style.setProperty('--knob-w', `${knob.offsetWidth}px`);
      bar.style.setProperty('--knob-h', `${knob.offsetHeight}px`);
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(bar);
    observer.observe(knob);
    return () => observer.disconnect();
  }, []);

  const travel = () => {
    const bar = barRef.current;
    const knob = knobRef.current;
    const free = bar.clientWidth - knob.offsetWidth - 12;
    return Math.max(0, singleRef.current ? free : free / 2);
  };

  const setOffset = (x, animate) => {
    const bar = barRef.current;
    const knob = knobRef.current;
    if (!bar || !knob) return;
    const mask = maskRef.current;
    const transition = animate && !reducedMotion ? '' : 'none';
    knob.style.transition = transition;
    knob.style.transform = x ? `translate3d(${x}px, 0, 0)` : '';
    if (mask) {
      mask.style.transition = transition;
      mask.style.transform = x ? `translate3d(${-x}px, 0, 0)` : '';
    }
    const limit = travel() || 1;
    bar.style.setProperty('--swipe', String(Math.max(-1, Math.min(1, x / limit))));
  };

  const finish = (dx, max) => {
    let target = resolveSwipe(dx, max);
    // In single mode only the kind's own side acts.
    if (singleRef.current && target && (target === 'task' ? 'right' : 'left') !== singleRef.current) target = null;
    barRef.current?.classList.remove('is-dragging');
    if (!target) {
      setOffset(0, true);
      return;
    }
    lockedUntil.current = Date.now() + REOPEN_LOCK;
    tapFeedback();
    // resolveSwipe answers by side: 'task' is the right side, 'habit' the left.
    const side = target === 'task' ? 'right' : 'left';
    const kind = side === 'right' ? right : left;
    setOffset(side === 'right' ? max : -max, true);
    window.setTimeout(
      () => {
        (kind === 'task' ? onTask : onHabit)();
        setOffset(0, false);
      },
      reducedMotion ? 0 : COMMIT_ANIMATION,
    );
  };

  const onPointerDown = (event) => {
    if (event.pointerType === 'mouse' && event.button !== 0) return;
    if (Date.now() < lockedUntil.current) return;
    suppressClick.current = false;
    gesture.current = { id: event.pointerId, x0: event.clientX, y0: event.clientY, mode: 'pending', dx: 0, max: travel() };
  };

  const onPointerMove = (event) => {
    const current = gesture.current;
    if (!current || current.id !== event.pointerId || current.mode === 'scroll') return;
    const dx = event.clientX - current.x0;
    const dy = event.clientY - current.y0;
    if (current.mode === 'pending') {
      current.mode = classifyMovement(dx, dy);
      if (current.mode !== 'drag') return;
      suppressClick.current = true;
      barRef.current.classList.add('is-dragging');
      barRef.current.setPointerCapture?.(event.pointerId);
    }
    // Follow the finger; past the end, resist (rubber band) instead of stopping dead.
    const side = singleRef.current;
    current.dx = side && Math.sign(dx) !== (side === 'right' ? 1 : -1)
      ? Math.sign(dx) * Math.min(Math.abs(dx) * 0.2, 20)
      : knobOffset(dx, current.max);
    window.cancelAnimationFrame(frame.current);
    frame.current = window.requestAnimationFrame(() => setOffset(current.dx, false));
  };

  const onPointerUp = (event) => {
    const current = gesture.current;
    if (!current || current.id !== event.pointerId) return;
    gesture.current = null;
    window.cancelAnimationFrame(frame.current);
    if (current.mode === 'drag') {
      finish(current.dx, current.max);
      // Touch drags don't produce a click to consume this, so it must expire, or a
      // later keyboard or accessibility activation of the bar would be ignored.
      window.setTimeout(() => {
        suppressClick.current = false;
      }, 400);
    }
  };

  const onPointerCancel = () => {
    const current = gesture.current;
    gesture.current = null;
    window.cancelAnimationFrame(frame.current);
    if (current?.mode === 'drag') {
      barRef.current?.classList.remove('is-dragging');
      setOffset(0, true);
    }
  };

  return (
    <div className={single ? 'add-bar-dock is-single' : 'add-bar-dock'}>
      <button
        ref={barRef}
        type="button"
        className={singleSide ? `add-bar is-single is-single-${singleSide}` : 'add-bar'}
        aria-haspopup={single ? undefined : 'dialog'}
        aria-label={single ? `New ${single}` : `Add new. Opens a choice of habit or task. Swipe right for a new ${right}, or left for a new ${left}.`}
        onPointerDown={onPointerDown}
        onPointerMove={onPointerMove}
        onPointerUp={onPointerUp}
        onPointerCancel={onPointerCancel}
        onClick={() => {
          if (suppressClick.current) {
            suppressClick.current = false;
            return;
          }
          if (Date.now() < lockedUntil.current) return;
          lockedUntil.current = Date.now() + REOPEN_LOCK;
          tapFeedback();
          if (single) (single === 'task' ? onTask : onHabit)();
          else onTap();
        }}
      >
        <span className="add-bar-hint is-left" aria-hidden="true">
          <ChevronLeft size={17} strokeWidth={2.2} />
          {LABELS[left]}
        </span>
        <span ref={knobRef} className="add-bar-knob" aria-hidden="true">
          <span ref={maskRef} className="add-bar-knob-mask">
            <span className="add-bar-hint is-left">
              <ChevronLeft size={17} strokeWidth={2.2} />
              {LABELS[left]}
            </span>
            <span className="add-bar-hint is-right">
              {LABELS[right]}
              <ChevronRight size={17} strokeWidth={2.2} />
            </span>
          </span>
          <span className="add-bar-knob-label">
            <Plus size={19} strokeWidth={2.4} />
            {single ? `New ${single}` : 'Add new'}
          </span>
        </span>
        <span className="add-bar-hint is-right" aria-hidden="true">
          {LABELS[right]}
          <ChevronRight size={17} strokeWidth={2.2} />
        </span>
      </button>
    </div>
  );
});
