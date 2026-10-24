import { test } from 'node:test';
import assert from 'node:assert/strict';

// The real Modal module imports React and CSS; only its scroll lock is tested here,
// with a minimal stand-in for document.body.
globalThis.document = { body: { style: { overflow: '' } } };
const source = await import('node:fs').then((fs) => fs.readFileSync(new URL('../src/components/ui/Modal.jsx', import.meta.url), 'utf8'));
const lockSource = source.slice(source.indexOf('let openDialogs'), source.indexOf('export function Modal('));
const { lockPageScroll } = await import(`data:text/javascript,${encodeURIComponent(lockSource)}`);

test('stacked dialogs closed out of order leave the page scrollable (the stuck-scroll bug)', () => {
  const form = lockPageScroll();
  const confirm = lockPageScroll();
  assert.equal(document.body.style.overflow, 'hidden');
  form(); // the form closes first (e.g. deleting what it edits)
  assert.equal(document.body.style.overflow, 'hidden');
  confirm();
  assert.equal(document.body.style.overflow, '');
});

test('unlocking twice is harmless', () => {
  const unlock = lockPageScroll();
  assert.equal(unlock(), true);
  assert.equal(unlock(), false);
  assert.equal(document.body.style.overflow, '');
});
