create table if not exists public.abasto_items (
  box_name text not null,
  item_id text not null,
  payload jsonb not null default '{}'::jsonb,
  deleted boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (box_name, item_id)
);

create index if not exists idx_abasto_items_updated on public.abasto_items(updated_at);

alter table public.abasto_items enable row level security;

create policy "Acceso publico granular abasto_items"
on public.abasto_items for all
using (true)
with check (true);
