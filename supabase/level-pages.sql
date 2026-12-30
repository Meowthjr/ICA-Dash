-- ICA Dash: level pages and the full rating system.
-- Run this on a database that already has schema.sql and ratings-demons.sql: Supabase dashboard -> SQL Editor -> New query -> paste -> Run.
-- It only adds things, and running it twice is safe. The game also works without it (no descriptions and no official ratings then).
--
--   levels.about      the creator's own words about the level, shown on its page
--   ratings.progress  how far the player had got when they voted; the game counts difficulty votes from players who beat it three times.
--                     The game sends this number itself, so treat it as a hint, not as proof
--   level_rates       the official rating: moderators (public.admins) set the difficulty and can feature a level. Everyone reads it

alter table public.levels  add column if not exists about text not null default '' check (char_length(about) <= 200);
alter table public.ratings add column if not exists progress smallint not null default 0 check (progress between 0 and 100);

create table if not exists public.level_rates (
  level_id   uuid primary key references public.levels (id) on delete cascade,
  difficulty smallint not null check (difficulty between 1 and 7), -- Easy, Normal, Hard, Harder, Insane, Extreme, Demon
  featured   boolean not null default false,
  rated_by   uuid default auth.uid() references public.profiles (id) on delete set null,
  rated_at   timestamptz not null default now()
);
alter table public.level_rates enable row level security;
revoke all on public.level_rates from anon, authenticated;
grant select on public.level_rates to anon, authenticated;
grant insert, update, delete on public.level_rates to authenticated;

drop policy if exists "official ratings are public" on public.level_rates;
create policy "official ratings are public" on public.level_rates for select using (true);
drop policy if exists "moderators rate levels" on public.level_rates;
create policy "moderators rate levels" on public.level_rates for all to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()))
  with check (exists (select 1 from public.admins a where a.user_id = auth.uid()));

-- A creator who changes a rated level loses its official rating, so a featured Demon can't be swapped for something else.
create or replace function public.drop_official_rating() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.code is distinct from old.code then delete from public.level_rates where level_id = new.id; end if;
  return new;
end $$;
revoke all on function public.drop_official_rating() from public, anon, authenticated;
drop trigger if exists official_rating_reset on public.levels;
create trigger official_rating_reset after update of code on public.levels for each row execute function public.drop_official_rating();
