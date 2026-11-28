-- Reminders use the existing account-scoped, per-key LWW settings transport.
alter table public.user_settings drop constraint user_settings_key_check;
alter table public.user_settings add constraint user_settings_key_check check (
  key ~ '^[A-Za-z][A-Za-z0-9_]{0,63}$'
  or key ~ '^reminder[.](task|habit)[.][0-9a-f]{64}$'
);
