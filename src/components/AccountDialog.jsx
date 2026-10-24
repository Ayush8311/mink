import { useId, useState } from 'react';
import { Button } from './ui/Button.jsx';
import { Modal } from './ui/Modal.jsx';
import './HabitFormModal.css';

const friendly = (error) => {
  const text = String(error?.message ?? error ?? '');
  if (/invalid login|invalid_credentials/i.test(text)) return 'Wrong email or password.';
  if (/not confirmed/i.test(text)) return 'Confirm your email first: open the link we sent you, then sign in.';
  if (/already registered|already exists/i.test(text)) return 'An account with this email already exists. Sign in instead.';
  if (/fetch|network/i.test(text)) return 'No connection. Check your internet and try again.';
  return text || 'Something went wrong. Try again.';
};

/**
 * Sign in or create an account. What's already in this browser is kept and added
 * to the account the first time; signing in as a different account replaces this
 * browser's copy with that account's data.
 */
export function AccountDialog({ sync, onClose }) {
  const [creating, setCreating] = useState(false);
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const [info, setInfo] = useState(null);
  const formId = useId();
  const emailId = useId();
  const passwordId = useId();

  return (
    <Modal
      title={creating ? 'Create an account' : 'Sign in'}
      description="Sync your habits and tasks between this browser, the Android app and your other devices. What’s here now is kept and added to your account."
      onClose={onClose}
      size="sm"
      footer={(close) => (
        <>
          <Button variant="ghost" onClick={() => { setCreating((value) => !value); setError(null); setInfo(null); }}>
            {creating ? 'I have an account' : 'Create account'}
          </Button>
          <span className="modal-footer-spacer" />
          <Button variant="ghost" onClick={close}>
            Cancel
          </Button>
          <Button variant="primary" type="submit" form={formId} disabled={busy}>
            {busy ? 'Please wait…' : creating ? 'Create account' : 'Sign in'}
          </Button>
        </>
      )}
    >
      {(close) => (
        <form
          id={formId}
          className="habit-form"
          noValidate
          onSubmit={async (event) => {
            event.preventDefault();
            if (!email.includes('@')) return setError('Enter your email address.');
            if (password.length < 6) return setError('Use at least 6 characters for the password.');
            setBusy(true);
            setError(null);
            try {
              if (creating) {
                const { needsConfirmation } = await sync.signUp(email, password);
                if (needsConfirmation) {
                  setInfo(`Almost there: open the link we sent to ${email.trim()}, then sign in here.`);
                  setCreating(false);
                  return;
                }
              } else {
                await sync.signIn(email, password);
              }
              close();
            } catch (problem) {
              setError(friendly(problem));
            } finally {
              setBusy(false);
            }
          }}
        >
          <div className="field">
            <label htmlFor={emailId} className="field-label">
              Email
            </label>
            <div className="name-input">
              <input id={emailId} type="email" autoComplete="email" value={email} data-autofocus onChange={(event) => setEmail(event.target.value)} />
            </div>
          </div>
          <div className="field">
            <label htmlFor={passwordId} className="field-label">
              Password
            </label>
            <div className="name-input">
              <input
                id={passwordId}
                type="password"
                autoComplete={creating ? 'new-password' : 'current-password'}
                value={password}
                onChange={(event) => setPassword(event.target.value)}
              />
            </div>
          </div>
          {error && (
            <p className="field-error" role="alert">
              {error}
            </p>
          )}
          {info && (
            <p className="field-hint" role="status">
              {info}
            </p>
          )}
        </form>
      )}
    </Modal>
  );
}
