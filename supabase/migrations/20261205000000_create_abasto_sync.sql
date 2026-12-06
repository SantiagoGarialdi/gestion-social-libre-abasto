create table if not exists public.abasto_sync (
  box_name text primary key,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.abasto_sync enable row level security;

create policy "Permitir lectura y escritura publica"
on public.abasto_sync for all
using (true)
with check (true);
