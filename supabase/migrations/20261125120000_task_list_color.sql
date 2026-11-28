-- Existing lists use the client's neutral appearance until a color is chosen.
alter table public.task_lists
  add column color text check (color is null or color ~ '^#[0-9A-Fa-f]{6}$');
