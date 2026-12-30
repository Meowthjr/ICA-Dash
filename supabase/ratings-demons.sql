-- ICA Dash: level ratings and the demon list.
-- Run this on a database that already has schema.sql: Supabase dashboard -> SQL Editor -> New query -> paste -> Run.
-- It only adds things, and running it twice is safe. (Versus needs no tables: matches go over Supabase Realtime.)
--
-- Who may do what (Row Level Security, checked on the server):
--   ratings     everyone reads; you add, change and remove only your own, and you can't rate your own level
--   demon_list  everyone reads; only moderators (public.admins) add, move and remove levels
--   records     everyone reads; you add and remove only your own; moderators can remove any

create table if not exists public.ratings (
  user_id    uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  level_id   uuid not null references public.levels (id) on delete cascade,
  stars      smallint not null check (stars between 1 and 5),
  difficulty smallint not null check (difficulty between 1 and 7), -- Easy, Normal, Hard, Harder, Insane, Extreme, Demon
  created_at timestamptz not null default now(),
  primary key (user_id, level_id)
);
create index if not exists ratings_level_idx on public.ratings (level_id);

-- A place on the list is one of the game's own levels (main_id) or an online level (level_id). An online level's code is
-- copied when it's added, so an update by its author can't make a listed level easier afterwards.
create table if not exists public.demon_list (
  id         uuid primary key default gen_random_uuid(),
  position   double precision not null, -- the lowest is the hardest; moving a level swaps two of these
  main_id    text unique check (main_id ~ '^[a-z0-9]{1,8}$'),
  level_id   uuid unique references public.levels (id) on delete cascade,
  name       text not null check (char_length(name) between 1 and 40),
  code       text check (char_length(code) between 10 and 60000 and code like 'ICA2;%'),
  author     uuid references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  check ((main_id is null) <> (level_id is null)),
  check (level_id is null or (code is not null and author is not null))
);

-- One finished run per player and level. The run is the list of button presses; the game plays it back to check that it
-- really reaches the end, and anyone can watch it.
create table if not exists public.records (
  id         uuid primary key default gen_random_uuid(),
  entry_id   uuid not null references public.demon_list (id) on delete cascade,
  user_id    uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  run        text not null check (char_length(run) between 10 and 200000),
  created_at timestamptz not null default now(),
  unique (entry_id, user_id)
);

alter table public.ratings    enable row level security;
alter table public.demon_list enable row level security;
alter table public.records    enable row level security;

revoke all on public.ratings, public.demon_list, public.records from anon, authenticated;
grant select on public.ratings, public.demon_list, public.records to anon, authenticated;
grant insert, update, delete on public.ratings, public.demon_list to authenticated;
grant insert, delete on public.records to authenticated;

drop policy if exists "ratings are public" on public.ratings;
create policy "ratings are public" on public.ratings for select using (true);
drop policy if exists "rate as yourself, not your own level" on public.ratings;
create policy "rate as yourself, not your own level" on public.ratings for insert to authenticated
  with check (user_id = auth.uid() and not exists (select 1 from public.levels l where l.id = level_id and l.author = auth.uid()));
drop policy if exists "change your own rating" on public.ratings;
create policy "change your own rating" on public.ratings for update to authenticated using (user_id = auth.uid())
  with check (user_id = auth.uid() and not exists (select 1 from public.levels l where l.id = level_id and l.author = auth.uid()));
drop policy if exists "remove your own rating" on public.ratings;
create policy "remove your own rating" on public.ratings for delete to authenticated using (user_id = auth.uid());

drop policy if exists "the demon list is public" on public.demon_list;
create policy "the demon list is public" on public.demon_list for select using (true);
drop policy if exists "moderators run the demon list" on public.demon_list;
create policy "moderators run the demon list" on public.demon_list for all to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()))
  with check (exists (select 1 from public.admins a where a.user_id = auth.uid()));

drop policy if exists "records are public" on public.records;
create policy "records are public" on public.records for select using (true);
drop policy if exists "add your own record" on public.records;
create policy "add your own record" on public.records for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "remove your own record or moderate" on public.records;
create policy "remove your own record or moderate" on public.records for delete to authenticated
  using (user_id = auth.uid() or exists (select 1 from public.admins a where a.user_id = auth.uid()));

-- The list starts with the game's four hardest levels.
insert into public.demon_list (position, main_id, name) values
  (1, 'n5', 'Zero Hour'), (2, 'l10', 'Last Light'), (3, 'l5', 'Glass Teeth'), (4, 'l9', 'Iron Hymn')
on conflict (main_id) do nothing;
